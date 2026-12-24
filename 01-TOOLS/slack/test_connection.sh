#!/usr/bin/env bash
# Smoke-test of the connection to Slack.
#
# When SLACK_BOT_TOKEN is set, calls Slack's read-only auth.test endpoint.
# When only SLACK_WEBHOOK_URL is set, validates the strict HTTPS webhook URL
# format without sending any message to the channel. No parameters.
#
# Exit code: 0 on success, != 0 with safe detail on stderr.
#
# Usage:
#   ./test_connection.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_PATH="$SCRIPT_DIR/.env"

command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 is required" >&2; exit 1; }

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

SLACK_BOT_TOKEN=""
SLACK_WEBHOOK_URL=""
load_env_safe "$ENV_PATH" SLACK_BOT_TOKEN SLACK_WEBHOOK_URL

if [ -z "$SLACK_BOT_TOKEN" ] && [ -z "$SLACK_WEBHOOK_URL" ]; then
  echo "ERROR: set SLACK_BOT_TOKEN or SLACK_WEBHOOK_URL in $ENV_PATH" >&2
  exit 1
fi

if [ -n "$SLACK_WEBHOOK_URL" ]; then
  if [[ ! "$SLACK_WEBHOOK_URL" =~ ^https://hooks\.slack\.com/services/[A-Za-z0-9]+/[A-Za-z0-9]+/[A-Za-z0-9]+$ ]]; then
    echo "ERROR: SLACK_WEBHOOK_URL format is invalid (expected https://hooks.slack.com/services/...)" >&2
    exit 1
  fi
fi

if [ -n "$SLACK_BOT_TOKEN" ]; then
  if [[ ! "$SLACK_BOT_TOKEN" =~ ^xoxb-[A-Za-z0-9-]+$ ]]; then
    echo "ERROR: SLACK_BOT_TOKEN format is invalid (expected xoxb- bot token)" >&2
    exit 1
  fi

  command -v curl >/dev/null 2>&1 || { echo "ERROR: curl is required" >&2; exit 1; }

  RESPONSE_FILE="$(mktemp)"
  trap 'rm -f "$RESPONSE_FILE"' EXIT INT TERM

  # Pass Authorization header via curl config on stdin so the token never appears in argv.
  CURL_RC=0
  HTTP_CODE="$(
    {
      printf 'url = "https://slack.com/api/auth.test"\n'
      printf 'request = "POST"\n'
      printf 'header = "Authorization: Bearer %s"\n' "$SLACK_BOT_TOKEN"
      printf 'header = "Content-Type: application/x-www-form-urlencoded"\n'
    } | curl -q -sS --proto '=https' --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' 2>/dev/null
  )" || CURL_RC=$?

  if [ "$CURL_RC" -ne 0 ] || [ "$HTTP_CODE" = "000" ]; then
    echo "ERROR: failed to reach Slack API (network error or timeout)" >&2
    exit 1
  fi

  python3 - "$HTTP_CODE" "$RESPONSE_FILE" <<'PY'
import json
import sys


def clean(value: object) -> str:
    text = str(value)
    return "".join(ch for ch in text if ch >= " " and ch != "\x7f")


http_code = sys.argv[1]
path = sys.argv[2]

try:
    with open(path, encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print(f"ERROR: Slack API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print(f"ERROR: Slack API returned HTTP {http_code} with unexpected JSON type", file=sys.stderr)
    sys.exit(1)

if http_code != "200" or payload.get("ok") is not True:
    err = clean(payload.get("error", "unknown_error"))
    print(f"ERROR: Slack auth.test failed (HTTP {http_code}): {err}", file=sys.stderr)
    sys.exit(1)

if not payload.get("team") or not payload.get("user"):
    print("ERROR: Slack auth.test response missing team/user fields", file=sys.stderr)
    sys.exit(1)

team = clean(payload["team"])
user = clean(payload["user"])
print(f"OK — Slack bot authenticated (team={team}, user={user}).")
PY
else
  echo "OK — SLACK_WEBHOOK_URL format valid (read-only check only; no message sent, set SLACK_BOT_TOKEN for live auth.test)."
fi
