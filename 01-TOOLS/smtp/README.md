# SMTP

> SMTP email connector used by CloudPulse to send uptime, latency, and budget alert notifications over TLS.

## When to use

Use this connector when operators want email alerts (or a secondary fallback channel alongside Telegram/Slack/Discord) delivered through an SMTP relay such as Gmail, Resend SMTP, Postmark, Amazon SES, or Mailgun.

## Setup

1. `cp .env.example .env && chmod 600 .env`
2. Fill in your SMTP host, port, TLS mode, and app password / API key (details in `CREDENTIALS.md`).
3. `./test_connection.sh` — opens a connection, negotiates TLS/STARTTLS, executes `EHLO`, and tests authentication when credentials are set (no email is sent). Should end with `OK — ...`.

## Scripts

| Script | What it does | Example |
| --- | --- | --- |
| `test_connection.sh` | Smoke-test: checks TCP/TLS handshake and optional SMTP AUTH using Python 3 stdlib without sending email. | `./test_connection.sh` |

## Operational notes

- Prefer `SMTP_SECURITY=starttls` (port `587`) or `SMTP_SECURITY=ssl` (port `465`). Avoid `none` outside isolated local dev relays (e.g. Mailpit).
- Most providers require dedicated app passwords or SMTP API tokens rather than interactive account passwords.
- Configure SPF, DKIM, and DMARC on the sending domain (`SMTP_FROM`) to prevent alerts from landing in spam.
- Rate limits and monthly free-tier quotas vary by provider.
