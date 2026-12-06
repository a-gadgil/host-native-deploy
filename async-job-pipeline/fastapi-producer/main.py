import os, time, uuid
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import redis

REDIS_URL = os.getenv("REDIS_URL", "redis://127.0.0.1:6379")
STREAM_KEY = "jobs:stream"
rdb = redis.Redis.from_url(REDIS_URL, decode_responses=True)
app = FastAPI(title="Async Job Producer")

class JobRequest(BaseModel):
    task_type: str
    payload: str
    simulate_fail: bool = False

@app.get("/healthz")
def healthz():
    return {"status": "ok", "service": "fastapi-producer", "redis": rdb.ping()}

@app.post("/api/v1/jobs", status_code=202)
def enqueue_job(req: JobRequest):
    job_id = f"job-{uuid.uuid4().hex[:8]}"
    rdb.hset(f"job:{job_id}", mapping={"job_id": job_id, "task_type": req.task_type, "status": "QUEUED", "created_at": str(int(time.time()))})
    rdb.xadd(STREAM_KEY, {"job_id": job_id, "task_type": req.task_type, "payload": req.payload, "simulate_fail": "1"  if req.simulate_fail else "0"})
    return {"job_id": job_id, "status": "QUEUED"}

@app.get("/api/v1/jobs/{job_id}")
def get_job(job_id: str):
    data = rdb.hgetall(f"job:{job_id}")
    if not data:
        raise HTTPException(status_code=404, detail="job_not_found")
    return data
