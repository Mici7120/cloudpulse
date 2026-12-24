#!/usr/bin/env bash
# Smoke-test of the connection to AWS STS and AWS Budgets API.
#
# Confirms the co-located .env credentials (or AWS_PROFILE / default chain) can
# authenticate against the expected AWS account and call budgets:DescribeBudgets
# in read-only mode. No parameters.
#
# Exit code: 0 if both checks succeed, != 0 with safe detail on stderr.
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

AWS_ACCOUNT_ID=""
AWS_REGION=""
AWS_PROFILE=""
AWS_ACCESS_KEY_ID=""
AWS_SECRET_ACCESS_KEY=""
AWS_SESSION_TOKEN=""
load_env_safe "$ENV_PATH" AWS_ACCOUNT_ID AWS_REGION AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN

: "${AWS_ACCOUNT_ID:?AWS_ACCOUNT_ID not set in $ENV_PATH}"
AWS_REGION="${AWS_REGION:-us-east-1}"

if [[ ! "$AWS_ACCOUNT_ID" =~ ^[0-9]{12}$ ]]; then
  echo "ERROR: AWS_ACCOUNT_ID format is invalid (expected 12 digits)" >&2
  exit 1
fi

if [[ ! "$AWS_REGION" =~ ^[a-z]{2}(-[a-z]+)+-[0-9]+$ ]]; then
  echo "ERROR: AWS_REGION format is invalid (expected e.g. us-east-1)" >&2
  exit 1
fi

if [ -n "$AWS_PROFILE" ] && [[ ! "$AWS_PROFILE" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "ERROR: AWS_PROFILE contains invalid characters" >&2
  exit 1
fi

if { [ -n "$AWS_ACCESS_KEY_ID" ] && [ -z "$AWS_SECRET_ACCESS_KEY" ]; } \
  || { [ -z "$AWS_ACCESS_KEY_ID" ] && [ -n "$AWS_SECRET_ACCESS_KEY" ]; }; then
  echo "ERROR: AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY must both be set or both be empty" >&2
  exit 1
fi

if ! command -v aws >/dev/null 2>&1; then
  echo "ERROR: aws CLI is not installed or not on PATH" >&2
  exit 1
fi

export AWS_DEFAULT_REGION="$AWS_REGION"
[ -n "$AWS_PROFILE" ] && export AWS_PROFILE || unset AWS_PROFILE
[ -n "$AWS_ACCESS_KEY_ID" ] && export AWS_ACCESS_KEY_ID || unset AWS_ACCESS_KEY_ID
[ -n "$AWS_SECRET_ACCESS_KEY" ] && export AWS_SECRET_ACCESS_KEY || unset AWS_SECRET_ACCESS_KEY
[ -n "$AWS_SESSION_TOKEN" ] && export AWS_SESSION_TOKEN || unset AWS_SESSION_TOKEN

IDENTITY_FILE="$(mktemp)"
BUDGETS_FILE="$(mktemp)"
trap 'rm -f "$IDENTITY_FILE" "$BUDGETS_FILE"' EXIT INT TERM

aws sts get-caller-identity --output json > "$IDENTITY_FILE" 2>/dev/null || {
  echo "ERROR: aws sts get-caller-identity failed (check credentials or AWS_PROFILE)" >&2
  exit 1
}

MATCHED_ACCOUNT="$(
  python3 - "$AWS_ACCOUNT_ID" "$IDENTITY_FILE" <<'PY'
import json
import sys

expected = sys.argv[1]
try:
    with open(sys.argv[2], encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print("ERROR: aws sts get-caller-identity returned invalid JSON", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print("ERROR: aws sts get-caller-identity returned unexpected JSON type", file=sys.stderr)
    sys.exit(1)

actual = str(payload.get("Account", ""))
if actual != expected:
    print(f"ERROR: AWS account mismatch (expected {expected}, got {actual or 'missing'})", file=sys.stderr)
    sys.exit(1)
print(actual)
PY
)"

aws budgets describe-budgets --account-id "$AWS_ACCOUNT_ID" --max-results 1 --output json > "$BUDGETS_FILE" 2>/dev/null || {
  echo "ERROR: aws budgets describe-budgets failed (check budgets:ViewBudget permission)" >&2
  exit 1
}

BUDGET_COUNT="$(
  python3 - "$BUDGETS_FILE" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        payload = json.load(fh)
except Exception:
    print("ERROR: aws budgets describe-budgets returned invalid JSON", file=sys.stderr)
    sys.exit(1)

if not isinstance(payload, dict):
    print("ERROR: aws budgets describe-budgets returned unexpected JSON type", file=sys.stderr)
    sys.exit(1)

budgets = payload.get("Budgets") or []
if not isinstance(budgets, list):
    print("ERROR: aws budgets describe-budgets returned invalid Budgets field", file=sys.stderr)
    sys.exit(1)
print(len(budgets))
PY
)"

echo "OK — AWS Budgets accessible (account=${MATCHED_ACCOUNT}, region=${AWS_REGION}, sampled_budgets=${BUDGET_COUNT})."
