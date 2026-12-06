import os
from collections.abc import Generator
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.auth import seed_owner_user
from app.config import Settings, get_settings
from app.database import Base, get_db
from app.main import create_app


@pytest.fixture()
def test_settings(tmp_path) -> Settings:
    return Settings(
        database_url=os.getenv("TEST_DATABASE_URL", "sqlite+pysqlite:///:memory:"),
        jwt_secret="test-secret-key-at-least-32-characters-long",
        owner_username="owner",
        owner_password="test-password-123",
        upload_dir=str(tmp_path / "uploads"),
    )


@pytest.fixture()
def db_session(test_settings: Settings) -> Generator[Session, None, None]:
    if test_settings.database_url.startswith("sqlite"):
        engine = create_engine(
            test_settings.database_url,
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
    else:
        engine = create_engine(test_settings.database_url)

    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    TestingSession = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    db = TestingSession()
    seed_owner_user(db, test_settings)
    try:
        yield db
    finally:
        db.close()
        Base.metadata.drop_all(bind=engine)
        engine.dispose()


@pytest.fixture()
def client(db_session: Session, test_settings: Settings) -> Generator[TestClient, None, None]:
    app = create_app(seed_on_startup=False)

    def override_get_db() -> Generator[Session, None, None]:
        yield db_session

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_settings] = lambda: test_settings

    with TestClient(app) as tc:
        yield tc


@pytest.fixture()
def auth_headers(client: TestClient, test_settings: Settings) -> dict[str, str]:
    resp = client.post(
        "/auth/login",
        json={"username": test_settings.owner_username, "password": test_settings.owner_password},
    )
    assert resp.status_code == 200
    token = resp.json()["accessToken"]
    return {"Authorization": f"Bearer {token}"}
