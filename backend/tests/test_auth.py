import pytest
from fastapi.testclient import TestClient

from app.config import Settings, validate_runtime_secrets


def test_registration_disabled_by_default(client: TestClient) -> None:
    resp = client.post(
        "/auth/register",
        json={
            "email": "stranger@iqube.app",
            "password": "strong-password-123",
            "displayName": "Stranger",
        },
    )
    assert resp.status_code == 403


def test_invite_only_registration_and_login(
    make_client, test_settings: Settings
) -> None:
    invite_settings = test_settings.model_copy(
        update={
            "allow_registration": True,
            "registration_invite_code": "secret-invite-code",
        }
    )
    with make_client(invite_settings) as tc:
        bad_invite = tc.post(
            "/auth/register",
            json={
                "email": "rider@iqube.app",
                "password": "my-strong-password",
                "inviteCode": "wrong-code",
            },
        )
        assert bad_invite.status_code == 403

        short_pw = tc.post(
            "/auth/register",
            json={
                "email": "rider@iqube.app",
                "password": "short",
                "inviteCode": "secret-invite-code",
            },
        )
        assert short_pw.status_code == 422

        reg = tc.post(
            "/auth/register",
            json={
                "email": "rider@iqube.app",
                "password": "my-strong-password",
                "displayName": "Dhruv",
                "inviteCode": "secret-invite-code",
            },
        )
        assert reg.status_code == 201
        reg_data = reg.json()
        assert reg_data["username"] == "rider@iqube.app"
        assert reg_data["displayName"] == "Dhruv"

        dup = tc.post(
            "/auth/register",
            json={
                "email": "rider@iqube.app",
                "password": "another-strong-password",
                "inviteCode": "secret-invite-code",
            },
        )
        assert dup.status_code == 409

        login = tc.post(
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


def test_login_rate_limit(client: TestClient) -> None:
    for _ in range(5):
        r = client.post(
            "/auth/login",
            json={"username": "owner", "password": "wrong-password"},
        )
        assert r.status_code == 401

    blocked = client.post(
        "/auth/login",
        json={"username": "owner", "password": "test-password-123"},
    )
    assert blocked.status_code == 429


def test_refresh_token_rotation_and_logout_revocation(client: TestClient) -> None:
    login_resp = client.post(
        "/auth/login",
        json={"username": "owner", "password": "test-password-123"},
    )
    access_token = login_resp.json()["accessToken"]
    refresh_token = login_resp.json()["refreshToken"]

    refresh_resp = client.post("/auth/refresh", json={"refreshToken": refresh_token})
    assert refresh_resp.status_code == 200
    new_access = refresh_resp.json()["accessToken"]
    new_refresh = refresh_resp.json()["refreshToken"]

    # Reusing the rotated refresh token must fail
    reused = client.post("/auth/refresh", json={"refreshToken": refresh_token})
    assert reused.status_code == 401

    # Logout revokes both submitted tokens
    logout_resp = client.post(
        "/auth/logout",
        headers={"Authorization": f"Bearer {new_access}"},
        json={"refreshToken": new_refresh},
    )
    assert logout_resp.status_code == 204

    assert client.get(
        "/auth/me", headers={"Authorization": f"Bearer {new_access}"}
    ).status_code == 401
    assert client.post(
        "/auth/refresh", json={"refreshToken": new_refresh}
    ).status_code == 401
    # Initial unrevoked access token from login still works unless logged out
    assert client.get(
        "/auth/me", headers={"Authorization": f"Bearer {access_token}"}
    ).status_code == 200


def test_protected_routes_require_auth(client: TestClient) -> None:
    assert client.post("/sync", json={"changes": {}}).status_code == 401
    assert client.get("/rides").status_code == 401


def test_production_rejects_default_secrets() -> None:
    prod_default = Settings(environment="production")
    with pytest.raises(RuntimeError):
        validate_runtime_secrets(prod_default)

    prod_ok = Settings(
        environment="production",
        jwt_secret="super-unique-random-secret-key-over-32-chars",
        owner_password="StrongOwnerPassword#2026",
    )
    validate_runtime_secrets(prod_ok)
