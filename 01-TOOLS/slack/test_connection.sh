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

[ -f "$ENV_PATH" ] || { echo "ERROR: missing $ENV_PATH" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
source "$ENV_PATH"
set +a

SLACK_BOT_TOKEN="${SLACK_BOT_TOKEN:-}"
SLACK_WEBHOOK_URL="${SLACK_WEBHOOK_URL:-}"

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
  if [[ ! "$SLACK_BOT_TOKEN" =~ ^xox[bp]-[A-Za-z0-9-]+$ ]]; then
    echo "ERROR: SLACK_BOT_TOKEN format is invalid (expected xoxb- or xoxp- token)" >&2
    exit 1
  fi

  RESPONSE_FILE="$(mktemp)"
  trap 'rm -f "$RESPONSE_FILE"' EXIT

  # Pass Authorization header via curl config on stdin so the token never appears in argv.
  HTTP_CODE="$(
    {
      printf 'url = "https://slack.com/api/auth.test"\n'
      printf 'request = "POST"\n'
      printf 'header = "Authorization: Bearer %s"\n' "$SLACK_BOT_TOKEN"
      printf 'header = "Content-Type: application/x-www-form-urlencoded"\n'
    } | curl -sS --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' || echo "000"
  )"

  if [ "$HTTP_CODE" = "000" ]; then
    echo "ERROR: failed to reach Slack API (network error or timeout)" >&2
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
    print(f"ERROR: Slack API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if http_code != "200" or not payload.get("ok"):
    err = payload.get("error", "unknown_error")
    print(f"ERROR: Slack auth.test failed (HTTP {http_code}): {err}", file=sys.stderr)
    sys.exit(1)

team = payload.get("team", "unknown")
user = payload.get("user", "unknown")
print(f"OK — Slack bot authenticated (team={team}, user={user}).")
PY
else
  echo "OK — SLACK_WEBHOOK_URL format valid (read-only check only; no message sent, set SLACK_BOT_TOKEN for live auth.test)."
fi
