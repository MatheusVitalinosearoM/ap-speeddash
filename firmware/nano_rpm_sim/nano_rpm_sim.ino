/*
  nano_rpm_sim — 60-2 crank-wheel RPM simulator for a FuelTech FT300 on the bench
  Board: Arduino Nano (ATmega328P, 16 MHz)

  Generates the signal of a 60-2 trigger wheel (58 teeth + gap of 2 missing teeth)
  as a 0/5 V square wave, like a Hall-effect sensor. Timing comes from Timer1
  (0.5 us resolution) in an interrupt, so the signal stays exact at any RPM.

  WIRING
    D2  -> FT300 RPM signal input (shielded wire, "Sinal de Rotacao")
    GND -> FT300 battery negative (black wire, pin 19) - common ground is mandatory
    D3  -> optional phase/cam signal: 1 pulse every 2 revolutions (sequential setups)
    D13 -> on-board LED, blinks once per revolution
    Push buttons (each one between the pin and GND, no resistor needed - internal pull-up):
    D4  -> [+]      +100 rpm  (hold: repeats, +500 rpm steps after 1 s)
    D5  -> [-]      -100 rpm  (hold: repeats, -500 rpm steps after 1 s)
    D6  -> [LIGA]   start / stop the signal (starts at the last RPM, 1000 the first time)
    D7  -> [PRESET] jump to the next preset: 1000, 2000, 3000, 4000, 5000, 6000, 7000
                    HOLD [PRESET] 2 s: invert the signal polarity (saved, LED blinks 3x)

  FT300 SETUP (bench)
    Ignicao com Roda Fonica, roda 60-2, Sensor de Fase "Nao utilizado",
    Modo de ignicao "Centelha perdida". Keep injector and coil outputs DISCONNECTED or
    disabled while testing - the ECU will fire them at the simulated RPM.

    Sensor de rotacao = HALL     -> D2 straight to the RPM input (0/5 V square wave).
    Sensor de rotacao = INDUTIVO -> the inductive (VR) input looks for the signal crossing
    ZERO volts, which a 0/5 V wave never does. Make it swing +/- with an AC coupling:

        D2 ---||--------+---- FT300 RPM input (center wire of the shielded cable)
             1 uF       |
          (ceramic or   10k
           polyester)   |
        GND ------------+---- FT300 battery negative (black wire, pin 19)

      1 uF x 10k = 10 ms, so the square wave keeps its shape (about +/-2.5 V around 0 V)
      down to ~100 rpm. Shield of the RPM cable stays isolated (FT300 manual).
      If the RPM shows but is unstable, send 'i' (invert): VR inputs trigger on one
      specific zero crossing.

  SERIAL COMMANDS (optional, 115200 baud, Serial Monitor with "Newline")
    r3000   set RPM and start (100 .. 12000)
    s       sweep mode: idle -> RPM_SWEEP_MAX -> idle, every SWEEP_SECONDS
    0       stop (output held low)
    i       invert output polarity (if the FT reads the wrong edge)
    ?       status
*/

#include <Arduino.h>
#include <EEPROM.h>

const int EE_INVERTED = 0;   // EEPROM byte: 1 = output inverted (survives power off)

// ---------- Settings ----------
const uint8_t  PIN_CRANK = 2;      // PD2
const uint8_t  PIN_CAM   = 3;      // PD3
const uint8_t  PIN_LED   = 13;     // PB5
const uint8_t  PIN_UP     = 4;     // [+]
const uint8_t  PIN_DOWN   = 5;     // [-]
const uint8_t  PIN_START  = 6;     // [LIGA]
const uint8_t  PIN_PRESET = 7;     // [PRESET]

const uint8_t  TEETH_TOTAL   = 60;   // wheel positions
const uint8_t  TEETH_MISSING = 2;    // gap (60-2)

const uint16_t RPM_MIN        = 100;
const uint16_t RPM_MAX        = 12000;
const uint16_t RPM_STEP       = 100;   // short press
const uint16_t RPM_STEP_FAST  = 500;   // while holding more than 1 s
const uint16_t PRESETS[]      = { 1000, 2000, 3000, 4000, 5000, 6000, 7000 };
const uint16_t RPM_IDLE       = 900;
const uint16_t RPM_SWEEP_MAX  = 7000;
const uint8_t  SWEEP_SECONDS  = 10;

// ---------- Signal generator (Timer1 ISR) ----------
// One wheel revolution = 60 positions x 2 half-steps (tooth high, then low) = 120 half-steps.
// The last TEETH_MISSING positions stay low: that is the gap the ECU syncs on.
const uint8_t HALF_STEPS       = TEETH_TOTAL * 2;
const uint8_t FIRST_GAP_STEP   = (TEETH_TOTAL - TEETH_MISSING) * 2;

volatile uint32_t nextTicks16 = 0;    // half-step length in 1/16 Timer1 ticks (0.5 us / 16), 0 = stopped
volatile uint8_t  fracAcc   = 0;      // carries the fractional ticks so the average RPM is exact
volatile uint8_t  step      = 0;      // 0 .. 119
volatile bool     camPhase  = false;  // toggles every revolution (cam = 1 pulse / 2 revs)
volatile bool     inverted  = false;

// RPM -> half-step length.  tooth period = 60 s / (rpm * 60) = 1 / rpm  [s]
// half-step = 1 / (2 * rpm) s ; ticks at 2 MHz (prescaler 8) = 1e6 / rpm.
// Kept in 1/16 tick so the fraction is not lost (e.g. 6500 rpm = 153.85 ticks): the ISR
// alternates 153/154-tick steps and the average speed is exact.
inline uint32_t ticks16For(uint16_t rpm) { return 16000000UL / rpm; }

inline uint16_t takeTicks() {             // integer ticks for the next half-step
  uint32_t acc = nextTicks16 + fracAcc;
  fracAcc = acc & 15;
  return (uint16_t)(acc >> 4);
}

inline void writeCrank(bool level) {
  if (level ^ inverted) PORTD |= _BV(PD2); else PORTD &= ~_BV(PD2);
}

ISR(TIMER1_COMPA_vect) {
  uint8_t s = step;
  bool high;
  if (s >= FIRST_GAP_STEP) high = false;   // missing teeth
  else high = !(s & 1);                    // even half-step = tooth, odd = space
  writeCrank(high);

  // cam: short pulse on the first tooth of every second revolution
  if (s == 0 && camPhase) PORTD |= _BV(PD3);
  if (s == 4) PORTD &= ~_BV(PD3);

  if (++s >= HALF_STEPS) {
    s = 0;
    camPhase = !camPhase;
    PINB = _BV(PB5);                       // toggle LED once per revolution
  }
  step = s;

  // A new speed takes effect on the next half-step. OCR1A is only written here, right
  // after a compare match, so a period in progress is never cut short.
  if (nextTicks16) OCR1A = takeTicks() - 1;
}

void startTimer() {
  noInterrupts();
  TCCR1A = 0;
  TCCR1B = _BV(WGM12) | _BV(CS11);        // CTC mode, prescaler 8 -> 2 MHz (0.5 us)
  TCNT1  = 0;
  fracAcc = 0;
  OCR1A  = takeTicks() - 1;
  TIMSK1 = _BV(OCIE1A);
  interrupts();
}

void stopTimer() {
  noInterrupts();
  TIMSK1 = 0;
  TCCR1B = 0;
  interrupts();
  writeCrank(false);
  PORTD &= ~_BV(PD3);
}

// ---------- Control ----------
enum Mode : uint8_t { MODE_STOP, MODE_FIXED, MODE_SWEEP };
Mode     mode     = MODE_STOP;     // starts stopped: press [LIGA]
uint16_t fixedRpm = 1000;          // RPM used by [LIGA], [+], [-], [PRESET]
uint16_t rpmNow   = 0;
uint8_t  presetIx = 0;
String   cmd;

void setRpm(uint16_t rpm) {
  if (rpm == 0) {
    if (rpmNow) stopTimer();
    rpmNow = 0;
    nextTicks16 = 0;
    return;
  }
  rpm = constrain(rpm, RPM_MIN, RPM_MAX);
  if (rpm == rpmNow) return;
  noInterrupts();
  nextTicks16 = ticks16For(rpm);
  interrupts();
  if (!rpmNow) startTimer();
  rpmNow = rpm;
}

uint16_t sweepRpm() {
  // triangle wave idle -> max -> idle
  uint32_t period = (uint32_t)SWEEP_SECONDS * 1000UL;
  uint32_t t = millis() % period;
  uint32_t half = period / 2;
  uint32_t k = (t < half) ? t : (period - t);           // 0 .. half
  return RPM_IDLE + (uint32_t)(RPM_SWEEP_MAX - RPM_IDLE) * k / half;
}

void printStatus() {
  static const char *names[] = { "parado", "ligado", "varredura" };
  Serial.print(F("modo="));   Serial.print(names[mode]);
  Serial.print(F(" rpm_ajustado=")); Serial.print(fixedRpm);
  Serial.print(F(" rpm_saida="));    Serial.print(rpmNow);
  Serial.print(F(" invertido="));    Serial.println(inverted ? F("sim") : F("nao"));
}

// ---------- Buttons (to GND, internal pull-up) ----------
// Debounced; [+]/[-] auto-repeat while held (every 150 ms, bigger steps after 1 s).
// (member function on purpose: the Arduino builder would put a free function's
//  prototype above the struct and fail to compile)
struct Button {
  uint8_t  pin;
  bool     down, raw;           // debounced / raw state
  uint32_t changedMs, pressedMs, repeatMs;
  explicit Button(uint8_t p) : pin(p), down(false), raw(false), changedMs(0), pressedMs(0), repeatMs(0) {}

  // Returns true once on press; with autoRepeat also while held.
  bool pressed(bool autoRepeat, bool &longHold) {
    bool r = digitalRead(pin) == LOW;
    uint32_t now = millis();
    if (r != raw) { raw = r; changedMs = now; }
    longHold = false;
    if (now - changedMs < 25) return false;       // debounce
    if (r && !down) {                             // new press
      down = true; pressedMs = now; repeatMs = now;
      return true;
    }
    if (!r) { down = false; return false; }
    if (autoRepeat && now - pressedMs > 400 && now - repeatMs >= 150) {
      repeatMs = now;
      longHold = now - pressedMs > 1000;
      return true;
    }
    return false;
  }
};
Button bUp(PIN_UP), bDown(PIN_DOWN), bStart(PIN_START), bPreset(PIN_PRESET);

void toggleInverted() {
  inverted = !inverted;
  EEPROM.update(EE_INVERTED, inverted ? 1 : 0);
  // feedback: 3 quick LED blinks (the LED also blinks per revolution when running)
  for (uint8_t k = 0; k < 6; k++) { PINB = _BV(PB5); delay(120); }
  printStatus();
}

void changeRpm(int delta) {
  long v = (long)fixedRpm + delta;
  if (delta > 0 && v % 100) v = v - (v % 100);    // keep round numbers after a big step
  fixedRpm = constrain(v, (long)RPM_MIN, (long)RPM_MAX);
  if (mode == MODE_SWEEP) mode = MODE_FIXED;
}

void serviceButtons() {
  bool longHold;
  if (bUp.pressed(true, longHold))   { changeRpm(longHold ? RPM_STEP_FAST : RPM_STEP);   printStatus(); }
  if (bDown.pressed(true, longHold)) { changeRpm(-(int)(longHold ? RPM_STEP_FAST : RPM_STEP)); printStatus(); }
  if (bStart.pressed(false, longHold)) {
    mode = (mode == MODE_STOP) ? MODE_FIXED : MODE_STOP;
    printStatus();
  }
  // hold [PRESET] for 2 s: invert polarity (for the VR/inductive input), saved in EEPROM
  static bool invertDone = false;
  if (bPreset.down && millis() - bPreset.pressedMs > 2000 && !invertDone) {
    invertDone = true;
    toggleInverted();
  }
  if (!bPreset.down) invertDone = false;

  if (bPreset.pressed(false, longHold)) {
    fixedRpm = PRESETS[presetIx];
    presetIx = (presetIx + 1) % (sizeof(PRESETS) / sizeof(PRESETS[0]));
    if (mode == MODE_SWEEP) mode = MODE_FIXED;
    printStatus();
  }
}

void handleCommand(String c) {
  c.trim();
  if (!c.length()) return;
  char k = tolower(c[0]);
  if (k == 'r') {
    long v = c.substring(1).toInt();
    if (v < RPM_MIN || v > RPM_MAX) { Serial.println(F("ERR rpm 100..12000")); return; }
    fixedRpm = v;
    mode = MODE_FIXED;
  } else if (k == 's') mode = MODE_SWEEP;
  else if (k == '0') mode = MODE_STOP;
  else if (k == 'i') { toggleInverted(); return; }
  else if (k != '?') { Serial.println(F("comandos: r3000 | s | 0 | i | ?")); return; }
  printStatus();
}

void setup() {
  pinMode(PIN_CRANK, OUTPUT);
  pinMode(PIN_CAM, OUTPUT);
  pinMode(PIN_LED, OUTPUT);
  digitalWrite(PIN_CRANK, LOW);
  digitalWrite(PIN_CAM, LOW);
  pinMode(PIN_UP, INPUT_PULLUP);
  pinMode(PIN_DOWN, INPUT_PULLUP);
  pinMode(PIN_START, INPUT_PULLUP);
  pinMode(PIN_PRESET, INPUT_PULLUP);
  inverted = EEPROM.read(EE_INVERTED) == 1;
  writeCrank(false);
  Serial.begin(115200);
  Serial.println(F("Simulador 60-2 para FT300 - botoes: D4 [+]  D5 [-]  D6 [LIGA]  D7 [PRESET]"));
  printStatus();
}

void loop() {
  while (Serial.available()) {
    char ch = Serial.read();
    if (ch == '\n' || ch == '\r') { handleCommand(cmd); cmd = ""; }
    else if (cmd.length() < 16) cmd += ch;
  }
  serviceButtons();

  uint16_t target = 0;
  switch (mode) {
    case MODE_FIXED: target = fixedRpm;   break;
    case MODE_SWEEP: target = sweepRpm(); break;
    default:         target = 0;          break;
  }
  setRpm(target);
  delay(2);
}
