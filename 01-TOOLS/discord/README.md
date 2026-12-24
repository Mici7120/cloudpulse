# Discord

> Discord Incoming Webhook connector used by CloudPulse to send uptime, latency, and budget alerts to a Discord channel.

## When to use

Use this connector when operators want real-time CloudPulse alert notifications posted into a dedicated Discord server channel via a webhook URL.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Create a webhook in Discord (Channel Settings -> Integrations -> Webhooks) and paste the URL into `.env` (details in `CREDENTIALS.md`).
3. `./test_connection.sh` — sends a read-only `GET` request to the webhook URL to fetch its metadata without posting any message, and should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: validates webhook format and reads webhook metadata via `GET` without posting. | `./test_connection.sh` |

## Operational notes

- Discord webhooks support `GET` to verify existence and read metadata (`name`, `id`, `channel_id`) with zero side effects.
- Treat the full `DISCORD_WEBHOOK_URL` as a secret: anyone holding it can post messages to the channel.
- Rate limits: Discord enforces dynamic per-webhook headers (`X-RateLimit-Remaining`, `X-RateLimit-Reset-After`); handle `429` responses in the backend client.
- Cost: free.
