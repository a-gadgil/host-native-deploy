package com.pipeline;

import redis.clients.jedis.JedisPooled;
import redis.clients.jedis.StreamEntryID;
import redis.clients.jedis.params.XAddParams;
import redis.clients.jedis.params.XReadGroupParams;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

public class FulfillmentWorker {
    private static final String IN_STREAM = "stream:orders";
    private static final String OUT_STREAM = "stream:notifications";
    private static final String GROUP = "group:fulfillment";

    public static void main(String[] args) {
        String redisHost = System.getenv().getOrDefault("REDIS_HOST", "127.0.0.1");
        int redisPort = Integer.parseInt(System.getenv().getOrDefault("REDIS_PORT", "6379"));
        String consumer = System.getenv().getOrDefault("CONSUMER_NAME", "worker-java-1");

        AtomicBoolean running = new AtomicBoolean(true);
        Thread mainThread = Thread.currentThread();

        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            System.out.println("[FULFILLMENT] SIGTERM received, finishing active order...");
            running.set(false);
            try { mainThread.join(15000); } catch (InterruptedException ignored) {}
            System.out.println("[FULFILLMENT] Graceful shutdown complete.");
        }));

        try (JedisPooled jedis = new JedisPooled(redisHost, redisPort)) {
            try {
                jedis.xgroupCreate(IN_STREAM, GROUP, new StreamEntryID("0-0"), true);
            } catch (Exception e) {
                if (!e.getMessage().contains("BUSYGROUP")) throw e;
            }

            System.out.printf("[FULFILLMENT] Consumer %s listening on %s (%s)%n", consumer, IN_STREAM, GROUP);

            while (running.get()) {
                var batches = jedis.xreadGroup(
                        GROUP, consumer,
                        XReadGroupParams.xReadGroupParams().count(1).block(2000),
                        Map.of(IN_STREAM, StreamEntryID.XREADGROUP_UNDELIVERED_ENTRY)
                );
                if (batches == null) continue;

                for (var batch : batches) {
                    for (var entry : batch.getValue()) {
                        String orderId = entry.getFields().get("order_id");
                        System.out.printf("[FULFILLMENT] Processing order=%s id=%s...%n", orderId, entry.getID());
                        Thread.sleep(1500);

                        jedis.xadd(OUT_STREAM, XAddParams.xAddParams(), Map.of(
                                "order_id", orderId,
                                "status", "CONFIRMED",
                                "fulfilled_by", consumer,
                                "confirmed_at", Instant.now().toString()
                        ));
                        jedis.xack(IN_STREAM, GROUP, entry.getID());
                        System.out.printf("[FULFILLMENT] Confirmed & XACKed order=%s id=%s%n", orderId, entry.getID());
                    }
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
