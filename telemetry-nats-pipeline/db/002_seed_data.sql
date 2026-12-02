INSERT INTO alerts (
    id, stream_event_id, source_service, metric_name,
    observed_value, baseline_mean, rule_triggered, status, detected_at
)
VALUES
    ('33333333-3333-4333-8333-333333333301', 'nats-seed-1', 'auth-svc', 'latency_ms', 1920.0, 140.5, 'STATIC_THRESHOLD', 'OPEN', NOW() - INTERVAL '12 minutes'),
    ('33333333-3333-4333-8333-333333333302', 'nats-seed-2', 'ledger-api', 'cpu_percent', 93.8, 38.4, 'STATIC_THRESHOLD', 'ACKNOWLEDGED', NOW() - INTERVAL '4 minutes')
ON CONFLICT (id) DO NOTHING;
