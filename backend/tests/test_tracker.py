from fastapi.testclient import TestClient

from app.config import Settings


def test_tracker_device_key_auth_telemetry_and_geofence_alerts(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    # Missing or bogus X-Tracker-Key rejected cleanly
    assert (
        client.post(
            "/tracker/telemetry",
            json={"lat": 12.9716, "lng": 77.5946},
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/tracker/telemetry",
            headers={"X-Tracker-Key": "iqtrk_invalid_key"},
            json={"lat": 12.9716, "lng": 77.5946},
        ).status_code
        == 401
    )

    # Owner registers an ESP32 tracker and gets plain API key once
    create_resp = client.post(
        "/tracker/devices",
        headers=auth_headers,
        json={"name": "iQube Parking Guard"},
    )
    assert create_resp.status_code == 201
    created = create_resp.json()
    raw_key = created["apiKey"]
    device_id = created["id"]
    assert raw_key.startswith("iqtrk_")

    list_resp = client.get("/tracker/devices", headers=auth_headers)
    assert list_resp.status_code == 200
    assert "apiKey" not in list_resp.json()[0]

    # Tracker posts initial home parking + BLE charging state over Wi-Fi
    t1 = client.post(
        "/tracker/telemetry",
        headers={"X-Tracker-Key": raw_key},
        json={
            "lat": 12.9716,
            "lng": 77.5946,
            "speedKmh": 0.0,
            "motionDetected": False,
            "batteryPercent": 64,
            "dteKm": 68.5,
            "ignitionOn": False,
            "isCharging": True,
            "voltage": 12.6,
            "rssi": -58,
            "source": "wifi_ble",
        },
    )
    assert t1.status_code == 200
    assert t1.json()["alertsTriggered"] == []

    # Owner arms anti-theft geofence without specifying coords -> auto-anchors to latest point
    arm_resp = client.post(
        "/tracker/geofence",
        headers=auth_headers,
        json={
            "deviceId": device_id,
            "armed": True,
            "geofenceRadiusM": 100.0,
            "theftAlertEnabled": True,
        },
    )
    assert arm_resp.status_code == 200
    assert arm_resp.json()["armed"] is True
    assert arm_resp.json()["geofenceLat"] == 12.9716

    # Movement + exit > 100m away triggers both alerts
    t2 = client.post(
        "/tracker/telemetry",
        headers={"X-Tracker-Key": raw_key},
        json={
            "lat": 12.9746,  # ~330m north
            "lng": 77.5946,
            "speedKmh": 18.0,
            "motionDetected": True,
            "source": "gps_sim",
        },
    )
    assert t2.status_code == 200
    assert set(t2.json()["alertsTriggered"]) == {"geofence_breach", "motion_detected"}

    # Cooldown suppresses duplicate alert spam seconds later
    t3 = client.post(
        "/tracker/telemetry",
        headers={"X-Tracker-Key": raw_key},
        json={
            "lat": 12.9756,
            "lng": 77.5946,
            "speedKmh": 20.0,
            "motionDetected": True,
            "source": "gps_sim",
        },
    )
    assert t3.status_code == 200
    assert t3.json()["alertsTriggered"] == []

    latest = client.get("/tracker/latest", headers=auth_headers).json()
    assert latest["unackedAlertsCount"] == 2
    assert len(latest["recentPoints"]) == 3
    assert latest["latestPoint"]["source"] == "gps_sim"

    # Acknowledge one alert and delete device cleanly
    first_alert_id = latest["alerts"][0]["id"]
    ack_resp = client.post(
        f"/tracker/alerts/{first_alert_id}/ack", headers=auth_headers
    )
    assert ack_resp.status_code == 200
    assert ack_resp.json()["acknowledged"] is True

    latest_after = client.get("/tracker/latest", headers=auth_headers).json()
    assert latest_after["unackedAlertsCount"] == 1

    del_resp = client.delete(f"/tracker/devices/{device_id}", headers=auth_headers)
    assert del_resp.status_code == 204


def test_tracker_user_isolation(make_client, test_settings: Settings) -> None:
    invite_settings = test_settings.model_copy(
        update={"allow_registration": True, "registration_invite_code": None}
    )
    with make_client(invite_settings) as tc:
        u1 = tc.post(
            "/auth/login",
            json={"username": "owner", "password": test_settings.owner_password},
        ).json()["accessToken"]
        u2 = tc.post(
            "/auth/register",
            json={"email": "other@iqube.app", "password": "strong-password-2"},
        ).json()["accessToken"]

        created = tc.post(
            "/tracker/devices",
            headers={"Authorization": f"Bearer {u1}"},
            json={"name": "Owner ESP32"},
        ).json()

        # Other user cannot see or delete Owner's tracker
        assert (
            tc.get(
                "/tracker/devices", headers={"Authorization": f"Bearer {u2}"}
            ).json()
            == []
        )
        assert (
            tc.delete(
                f"/tracker/devices/{created['id']}",
                headers={"Authorization": f"Bearer {u2}"},
            ).status_code
            == 404
        )
