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

[ -f "$ENV_PATH" ] || { echo "ERROR: missing $ENV_PATH" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
source "$ENV_PATH"
set +a

: "${TELEGRAM_BOT_TOKEN:?TELEGRAM_BOT_TOKEN not set in $ENV_PATH}"

if [[ ! "$TELEGRAM_BOT_TOKEN" =~ ^[0-9]+:[A-Za-z0-9_-]{20,}$ ]]; then
  echo "ERROR: TELEGRAM_BOT_TOKEN format is invalid (expected <digits>:<token>)" >&2
  exit 1
fi

if [ -n "${TELEGRAM_CHAT_ID:-}" ] && [[ ! "$TELEGRAM_CHAT_ID" =~ ^(-?[0-9]+|@[A-Za-z0-9_]{5,})$ ]]; then
  echo "ERROR: TELEGRAM_CHAT_ID format is invalid (expected integer ID or @username)" >&2
  exit 1
fi

# Pass URL via curl config on stdin so the bot token never appears in argv.
RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT

HTTP_CODE="$(
  printf 'url = "https://api.telegram.org/bot%s/getMe"\n' "$TELEGRAM_BOT_TOKEN" \
    | curl -sS --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' || echo "000"
)"

if [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach Telegram Bot API (network error or timeout)" >&2
  exit 1
fi

python3 - "$HTTP_CODE" "$RESPONSE_FILE" <<'PY'
import json
import sys

http_code = sys.argv[1]
path = sys.argv[2]

try:
    with open(path, encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print(f"ERROR: Telegram API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if http_code != "200" or not payload.get("ok"):
    desc = payload.get("description", "unknown error")
    print(f"ERROR: Telegram API check failed (HTTP {http_code}): {desc}", file=sys.stderr)
    sys.exit(1)

result = payload.get("result") or {}
username = result.get("username", "unknown")
bot_id = result.get("id", "unknown")
print(f"OK — Telegram bot authenticated (@{username}, id={bot_id}).")
PY
