#pragma once
/*
  FtCan.h — FuelTech FTCAN 2.0 receiver (FT450 / FT550 / FT600 / FT500 ECUs and FT CAN accessories).

  Hardware (same wiring as tpsCanRca450.cpp):
    MCP2515 module  CS -> GPIO5   INT -> GPIO27   SCK -> GPIO18   MISO -> GPIO19   MOSI -> GPIO23
                    VCC 5V, GND common with the ESP32; CAN-H / CAN-L to the FuelTech CAN bus.
    Bus: CAN 2.0B, 29-bit extended IDs, 1 Mbps.
    Set MCP2515_CRYSTAL to the crystal printed on the module (8 MHz on most blue modules).

  Protocol (FuelTech "FTCAN 2.0 protocol" document):
    29-bit ID = ProductID (bits 28-14) | DataFieldID (bits 13-11) | MessageID (bits 10-0)
      ProductID 0x5000-0x501F FT500, 0x5020-0x503F FT600 family (FT450/FT550/FT600 broadcast as 0x5020).
      DataFieldID 0x00 standard CAN, 0x01 standard via bridge, 0x02 FTCAN 2.0, 0x03 FTCAN 2.0 via bridge.
      MessageID 0x0FF/0x1FF/0x2FF/0x3FF = real-time broadcast (critical/high/medium/low priority),
                0x600-0x608 = "simplified" broadcast, fixed layout, 4 x int16 per frame (DataFieldID 0x00).
    FTCAN 2.0 data field: byte0 = 0xFF single packet, or segment index 0x00..0xFE.
      Segment 0: byte1-2 = total payload length (11 bits), bytes 3-7 payload. Next segments: bytes 1-7 payload.
    Payload = list of 4-byte measures: MeasureID (uint16 BE) + value (int16 BE).
      MeasureID bit0 = 1 means "status" instead of value; DataID = MeasureID >> 1.

  Everything received is stored by DataID (raw int16), so the whole real-time stream is available
  (/can dump), not only the values shown on the dashboard.
*/

#include <SPI.h>
#include <mcp_can.h>

#ifndef MCP2515_CRYSTAL
#define MCP2515_CRYSTAL MCP_8MHZ      // change to MCP_16MHZ for 16 MHz modules
#endif

static const uint8_t CAN_PIN_CS   = 5;
static const uint8_t CAN_PIN_INT  = 27;
static const uint8_t CAN_PIN_SCK  = 18;
static const uint8_t CAN_PIN_MISO = 19;
static const uint8_t CAN_PIN_MOSI = 23;

// ---------- Measure catalogue (DataID = MeasureID >> 1) ----------
struct FtMeasureInfo { uint16_t dataId; const char *key; const char *name; const char *unit; float mult; };

static const FtMeasureInfo FT_MEASURES[] = {
  { 0x0001, "tps",      "TPS",                    "%",     0.1f   },
  { 0x0002, "map",      "MAP",                    "bar",   0.001f },
  { 0x0003, "airt",     "Temp. ar",               "C",     0.1f   },
  { 0x0004, "engt",     "Temp. motor",            "C",     0.1f   },
  { 0x0005, "oilp",     "Pressao oleo",           "bar",   0.001f },
  { 0x0006, "fuelp",    "Pressao comb.",          "bar",   0.001f },
  { 0x0007, "waterp",   "Pressao agua",           "bar",   0.001f },
  { 0x0008, "launch",   "Modo largada",           "",      1.0f   },
  { 0x0009, "batt",     "Bateria",                "V",     0.01f  },
  { 0x000A, "speed",    "Vel. tracao",            "km/h",  0.1f   },
  { 0x000B, "dspeed",   "Vel. arrasto",           "km/h",  0.1f   },
  { 0x000C, "wfl",      "Roda diant. esq.",       "km/h",  0.1f   },
  { 0x000D, "wfr",      "Roda diant. dir.",       "km/h",  0.1f   },
  { 0x000E, "wrl",      "Roda tras. esq.",        "km/h",  0.1f   },
  { 0x000F, "wrr",      "Roda tras. dir.",        "km/h",  0.1f   },
  { 0x0010, "dsrpm",    "RPM cardan",             "rpm",   1.0f   },
  { 0x0011, "gear",     "Marcha",                 "",      1.0f   },
  { 0x0025, "lambl",    "Lambda banco esq.",      "",      0.001f },
  { 0x0026, "lambr",    "Lambda banco dir.",      "",      0.001f },
  { 0x0027, "lambda",   "Lambda escape",          "",      0.001f },
  { 0x003D, "egt",      "EGT escape",             "C",     0.1f   },
  { 0x0042, "rpm",      "RPM",                    "rpm",   1.0f   },
  { 0x0043, "inja",     "Injecao A tempo",        "ms",    0.01f  },
  { 0x0044, "injb",     "Injecao B tempo",        "ms",    0.01f  },
  { 0x0045, "dutya",    "Injecao A duty",         "%",     0.1f   },
  { 0x0046, "dutyb",    "Injecao B duty",         "%",     0.1f   },
  { 0x0047, "ign",      "Ponto ignicao",          "graus", 0.1f   },
  { 0x0048, "twostep",  "2-Step",                 "",      1.0f   },
  { 0x0049, "threestep","3-Step",                 "",      1.0f   },
  { 0x004A, "burnout",  "Burnout",                "",      1.0f   },
  { 0x004B, "cut",      "Corte ECU",              "%",     1.0f   },
  { 0x004C, "ac",       "Ar condicionado",        "",      1.0f   },
  { 0x004D, "fan",      "Eletroventilador",       "",      1.0f   },
  { 0x0051, "lambavg",  "Lambda media",           "",      0.001f },
  { 0x008A, "transt",   "Temp. cambio",           "C",     0.1f   },
  { 0x008C, "oilt",     "Temp. oleo",             "C",     0.1f   },
  { 0x008D, "pitlimit", "Pit limit",              "",      1.0f   },
  { 0x0150, "fuelflow", "Fluxo comb.",            "L/min", 0.01f  },
  { 0x0151, "brakep",   "Pressao freio",          "bar",   0.001f },
  { 0x0171, "shockfr",  "Suspensao DD",           "",      0.001f },
  { 0x0172, "shockfl",  "Suspensao DE",           "",      0.001f },
  { 0x0173, "shockrr",  "Suspensao TD",           "",      0.001f },
  { 0x0174, "shockrl",  "Suspensao TE",           "",      0.001f },
};
static const uint16_t FT_MEASURE_COUNT = sizeof(FT_MEASURES) / sizeof(FT_MEASURES[0]);

// DataIDs at each position of the simplified packets 0x600-0x608 (0 = not in the catalogue).
static const uint16_t FT_SIMPLIFIED[9][4] = {
  { 0x0001, 0x0002, 0x0003, 0x0004 },   // 0x600 TPS, MAP, air temp, engine temp
  { 0x0005, 0x0006, 0x0007, 0x0011 },   // 0x601 oil p, fuel p, water p, gear
  { 0x0027, 0x0042, 0x008C, 0x008D },   // 0x602 exhaust O2, RPM, oil temp, pit limit
  { 0x000D, 0x000C, 0x000F, 0x000E },   // 0x603 wheel speeds FR, FL, RR, RL
  { 0,      0,      0,      0      },   // 0x604 traction control (not mapped)
  { 0x0171, 0x0172, 0x0173, 0x0174 },   // 0x605 shock sensors FR, FL, RR, RL
  { 0,      0,      0,      0      },   // 0x606 g-force / yaw (not mapped)
  { 0,      0x0150, 0x0043, 0x0044 },   // 0x607 lambda corr., fuel flow, inj A, inj B
  { 0x008C, 0x008A, 0,      0x0151 },   // 0x608 oil temp, trans temp, consumption, brake p
};

class FtCan {
public:
  static const uint16_t MAX_DATA_ID = 0x01C0;   // covers the whole documented MeasureID table

  bool     ready = false;
  uint32_t frames = 0, framesFt = 0, measures = 0, segErrors = 0;
  uint32_t lastFrameMs = 0, lastEcuMs = 0;
  uint32_t lastId = 0;
  bool     rawLog = false;                      // print every frame on Serial (sniffer / CAN portal)
  bool     listenOnly = false;                  // MCP2515 listen-only: never transmits or ACKs
  uint16_t kbps = 1000;

  // FT300 (request/response, 250 kbit/s, 11-bit IDs) - see AP_Motorsport FT300 CAN notes:
  // request 0x7B0 [2F 10 02] -> response 0x300 [6F 10 00 b3 b4 rpmL rpmH]
  uint16_t ft300Rpm = 0;
  float    ft300Tps = 0;
  uint32_t lastFt300Ms = 0;
  bool ft300Live() const { return ready && lastFt300Ms && millis() - lastFt300Ms < 1500; }

  // speed: 125 | 250 | 500 | 1000 kbit/s. listen: listen-only (sniffer, no transmit).
  bool begin(uint16_t speedKbps = 1000, bool listen = false) {
    pinMode(CAN_PIN_INT, INPUT);
    SPI.begin(CAN_PIN_SCK, CAN_PIN_MISO, CAN_PIN_MOSI, CAN_PIN_CS);
    uint8_t sp = speedKbps == 125 ? CAN_125KBPS : speedKbps == 250 ? CAN_250KBPS
               : speedKbps == 500 ? CAN_500KBPS : CAN_1000KBPS;
    ready = (mcp.begin(MCP_ANY, sp, MCP2515_CRYSTAL) == CAN_OK);
    if (ready) mcp.setMode(listen ? MCP_LISTENONLY : MCP_NORMAL);
    kbps = speedKbps;
    listenOnly = listen;
    return ready;
  }

  // Transmit one frame (refused in listen-only mode). Returns true when queued.
  bool send(uint32_t id, bool ext, uint8_t len, const uint8_t *data) {
    if (!ready || listenOnly || len > 8) return false;
    uint8_t buf[8];
    memcpy(buf, data, len);
    return mcp.sendMsgBuf(id, ext ? 1 : 0, len, buf) == CAN_OK;
  }

  // Drain pending frames (bounded so video and Bluetooth keep running). Call every loop.
  void poll() {
    if (!ready) return;
    for (int n = 0; n < 24; n++) {
      if (digitalRead(CAN_PIN_INT) == HIGH && mcp.checkReceive() != CAN_MSGAVAIL) break;
      unsigned long id = 0;
      uint8_t ext = 0, len = 0, d[8] = { 0 };
      if (mcp.readMsgBuf(&id, &ext, &len, d) != CAN_OK) break;
      handleFrame(id, ext, len, d);
    }
  }

  // True while the ECU keeps sending (last measure < 1 s ago).
  bool ecuLive() const { return ready && lastEcuMs && millis() - lastEcuMs < 1000; }

  bool has(uint16_t dataId) const {
    return dataId < MAX_DATA_ID && (seen[dataId >> 3] & (1 << (dataId & 7)));
  }
  int16_t raw(uint16_t dataId) const { return dataId < MAX_DATA_ID ? values[dataId] : 0; }

  // Scaled value for catalogued measures (raw value for unknown ones).
  float get(uint16_t dataId, float fallback = 0) const {
    if (!has(dataId)) return fallback;
    const FtMeasureInfo *m = info(dataId);
    return values[dataId] * (m ? m->mult : 1.0f);
  }

  static const FtMeasureInfo *info(uint16_t dataId) {
    for (uint16_t i = 0; i < FT_MEASURE_COUNT; i++) if (FT_MEASURES[i].dataId == dataId) return &FT_MEASURES[i];
    return nullptr;
  }

  uint16_t seenCount() const {
    uint16_t c = 0;
    for (uint16_t i = 0; i < MAX_DATA_ID; i++) if (has(i)) c++;
    return c;
  }

  // Feed a frame as if it came from the bus (self-test without a FuelTech).
  void inject(uint32_t id, uint8_t len, const uint8_t *d) { handleFrame(id, 1, len, d); }

  // Self-test: simplified packets + the segmented 0x140811FF broadcast that
  // tpsCanRca450.cpp decodes (RPM first, TPS second). Returns a report line.
  String selfTest() {
    clear();
    const uint8_t s600[8] = { 0x01, 0xC7, 0x04, 0xB0, 0x01, 0x2C, 0x03, 0x89 };  // TPS 45.5, MAP 1.2, air 30.0, eng 90.5
    const uint8_t s602[8] = { 0x03, 0xB6, 0x0D, 0xAC, 0x03, 0xE8, 0x00, 0x00 };  // lambda 0.950, RPM 3500, oil 100.0
    inject(0x14080600, 8, s600);
    inject(0x14080602, 8, s602);
    String r = "simplificado: tps=" + String(get(0x0001), 1) + " map=" + String(get(0x0002), 2) +
               " motor=" + String(get(0x0004), 1) + " rpm=" + String(get(0x0042), 0) +
               " lambda=" + String(get(0x0027), 3);
    // Segmented FTCAN 2.0: RPM 4200, TPS 50.0, ignition 25.5, battery 13.80 (16-byte payload)
    const uint8_t g0[8] = { 0x00, 0x00, 0x10, 0x00, 0x84, 0x10, 0x68, 0x00 };
    const uint8_t g1[8] = { 0x01, 0x02, 0x01, 0xF4, 0x00, 0x8E, 0x00, 0xFF };
    const uint8_t g2[5] = { 0x02, 0x00, 0x12, 0x05, 0x64 };
    inject(0x140811FF, 8, g0);
    inject(0x140811FF, 8, g1);
    inject(0x140811FF, 5, g2);
    r += " | segmentado: rpm=" + String(get(0x0042), 0) + " tps=" + String(get(0x0001), 1) +
         " ign=" + String(get(0x0047), 1) + " bat=" + String(get(0x0009), 2);
    bool ok = get(0x0042) == 4200 && fabsf(get(0x0001) - 50.0f) < 0.01f &&
              fabsf(get(0x0047) - 25.5f) < 0.01f && fabsf(get(0x0009) - 13.8f) < 0.01f &&
              fabsf(get(0x0002) - 1.2f) < 0.001f && fabsf(get(0x0004) - 90.5f) < 0.01f;
    return String(ok ? "PASSOU " : "FALHOU ") + r;
  }

  // Forget every stored value (e.g. after switching ECU).
  void clear() {
    memset(seen, 0, sizeof seen);
    memset(values, 0, sizeof values);
    lastEcuMs = 0;
  }

private:
  MCP_CAN mcp{ CAN_PIN_CS };
  int16_t values[MAX_DATA_ID] = { 0 };
  uint8_t seen[MAX_DATA_ID / 8] = { 0 };

  // Reassembly of segmented FTCAN 2.0 packets, one slot per (ProductID, MessageID) stream.
  struct Stream {
    uint32_t key = 0;          // (productId << 11) | messageId, 0 = free
    uint16_t total = 0, have = 0;
    uint8_t  nextSeg = 0;
    uint32_t touchedMs = 0;
    uint8_t  buf[1776];
  };
  Stream streams[4];

  static uint16_t be16(const uint8_t *p) { return (uint16_t)(p[0] << 8) | p[1]; }

  void store(uint16_t measureId, int16_t value, uint16_t productId) {
    measures++;
    if (measureId & 1) return;                 // status word, not a value
    uint16_t dataId = measureId >> 1;
    if (dataId == 0 || dataId >= MAX_DATA_ID) return;
    values[dataId] = value;
    seen[dataId >> 3] |= (1 << (dataId & 7));
    if (productId >= 0x5000 && productId <= 0x5C9F) lastEcuMs = millis();   // ECU product range
  }

  void parseMeasures(const uint8_t *p, uint16_t len, uint16_t productId) {
    for (uint16_t i = 0; i + 4 <= len; i += 4) store(be16(p + i), (int16_t)be16(p + i + 2), productId);
  }

  Stream &streamFor(uint32_t key) {
    Stream *oldest = &streams[0];
    for (auto &s : streams) {
      if (s.key == key) return s;
      if (s.touchedMs < oldest->touchedMs) oldest = &s;
    }
    oldest->key = key;
    oldest->total = oldest->have = 0;
    oldest->nextSeg = 0;
    return *oldest;
  }

  void handleFrame(unsigned long id, uint8_t ext, uint8_t len, const uint8_t *d) {
    frames++;
    lastFrameMs = millis();
    lastId = id;
    if (rawLog) {
      // Compact line for the CAN portal: F,<ms>,<id hex>,<ext>,<dlc>,<data hex>
      char line[48];
      int p = snprintf(line, sizeof line, "F,%lu,%lX,%u,%u,", (unsigned long)millis(), id, ext ? 1 : 0, len);
      for (uint8_t i = 0; i < len && p < (int)sizeof line - 3; i++) p += snprintf(line + p, sizeof line - p, "%02X", d[i]);
      Serial.println(line);
    }
    // FT300 live data (standard ID 0x300, 7 bytes): RPM [5..6] little-endian;
    // TPS = [3..4] little-endian / 512 (bench-validated 0/25/25.5/50/75/100 %, R2 0.99998,
    // 100 % = 0xC800). [4]/2 alone is the same value rounded to 0.5 % (what the FT shows).
    if (!ext && id == 0x300 && len == 7 && d[0] == 0x6F) {
      ft300Rpm = (uint16_t)d[5] | ((uint16_t)d[6] << 8);
      ft300Tps = ((uint16_t)d[3] | ((uint16_t)d[4] << 8)) / 512.0f;
      lastFt300Ms = millis();
      return;
    }
    if (!ext || len == 0) return;               // FTCAN uses 29-bit IDs only

    uint16_t productId = (id >> 14) & 0x7FFF;
    uint8_t  dataField = (id >> 11) & 0x07;
    uint16_t messageId = id & 0x07FF;
    framesFt++;

    // Simplified broadcast: 4 x int16 at fixed positions.
    if (messageId >= 0x600 && messageId <= 0x608 && dataField <= 1) {
      const uint16_t *map = FT_SIMPLIFIED[messageId - 0x600];
      for (uint8_t i = 0; i < 4 && (i * 2 + 1) < len; i++) {
        if (map[i]) store(map[i] << 1, (int16_t)be16(d + i * 2), productId);
      }
      return;
    }

    if (messageId & 0x400) return;              // command responses, not real-time data
    bool realtime = (messageId & 0xFF) == 0xFF; // 0x0FF / 0x1FF / 0x2FF / 0x3FF
    if (!realtime) return;

    if (dataField <= 1) {                       // standard layout: up to 2 measures per frame
      parseMeasures(d, len, productId);
      return;
    }

    // FTCAN 2.0 layout
    uint8_t seg = d[0];
    if (seg == 0xFF) {                          // single packet
      parseMeasures(d + 1, len - 1, productId);
      return;
    }
    Stream &s = streamFor(((uint32_t)productId << 11) | messageId);
    s.touchedMs = millis();
    if (seg == 0x00) {
      if (len < 3) return;
      s.total = be16(d + 1) & 0x07FF;
      s.have = 0;
      s.nextSeg = 1;
      if (s.total > sizeof(s.buf)) { s.total = 0; segErrors++; return; }
      uint8_t n = min<uint16_t>(len - 3, s.total);
      memcpy(s.buf, d + 3, n);
      s.have = n;
    } else {
      if (s.total == 0 || seg != s.nextSeg) {   // lost the start or a segment: drop this packet
        if (s.total) segErrors++;
        s.total = 0;
        return;
      }
      uint16_t n = min<uint16_t>(len - 1, s.total - s.have);
      memcpy(s.buf + s.have, d + 1, n);
      s.have += n;
      s.nextSeg++;
    }
    if (s.total && s.have >= s.total) {
      parseMeasures(s.buf, s.total, productId);
      s.total = 0;
    }
  }
};
