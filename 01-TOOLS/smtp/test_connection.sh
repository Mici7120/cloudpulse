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

command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 is required" >&2; exit 1; }

load_env_safe() {
  local env_file="$1"
  shift
  local dump_file
  dump_file="$(mktemp)"
  if ! python3 - "$env_file" "$@" > "$dump_file" <<'PY'
import os
import stat
import sys

path = sys.argv[1]
allowed = set(sys.argv[2:])

if not os.path.lexists(path):
    print(f"ERROR: missing {path}", file=sys.stderr)
    sys.exit(1)

st = os.lstat(path)
if stat.S_ISLNK(st.st_mode):
    print(f"ERROR: {path} must not be a symlink", file=sys.stderr)
    sys.exit(1)
if not stat.S_ISREG(st.st_mode):
    print(f"ERROR: {path} must be a regular file", file=sys.stderr)
    sys.exit(1)
if st.st_uid != os.getuid():
    print(f"ERROR: {path} must be owned by the current user", file=sys.stderr)
    sys.exit(1)
if (st.st_mode & 0o077) != 0:
    print(f"ERROR: {path} permissions are too open (run: chmod 600 {path})", file=sys.stderr)
    sys.exit(1)

values: dict[str, str] = {}
with open(path, encoding="utf-8") as fh:
    for lineno, line in enumerate(fh, start=1):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if "=" not in stripped:
            print(f"ERROR: invalid line {lineno} in {path}", file=sys.stderr)
            sys.exit(1)
        key, val = stripped.split("=", 1)
        key = key.strip()
        if key not in allowed:
            continue
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        if "\x00" in val or "\r" in val or "\n" in val:
            print(f"ERROR: control character in {key}", file=sys.stderr)
            sys.exit(1)
        values[key] = val

for key in sys.argv[2:]:
    sys.stdout.buffer.write(f"{key}={values.get(key, '')}".encode("utf-8") + b"\0")
PY
  then
    rm -f "$dump_file"
    exit 1
  fi

  while IFS= read -r -d '' entry; do
    local key="${entry%%=*}"
    local val="${entry#*=}"
    printf -v "$key" '%s' "$val"
  done < "$dump_file"
  rm -f "$dump_file"
}

SMTP_HOST=""
SMTP_PORT=""
SMTP_SECURITY=""
SMTP_USERNAME=""
SMTP_PASSWORD=""
SMTP_FROM=""
SMTP_TO=""
load_env_safe "$ENV_PATH" SMTP_HOST SMTP_PORT SMTP_SECURITY SMTP_USERNAME SMTP_PASSWORD SMTP_FROM SMTP_TO

: "${SMTP_HOST:?SMTP_HOST not set in $ENV_PATH}"
: "${SMTP_PORT:?SMTP_PORT not set in $ENV_PATH}"
SMTP_SECURITY="${SMTP_SECURITY:-starttls}"

SMTP_HOST="$SMTP_HOST" \
SMTP_PORT="$SMTP_PORT" \
SMTP_SECURITY="$SMTP_SECURITY" \
SMTP_USERNAME="$SMTP_USERNAME" \
SMTP_PASSWORD="$SMTP_PASSWORD" \
SMTP_FROM="$SMTP_FROM" \
SMTP_TO="$SMTP_TO" \
python3 - <<'PY'
import os
import re
import smtplib
import ssl
import sys

host = os.environ["SMTP_HOST"].strip()
port_raw = os.environ["SMTP_PORT"].strip()
security = os.environ.get("SMTP_SECURITY", "starttls").strip().lower()
username = os.environ.get("SMTP_USERNAME", "").strip()
password = os.environ.get("SMTP_PASSWORD", "").strip()
sender = os.environ.get("SMTP_FROM", "").strip()
recipient = os.environ.get("SMTP_TO", "").strip()

if not host or any(ord(ch) <= 32 or ord(ch) == 127 for ch in host):
    print("ERROR: SMTP_HOST is empty or contains invalid characters", file=sys.stderr)
    sys.exit(1)

if not port_raw.isascii() or not port_raw.isdigit():
    print("ERROR: SMTP_PORT must be an integer between 1 and 65535", file=sys.stderr)
    sys.exit(1)

port = int(port_raw)
if not (1 <= port <= 65535):
    print("ERROR: SMTP_PORT must be an integer between 1 and 65535", file=sys.stderr)
    sys.exit(1)

if security not in {"starttls", "ssl", "none"}:
    print("ERROR: SMTP_SECURITY must be one of: starttls, ssl, none", file=sys.stderr)
    sys.exit(1)

if bool(username) != bool(password):
    print("ERROR: SMTP_USERNAME and SMTP_PASSWORD must both be set or both be empty", file=sys.stderr)
    sys.exit(1)

if security == "none":
    if host.lower() not in {"localhost", "127.0.0.1", "::1"}:
        print("ERROR: SMTP_SECURITY=none is only allowed for loopback hosts", file=sys.stderr)
        sys.exit(1)
    if username or password:
        print("ERROR: SMTP_SECURITY=none must not be used with SMTP authentication credentials", file=sys.stderr)
        sys.exit(1)

email_re = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
for label, addr in (("SMTP_FROM", sender), ("SMTP_TO", recipient)):
    if addr and not email_re.match(addr):
        print(f"ERROR: {label} format is invalid", file=sys.stderr)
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
