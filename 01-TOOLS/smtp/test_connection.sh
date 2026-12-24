#!/usr/bin/env bash
# Smoke-test of the connection to an SMTP server.
#
# Performs a read-only handshake (TCP + optional TLS/STARTTLS + EHLO + optional
# AUTH login) using Python 3 stdlib. Never sends an email. No parameters.
#
# Exit code: 0 if handshake and optional auth succeed, != 0 with safe detail on stderr.
#
# Usage:
#   ./test_connection.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_PATH="$SCRIPT_DIR/.env"

[ -f "$ENV_PATH" ] || { echo "ERROR: missing $ENV_PATH" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
source "$ENV_PATH"
set +a

: "${SMTP_HOST:?SMTP_HOST not set in $ENV_PATH}"
: "${SMTP_PORT:?SMTP_PORT not set in $ENV_PATH}"
SMTP_SECURITY="${SMTP_SECURITY:-starttls}"

python3 - <<'PY'
import os
import smtplib
import ssl
import sys

host = os.environ["SMTP_HOST"].strip()
port_raw = os.environ["SMTP_PORT"].strip()
security = os.environ.get("SMTP_SECURITY", "starttls").strip().lower()
username = os.environ.get("SMTP_USERNAME", "")
password = os.environ.get("SMTP_PASSWORD", "")

if not host:
    print("ERROR: SMTP_HOST is empty", file=sys.stderr)
    sys.exit(1)

try:
    port = int(port_raw)
    if not (1 <= port <= 65535):
        raise ValueError
except ValueError:
    print("ERROR: SMTP_PORT must be an integer between 1 and 65535", file=sys.stderr)
    sys.exit(1)

if security not in {"starttls", "ssl", "none"}:
    print("ERROR: SMTP_SECURITY must be one of: starttls, ssl, none", file=sys.stderr)
    sys.exit(1)

if bool(username) != bool(password):
    print("ERROR: SMTP_USERNAME and SMTP_PASSWORD must both be set or both be empty", file=sys.stderr)
    sys.exit(1)

timeout = 15
client = None
try:
    if security == "ssl":
        context = ssl.create_default_context()
        client = smtplib.SMTP_SSL(host, port, timeout=timeout, context=context)
        client.ehlo()
    else:
        client = smtplib.SMTP(host, port, timeout=timeout)
        client.ehlo()
        if security == "starttls":
            context = ssl.create_default_context()
            client.starttls(context=context)
            client.ehlo()

    auth_note = "no-auth"
    if username and password:
        client.login(username, password)
        auth_note = "authenticated"

    print(f"OK — SMTP server reachable ({host}:{port}, security={security}, {auth_note}).")
except smtplib.SMTPAuthenticationError as exc:
    print(f"ERROR: SMTP authentication failed (code={exc.smtp_code})", file=sys.stderr)
    sys.exit(1)
except smtplib.SMTPException as exc:
    print(f"ERROR: SMTP handshake failed: {type(exc).__name__}", file=sys.stderr)
    sys.exit(1)
except (OSError, ssl.SSLError) as exc:
    print(f"ERROR: SMTP connection failed: {type(exc).__name__}", file=sys.stderr)
    sys.exit(1)
finally:
    if client is not None:
        try:
            client.quit()
        except Exception:
            pass
PY
