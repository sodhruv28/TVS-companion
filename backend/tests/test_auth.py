from fastapi.testclient import TestClient


def test_register_and_login_with_email(client: TestClient) -> None:
    reg = client.post(
        "/auth/register",
        json={
            "email": "rider@iqube.app",
            "password": "my-strong-password",
            "displayName": "Dhruv",
        },
    )
    assert reg.status_code == 201
    reg_data = reg.json()
    assert reg_data["username"] == "rider@iqube.app"
    assert reg_data["displayName"] == "Dhruv"
    assert reg_data["accessToken"]

    dup = client.post(
        "/auth/register",
        json={"email": "rider@iqube.app", "password": "another-password"},
    )
    assert dup.status_code == 409

    login = client.post(
        "/auth/login",
        json={"email": "rider@iqube.app", "password": "my-strong-password"},
    )
    assert login.status_code == 200
    assert login.json()["displayName"] == "Dhruv"


def test_login_success_and_me(client: TestClient) -> None:
    resp = client.post(
        "/auth/login",
        json={"username": "owner", "password": "test-password-123"},
    )
    assert resp.status_code == 200
    data = resp.json()
    assert "accessToken" in data
    assert "refreshToken" in data
    assert data["username"] == "owner"

    me = client.get("/auth/me", headers={"Authorization": f"Bearer {data['accessToken']}"})
    assert me.status_code == 200
    assert me.json()["username"] == "owner"


def test_login_invalid_password(client: TestClient) -> None:
    resp = client.post(
        "/auth/login",
        json={"username": "owner", "password": "wrong-password"},
    )
    assert resp.status_code == 401


def test_refresh_token_flow(client: TestClient) -> None:
    login_resp = client.post(
        "/auth/login",
        json={"username": "owner", "password": "test-password-123"},
    )
    refresh_token = login_resp.json()["refreshToken"]

    refresh_resp = client.post("/auth/refresh", json={"refreshToken": refresh_token})
    assert refresh_resp.status_code == 200
    assert refresh_resp.json()["accessToken"]


def test_protected_routes_require_auth(client: TestClient) -> None:
    assert client.post("/sync", json={"changes": {}}).status_code == 401
    assert client.get("/rides").status_code == 401
