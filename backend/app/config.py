from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    environment: str = "development"
    database_url: str = "postgresql+psycopg://iqube:iqube_dev_password@localhost:5432/iqube"
    jwt_secret: str = "dev-secret-change-me-at-least-32-bytes"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60 * 24  # 24h for mobile convenience
    refresh_token_expire_days: int = 30
    owner_username: str = "owner"
    owner_password: str = "iqube-dev-pass"
    allow_registration: bool = False
    registration_invite_code: str | None = None
    cors_origins: list[str] = []
    upload_dir: str = "./uploads"
    max_upload_bytes: int = 10 * 1024 * 1024  # 10 MB per document
    sync_pull_limit: int = 200
    login_rate_limit_attempts: int = 10
    login_rate_limit_window_seconds: int = 300


def validate_runtime_secrets(settings: Settings) -> None:
    if settings.environment.strip().lower() == "production":
        insecure_secrets = {
            "",
            "dev-secret-change-me-at-least-32-bytes",
            "change-me-in-production-at-least-32-chars",
        }
        insecure_passwords = {"", "iqube-dev-pass", "change-me-now"}
        if settings.jwt_secret in insecure_secrets or len(settings.jwt_secret) < 32:
            raise RuntimeError(
                "Production startup blocked: JWT_SECRET must be at least 32 non-default chars."
            )
        if settings.owner_password in insecure_passwords or len(settings.owner_password) < 8:
            raise RuntimeError(
                "Production startup blocked: OWNER_PASSWORD must be changed and >= 8 chars."
            )


@lru_cache
def get_settings() -> Settings:
    return Settings()
