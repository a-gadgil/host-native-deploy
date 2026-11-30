# Polyglot Python-Rust-PostgreSQL Stack (Host-Native 3-Tier Architecture)

Host-native 3-tier Order & Risk-Scoring stack built with Nginx, Python (`FastAPI` + `psycopg` async + `httpx`), Rust (`axum` + `tokio` + `sqlx`), Redis 7, and PostgreSQL 16.

## Architecture & Runtime Layout

| Tier | Service | Stack & Endpoint | System User / Isolation |
| :--- | :--- | :--- | :--- |
| Tier 1 (Edge) | `nginx` | Reverse proxy (`0.0.0.0:80`) | `www-data`, blocks `/internal/*` (`403`) |
| Tier 2A (Core API) | `python-api` | Python `3.12` + FastAPI (`127.0.0.1:8090`) | `polyglot-python` (`nologin`), `ProtectSystem=strict` |
| Tier 2B (Compute) | `rust-api` | Rust `axum` + `sqlx` (`127.0.0.1:8091`) | `polyglot-rust` (`nologin`), `ProtectSystem=strict` |
| Tier 3A (Record Store) | `postgresql` | PostgreSQL 16 (`127.0.0.1:5432`, `polyglot_pr_db`) | `postgres`, least-privilege `polyglot_app` role |
| Tier 3B (Cache) | `redis` | Redis 7 (`127.0.0.1:6379`) | `redis`, cache-aside (`order:{id}`, `analytics:summary`) |

## Lifecycle Automation

1. **Idempotent Host Provisioning:**
   `./scripts/bootstrap_host.sh`
2. **Atomic Release Build & Symlink Deployment:**
   `./scripts/deploy_release.sh v1.0.0`
