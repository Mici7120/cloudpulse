# Slack

> Slack connector used by CloudPulse to send uptime, latency, and budget alert notifications to team channels.

## When to use

Use this connector when operators want CloudPulse alerts delivered into a Slack channel via either a Slack Bot Token (`chat:write`) or an Incoming Webhook URL.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Configure `SLACK_BOT_TOKEN` (recommended for live read-only `auth.test` checks) and/or `SLACK_WEBHOOK_URL` (details in `CREDENTIALS.md`).
3. `./test_connection.sh` — calls read-only `auth.test` when `SLACK_BOT_TOKEN` is set; if only `SLACK_WEBHOOK_URL` is configured, validates its HTTPS format without posting any message. Should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: authenticates `SLACK_BOT_TOKEN` via `auth.test` or validates `SLACK_WEBHOOK_URL` format (no message sent). | `./test_connection.sh` |

## Operational notes

- Slack Incoming Webhooks do not expose a read-only `GET` verification endpoint; sending a request to a webhook posts a message to the channel.
- Prefer a Slack App with a Bot Token (`chat:write` scope only) when you need programmatic smoke tests and richer message formatting.
- Rate limits: roughly 1 message/second per channel for `chat.postMessage` and Incoming Webhooks.
- Cost: free on standard Slack workspaces (subject to workspace app limits).
