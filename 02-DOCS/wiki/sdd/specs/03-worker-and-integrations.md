---
type: spec
title: CloudPulse — Milestone 3: Ping Worker, Alerting, GitHub Webhooks, and Budget Checks
description: Backend integration spec connecting Milestone 1 monitors and auth with Milestone 2 external connectors (Telegram, Slack, Discord, SMTP, GitHub webhooks, GCP Billing, and AWS Budgets), including post-DNS SSRF protection and reversible migrations.
tags: [sdd, spec, milestone-3, backend, worker, webhooks, alerts, ssrf, tier-2]
timestamp: 2026-12-24T15:03:00Z
topic: sdd
status: draft
branch: feat/03-worker-and-integrations
---

# Spec: 03-worker-and-integrations — Worker de pings, alertas, webhooks de GitHub y chequeos de presupuesto

## Problema & por qué

Con Hito 1 (`01-auth-and-monitors`) CloudPulse ya persiste usuarios y monitores HTTP aislados por cuenta, y con Hito 2 (`02-connectors`) ya existen las plantillas y smoke-tests de los 7 conectores externos bajo `01-TOOLS/`. Sin embargo, hoy el backend todavía no ejecuta chequeos periódicos de disponibilidad/latencia, no despacha alertas ante caídas o anomalías, no ingesta despliegues desde GitHub y no evalúa umbrales de presupuesto cloud. Además, la decisión arquitectónica del `2026-11-23` obliga a implementar filtrado SSRF post-DNS antes de realizar la primera petición HTTP saliente.

## Qué pasa si no lo construimos

Si no se construye esta integración en `backend/`:
- Los monitores almacenados en PostgreSQL son meros registros inertes sin historial de uptime ni latencia.
- Los operadores no reciben notificaciones por Telegram, Slack, Discord ni SMTP cuando un servicio cae.
- No hay correlación entre incidencias de latencia/disponibilidad y despliegues de GitHub ni alertas tempranas de gasto cloud (GCP/AWS).
- Cualquier futura ejecución de URLs de monitor sin el guard SSRF post-DNS dejaría expuesta la red interna y los endpoints de metadatos cloud (`169.254.169.254`).

## La alternativa más barata

La alternativa más barata sería ejecutar scripts cron independientes que llamen a `curl` sobre las URLs de PostgreSQL y reutilicen `01-TOOLS/*/test_connection.sh`. Eso no cubre la gestión de estados/transiciones, la deduplicación de alertas, la verificación HMAC de webhooks de GitHub, la protección SSRF ante DNS rebinding ni la API autenticada para el futuro frontend en Next.js.

## Objetivos

1. Implementar el **worker periódico de pings HTTP** en `backend/` con protección **SSRF post-DNS** (`ALLOW_PRIVATE_MONITOR_URLS=false` por defecto) y registro de resultados en `monitor_checks`.
2. Implementar la capa unificada de **alertas salientes** con adaptadores para `telegram`, `slack`, `discord` y `smtp` (reutilizando los nombres exactos de variables definidos en `01-TOOLS/`), con deduplicación/cooldown y registro en `alert_events`.
3. Implementar la recepción segura de **webhooks de GitHub** (`POST /webhooks/github`) con verificación HMAC-SHA256 en tiempo constante, límite de tamaño, idempotencia por delivery ID y persistencia en `deployments`.
4. Implementar el servicio/job de lectura de **presupuesto cloud** (`gcp-billing` y `aws-budgets`, desactivado limpiamente si faltan credenciales) con persistencia en `budget_snapshots` y alertas por umbral.
5. Exponer endpoints autenticados de consulta (aislados por `owner_id`) y una migración Alembic reversible (`0002_...`).

## Fuera de alcance

Queda explícitamente excluido de este hito:

- Frontend en Next.js (`frontend/`).
- Modificación de `01-TOOLS/` (ya cubierto en Hito 2).
- Creación automática de recursos cloud, presupuestos o webhooks remotos.
- Colas distribuidas externas (Celery/Redis/RabbitMQ/Kafka); Hito 3 corre como loop/worker async en proceso o subcomando Python dentro de `backend/` usando PostgreSQL.
- Canales de alerta configurables dinámicamente por cada usuario desde DB (las credenciales iniciales provienen de variables de entorno globales en `backend/.env`; ver `Puntos a clarificar`).
- Reintentos distribuidos con dead-letter queue externa o escalamiento on-call multi-nivel.

## Usuarios & contexto

- **Operador autenticado:** consulta el historial de checks de sus monitores, los despliegues ingeridos, los eventos de alerta y los snapshots de presupuesto usando su JWT actual.
- **GitHub (emisor externo de webhook):** envía eventos `ping`, `deployment` o `deployment_status` firmados con `X-Hub-Signature-256` hacia `POST /webhooks/github`.
- **Worker / scheduler de CloudPulse:** proceso backend que ejecuta chequeos HTTP seguros sobre monitores activos (`is_active = true`), evalúa umbrales de latencia/presupuesto y despacha alertas.

## Qué podrá hacer el usuario

1. **Consultar historial de checks (`GET /monitors/{monitor_id}/checks`)** — Un usuario autenticado puede consultar paginados (`limit`, `offset`) los resultados de ping (`status_code`, `latency_ms`, `is_up`, `error_reason`, `checked_at`) de sus propios monitores.
2. **Recibir alertas automáticas** — Ante una transición `UP -> DOWN`, recuperación `DOWN -> UP`, anomalía de latencia (superar `LATENCY_ALERT_THRESHOLD_MS`) o cruce de umbral de presupuesto (`BUDGET_ALERT_THRESHOLD_PCT`), CloudPulse despacha una alerta en todos los canales configurados (`telegram`, `slack`, `discord`, `smtp`) respetando cooldown/deduplicación.
3. **Consultar eventos de alerta (`GET /alerts`)** — Un usuario autenticado puede revisar paginados los envíos de alerta (`channel`, `event_type`, `status`, `created_at`) de sus recursos.
4. **Ingestar despliegues desde GitHub (`POST /webhooks/github`)** — GitHub envía eventos firmados y CloudPulse verifica `X-Hub-Signature-256`, evita duplicados y persiste el despliegue.
5. **Consultar despliegues (`GET /deployments`)** — Un usuario autenticado puede listar paginados los despliegues asociados a su cuenta.
6. **Consultar snapshots de presupuesto (`GET /budgets/snapshots`)** — Un usuario autenticado puede ver el último estado leído de presupuestos GCP/AWS y si cruzó el umbral configurado.

## Qué resultado obtiene

### 1. Nuevas tablas en PostgreSQL (migración reversible `0002_worker_and_integrations.py`)

- `monitor_checks`: `id` (UUID PK), `monitor_id` (UUID FK `monitors.id` ON DELETE CASCADE, indexado), `status_code` (int nullable), `latency_ms` (int nullable), `is_up` (bool), `error_reason` (varchar(255) nullable), `checked_at` (timestamptz, indexado).
- `deployments`: `id` (UUID PK), `owner_id` (UUID FK `users.id` ON DELETE CASCADE, indexado), `provider` (varchar(32), default `github`), `repo_full_name` (varchar(255)), `external_id` (varchar(128)), `delivery_id` (varchar(128) unique), `environment` (varchar(120) nullable), `ref` (varchar(255) nullable), `commit_sha` (varchar(64) nullable), `status` (varchar(64)), `deployed_at` (timestamptz), `created_at` (timestamptz).
- `alert_events`: `id` (UUID PK), `owner_id` (UUID FK `users.id` ON DELETE CASCADE, indexado), `monitor_id` (UUID nullable FK `monitors.id` ON DELETE SET NULL), `channel` (varchar(32)), `event_type` (varchar(32)), `status` (varchar(32): `sent` | `failed` | `suppressed`), `dedup_key` (varchar(255), indexado), `error_detail` (varchar(255) nullable), `created_at` (timestamptz).
- `budget_snapshots`: `id` (UUID PK), `owner_id` (UUID FK `users.id` ON DELETE CASCADE, indexado), `provider` (varchar(16): `gcp` | `aws`), `account_ref` (varchar(128)), `budget_name` (varchar(255)), `limit_amount` (numeric(14,2)), `spent_amount` (numeric(14,2)), `currency` (varchar(8)), `utilization_pct` (numeric(6,2)), `recorded_at` (timestamptz).

### 2. Contratos HTTP nuevos (sobre de error `{"detail", "code"}` consistente con Hito 1)

- `GET /monitors/{monitor_id}/checks?limit=50&offset=0` — `200 OK` (JWT requerido; `404 MONITOR_NOT_FOUND` si no existe o pertenece a otro usuario).
- `GET /deployments?limit=50&offset=0` — `200 OK` (JWT requerido; filtrado estricto por `owner_id`).
- `GET /alerts?limit=50&offset=0` — `200 OK` (JWT requerido; filtrado estricto por `owner_id`).
- `GET /budgets/snapshots?limit=50&offset=0` — `200 OK` (JWT requerido; filtrado estricto por `owner_id`).
- `POST /webhooks/github` — Público con firma HMAC obligatoria:
  - `ping` válido: `200 OK` con `{"status": "ok", "event": "ping"}`.
  - `deployment` / `deployment_status` válido: `202 Accepted` con `{"status": "accepted", "duplicate": false}` (o `duplicate: true` si `X-GitHub-Delivery` ya fue procesado).
  - Firma ausente o inválida: `401 Unauthorized` con `{"detail": "Invalid webhook signature", "code": "INVALID_WEBHOOK_SIGNATURE"}`.
  - Secret no configurado en el servidor: `503 Service Unavailable` con `{"detail": "GitHub webhook is not configured", "code": "WEBHOOK_NOT_CONFIGURED"}`.
  - Cuerpo > `WEBHOOK_MAX_BODY_BYTES` (default `1048576`): `413 Payload Too Large` con `{"detail": "Payload too large", "code": "PAYLOAD_TOO_LARGE"}`.
  - Evento no soportado: `202 Accepted` con `{"status": "ignored", "event": "<name>"}` (sin fallar la entrega).

### 3. Variables de entorno en `backend/.env.example` (alineadas con `01-TOOLS/`)

- Worker y SSRF: `ALLOW_PRIVATE_MONITOR_URLS=false`, `PING_TIMEOUT_SECONDS=10`, `PING_MAX_CONCURRENCY=10`, `PING_MAX_REDIRECTS=3`, `LATENCY_ALERT_THRESHOLD_MS=2000`, `ALERT_COOLDOWN_SECONDS=300`, `WORKER_POLL_INTERVAL_SECONDS=15`.
- Webhook: `GITHUB_WEBHOOK_SECRET`, `GITHUB_WEBHOOK_OWNER_EMAIL` (mapeo inicial de propietario; ver `Puntos a clarificar`), `WEBHOOK_MAX_BODY_BYTES=1048576`.
- Alertas (todas opcionales; un canal se habilita solo si sus variables obligatorias están presentes):
  - Telegram: `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`
  - Slack: `SLACK_BOT_TOKEN` + `SLACK_CHANNEL_ID` o `SLACK_WEBHOOK_URL`
  - Discord: `DISCORD_WEBHOOK_URL`
  - SMTP: `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURITY`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM`, `SMTP_TO`
- Presupuesto cloud (opcionales):
  - `BUDGET_ALERT_THRESHOLD_PCT=80`
  - GCP: `GCP_BILLING_ACCOUNT_ID`, `GCP_PROJECT_ID`, `GCP_ACCESS_TOKEN` / ADC
  - AWS: `AWS_ACCOUNT_ID`, `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`

## Qué debe respetar

Según `02-DOCS/wiki/sdd/constitution.md` (v1.0.0), `02-DOCS/wiki/sdd/REVIEW.md` y la decisión del `2026-11-23`:

1. **Stack canon (Principios 1, 2, 5):** Python 3.12+, FastAPI, SQLAlchemy 2.x, Alembic, PostgreSQL y lockfile `backend/uv.lock` actualizado (p. ej. `httpx` como dependencia de runtime si se adopta para el worker/clientes).
2. **Migraciones reversibles (Principio 2):** `0002_worker_and_integrations.py` con `upgrade()` y `downgrade()` probados (`upgrade -> downgrade -> upgrade`).
3. **Calidad, tipado estricto y TDD (Principios 6, 7, 8):** Ruff check/format limpio, `mypy` estricto sin errores, TDD estricto con `pytest` y cobertura >= 80% en código nuevo/modificado.
4. **SSRF post-DNS (Decisión `2026-11-23`):** antes de abrir cada socket/petición (y tras cada redirect HTTP), resolver DNS y bloquear IPs loopback (`127.0.0.0/8`, `::1`), RFC1918 (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`), link-local/metadata (`169.254.0.0/16`, `fe80::/10`), multicast, reservadas y `0.0.0.0/8` / `::` cuando `ALLOW_PRIVATE_MONITOR_URLS=false` (default). Conectar fijando la IP validada o validando en el transporte para evitar DNS rebinding.
5. **Seguridad de webhooks y secretos (Principios 14, 16):** HMAC-SHA256 con `hmac.compare_digest` sobre el cuerpo bruto (`raw bytes`), sin loguear tokens/firmas/cuerpos sensibles; `SecretStr` para secretos en `Settings`; cero secretos reales en Git.
6. **Aislamiento multiusuario y contratos (Principio 10):** todos los endpoints autenticados filtran por `owner_id == current_user.id` y devuelven `{"detail", "code"}` en errores.
7. **Riesgo Tier 2 y gobernanza (Principios 11, 12, 13, 16):** al tocar `backend/alembic/`, webhooks, cliente HTTP saliente y manejo de secretos, el hito es **Tier 2** y requiere panel de revisión de 3 lentes y aprobación humana explícita antes de merge.

## Cómo lo demuestra

1. **Suite `pytest` con TDD y >= 80% cobertura:**
   - Tests unitarios del guard SSRF post-DNS (IPs públicas permitidas, `127.0.0.1`, `10.x`, `172.16.x`, `192.168.x`, `169.254.169.254`, `::1`, DNS rebinding / redirect hacia IP privada bloqueado, override con `ALLOW_PRIVATE_MONITOR_URLS=true`).
   - Tests del worker con transporte HTTP simulado (`httpx.MockTransport`): transición `UP -> DOWN`, `DOWN -> UP`, anomalía de latencia, timeout, persistencia en `monitor_checks` y deduplicación/cooldown en `alert_events`.
   - Tests de adaptadores `telegram`, `slack`, `discord` y `smtp` (con mocks/loopback) comprobando fallo aislado (si un canal falla, los demás se envían) y cero fugas de secretos en logs/`error_detail`.
   - Tests de `POST /webhooks/github`: firma válida (`ping`, `deployment`, `deployment_status`), firma ausente/inválida (`401`), delivery duplicado (idempotente), secreto ausente (`503`), cuerpo > límite (`413`), evento desconocido (`ignored`).
   - Tests de `budget_snapshots` y umbrales con respuestas simuladas de GCP Billing y AWS Budgets.
   - Tests de aislamiento estricto entre Usuario A y Usuario B en todos los endpoints `GET` nuevos.
2. **Migración reversible verificada:** `tests/test_migrations.py` y CLI (`alembic upgrade head && alembic downgrade -1 && alembic upgrade head`).
3. **Calidad estática y CI:** `ruff check .`, `ruff format --check .`, `mypy app tests`, `pytest --cov=app --cov-fail-under=80` y `rsc spec gate --branch-check` en verde.

## Comportamiento

- **Fallo de canal de alerta:** nunca revierte un `monitor_check` ya guardado ni impide el envío al resto de canales habilitados; registra una fila en `alert_events` con `status="failed"` y motivo sanitizado sin secretos.
- **Deduplicación / cooldown:** usa `dedup_key` (ej. `<monitor_id>:<event_type>:<channel>`); si existe un evento `sent` dentro de `ALERT_COOLDOWN_SECONDS`, registra `suppressed` o evita reenviar. Las transiciones `UP -> DOWN` y `DOWN -> UP` siempre se notifican una vez por transición.
- **Monitor pausado (`is_active=false`):** el worker lo omite.
- **Redirect HTTP:** el worker desactiva `follow_redirects` automático y ejecuta saltos manuales (máx. `PING_MAX_REDIRECTS`), revalidando esquema `http/https` y guard SSRF en cada destino.
- **Credenciales ausentes:** si un conector (alertas o presupuesto) no tiene sus variables configuradas, el backend arranca normalmente y omite ese canal/proveedor sin crashear.
- **Webhook idempotente:** `X-GitHub-Delivery` único en `deployments.delivery_id`; si un reenvío repite ese ID, devuelve `202` con `duplicate: true` sin insertar una segunda fila.

## Criterios de aceptación

1. **Migración reversible `0002`**
   - Given una base de datos en `0001_initial`
   - When se ejecuta `alembic upgrade head`, `alembic downgrade 0001_initial` y `alembic upgrade head`
   - Then las tablas `monitor_checks`, `deployments`, `alert_events` y `budget_snapshots` (con sus índices y FKs) se crean y eliminan limpiamente.

2. **Protección SSRF post-DNS activa por defecto**
   - Given `ALLOW_PRIVATE_MONITOR_URLS=false`
   - When el worker intenta chequear una URL que resuelve a loopback, RFC1918, `169.254.169.254`, `::1` o redirige hacia ella
   - Then no emite conexión TCP a la IP prohibida, guarda `is_up=false` con `error_reason="SSRF_BLOCKED"` y no filtra detalles internos.

3. **Ciclo completo de ping, latencia y alertas con aislamiento de fallos**
   - Given un monitor activo y múltiples canales habilitados (por ejemplo, Telegram y Slack)
   - When el monitor pasa de `UP` a `DOWN` o supera `LATENCY_ALERT_THRESHOLD_MS`, y uno de los canales devuelve error HTTP `500`
   - Then se guarda `monitor_check`, el canal sano envía la alerta (`status="sent"`), el canal fallido registra `status="failed"` sin secretos y una segunda ejecución inmediata dentro de cooldown no duplica el envío.

4. **Verificación HMAC e idempotencia en `POST /webhooks/github`**
   - Given `GITHUB_WEBHOOK_SECRET` configurado y un usuario propietario válido
   - When llegan peticiones sin firma o con firma alterada -> `401 INVALID_WEBHOOK_SIGNATURE`; firma válida con payload de `deployment_status` -> `202` y fila en `deployments`; mismo `X-GitHub-Delivery` repetido -> `202` con `duplicate: true` sin duplicar fila.

5. **Consultas autenticadas aisladas por usuario**
   - Given registros de Usuario A y Usuario B en `monitor_checks`, `deployments`, `alert_events` y `budget_snapshots`
   - When Usuario B consulta los endpoints `GET`
   - Then solo recibe sus propios registros (y `404 MONITOR_NOT_FOUND` para checks de monitores de Usuario A).

6. **Presupuesto cloud opcional y umbral de alerta**
   - Given un adaptador mock de GCP Billing o AWS Budgets con `utilization_pct >= BUDGET_ALERT_THRESHOLD_PCT`
   - When se ejecuta el chequeo de presupuestos
   - Then persiste el snapshot en `budget_snapshots` y dispara alerta `event_type="budget"`; si las credenciales no están definidas, el chequeo se omite sin error.

7. **Calidad, cobertura y seguridad**
   - Given los cambios de Hito 3
   - When se ejecutan `ruff check .`, `ruff format --check .`, `mypy app tests` y `pytest --cov=app --cov-fail-under=80`
   - Then todos terminan con código `0`, sin secretos commiteados ni trazas sensibles.

## Puntos a clarificar

- **suposición tomada** — El mapeo inicial de propietario para `POST /webhooks/github` y `budget_snapshots` usa una variable de entorno (`GITHUB_WEBHOOK_OWNER_EMAIL` / usuario dueño) porque Hito 1 no tiene organizaciones ni tabla de integraciones por usuario. *Por confirmar antes de aprobar la spec:* ¿basta un propietario por despliegue en Hito 3 o prefieres añadir una tabla de vinculación repo->usuario?
- **suposición tomada** — Las credenciales de canales de alerta (`telegram`, `slack`, `discord`, `smtp`) y presupuestos (`gcp-billing`, `aws-budgets`) se leen globalmente de variables de entorno en `backend/.env` (alineadas con `01-TOOLS/`), sin almacenamiento de secretos por usuario en PostgreSQL todavía.
- **suposición tomada** — El worker de pings corre como proceso/loop independiente invocable vía `python -m app.workers.ping_worker` (con función `run_once()` determinista para tests), evitando introducir Redis/Celery en Hito 3.
- **suposición tomada** — La detección de anomalía de latencia en Hito 3 usa un umbral fijo configurable (`LATENCY_ALERT_THRESHOLD_MS`, default `2000` ms) en lugar de modelos estadísticos/percentiles históricos.
- **suposición tomada** — `httpx` se promueve de dependencia `dev` a dependencia principal en `backend/pyproject.toml` (y se actualiza `uv.lock`) para peticiones async del worker y clientes de alertas.
- **suposición tomada** — El chequeo de `aws-budgets` y `gcp-billing` se implementa como adaptadores HTTP/SDK ligeros y mockeables (con `boto3` o API firmada / `httpx` opcional para GCP) y permanece desactivado si faltan credenciales.
- **decisión diferida** — Frontend Next.js (`frontend/`), configuración de canales de alerta por usuario con cifrado en DB, job `connectors-smoke` en `.github/workflows/ci-spec-gate.yml` (diferido desde revisión de PR #6) y detección estadística avanzada de latencia quedan para hitos posteriores.

## Clarifications

- `2026-12-24` — **Origen de Hito 3:** solicitado por el owner tras completar `02-connectors` y su revisión Tier 2. Queda en `status: draft` hasta que el owner apruebe los puntos abiertos (especialmente propietario de webhooks/presupuestos y modo de ejecución del worker).
