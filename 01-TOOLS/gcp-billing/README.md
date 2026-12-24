# GCP Billing

> Google Cloud Billing and Budgets connector used by CloudPulse to read billing account status and budget alerts.

## When to use

Use this connector when CloudPulse needs to verify access to a Google Cloud billing account or read budget metadata so operators are warned before cloud spending crosses configured thresholds.

## Setup

1. `install -m 600 .env.example .env`
2. Fill in `GCP_BILLING_ACCOUNT_ID` and `GCP_PROJECT_ID` (and optionally `GCP_ACCESS_TOKEN`, or use an active local `gcloud` session; details in `CREDENTIALS.md`).
3. `./test_connection.sh` — makes a read-only call to `cloudbilling.googleapis.com/v1/billingAccounts/<ID>` and should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: confirms read-only access to the configured GCP billing account. | `./test_connection.sh` |

## Operational notes

- Required APIs on `GCP_PROJECT_ID`: **Cloud Billing API** (`cloudbilling.googleapis.com`) and, for budget reads in the backend, **Cloud Billing Budget API** (`billingbudgets.googleapis.com`).
- Cost: Cloud Billing and Billing Budget API read calls are free within standard quota limits.
- Prefer short-lived OAuth tokens, Application Default Credentials (ADC), or Workload Identity Federation over long-lived service account JSON keys.
- Budget notifications in production typically arrive asynchronously via Cloud Pub/Sub (usually with a short delay vs real-time usage).
