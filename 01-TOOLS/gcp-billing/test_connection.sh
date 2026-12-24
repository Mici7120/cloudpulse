#!/usr/bin/env bash
# Smoke-test of the connection to Google Cloud Billing API.
#
# Confirms read-only access to the configured GCP billing account using either
# GCP_ACCESS_TOKEN from .env or an active local gcloud session (no interactive
# login is triggered). No parameters.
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

: "${GCP_BILLING_ACCOUNT_ID:?GCP_BILLING_ACCOUNT_ID not set in $ENV_PATH}"
: "${GCP_PROJECT_ID:?GCP_PROJECT_ID not set in $ENV_PATH}"

if [[ ! "$GCP_BILLING_ACCOUNT_ID" =~ ^[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}$ ]]; then
  echo "ERROR: GCP_BILLING_ACCOUNT_ID format is invalid (expected XXXXXX-XXXXXX-XXXXXX uppercase hex)" >&2
  exit 1
fi

if [[ ! "$GCP_PROJECT_ID" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]]; then
  echo "ERROR: GCP_PROJECT_ID format is invalid" >&2
  exit 1
fi

ACCESS_TOKEN="${GCP_ACCESS_TOKEN:-}"
if [ -z "$ACCESS_TOKEN" ]; then
  if [ -n "${GCP_CREDENTIALS_FILE:-}" ]; then
    echo "ERROR: GCP_ACCESS_TOKEN is empty; exchange GCP_CREDENTIALS_FILE via ADC or provide a short-lived GCP_ACCESS_TOKEN" >&2
    exit 1
  fi
  if ! command -v gcloud >/dev/null 2>&1; then
    echo "ERROR: neither GCP_ACCESS_TOKEN nor gcloud CLI is available" >&2
    exit 1
  fi
  ACCESS_TOKEN="$(gcloud auth print-access-token --quiet)" || {
    echo "ERROR: failed to obtain access token from gcloud (ensure local session/ADC is active)" >&2
    exit 1
  }
fi

if [[ "$ACCESS_TOKEN" =~ [[:space:]\"\\] ]]; then
  echo "ERROR: GCP access token contains invalid characters" >&2
  exit 1
fi

TARGET_URL="https://cloudbilling.googleapis.com/v1/billingAccounts/${GCP_BILLING_ACCOUNT_ID}"
RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT

# Pass bearer token via curl config on stdin so it never appears in argv.
HTTP_CODE="$(
  {
    printf 'url = "%s"\n' "$TARGET_URL"
    printf 'header = "Authorization: Bearer %s"\n' "$ACCESS_TOKEN"
    printf 'header = "X-Goog-User-Project: %s"\n' "$GCP_PROJECT_ID"
    printf 'header = "Accept: application/json"\n'
  } | curl -sS --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' || echo "000"
)"

if [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach Google Cloud Billing API (network error or timeout)" >&2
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
    print(f"ERROR: GCP Billing API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if http_code != "200":
    err = payload.get("error") or {}
    msg = err.get("message", "unknown error")
    status = err.get("status", "")
    suffix = f" ({status})" if status else ""
    print(f"ERROR: GCP Billing API check failed (HTTP {http_code}{suffix}): {msg}", file=sys.stderr)
    sys.exit(1)

display_name = payload.get("displayName", "unknown")
is_open = payload.get("open", False)
print(f"OK — GCP billing account accessible ({display_name}, open={is_open}).")
PY
