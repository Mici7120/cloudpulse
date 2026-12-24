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

[ -f "$ENV_PATH" ] || { echo "ERROR: missing $ENV_PATH" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
source "$ENV_PATH"
set +a

: "${AWS_ACCOUNT_ID:?AWS_ACCOUNT_ID not set in $ENV_PATH}"
AWS_REGION="${AWS_REGION:-us-east-1}"

if [[ ! "$AWS_ACCOUNT_ID" =~ ^[0-9]{12}$ ]]; then
  echo "ERROR: AWS_ACCOUNT_ID format is invalid (expected 12 digits)" >&2
  exit 1
fi

if ! command -v aws >/dev/null 2>&1; then
  echo "ERROR: aws CLI is not installed or not on PATH" >&2
  exit 1
fi

# Unset empty credential vars so AWS CLI can fall back cleanly to AWS_PROFILE or IAM role.
[ -n "${AWS_PROFILE:-}" ] || unset AWS_PROFILE
[ -n "${AWS_ACCESS_KEY_ID:-}" ] || unset AWS_ACCESS_KEY_ID
[ -n "${AWS_SECRET_ACCESS_KEY:-}" ] || unset AWS_SECRET_ACCESS_KEY
[ -n "${AWS_SESSION_TOKEN:-}" ] || unset AWS_SESSION_TOKEN

export AWS_DEFAULT_REGION="$AWS_REGION"

IDENTITY_JSON="$(aws sts get-caller-identity --output json 2>/dev/null)" || {
  echo "ERROR: aws sts get-caller-identity failed (check credentials or AWS_PROFILE)" >&2
  exit 1
}

MATCHED_ACCOUNT="$(
  python3 - "$AWS_ACCOUNT_ID" "$IDENTITY_JSON" <<'PY'
import json
import sys

expected = sys.argv[1]
payload = json.loads(sys.argv[2])
actual = payload.get("Account", "")
if actual != expected:
    print(f"ERROR: AWS account mismatch (expected {expected}, got {actual})", file=sys.stderr)
    sys.exit(1)
print(actual)
PY
)"

BUDGETS_JSON="$(aws budgets describe-budgets --account-id "$AWS_ACCOUNT_ID" --max-results 1 --output json 2>/dev/null)" || {
  echo "ERROR: aws budgets describe-budgets failed (check budgets:ViewBudget permission)" >&2
  exit 1
}

BUDGET_COUNT="$(
  python3 - "$BUDGETS_JSON" <<'PY'
import json
import sys

payload = json.loads(sys.argv[1])
budgets = payload.get("Budgets") or []
print(len(budgets))
PY
)"

echo "OK — AWS Budgets accessible (account=${MATCHED_ACCOUNT}, region=${AWS_REGION}, sampled_budgets=${BUDGET_COUNT})."
