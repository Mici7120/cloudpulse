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

GCP_BILLING_ACCOUNT_ID=""
GCP_PROJECT_ID=""
GCP_ACCESS_TOKEN=""
GCP_CREDENTIALS_FILE=""
load_env_safe "$ENV_PATH" GCP_BILLING_ACCOUNT_ID GCP_PROJECT_ID GCP_ACCESS_TOKEN GCP_CREDENTIALS_FILE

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

ACCESS_TOKEN="$GCP_ACCESS_TOKEN"
if [ -z "$ACCESS_TOKEN" ]; then
  if [ -n "$GCP_CREDENTIALS_FILE" ]; then
    echo "ERROR: GCP_CREDENTIALS_FILE is reserved for backend/ADC; set GCP_ACCESS_TOKEN or leave GCP_CREDENTIALS_FILE empty to use gcloud" >&2
    exit 1
  fi
  if ! command -v gcloud >/dev/null 2>&1; then
    echo "ERROR: neither GCP_ACCESS_TOKEN nor gcloud CLI is available" >&2
    exit 1
  fi
  ACCESS_TOKEN="$(gcloud auth print-access-token --quiet)" || {
    echo "ERROR: failed to obtain access token from gcloud (ensure local gcloud session is active)" >&2
    exit 1
  }
fi

if [ -z "$ACCESS_TOKEN" ]; then
  echo "ERROR: obtained empty GCP access token" >&2
  exit 1
fi

if [[ ! "$ACCESS_TOKEN" =~ ^[A-Za-z0-9._~+/=-]+$ ]]; then
  echo "ERROR: GCP access token contains invalid characters" >&2
  exit 1
fi

TARGET_URL="https://cloudbilling.googleapis.com/v1/billingAccounts/${GCP_BILLING_ACCOUNT_ID}"
RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT INT TERM

# Pass bearer token via curl config on stdin so it never appears in argv.
CURL_RC=0
HTTP_CODE="$(
  {
    printf 'url = "%s"\n' "$TARGET_URL"
    printf 'header = "Authorization: Bearer %s"\n' "$ACCESS_TOKEN"
    printf 'header = "X-Goog-User-Project: %s"\n' "$GCP_PROJECT_ID"
    printf 'header = "Accept: application/json"\n'
  } | curl -q -sS --proto '=https' --max-time 15 -K - -o "$RESPONSE_FILE" -w '%{http_code}' 2>/dev/null
)" || CURL_RC=$?

if [ "$CURL_RC" -ne 0 ] || [ "$HTTP_CODE" = "000" ]; then
  echo "ERROR: failed to reach Google Cloud Billing API (network error or timeout)" >&2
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
    print(f"ERROR: GCP Billing API returned HTTP {http_code} with non-JSON body", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print(f"ERROR: GCP Billing API returned HTTP {http_code} with unexpected JSON type", file=sys.stderr)
    sys.exit(1)

if http_code != "200":
    err = payload.get("error")
    err_dict = err if isinstance(err, dict) else {}
    msg = clean(err_dict.get("message", "unknown error"))
    status = clean(err_dict.get("status", ""))
    suffix = f" ({status})" if status else ""
    print(f"ERROR: GCP Billing API check failed (HTTP {http_code}{suffix}): {msg}", file=sys.stderr)
    sys.exit(1)

if not payload.get("displayName") and not payload.get("name"):
    print("ERROR: GCP Billing API response missing billing account identity fields", file=sys.stderr)
    sys.exit(1)

display_name = clean(payload.get("displayName") or payload.get("name"))
is_open = clean(payload.get("open", False))
print(f"OK — GCP billing account accessible ({display_name}, open={is_open}).")
PY
