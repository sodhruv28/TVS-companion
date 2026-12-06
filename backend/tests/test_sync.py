import time
import uuid
from fastapi.testclient import TestClient


def test_offline_ride_and_charge_appear_on_second_install(
    client: TestClient, auth_headers: dict[str, str]
) -> None:
    ride_id = str(uuid.uuid4())
    charge_id = str(uuid.uuid4())
    parking_id = str(uuid.uuid4())
    service_id = str(uuid.uuid4())

    # Install 1 adds data offline and pushes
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

    # Install 2 logs in fresh (lastSyncedAt = null) and pulls everything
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


def test_lww_conflict_and_soft_delete(client: TestClient, auth_headers: dict[str, str]) -> None:
    charge_id = str(uuid.uuid4())

    # Newer write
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

    # Stale write with older updatedAt must be ignored
    r2 = client.post(
        "/sync",
        headers=auth_headers,
        json={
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
            }
        },
    )
    assert r2.status_code == 200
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
    # Device B syncs at T1
    b_sync1 = client.post("/sync", headers=auth_headers, json={"lastSyncedAt": None, "changes": {}})
    b_cursor = b_sync1.json()["serverTime"]
    time.sleep(0.01)

    # Device A pushes an offline ride whose client updatedAt is OLDER than b_cursor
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

    # Device B pulls incremental changes since b_cursor -> must receive offline_ride_id
    b_sync2 = client.post(
        "/sync",
        headers=auth_headers,
        json={"lastSyncedAt": b_cursor, "changes": {}},
    )
    assert b_sync2.status_code == 200
    pulled_ids = [r["id"] for r in b_sync2.json()["changes"]["rides"]]
    assert offline_ride_id in pulled_ids


def test_expenses_and_document_vault_sync_with_file_transfer(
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

    # Upload binary file for the document
    up = client.post(
        f"/documents/{doc_id}/file",
        headers=auth_headers,
        files={"file": ("rc_iqube.pdf", b"%PDF-iqube-rc", "application/pdf")},
    )
    assert up.status_code == 200
    assert up.json()["hasRemoteFile"] is True

    # Download on a second install
    dl = client.get(f"/documents/{doc_id}/file", headers=auth_headers)
    assert dl.status_code == 200
    assert dl.content == b"%PDF-iqube-rc"

    expenses = client.get("/expenses", headers=auth_headers).json()
    assert len(expenses) == 1
    assert expenses[0]["amountInr"] == 1499.0

