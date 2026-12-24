# Credentials — Discord

## Provider dashboard

- URL: https://discord.com/app
- Account: `<owner discord server>`
- 2FA: `<yes/no — Discord 2FA enabled on server admin account>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `DISCORD_WEBHOOK_URL` | secret | Discord -> Target Channel -> Edit Channel -> Integrations -> Webhooks -> New Webhook -> Copy Webhook URL | Delete and recreate webhook every 90-180 days or immediately after exposure |

## Least-privilege guidance

- Bind the webhook strictly to a dedicated read-only alerts channel where only CloudPulse notifications are posted.
- Use separate webhooks for development, staging, and production channels.
- Never print or log the full `DISCORD_WEBHOOK_URL` (the trailing segment is the secret token).

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Immediately delete the compromised webhook in Discord (Channel Settings -> Integrations -> Webhooks).
2. Create a new webhook and update local `01-TOOLS/discord/.env` (`chmod 600 .env`).
3. If the backend consumes it at runtime: update deployment environment variables and redeploy.
4. Log the incident with a date in this file.
