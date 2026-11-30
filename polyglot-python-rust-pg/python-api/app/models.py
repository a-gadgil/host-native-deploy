from datetime import datetime
from pydantic import BaseModel, Field


class OrderCreateRequest(BaseModel):
    customer_id: str = Field(min_length=1, max_length=64)
    item_sku: str = Field(min_length=1, max_length=64)
    amount_cents: int = Field(gt=0)


class OrderResponse(BaseModel):
    id: str
    customer_id: str
    item_sku: str
    amount_cents: int
    risk_score: float
    risk_tier: str
    created_at: datetime
