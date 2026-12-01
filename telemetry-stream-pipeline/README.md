# Event-Driven Telemetry & Anomaly Detection Pipeline (Host-Native)

Asynchronous 4-component telemetry ingestion and anomaly alerting pipeline built with Caddy, Go (`net/http` + `go-redis`), headless Python (`asyncio` + `psycopg` + Redis Streams consumer group), Node.js (`Fastify` + `pg`), Redis 7 Streams, and PostgreSQL 16.

## Architecture & Runtime Layout

| Tier | Service | Stack & Endpoint | System User / Isolation |
| :--- | :--- | :--- | :--- |
| Tier 1 (Edge) | `caddy` | Caddy reverse proxy (`0.0.0.0:80`) | `caddy`, `1MB` max body, routes `/api/v1/events*` & `/api/v1/alerts*` |
| Tier 2A (Ingestion) | `go-ingest` | Go `net/http` (`127.0.0.1:8090`) | `polyglot-go` (`nologin`), `ProtectSystem=strict`, `XADD` producer |
| Tier 2B (Worker) | `python-worker` | Python `3.12` `asyncio` (zero open ports) | `polyglot-python` (`nologin`), `ProtectSystem=strict`, `XREADGROUP` + `XACK` |
| Tier 2C (Query API) | `node-api` | Node.js `Fastify` (`127.0.0.1:8092`) | `polyglot-node` (`nologin`), `ProtectSystem=strict`, alert query & `PATCH .../ack` |
| Tier 3A (Record Store) | `postgresql` | PostgreSQL 16 (`127.0.0.1:5432`, `telemetry_stream_db`) | `postgres`, idempotent `ON CONFLICT (stream_event_id)` alert store |
| Tier 3B (Broker) | `redis` | Redis 7 (`127.0.0.1:6379`) | `redis`, `telemetry:events` stream (`anomaly-workers` consumer group) |

## Lifecycle Automation

1. **Idempotent Host Provisioning:**
   `./scripts/bootstrap_host.sh`
2. **Atomic Release Build & Symlink Deployment:**
   `./scripts/deploy_release.sh v1.0.0`
