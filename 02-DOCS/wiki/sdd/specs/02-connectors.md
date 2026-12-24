---
type: spec
title: CloudPulse — Milestone 2: External Connectors Baseline (01-TOOLS)
description: Standardized external connector documentation, credential templates, and read-only connection smoke tests under 01-TOOLS/ for Telegram, GitHub, GCP Billing, AWS Budgets, SMTP, Slack, and Discord.
tags: [sdd, spec, milestone-2, connectors, 01-tools, tier-2]
timestamp: 2026-12-24T14:53:00Z
topic: sdd
status: approved
branch: feat/02-connectors
---

# Spec: 02-connectors — Conectores externos base en `01-TOOLS/`

## Problema & por qué

CloudPulse necesita integrar alertas de disponibilidad/latencia, registro de despliegues desde GitHub y avisos de presupuesto cloud. Hoy `01-TOOLS/` solo contiene la plantilla `_TEMPLATE/`, sin ninguna guía de credenciales, variables de entorno de ejemplo ni scripts de verificación de conexión por proveedor. Sin esta capa base estandarizada, cualquier integración posterior en el backend tendría que improvisar nombres de variables, permisos mínimos y pruebas manuales, incumpliendo el Principio 15 de la constitución.

## Qué pasa si no lo construimos

Si no se documentan ni estandarizan los conectores en `01-TOOLS/<provider>/`:
- Cada desarrollador inventará nombres de variables y flujos de rotación distintos.
- Aumenta el riesgo de filtrar credenciales reales o crear tokens con permisos excesivos.
- No existirá una forma rápida y de solo lectura de comprobar que las credenciales locales de un proveedor funcionan antes de escribir lógica en `backend/`.

## La alternativa más barata

La alternativa más barata sería añadir variables sueltas a `backend/.env.example` sin documentación ni scripts de smoke-test. Eso incumpliría los Principios 14 y 15 de `02-DOCS/wiki/sdd/constitution.md`, no ofrecería verificación independiente por proveedor y mezclaría secretos operativos con la configuración mínima del backend de Hito 1.

## Objetivos

1. Crear las 7 carpetas de conectores bajo `01-TOOLS/<provider>/` siguiendo la plantilla `01-TOOLS/_TEMPLATE/`:
   - `telegram` (alertas por Telegram Bot API)
   - `github` (registro de despliegues y webhooks de GitHub)
   - `gcp-billing` (presupuesto y facturación de Google Cloud)
   - `aws-budgets` (presupuesto y facturación de AWS)
   - `smtp` (alertas por correo electrónico vía SMTP)
   - `slack` (alertas por Slack Bot API / Incoming Webhook)
   - `discord` (alertas por Discord Webhook)
2. Incluir en cada conector: `README.md`, `CREDENTIALS.md`, `.env.example`, `.gitignore` y `test_connection.sh` ejecutable.
3. Garantizar que todo `test_connection.sh` realice únicamente comprobaciones seguras de solo lectura (sin enviar mensajes ni correos ni mutar recursos), valide variables obligatorias y nunca imprima secretos.
4. Mantener cero credenciales reales en Git y dejar documentados los permisos mínimos, límites operativos y procedimientos de rotación y revocación.

## Fuera de alcance

Queda explícitamente excluido de este hito:

- Código de integración en `backend/` (clientes HTTP de alertas, endpoints de webhooks, worker periódico o migraciones de base de datos).
- Cambios en `frontend/` o `docker-compose.yml`.
- Envío real de alertas, correos de prueba automáticos o creación de webhooks remotos desde `test_connection.sh`.
- Gestión de secretos en nube (Secret Manager, AWS Secrets Manager, Vault).
- Aprovisionamiento de proyectos cloud, cuentas de servicio o presupuestos reales.

## Usuarios & contexto

- **Operador / desarrollador de CloudPulse:** copia `.env.example` a `.env` con permisos `600`, rellena las credenciales según `CREDENTIALS.md` y ejecuta `./test_connection.sh` antes de integrar o depurar un proveedor.
- **Revisor de seguridad (Tier 2):** revisa que no haya secretos commiteados, que se soliciten permisos de solo lectura/mínimo privilegio y que los scripts sean seguros (sin fugas de tokens en stdout/stderr ni comandos destructivos).

## Qué podrá hacer el usuario

1. **Consultar guía operativa de cada proveedor (`README.md`)** — Entender para qué se usa el conector en CloudPulse, cómo configurarlo en local y sus límites/costes/consideraciones.
2. **Consultar mapa de credenciales y rotación (`CREDENTIALS.md`)** — Saber dónde generar cada clave, qué permisos mínimos otorgar, cómo rotarla y qué hacer si se filtra.
3. **Configurar entorno local aislado (`.env.example` + `.gitignore`)** — Copiar `.env.example` a `.env` (`chmod 600 .env`) sabiendo que `.env`, llaves JSON/PEM y salidas temporales quedan ignoradas por Git.
4. **Verificar conectividad de forma segura (`./test_connection.sh`)** — Ejecutar un smoke-test sin parámetros que confirma la validez de las credenciales en modo de solo lectura y termina con `OK — ...` (exit `0`) o error claro en `stderr` (exit `!= 0`).

## Qué resultado obtiene

Estructura final bajo `01-TOOLS/`:

| Proveedor | Directorio | Variables principales (`<TOOL>_<VAR>`) | Smoke-test de solo lectura (`test_connection.sh`) |
| --- | --- | --- | --- |
| Telegram | `01-TOOLS/telegram/` | `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` (opcional) | `GET https://api.telegram.org/bot<TOKEN>/getMe` |
| GitHub | `01-TOOLS/github/` | `GITHUB_TOKEN`, `GITHUB_OWNER`, `GITHUB_REPO`, `GITHUB_WEBHOOK_SECRET` | `GET https://api.github.com/repos/<OWNER>/<REPO>` (ambos definidos) o `/user` (ambos vacíos) |
| GCP Billing | `01-TOOLS/gcp-billing/` | `GCP_BILLING_ACCOUNT_ID`, `GCP_PROJECT_ID`, `GCP_ACCESS_TOKEN`, `GCP_CREDENTIALS_FILE` (reservada para backend/ADC) | `GET https://cloudbilling.googleapis.com/v1/billingAccounts/<ID>` (`GCP_ACCESS_TOKEN` o sesión local `gcloud`) |
| AWS Budgets | `01-TOOLS/aws-budgets/` | `AWS_ACCOUNT_ID`, `AWS_REGION`, `AWS_PROFILE`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | `aws sts get-caller-identity` y `aws budgets describe-budgets --account-id <ID> --max-results 1` |
| SMTP | `01-TOOLS/smtp/` | `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURITY`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM`, `SMTP_TO` | Conexión TCP + handshake TLS/STARTTLS + `EHLO` + autenticación opcional (sin `DATA` ni envío de correo) |
| Slack | `01-TOOLS/slack/` | `SLACK_BOT_TOKEN` (`xoxb-...`), `SLACK_CHANNEL_ID`, `SLACK_WEBHOOK_URL` | `POST https://slack.com/api/auth.test` con `SLACK_BOT_TOKEN`; si solo hay `SLACK_WEBHOOK_URL`, valida formato HTTPS estricto sin enviar mensajes |
| Discord | `01-TOOLS/discord/` | `DISCORD_WEBHOOK_URL` | `GET <DISCORD_WEBHOOK_URL>` (devuelve metadatos JSON del webhook sin publicar mensajes) |

Nota de seguridad para los scripts `test_connection.sh`: ninguno usa `source` ni `set -a`; todos leen `.env` mediante un parser estricto en Python (rechaza symlinks, propietarios distintos al usuario actual y permisos abiertos de grupo/otros distintos de `0600`/`0400`), usan `curl -q --proto '=https' -K -` pasando secretos por `stdin` y nunca imprimen tokens ni URLs secretas.

## Qué debe respetar

Según `02-DOCS/wiki/sdd/constitution.md` (v1.0.0) y `.rsc-risk.json`:

1. **Fronteras del repositorio (Principio 9):** todos los archivos del conector viven exclusivamente en `01-TOOLS/<provider>/`; la documentación de gobernanza vive en `02-DOCS/wiki/`. No se modifica `backend/` ni `frontend/`.
2. **Higiene de secretos (Principio 14):** cero secretos, tokens, correos personales reales o archivos `.env` commiteados. Cada `.env.example` contiene únicamente placeholders descriptivos. Cada `.gitignore` ignora `.env`, `.env.*` (`!.env.example`), `keys/`, `out/`, `*.pem`, `*.key`, `*.pfx`, `*.der` y claves/JSON locales (más `*.csv` en `aws-budgets`).
3. **Estándar de conectores (Principio 15):** cada proveedor incluye `README.md`, `CREDENTIALS.md`, `.env.example`, `.gitignore` y `test_connection.sh` ejecutable.
4. **Riesgo Tier 2 y gobernanza (Principios 11, 12, 13, 16):** `^01-TOOLS/` está clasificado como **Tier 2** en `.rsc-risk.json`; requiere `spec`, rama dedicada (`feat/02-connectors`), Pull Request, revisión humana explícita antes de merge, Conventional Commits en inglés sin emojis y autoría humana únicamente.
5. **Solo lectura y no exposición de secretos en scripts:** todos los `test_connection.sh` usan `set -euo pipefail`, parsean `.env` sin evaluación shell, omiten valores sensibles en logs/errores y no producen efectos secundarios externos.

## Cómo lo demuestra

La verificación de este hito se demuestra con:

1. **Completitud estructural:** los 7 directorios contienen los 5 archivos requeridos y `test_connection.sh` tiene bit de ejecución (`+x`).
2. **Validación estática de scripts:** `bash -n` sobre todos los `test_connection.sh` y `ast.parse` sobre todos los heredocs embebidos de Python 3 (`shellcheck` se registra si está instalado).
3. **Pruebas de fallo seguro de `.env`:** ejecutar cada `./test_connection.sh` sin `.env`, con symlink y con permisos `0644`, comprobando exit code `!= 0`.
4. **Pruebas con mocks locales (`curl`/`aws`/`gcloud` stubbed y SMTP loopback):** verificar rutas exitosas, errores HTTP `4xx`, fallo de red (`curl rc=6`), JSON no objeto (`[]`), respuesta `200 {}` incompleta, `account mismatch`, `SMTP_SECURITY=none` bloqueado fuera de loopback/con auth y ausencia de sentinelas secretos en `stdout`/`stderr`.
5. **Higiene de secretos y `spec gate`:** inspección de `git status` / `git diff` confirmando cero `.env` ni secretos reales, más ejecución exacta de `npx --yes @ericrisco/rsc@4.1.8 spec gate --branch-check --repo . --branch feat/02-connectors` con resultado `RSC_BRANCH_CHECK_PASS`.

## Comportamiento

- **Falta de `.env`, symlink, propietario incorrecto o permisos abiertos:** el script imprime `ERROR:` en `stderr` y sale con código `1`.
- **Variable obligatoria ausente o vacía:** falla de inmediato (`:?` en conectores de variables obligatorias; comprobación explícita en Slack porque admite `SLACK_BOT_TOKEN` o `SLACK_WEBHOOK_URL`).
- **Formato inválido en URLs, tokens, IDs o campos:** `telegram`, `github`, `gcp-billing`, `aws-budgets`, `smtp`, `slack` y `discord` validan sus entradas antes de abrir conexión de red (`GITHUB_OWNER`/`GITHUB_REPO` emparejados y sin `.`/`..`; `AWS_REGION`, `AWS_PROFILE` y par de claves estáticas; `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURITY`, `SMTP_FROM`/`SMTP_TO`, bloqueo de `none` con auth o fuera de loopback; `SLACK_BOT_TOKEN` restringido a `xoxb-`).
- **Respuesta HTTP/API o CLI de error:** el script captura el código de salida real de `curl`/`aws`/`gcloud`, valida que el JSON sea un objeto `dict` con los campos de identidad esperados, sanitiza caracteres de control y falla con código `!= 0` sin eco de secretos.
- **Slack con solo webhook:** como los Incoming Webhooks de Slack no ofrecen un endpoint `GET` de solo lectura sin enviar un mensaje al canal, el script valida estrictamente el esquema/host/ruta y avisa explícitamente que la validación real requiere `SLACK_BOT_TOKEN`.
- **Éxito:** termina con código `0` y una línea final con prefijo `OK — ...` sin exponer secretos.

## Criterios de aceptación

1. **Los 7 conectores creados según plantilla**
   - Given la plantilla `01-TOOLS/_TEMPLATE/`
   - When se inspecciona `01-TOOLS/`
   - Then existen `telegram`, `github`, `gcp-billing`, `aws-budgets`, `smtp`, `slack` y `discord`, cada uno con `README.md`, `CREDENTIALS.md`, `.env.example`, `.gitignore` y `test_connection.sh` con permiso `+x`.

2. **Sintaxis válida en Bash y Python embebido**
   - Given todos los `01-TOOLS/<provider>/test_connection.sh`
   - When se ejecuta `bash -n` y `ast.parse` sobre cada bloque `python3 <<'PY'`
   - Then todos terminan con código de salida `0`.

3. **Fallo seguro con `.env` ausente, symlink o permisos abiertos**
   - Given un entorno sin `.env`, con symlink `.env` o con `.env` en modo `0644`
   - When se ejecuta cada `01-TOOLS/<provider>/test_connection.sh`
   - Then todos salen con código `1` y reportan el motivo en `stderr`.

4. **Solo lectura, manejo de errores y cero fugas de secretos**
   - Given pruebas locales con stubs de `curl`, `aws`, `gcloud` y servidor SMTP loopback usando tokens sentinela
   - When se ejecutan casos de éxito, error HTTP `401`, fallo de red (`rc=6`), JSON inválido (`[]` / `{}`), mismatch de cuenta AWS y `SMTP_SECURITY=none` inseguro
   - Then los códigos de salida coinciden con lo esperado y ningún token sentinela aparece en `stdout` ni `stderr`.

5. **Documentación operativa y de mínimo privilegio completa**
   - Given cada `README.md` y `CREDENTIALS.md`
   - When se comprueban sus secciones requeridas
   - Then todos incluyen `When to use`, `Setup` (con `install -m 600`), `Scripts`, `Operational notes`, `Provider dashboard`, tabla `Variables`, `Least-privilege guidance` y `If a credential leaks` (con `roles/serviceusage.serviceUsageConsumer` en GCP y `budgets:ViewBudget` como única acción IAM de Budgets en AWS).

6. **Puerta `spec gate` en verde**
   - Given la rama `feat/02-connectors`
   - When se ejecuta `npx --yes @ericrisco/rsc@4.1.8 spec gate --branch-check --repo . --branch feat/02-connectors`
   - Then devuelve código `0` y salida `RSC_BRANCH_CHECK_PASS`.

## Puntos a clarificar

- **suposición tomada** — El alcance de este hito se limita a `01-TOOLS/<provider>/` y esta `spec`, dejando la integración en `backend/` para un hito posterior (decisión explícita del owner).
- **suposición tomada** — Se incluyen tanto `gcp-billing` como `aws-budgets` para presupuesto cloud (decisión explícita del owner).
- **suposición tomada** — Se incluyen los tres canales adicionales: `smtp`, `slack` y `discord` (decisión explícita del owner).
- **suposición tomada** — Todos los `test_connection.sh` operan en modo estrictamente de solo lectura y sin parámetros (coherente con `01-TOOLS/_TEMPLATE/test_connection.sh`); en Slack, si solo se define `SLACK_WEBHOOK_URL` sin `SLACK_BOT_TOKEN`, se valida el formato HTTPS sin emitir mensajes al canal. *Estado:* validada al aprobar la spec.
- **suposición tomada** — Para `smtp`, `test_connection.sh` usa la biblioteca estándar de Python 3 (`smtplib`, `ssl`) porque no requiere dependencias externas y evita enviar correos (`EHLO` + TLS + `login` opcional). *Base:* Python 3.12+ ya es parte del stack canon.
- **suposición tomada** — Para `github`, el nombre de variable estándar es `GITHUB_TOKEN` (con `GITHUB_OWNER`, `GITHUB_REPO` opcional y `GITHUB_WEBHOOK_SECRET`), documentando explícitamente la compatibilidad con tokens fine-grained de solo lectura.
- **decisión diferida** — Implementación de clientes de alertas, endpoints de webhooks (verificación HMAC de GitHub, deduplicación, retries), worker de pings con filtrado SSRF post-DNS y persistencia en PostgreSQL quedan para hitos posteriores.

## Clarifications

- `2026-12-24` — **Q1 (Proveedores a incluir):** Selección inicial -> **Decisión:** incluir Telegram, GitHub, presupuesto cloud (GCP y AWS) y canales adicionales (SMTP, Slack y Discord). **Por qué:** el owner solicitó los 7 conectores como base estandarizada antes de cablear el backend.
- `2026-12-24` — **Q2 (Alcance):** Solo `01-TOOLS/` + `spec` vs integración en `backend/` -> **Decisión:** primero solo `01-TOOLS/<provider>/` + `spec`. **Por qué:** reduce el riesgo del PR Tier 2 y valida contratos de credenciales antes de escribir lógica de negocio.
- `2026-12-24` — **Q3 (Rama):** `main` cerrada -> **Decisión:** trabajar en `feat/02-connectors` y abrir PR. **Por qué:** cumple Principio 12 y CI Spec Gate.
