import crypto from "node:crypto";
import Fastify from "fastify";
import Redis from "ioredis";
import amqp from "amqplib";

const PORT = Number(process.env.APP_PORT || 8100);
const HOST = process.env.APP_HOST || "127.0.0.1";
const REDIS_URL = process.env.REDIS_URL || "redis://127.0.0.1:6379";
const RABBITMQ_URL = process.env.RABBITMQ_URL || "amqp://pay_worker:pay_dev_pass@127.0.0.1:5672/%2Fpayments";
const WEBHOOK_SECRET = process.env.WEBHOOK_SECRET || "whsec_local_dev_hmac_secret_2026";

const fastify = Fastify({ logger: true });

// Preserve exact raw bytes for HMAC-SHA256 verification before JSON parsing
fastify.addContentTypeParser("application/json", { parseAs: "buffer" }, (req, body, done) => {
  req.rawBody = body;
  try {
    done(null, JSON.parse(body.toString("utf8")));
  } catch (err) {
    err.statusCode = 400;
    done(err, undefined);
  }
});

const redis = new Redis(REDIS_URL, { maxRetriesPerRequest: 2 });
let amqpConn;
let amqpChan;

async function initRabbit() {
  amqpConn = await amqp.connect(RABBITMQ_URL);
  amqpChan = await amqpConn.createConfirmChannel();

  // Declare Dead-Letter Exchange & Queue first
  await amqpChan.assertExchange("payments.dlx", "direct", { durable: true });
  await amqpChan.assertQueue("payments.dlq", { durable: true });
  await amqpChan.bindQueue("payments.dlq", "payments.dlx", "payments.dead");

  // Declare Primary Topic Exchange & Queue wired to DLX
  await amqpChan.assertExchange("payments.exchange", "topic", { durable: true });
  await amqpChan.assertQueue("payments.process", {
    durable: true,
    arguments: {
      "x-dead-letter-exchange": "payments.dlx",
      "x-dead-letter-routing-key": "payments.dead"
    }
  });
  await amqpChan.bindQueue("payments.process", "payments.exchange", "payments.webhook.#");
}

function verifySignature(rawBody, signatureHeader) {
  if (!signatureHeader || !rawBody) return false;
  const expected = crypto.createHmac("sha256", WEBHOOK_SECRET).update(rawBody).digest("hex");
  const provided = signatureHeader.replace(/^sha256=/, "").trim();
  if (expected.length !== provided.length) return false;
  return crypto.timingSafeEqual(Buffer.from(expected, "utf8"), Buffer.from(provided, "utf8"));
}

fastify.get("/healthz", async () => ({
  status: "ok",
  service: "node-webhook",
  uptime_seconds: Math.floor(process.uptime())
}));

fastify.get("/readyz", async (req, reply) => {
  try {
    const pong = await redis.ping();
    if (pong !== "PONG" || !amqpChan) {
      return reply.code(503).send({ status: "not_ready" });
    }
    return { status: "ready", service: "node-webhook", redis: "ok", rabbitmq: "ok" };
  } catch (err) {
    return reply.code(503).send({ status: "not_ready", error: err.message });
  }
});

fastify.post("/api/v1/webhooks/payments", async (req, reply) => {
  const sig = req.headers["x-webhook-signature"];
  if (!verifySignature(req.rawBody, sig)) {
    return reply.code(401).send({ error: "invalid_hmac_signature" });
  }

  const idempKey = req.headers["idempotency-key"];
  if (!idempKey || typeof idempKey !== "string" || idempKey.length > 128) {
    return reply.code(400).send({ error: "missing_or_invalid_idempotency_key" });
  }

  const { external_order_id, merchant_id, amount_cents, currency = "INR", simulate_failure = false } = req.body || {};
  if (!external_order_id || !merchant_id || !Number.isInteger(amount_cents) || amount_cents <= 0) {
    return reply.code(422).send({ error: "invalid_payment_payload" });
  }

  const redisKey = `idemp:webhook:${idempKey}`;
  const existing = await redis.get(redisKey);
  if (existing) {
    return reply.code(200).send({
      status: "duplicate_suppressed",
      idempotency_key: idempKey,
      cached_receipt: JSON.parse(existing)
    });
  }

  const eventId = crypto.randomUUID();
  const message = {
    event_id: eventId,
    idempotency_key: idempKey,
    external_order_id,
    merchant_id,
    amount_cents,
    currency: String(currency).toUpperCase(),
    simulate_failure: Boolean(simulate_failure),
    received_at: new Date().toISOString()
  };

  await new Promise((resolve, reject) => {
    amqpChan.publish(
      "payments.exchange",
      `payments.webhook.${merchant_id}`,
      Buffer.from(JSON.stringify(message)),
      { persistent: true, messageId: eventId, contentType: "application/json" },
      (err) => (err ? reject(err) : resolve())
    );
  });

  const receipt = { event_id: eventId, external_order_id, accepted_at: message.received_at };
  await redis.set(redisKey, JSON.stringify(receipt), "EX", 86400);

  return reply.code(202).send({
    status: "accepted",
    exchange: "payments.exchange",
    receipt
  });
});

const shutdown = async () => {
  await fastify.close();
  if (amqpChan) await amqpChan.close();
  if (amqpConn) await amqpConn.close();
  redis.disconnect();
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);

await initRabbit();
await fastify.listen({ port: PORT, host: HOST });
