/*
  nano_rpm_sim — 60-2 crank-wheel RPM simulator for a FuelTech FT300 on the bench
  Board: Arduino Nano (ATmega328P, 16 MHz)

  Generates the signal of a 60-2 trigger wheel (58 teeth + gap of 2 missing teeth)
  as a 0/5 V square wave, like a Hall-effect sensor. Timing comes from Timer1
  (0.5 us resolution) in an interrupt, so the signal stays exact at any RPM.

  WIRING
    D2  -> FT300 RPM signal input (shielded wire, "Sinal de Rotacao")
    GND -> FT300 signal ground (common ground is mandatory)
    D3  -> optional phase/cam signal: 1 pulse every 2 revolutions (sequential setups)
    A0  -> potentiometer wiper (10k between 5V and GND) for manual RPM
    D13 -> on-board LED, blinks once per revolution

  FT300 SETUP (bench)
    Trigger: roda fonica 60-2, sensor tipo HALL (5 V square wave; an inductive/VR
    input setting may not read it). Keep injector and coil outputs DISCONNECTED or
    disabled while testing - the ECU will fire them at the simulated RPM.

  SERIAL COMMANDS (115200 baud, Serial Monitor with "Newline")
    r3000   fixed RPM (100 .. 12000)
    p       potentiometer mode (A0 sets RPM from RPM_POT_MIN to RPM_POT_MAX)
    s       sweep mode: idle -> RPM_SWEEP_MAX -> idle, every SWEEP_SECONDS
    0       stop (output held low)
    i       invert output polarity (if the FT reads the wrong edge)
    ?       status
*/

#include <Arduino.h>

// ---------- Settings ----------
const uint8_t  PIN_CRANK = 2;      // PD2
const uint8_t  PIN_CAM   = 3;      // PD3
const uint8_t  PIN_POT   = A0;
const uint8_t  PIN_LED   = 13;     // PB5

const uint8_t  TEETH_TOTAL   = 60;   // wheel positions
const uint8_t  TEETH_MISSING = 2;    // gap (60-2)

const uint16_t RPM_MIN        = 100;
const uint16_t RPM_MAX        = 12000;
const uint16_t RPM_POT_MIN    = 300;
const uint16_t RPM_POT_MAX    = 8000;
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
enum Mode : uint8_t { MODE_STOP, MODE_FIXED, MODE_POT, MODE_SWEEP };
Mode     mode     = MODE_POT;
uint16_t fixedRpm = RPM_IDLE;
uint16_t rpmNow   = 0;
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

uint16_t potRpm() {
  // average a few readings to avoid jitter; map 0..1023 to the pot range
  uint32_t sum = 0;
  for (uint8_t i = 0; i < 8; i++) sum += analogRead(PIN_POT);
  uint16_t v = sum / 8;
  uint16_t rpm = map(v, 0, 1023, RPM_POT_MIN, RPM_POT_MAX);
  return (rpm / 50) * 50;                  // 50 rpm steps: stable reading on the ECU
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
  static const char *names[] = { "parado", "fixo", "potenciometro", "varredura" };
  Serial.print(F("modo="));   Serial.print(names[mode]);
  Serial.print(F(" rpm="));   Serial.print(rpmNow);
  Serial.print(F(" dente_us=")); Serial.print(rpmNow ? 1000000UL / rpmNow : 0);
  Serial.print(F(" invertido=")); Serial.println(inverted ? F("sim") : F("nao"));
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
  } else if (k == 'p') mode = MODE_POT;
  else if (k == 's') mode = MODE_SWEEP;
  else if (k == '0') mode = MODE_STOP;
  else if (k == 'i') inverted = !inverted;
  else if (k != '?') { Serial.println(F("comandos: r3000 | p | s | 0 | i | ?")); return; }
  printStatus();
}

void setup() {
  pinMode(PIN_CRANK, OUTPUT);
  pinMode(PIN_CAM, OUTPUT);
  pinMode(PIN_LED, OUTPUT);
  digitalWrite(PIN_CRANK, LOW);
  digitalWrite(PIN_CAM, LOW);
  Serial.begin(115200);
  Serial.println(F("Simulador 60-2 para FT300 - comandos: r3000 | p | s | 0 | i | ?"));
  printStatus();
}

void loop() {
  while (Serial.available()) {
    char ch = Serial.read();
    if (ch == '\n' || ch == '\r') { handleCommand(cmd); cmd = ""; }
    else if (cmd.length() < 16) cmd += ch;
  }

  uint16_t target = 0;
  switch (mode) {
    case MODE_FIXED: target = fixedRpm;   break;
    case MODE_POT:   target = potRpm();   break;
    case MODE_SWEEP: target = sweepRpm(); break;
    default:         target = 0;          break;
  }
  setRpm(target);

  static uint32_t lastPrint = 0;
  if (millis() - lastPrint > 1000) {      // status once per second
    lastPrint = millis();
    printStatus();
  }
  delay(5);
}
