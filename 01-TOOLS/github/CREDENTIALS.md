# Credentials — GitHub

## Provider dashboard

- URL: https://github.com/settings/tokens
- Account: `<owner github account>`
- 2FA: `<yes/no — GitHub 2FA enabled>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `GITHUB_TOKEN` | secret | GitHub -> Settings -> Developer settings -> Fine-grained tokens | Set expiration (30-90 days) and rotate before expiry |
| `GITHUB_OWNER` | config | GitHub username or organization login | Changes only if repository moves |
| `GITHUB_REPO` | config | Target repository name (optional for `/user` smoke-test) | Changes only if target repo changes |
| `GITHUB_WEBHOOK_SECRET` | secret | Generate locally (`openssl rand -hex 32`) and paste into Repo -> Settings -> Webhooks | Rotate simultaneously in GitHub webhook settings and local/deployed env |

## Least-privilege guidance

- Use a fine-grained PAT restricted to the specific CloudPulse repositories.
- Grant only **Metadata: Read-only** for `test_connection.sh`; add **Deployments: Read-only** and **Actions: Read-only** only if the backend queries them.
- Never grant write permissions (**Contents: Read and write**, **Webhooks: Read and write**, **Administration: Read and write**, or classic `admin:repo_hook`) for monitoring/deployment ingestion.

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Revoke the token immediately at https://github.com/settings/tokens.
2. If `GITHUB_WEBHOOK_SECRET` leaked, replace it in Repository -> Settings -> Webhooks immediately.
3. Update local `01-TOOLS/github/.env` (`chmod 600 .env`).
4. If the backend consumes it at runtime: update deployment environment variables and redeploy.
5. Log the incident with a date in this file.
