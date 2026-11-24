#pragma once
/*
  HudChannels.h — values that can be placed on the custom HUD (HUD 6 "personalizado").

  The key list and order must match the app (lib/models/channels.dart ids).
  Labels are plain ASCII: the composite-video fonts have no accented characters.
*/
#include <Arduino.h>

struct HudChannel {
  const char *key;      // id used in the /hudc spec (same as the app)
  const char *label;    // short label shown on the TV
  const char *unit;
  uint8_t     decimals;
  float       minV, maxV;   // bar / arc range (rpm uses the configured scale)
  uint16_t    dataId;       // FTCAN DataID, 0 = engine value (rpm/tps/temp)
};

static const HudChannel HUD_CHANNELS[] = {
  { "rpm",     "RPM",         "",     0,  0,    8000, 0      },
  { "tps",     "TPS",         "%",    1,  0,    100,  0      },
  { "temp",    "TEMP MOTOR",  "C",    1,  40,   130,  0      },
  { "map",     "MAP",         "bar",  2, -1,    3,    0x0002 },
  { "oil",     "OLEO",        "bar",  2,  0,    8,    0x0005 },
  { "fuel",    "COMBUST.",    "bar",  2,  0,    8,    0x0006 },
  { "batt",    "BATERIA",     "V",    2,  10,   15,   0x0009 },
  { "lambda",  "LAMBDA",      "",     3,  0.6f, 1.3f, 0x0027 },
  { "gear",    "MARCHA",      "",     0,  0,    6,    0x0011 },
  { "speed",   "VELOC.",      "km/h", 1,  0,    300,  0x000A },
  { "ign",     "PONTO",       "grau", 1, -10,   50,   0x0047 },
  { "airT",    "TEMP AR",     "C",    1,  0,    100,  0x0003 },
  { "oilT",    "TEMP OLEO",   "C",    1,  40,   150,  0x008C },
  { "injA",    "INJ A",       "ms",   2,  0,    25,   0x0043 },
  { "dutyA",   "DUTY A",      "%",    1,  0,    100,  0x0045 },
  { "egt",     "EGT",         "C",    0,  0,    1100, 0x003D },
  { "water",   "AGUA",        "bar",  2,  0,    3,    0x0007 },
  { "brake",   "FREIO",       "bar",  2,  0,    100,  0x0151 },
  { "flow",    "FLUXO",       "L/m",  2,  0,    10,   0x0150 },
  { "transT",  "TEMP CAMBIO", "C",    1,  20,   150,  0x008A },
  { "twoStep", "2-STEP",      "",     0,  0,    1,    0x0048 },
  { "cut",     "CORTE",       "%",    0,  0,    100,  0x004B },
  { "fan",     "VENTOINHA",   "",     0,  0,    1,    0x004D },
};
static const uint8_t HUD_CHANNEL_COUNT = sizeof(HUD_CHANNELS) / sizeof(HUD_CHANNELS[0]);

inline int hudChannelIndex(const String &key) {
  for (uint8_t i = 0; i < HUD_CHANNEL_COUNT; i++) if (key == HUD_CHANNELS[i].key) return i;
  return -1;
}

// ---------- Custom HUD layout ----------
// Screen area below the header is a 4 x 4 grid of 76 x 49 px cells.
static const uint8_t HUDC_COLS = 4, HUDC_ROWS = 4, HUDC_MAX = 10;
static const int HUDC_X0 = 8, HUDC_Y0 = 36, HUDC_CW = 76, HUDC_CH = 49;

// LEDS: row of LED blocks (shift-light look, no number). SEG7: value in 7-segment digits.
enum : uint8_t { HUDC_NUMBER = 0, HUDC_BAR = 1, HUDC_ARC = 2, HUDC_LEDS = 3, HUDC_SEG7 = 4 };

struct HudWidget {
  uint8_t ch;        // index into HUD_CHANNELS
  uint8_t col, row;  // top-left cell
  uint8_t w, h;      // span in cells
  uint8_t style;     // HUDC_NUMBER | HUDC_BAR | HUDC_ARC | HUDC_LEDS | HUDC_SEG7
  uint8_t color;     // 0 = HUD accent, k = ACCENTS[k-1] (own color per block)
};

// Default custom layout (also used by "/hudc reset").
static const char *HUDC_DEFAULT =
    "rpm,0,0,4,2,1,0;tps,0,2,2,1,1,0;temp,2,2,2,1,1,0;map,0,3,1,1,0,0;oil,1,3,1,1,0,0;batt,2,3,1,1,0,0;"
    "lambda,3,3,1,1,0,0";

// Parse "key,col,row,w,h,style[,color];..." into widgets. Returns count, or -1 on error
// (unknown key, out of the grid, overlapping widgets, too many widgets).
// The color field is optional so layouts saved by older versions still load.
inline int parseHudSpec(const String &spec, HudWidget *out) {
  int n = 0, start = 0;
  bool used[HUDC_ROWS][HUDC_COLS] = {};
  while (start < (int)spec.length()) {
    int end = spec.indexOf(';', start);
    if (end < 0) end = spec.length();
    String item = spec.substring(start, end);
    start = end + 1;
    item.trim();
    if (!item.length()) continue;
    if (n >= HUDC_MAX) return -1;

    int f[6] = { 0, 0, 0, 0, 0, 0 }, nf = 0, p = item.indexOf(',');
    if (p < 0) return -1;
    int ch = hudChannelIndex(item.substring(0, p));
    if (ch < 0) return -1;
    while (p < (int)item.length() && nf < 6) {
      int q = item.indexOf(',', p + 1);
      String num = (q < 0) ? item.substring(p + 1) : item.substring(p + 1, q);
      if (!num.length()) return -1;
      f[nf++] = num.toInt();
      p = (q < 0) ? item.length() : q;
    }
    if (nf < 5) return -1;
    int col = f[0], row = f[1], w = f[2], h = f[3], style = f[4], color = f[5];
    if (color < 0 || color > 32) return -1;
    if (col < 0 || row < 0 || w < 1 || h < 1 || col + w > HUDC_COLS || row + h > HUDC_ROWS) return -1;
    if (style < HUDC_NUMBER || style > HUDC_SEG7) return -1;
    for (int r = row; r < row + h; r++)
      for (int c = col; c < col + w; c++) {
        if (used[r][c]) return -1;
        used[r][c] = true;
      }
    out[n++] = { (uint8_t)ch, (uint8_t)col, (uint8_t)row, (uint8_t)w, (uint8_t)h, (uint8_t)style, (uint8_t)color };
  }
  return n;
}

inline String hudSpecString(const HudWidget *w, int n) {
  String s;
  for (int i = 0; i < n; i++) {
    if (i) s += ';';
    s += HUD_CHANNELS[w[i].ch].key;
    s += ',' + String(w[i].col) + ',' + String(w[i].row) + ',' + String(w[i].w) + ',' + String(w[i].h) +
         ',' + String(w[i].style) + ',' + String(w[i].color);
  }
  return s;
}
