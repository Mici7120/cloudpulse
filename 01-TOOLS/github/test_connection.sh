#!/usr/bin/env bash
# Smoke-test of the connection to GitHub REST API.
#
# Confirms the co-located .env token is valid via a read-only GET request
# (/repos/<owner>/<repo> if GITHUB_OWNER and GITHUB_REPO are set, else /user).
# No parameters.
#
# Exit code: 0 if the API responds with HTTP 200, != 0 with safe detail on stderr.
#
# Usage:
#   ./test_connection.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_PATH="$SCRIPT_DIR/.env"

command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "ERROR: curl is required" >&2; exit 1; }

load_env_safe() {
  local env_file="$1"
  shift
  local dump_file
  dump_file="$(mktemp)"
  if ! python3 - "$env_file" "$@" > "$dump_file" <<'PY'
import os
import stat
import sys

path = sys.argv[1]
allowed = set(sys.argv[2:])

if not os.path.lexists(path):
    print(f"ERROR: missing {path}", file=sys.stderr)
    sys.exit(1)

st = os.lstat(path)
if stat.S_ISLNK(st.st_mode):
    print(f"ERROR: {path} must not be a symlink", file=sys.stderr)
    sys.exit(1)
if not stat.S_ISREG(st.st_mode):
    print(f"ERROR: {path} must be a regular file", file=sys.stderr)
    sys.exit(1)
if st.st_uid != os.getuid():
    print(f"ERROR: {path} must be owned by the current user", file=sys.stderr)
    sys.exit(1)
if (st.st_mode & 0o077) != 0:
    print(f"ERROR: {path} permissions are too open (run: chmod 600 {path})", file=sys.stderr)
    sys.exit(1)

values: dict[str, str] = {}
with open(path, encoding="utf-8") as fh:
    for lineno, line in enumerate(fh, start=1):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if "=" not in stripped:
            print(f"ERROR: invalid line {lineno} in {path}", file=sys.stderr)
            sys.exit(1)
        key, val = stripped.split("=", 1)
        key = key.strip()
        if key not in allowed:
            continue
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        if "\x00" in val or "\r" in val or "\n" in val:
            print(f"ERROR: control character in {key}", file=sys.stderr)
            sys.exit(1)
        values[key] = val

for key in sys.argv[2:]:
    sys.stdout.buffer.write(f"{key}={values.get(key, '')}".encode("utf-8") + b"\0")
PY
  then
    rm -f "$dump_file"
    exit 1
  fi

  while IFS= read -r -d '' entry; do
    local key="${entry%%=*}"
    local val="${entry#*=}"
    printf -v "$key" '%s' "$val"
  done < "$dump_file"
  rm -f "$dump_file"
}

GITHUB_TOKEN=""
GITHUB_OWNER=""
GITHUB_REPO=""
load_env_safe "$ENV_PATH" GITHUB_TOKEN GITHUB_OWNER GITHUB_REPO

: "${GITHUB_TOKEN:?GITHUB_TOKEN not set in $ENV_PATH}"

if [[ ! "$GITHUB_TOKEN" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "ERROR: GITHUB_TOKEN contains invalid characters" >&2
  exit 1
fi

if [ -n "$GITHUB_OWNER" ] && [ -z "$GITHUB_REPO" ]; then
  echo "ERROR: GITHUB_REPO must be set when GITHUB_OWNER is provided" >&2
  exit 1
fi
if [ -z "$GITHUB_OWNER" ] && [ -n "$GITHUB_REPO" ]; then
  echo "ERROR: GITHUB_OWNER must be set when GITHUB_REPO is provided" >&2
  exit 1
fi

if [ -n "$GITHUB_OWNER" ] && [ -n "$GITHUB_REPO" ]; then
  if [[ "$GITHUB_OWNER" == "." || "$GITHUB_OWNER" == ".." || "$GITHUB_REPO" == "." || "$GITHUB_REPO" == ".." ]]; then
    echo "ERROR: GITHUB_OWNER and GITHUB_REPO must not be '.' or '..'" >&2
    exit 1
  fi
  if [[ ! "$GITHUB_OWNER" =~ ^[A-Za-z0-9_.-]+$ ]] || [[ ! "$GITHUB_REPO" =~ ^[A-Za-z0-9_.-]+$ ]]; then
    echo "ERROR: GITHUB_OWNER or GITHUB_REPO contains invalid characters" >&2
    exit 1
  fi
  TARGET_URL="https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPO}"
  MODE="repo"
else
  TARGET_URL="https://api.github.com/user"
  MODE="user"
fi

RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT INT TERM

# Pass Authorization header via curl config on stdin so the token never appears in argv.
CURL_RC=0
HTTP_CODE="$(
  {
    printf 'url = "%s"\n' "$TARGET_URL"
    printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN"
    printf 'header = "Accept: application/vnd.github+json"\n'
    printf 'header = "X-GitHub-Api-Version: 2022-11-28"\n'
    printf 'header = "User-Agent: cloudpulse-connector-check"\n'
  } | curl -q -sS --proto '=https' --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' 2>/dev/null
)" || CURL_RC=$?

if [ "$CURL_RC" -ne 0 ] || [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach GitHub API (network error or timeout)" >&2
  exit 1
fi

python3 - "$HTTP_CODE" "$MODE" "$RESPONSE_FILE" <<'PY'
import json
import sys


def clean(value: object) -> str:
    text = str(value)
    return "".join(ch for ch in text if ch >= " " and ch != "\x7f")


http_code = sys.argv[1]
mode = sys.argv[2]
path = sys.argv[3]

try:
    with open(path, encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print(f"ERROR: GitHub API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print(f"ERROR: GitHub API returned HTTP {http_code} with unexpected JSON type", file=sys.stderr)
    sys.exit(1)

if http_code != "200":
    msg = clean(payload.get("message", "unknown error"))
    print(f"ERROR: GitHub API check failed (HTTP {http_code}): {msg}", file=sys.stderr)
    sys.exit(1)

if mode == "repo":
    if not payload.get("full_name"):
        print("ERROR: GitHub API response missing full_name", file=sys.stderr)
        sys.exit(1)
    full_name = clean(payload["full_name"])
    private = clean(payload.get("private", False))
    branch = clean(payload.get("default_branch", "unknown"))
    print(f"OK — GitHub repo accessible ({full_name}, private={private}, default_branch={branch}).")
else:
    if not payload.get("login"):
        print("ERROR: GitHub API response missing login", file=sys.stderr)
        sys.exit(1)
    login = clean(payload["login"])
    print(f"OK — GitHub token authenticated as {login}.")
PY
