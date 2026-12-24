# AWS Budgets

> AWS Budgets and STS connector used by CloudPulse to verify AWS account identity and inspect budget thresholds in read-only mode.

## When to use

Use this connector when CloudPulse needs to track AWS budget definitions and alert operators about cost anomalies or approaching spend limits.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Ensure AWS CLI v2 (`aws`) is installed locally and fill in `AWS_ACCOUNT_ID` and credentials (or use an AWS SSO/CLI profile via `AWS_PROFILE`; details in `CREDENTIALS.md`).
3. `./test_connection.sh` — runs read-only `sts get-caller-identity` and `budgets describe-budgets --max-results 1`, and should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: validates account identity and read-only access to AWS Budgets. | `./test_connection.sh` |

## Operational notes

- The AWS Budgets API endpoint is global and served from `us-east-1`; keep `AWS_REGION=us-east-1` unless you explicitly target a different partition.
- Cost: AWS Budgets API read requests are generally free, though creating more than 2 budgets or certain action-enabled budgets can incur small monthly AWS charges.
- Prefer AWS IAM Identity Center (SSO), IAM Roles, or temporary session tokens over long-lived IAM access keys.
