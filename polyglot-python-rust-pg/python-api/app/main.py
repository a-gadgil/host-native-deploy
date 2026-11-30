from contextlib import asynccontextmanager
import logging
import time
from typing import Tuple

from fastapi import FastAPI, HTTPException, Response, status
from fastapi.responses import JSONResponse
import httpx

from app.config import settings
from app.models import OrderCreateRequest, OrderResponse
from app.store import DataStore

logger = logging.getLogger("polyglot-python-api")
logging.basicConfig(level=logging.INFO)

STARTED_AT = time.monotonic()
store = DataStore(settings.postgres_url, settings.redis_url)
rpc_client: httpx.AsyncClient | None = None


@asynccontextmanager
async def lifespan(_: FastAPI):
    global rpc_client
    await store.open()
    rpc_client = httpx.AsyncClient(
        base_url=settings.rust_api_url,
        timeout=httpx.Timeout(0.5),
    )
    logger.info("polyglot-python-api initialized (env=%s)", settings.app_env)
    try:
        yield
    finally:
        if rpc_client is not None:
            await rpc_client.aclose()
        await store.close()
        logger.info("polyglot-python-api shutdown complete")


app = FastAPI(title="Polyglot Python Core Orders API", lifespan=lifespan)


async def fetch_risk_score(customer_id: str, amount_cents: int) -> Tuple[float, str]:
    if rpc_client is None:
        return -1.0, "UNAVAILABLE"

    try:
        resp = await rpc_client.post(
            "/internal/v1/score",
            json={"customer_id": customer_id, "amount_cents": amount_cents},
        )
        if resp.status_code != 200:
            logger.warning("rust risk-score RPC non-200 status=%s", resp.status_code)
            return -1.0, "UNAVAILABLE"
        data = resp.json()
        tier = data.get("risk_tier")
        if not tier:
            return -1.0, "UNAVAILABLE"
        return float(data.get("risk_score", -1.0)), str(tier)
    except Exception as exc:
        logger.warning("rust risk-score RPC fallback triggered: %s", exc)
        return -1.0, "UNAVAILABLE"


@app.get("/healthz")
async def healthz() -> dict:
    return {
        "status": "ok",
        "service": "python-api",
        "env": settings.app_env,
        "uptime_seconds": int(time.monotonic() - STARTED_AT),
    }


@app.get("/readyz")
async def readyz():
    try:
        await store.ping()
        return {"status": "ready", "service": "python-api"}
    except Exception as exc:
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content={"status": "not_ready", "error": str(exc)},
        )


@app.post("/api/v1/orders", response_model=OrderResponse, status_code=status.HTTP_201_CREATED)
async def create_order(payload: OrderCreateRequest):
    customer_id = payload.customer_id.strip()
    item_sku = payload.item_sku.strip()
    if not customer_id or not item_sku:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="customer_id and item_sku are required",
        )

    risk_score, risk_tier = await fetch_risk_score(customer_id, payload.amount_cents)
    try:
        return await store.create_order(
            customer_id=customer_id,
            item_sku=item_sku,
            amount_cents=payload.amount_cents,
            risk_score=risk_score,
            risk_tier=risk_tier,
        )
    except Exception as exc:
        logger.exception("failed to persist order: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="failed to persist order",
        ) from exc


@app.get("/api/v1/orders/{order_id}", response_model=OrderResponse)
async def get_order(order_id: str, response: Response):
    try:
        order, cache_state = await store.get_order(order_id.strip())
    except Exception as exc:
        logger.exception("failed to fetch order: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="invalid order id or query error",
        ) from exc

    if order is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="order not found",
        )

    response.headers["X-Cache"] = cache_state
    return order
