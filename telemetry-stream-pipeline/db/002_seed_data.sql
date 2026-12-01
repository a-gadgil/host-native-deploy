INSERT INTO alerts (
    id, stream_event_id, source_service, metric_name,
    observed_value, baseline_mean, rule_triggered, status, detected_at
)
VALUES
    ('22222222-2222-4222-8222-222222222201', 'seed-0001-0', 'auth-svc', 'latency_ms', 1840.5, 145.2, 'STATIC_THRESHOLD', 'OPEN', NOW() - INTERVAL '15 minutes'),
    ('22222222-2222-4222-8222-222222222202', 'seed-0002-0', 'billing-api', 'cpu_percent', 94.2, 41.0, 'STATIC_THRESHOLD', 'ACKNOWLEDGED', NOW() - INTERVAL '5 minutes')
ON CONFLICT (id) DO NOTHING;
