#pragma once
/*
  Dashboard.h — automotive HUD rendered as composite video (RCA) for a car DVD/head unit.

  Wiring:  ESP32 GPIO25 -> RCA center pin (yellow, VIDEO IN)   |   ESP32 GND -> RCA shield
  Output:  320x240, 8-bit color, NTSC / PAL-M / PAL selectable at runtime (saved in flash).

  HUD layouts (selectable from the AP SpeedDash app with /hud <n>):
    0 CLASSICO  big 7-segment RPM, segmented bar, TPS and temperature panels
    1 ARCO      270-degree segmented tachometer arc with digits in the center
    2 MINIMAL   huge RPM digits, thin bar, TPS/temp in the corners
    3 BARRAS    three vertical bar graphs: RPM, TPS, temperature
    4 DUPLO     twin round dials (TPS left, RPM right) with temperature column between
    5 CYBER     hexagonal sci-fi frame, perspective road, RPM x1000 left, temp right
    6 CUSTOM    user layout: up to 10 widgets on a 4x4 grid, each one any channel
                (HudChannels.h) shown as number, number + bar, or arc gauge (/hudc)
  Accent color selectable with /cor <name>.

  Requires LovyanGFX (Library Manager). On arduino-esp32 4.x the library needs the local
  compat patch in lgfx/v1/platforms/esp32/Panel_CVBS.inl (DAC LL renames in ESP-IDF 6).

  Drawing is incremental: only what changed is repainted, so the image does not flicker
  and no full-screen back buffer is needed (saves ~77 KB of RAM for Bluetooth).
*/

#include <LovyanGFX.hpp>

// ---------- Composite video device ----------
class LGFX_CVBS : public lgfx::LGFX_Device {
public:
  lgfx::Panel_CVBS panel;

  explicit LGFX_CVBS(uint8_t signalType) {
    auto cfg = panel.config();
    cfg.memory_width  = 320;
    cfg.memory_height = 240;
    cfg.panel_width   = 320;
    cfg.panel_height  = 240;
    cfg.offset_x      = 0;
    cfg.offset_y      = 0;
    panel.config(cfg);

    auto det = panel.config_detail();
    det.signal_type      = (lgfx::Panel_CVBS::config_detail_t::signal_type_t)signalType;
    det.pin_dac          = 25;      // DAC1
    det.output_level     = 128;
    det.chroma_level     = 128;
    det.use_psram        = 0;       // DevKitC V4 (WROOM-32) has no PSRAM
    det.task_priority    = 24;
    det.task_pinned_core = 1;       // keep video off core 0, where the Bluetooth stack runs
    panel.config_detail(det);

    setPanel(&panel);
  }
};

// Signal type ids (match lgfx::Panel_CVBS::config_detail_t::signal_type_t)
enum : uint8_t { SIG_NTSC = 0, SIG_NTSC_J = 1, SIG_PAL = 2, SIG_PAL_M = 3, SIG_PAL_N = 4 };

inline const char *signalName(uint8_t s) {
  switch (s) {
    case SIG_NTSC:   return "NTSC";
    case SIG_NTSC_J: return "NTSC-J";
    case SIG_PAL:    return "PAL";
    case SIG_PAL_M:  return "PAL-M";
    case SIG_PAL_N:  return "PAL-N";
  }
  return "?";
}

// ---------- HUD layouts and accent colors ----------
enum : uint8_t {
  HUD_CLASSICO = 0, HUD_ARCO = 1, HUD_MINIMAL = 2, HUD_BARRAS = 3, HUD_DUPLO = 4, HUD_CYBER = 5,
  HUD_CUSTOM = 6, HUD_COUNT = 7
};
static const char *const HUD_NAMES[HUD_COUNT] = {
  "classico", "arco", "minimal", "barras", "duplo", "cyber", "custom"
};

#include "HudChannels.h"

// Supplies the current value of a HUD channel; returns false when it is not available.
typedef bool (*HudValueFn)(uint8_t channel, float &value);

struct AccentColor { const char *name; uint16_t color; };
static const AccentColor ACCENTS[] = {
  { "ciano",    TFT_CYAN   },
  { "verde",    TFT_GREEN  },
  { "laranja",  TFT_ORANGE },
  { "roxo",     TFT_VIOLET },
  { "azul",     0x4D9F     },   // lighter blue: plain blue is too dark on composite
  { "branco",   TFT_WHITE  },
  { "amarelo",  TFT_YELLOW },
  { "vermelho", TFT_RED    },
  { "rosa",     TFT_PINK   },
};
static const uint8_t ACCENT_COUNT = sizeof(ACCENTS) / sizeof(ACCENTS[0]);
static const uint8_t ACCENT_CUSTOM = 255;   // DashSettings.accent value for a free RGB color

// "#RRGGBB" -> RGB565 (the 8-bit composite output keeps the closest of 256 colors)
inline bool parseHexColor(const String &s, uint16_t &out) {
  if (s.length() != 7 || s[0] != '#') return false;
  for (int i = 1; i < 7; i++) if (!isxdigit(s[i])) return false;
  long v = strtol(s.c_str() + 1, nullptr, 16);
  uint8_t r = (v >> 16) & 0xFF, g = (v >> 8) & 0xFF, b = v & 0xFF;
  out = ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3);
  return true;
}

// ---------- Data shown on the dashboard ----------
struct EngineData {
  int   rpm  = 0;     // rev/min
  float tps  = 0;     // throttle %, 0-100
  float temp = 0;     // engine coolant temperature, deg C
};

struct DashSettings {
  int     rpmLimit  = 6500;   // shift light threshold
  int     rpmMax    = 8000;   // full scale of the RPM gauge
  int     tempAlert = 100;    // red above this (deg C)
  uint8_t hud       = HUD_CLASSICO;
  uint8_t accent    = 0;      // index into ACCENTS, or ACCENT_CUSTOM
  uint16_t customColor = TFT_CYAN;   // used when accent == ACCENT_CUSTOM
};

inline uint16_t accentColor(const DashSettings &s) {
  if (s.accent == ACCENT_CUSTOM) return s.customColor;
  return ACCENTS[s.accent < ACCENT_COUNT ? s.accent : 0].color;
}

// ---------- Dashboard renderer ----------
class Dashboard {
public:
  explicit Dashboard(LGFX_CVBS &tv) : tv(tv) {}

  void begin(const DashSettings &s) {
    tv.init();
    tv.setColorDepth(8);
    applySettings(s);
  }

  // Repaint everything (layout, accent or scale changed).
  void applySettings(const DashSettings &s) {
    layout = s.hud < HUD_COUNT ? s.hud : HUD_CLASSICO;
    accent = accentColor(s);
    drawStatic(s);
  }

  void setValueProvider(HudValueFn fn) { valueFn = fn; }

  // Replace the custom HUD widgets (repaints if the custom HUD is on screen).
  void setCustom(const HudWidget *w, int n, const DashSettings &s) {
    customCount = constrain(n, 0, (int)HUDC_MAX);
    for (int i = 0; i < customCount; i++) custom[i] = w[i];
    if (layout == HUD_CUSTOM) drawStatic(s);
  }

  void update(const EngineData &e, const DashSettings &s, const char *mode, bool btConnected) {
    if (s.rpmLimit != lastLimit || s.rpmMax != lastMax || s.tempAlert != lastAlert) drawStatic(s);
    drawHeader(mode, btConnected);
    switch (layout) {
      case HUD_ARCO:    updateArco(e, s);     break;
      case HUD_MINIMAL: updateMinimal(e, s);  break;
      case HUD_BARRAS:  updateBarras(e, s);   break;
      case HUD_DUPLO:   updateDuplo(e, s);    break;
      case HUD_CYBER:   updateCyber(e, s);    break;
      case HUD_CUSTOM:  updateCustom(e, s);   break;
      default:          updateClassico(e, s); break;
    }
  }

private:
  LGFX_CVBS &tv;
  uint8_t  layout = HUD_CLASSICO;
  uint16_t accent = TFT_CYAN;

  // Custom HUD
  HudValueFn valueFn = nullptr;
  HudWidget  custom[HUDC_MAX];
  int        customCount = 0;

  static constexpr uint16_t COL_BG    = TFT_BLACK;
  static constexpr uint16_t COL_FRAME = TFT_DARKGREY;
  static constexpr uint16_t COL_LABEL = TFT_LIGHTGREY;
  static constexpr uint16_t COL_VALUE = TFT_WHITE;
  static constexpr uint16_t COL_OFF   = 0x2104;   // unlit segment / empty bar

  // ---- caches (reset by drawStatic) ----
  struct BarCache { int fill = -1; uint16_t color = 0; };
  int      lastRpm, lastSegs, lastTps, lastTemp, lastZone, lastLimit = -1, lastMax = -1, lastAlert = -1;
  int8_t   lastBt, lastShift;
  String   lastMode;
  BarCache barA, barB, barC;

  void resetCaches() {
    lastRpm = lastSegs = lastTps = lastZone = -1;
    lastTemp = -9999;
    lastBt = lastShift = -1;
    lastMode = "";
    barA = barB = barC = BarCache();
  }

  // ---- shared helpers ----
  uint16_t rpmColor(int rpm, const DashSettings &s) const {
    if (rpm >= s.rpmLimit)            return TFT_RED;
    if (rpm >= (s.rpmLimit * 8) / 10) return TFT_YELLOW;
    return accent;
  }

  // 0 cold (<60), 1 normal, 2 warm (>= alert-10), 3 hot (>= alert)
  static int tempZone(int v, const DashSettings &s) {
    return (v < 60) ? 0 : (v >= s.tempAlert) ? 3 : (v >= s.tempAlert - 10) ? 2 : 1;
  }
  uint16_t zoneColor(int z) const {
    static const uint16_t c[] = { TFT_CYAN, TFT_GREEN, TFT_YELLOW, TFT_RED };
    return z == 1 ? accent : c[z];
  }
  static const char *zoneText(int z) {
    static const char *t[] = { "FRIO", "NORMAL", "ATENCAO", "QUENTE!" };
    return t[z];
  }

  // Shift state: 0 off, 1 on (blink dark phase), 2 on (blink lit phase), 4 Hz.
  static int8_t shiftState(int rpm, const DashSettings &s) {
    return (rpm >= s.rpmLimit) ? (((millis() / 125) & 1) ? 2 : 1) : 0;
  }

  void text(const char *s, int x, int y, const lgfx::IFont *font, textdatum_t datum,
            uint16_t fg, int padding = 0) {
    tv.setFont(font);
    tv.setTextDatum(datum);
    tv.setTextColor(fg, COL_BG);
    tv.setTextPadding(padding);
    tv.drawString(s, x, y);
    tv.setTextPadding(0);
  }

  void number(int v, int x, int y, const lgfx::IFont *font, textdatum_t datum,
              uint16_t fg, int padding, float size = 1) {
    tv.setFont(font);
    tv.setTextSize(size);
    tv.setTextDatum(datum);
    tv.setTextColor(fg, COL_BG);
    tv.setTextPadding(padding);
    tv.drawNumber(v, x, y);
    tv.setTextPadding(0);
    tv.setTextSize(1);
  }

  // Horizontal bar, left to right; repaints only the changed part.
  void hBar(int x, int y, int w, int h, int fill, uint16_t color, BarCache &c) {
    fill = constrain(fill, 0, w);
    if (c.fill < 0 || color != c.color) {
      tv.fillRect(x, y, fill, h, color);
      tv.fillRect(x + fill, y, w - fill, h, COL_OFF);
    } else if (fill > c.fill) {
      tv.fillRect(x + c.fill, y, fill - c.fill, h, color);
    } else if (fill < c.fill) {
      tv.fillRect(x + fill, y, c.fill - fill, h, COL_OFF);
    }
    c.fill = fill;
    c.color = color;
  }

  // Vertical bar, bottom to top.
  void vBar(int x, int y, int w, int h, int fill, uint16_t color, BarCache &c) {
    fill = constrain(fill, 0, h);
    int bottom = y + h;
    if (c.fill < 0 || color != c.color) {
      tv.fillRect(x, bottom - fill, w, fill, color);
      tv.fillRect(x, y, w, h - fill, COL_OFF);
    } else if (fill > c.fill) {
      tv.fillRect(x, bottom - fill, w, fill - c.fill, color);
    } else if (fill < c.fill) {
      tv.fillRect(x, bottom - c.fill, w, c.fill - fill, COL_OFF);
    }
    c.fill = fill;
    c.color = color;
  }

  // Segmented arc (270-degree sweep from 135 deg). Repaints only segments whose state
  // changed since `last`. colorOf(i) gives the lit color of segment i.
  template <typename F>
  void segArc(int cx, int cy, int r0, int r1, int segs, int lit, int &last, F colorOf) {
    lit = constrain(lit, 0, segs);
    if (lit == last) return;
    int from = (last < 0) ? 0 : min(lit, last);
    int to   = (last < 0) ? segs : max(lit, last);
    const float step = 270.0f / segs;
    for (int i = from; i < to; i++) {
      float a0 = 135.0f + i * step + 1.0f;
      tv.fillArc(cx, cy, r0, r1, a0, a0 + step - 2.0f, i < lit ? colorOf(i) : COL_OFF);
    }
    last = lit;
  }

  // Numbers around a 270-degree dial: values first..last (step), placed at radius r.
  void dialNumbers(int cx, int cy, int r, int first, int last, int step, int fullScale,
                   int redFrom = INT32_MAX) {
    tv.setFont(&fonts::Font0);
    tv.setTextDatum(textdatum_t::middle_center);
    for (int v = first; v <= last; v += step) {
      float a = (135.0f + 270.0f * v / fullScale) * DEG_TO_RAD;
      tv.setTextColor(v * 1000 >= redFrom ? TFT_RED : COL_LABEL, COL_BG);
      tv.drawNumber(v, cx + cosf(a) * r, cy + sinf(a) * r);
    }
  }

  // ---------------------------------------------------------------- static
  void drawStatic(const DashSettings &s) {
    lastLimit = s.rpmLimit;
    lastMax = s.rpmMax;
    lastAlert = s.tempAlert;
    resetCaches();
    tv.fillScreen(COL_BG);

    // Header (all layouts)
    text("AP SPEEDDASH", 12, 10, &fonts::Font2, textdatum_t::top_left, accent);
    tv.drawFastHLine(12, 30, 296, COL_FRAME);

    switch (layout) {
      case HUD_ARCO:    staticArco(s);     break;
      case HUD_MINIMAL: staticMinimal(s);  break;
      case HUD_BARRAS:  staticBarras(s);   break;
      case HUD_DUPLO:   staticDuplo(s);    break;
      case HUD_CYBER:   staticCyber(s);    break;
      case HUD_CUSTOM:  staticCustom(s);   break;
      default:          staticClassico(s); break;
    }
  }

  void drawHeader(const char *mode, bool bt) {
    if (lastMode != mode) {
      lastMode = mode;
      text(mode, 262, 10, &fonts::Font2, textdatum_t::top_right, TFT_YELLOW, 70);
    }
    if (lastBt != (int8_t)bt) {
      lastBt = bt;
      tv.fillRoundRect(272, 9, 36, 18, 4, bt ? TFT_BLUE : COL_OFF);
      tv.setFont(&fonts::Font2);
      tv.setTextDatum(textdatum_t::middle_center);
      tv.setTextColor(bt ? TFT_WHITE : TFT_DARKGREY);
      tv.drawString("BT", 290, 18);
    }
  }

  // =========================================================== 0 CLASSICO
  static constexpr int C_BAR_X = 16, C_BAR_Y = 98, C_BAR_H = 22, C_SEGS = 24, C_SEG_W = 12;
  static constexpr int C_PNL_Y = 140, C_PNL_H = 88, C_PNL_W = 144, C_PNL_L = 12, C_PNL_R = 164;

  void staticClassico(const DashSettings &s) {
    text("RPM", 12, 38, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    tv.drawRoundRect(C_PNL_L, C_PNL_Y, C_PNL_W, C_PNL_H, 6, COL_FRAME);
    tv.drawRoundRect(C_PNL_R, C_PNL_Y, C_PNL_W, C_PNL_H, 6, COL_FRAME);
    text("TPS  %", C_PNL_L + 8, C_PNL_Y + 6, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    text("TEMP MOTOR", C_PNL_R + 8, C_PNL_Y + 6, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    tv.drawCircle(C_PNL_R + C_PNL_W - 22, C_PNL_Y + 32, 3, COL_LABEL);
    text("C", C_PNL_R + C_PNL_W - 16, C_PNL_Y + 30, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    // scale labels every 1000 rpm
    for (int r = 0; r <= s.rpmMax; r += 1000) {
      int x = C_BAR_X + (C_SEGS * C_SEG_W) * r / s.rpmMax;
      number(r / 1000, x, C_BAR_Y + C_BAR_H + 4, &fonts::Font0, textdatum_t::top_center, COL_LABEL, 0);
    }
  }

  void updateClassico(const EngineData &e, const DashSettings &s) {
    int rpm = constrain(e.rpm, 0, 99999);
    if (rpm != lastRpm) {
      lastRpm = rpm;
      number(rpm, 306, 66, &fonts::Font7, textdatum_t::middle_right,
             rpm >= s.rpmLimit ? TFT_RED : COL_VALUE, 200);
    }
    int segs = constrain((long)rpm * C_SEGS / s.rpmMax, 0L, (long)C_SEGS);
    if (segs != lastSegs) {
      int from = (lastSegs < 0) ? 0 : min(segs, lastSegs);
      int to   = (lastSegs < 0) ? C_SEGS : max(segs, lastSegs);
      for (int i = from; i < to; i++) {
        int segRpm = (long)(i + 1) * s.rpmMax / C_SEGS;
        tv.fillRect(C_BAR_X + i * C_SEG_W, C_BAR_Y, C_SEG_W - 2, C_BAR_H,
                    i < segs ? rpmColor(segRpm, s) : COL_OFF);
      }
      lastSegs = segs;
    }
    int8_t sh = shiftState(rpm, s);
    if (sh != lastShift) {
      lastShift = sh;
      if (sh == 2) {
        tv.fillRoundRect(12, 58, 92, 30, 5, TFT_RED);
        tv.setFont(&fonts::Font4);
        tv.setTextDatum(textdatum_t::middle_center);
        tv.setTextColor(TFT_WHITE);
        tv.drawString("SHIFT", 58, 74);
      } else {
        tv.fillRoundRect(12, 58, 92, 30, 5, COL_BG);
      }
    }
    int tps = constrain((int)lroundf(e.tps), 0, 100);
    if (tps != lastTps) {
      lastTps = tps;
      number(tps, C_PNL_L + C_PNL_W / 2, C_PNL_Y + 46, &fonts::Font6, textdatum_t::middle_center, COL_VALUE, 110);
    }
    hBar(C_PNL_L + 8, C_PNL_Y + C_PNL_H - 16, C_PNL_W - 16, 8, (C_PNL_W - 16) * tps / 100, accent, barA);

    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      number(t, C_PNL_R + C_PNL_W / 2 - 10, C_PNL_Y + 46, &fonts::Font6, textdatum_t::middle_center,
             z >= 2 ? zoneColor(z) : COL_VALUE, 100);
      if (z != lastZone) {
        lastZone = z;
        text(zoneText(z), C_PNL_R + C_PNL_W / 2, C_PNL_Y + C_PNL_H - 12, &fonts::Font2,
             textdatum_t::middle_center, zoneColor(z), 120);
      }
    }
  }

  // =============================================================== 1 ARCO
  static constexpr int A_CX = 160, A_CY = 138, A_R0 = 82, A_R1 = 100, A_SEGS = 30;
  static constexpr float A_START = 135.0f, A_SWEEP = 270.0f;

  void staticArco(const DashSettings &s) {
    // scale numbers inside the arc
    tv.setFont(&fonts::Font0);
    tv.setTextDatum(textdatum_t::middle_center);
    tv.setTextColor(COL_LABEL, COL_BG);
    for (int r = 0; r <= s.rpmMax; r += 1000) {
      float a = (A_START + A_SWEEP * r / s.rpmMax) * DEG_TO_RAD;
      tv.drawNumber(r / 1000, A_CX + cosf(a) * (A_R0 - 10), A_CY + sinf(a) * (A_R0 - 10));
    }
    text("RPM", A_CX, 160, &fonts::Font2, textdatum_t::middle_center, COL_LABEL);
    text("TPS %", 12, 196, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    text("TEMP C", 308, 196, &fonts::Font2, textdatum_t::top_right, COL_LABEL);
  }

  void updateArco(const EngineData &e, const DashSettings &s) {
    int rpm = constrain(e.rpm, 0, 99999);
    segArc(A_CX, A_CY, A_R0, A_R1, A_SEGS, (long)rpm * A_SEGS / s.rpmMax, lastSegs,
           [&](int i) { return rpmColor((long)(i + 1) * s.rpmMax / A_SEGS, s); });
    if (rpm != lastRpm) {
      lastRpm = rpm;
      number(rpm, A_CX, 128, &fonts::Font7, textdatum_t::middle_center,
             rpm >= s.rpmLimit ? TFT_RED : COL_VALUE, 150);
    }
    int8_t sh = shiftState(rpm, s);
    if (sh != lastShift) {
      lastShift = sh;
      if (sh == 2) {
        tv.fillRoundRect(A_CX - 40, 172, 80, 22, 4, TFT_RED);
        tv.setFont(&fonts::Font2);
        tv.setTextDatum(textdatum_t::middle_center);
        tv.setTextColor(TFT_WHITE);
        tv.drawString("SHIFT", A_CX, 183);
      } else {
        tv.fillRoundRect(A_CX - 40, 172, 80, 22, 4, COL_BG);
      }
    }
    int tps = constrain((int)lroundf(e.tps), 0, 100);
    if (tps != lastTps) {
      lastTps = tps;
      number(tps, 12, 214, &fonts::Font4, textdatum_t::top_left, accent, 70);
    }
    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      lastZone = z;
      number(t, 308, 214, &fonts::Font4, textdatum_t::top_right, zoneColor(z), 70);
    }
  }

  // ============================================================ 2 MINIMAL
  static constexpr int M_BAR_X = 16, M_BAR_Y = 162, M_BAR_W = 288, M_BAR_H = 12;

  void staticMinimal(const DashSettings &) {
    text("RPM", 160, 150, &fonts::Font2, textdatum_t::bottom_center, COL_LABEL);
    text("TPS", 16, 190, &fonts::Font2, textdatum_t::top_left, COL_LABEL);
    text("TEMP", 304, 190, &fonts::Font2, textdatum_t::top_right, COL_LABEL);
  }

  void updateMinimal(const EngineData &e, const DashSettings &s) {
    int rpm = constrain(e.rpm, 0, 99999);
    int8_t sh = shiftState(rpm, s);
    if (rpm != lastRpm || sh != lastShift) {
      lastRpm = rpm;
      lastShift = sh;
      uint16_t c = (sh == 2) ? TFT_RED : (sh == 1) ? TFT_WHITE : COL_VALUE;
      number(rpm, 160, 88, &fonts::Font7, textdatum_t::middle_center, c, 300, 2);
    }
    hBar(M_BAR_X, M_BAR_Y, M_BAR_W, M_BAR_H, (long)M_BAR_W * rpm / s.rpmMax, rpmColor(rpm, s), barA);

    int tps = constrain((int)lroundf(e.tps), 0, 100);
    if (tps != lastTps) {
      lastTps = tps;
      char b[8];
      snprintf(b, sizeof b, "%d%%", tps);
      text(b, 16, 208, &fonts::Font4, textdatum_t::top_left, accent, 90);
    }
    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      lastZone = z;
      char b[8];
      snprintf(b, sizeof b, "%dC", t);
      text(b, 304, 208, &fonts::Font4, textdatum_t::top_right, zoneColor(z), 90);
    }
  }

  // ============================================================= 3 BARRAS
  static constexpr int B_Y = 62, B_H = 140, B_W = 60;
  static constexpr int B_X[3] = { 34, 130, 226 };

  void staticBarras(const DashSettings &) {
    static const char *labels[3] = { "RPM", "TPS %", "TEMP C" };
    for (int i = 0; i < 3; i++) {
      tv.drawRect(B_X[i] - 3, B_Y - 3, B_W + 6, B_H + 6, COL_FRAME);
      text(labels[i], B_X[i] + B_W / 2, 214, &fonts::Font2, textdatum_t::top_center, COL_LABEL);
    }
  }

  void updateBarras(const EngineData &e, const DashSettings &s) {
    int rpm = constrain(e.rpm, 0, 99999);
    if (rpm != lastRpm) {
      lastRpm = rpm;
      number(rpm, B_X[0] + B_W / 2, 46, &fonts::Font4, textdatum_t::middle_center,
             rpm >= s.rpmLimit ? TFT_RED : COL_VALUE, 90);
    }
    vBar(B_X[0], B_Y, B_W, B_H, (long)B_H * rpm / s.rpmMax, rpmColor(rpm, s), barA);

    int8_t sh = shiftState(rpm, s);
    if (sh != lastShift) {
      lastShift = sh;
      uint16_t c = (sh == 2) ? TFT_RED : COL_FRAME;
      tv.drawRect(B_X[0] - 3, B_Y - 3, B_W + 6, B_H + 6, c);
      tv.drawRect(B_X[0] - 4, B_Y - 4, B_W + 8, B_H + 8, sh == 2 ? TFT_RED : COL_BG);
    }

    int tps = constrain((int)lroundf(e.tps), 0, 100);
    if (tps != lastTps) {
      lastTps = tps;
      number(tps, B_X[1] + B_W / 2, 46, &fonts::Font4, textdatum_t::middle_center, COL_VALUE, 90);
    }
    vBar(B_X[1], B_Y, B_W, B_H, B_H * tps / 100, accent, barB);

    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      lastZone = z;
      number(t, B_X[2] + B_W / 2, 46, &fonts::Font4, textdatum_t::middle_center,
             z >= 2 ? zoneColor(z) : COL_VALUE, 90);
    }
    // temperature bar: 40 C (empty) .. alert+20 C (full)
    int span = max(20, s.tempAlert + 20 - 40);
    vBar(B_X[2], B_Y, B_W, B_H, (long)B_H * (t - 40) / span, zoneColor(z), barC);
  }

  // ============================================================== 4 DUPLO
  // Twin round dials: TPS (left) and RPM (right); temperature column in the middle.
  static constexpr int D_LX = 72, D_RX = 248, D_CY = 126, D_R0 = 50, D_R1 = 60, D_SEGS = 27;
  static constexpr int D_TX = 151, D_TY = 66, D_TW = 18, D_TH = 112;
  int lastTpsSegs = -1;

  void staticDuplo(const DashSettings &s) {
    lastTpsSegs = -1;
    tv.drawCircle(D_LX, D_CY, D_R1 + 3, COL_FRAME);
    tv.drawCircle(D_RX, D_CY, D_R1 + 3, COL_FRAME);
    dialNumbers(D_LX, D_CY, D_R0 - 10, 0, 100, 25, 100);
    dialNumbers(D_RX, D_CY, D_R0 - 10, 0, s.rpmMax / 1000, 1, s.rpmMax / 1000, s.rpmLimit);
    text("TPS %", D_LX, D_CY + 22, &fonts::Font2, textdatum_t::middle_center, COL_LABEL);
    text("RPM", D_RX, D_CY + 22, &fonts::Font2, textdatum_t::middle_center, COL_LABEL);
    tv.drawRect(D_TX - 2, D_TY - 2, D_TW + 4, D_TH + 4, COL_FRAME);
    text("C", D_TX + D_TW / 2, D_TY + D_TH + 6, &fonts::Font2, textdatum_t::top_center, COL_LABEL);
  }

  void updateDuplo(const EngineData &e, const DashSettings &s) {
    int tps = constrain((int)lroundf(e.tps), 0, 100);
    segArc(D_LX, D_CY, D_R0, D_R1, D_SEGS, tps * D_SEGS / 100, lastTpsSegs, [&](int) { return accent; });
    if (tps != lastTps) {
      lastTps = tps;
      number(tps, D_LX, D_CY - 4, &fonts::Font4, textdatum_t::middle_center, COL_VALUE, 64);
    }

    int rpm = constrain(e.rpm, 0, 99999);
    segArc(D_RX, D_CY, D_R0, D_R1, D_SEGS, (long)rpm * D_SEGS / s.rpmMax, lastSegs,
           [&](int i) { return rpmColor((long)(i + 1) * s.rpmMax / D_SEGS, s); });
    if (rpm != lastRpm) {
      lastRpm = rpm;
      number(rpm, D_RX, D_CY - 4, &fonts::Font4, textdatum_t::middle_center,
             rpm >= s.rpmLimit ? TFT_RED : COL_VALUE, 72);
    }

    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      lastZone = z;
      number(t, D_TX + D_TW / 2, D_TY - 14, &fonts::Font2, textdatum_t::middle_center, zoneColor(z), 40);
    }
    int span = max(20, s.tempAlert + 20 - 40);
    vBar(D_TX, D_TY, D_TW, D_TH, (long)D_TH * (t - 40) / span, zoneColor(z), barC);

    int8_t sh = shiftState(rpm, s);
    if (sh != lastShift) {
      lastShift = sh;
      if (sh == 2) {
        tv.fillRoundRect(120, 202, 80, 24, 4, TFT_RED);
        tv.setFont(&fonts::Font2);
        tv.setTextDatum(textdatum_t::middle_center);
        tv.setTextColor(TFT_WHITE);
        tv.drawString("SHIFT", 160, 214);
      } else {
        tv.fillRoundRect(120, 202, 80, 24, 4, COL_BG);
      }
    }
  }

  // ============================================================== 5 CYBER
  // Hexagonal sci-fi frame, perspective road in the center, side scales.
  static constexpr int Y_RBAR_X = 26, Y_TBAR_X = 288, Y_BAR_Y = 70, Y_BAR_W = 6, Y_BAR_H = 128;

  void cyberFrame(uint16_t c, int inset) {
    const int p[][2] = { {8, 62}, {36, 36}, {284, 36}, {312, 62}, {312, 186}, {288, 228}, {32, 228}, {8, 186} };
    const int n = sizeof(p) / sizeof(p[0]);
    for (int i = 0; i < n; i++) {
      int x0 = p[i][0], y0 = p[i][1], x1 = p[(i + 1) % n][0], y1 = p[(i + 1) % n][1];
      // pull each vertex toward the center by `inset`
      x0 += (x0 < 160 ? inset : -inset); x1 += (x1 < 160 ? inset : -inset);
      y0 += (y0 < 132 ? inset : -inset); y1 += (y1 < 132 ? inset : -inset);
      tv.drawLine(x0, y0, x1, y1, c);
    }
  }

  void chevron(uint16_t c) {
    tv.fillTriangle(140, 214, 160, 198, 180, 214, c);
    tv.fillTriangle(146, 214, 160, 204, 174, 214, COL_BG);
  }

  void staticCyber(const DashSettings &s) {
    cyberFrame(accent, 0);
    cyberFrame(COL_FRAME, 4);
    // perspective road
    tv.drawLine(160, 72, 112, 216, accent);
    tv.drawLine(160, 72, 208, 216, accent);
    tv.drawLine(160, 72, 144, 216, COL_FRAME);
    tv.drawLine(160, 72, 176, 216, COL_FRAME);
    for (int y = 120; y < 216; y += 32) {
      int half = (y - 72) * 48 / 144;
      tv.drawFastHLine(160 - half, y, half * 2, COL_FRAME);
    }
    chevron(accent);
    // side scales: RPM x1000 (left) and temperature (right)
    tv.setFont(&fonts::Font0);
    tv.setTextDatum(textdatum_t::middle_left);
    int kmax = s.rpmMax / 1000;
    for (int k = 0; k <= kmax; k++) {
      int y = Y_BAR_Y + Y_BAR_H - Y_BAR_H * k / kmax;
      tv.setTextColor(k * 1000 >= s.rpmLimit ? TFT_RED : COL_LABEL, COL_BG);
      tv.drawNumber(k, Y_RBAR_X + 10, y);
    }
    tv.setTextDatum(textdatum_t::middle_right);
    int span = max(20, s.tempAlert + 20 - 40);
    for (int t = 40; t <= 40 + span; t += 20) {
      int y = Y_BAR_Y + Y_BAR_H - Y_BAR_H * (t - 40) / span;
      tv.setTextColor(t >= s.tempAlert ? TFT_RED : COL_LABEL, COL_BG);
      tv.drawNumber(t, Y_TBAR_X - 4, y);
    }
    text("x1000 r/min", 88, 132, &fonts::Font0, textdatum_t::middle_center, COL_LABEL);
    text("C  motor", 226, 132,&fonts::Font0, textdatum_t::middle_center, COL_LABEL);
    text("TPS", 52, 206, &fonts::Font0, textdatum_t::middle_left, COL_LABEL);
  }

  void updateCyber(const EngineData &e, const DashSettings &s) {
    int rpm = constrain(e.rpm, 0, 99999);
    if (rpm / 100 != lastRpm) {   // display has 0.1 x1000 resolution
      lastRpm = rpm / 100;
      char b[8];
      snprintf(b, sizeof b, "%.1f", rpm / 1000.0f);
      // padding keeps clear of the left scale labels (x < 43)
      text(b, 88, 102, &fonts::Font7, textdatum_t::middle_center, rpm >= s.rpmLimit ? TFT_RED : COL_VALUE, 90);
    }
    vBar(Y_RBAR_X, Y_BAR_Y, Y_BAR_W, Y_BAR_H, (long)Y_BAR_H * rpm / s.rpmMax, rpmColor(rpm, s), barA);

    int t = constrain((int)lroundf(e.temp), -40, 199);
    int z = tempZone(t, s);
    if (t != lastTemp || z != lastZone) {
      lastTemp = t;
      lastZone = z;
      // Font6 is narrower than Font7: keeps clear of the road (x > 183) and right scale (x < 266)
      number(t, 226, 102, &fonts::Font6, textdatum_t::middle_center, z >= 2 ? zoneColor(z) : COL_VALUE, 80);
    }
    int span = max(20, s.tempAlert + 20 - 40);
    vBar(Y_TBAR_X, Y_BAR_Y, Y_BAR_W, Y_BAR_H, (long)Y_BAR_H * (t - 40) / span, zoneColor(z), barC);

    int tps = constrain((int)lroundf(e.tps), 0, 100);
    hBar(74, 203, 50, 6, 50 * tps / 100, accent, barB);
    if (tps != lastTps) {
      lastTps = tps;
      number(tps, 128, 206, &fonts::Font0, textdatum_t::middle_left, COL_VALUE, 18);
    }

    int8_t sh = shiftState(rpm, s);
    if (sh != lastShift) {
      lastShift = sh;
      chevron(sh == 2 ? TFT_RED : accent);
    }
  }

  // ============================================================= 6 CUSTOM
  // Each widget keeps its own cache so only changed values are repainted.
  struct CustomCache {
    char     text[12];
    uint16_t color;
    BarCache bar;
    int      lit;
  };
  CustomCache ccache[HUDC_MAX];

  struct Box { int x, y, w, h; };

  static Box cellBox(const HudWidget &w) {
    return { HUDC_X0 + w.col * HUDC_CW, HUDC_Y0 + w.row * HUDC_CH, w.w * HUDC_CW, w.h * HUDC_CH };
  }

  // Area where the value text goes (cleared before each repaint).
  static Box valueBox(const HudWidget &w) {
    Box b = cellBox(w);
    if (w.style == HUDC_ARC) {
      int r1 = min(b.w, b.h - 12) / 2 - 3;
      int r0 = r1 - max(4, r1 / 4);
      int side = (int)(r0 * 1.3f);
      int cx = b.x + b.w / 2, cy = b.y + 12 + (b.h - 12) / 2;
      return { cx - side / 2, cy - side / 2, side, side };
    }
    int top = b.y + 14;                                       // below the label
    int bottom = b.y + b.h - (w.style == HUDC_BAR ? 12 : 4);  // above the bar
    return { b.x + 4, top, b.w - 8, bottom - top };
  }

  uint16_t customAlert(const HudChannel &c, float v, const EngineData &e, const DashSettings &s) const {
    const String k = c.key;
    if (k == "rpm")     return rpmColor((int)v, s) == accent ? 0 : rpmColor((int)v, s);
    if (k == "temp")    return v >= s.tempAlert ? TFT_RED : (v >= s.tempAlert - 10 ? TFT_YELLOW : 0);
    if (k == "oil")     return (v < 1.0f && e.rpm > 1500) ? TFT_RED : 0;
    if (k == "batt")    return v < 12.0f ? TFT_YELLOW : 0;
    if (k == "oilT")    return v >= 120 ? TFT_RED : 0;
    if (k == "egt")     return v >= 900 ? TFT_RED : 0;
    if (k == "dutyA")   return v >= 85 ? TFT_RED : 0;
    if (k == "cut")     return v > 0 ? TFT_RED : 0;
    if (k == "twoStep") return v >= 0.5f ? TFT_YELLOW : 0;
    return 0;
  }

  static void formatValue(const HudChannel &c, float v, char *out, size_t n, bool seg7 = false) {
    const String k = c.key;
    if (k == "gear")                    { if (v < 0.5f) snprintf(out, n, "N"); else snprintf(out, n, "%d", (int)lroundf(v)); return; }
    if (k == "twoStep" || k == "fan")   { snprintf(out, n, v >= 0.5f ? "ON" : "OFF"); return; }
    // 7-segment digits look like an old gauge: whole numbers unless the value is small
    int dec = (seg7 && fabsf(v) >= 10) ? 0 : c.decimals;
    snprintf(out, n, "%.*f", dec, v);
  }

  // ---- 7-segment digits (HUDC_SEG7): unlit segments stay dim, like a real display.
  //      Segment bits: a=1 b=2 c=4 d=8 e=16 f=32 g=64
  static uint8_t segBits(char ch) {
    static const uint8_t digits[] = { 0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F };
    if (ch >= '0' && ch <= '9') return digits[ch - '0'];
    switch (ch) {
      case '-': return 0x40;
      case 'N': return 0x37;
      case 'O': return 0x3F;
      case 'F': return 0x71;
      default:  return 0;
    }
  }

  static uint16_t dimColor(uint16_t c) {   // ~18 % brightness, for unlit segments
    uint16_t r = (c >> 11) & 0x1F, g = (c >> 5) & 0x3F, b = c & 0x1F;
    return ((r * 3 / 16) << 11) | ((g * 3 / 16) << 5) | (b * 3 / 16);
  }

  void seg7Digit(int x, int y, int w, int h, uint8_t bits, uint16_t on, uint16_t off) {
    int t = max(2, min(w, h) / 6), hh = h / 2;
    struct { int x, y, w, h; } s[7] = {
      { x + t, y, w - 2 * t, t },                       // a
      { x + w - t, y + t, t, hh - t - t / 2 },          // b
      { x + w - t, y + hh + t / 2, t, hh - t - t / 2 }, // c
      { x + t, y + h - t, w - 2 * t, t },               // d
      { x, y + hh + t / 2, t, hh - t - t / 2 },         // e
      { x, y + t, t, hh - t - t / 2 },                  // f
      { x + t, y + hh - t / 2, w - 2 * t, t },          // g
    };
    for (int i = 0; i < 7; i++)
      tv.fillRoundRect(s[i].x, s[i].y, s[i].w, s[i].h, t / 2, (bits >> i) & 1 ? on : off);
  }

  void seg7Text(const char *txt, int bx, int by, int bw, int bh, uint16_t color) {
    int digits = 0, dots = 0;
    for (const char *p = txt; *p; p++) (*p == '.') ? dots++ : digits++;
    if (!digits) return;
    int gap = max(2, bw / 40);
    int dw = min((bw - dots * 6) / digits - gap, bh * 6 / 10);   // digit keeps a 0.6 aspect
    int dh = min(bh, dw * 5 / 3);
    int total = digits * (dw + gap) + dots * 6 - gap;
    int x = bx + (bw - total) / 2, y = by + (bh - dh) / 2;
    uint16_t off = dimColor(color);
    for (const char *p = txt; *p; p++) {
      if (*p == '.') {
        int d = max(2, dw / 6);
        tv.fillRect(x + 1, y + dh - d, d, d, color);
        x += 6;
        continue;
      }
      seg7Digit(x, y, dw, dh, segBits(*p), color, off);
      x += dw + gap;
    }
  }

  // ---- LED row (HUDC_LEDS): only the LEDs that change are repainted.
  template <typename F>
  void ledRow(int x, int y, int w, int h, int segs, int lit, int &last, F colorOf) {
    lit = constrain(lit, 0, segs);
    if (lit == last) return;
    int from = (last < 0) ? 0 : min(lit, last);
    int to   = (last < 0) ? segs : max(lit, last);
    const int gap = 3;
    int sw = (w - (segs - 1) * gap) / segs;
    for (int i = from; i < to; i++)
      tv.fillRoundRect(x + i * (sw + gap), y, sw, h, 2, i < lit ? colorOf(i) : COL_OFF);
    last = lit;
  }

  static int ledCount(int w) { return constrain(w / 14, 6, 24); }

  // Largest font whose text fits the box (7-segment only for plain numbers).
  const lgfx::IFont *fitFont(const char *txt, int w, int h) {
    bool numeric = true;
    for (const char *p = txt; *p; p++) if (!isdigit(*p) && *p != '.' && *p != '-') numeric = false;
    const lgfx::IFont *fonts[] = { &fonts::Font7, &fonts::Font4, &fonts::Font2, &fonts::Font0 };
    for (auto f : fonts) {
      if (f == &fonts::Font7 && !numeric) continue;
      tv.setFont(f);
      if (tv.textWidth(txt) <= w && tv.fontHeight() <= h) return f;
    }
    return &fonts::Font0;
  }

  void staticCustom(const DashSettings &) {
    for (int i = 0; i < customCount; i++) {
      const HudWidget &w = custom[i];
      const HudChannel &c = HUD_CHANNELS[w.ch];
      Box b = cellBox(w);
      uint16_t frame = (w.color && w.color <= ACCENT_COUNT) ? ACCENTS[w.color - 1].color : COL_FRAME;
      tv.drawRoundRect(b.x + 1, b.y + 1, b.w - 2, b.h - 2, 4, frame);
      char label[24];
      snprintf(label, sizeof label, c.unit[0] ? "%s %s" : "%s", c.label, c.unit);
      text(label, b.x + 5, b.y + 5, &fonts::Font0, textdatum_t::top_left, COL_LABEL);
      ccache[i].text[0] = 0;
      ccache[i].color = 0xFFFF - 1;   // force first paint
      ccache[i].bar = BarCache();
      ccache[i].lit = -1;
    }
    if (customCount == 0) {
      text("HUD PERSONALIZADO VAZIO", 160, 120, &fonts::Font2, textdatum_t::middle_center, COL_LABEL);
      text("monte o seu no app AP SpeedDash", 160, 140, &fonts::Font0, textdatum_t::middle_center, COL_LABEL);
    }
  }

  void updateCustom(const EngineData &e, const DashSettings &s) {
    for (int i = 0; i < customCount; i++) {
      const HudWidget &w = custom[i];
      const HudChannel &c = HUD_CHANNELS[w.ch];
      CustomCache &cc = ccache[i];

      float v = 0;
      bool has = valueFn && valueFn(w.ch, v);
      char txt[12];
      if (has) formatValue(c, v, txt, sizeof txt, w.style == HUDC_SEG7);
      else snprintf(txt, sizeof txt, "--");

      uint16_t alert = has ? customAlert(c, v, e, s) : 0;
      // own block color (0 = follow the HUD accent; the value text stays white then)
      uint16_t own = (w.color && w.color <= ACCENT_COUNT) ? ACCENTS[w.color - 1].color : accent;
      uint16_t color = !has ? COL_LABEL : (alert ? alert : (w.color ? own : COL_VALUE));
      // 7-segment digits are always colored (white segments look odd)
      if (w.style == HUDC_SEG7 && has && !alert) color = own;

      float maxV0 = (strcmp(c.key, "rpm") == 0) ? (float)s.rpmMax : c.maxV;
      float frac0 = has ? constrain((v - c.minV) / (maxV0 - c.minV), 0.0f, 1.0f) : 0.0f;

      if (w.style == HUDC_LEDS) {   // LED row only, no number
        Box b = cellBox(w);
        int segs = ledCount(b.w - 10);
        bool isRpm = strcmp(c.key, "rpm") == 0;
        uint16_t flat = alert ? alert : own;
        if (!isRpm && cc.bar.color != flat) { cc.lit = -1; cc.bar.color = flat; }
        int top = b.y + 14, hgt = max(4, b.h - 14 - 6);
        ledRow(b.x + 5, top, b.w - 10, hgt, segs, (int)(segs * frac0 + 0.5f), cc.lit, [&](int k) {
          if (!isRpm) return flat;
          uint16_t rc = rpmColor((long)(k + 1) * s.rpmMax / segs, s);
          return rc == accent ? own : rc;
        });
        continue;
      }

      if (w.style == HUDC_SEG7) {
        if (strcmp(txt, cc.text) != 0 || color != cc.color) {
          Box vb = valueBox(w);
          tv.fillRect(vb.x, vb.y, vb.w, vb.h, COL_BG);
          seg7Text(txt, vb.x, vb.y, vb.w, vb.h, color);
          strncpy(cc.text, txt, sizeof cc.text);
          cc.color = color;
        }
        continue;
      }

      // value text
      if (strcmp(txt, cc.text) != 0 || color != cc.color) {
        Box vb = valueBox(w);
        tv.fillRect(vb.x, vb.y, vb.w, vb.h, COL_BG);
        const lgfx::IFont *f = fitFont(txt, vb.w, vb.h);
        tv.setFont(f);
        tv.setTextDatum(textdatum_t::middle_center);
        tv.setTextColor(color, COL_BG);
        tv.drawString(txt, vb.x + vb.w / 2, vb.y + vb.h / 2);
        strncpy(cc.text, txt, sizeof cc.text);
        cc.color = color;
      }

      float maxV = (strcmp(c.key, "rpm") == 0) ? (float)s.rpmMax : c.maxV;
      float frac = has ? constrain((v - c.minV) / (maxV - c.minV), 0.0f, 1.0f) : 0.0f;
      Box b = cellBox(w);

      if (w.style == HUDC_BAR) {
        hBar(b.x + 5, b.y + b.h - 10, b.w - 10, 5, (int)((b.w - 10) * frac), alert ? alert : own, cc.bar);
      } else if (w.style == HUDC_ARC) {
        int r1 = min(b.w, b.h - 12) / 2 - 3;
        int r0 = r1 - max(4, r1 / 4);
        int cx = b.x + b.w / 2, cy = b.y + 12 + (b.h - 12) / 2;
        const int segs = 24;
        bool isRpm = strcmp(c.key, "rpm") == 0;
        uint16_t flat = alert ? alert : own;
        // a color change repaints every lit segment
        if (!isRpm && cc.bar.color != flat) { cc.lit = -1; cc.bar.color = flat; }
        segArc(cx, cy, r0, r1, segs, (int)(segs * frac + 0.5f), cc.lit, [&](int k) {
          if (!isRpm) return flat;
          uint16_t rc = rpmColor((long)(k + 1) * s.rpmMax / segs, s);
          return rc == accent ? own : rc;   // keep yellow/red zones, own color below them
        });
      }
    }
  }
};
