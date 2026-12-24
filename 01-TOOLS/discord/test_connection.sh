#!/usr/bin/env bash
# Smoke-test of the connection to a Discord Incoming Webhook.
#
# Validates the webhook URL format and performs a read-only GET request to fetch
# webhook metadata without posting any message. No parameters.
#
# Exit code: 0 if the webhook exists and returns HTTP 200, != 0 with safe detail on stderr.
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

: "${DISCORD_WEBHOOK_URL:?DISCORD_WEBHOOK_URL not set in $ENV_PATH}"

if [[ ! "$DISCORD_WEBHOOK_URL" =~ ^https://(discord\.com|discordapp\.com)/api/(v[0-9]+/)?webhooks/[0-9]+/[A-Za-z0-9_-]+$ ]]; then
  echo "ERROR: DISCORD_WEBHOOK_URL format is invalid (expected https://discord.com/api/webhooks/<id>/<token>)" >&2
  exit 1
fi

RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT

# Pass webhook URL via curl config on stdin so the secret token never appears in argv.
HTTP_CODE="$(
  printf 'url = "%s"\n' "$DISCORD_WEBHOOK_URL" \
    | curl -sS --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' || echo "000"
)"

if [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach Discord API (network error or timeout)" >&2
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
    print(f"ERROR: Discord API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if http_code != "200":
    msg = payload.get("message", "unknown error")
    print(f"ERROR: Discord webhook check failed (HTTP {http_code}): {msg}", file=sys.stderr)
    sys.exit(1)

name = payload.get("name", "unknown")
webhook_id = payload.get("id", "unknown")
channel_id = payload.get("channel_id", "unknown")
print(f"OK — Discord webhook accessible (name={name}, id={webhook_id}, channel_id={channel_id}).")
PY
