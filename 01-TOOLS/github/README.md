# GitHub

> GitHub REST API and webhook connector used by CloudPulse to ingest deployment events and verify repository metadata.

## When to use

Use this connector to correlate uptime/latency changes with GitHub deployments, pushes, or workflow runs, and to validate webhook signature configuration before wiring `backend/` webhook endpoints.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Fill in the real values from GitHub settings (instructions in `CREDENTIALS.md`).
3. `./test_connection.sh` — performs a read-only call to `/repos/<owner>/<repo>` (when both `GITHUB_OWNER` and `GITHUB_REPO` are set) or `/user`, and should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: confirms `GITHUB_TOKEN` authenticates via read-only GitHub API call. | `./test_connection.sh` |

## Operational notes

- Prefer fine-grained Personal Access Tokens scoped to a single repository with **Metadata: Read-only** (plus **Deployments: Read-only** or **Actions: Read-only** when needed by the backend).
- Webhook delivery validation in the backend must verify `X-Hub-Signature-256` using `GITHUB_WEBHOOK_SECRET` with constant-time comparison (`hmac.compare_digest`).
- Rate limits: 5,000 requests/hour for authenticated users on REST API; prefer webhooks over polling.
- Cost: free on standard GitHub plans.
