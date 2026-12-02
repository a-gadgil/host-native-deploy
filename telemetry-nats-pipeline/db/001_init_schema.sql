CREATE TABLE IF NOT EXISTS alerts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    stream_event_id VARCHAR(64) NOT NULL UNIQUE,
    source_service VARCHAR(64) NOT NULL,
    metric_name VARCHAR(64) NOT NULL,
    observed_value DOUBLE PRECISION NOT NULL,
    baseline_mean DOUBLE PRECISION NOT NULL,
    rule_triggered VARCHAR(64) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'OPEN',
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    acknowledged_at TIMESTAMPTZ NULL,
    acknowledged_by VARCHAR(64) NULL
);

CREATE INDEX IF NOT EXISTS idx_alerts_status_detected
    ON alerts (status, detected_at DESC);

CREATE INDEX IF NOT EXISTS idx_alerts_source_detected
    ON alerts (source_service, detected_at DESC);
