import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    app_host: str = os.getenv("APP_HOST", "127.0.0.1")
    app_port: int = int(os.getenv("APP_PORT", "8090"))
    app_env: str = os.getenv("APP_ENV", "host-native")
    postgres_url: str = os.getenv(
        "POSTGRES_URL",
        "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/polyglot_pr_db?sslmode=disable",
    )
    redis_url: str = os.getenv("REDIS_URL", "redis://127.0.0.1:6379/0")
    rust_api_url: str = os.getenv("RUST_API_URL", "http://127.0.0.1:8091").rstrip("/")


settings = Settings()
