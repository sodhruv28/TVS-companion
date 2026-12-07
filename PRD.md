# iQube Companion App – PRD (v0.3)

**Target:** Personal, subscription-free companion app for a **TVS iQube** electric scooter (default battery: **3.4 kWh**, configurable).  
**Repo layout:** `app/` (Flutter Android client) · `backend/` (Python 3.12 FastAPI + PostgreSQL) · `PRD.md`.

---

## 1. Overview & Philosophy
A personal, offline-first Android companion app for a TVS iQube electric scooter. All core tracking (rides, parking, charging, expenses, service reminders, document vault, and local telemetry) runs directly on the phone via Drift/SQLite and native Android BLE, syncing over HTTPS to a self-hosted Python backend (`backend/`). It has **zero dependency** on TVS cloud servers.

### Goals
- Track **rides**, **parking**, **charging**, **expenses**, **documents**, and **service/reminders** in one Material 3 app.
- Stream live cluster telemetry (battery %, DTE, odometer, ignition state, handlebar buttons) over BLE (`5456534d-...`) with turn-by-turn Maps, caller ID, WhatsApp/SMS, music metadata, and local weather relays.
- Show real-world **efficiency (km/% and Wh/km)**, **estimated range**, **battery health trends**, and **running cost (₹/km)**.
- Work **100% offline-first**, with no subscriptions, no ads, and deterministic paginated sync.

### Non-goals (v1/v2)
- Remote lock/unlock, immobilizer, or hazardous vehicle control writes.
- Connecting to TVS Connect / Muthu Kumar's third-party cloud infrastructure.
- Commercial redistribution (BLE frame tables follow PolyForm Noncommercial License 1.0.0 attribution for personal use).
- Remote cellular tracking when out of Bluetooth range (reserved for Phase 3 ESP32 + GPS hardware).

---

## 2. Tech Stack (Locked)

| Area | Choice | Notes |
|---|---|---|
| Mobile Framework | Flutter (3.x stable), Dart | Android primary target (`minSdk 26`, `targetSdk 34+`) |
| State Management | `flutter_riverpod` | Explicit `Notifier` / `AsyncNotifier` providers |
| Local Database | `drift` + `sqlite3_flutter_libs` | Offline source of truth + sync state |
| GPS | `geolocator` | Android Foreground Service (`foregroundServiceType="location"`) |
| Maps | `flutter_map` + OpenStreetMap | Custom `userAgentPackageName`; offline vector/polyline fallback |
| Notifications | `flutter_local_notifications` + `timezone` | Exact alarms + `BOOT_COMPLETED` receiver |
| HTTP Client | `dio` | JWT + refresh interceptor + configurable base URL |
| Backend | Python 3.12, FastAPI, Uvicorn | Async or sync SQLAlchemy 2 |
| Database | PostgreSQL 16 + SQLAlchemy 2 + Alembic | Real Postgres for dev & `pytest` |
| Auth | `PyJWT` + `pwdlib[argon2]` | Single-owner seeded via env vars; access + refresh JWTs |
| Tests | `pytest` + `httpx` | Auth, CRUD, and offline-sync conflict/second-install tests |

---

## 3. Core Features (Phase 1 – MVP)

### 3.1 Ride Tracking
- **One-tap Start / Stop** (plus Pause/Resume).
- **Crash-safe persistence:** Tapping Start immediately inserts a `rides` row (`endedAt = null`, `status = 'active'`). Filtered `ride_points` are flushed to Drift in batches during the ride so process death never loses a ride; on app restart, an active ride resumes cleanly.
- **Android Foreground Service:** Uses `geolocator` `AndroidSettings` with persistent notification (`foregroundServiceType="location"`), so recording continues with the screen locked.
- **GPS filtering & battery efficiency:**
  - Discard points with `accuracy > 35 m` or impossible speed spikes (`> 110 km/h`).
  - Adaptive distance filter (`10 m` while moving); ignore stationary drift `< 4 m`.
  - Compute distance via Haversine sum of filtered points; `avgSpeed` = moving distance / active duration; `maxSpeed` from filtered points.
  - Auto-pause / idle reminder if stationary for > 10 min so forgotten rides don't ruin stats.
- **Auto-park on stop:** Ending a ride automatically saves a `parking_spots` entry (marked `isAutoSaved = true`) at the final valid GPS point.
- **Optional ride mode tag:** `eco` | `power` | `mixed` (default `mixed`).
- **History & detail:** List of rides + detail view with route polyline on `flutter_map`, start/end pins, distance, duration, avg/top speed.

### 3.2 Parking Saver
- **One-tap "Save parking spot"** on Home (plus auto-save on ride end).
- Shows latest parking pin on `flutter_map` alongside current GPS location, **Haversine distance**, **compass bearing / direction arrow** (works 100% offline), optional note, and an **"Open in Maps"** button (`geo:lat,lng`) for street-level turn-by-turn walking directions when needed.

### 3.3 Charging Log
- Add/edit a charge session: `startedAt`, `endedAt`, `startPercent` (0–100), `endPercent` (0–100), optional `odometerKm`, optional `kWh` (if omitted, estimated as `((endPercent - startPercent) / 100) * batteryCapacityKwh / chargerEfficiency`), optional `costInr` (if omitted, estimated as `kWh * electricityRateInr`), and `note`.
- Calculations:
  - `% gained = endPercent - startPercent`
  - `Cost per charge = costInr`
  - **Real-world cost per km:**
    - If consecutive charge sessions include `odometerKm`, session `costPerKm = costInr / deltaOdometerKm`.
    - Otherwise, fleet/period `costPerKm = sum(charge costInr) / sum(tracked ride distanceKm)` (also displayed on Dashboard & Charging summary).

### 3.4 Service & Reminders
- EV-appropriate default templates (**no PUC** since EVs are exempt in India):
  - Periodic Service (e.g. every 4,000 km / 6 months)
  - Insurance Expiry (annual)
  - Extended / Battery Warranty Check
  - Tyre Pressure Check (e.g. every 14–30 days)
  - Custom items
- **Recurring support & history:** Marking a `service_items` entry **Done** writes a `service_logs` record (`completedAt`, `odometerKm`, `costInr`, `note`). If the item has `recurrenceDays` or `recurrenceKm`, its next `dueDate` / `dueKm` advances automatically; one-off items set `doneAt` and move to completed.
- **Reliable local notifications:** Scheduled `leadTimeDays` before `dueDate` using `flutter_local_notifications` with `AndroidScheduleMode.exactAllowWhileIdle` (graceful fallback if exact-alarm permission is denied) + `RECEIVE_BOOT_COMPLETED` receiver so alarms survive device reboots.

### 3.5 Home Dashboard
- **Odometer card (baseline model):** `displayedOdometer = baselineOdometerKm + sum(completed rides ended after baselineSetAt)`. Tapping allows setting the scooter's real odometer reading, which updates the baseline cleanly.
- **Active/Quick Ride CTA** (Start Ride / Resume Active Ride) & **One-tap Save Parking**.
- **Last ride summary**, **latest parking spot** (one-tap map open), **last charge + running cost/km**, and **upcoming service reminders**.
- **Sync status pill** (Offline / Synced / Pending count + manual Sync Now).

### 3.6 Settings
- Scooter defaults: `batteryCapacityKwh` (default `3.4`), `chargerEfficiency` (default `0.88`), `electricityRateInr` (default `8.0`), `units` (`km` | `miles`), `reminderLeadDays` (default `7`).
- Backend sync settings: `serverUrl`, login/logout status, manual **Sync Now**, last synced timestamp.
- **Data export:** Export all local rides, charges, parking spots, and service records as JSON or CSV via Android Share Sheet (`share_plus`).

---

## 4. Data Model & Sync Contract

### 4.1 Common Sync Columns (All Synced Entities)
Every synced table carries:
- `id` (`UUID v4` string, client-generated, `<= 36` chars) + composite primary key `(id, user_id)` in PostgreSQL
- `updatedAt` (UTC timestamp — client mutation time clamped server-side to prevent far-future clock abuse)
- `deletedAt` (nullable UTC timestamp — **soft delete**)
- **Server-only:** `serverUpdatedAt` (monotonic UTC timestamp assigned by Postgres on write, used for paginated incremental `since` pull cursors)
- **Client-only (Drift):** `isDirty` (bool) — tracks unpushed local edits.

### 4.2 Entities
1. **`rides`**: `id`, `startedAt`, `endedAt`, `status` (`active` | `completed`), `distanceKm`, `durationSec`, `avgSpeed`, `maxSpeed`, `startLat`, `startLng`, `endLat`, `endLng`, `rideMode` (`eco` | `power` | `mixed`), `pointsJson`, `updatedAt`, `deletedAt`.
2. **`parking_spots`**: `id`, `rideId` (nullable), `lat`, `lng`, `savedAt`, `isAutoSaved`, `note`, `updatedAt`, `deletedAt`.
3. **`charge_sessions`**: `id`, `startedAt`, `endedAt`, `startPercent`, `endPercent`, `kwh`, `costInr`, `odometerKm` (nullable), `note`, `updatedAt`, `deletedAt`.
4. **`service_items`**: `id`, `title`, `type`, `dueDate` (nullable), `dueKm` (nullable), `recurrenceDays` (nullable), `recurrenceKm` (nullable), `doneAt` (nullable), `note`, `updatedAt`, `deletedAt`.
5. **`service_logs`**: `id`, `serviceItemId` (nullable), `title`, `completedAt`, `odometerKm` (nullable), `costInr` (nullable), `note`, `updatedAt`, `deletedAt`.
6. **`settings`** (`uq_settings_user_key` per user): `id`, `key`, `value`, `updatedAt`, `deletedAt`.
7. **`expenses`**: `id`, `date`, `category`, `amountInr`, `odometerKm` (nullable), `note`, `updatedAt`, `deletedAt`.
8. **`documents`** (Document Vault + `/documents/{id}/file` capped binary upload): `id`, `title`, `docType`, `fileName`, `mimeType`, `fileSize`, `hasRemoteFile`, `expiryDate` (nullable), `note`, `updatedAt`, `deletedAt`.

### 4.3 `POST /sync` & Auth Contract
- **Auth:** `Authorization: Bearer <access_token>` (single owner bootstrapped from `OWNER_USERNAME` / `OWNER_PASSWORD`; public registration disabled by default via `ALLOW_REGISTRATION=false`, optional `REGISTRATION_INVITE_CODE`, login rate-limited, refresh token rotation + `revoked_tokens` table, `/auth/logout` revocation; deployed over HTTPS via Caddy or Tailscale).
- **Paginated sync:** `POST /sync` returns `serverTime`, `hasMore`, `nextCursor`, and `rejectedIds` plus winning server rows for stale client pushes so local state never silently diverges.
- **Request:**
  ```json
  {
    "lastSyncedAt": "2026-12-06T12:00:00Z",
    "changes": {
      "rides": [ ... ],
      "parkingSpots": [ ... ],
      "chargeSessions": [ ... ],
      "serviceItems": [ ... ],
      "serviceLogs": [ ... ],
      "settings": [ ... ]
    }
  }
  ```
- **Server resolution:**
  - For each incoming item: if `id` does not exist, insert with `serverUpdatedAt = now_utc()`. If it exists and `incoming.updatedAt >= existing.updatedAt`, update fields + `serverUpdatedAt = now_utc()`. Otherwise ignore stale incoming write (server version wins).
  - Query all rows across all 6 tables where `serverUpdatedAt > lastSyncedAt` (or all rows if `lastSyncedAt == null`).
- **Response:**
  ```json
  {
    "serverTime": "2026-12-06T12:30:00Z",
    "changes": {
      "rides": [ ... ],
      "parkingSpots": [ ... ],
      "chargeSessions": [ ... ],
      "serviceItems": [ ... ],
      "serviceLogs": [ ... ],
      "settings": [ ... ]
    }
  }
  ```
- **Client application:** Apply incoming server records where `server.updatedAt >= local.updatedAt` (or `!local.isDirty`), clear `isDirty` on pushed items whose local `updatedAt` hasn't changed mid-flight, save `lastSyncedAt = response.serverTime`, and reschedule local notifications if `service_items` changed.

---

## 5. Screens & Navigation
Bottom Navigation (5 tabs):
1. **Home** — Dashboard (odometer, quick ride, quick parking, summaries, sync badge)
2. **Rides** — Live ride tracker (Start/Pause/Stop + live map/stats) + Ride History & Detail
3. **Charge** — Charging summary (avg cost/km, total kWh/spend) + Charge Log & Add/Edit sheet
4. **Service** — Upcoming/Overdue reminders + Service History + Add/Complete flow
5. **More** — Parking Map + Settings + Sync & Export

---

## 6. Roadmap
- **Phase 1 (MVP):** Everything above (`app/` + `backend/` + `docker-compose.yml` + `pytest`).
- **Phase 2:** Charts (`fl_chart`: km/%, cost/km trend, monthly spend), `expenses` tracker + `/expenses`, web/restore tools.
- **Phase 3 (Optional):** External ESP32 + GPS + SIM tracker for live parked location & geofencing.
- **Phase 4 (Optional, Experimental):** Read-only TVS Connect integration if ever viable.
