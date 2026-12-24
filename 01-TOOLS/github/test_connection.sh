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

[ -f "$ENV_PATH" ] || { echo "ERROR: missing $ENV_PATH" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
source "$ENV_PATH"
set +a

: "${GITHUB_TOKEN:?GITHUB_TOKEN not set in $ENV_PATH}"

if [[ "$GITHUB_TOKEN" =~ [[:space:]\"\\] ]]; then
  echo "ERROR: GITHUB_TOKEN contains invalid characters" >&2
  exit 1
fi

if [ -n "${GITHUB_OWNER:-}" ] && [ -n "${GITHUB_REPO:-}" ]; then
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
trap 'rm -f "$RESPONSE_FILE"' EXIT

# Pass Authorization header via curl config on stdin so the token never appears in argv.
HTTP_CODE="$(
  {
    printf 'url = "%s"\n' "$TARGET_URL"
    printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN"
    printf 'header = "Accept: application/vnd.github+json"\n'
    printf 'header = "X-GitHub-Api-Version: 2022-11-28"\n'
    printf 'header = "User-Agent: cloudpulse-connector-check"\n'
  } | curl -sS --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' || echo "000"
)"

if [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach GitHub API (network error or timeout)" >&2
  exit 1
fi

python3 - "$HTTP_CODE" "$MODE" "$RESPONSE_FILE" <<'PY'
import json
import sys

http_code = sys.argv[1]
mode = sys.argv[2]
path = sys.argv[3]

try:
    with open(path, encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print(f"ERROR: GitHub API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if http_code != "200":
    msg = payload.get("message", "unknown error")
    print(f"ERROR: GitHub API check failed (HTTP {http_code}): {msg}", file=sys.stderr)
    sys.exit(1)

if mode == "repo":
    full_name = payload.get("full_name", "unknown")
    private = payload.get("private", False)
    branch = payload.get("default_branch", "unknown")
    print(f"OK — GitHub repo accessible ({full_name}, private={private}, default_branch={branch}).")
else:
    login = payload.get("login", "unknown")
    print(f"OK — GitHub token authenticated as {login}.")
PY
