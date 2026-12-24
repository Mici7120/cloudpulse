---
type: review
title: CloudPulse — Closing Review: 02-connectors
description: Tier 2 3-lens review (correctness, security, tests) and Round 1 remediation for Milestone 2 external connectors.
tags: [sdd, review, milestone-2, tier-2, connectors]
timestamp: 2026-12-24T15:02:00Z
topic: sdd
status: pass
spec: 02-DOCS/wiki/sdd/specs/02-connectors.md
branch: feat/02-connectors
---

# Closing Review: 02-connectors

1 finding: 0 blockers, 1 warning (deferred), 0 nits

## Tier 2 Panel History (Round 1 -> Closing)

| Lens | Reported (Round 1) | Confirmed & Fixed | Deferred / Decided |
| --- | --- | --- | --- |
| `correctness` | 0 blockers, 4 warnings, 3 nits | 7 | 0 |
| `security` | 0 blockers, 6 warnings, 6 nits | 12 | 0 |
| `tests` | 0 blockers, 7 warnings, 7 nits | 13 | 1 (`CI connectors-smoke` job -> deferred to avoid expanding PR #6 into `.github/workflows/`) |

## Key Remediations Verified

1. **Safe `.env` loader (all 7 scripts):** Removed `source "$ENV_PATH"` and `set -a`. Added strict Python parser enforcing non-symlink, regular file, current-user ownership, no group/other permissions (`0600`/`0400`), allowlisted keys only, and zero shell expansion. Uses a `0600` temp file (avoiding Bash `$(...)` NUL stripping caught during mock testing) and exports only explicit vars for `smtp` and `aws-budgets`.
2. **`curl` hardening and exit handling (5 scripts):** Dropped `|| echo "000"` (which produced `000000` and made network-error detection dead code), captured `CURL_RC` directly, added `command -v curl`/`python3` prechecks, added `-q --proto '=https'`, and added `EXIT INT TERM` traps.
3. **Strict JSON & identity checks (6 scripts):** Wrapped `json.load` in `try/except`, enforced `isinstance(payload, dict)` and nested dict checks, required identity fields on HTTP `200` (eliminating `200 {}` false positives), and stripped control characters before printing API messages.
4. **Provider-specific fixes:**
   - `github`: paired `GITHUB_OWNER`/`GITHUB_REPO`, rejected `.`/`..`, allowlisted token characters, aligned PAT scope names in `CREDENTIALS.md`.
   - `gcp-billing`: rejected empty `gcloud` token, allowlisted token characters, marked `GCP_CREDENTIALS_FILE` as reserved for backend/ADC across docs/spec, added `roles/serviceusage.serviceUsageConsumer` for `X-Goog-User-Project`.
   - `aws-budgets`: removed nonexistent `budgets:DescribeBudgets`/`budgets:ListBudgets` actions from `CREDENTIALS.md` (keeping `budgets:ViewBudget`), validated `AWS_REGION`/`AWS_PROFILE`/static key pairs, and moved JSON parsing from `sys.argv` to `0600` temp files (fixing the pipe+heredoc stdin conflict caught during mock testing).
   - `smtp`: blocked `SMTP_SECURITY=none` on non-loopback hosts or when credentials are set, validated `SMTP_HOST`, ASCII `SMTP_PORT`, stripped `SMTP_USERNAME`/`SMTP_PASSWORD` pairing, and `SMTP_FROM`/`SMTP_TO` format.
   - `slack`: restricted `SLACK_BOT_TOKEN` to `xoxb-` bot tokens (least privilege).
   - `telegram`: marked `TELEGRAM_CHAT_ID` optional in `CREDENTIALS.md`.
5. **Repo & doc hygiene:** Added `*.pem`, `*.key`, `*.pfx`, `*.der` (plus `.env.*` / `!.env.example` per connector and `*.csv` in `aws-budgets`) to `.gitignore`; replaced `cp && chmod 600` with `install -m 600 .env.example .env` in all 7 `README.md` files; aligned `02-connectors.md` acceptance criteria to binary checks.

## Deferred Item

- **[warning — deferred]** Add a CI `connectors-smoke` job in `.github/workflows/ci-spec-gate.yml` (out of scope for PR #6 to keep the `connectors` Tier 2 PR separate from `ci` workflow changes). Tracked for follow-up.
