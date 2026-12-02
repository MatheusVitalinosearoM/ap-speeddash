/*
  ESP32_BT_Bridge — FT300 companion module: Bluetooth link with Android + RCA dashboard.
  Board: ESP32 DevKitC V4  |  Arduino: "ESP32 Dev Module", Partition "Huge APP (3MB No OTA)"
  Written for arduino-esp32 core 4.x (new BluetoothSerial API: onConnect/onDisconnect).

  Features
    - Bluetooth Classic (SPP), bidirectional:
        Phone -> ESP32: text lines ending in '\n' (commands start with '/').
        ESP32 -> Phone: command replies + periodic telemetry (DATA,...).
        USB Serial Monitor <-> Phone: transparent bridge for debugging.
    - Composite video dashboard on GPIO25 (RCA) for the car DVD: RPM, TPS, engine temp,
      shift light and temperature alert. See Dashboard.h.
    - Data mode:
        FT    — default at every boot: values from the FuelTech CAN (FtCan.h); zeros when the
                ECU is not sending (shown as "SEM FT").
        DEMO  — simulated engine sweep, only when chosen (/demo on); not saved across restarts.
    - Calculator commands (/calc, /soma).
    - Settings saved in flash (Preferences): video standard, RPM limit/scale, temp alert.

  Android app for testing: "Serial Bluetooth Terminal" (Kai Morich).
*/

#include "BluetoothSerial.h"
#include <Preferences.h>
#include "esp_system.h"      // esp_reset_reason() for the diagnostics log
#include "Dashboard.h"
#include "FtCan.h"

#if !defined(CONFIG_BT_ENABLED) || !defined(CONFIG_BLUEDROID_ENABLED)
#error "Bluetooth is not enabled. Select board 'ESP32 Dev Module'."
#endif

// ---------- Settings ----------
const char    *BT_NAME_DEFAULT = "ESP32-FT"; // name shown on the phone (changeable with /nome)
String         btName      = BT_NAME_DEFAULT;
const uint32_t SERIAL_BAUD = 921600;   // fast enough to stream raw CAN frames to the portal
const uint32_t DASH_PERIOD = 40;           // ms between dashboard refreshes (25 Hz)

// ---------- State ----------
BluetoothSerial SerialBT;     // Bluetooth Classic SPP (Android)

// BLE for iPhone was removed: running BLE next to Classic broke Android pairing
// ("PIN incorreto"). Classic only, as in the versions that worked.
bool phoneConnected() { return SerialBT.hasClient(); }

void phonePrintln(const char *line) {
  if (SerialBT.hasClient()) SerialBT.println(line);
}
Preferences     prefs;

uint8_t      videoSignal = SIG_NTSC;       // loaded from flash in setup()
LGFX_CVBS   *tv   = nullptr;               // created after the signal type is known
Dashboard   *dash = nullptr;

EngineData   engine;
DashSettings dashCfg;

// Data mode. Always boots in FT: the dashboard follows the FuelTech CAN, and shows
// zeros when the ECU is not sending. DEMO (simulated engine) only when chosen by the
// user (/demo on) and never saved, so a restart always comes back to FT.
bool demoMode = false;

FtCan ftcan;                  // FTCAN 2.0 receiver (MCP2515)

// Free accent color as typed by the user ("#RRGGBB"), reported back in STATUS
String customHex;

String accentName() {
  if (dashCfg.accent == ACCENT_CUSTOM) return customHex.length() ? customHex : String("#00FFFF");
  return ACCENTS[dashCfg.accent < ACCENT_COUNT ? dashCfg.accent : 0].name;
}

// Custom HUD (HUD 6): layout spec "key,col,row,w,h,style,color;..." saved in flash
String    customSpec;
HudWidget customWidgets[HUDC_MAX];
int       customCount = 0;

bool     telemetryOn     = true;
uint32_t telemetryPeriod = 500;            // ms between DATA lines
uint32_t lastTelemetry   = 0;
uint32_t lastDash        = 0;
uint32_t rxCount         = 0;              // lines received from phone
String   rxBuffer;

// Bluetooth callbacks run in the BT task: only set flags there, act in loop().
volatile bool connEvent    = false;
volatile bool disconnEvent = false;

// ---------- Diagnostics / health logging ----------
// These survive a reset (brownout, panic, watchdog) so that, after the Bluetooth link
// drops in the car, we can see WHY: RTC_NOINIT memory keeps its value across a reset
// (not across a full power-off), guarded by a magic number.
RTC_NOINIT_ATTR uint32_t rtcMagic;
RTC_NOINIT_ATTR uint32_t bootCount;
RTC_NOINIT_ATTR uint32_t disconnTotal;
RTC_NOINIT_ATTR uint32_t connTotal;
RTC_NOINIT_ATTR uint32_t lastUptimeS;   // uptime (s) just before the last reset
RTC_NOINIT_ATTR uint32_t minHeapEver;

esp_reset_reason_t bootReason;          // why this boot happened
uint32_t loopMaxDt  = 0;                // longest gap between loop() iterations (ms)
uint32_t prevLoopMs = 0;
uint32_t minHeap    = 0xFFFFFFFF;
uint32_t lastHealth = 0;
String   lastAddrStr;                   // address of the last phone that connected

const char *resetReasonStr(esp_reset_reason_t r) {
  switch (r) {
    case ESP_RST_POWERON:   return "power-on";
    case ESP_RST_EXT:       return "pino-reset";
    case ESP_RST_SW:        return "software";
    case ESP_RST_PANIC:     return "PANIC(crash)";
    case ESP_RST_INT_WDT:   return "watchdog-int";
    case ESP_RST_TASK_WDT:  return "watchdog-task";
    case ESP_RST_WDT:       return "watchdog";
    case ESP_RST_BROWNOUT:  return "BROWNOUT(queda-tensao)";
    case ESP_RST_DEEPSLEEP: return "deep-sleep";
    default:                return "desconhecido";
  }
}

String diagLine() {
  return "DIAG,boots=" + String(bootCount) + ",ultimo_reset=" + resetReasonStr(bootReason) +
         ",uptime_antes=" + String(lastUptimeS) + "s,conexoes=" + String(connTotal) +
         ",quedas=" + String(disconnTotal) + ",heap=" + String(ESP.getFreeHeap()) +
         ",heap_min=" + String(minHeap) +
         ",heap_min_hist=" + String(minHeapEver == 0xFFFFFFFF ? 0 : minHeapEver) +
         ",loop_max=" + String(loopMaxDt) + "ms";
}

// ---------- Persistent settings ----------
void loadSettings() {
  prefs.begin("painel", true);
  videoSignal        = prefs.getUChar("video", SIG_NTSC);
  dashCfg.rpmLimit   = prefs.getInt("lim", 6500);
  dashCfg.rpmMax     = prefs.getInt("max", 8000);
  dashCfg.tempAlert  = prefs.getInt("talert", 100);
  dashCfg.hud        = prefs.getUChar("hud", HUD_CLASSICO);
  dashCfg.accent     = prefs.getUChar("cor", 0);
  if (dashCfg.hud >= HUD_COUNT)       dashCfg.hud = HUD_CLASSICO;
  dashCfg.customColor = prefs.getUShort("corhex", TFT_CYAN);
  customHex           = prefs.getString("corhexs", "");
  if (dashCfg.accent >= ACCENT_COUNT && dashCfg.accent != ACCENT_CUSTOM) dashCfg.accent = 0;
  customSpec         = prefs.getString("hudc", HUDC_DEFAULT);
  prefs.end();
  customCount = parseHudSpec(customSpec, customWidgets);
  if (customCount < 0) {                 // corrupted: fall back to the default layout
    customSpec = HUDC_DEFAULT;
    customCount = parseHudSpec(customSpec, customWidgets);
  }
}

void saveSettings() {
  prefs.begin("painel", false);
  prefs.putUChar("video", videoSignal);
  prefs.putInt("lim", dashCfg.rpmLimit);
  prefs.putInt("max", dashCfg.rpmMax);
  prefs.putInt("talert", dashCfg.tempAlert);
  prefs.putUChar("hud", dashCfg.hud);
  prefs.putUChar("cor", dashCfg.accent);
  prefs.putUShort("corhex", dashCfg.customColor);
  prefs.putString("corhexs", customHex);
  prefs.putString("hudc", customSpec);
  prefs.end();
}

// ---------- Data sources ----------
void updateDemo() {
  // Smooth sweep idle -> above shift limit -> idle every 8 s; temp drifts 62..102 C.
  float t = millis() / 1000.0f;
  float k = 0.5f - 0.5f * cosf(t * 2 * PI / 8.0f);              // 0..1
  int top = dashCfg.rpmLimit + 400;
  engine.rpm  = 900 + (int)((top - 900) * k);
  engine.tps  = constrain(k * 100.0f + 3.0f * sinf(t * 5), 0.0f, 100.0f);
  engine.temp = 82.0f + 20.0f * sinf(t * 2 * PI / 60.0f);
}

// Copy the main values from the FuelTech CAN stream into the dashboard data.
void updateFromCan() {
  if (ftcan.has(0x0042)) engine.rpm  = (int)ftcan.get(0x0042);
  if (ftcan.has(0x0001)) engine.tps  = constrain(ftcan.get(0x0001), 0.0f, 100.0f);
  if (ftcan.has(0x0004)) engine.temp = ftcan.get(0x0004);
}

// DEMO | FT (FuelTech sending) | SEM FT (FT mode, no data: values are zero)
const char *sourceName() {
  if (demoMode) return "DEMO";
  return (ftcan.ecuLive() || ftcan.ft300Live()) ? "FT" : "SEM FT";
}

// Simulated values for the extra channels in DEMO mode (so a custom HUD can be previewed).
float demoChannel(const String &k) {
  float t = millis() / 1000.0f;
  float x = 0.5f - 0.5f * cosf(t * 2 * PI / 8.0f);   // same 8 s sweep as the RPM demo
  if (k == "map")     return -0.6f + 2.2f * x;
  if (k == "oil")     return 1.2f + 4.3f * x;
  if (k == "fuel")    return 3.0f + 0.4f * x;
  if (k == "batt")    return 13.6f + 0.3f * sinf(t);
  if (k == "lambda")  return 0.92f - 0.12f * x + 0.02f * sinf(t * 3);
  if (k == "gear")    return 1 + (int)(x * 4.99f);
  if (k == "speed")   return 180.0f * x;
  if (k == "ign")     return 12.0f + 18.0f * x;
  if (k == "airT")    return 38.0f + 4.0f * sinf(t / 10);
  if (k == "oilT")    return 92.0f + 8.0f * sinf(t / 20);
  if (k == "injA")    return 2.5f + 12.0f * x;
  if (k == "dutyA")   return 8.0f + 70.0f * x;
  if (k == "egt")     return 450.0f + 420.0f * x;
  if (k == "water")   return 0.9f + 0.4f * x;
  if (k == "brake")   return x < 0.1f ? 35.0f : 0.0f;
  if (k == "flow")    return 0.4f + 3.0f * x;
  if (k == "transT")  return 75.0f + 5.0f * sinf(t / 15);
  if (k == "twoStep") return x < 0.05f ? 1 : 0;
  if (k == "cut")     return x > 0.97f ? 100 : 0;
  if (k == "fan")     return engine.temp > 95 ? 1 : 0;
  return 0;
}

// Value of a custom-HUD channel: engine values, FuelTech CAN, or demo simulation.
bool hudValue(uint8_t ch, float &v) {
  const HudChannel &c = HUD_CHANNELS[ch];
  if (c.dataId == 0) {
    String k = c.key;
    v = (k == "rpm") ? engine.rpm : (k == "tps") ? engine.tps : engine.temp;
    return true;
  }
  if (demoMode) { v = demoChannel(c.key); return true; }
  if (ftcan.ecuLive() && ftcan.has(c.dataId)) { v = ftcan.get(c.dataId); return true; }
  return false;
}

// Pick the values shown on the TV / sent to the phone for the current mode.
void updateEngine() {
  if (demoMode)                updateDemo();
  else if (ftcan.ecuLive())    updateFromCan();
  else if (ftcan.ft300Live()) {                        // FT300: only RPM and TPS are decoded so far
    engine = EngineData();
    engine.rpm = ftcan.ft300Rpm;
    engine.tps = constrain(ftcan.ft300Tps, 0.0f, 100.0f);
  }
  else                         engine = EngineData();  // no FuelTech data: zeros
}

// ---------- FT300 polling (request/response protocol) ----------
bool     ft300Poll   = false;   // send 0x7B0 [2F 10 02] periodically (saved in flash)
uint16_t ft300PollMs = 500;
uint32_t lastFt300Poll = 0;

void serviceFt300Poll() {
  if (!ft300Poll || !ftcan.ready || ftcan.listenOnly) return;
  if (millis() - lastFt300Poll < ft300PollMs) return;
  lastFt300Poll = millis();
  static const uint8_t req[3] = { 0x2F, 0x10, 0x02 };
  ftcan.send(0x7B0, false, 3, req);
}

void saveCanSettings() {
  prefs.begin("painel", false);
  prefs.putUShort("cankbps", ftcan.kbps);
  prefs.putBool("ft300", ft300Poll);
  prefs.end();
}

String canStatusLine() {
  return "CANSTAT," + String(ftcan.ready ? "ok" : "off") + ",kbps=" + String(ftcan.kbps) +
         ",modo=" + String(ftcan.listenOnly ? "escuta" : "normal") + ",ft300poll=" + String(ft300Poll ? 1 : 0) +
         ",ft300=" + String(ftcan.ft300Live() ? "live" : "no") + ",ftcan=" + String(ftcan.ecuLive() ? "live" : "no") +
         ",frames=" + String(ftcan.frames) + ",raw=" + String(ftcan.rawLog ? 1 : 0);
}

// Append ",<value>" for an optional CAN measure (just "," when the ECU never sent it).
// Writes into a fixed buffer: no heap allocation on the 5 Hz telemetry path.
size_t appendCanField(char *buf, size_t pos, size_t cap, uint16_t dataId, uint8_t decimals) {
  if (pos >= cap) return pos;
  if (!ftcan.ecuLive() || !ftcan.has(dataId)) return pos + snprintf(buf + pos, cap - pos, ",");
  return pos + snprintf(buf + pos, cap - pos, ",%.*f", decimals, ftcan.get(dataId));
}

// ---------- Send helpers ----------
void sendToPhone(const String &line) {
  phonePrintln(line.c_str());
  Serial.println("[TX] " + line);
}

// Analog inputs, see readAnalogInputs().
const uint8_t ANALOG_PINS[3] = {33, 34, 35};
float analogVolts[3] = {0, 0, 0};

void sendTelemetry() {
  // Format: DATA,<uptime_s>,<rpm>,<tps_%>,<engine_temp_C>,<source>,
  //              <map_bar>,<oil_bar>,<fuel_bar>,<batt_V>,<lambda>,<gear>,<speed_kmh>,<ign_deg>,<air_C>,<oil_C>,
  //              <injA_ms>,<dutyA_%>,<egt_C>,<water_bar>,<brake_bar>,<flow_Lmin>,<trans_C>,<2step>,<cut_%>,<fan>
  // Fields after <source> come from the FuelTech CAN and are empty when not available.
  // Built in a static buffer and sent only to the phone (no Serial echo): this runs
  // 5x per second for hours, so it must not fragment the heap or flood the USB log.
  static char buf[320];
  const size_t cap = sizeof(buf);
  size_t p = snprintf(buf, cap, "DATA,%lu,%d,%.1f,%.1f,%s", (unsigned long)(millis() / 1000),
                      engine.rpm, engine.tps, engine.temp, sourceName());
  p = appendCanField(buf, p, cap, 0x0002, 2);   // MAP bar
  p = appendCanField(buf, p, cap, 0x0005, 2);   // oil pressure bar
  p = appendCanField(buf, p, cap, 0x0006, 2);   // fuel pressure bar
  p = appendCanField(buf, p, cap, 0x0009, 1);   // battery V
  p = appendCanField(buf, p, cap, 0x0027, 2);   // lambda
  p = appendCanField(buf, p, cap, 0x0011, 0);   // gear
  p = appendCanField(buf, p, cap, 0x000A, 0);   // speed km/h
  p = appendCanField(buf, p, cap, 0x0047, 1);   // ignition deg
  p = appendCanField(buf, p, cap, 0x0003, 0);   // air temp C
  p = appendCanField(buf, p, cap, 0x008C, 1);   // oil temp C
  p = appendCanField(buf, p, cap, 0x0043, 2);   // injection bank A time ms
  p = appendCanField(buf, p, cap, 0x0045, 1);   // injection bank A duty %
  p = appendCanField(buf, p, cap, 0x003D, 0);   // exhaust EGT C
  p = appendCanField(buf, p, cap, 0x0007, 2);   // water pressure bar
  p = appendCanField(buf, p, cap, 0x0151, 2);   // brake pressure bar
  p = appendCanField(buf, p, cap, 0x0150, 2);   // fuel flow L/min
  p = appendCanField(buf, p, cap, 0x008A, 1);   // transmission temp C
  p = appendCanField(buf, p, cap, 0x0048, 0);   // 2-step (0/1)
  p = appendCanField(buf, p, cap, 0x004B, 0);   // ECU cut %
  p = appendCanField(buf, p, cap, 0x004D, 0);   // electric fan (0/1)
  // Analog inputs GPIO33/34/35 in volts (0-3.3 V at the pin). The app applies
  // the user's scale (volts or bar) to these raw values.
  for (int i = 0; i < 3 && p < cap; i++) {
    p += snprintf(buf + p, cap - p, ",%.3f", analogVolts[i]);
  }
  phonePrintln(buf);
}

// ---------- Analog inputs (GPIO33, GPIO34, GPIO35) ----------
// All three are ADC1 pins, so they keep working with Bluetooth on.
// Read every 20 ms and smoothed (EMA) so the value does not jitter.

void readAnalogInputs() {
  static uint32_t last = 0;
  if (millis() - last < 20) return;
  last = millis();
  for (int i = 0; i < 3; i++) {
    float v = analogReadMilliVolts(ANALOG_PINS[i]) / 1000.0f;
    analogVolts[i] += (v - analogVolts[i]) * 0.2f;
  }
}

// ---------- Calculator (/calc <expression>) ----------
// Recursive-descent parser. Supports + - * / % ^, parentheses, unary minus,
// decimals with '.' or ',', 'x' as multiply, constant pi and the functions
// sqrt abs ln log sin cos tan (trig in degrees).
struct CalcParser {
  const char *p;
  bool ok = true;
  String err;

  void fail(const String &e) { if (ok) { ok = false; err = e; } }
  void skip() { while (*p == ' ') p++; }
  bool eat(char c) { skip(); if (*p == c) { p++; return true; } return false; }

  double expr() {                       // expr := term (('+'|'-') term)*
    double v = term();
    while (ok) {
      if (eat('+'))      v += term();
      else if (eat('-')) v -= term();
      else break;
    }
    return v;
  }

  double term() {                       // term := power (('*'|'/'|'%') power)*
    double v = power();
    while (ok) {
      if (eat('*')) v *= power();
      else if (eat('/')) { double d = power(); if (d == 0) { fail("divisao por zero"); return 0; } v /= d; }
      else if (eat('%')) { double d = power(); if (d == 0) { fail("divisao por zero"); return 0; } v = fmod(v, d); }
      else break;
    }
    return v;
  }

  double power() {                      // power := unary ('^' power)?  (right-assoc)
    double b = unary();
    if (ok && eat('^')) return pow(b, power());
    return b;
  }

  double unary() {
    if (eat('-')) return -unary();
    if (eat('+')) return unary();
    return primary();
  }

  double primary() {
    skip();
    if (eat('(')) {
      double v = expr();
      if (!eat(')')) fail("falta ')'");
      return v;
    }
    if (isdigit(*p) || *p == '.') {
      char *end;
      double v = strtod(p, &end);
      p = end;
      return v;
    }
    if (isalpha(*p)) {
      String name;
      while (isalpha(*p) || isdigit(*p)) name += (char)tolower(*p++);
      if (name == "pi") return PI;
      if (!eat('(')) { fail("esperado '(' apos " + name); return 0; }
      double a = expr();
      if (!eat(')')) { fail("falta ')'"); return 0; }
      if (name == "sqrt") { if (a < 0) { fail("raiz de negativo"); return 0; } return sqrt(a); }
      if (name == "abs")  return fabs(a);
      if (name == "ln")   { if (a <= 0) { fail("ln de valor <= 0"); return 0; } return log(a); }
      if (name == "log")  { if (a <= 0) { fail("log de valor <= 0"); return 0; } return log10(a); }
      if (name == "sin")  return sin(a * DEG_TO_RAD);
      if (name == "cos")  return cos(a * DEG_TO_RAD);
      if (name == "tan")  return tan(a * DEG_TO_RAD);
      fail("funcao desconhecida: " + name);
      return 0;
    }
    fail(*p ? String("caractere invalido: ") + *p : String("expressao incompleta"));
    return 0;
  }
};

String formatNumber(double v) {
  if (fabs(v) < 1e15 && v == (double)(long long)v) return String((long long)v);
  String s = String(v, 6);
  while (s.endsWith("0")) s.remove(s.length() - 1);
  if (s.endsWith(".")) s.remove(s.length() - 1);
  return s;
}

String calculate(String exprText) {
  exprText.replace(',', '.');           // Brazilian decimal comma
  exprText.replace('x', '*');           // allow "3x4"
  exprText.replace('X', '*');
  CalcParser cp{exprText.c_str()};
  double v = cp.expr();
  cp.skip();
  if (cp.ok && *cp.p) cp.fail(String("caractere invalido: ") + *cp.p);
  if (!cp.ok) return "ERR calc: " + cp.err;
  if (isnan(v) || isinf(v)) return "ERR calc: resultado indefinido";
  return "CALC," + exprText + " = " + formatNumber(v);
}

// Parse up to `max` numbers separated by spaces (decimal comma accepted). Returns count.
int parseNumbers(String args, float *out, int max) {
  args.replace(',', '.');
  const char *q = args.c_str();
  int n = 0;
  while (*q && n < max) {
    while (*q == ' ') q++;
    if (!*q) break;
    char *end;
    float v = strtof(q, &end);
    if (end == q) return -1;
    out[n++] = v;
    q = end;
  }
  return n;
}

// ---------- Command handling ----------
void handleLine(String msg) {
  msg.trim();
  if (msg.isEmpty()) return;
  rxCount++;
  Serial.println("[RX] " + msg);

  if (msg == "/ping") {
    sendToPhone("pong");

  } else if (msg == "/diag") {
    sendToPhone(diagLine());
  } else if (msg == "/diag reset") {
    bootCount = 0; disconnTotal = 0; connTotal = 0;
    minHeap = 0xFFFFFFFF; minHeapEver = 0xFFFFFFFF; loopMaxDt = 0;
    sendToPhone("OK diag zerado");

  } else if (msg == "/status") {
    sendToPhone("STATUS,uptime=" + String(millis() / 1000) + "s,rx=" + String(rxCount) +
                ",fonte=" + sourceName() + ",video=" + signalName(videoSignal) +
                ",lim=" + String(dashCfg.rpmLimit) + ",max=" + String(dashCfg.rpmMax) +
                ",talerta=" + String(dashCfg.tempAlert) +
                ",hud=" + String(dashCfg.hud) + ",cor=" + accentName() +
                ",can=" + String(ftcan.ready ? "ok" : "off") + ",ft=" + String(ftcan.ecuLive() ? "live" : "no") +
                ",telemetry=" + String(telemetryOn ? "on" : "off") +
                ",heap=" + String(ESP.getFreeHeap()));

  // ----- telemetry -----
  } else if (msg == "/tel on") {
    telemetryOn = true;
    sendToPhone("OK telemetry on");
  } else if (msg == "/tel off") {
    telemetryOn = false;
    sendToPhone("OK telemetry off");
  } else if (msg.startsWith("/rate ")) {
    long ms = msg.substring(6).toInt();
    if (ms >= 10 && ms <= 10000) {
      telemetryPeriod = ms;
      sendToPhone("OK rate " + String(ms) + "ms");
    } else {
      sendToPhone("ERR rate must be 10-10000 ms");
    }

  // ----- dashboard data -----
  } else if (msg == "/demo on") {
    demoMode = true;
    sendToPhone("OK modo DEMO");
  } else if (msg == "/demo off") {
    demoMode = false;
    sendToPhone("OK modo FT");

  // ----- dashboard settings (saved in flash) -----
  } else if (msg.startsWith("/lim ")) {
    int v = msg.substring(5).toInt();
    if (v < 1000 || v > 20000) { sendToPhone("ERR lim 1000-20000"); return; }
    dashCfg.rpmLimit = v;
    if (dashCfg.rpmMax < v) dashCfg.rpmMax = ((v / 1000) + 1) * 1000;
    saveSettings();
    sendToPhone("OK shift em " + String(v) + " rpm");
  } else if (msg.startsWith("/max ")) {
    int v = msg.substring(5).toInt();
    if (v < 2000 || v > 20000) { sendToPhone("ERR max 2000-20000"); return; }
    dashCfg.rpmMax = v;
    saveSettings();
    sendToPhone("OK escala ate " + String(v) + " rpm");
  } else if (msg.startsWith("/talerta ")) {
    int v = msg.substring(9).toInt();
    if (v < 60 || v > 150) { sendToPhone("ERR talerta 60-150"); return; }
    dashCfg.tempAlert = v;
    saveSettings();
    sendToPhone("OK alerta temp " + String(v) + " C");
  } else if (msg.startsWith("/hud ")) {
    // /hud 0-5 or by name: classico arco minimal barras duplo cyber
    String arg = msg.substring(5);
    arg.trim();
    arg.toLowerCase();
    int idx = -1;
    if (arg.length() == 1 && isdigit(arg[0])) idx = arg.toInt();
    for (int i = 0; i < HUD_COUNT && idx < 0; i++) if (arg == HUD_NAMES[i]) idx = i;
    if (idx < 0 || idx >= HUD_COUNT) {
      sendToPhone("ERR hud: 0-6 ou classico|arco|minimal|barras|duplo|cyber|custom");
      return;
    }
    dashCfg.hud = idx;
    saveSettings();
    if (dash) dash->applySettings(dashCfg);
    sendToPhone("OK hud " + String(idx) + " " + HUD_NAMES[idx]);
  } else if (msg == "/hudc") {
    sendToPhone("HUDC," + customSpec);
  } else if (msg.startsWith("/hudc set ") || msg == "/hudc reset") {
    String spec = (msg == "/hudc reset") ? String(HUDC_DEFAULT) : msg.substring(10);
    spec.trim();
    HudWidget tmp[HUDC_MAX];
    int n = parseHudSpec(spec, tmp);
    if (n < 0) {
      sendToPhone("ERR hudc: layout invalido (canal, posicao fora da grade 4x4, sobreposicao ou mais de 10)");
      return;
    }
    customSpec = spec;
    customCount = n;
    memcpy(customWidgets, tmp, sizeof(HudWidget) * n);
    dashCfg.hud = HUD_CUSTOM;            // show it right away
    saveSettings();
    if (dash) {
      dash->setCustom(customWidgets, customCount, dashCfg);
      dash->applySettings(dashCfg);
    }
    sendToPhone("OK hud 6 custom");
    sendToPhone("HUDC," + customSpec);
  } else if (msg.startsWith("/cor ")) {
    String arg = msg.substring(5);
    arg.trim();
    arg.toLowerCase();
    uint16_t rgb;
    if (parseHexColor(arg, rgb)) {               // free color: /cor #RRGGBB
      dashCfg.accent = ACCENT_CUSTOM;
      dashCfg.customColor = rgb;
    } else {
      int idx = -1;
      for (int i = 0; i < ACCENT_COUNT; i++) if (arg == ACCENTS[i].name) idx = i;
      if (idx < 0) {
        sendToPhone("ERR cor: ciano|verde|laranja|roxo|azul|branco|amarelo|vermelho|rosa ou #RRGGBB");
        return;
      }
      dashCfg.accent = idx;
    }
    customHex = (dashCfg.accent == ACCENT_CUSTOM) ? arg : "";
    saveSettings();
    if (dash) dash->applySettings(dashCfg);
    sendToPhone("OK cor " + accentName());
  } else if (msg == "/nome") {
    sendToPhone("NOME," + btName);
  } else if (msg.startsWith("/nome ")) {
    // Bluetooth name: 1-24 printable ASCII chars; "/nome reset" restores the default.
    String n = msg.substring(6);
    n.trim();
    if (n == "reset") n = BT_NAME_DEFAULT;
    bool ok = n.length() >= 1 && n.length() <= 24;
    for (unsigned i = 0; ok && i < n.length(); i++) ok = n[i] >= 32 && n[i] < 127;
    if (!ok) { sendToPhone("ERR nome: 1 a 24 letras/numeros, sem acento"); return; }
    prefs.begin("painel", false);
    prefs.putString("btname", n);
    prefs.end();
    sendToPhone("OK nome " + n + " - reiniciando...");
    delay(400);
    ESP.restart();
  } else if (msg.startsWith("/video ")) {
    String s = msg.substring(7);
    s.toLowerCase();
    uint8_t sig;
    if (s == "ntsc")       sig = SIG_NTSC;
    else if (s == "ntscj") sig = SIG_NTSC_J;
    else if (s == "palm")  sig = SIG_PAL_M;
    else if (s == "pal")   sig = SIG_PAL;
    else if (s == "paln")  sig = SIG_PAL_N;
    else { sendToPhone("ERR use /video ntsc | palm | pal | ntscj | paln"); return; }
    videoSignal = sig;
    saveSettings();
    sendToPhone("OK video " + String(signalName(sig)) + " - reiniciando...");
    delay(300);
    ESP.restart();

  // ----- FuelTech CAN -----
  } else if (msg == "/can") {
    sendToPhone("CAN," + String(ftcan.ready ? "MCP2515 ok" : "MCP2515 nao encontrado") +
                ",ft=" + (ftcan.ecuLive() ? "live" : "sem sinal") +
                ",frames=" + String(ftcan.frames) + ",ftcan=" + String(ftcan.framesFt) +
                ",medidas=" + String(ftcan.measures) + ",ids=" + String(ftcan.seenCount()) +
                ",erros_seg=" + String(ftcan.segErrors) + ",ultimo_id=0x" + String(ftcan.lastId, HEX));
  } else if (msg == "/can dump") {
    // Every DataID received so far: catalogued ones scaled with name/unit, others raw.
    uint16_t n = 0;
    for (uint16_t id = 1; id < FtCan::MAX_DATA_ID; id++) {
      if (!ftcan.has(id)) continue;
      const FtMeasureInfo *m = FtCan::info(id);
      String idHex = String(id, HEX);
      if (m) sendToPhone("CANV," + idHex + "," + m->key + "," + m->name + "," + String(ftcan.get(id), 3) + "," + m->unit);
      else   sendToPhone("CANV," + idHex + ",?,DataID 0x" + idHex + "," + String(ftcan.raw(id)) + ",raw");
      n++;
      delay(2);   // let the Bluetooth queue drain
    }
    sendToPhone("CANV,fim," + String(n) + " medidas");
  } else if (msg == "/can status") {
    sendToPhone(canStatusLine());
  } else if (msg.startsWith("/can mode ")) {
    // /can mode <125|250|500|1000> [escuta]   escuta = listen-only sniffer (never transmits)
    String a = msg.substring(10);
    a.trim();
    bool listen = a.endsWith("escuta");
    int kb = a.toInt();
    if (kb != 125 && kb != 250 && kb != 500 && kb != 1000) {
      sendToPhone("ERR use /can mode 125|250|500|1000 [escuta]");
      return;
    }
    bool ok = ftcan.begin(kb, listen);
    saveCanSettings();
    sendToPhone(String(ok ? "OK" : "ERR") + " can " + kb + " kbit/s " + (listen ? "escuta" : "normal"));
    sendToPhone(canStatusLine());
  } else if (msg.startsWith("/ft300 ")) {
    // /ft300 on [ms] | /ft300 off   poll the FT300 with 0x7B0 [2F 10 02]
    String a = msg.substring(7);
    a.trim();
    if (a.startsWith("on")) {
      int ms = a.substring(2).toInt();
      if (ms >= 50 && ms <= 5000) ft300PollMs = ms;
      ft300Poll = true;
    } else if (a == "off") {
      ft300Poll = false;
    } else {
      sendToPhone("ERR use /ft300 on [ms] | /ft300 off");
      return;
    }
    saveCanSettings();
    sendToPhone(String("OK ft300 ") + (ft300Poll ? "on " + String(ft300PollMs) + " ms" : "off") +
                (ftcan.listenOnly ? " (atencao: modo escuta nao transmite)" : ""));
  } else if (msg == "/can raw on" || msg == "/can raw off") {
    ftcan.rawLog = msg.endsWith("on");
    sendToPhone(String("OK can raw ") + (ftcan.rawLog ? "on (Serial USB)" : "off"));
  } else if (msg == "/can test") {
    sendToPhone("CANTEST," + ftcan.selfTest());
  } else if (msg == "/can clear") {
    ftcan.clear();
    sendToPhone("OK can clear");

  // ----- calculator -----
  } else if (msg.startsWith("/calc ") || msg.startsWith("/c ")) {
    sendToPhone(calculate(msg.substring(msg.indexOf(' ') + 1)));
  } else if (msg.startsWith("/soma ")) {
    // "/soma 10 20 5,5" or "/soma 10+20+5.5" -> sum of all numbers
    String args = msg.substring(6);
    args.replace('+', ' ');
    float nums[32];
    int count = parseNumbers(args, nums, 32);
    if (count <= 0) { sendToPhone("ERR soma: use /soma 10 20 30"); return; }
    double total = 0;
    for (int i = 0; i < count; i++) total += nums[i];
    sendToPhone("SOMA," + String(count) + " numeros = " + formatNumber(total));

  } else if (msg == "/help") {
    sendToPhone("PAINEL: /demo on|off (padrao: FT) | /lim <rpm> | /max <rpm> | /talerta <C> | /video ntsc|palm|pal");
    sendToPhone("BLUETOOTH: /nome | /nome <novo nome> | /nome reset");
    sendToPhone("HUD: /hud classico|arco|minimal|barras|duplo|cyber|custom | /cor ciano|verde|laranja|roxo|azul|branco");
    sendToPhone("HUD CUSTOM: /hudc | /hudc set canal,col,lin,larg,alt,estilo;... | /hudc reset  (grade 4x4, estilo 0 num 1 barra 2 arco)");
    sendToPhone("CAN: /can | /can status | /can mode 125|250|500|1000 [escuta] | /ft300 on [ms]|off | "
                "/can dump | /can raw on|off | /can clear");
    sendToPhone("GERAL: /ping | /status | /diag | /diag reset | /tel on|off | /rate <ms> | /calc <expr> | /soma <n...>");
  } else {
    sendToPhone("ECHO," + msg);   // generic data: acknowledge back to the phone
  }
}

// ---------- Setup / loop ----------
void setup() {
  Serial.begin(SERIAL_BAUD);
  delay(50);
  // Boot diagnostics: why did this boot happen, and how many times has it rebooted?
  bootReason = esp_reset_reason();
  if (rtcMagic != 0xC0FFEE42) {            // first boot after a real power-on: init counters
    rtcMagic = 0xC0FFEE42;
    bootCount = 0; disconnTotal = 0; connTotal = 0; lastUptimeS = 0; minHeapEver = 0xFFFFFFFF;
  }
  bootCount++;
  Serial.printf("\n[BOOT] #%u motivo=%s uptime_antes=%us quedas_total=%u heap_min_hist=%u\n",
                bootCount, resetReasonStr(bootReason), lastUptimeS, disconnTotal,
                minHeapEver == 0xFFFFFFFF ? 0 : minHeapEver);
  loadSettings();

  SerialBT.onConnect([](const BTAddress &a) { connEvent = true; lastAddrStr = a.toString(true); });
  SerialBT.onDisconnect([](const BTAddress &) { disconnEvent = true; });
  prefs.begin("painel", true);
  btName = prefs.getString("btname", BT_NAME_DEFAULT);
  prefs.end();
  if (btName.length() == 0) btName = BT_NAME_DEFAULT;
  if (!SerialBT.begin(btName)) {
    Serial.println("[BT] init failed");
    while (true) delay(1000);
  }
  Serial.printf("[BT] ready as '%s' (%s). Pair on Android.\n",
                btName.c_str(), SerialBT.getAddress().toString(true).c_str());

  prefs.begin("painel", true);
  uint16_t canKbps = prefs.getUShort("cankbps", 1000);
  ft300Poll        = prefs.getBool("ft300", false);
  prefs.end();
  if (ftcan.begin(canKbps, false))
    Serial.printf("[CAN] MCP2515 ok, %u kbit/s%s\n", canKbps, ft300Poll ? ", pedindo dados a FT300" : "");
  else               Serial.println("[CAN] MCP2515 nao encontrado (CS=5 INT=27) - painel segue em DEMO/CEL");

  tv   = new LGFX_CVBS(videoSignal);
  dash = new Dashboard(*tv);
  dash->setValueProvider(hudValue);
  dash->setCustom(customWidgets, customCount, dashCfg);
  dash->begin(dashCfg);
  Serial.printf("[TV] composite %s on GPIO25, 320x240. Free heap: %u bytes\n",
                signalName(videoSignal), ESP.getFreeHeap());
}

void loop() {
  // Loop health: longest gap between iterations and lowest free heap seen (reset each window).
  uint32_t nowMs = millis();
  if (prevLoopMs) { uint32_t dt = nowMs - prevLoopMs; if (dt > loopMaxDt) loopMaxDt = dt; }
  prevLoopMs = nowMs;
  uint32_t heapNow = ESP.getFreeHeap();
  if (heapNow < minHeap)     minHeap = heapNow;
  if (heapNow < minHeapEver) minHeapEver = heapNow;

  if (connEvent) {
    connEvent = false;
    connTotal++;
    Serial.printf("[BT] CONECTOU #%u addr=%s uptime=%lus heap=%u\n",
                  connTotal, lastAddrStr.c_str(), (unsigned long)(nowMs / 1000), (unsigned)heapNow);
    sendToPhone("HELLO," + btName + " painel pronto. Envie /help");
  }
  if (disconnEvent) {
    disconnEvent = false;
    disconnTotal++;
    Serial.printf("[BT] CAIU #%u uptime=%lus heap=%u\n",
                  disconnTotal, (unsigned long)(nowMs / 1000), (unsigned)heapNow);
  }

  // Health line on Serial every 5 s; also remembers uptime so a later reset can report it.
  if (nowMs - lastHealth >= 5000) {
    lastHealth = nowMs;
    lastUptimeS = nowMs / 1000;
    Serial.printf("[HEALTH] uptime=%lus heap=%u heap_min=%u loop_max=%ums bt=%s ft=%s frames=%lu quedas=%u\n",
                  (unsigned long)lastUptimeS, (unsigned)heapNow, (unsigned)minHeap, (unsigned)loopMaxDt,
                  phoneConnected() ? "on" : "off", ftcan.ecuLive() ? "live" : "no",
                  (unsigned long)ftcan.frames, (unsigned)disconnTotal);
    loopMaxDt = 0;
  }

  readAnalogInputs();

  // Phone -> ESP32 (non-blocking line assembly)
  while (SerialBT.available()) {
    char c = (char)SerialBT.read();
    if (c == '\n' || c == '\r') {
      if (rxBuffer.length()) handleLine(rxBuffer);
      rxBuffer = "";
    } else if (rxBuffer.length() < 400) {   // room for a 10-widget /hudc spec
      rxBuffer += c;
    }
  }

  // USB Serial Monitor: lines starting with '/' are local commands, anything else goes to the phone
  static String usbBuffer;
  while (Serial.available()) {
    char c = (char)Serial.read();
    if (c == '\n' || c == '\r') {
      if (usbBuffer.startsWith("/")) handleLine(usbBuffer);
      else if (usbBuffer.length()) phonePrintln(usbBuffer.c_str());
      usbBuffer = "";
    } else if (usbBuffer.length() < 400) {
      usbBuffer += c;
    }
  }

  // FuelTech CAN: drain frames before and after the (slower) screen update
  serviceFt300Poll();
  ftcan.poll();

  // Dashboard refresh
  if (millis() - lastDash >= DASH_PERIOD) {
    lastDash = millis();
    updateEngine();
    dash->update(engine, dashCfg, sourceName(), phoneConnected());
    ftcan.poll();
  }

  // ESP32 -> phone (periodic telemetry)
  if (telemetryOn && phoneConnected() && millis() - lastTelemetry >= telemetryPeriod) {
    lastTelemetry = millis();
    sendTelemetry();
  }
}
