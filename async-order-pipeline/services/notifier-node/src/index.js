import { createClient } from 'redis';

const REDIS_URL = process.env.REDIS_URL || 'redis://127.0.0.1:6379';
const STREAM = 'stream:notifications';
const GROUP = 'group:dispatch';
const CONSUMER = process.env.CONSUMER_NAME || 'notifier-node-1';

const client = createClient({ url: REDIS_URL });
client.on('error', (err) => console.error('[NOTIFIER] Redis error:', err));

let running = true;
process.on('SIGTERM', () => {
  console.log('[NOTIFIER] SIGTERM received, draining...');
  running = false;
});
process.on('SIGINT', () => {
  running = false;
});

async function run() {
  await client.connect();

  try {
    await client.xGroupCreate(STREAM, GROUP, '0', { MKSTREAM: true });
  } catch (err) {
    if (!err.message.includes('BUSYGROUP')) throw err;
  }

  console.log(`[NOTIFIER] Consumer '${CONSUMER}' listening on ${STREAM} (${GROUP})`);

  while (running) {
    const res = await client.xReadGroup(
      GROUP,
      CONSUMER,
      [{ key: STREAM, id: '>' }],
      { COUNT: 1, BLOCK: 2000 }
    );

    if (!res) continue;

    for (const stream of res) {
      for (const msg of stream.messages) {
        const { order_id, status, fulfilled_by } = msg.message;
        console.log(`[NOTIFIER] Dispatched receipt -> order=${order_id} status=${status} worker=${fulfilled_by}`);
        await client.xAck(STREAM, GROUP, msg.id);
      }
    }
  }

  await client.quit();
  console.log('[NOTIFIER] Shutdown complete.');
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
