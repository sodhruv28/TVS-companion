# TVS iQube Companion

Offline-first Android companion app (`app/`) with a self-hosted Python 3.12 + FastAPI + PostgreSQL sync backend (`backend/`).  
See [PRD.md](PRD.md) for the core v0.2 specification.

## Backend Quickstart

```powershell
cd backend
docker compose up --build
```

Run backend tests locally:
```powershell
cd backend
.\.venv\Scripts\python.exe -m pytest -v
```

## Flutter App Quickstart

```powershell
cd app
flutter pub get
dart run build_runner build
flutter analyze
flutter test
flutter run
```

## Personal Use & Protocol Notice
BLE frame definitions (`5456534d-5647-5341-5342-454e544f5251`, DataIds `0x10`/`0x11`/`0x13`/`0x43`/`0x4A`/`0x4E`/`0x4F`/`0x53`/`0x5C`/`0x5D`/`0x63`) and cluster navigation arrow compatibility mappings are adapted for **personal, non-commercial use** referencing Muthu Kumar's `iqube_ble_app` (PolyForm Noncommercial License 1.0.0 — Required Notice: Copyright (c) 2026 Muthu Kumar).
