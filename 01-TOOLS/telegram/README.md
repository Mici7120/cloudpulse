# Telegram

> Telegram Bot API connector used by CloudPulse to deliver latency, downtime, and recovery alerts.

## When to use

Use this connector when alerting operators in a private chat or dedicated operations group whenever an HTTP monitor changes state, crosses a latency threshold, or triggers a cloud budget warning.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Fill in the real values from `@BotFather` and your target chat ID (instructions in `CREDENTIALS.md`).
3. `./test_connection.sh` — verifies `getMe` in read-only mode (no message is sent) and should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: confirms `TELEGRAM_BOT_TOKEN` authenticates via read-only `getMe`. | `./test_connection.sh` |

## Operational notes

- Telegram bots cannot initiate direct messages to a user until that user presses **Start** in the bot chat at least once.
- Group and channel chat IDs are usually negative integers (supergroups start with `-100`).
- Rate limits: roughly 1 message/second per chat and ~20 messages/minute per group; future backend alerting should batch/deduplicate events.
- Cost: free.
- Keep `test_connection.sh` strictly read-only (`getMe`); never embed `TELEGRAM_BOT_TOKEN` in logs or URLs printed to stdout/stderr.
