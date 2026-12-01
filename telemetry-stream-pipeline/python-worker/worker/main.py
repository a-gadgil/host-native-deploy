import asyncio
from collections import defaultdict, deque
import logging
import math
import os
import signal
import socket
import sys
from typing import Deque, Dict, Optional, Tuple

import psycopg
from redis.exceptions import ResponseError
import redis.asyncio as redis

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
)
logger = logging.getLogger("telemetry-python-worker")

STREAM_KEY = "telemetry:events"
GROUP_NAME = "anomaly-workers"

STATIC_THRESHOLDS: Dict[str, float] = {
    "latency_ms": 1500.0,
    "cpu_percent": 90.0,
    "memory_percent": 92.0,
    "error_rate": 5.0,
}


def env_or_default(key: str, fallback: str) -> str:
    val = os.getenv(key, "").strip()
    return val if val else fallback


class AnomalyDetector:
    def __init__(self, window_size: int = 30) -> None:
        self.windows: Dict[Tuple[str, str], Deque[float]] = defaultdict(
            lambda: deque(maxlen=window_size)
        )

    def evaluate(
        self, source_service: str, metric_name: str, value: float
    ) -> Tuple[bool, float, str]:
        key = (source_service, metric_name)
        history = self.windows[key]
        baseline_mean = (sum(history) / len(history)) if history else value

        is_anomaly = False
        rule = ""

        threshold = STATIC_THRESHOLDS.get(metric_name)
        if threshold is not None and value > threshold:
            is_anomaly = True
            rule = "STATIC_THRESHOLD"
        elif len(history) >= 5:
            variance = sum((x - baseline_mean) ** 2 for x in history) / len(history)
            std_dev = math.sqrt(variance)
            if std_dev > 0.0 and abs(value - baseline_mean) > (2.5 * std_dev):
                is_anomaly = True
                rule = "ZSCORE_SPIKE"

        if not is_anomaly:
            history.append(value)

        return is_anomaly, round(baseline_mean, 4), rule


async def run_healthcheck(postgres_url: str, redis_url: str) -> int:
    try:
        rdb = redis.from_url(redis_url, socket_connect_timeout=2.0, socket_timeout=2.0)
        await rdb.ping()
        await rdb.aclose()

        async with await psycopg.AsyncConnection.connect(
            postgres_url, connect_timeout=2
        ) as conn:
            await conn.execute("SELECT 1")
        return 0
    except Exception as exc:
        logger.error("healthcheck failed: %s", exc)
        return 1


async def ensure_consumer_group(rdb: redis.Redis) -> None:
    try:
        await rdb.xgroup_create(
            name=STREAM_KEY, groupname=GROUP_NAME, id="0", mkstream=True
        )
        logger.info("created consumer group %s on %s", GROUP_NAME, STREAM_KEY)
    except ResponseError as exc:
        if "BUSYGROUP" not in str(exc):
            raise


async def run_worker(postgres_url: str, redis_url: str, app_env: str) -> None:
    consumer_name = f"worker-{socket.gethostname()}-{os.getpid()}"
    detector = AnomalyDetector(window_size=30)
    stop_event = asyncio.Event()

    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop_event.set)

    rdb = redis.from_url(
        redis_url,
        decode_responses=True,
        socket_connect_timeout=3.0,
        socket_timeout=5.0,
    )
    await ensure_consumer_group(rdb)

    db_conn: Optional[psycopg.AsyncConnection] = await psycopg.AsyncConnection.connect(
        postgres_url, autocommit=False
    )

    logger.info(
        "telemetry-python-worker started (consumer=%s, env=%s, ports=none)",
        consumer_name,
        app_env,
    )

    try:
        while not stop_event.is_set():
            try:
                entries = await rdb.xreadgroup(
                    groupname=GROUP_NAME,
                    consumername=consumer_name,
                    streams={STREAM_KEY: ">"},
                    count=50,
                    block=1000,
                )
            except Exception as exc:
                logger.warning("xreadgroup transient error: %s", exc)
                await asyncio.sleep(1.0)
                continue

            if not entries:
                continue

            ack_ids = []
            try:
                if db_conn is None or db_conn.closed:
                    db_conn = await psycopg.AsyncConnection.connect(
                        postgres_url, autocommit=False
                    )

                async with db_conn.cursor() as cur:
                    for _, messages in entries:
                        for msg_id, fields in messages:
                            source_service = fields.get("source_service", "unknown")
                            metric_name = fields.get("metric_name", "unknown")
                            try:
                                value = float(fields.get("value", "0"))
                            except ValueError:
                                value = 0.0

                            is_anomaly, baseline_mean, rule = detector.evaluate(
                                source_service, metric_name, value
                            )
                            if is_anomaly:
                                await cur.execute(
                                    """
                                    INSERT INTO alerts (
                                        stream_event_id, source_service, metric_name,
                                        observed_value, baseline_mean, rule_triggered, status
                                    )
                                    VALUES (%s, %s, %s, %s, %s, %s, 'OPEN')
                                    ON CONFLICT (stream_event_id) DO NOTHING
                                    """,
                                    (
                                        msg_id,
                                        source_service,
                                        metric_name,
                                        value,
                                        baseline_mean,
                                        rule,
                                    ),
                                )
                                logger.info(
                                    "ALERT persisted: stream_id=%s service=%s metric=%s value=%s rule=%s",
                                    msg_id,
                                    source_service,
                                    metric_name,
                                    value,
                                    rule,
                                )
                            ack_ids.append(msg_id)

                await db_conn.commit()
                if ack_ids:
                    await rdb.xack(STREAM_KEY, GROUP_NAME, *ack_ids)
            except Exception as exc:
                logger.exception("batch processing failed, rolling back: %s", exc)
                if db_conn and not db_conn.closed:
                    await db_conn.rollback()
                await asyncio.sleep(1.0)
    finally:
        if db_conn and not db_conn.closed:
            await db_conn.close()
        await rdb.aclose()
        logger.info("telemetry-python-worker shutdown complete")


def main() -> None:
    postgres_url = env_or_default(
        "POSTGRES_URL",
        "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/telemetry_stream_db?sslmode=disable",
    )
    redis_url = env_or_default("REDIS_URL", "redis://127.0.0.1:6379/0")
    app_env = env_or_default("APP_ENV", "host-native")

    if "--healthcheck" in sys.argv[1:]:
        sys.exit(asyncio.run(run_healthcheck(postgres_url, redis_url)))

    asyncio.run(run_worker(postgres_url, redis_url, app_env))


if __name__ == "__main__":
    main()
