import Fastify from "fastify";
import pg from "pg";

const { Pool } = pg;

const APP_HOST = (process.env.APP_HOST || "127.0.0.1").trim();
const APP_PORT = Number.parseInt(process.env.APP_PORT || "8092", 10);
const APP_ENV = (process.env.APP_ENV || "host-native").trim();
const POSTGRES_URL = (
  process.env.POSTGRES_URL ||
  "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/telemetry_stream_db"
).trim();

const STARTED_AT = Date.now();
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

const pool = new Pool({
  connectionString: POSTGRES_URL,
  max: 15,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 3000,
});

const app = Fastify({ logger: false });

app.get("/healthz", async () => ({
  status: "ok",
  service: "node-api",
  env: APP_ENV,
  uptime_seconds: Math.floor((Date.now() - STARTED_AT) / 1000),
}));

app.get("/readyz", async (_req, reply) => {
  try {
    await pool.query("SELECT 1");
    return { status: "ready", service: "node-api" };
  } catch (err) {
    return reply.code(503).send({
      status: "not_ready",
      error: `postgres unreachable: ${err.message}`,
    });
  }
});

app.get("/api/v1/alerts", async (req, reply) => {
  const { status, source_service, limit } = req.query || {};
  const clauses = [];
  const params = [];

  if (status && String(status).trim() !== "") {
    params.push(String(status).trim().toUpperCase());
    clauses.push(`status = $${params.length}`);
  }
  if (source_service && String(source_service).trim() !== "") {
    params.push(String(source_service).trim());
    clauses.push(`source_service = $${params.length}`);
  }

  let parsedLimit = Number.parseInt(String(limit || "50"), 10);
  if (Number.isNaN(parsedLimit) || parsedLimit < 1) parsedLimit = 50;
  if (parsedLimit > 200) parsedLimit = 200;
  params.push(parsedLimit);

  const whereSql = clauses.length > 0 ? `WHERE ${clauses.join(" AND ")}` : "";
  const sql = `
    SELECT
      id::text AS id,
      stream_event_id,
      source_service,
      metric_name,
      observed_value,
      baseline_mean,
      rule_triggered,
      status,
      detected_at,
      acknowledged_at,
      acknowledged_by
    FROM alerts
    ${whereSql}
    ORDER BY detected_at DESC
    LIMIT $${params.length}
  `;

  try {
    const { rows } = await pool.query(sql, params);
    return { count: rows.length, alerts: rows };
  } catch (err) {
    return reply.code(500).send({ error: `failed to query alerts: ${err.message}` });
  }
});

app.get("/api/v1/alerts/summary", async (_req, reply) => {
  try {
    const [totalsRes, statusRes, serviceRes] = await Promise.all([
      pool.query(
        "SELECT COUNT(*)::int AS total_alerts, COALESCE(ROUND(AVG(observed_value)::numeric, 2), 0)::float8 AS avg_observed_value FROM alerts"
      ),
      pool.query(
        "SELECT status, COUNT(*)::int AS cnt FROM alerts GROUP BY status ORDER BY status"
      ),
      pool.query(
        "SELECT source_service, COUNT(*)::int AS cnt FROM alerts GROUP BY source_service ORDER BY source_service"
      ),
    ]);

    const byStatus = {};
    for (const row of statusRes.rows) {
      byStatus[row.status] = row.cnt;
    }
    const byService = {};
    for (const row of serviceRes.rows) {
      byService[row.source_service] = row.cnt;
    }

    return {
      total_alerts: totalsRes.rows[0].total_alerts,
      avg_observed_value: totalsRes.rows[0].avg_observed_value,
      by_status: byStatus,
      by_service: byService,
    };
  } catch (err) {
    return reply.code(500).send({ error: `failed to summarize alerts: ${err.message}` });
  }
});

app.patch("/api/v1/alerts/:id/ack", async (req, reply) => {
  const id = String(req.params?.id || "").trim();
  if (!UUID_RE.test(id)) {
    return reply.code(400).send({ error: "valid UUID alert id is required" });
  }

  const acknowledgedBy = String(req.body?.acknowledged_by || "oncall-operator").trim();

  try {
    const { rows } = await pool.query(
      `
      UPDATE alerts
      SET status = 'ACKNOWLEDGED',
          acknowledged_at = NOW(),
          acknowledged_by = $2
      WHERE id = $1::uuid
      RETURNING
        id::text AS id,
        stream_event_id,
        source_service,
        metric_name,
        observed_value,
        baseline_mean,
        rule_triggered,
        status,
        detected_at,
        acknowledged_at,
        acknowledged_by
      `,
      [id, acknowledgedBy]
    );

    if (rows.length === 0) {
      return reply.code(404).send({ error: "alert not found" });
    }
    return rows[0];
  } catch (err) {
    return reply.code(500).send({ error: `failed to acknowledge alert: ${err.message}` });
  }
});

const shutdown = async () => {
  await app.close();
  await pool.end();
  process.exit(0);
};

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);

await app.listen({ host: APP_HOST, port: APP_PORT });
console.log(`telemetry-node-api listening on http://${APP_HOST}:${APP_PORT} (env=${APP_ENV})`);
