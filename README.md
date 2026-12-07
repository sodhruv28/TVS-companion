# TVS iQube Companion

`app/` (Flutter Android client) · `backend/` (Python 3.12 FastAPI + PostgreSQL) · `firmware/esp32_iqube_tracker/` (ESP32 Wi-Fi/SIM/GPS + BLE bridge).  
See [PRD.md](PRD.md) for the v0.3 specification and [firmware/esp32_iqube_tracker/README.md](firmware/esp32_iqube_tracker/README.md) for remote tracker & home-charging wiring.

## Backend Quickstart (HTTPS Recommended)

1. Configure environment secrets:
   ```powershell
   cd backend
   Copy-Item .env.example .env
   # Edit POSTGRES_PASSWORD, JWT_SECRET (>=32 chars), OWNER_USERNAME, OWNER_PASSWORD
   docker compose up --build -d
   ```
   `docker-compose.yml` binds Postgres and API to `127.0.0.1` (`ALLOW_REGISTRATION=false` by default). Place Caddy (`reverse_proxy 127.0.0.1:8000`) or Tailscale Serve in front for TLS (`https://...`), since release Android builds disallow cleartext HTTP except `127.0.0.1`/`localhost`.

2. Run backend tests against PostgreSQL:
   ```powershell
   cd backend
   $env:TEST_DATABASE_URL = "postgresql+psycopg://iqube:<password>@127.0.0.1:5432/iqube_test"
   .\.venv\Scripts\python.exe -m pytest -v
   ```

## Flutter App Quickstart

```powershell
cd app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
# Build release APK pointing to your HTTPS server:
flutter build apk --release --dart-define=API_URL=https://iqube.example.com
```
For release signing, copy your keystore config into `app/android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`).

## Personal Use & Protocol Notice
BLE frame definitions (`5456534d-5647-5341-5342-454e544f5251`, DataIds `0x10`/`0x11`/`0x13`/`0x43`/`0x4A`/`0x4E`/`0x4F`/`0x53`/`0x5C`/`0x5D`/`0x63`) and cluster navigation arrow compatibility mappings are adapted strictly for **personal, non-commercial use** referencing Muthu Kumar's [iqube_ble_app](https://github.com/muthukumars/iqube_ble_app) (PolyForm Noncommercial License 1.0.0 — Required Notice: Copyright (c) 2026 Muthu Kumar).
