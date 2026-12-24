# Credentials — Slack

## Provider dashboard

- URL: https://api.slack.com/apps
- Account: `<owner slack workspace>`
- 2FA: `<yes/no — workspace SSO/2FA enabled>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `SLACK_BOT_TOKEN` | secret (optional) | Slack App -> OAuth & Permissions -> Bot User OAuth Token (`xoxb-...`) | Rotate via App -> OAuth & Permissions (revoke/reinstall) every 90-180 days or after exposure |
| `SLACK_CHANNEL_ID` | config (optional) | Channel details in Slack (e.g. `C0123456789`) | Changes only if target channel changes |
| `SLACK_WEBHOOK_URL` | secret (optional) | Slack App -> Incoming Webhooks -> Add New Webhook to Workspace | Delete webhook in App settings and recreate if exposed |

At least one of `SLACK_BOT_TOKEN` or `SLACK_WEBHOOK_URL` must be configured.

## Least-privilege guidance

- For a Bot Token, request only `chat:write` and invite the bot exclusively to the designated alerts channel.
- Do not grant `admin`, `channels:history`, `users:read.email`, or workspace-wide write scopes.
- Use separate Slack apps or channels for staging and production alerts.

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Immediately revoke the Bot Token or delete the compromised Incoming Webhook at https://api.slack.com/apps.
2. Regenerate the credential and update local `01-TOOLS/slack/.env` (`chmod 600 .env`).
3. If the backend consumes it at runtime: update deployment environment variables and redeploy.
4. Log the incident with a date in this file.
