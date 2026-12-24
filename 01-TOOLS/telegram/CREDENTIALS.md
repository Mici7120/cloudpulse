# Credentials — Telegram

## Provider dashboard

- URL: https://t.me/BotFather
- Account: `<owner telegram account>`
- 2FA: `<yes/no — Telegram Two-Step Verification enabled>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `TELEGRAM_BOT_TOKEN` | secret | Open `@BotFather` -> `/newbot` (or `/mybots` -> API Token) | Rotate via `@BotFather` -> `/revoke` every 90-180 days or immediately after exposure |
| `TELEGRAM_CHAT_ID` | config (optional) | Add bot to target chat/group, send a message, then inspect `getUpdates` locally (do not commit output) | Only changes when the destination chat/group changes |

## Least-privilege guidance

- Disable group privacy only if the bot ever needs to read commands; for alert-only delivery, keep default privacy enabled and do not grant admin permissions beyond posting messages in channels.
- Use a dedicated bot per environment (development vs production) so tokens can be revoked independently.

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Immediately send `/revoke` to `@BotFather` for the affected bot and issue a new token.
2. Update local `01-TOOLS/telegram/.env` (`chmod 600 .env`).
3. If the backend consumes it at runtime: update deployment environment variables and redeploy.
4. Log the incident with a date in this file.
