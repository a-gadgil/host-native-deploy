import os
from datetime import datetime, timezone
from typing import Optional
from uuid import UUID

import psycopg
from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

POSTGRES_URL = os.getenv(
    "POSTGRES_URL",
    "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/telemetry_nats_db",
)
APP_ENV = os.getenv("APP_ENV", "host-native")
STARTED_AT = datetime.now(timezone.utc)

app = FastAPI(title="Telemetry Anomaly Incident API", version="1.0.0")


class AckRequest(BaseModel):
    acknowledged_by: str = Field(..., min_length=1, max_length=64)


@app.get("/healthz")
def healthz():
    uptime = int((datetime.now(timezone.utc) - STARTED_AT).total_seconds())
    return {
        "status": "ok",
        "service": "python-api",
        "env": APP_ENV,
        "uptime_seconds": uptime,
    }


@app.get("/readyz")
def readyz():
    try:
        with psycopg.connect(POSTGRES_URL, connect_timeout=2) as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
        return {"status": "ready", "service": "python-api"}
    except Exception as exc:
        raise HTTPException(status_code=503, detail=f"postgres not ready: {exc}")


@app.get("/api/v1/alerts")
def list_alerts(
    status: Optional[str] = Query(default=None),
    source_service: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
):
    clauses = []
    params = []
    if status:
        clauses.append("status = %s")
        params.append(status.strip().upper())
    if source_service:
        clauses.append("source_service = %s")
        params.append(source_service.strip())

    where_sql = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    sql = f"""
        SELECT id, stream_event_id, source_service, metric_name,
               observed_value, baseline_mean, rule_triggered,
               status, detected_at, acknowledged_at, acknowledged_by
        FROM alerts
        {where_sql}
        ORDER BY detected_at DESC
        LIMIT %s
    """
    params.append(limit)

    with psycopg.connect(POSTGRES_URL) as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            cols = [desc[0] for desc in cur.description]
            rows = [dict(zip(cols, row)) for row in cur.fetchall()]

    return {"count": len(rows), "alerts": rows}


@app.get("/api/v1/alerts/summary")
def alerts_summary():
    sql = """
        SELECT status, source_service, COUNT(*)::int AS alert_count
        FROM alerts
        GROUP BY status, source_service
        ORDER BY status ASC, alert_count DESC
    """
    with psycopg.connect(POSTGRES_URL) as conn:
        with conn.cursor() as cur:
            cur.execute(sql)
            cols = [desc[0] for desc in cur.description]
            rows = [dict(zip(cols, row)) for row in cur.fetchall()]

    return {"summary": rows}


@app.patch("/api/v1/alerts/{alert_id}/ack")
def acknowledge_alert(alert_id: UUID, body: AckRequest):
    sql = """
        UPDATE alerts
        SET status = 'ACKNOWLEDGED',
            acknowledged_at = NOW(),
            acknowledged_by = %s
        WHERE id = %s
        RETURNING id, stream_event_id, source_service, metric_name,
                  observed_value, baseline_mean, rule_triggered,
                  status, detected_at, acknowledged_at, acknowledged_by
    """
    with psycopg.connect(POSTGRES_URL) as conn:
        with conn.cursor() as cur:
            cur.execute(sql, (body.acknowledged_by.strip(), str(alert_id)))
            row = cur.fetchone()
            if not row:
                raise HTTPException(status_code=404, detail="alert not found")
            cols = [desc[0] for desc in cur.description]
            conn.commit()
            return {"alert": dict(zip(cols, row))}
