import time
import uuid
from fastapi.testclient import TestClient

from app.config import Settings


def test_offline_ride_and_charge_appear_on_second_install(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    ride_id = str(uuid.uuid4())
    charge_id = str(uuid.uuid4())
    parking_id = str(uuid.uuid4())
    service_id = str(uuid.uuid4())

    push_resp = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "lastSyncedAt": None,
            "changes": {
                "rides": [
                    {
                        "id": ride_id,
                        "updatedAt": "2026-12-06T10:25:00Z",
                        "startedAt": "2026-12-06T10:00:00Z",
                        "endedAt": "2026-12-06T10:20:00Z",
                        "status": "completed",
                        "distanceKm": 8.4,
                        "durationSec": 1200,
                        "avgSpeed": 25.2,
                        "maxSpeed": 48.5,
                        "startLat": 12.9716,
                        "startLng": 77.5946,
                        "endLat": 12.9352,
                        "endLng": 77.6245,
                        "rideMode": "eco",
                        "points": [
                            {
                                "lat": 12.9716,
                                "lng": 77.5946,
                                "speed": 0.0,
                                "accuracy": 8.0,
                                "timestamp": "2026-12-06T10:00:00Z",
                            },
                            {
                                "lat": 12.9352,
                                "lng": 77.6245,
                                "speed": 22.0,
                                "accuracy": 6.0,
                                "timestamp": "2026-12-06T10:20:00Z",
                            },
                        ],
                    }
                ],
                "parkingSpots": [
                    {
                        "id": parking_id,
                        "updatedAt": "2026-12-06T10:20:05Z",
                        "rideId": ride_id,
                        "lat": 12.9352,
                        "lng": 77.6245,
                        "savedAt": "2026-12-06T10:20:05Z",
                        "isAutoSaved": True,
                        "note": "Basement pillar B4",
                    }
                ],
                "chargeSessions": [
                    {
                        "id": charge_id,
                        "updatedAt": "2026-12-06T11:30:00Z",
                        "startedAt": "2026-12-06T10:30:00Z",
                        "endedAt": "2026-12-06T11:30:00Z",
                        "startPercent": 24,
                        "endPercent": 80,
                        "kwh": 2.16,
                        "costInr": 17.28,
                        "odometerKm": 3420.5,
                        "note": "Home charger",
                    }
                ],
                "serviceItems": [
                    {
                        "id": service_id,
                        "updatedAt": "2026-12-06T11:35:00Z",
                        "title": "Periodic Service",
                        "type": "service",
                        "dueDate": "2027-03-01T00:00:00Z",
                        "dueKm": 4000.0,
                        "recurrenceDays": 180,
                        "recurrenceKm": 4000.0,
                    }
                ],
                "settings": [
                    {
                        "id": str(uuid.uuid4()),
                        "updatedAt": "2026-12-06T09:00:00Z",
                        "key": "batteryCapacityKwh",
                        "value": "3.4",
                    }
                ],
            },
        },
    )
    assert push_resp.status_code == 200

    pull_resp = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": None, "changes": {}},
    )
    assert pull_resp.status_code == 200
    changes = pull_resp.json()["changes"]
    assert len(changes["rides"]) == 1
    assert changes["rides"][0]["id"] == ride_id
    assert len(changes["rides"][0]["points"]) == 2
    assert changes["chargeSessions"][0]["id"] == charge_id
    assert changes["parkingSpots"][0]["id"] == parking_id
    assert changes["serviceItems"][0]["id"] == service_id
    assert changes["settings"][0]["value"] == "3.4"


def test_lww_conflict_returns_server_winner_and_rejected_id(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    charge_id = str(uuid.uuid4())

    r1 = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "chargeSessions": [
                    {
                        "id": charge_id,
                        "updatedAt": "2026-12-06T12:00:00Z",
                        "startedAt": "2026-12-06T11:00:00Z",
                        "startPercent": 30,
                        "endPercent": 90,
                        "costInr": 20.0,
                        "note": "Newer note",
                    }
                ]
            }
        },
    )
    assert r1.status_code == 200
    cursor = r1.json()["serverTime"]

    # Stale write with older updatedAt must be flagged in rejectedIds AND server copy returned
    r2 = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "lastSyncedAt": cursor,
            "changes": {
                "chargeSessions": [
                    {
                        "id": charge_id,
                        "updatedAt": "2026-12-06T11:45:00Z",
                        "startedAt": "2026-12-06T11:00:00Z",
                        "startPercent": 30,
                        "endPercent": 80,
                        "costInr": 15.0,
                        "note": "Stale note",
                    }
                ]
            },
        },
    )
    assert r2.status_code == 200
    body = r2.json()
    assert charge_id in body["rejectedIds"]["chargeSessions"]
    returned = [c for c in body["changes"]["chargeSessions"] if c["id"] == charge_id]
    assert len(returned) == 1
    assert returned[0]["note"] == "Newer note"
    assert client.get("/charges", headers=auth_headers).json()[0]["note"] == "Newer note"

    # Soft delete with newer timestamp hides item from active list but propagates in sync
    r3 = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "chargeSessions": [
                    {
                        "id": charge_id,
                        "updatedAt": "2026-12-06T12:05:00Z",
                        "deletedAt": "2026-12-06T12:05:00Z",
                        "startedAt": "2026-12-06T11:00:00Z",
                        "startPercent": 30,
                        "endPercent": 90,
                    }
                ]
            }
        },
    )
    assert r3.status_code == 200
    assert client.get("/charges", headers=auth_headers).json() == []


def test_late_offline_edit_still_pulled_via_server_timestamp(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    b_sync1 = client.post("/sync", headers=auth_headers, json={"lastSyncedAt": None, "changes": {}})
    b_cursor = b_sync1.json()["serverTime"]
    time.sleep(0.01)

    offline_ride_id = str(uuid.uuid4())
    client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "rides": [
                    {
                        "id": offline_ride_id,
                        "updatedAt": "2026-12-01T08:00:00Z",
                        "startedAt": "2026-12-01T07:45:00Z",
                        "endedAt": "2026-12-01T08:00:00Z",
                        "status": "completed",
                        "distanceKm": 5.0,
                        "durationSec": 900,
                        "avgSpeed": 20.0,
                        "maxSpeed": 40.0,
                        "points": [],
                    }
                ]
            }
        },
    )

    b_sync2 = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": b_cursor, "changes": {}},
    )
    assert b_sync2.status_code == 200
    pulled_ids = [r["id"] for r in b_sync2.json()["changes"]["rides"]]
    assert offline_ride_id in pulled_ids


def test_schema_validation_blocks_oversized_and_out_of_range_inputs(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    bad_title = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "serviceItems": [
                    {
                        "id": str(uuid.uuid4()),
                        "updatedAt": "2026-12-06T10:00:00Z",
                        "title": "X" * 500,
                    }
                ]
            }
        },
    )
    assert bad_title.status_code == 422

    negative_distance = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "rides": [
                    {
                        "id": str(uuid.uuid4()),
                        "updatedAt": "2026-12-06T10:00:00Z",
                        "startedAt": "2026-12-06T09:50:00Z",
                        "distanceKm": -5.0,
                    }
                ]
            }
        },
    )
    assert negative_distance.status_code == 422

    bad_lat = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "parkingSpots": [
                    {
                        "id": str(uuid.uuid4()),
                        "updatedAt": "2026-12-06T10:00:00Z",
                        "savedAt": "2026-12-06T10:00:00Z",
                        "lat": 999.0,
                        "lng": 77.5,
                    }
                ]
            }
        },
    )
    assert bad_lat.status_code == 422


def test_cross_user_same_record_id_does_not_collide(
    make_client, test_settings: Settings
) -> None:
    invite_settings = test_settings.model_copy(
        update={"allow_registration": True, "registration_invite_code": None}
    )
    shared_id = str(uuid.uuid4())
    with make_client(invite_settings) as tc:
        u1 = tc.post(
            "/auth/login",
            json={"username": "owner", "password": test_settings.owner_password},
        ).json()["accessToken"]
        u2 = tc.post(
            "/auth/register",
            json={"email": "second@iqube.app", "password": "strong-password-2"},
        ).json()["accessToken"]

        payload = {
            "changes": {
                "parkingSpots": [
                    {
                        "id": shared_id,
                        "updatedAt": "2026-12-06T10:00:00Z",
                        "savedAt": "2026-12-06T10:00:00Z",
                        "lat": 12.97,
                        "lng": 77.59,
                        "note": "Owner spot",
                    }
                ]
            }
        }
        assert tc.post("/sync", headers={"Authorization": f"Bearer {u1}"}, json=payload).status_code == 200

        payload2 = {
            "changes": {
                "parkingSpots": [
                    {
                        "id": shared_id,
                        "updatedAt": "2026-12-06T10:01:00Z",
                        "savedAt": "2026-12-06T10:01:00Z",
                        "lat": 13.01,
                        "lng": 77.62,
                        "note": "Second user spot",
                    }
                ]
            }
        }
        r2 = tc.post("/sync", headers={"Authorization": f"Bearer {u2}"}, json=payload2)
        assert r2.status_code == 200
        assert tc.get("/parking", headers={"Authorization": f"Bearer {u1}"}).json()[0]["note"] == "Owner spot"
        assert tc.get("/parking", headers={"Authorization": f"Bearer {u2}"}).json()[0]["note"] == "Second user spot"


def test_sync_pagination_returns_all_records_across_pages(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    spots = [
        {
            "id": str(uuid.uuid4()),
            "updatedAt": "2026-12-06T10:00:00Z",
            "savedAt": "2026-12-06T10:00:00Z",
            "lat": 12.9 + i * 0.001,
            "lng": 77.5 + i * 0.001,
            "note": f"Spot {i}",
        }
        for i in range(5)
    ]
    assert client.post(
        "/sync",
        headers=auth_headers,
        json={"changes": {"parkingSpots": spots}},
    ).status_code == 200

    p1 = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": None, "limit": 2, "changes": {}},
    ).json()
    assert p1["hasMore"] is True
    assert len(p1["changes"]["parkingSpots"]) == 2

    p2 = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": p1["nextCursor"], "limit": 2, "changes": {}},
    ).json()
    assert p2["hasMore"] is True
    assert len(p2["changes"]["parkingSpots"]) == 2

    p3 = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": p2["nextCursor"], "limit": 2, "changes": {}},
    ).json()
    assert p3["hasMore"] is False
    assert len(p3["changes"]["parkingSpots"]) == 1

    collected = {
        s["id"]
        for page in (p1, p2, p3)
        for s in page["changes"]["parkingSpots"]
    }
    assert len(collected) == 5


def test_expenses_and_document_vault_sync_with_size_limit(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    exp_id = str(uuid.uuid4())
    doc_id = str(uuid.uuid4())

    sync_resp = client.post(
        "/sync",
        headers=auth_headers,
        json={
            "changes": {
                "expenses": [
                    {
                        "id": exp_id,
                        "updatedAt": "2026-12-06T14:00:00Z",
                        "date": "2026-12-06T13:30:00Z",
                        "category": "accessories",
                        "amountInr": 1499.0,
                        "odometerKm": 24095.0,
                        "note": "Helmet visor",
                    }
                ],
                "documents": [
                    {
                        "id": doc_id,
                        "updatedAt": "2026-12-06T14:05:00Z",
                        "title": "Registration Certificate",
                        "docType": "rc",
                        "fileName": "rc_iqube.pdf",
                        "mimeType": "application/pdf",
                        "fileSize": 13,
                        "hasRemoteFile": False,
                    }
                ],
            }
        },
    )
    assert sync_resp.status_code == 200

    # Oversized upload must be rejected with 413 (cap in test_settings is 64 KB)
    oversized = client.post(
        f"/documents/{doc_id}/file",
        headers=auth_headers,
        files={"file": ("huge.pdf", b"A" * (70 * 1024), "application/pdf")},
    )
    assert oversized.status_code == 413

    up = client.post(
        f"/documents/{doc_id}/file",
        headers=auth_headers,
        files={"file": ("rc_iqube.pdf", b"%PDF-iqube-rc", "application/pdf")},
    )
    assert up.status_code == 200
    assert up.json()["hasRemoteFile"] is True

    dl = client.get(f"/documents/{doc_id}/file", headers=auth_headers)
    assert dl.status_code == 200
    assert dl.content == b"%PDF-iqube-rc"

    expenses = client.get("/expenses", headers=auth_headers).json()
    assert len(expenses) == 1
    assert expenses[0]["amountInr"] == 1499.0
