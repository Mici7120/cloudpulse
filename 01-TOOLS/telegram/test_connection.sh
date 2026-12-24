#!/usr/bin/env bash
# Smoke-test of the connection to Telegram Bot API.
#
# Confirms the co-located .env credentials are valid by making a read-only
# getMe call (no message is sent). No parameters.
#
# Exit code: 0 if the API responds with ok=true, != 0 with safe detail on stderr.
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

TELEGRAM_BOT_TOKEN=""
TELEGRAM_CHAT_ID=""
load_env_safe "$ENV_PATH" TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID

: "${TELEGRAM_BOT_TOKEN:?TELEGRAM_BOT_TOKEN not set in $ENV_PATH}"

if [[ ! "$TELEGRAM_BOT_TOKEN" =~ ^[0-9]+:[A-Za-z0-9_-]{20,}$ ]]; then
  echo "ERROR: TELEGRAM_BOT_TOKEN format is invalid (expected <digits>:<token>)" >&2
  exit 1
fi

if [ -n "$TELEGRAM_CHAT_ID" ] && [[ ! "$TELEGRAM_CHAT_ID" =~ ^(-?[0-9]+|@[A-Za-z0-9_]{5,})$ ]]; then
  echo "ERROR: TELEGRAM_CHAT_ID format is invalid (expected integer ID or @username)" >&2
  exit 1
fi

RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT INT TERM

# Pass URL via curl config on stdin so the bot token never appears in argv.
CURL_RC=0
HTTP_CODE="$(
  printf 'url = "https://api.telegram.org/bot%s/getMe"\n' "$TELEGRAM_BOT_TOKEN" \
    | curl -q -sS --proto '=https' --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' 2>/dev/null
)" || CURL_RC=$?

if [ "$CURL_RC" -ne 0 ] || [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach Telegram Bot API (network error or timeout)" >&2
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
    print(f"ERROR: Telegram API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print(f"ERROR: Telegram API returned HTTP {http_code} with unexpected JSON type", file=sys.stderr)
    sys.exit(1)

if http_code != "200" or payload.get("ok") is not True:
    desc = clean(payload.get("description", "unknown error"))
    print(f"ERROR: Telegram API check failed (HTTP {http_code}): {desc}", file=sys.stderr)
    sys.exit(1)

result = payload.get("result")
if not isinstance(result, dict) or result.get("id") is None:
    print("ERROR: Telegram API response missing bot identity fields", file=sys.stderr)
    sys.exit(1)

username = clean(result.get("username", "unknown"))
bot_id = clean(result.get("id"))
print(f"OK — Telegram bot authenticated (@{username}, id={bot_id}).")
PY
