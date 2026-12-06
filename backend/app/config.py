from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://iqube:iqube_dev_password@localhost:5432/iqube"
    jwt_secret: str = "dev-secret-change-me-at-least-32-bytes"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60 * 24  # 24h for mobile convenience
    refresh_token_expire_days: int = 30
    owner_username: str = "owner"
    owner_password: str = "iqube-dev-pass"
    upload_dir: str = "./uploads"


@lru_cache
def get_settings() -> Settings:
    return Settings()
