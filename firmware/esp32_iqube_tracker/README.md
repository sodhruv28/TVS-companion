# ESP32 iQube Remote Tracker & Charging Bridge

Monitors your **TVS iQube** remotely when you leave it **parked or plugged in charging** out of phone Bluetooth range.

## Capabilities
1. **Home Wi-Fi + BLE Charging Bridge (Zero SIM cost):**  
   While parked at home or plugged in charging, the ESP32 sits near the scooter (powered by a 5V USB power bank / 12V-to-5V buck converter), briefly polls the TVS iQube BLE service (`5456534d-5647-5341-5342-454e544f5251`) to read live **SoC %**, **DTE km**, **Charging state**, and **Ignition**, and pushes updates over your home Wi-Fi to your self-hosted backend (`POST /tracker/telemetry`).
2. **GPS + Optional Cellular (SIM7600 / A7670C) + Anti-Theft Motion Alert:**  
   When parked outdoors away from Wi-Fi, UART GPS (`NEO-6M` / `ATGM336H`) + vibration sensor (`SW-420` on `GPIO 27`) detect movement or geofence exit and immediately notify **iQube Cockpit** on your phone.

## Wiring Pinout (ESP32 DevKit v1)

| Module | ESP32 Pin | Notes |
|---|---|---|
| GPS TX | `GPIO 16` (RX1) | NEO-6M / ATGM336H 9600 baud |
| GPS RX | `GPIO 17` (TX1) | Optional config TX |
| Motion Sensor DO (`SW-420` / tilt) | `GPIO 27` | Triggers immediate theft alert ISR |
| Battery Voltage Divider | `GPIO 34` (ADC) | Optional 12V/LiFePO4 monitor (`33k / 10k`) |
| SIM7600 / A7670 TX/RX (optional) | `GPIO 25` / `GPIO 26` | Set `USE_CELLULAR_SIM 1` |

> **Electrical Safety Note:** If powering from the scooter's 12V accessory line, use an automotive-rated `12V -> 5V` DC-DC buck converter with an inline 2A fuse and a small LiFePO4 backup cell rather than tapping main high-voltage traction wiring.

## Quick Flash Steps
1. Open **iQube Cockpit -> Remote Tracker -> Setup Hardware Tracker** to generate your `iqtrk_...` API key.
2. Copy `include/config.h.example` to `include/config.h` and fill in `SERVER_URL`, `TRACKER_API_KEY`, `WIFI_SSID`, `WIFI_PASS`, and your garage fallback coordinates.
3. Build and upload using PlatformIO:
   ```powershell
   cd firmware/esp32_iqube_tracker
   pio run -t upload
   pio device monitor -b 115200
   ```
