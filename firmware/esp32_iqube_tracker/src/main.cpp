#include <Arduino.h>
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <HardwareSerial.h>
#include <TinyGPSPlus.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>

#if __has_include("config.h")
  #include "config.h"
#else
  #include "config.h.example"
#endif

#if ENABLE_TVS_BLE_BRIDGE
  #include <NimBLEDevice.h>
#endif

#if USE_CELLULAR_SIM
  #define SerialMon Serial
  HardwareSerial SerialAT(2);
  #include <TinyGsmClient.h>
  TinyGsm modem(SerialAT);
  TinyGsmClient gsmClient(modem);
#endif

HardwareSerial gpsSerial(1);
TinyGPSPlus gps;

volatile bool g_motionTriggered = false;
unsigned long g_lastPostMs = 0;
unsigned long g_lastMotionPostMs = 0;

// Cached GPS coordinates (retained indoors while parked & charging)
double g_lastLat = HAS_FALLBACK_HOME ? FALLBACK_HOME_LAT : 0.0;
double g_lastLng = HAS_FALLBACK_HOME ? FALLBACK_HOME_LNG : 0.0;
double g_lastSpeedKmh = 0.0;
bool g_hasGpsFix = HAS_FALLBACK_HOME == 1;

// Cached TVS iQube BLE state
int g_lastSoc = -1;
int g_prevSocForCharging = -1;
float g_lastDteKm = -1.0f;
bool g_hasIgnition = false;
bool g_ignitionOn = false;
bool g_isCharging = false;

#if ENABLE_TVS_BLE_BRIDGE
static const char* TVS_SERVICE_UUID = "5456534d-5647-5341-5342-454e544f5251";
static const char* TVS_NOTIFY_UUID  = "5354";
static const char* TVS_WRITE_UUID   = "5352";
static const uint8_t TVS_XOR_KEY    = 0xEB;

static volatile bool g_bleGotTelemetry = false;

static void buildTvsPhoneFrame(uint8_t* out20, uint8_t startByte, uint8_t dataId, const uint8_t* payload, size_t len) {
  out20[0] = startByte;
  out20[1] = dataId;
  for (size_t i = 0; i < 17; i++) {
    uint8_t b = (i < len) ? payload[i] : 0;
    out20[2 + i] = b ^ TVS_XOR_KEY;
  }
  out20[19] = 0xFF;
}

static void onTvsNotify(NimBLERemoteCharacteristic* /*chr*/, uint8_t* data, size_t len, bool /*isNotify*/) {
  if (len < 4) return;
  if (data[0] != 0x5A && data[0] != 0x5B) return;
  uint8_t id = data[1];

  if (id == 0x13 && len >= 5) {
    int soc = data[2];
    float dte = ((data[3] << 8) | data[4]) / 10.0f;
    if (soc >= 0 && soc <= 100) {
      if (g_prevSocForCharging >= 0 && soc > g_prevSocForCharging && (!g_hasIgnition || !g_ignitionOn)) {
        g_isCharging = true;
      }
      if (g_lastSoc < 0 || soc != g_lastSoc) {
        g_prevSocForCharging = (g_lastSoc >= 0) ? g_lastSoc : soc;
        g_lastSoc = soc;
      }
      g_bleGotTelemetry = true;
    }
    if (dte >= 0.0f && dte <= 300.0f) {
      g_lastDteKm = dte;
    }
  } else if (id == 0x11 && len >= 7) {
    uint8_t ign = data[5];
    if (ign == 0 || ign == 1) {
      g_hasIgnition = true;
      g_ignitionOn = (ign == 1);
      if (g_ignitionOn) g_isCharging = false;
    }
    int soc = data[6];
    if (soc >= 0 && soc <= 100) {
      g_lastSoc = soc;
      g_bleGotTelemetry = true;
    }
  }
}

static void pollScooterBleBrief() {
  NimBLEDevice::init("iQubeTracker");
  NimBLEScan* scan = NimBLEDevice::getScan();
  scan->setActiveScan(true);
  NimBLEScanResults results = scan->start(4, false);

  NimBLEAdvertisedDevice target;
  bool found = false;
  for (int i = 0; i < results.getCount(); i++) {
    NimBLEAdvertisedDevice dev = results.getDevice(i);
    String name = dev.getName().c_str();
    String addr = dev.getAddress().toString().c_str();
    bool matchMac = (strlen(SCOOTER_BLE_MAC) > 0) && addr.equalsIgnoreCase(SCOOTER_BLE_MAC);
    bool matchName = name.startsWith("TVSiQUBE") || dev.isAdvertisingService(NimBLEUUID(TVS_SERVICE_UUID));
    if (matchMac || matchName) {
      target = dev;
      found = true;
      break;
    }
  }
  scan->clearResults();
  if (!found) {
    NimBLEDevice::deinit(true);
    return;
  }

  NimBLEClient* client = NimBLEDevice::createClient();
  client->setConnectTimeout(5);
  if (!client->connect(&target)) {
    NimBLEDevice::deleteClient(client);
    NimBLEDevice::deinit(true);
    return;
  }

  NimBLERemoteService* svc = client->getService(TVS_SERVICE_UUID);
  if (svc != nullptr) {
    NimBLERemoteCharacteristic* notifyChr = svc->getCharacteristic(TVS_NOTIFY_UUID);
    NimBLERemoteCharacteristic* writeChr = svc->getCharacteristic(TVS_WRITE_UUID);
    if (notifyChr != nullptr && notifyChr->canNotify()) {
      notifyChr->subscribe(true, onTvsNotify);
    }
    if (writeChr != nullptr) {
      uint8_t hello[20];
      const uint8_t helloPayload[17] = {0x04, 0x00, 0x7F, 0x00, 0x00, 0x10, 0x05, 'T', 'r', 'k', 0, 0, 0, 0, 0, 0, 0x1A};
      buildTvsPhoneFrame(hello, 0x5A, 0x53, helloPayload, 17);
      writeChr->writeValue(hello, 20, true);
      delay(300);

      uint8_t hb[20];
      const uint8_t hbPayload[10] = {0x30, 0x78, 0x00, 0x02, 12, 0, 0, 0x00, 0x00, 0x05};
      buildTvsPhoneFrame(hb, 0x5B, 0x4A, hbPayload, 10);
      writeChr->writeValue(hb, 20, true);
    }

    g_bleGotTelemetry = false;
    unsigned long waitStart = millis();
    while (!g_bleGotTelemetry && millis() - waitStart < 3500) {
      delay(100);
    }
  }

  client->disconnect();
  NimBLEDevice::deleteClient(client);
  NimBLEDevice::deinit(true);
}
#endif

void IRAM_ATTR onMotionISR() {
  g_motionTriggered = true;
}

float readSupplyVoltage() {
  uint32_t mv = analogReadMilliVolts(VOLTAGE_ADC_PIN);
  return (mv / 1000.0f) * VOLTAGE_DIVIDER_SCALE;
}

void ensureWifiConnected() {
  if (WiFi.status() == WL_CONNECTED) return;
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 10000) {
    delay(250);
  }
}

bool postTelemetryPayload(const String& jsonBody) {
  if (WiFi.status() == WL_CONNECTED) {
    HTTPClient http;
    String url = String(SERVER_URL);
    bool ok = false;
    if (url.startsWith("https://")) {
      WiFiClientSecure client;
      if (ALLOW_INSECURE_TLS) {
        client.setInsecure();
      }
      if (http.begin(client, url)) {
        http.addHeader("Content-Type", "application/json");
        http.addHeader("X-Tracker-Key", TRACKER_API_KEY);
        int code = http.POST(jsonBody);
        ok = (code >= 200 && code < 300);
        Serial.printf("HTTPS Wi-Fi telemetry POST -> %d\n", code);
        http.end();
      }
    } else {
      if (http.begin(url)) {
        http.addHeader("Content-Type", "application/json");
        http.addHeader("X-Tracker-Key", TRACKER_API_KEY);
        int code = http.POST(jsonBody);
        ok = (code >= 200 && code < 300);
        Serial.printf("HTTP Wi-Fi telemetry POST -> %d\n", code);
        http.end();
      }
    }
    if (ok) return true;
  }

#if USE_CELLULAR_SIM
  if (!modem.isGprsConnected()) {
    modem.gprsConnect(SIM_APN);
  }
  if (modem.isGprsConnected()) {
    // Parse host/path from SERVER_URL or configure GSM HTTP POST here
    Serial.println("Cellular GPRS ready for fallback telemetry POST.");
  }
#endif
  return false;
}

void setup() {
  Serial.begin(115200);
  gpsSerial.begin(9600, SERIAL_8N1, GPS_RX_PIN, GPS_TX_PIN);
  pinMode(MOTION_SENSOR_PIN, INPUT_PULLDOWN);
  attachInterrupt(digitalPinToInterrupt(MOTION_SENSOR_PIN), onMotionISR, RISING);
  analogReadResolution(12);

#if USE_CELLULAR_SIM
  SerialAT.begin(SIM_BAUD, SERIAL_8N1, SIM_RX_PIN, SIM_TX_PIN);
  modem.restart();
#endif

  ensureWifiConnected();
  Serial.println("iQube ESP32 Tracker ready.");
}

void loop() {
  while (gpsSerial.available() > 0) {
    gps.encode(gpsSerial.read());
  }
  if (gps.location.isValid() && gps.location.age() < 5000) {
    g_lastLat = gps.location.lat();
    g_lastLng = gps.location.lng();
    g_lastSpeedKmh = gps.speed.isValid() ? gps.speed.kmph() : 0.0;
    g_hasGpsFix = true;
  }

  unsigned long now = millis();
  bool urgentMotion = g_motionTriggered && (now - g_lastMotionPostMs > MOTION_URGENT_COOLDOWN_MS);
  unsigned long interval = g_isCharging ? CHARGING_POST_INTERVAL_MS : NORMAL_POST_INTERVAL_MS;

  if (urgentMotion || (now - g_lastPostMs >= interval)) {
    bool motionFlag = g_motionTriggered;
    g_motionTriggered = false;
    g_lastPostMs = now;
    if (motionFlag) g_lastMotionPostMs = now;

#if ENABLE_TVS_BLE_BRIDGE
    pollScooterBleBrief();
#endif
    ensureWifiConnected();

    if (g_hasGpsFix) {
      JsonDocument doc;
      doc["lat"] = g_lastLat;
      doc["lng"] = g_lastLng;
      doc["speedKmh"] = g_lastSpeedKmh;
      doc["motionDetected"] = motionFlag;
      doc["voltage"] = readSupplyVoltage();
      if (WiFi.status() == WL_CONNECTED) {
        doc["rssi"] = WiFi.RSSI();
      }
      if (g_lastSoc >= 0) {
        doc["batteryPercent"] = g_lastSoc;
      }
      if (g_lastDteKm >= 0.0f) {
        doc["dteKm"] = g_lastDteKm;
      }
      if (g_hasIgnition) {
        doc["ignitionOn"] = g_ignitionOn;
      }
      doc["isCharging"] = g_isCharging;
      doc["source"] = (WiFi.status() == WL_CONNECTED && g_lastSoc >= 0)
                          ? "wifi_ble"
                          : (WiFi.status() == WL_CONNECTED ? "gps_wifi" : "gps_sim");

      String body;
      serializeJson(doc, body);
      postTelemetryPayload(body);
    }
  }

  delay(50);
}
