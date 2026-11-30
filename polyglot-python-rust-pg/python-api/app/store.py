from datetime import timezone
import json
from typing import Optional, Tuple

from psycopg.rows import dict_row
from psycopg_pool import AsyncConnectionPool
import redis.asyncio as redis


class DataStore:
    def __init__(self, postgres_url: str, redis_url: str) -> None:
        self.pool = AsyncConnectionPool(
            conninfo=postgres_url,
            min_size=2,
            max_size=15,
            open=False,
            kwargs={"row_factory": dict_row},
        )
        self.redis = redis.from_url(
            redis_url,
            decode_responses=True,
            socket_connect_timeout=2.0,
            socket_timeout=2.0,
        )

    async def open(self) -> None:
        await self.pool.open()
        await self.pool.wait()
        await self.redis.ping()

    async def close(self) -> None:
        await self.pool.close()
        await self.redis.aclose()

    async def ping(self) -> None:
        async with self.pool.connection() as conn:
            await conn.execute("SELECT 1")
        await self.redis.ping()

    async def create_order(
        self,
        customer_id: str,
        item_sku: str,
        amount_cents: int,
        risk_score: float,
        risk_tier: str,
    ) -> dict:
        query = """
            INSERT INTO orders (customer_id, item_sku, amount_cents, risk_score, risk_tier)
            VALUES (%s, %s, %s, %s, %s)
            RETURNING id::text AS id, created_at
        """
        async with self.pool.connection() as conn:
            async with conn.cursor() as cur:
                await cur.execute(
                    query,
                    (customer_id, item_sku, amount_cents, risk_score, risk_tier),
                )
                row = await cur.fetchone()

        created_at = row["created_at"].astimezone(timezone.utc)
        order = {
            "id": row["id"],
            "customer_id": customer_id,
            "item_sku": item_sku,
            "amount_cents": amount_cents,
            "risk_score": float(risk_score),
            "risk_tier": risk_tier,
            "created_at": created_at.isoformat().replace("+00:00", "Z"),
        }

        await self.redis.set(f"order:{order['id']}", json.dumps(order), ex=300)
        await self.redis.delete("analytics:summary")
        return order

    async def get_order(self, order_id: str) -> Tuple[Optional[dict], str]:
        cached = await self.redis.get(f"order:{order_id}")
        if cached:
            return json.loads(cached), "HIT"

        query = """
            SELECT
                id::text AS id,
                customer_id,
                item_sku,
                amount_cents,
                risk_score::DOUBLE PRECISION AS risk_score,
                risk_tier,
                created_at
            FROM orders
            WHERE id = %s::uuid
        """
        async with self.pool.connection() as conn:
            async with conn.cursor() as cur:
                await cur.execute(query, (order_id,))
                row = await cur.fetchone()

        if not row:
            return None, "MISS"

        created_at = row["created_at"].astimezone(timezone.utc)
        order = {
            "id": row["id"],
            "customer_id": row["customer_id"],
            "item_sku": row["item_sku"],
            "amount_cents": int(row["amount_cents"]),
            "risk_score": float(row["risk_score"]),
            "risk_tier": row["risk_tier"],
            "created_at": created_at.isoformat().replace("+00:00", "Z"),
        }

        await self.redis.set(f"order:{order['id']}", json.dumps(order), ex=300)
        return order, "MISS"
