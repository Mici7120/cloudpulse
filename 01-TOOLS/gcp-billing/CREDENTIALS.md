# Credentials — GCP Billing

## Provider dashboard

- URL: https://console.cloud.google.com/billing
- Account: `<owner google account>`
- 2FA: `<yes/no — Google 2-Step Verification enabled>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `GCP_BILLING_ACCOUNT_ID` | config | Cloud Console -> Billing -> Account Management (format `XXXXXX-XXXXXX-XXXXXX`) | Static unless billing account changes |
| `GCP_PROJECT_ID` | config | Cloud Console -> Project Settings (quota/billing project for API calls) | Static unless project changes |
| `GCP_ACCESS_TOKEN` | secret (optional) | Short-lived OAuth token (e.g. from local `gcloud` session); if unset, `test_connection.sh` uses `gcloud auth print-access-token` | Short-lived (typically 1 hour) |
| `GCP_CREDENTIALS_FILE` | config (optional) | Path to local ADC / key file outside Git (e.g. under `keys/` which is gitignored) — only if WIF/ADC is unavailable | Avoid static keys; if used, rotate every 90 days |

## Least-privilege guidance

- Grant only **Billing Account Viewer** (`roles/billing.viewer`) on the target billing account for read-only access.
- Do not grant `roles/billing.admin`, `roles/owner`, or `roles/editor` to monitoring credentials.
- In production CI/CD or Cloud Run, prefer **Workload Identity Federation** or attached service account ADC instead of static JSON keys.

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Immediately disable/delete the compromised service account key or revoke the OAuth session in Google Cloud Console / IAM.
2. Review Cloud Audit Logs for unexpected `cloudbilling` or `billingbudgets` calls.
3. Update local `01-TOOLS/gcp-billing/.env` (`chmod 600 .env`) or runtime environment variables and redeploy if used by the backend.
4. Log the incident with a date in this file.
