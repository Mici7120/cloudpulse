# Credentials — SMTP

## Provider dashboard

- URL: `<provider dashboard URL, e.g. https://myaccount.google.com/apppasswords or relay console>`
- Account: `<owner email>`
- 2FA: `<yes/no — 2FA enabled on SMTP provider account>`

## Variables

| Variable | Type | Where to generate | Rotation |
| --- | --- | --- | --- |
| `SMTP_HOST` | config | Provider SMTP documentation (e.g. `smtp.gmail.com`, `smtp.resend.com`) | Static |
| `SMTP_PORT` | config | Usually `587` (`starttls`) or `465` (`ssl`) | Static |
| `SMTP_SECURITY` | config | `starttls`, `ssl`, or `none` (local dev only) | Static |
| `SMTP_USERNAME` | config/secret | Provider dashboard SMTP credential settings | Rotate with `SMTP_PASSWORD` |
| `SMTP_PASSWORD` | secret | App password or relay SMTP API key | Rotate every 90-180 days or immediately after exposure |
| `SMTP_FROM` | config | Verified sender address on your domain | Static |
| `SMTP_TO` | config | Default recipient alert address or distribution list | Changes when on-call target changes |

## Least-privilege guidance

- Create a dedicated SMTP credential scoped strictly to **sending** mail from the verified CloudPulse alert sender address.
- Do not store personal primary mailbox passwords in `.env`; always use an app-specific password or relay API key.

## Exceptions to the `<TOOL>_<VAR>` naming convention

None.

## If a credential leaks

1. Immediately revoke the leaked SMTP app password or API key in the provider dashboard.
2. Check provider sending logs for unauthorized outbound messages.
3. Update local `01-TOOLS/smtp/.env` (`chmod 600 .env`) or deployment env vars and redeploy if used by the backend.
4. Log the incident with a date in this file.
