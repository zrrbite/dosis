// Run: c++ -std=c++17 -Wall -Wextra -o /tmp/pump_test firmware/test/pump_controller_test.cpp && /tmp/pump_test
#include "../dosis_controller/pump_controller.h"

#include <cstdio>
#include <cstdlib>

using State = PumpController::State;
constexpr uint8_t OFF = PumpController::NO_PUMP;

#define CHECK(condition)                                         \
  do {                                                           \
    if (!(condition)) {                                          \
      std::printf("FAILED line %d: %s\n", __LINE__, #condition); \
      std::exit(1);                                              \
    }                                                            \
  } while (0)

static bool run(PumpController &c, uint16_t id, uint16_t a, uint16_t b, uint16_t d, uint32_t now) {
  const uint8_t m[9] = {1, (uint8_t)id, (uint8_t)(id >> 8), (uint8_t)a, (uint8_t)(a >> 8),
                        (uint8_t)b, (uint8_t)(b >> 8), (uint8_t)d, (uint8_t)(d >> 8)};
  return c.handleCommand(m, 9, now);
}

static bool setButtons(PumpController &c, uint16_t a, uint16_t b, uint16_t d) {
  const uint8_t m[7] = {2, (uint8_t)a, (uint8_t)(a >> 8), (uint8_t)b, (uint8_t)(b >> 8), (uint8_t)d, (uint8_t)(d >> 8)};
  return c.handleCommand(m, 7, 0);
}

static bool stop(PumpController &c, uint32_t now) {
  const uint8_t m = 0;
  return c.handleCommand(&m, 1, now);
}

static uint16_t elapsed(const PumpController &c, int pump) {
  uint8_t s[PumpController::STATUS_SIZE];
  c.encodeStatus(s);
  return s[5 + 2 * pump] | (s[6 + 2 * pump] << 8);
}

static uint16_t runId(const PumpController &c) {
  uint8_t s[PumpController::STATUS_SIZE];
  c.encodeStatus(s);
  return s[2] | (s[3] << 8);
}

int main() {
  {  // Runs one pump for the requested time, then turns it off.
    PumpController c;
    CHECK(c.activePump() == OFF);
    CHECK(run(c, 700, 0, 5000, 0, 100));
    CHECK(c.activePump() == 1 && c.activeDuration() == 5000);
    CHECK(!c.tick(5099) && c.activePump() == 1);
    CHECK(c.tick(5100) && c.activePump() == OFF);
    CHECK(c.state() == State::Completed && elapsed(c, 1) == 5000);
  }
  {  // Runs the chosen pumps one after another and skips the others.
    PumpController c;
    CHECK(run(c, 1, 1000, 0, 2000, 0));
    CHECK(c.activePump() == 0);
    CHECK(c.tick(1003) && c.activePump() == 2 && c.activeDuration() == 2000);
    CHECK(!c.tick(3002) && c.activePump() == 2);
    CHECK(c.tick(3003) && c.activePump() == OFF && c.state() == State::Completed);
    CHECK(elapsed(c, 0) == 1000 && elapsed(c, 1) == 0 && elapsed(c, 2) == 2000);
  }
  {  // Stopping leaves out the pumps that have not run.
    PumpController c;
    run(c, 1, 1000, 1000, 1000, 0);
    c.tick(1000);
    CHECK(stop(c, 1400) && c.activePump() == OFF && c.state() == State::Stopped);
    CHECK(elapsed(c, 0) == 1000 && elapsed(c, 1) == 400 && elapsed(c, 2) == 0);
    CHECK(!c.tick(5000) && !stop(c, 5000));
  }
  {  // Stopping at the moment one pump ends still counts as stopped if more were due.
    PumpController c;
    run(c, 1, 1000, 1000, 0, 0);
    CHECK(stop(c, 1000) && c.state() == State::Stopped && c.activePump() == OFF);
  }
  {  // A second run cannot start during a run, and a repeated message does not dose twice.
    PumpController c;
    run(c, 9, 1000, 0, 0, 0);
    CHECK(!run(c, 10, 0, 0, 1000, 500) && c.activePump() == 0);
    c.tick(1000);
    CHECK(!run(c, 9, 1000, 0, 0, 2000) && c.activePump() == OFF);
    setButtons(c, 0, 500, 0);
    CHECK(c.buttonPressed(1, 3000) && c.tick(3500));
    CHECK(!run(c, 9, 1000, 0, 0, 4000) && c.activePump() == OFF);
    CHECK(run(c, 11, 1000, 0, 0, 5000));
  }
  {  // Losing the phone stops a run from the app.
    PumpController c;
    run(c, 2, 5000, 0, 0, 2000);
    CHECK(c.linkLost(2500) && c.activePump() == OFF && c.state() == State::LinkLost && elapsed(c, 0) == 500);
  }
  {  // A button gives its own stored dose, without a phone.
    PumpController c;
    CHECK(!c.buttonPressed(0, 0));
    CHECK(setButtons(c, 4000, 0, 3000));
    CHECK(c.buttonPressed(2, 100) && c.activePump() == 2 && runId(c) == 0);
    CHECK(!c.linkLost(200) && c.activePump() == 2);
    CHECK(c.tick(3100) && c.state() == State::Completed && elapsed(c, 2) == 3000);
    CHECK(!c.buttonPressed(2, 3130) && c.activePump() == OFF);  // meant as stop, just too late
    CHECK(c.buttonPressed(2, 4100) && c.activePump() == 2);
  }
  {  // The button of a mineral that is not in the drink does nothing.
    PumpController c;
    setButtons(c, 4000, 0, 3000);
    CHECK(!c.buttonPressed(1, 0) && c.activePump() == OFF && c.state() == State::Idle);
    CHECK(!c.buttonPressed(3, 0));
  }
  {  // During a run, only the running pump's button has an effect: it stops the run.
    PumpController c;
    setButtons(c, 4000, 4000, 4000);
    c.buttonPressed(0, 0);
    CHECK(!c.buttonPressed(1, 1000) && c.activePump() == 0);
    CHECK(c.buttonPressed(0, 1500) && c.activePump() == OFF && c.state() == State::Stopped);
    run(c, 5, 4000, 4000, 0, 2000);
    CHECK(c.buttonPressed(0, 2500) && c.activePump() == OFF && c.state() == State::Stopped);
  }
  {  // New button doses do not change a run in progress, and bad ones are ignored.
    PumpController c;
    setButtons(c, 4000, 0, 0);
    c.buttonPressed(0, 0);
    CHECK(setButtons(c, 100, 0, 0));
    CHECK(!c.tick(3999) && c.activePump() == 0);
    CHECK(!setButtons(c, 100, 0, 0));
    CHECK(!setButtons(c, 100, 60001, 0) && c.buttonTimes().ms[0] == 100 && c.buttonTimes().ms[1] == 0);
    PumpTimes bad;
    bad.ms[0] = 7;
    c.restoreButtonTimes(bad);
    CHECK(c.buttonTimes().ms[0] == 100);
  }
  {  // The stop button ends the run, blocks new ones, and releasing it starts nothing.
    PumpController c;
    setButtons(c, 4000, 0, 0);
    run(c, 1, 5000, 5000, 0, 0);
    CHECK(c.setPowered(false, 1000));
    CHECK(c.activePump() == OFF && c.state() == State::NoPower && elapsed(c, 0) == 1000);
    CHECK(!c.buttonPressed(0, 1100));
    CHECK(run(c, 2, 5000, 0, 0, 1200) && c.activePump() == OFF && c.state() == State::NoPower && elapsed(c, 0) == 0);
    CHECK(c.setPowered(true, 2000) && c.activePump() == OFF && !c.tick(9000));
    CHECK(c.buttonPressed(0, 9000) && c.activePump() == 0);
  }
  {  // Out-of-range times never start a pump.
    PumpController c;
    CHECK(run(c, 1, 0, 0, 0, 0) && c.state() == State::Rejected);
    CHECK(run(c, 2, 60001, 0, 0, 0) && c.state() == State::Rejected);
    CHECK(run(c, 3, 5000, 49, 0, 0) && c.state() == State::Rejected);
    CHECK(c.activePump() == OFF);
    CHECK(!run(c, 0, 5000, 0, 0, 0));
    CHECK(run(c, 4, 60000, 0, 0, 0) && c.state() == State::Running);
  }
  {  // Malformed messages are ignored.
    PumpController c;
    const uint8_t junk[9] = {7, 1, 0, 100, 0, 0, 0, 0, 0};
    const uint8_t cut[4] = {1, 1, 0, 100};
    CHECK(!c.handleCommand(junk, 9, 0) && !c.handleCommand(junk, 0, 0) && !c.handleCommand(cut, 4, 0));
    CHECK(c.state() == State::Idle);
  }
  {  // The clock wraps to zero after 49 days.
    PumpController c;
    run(c, 1, 5000, 0, 0, 0xFFFFFF00u);
    CHECK(!c.tick(100) && c.activePump() == 0);
    CHECK(c.tick(5000 - 256));
  }
  {  // Status bytes, as the app reads them.
    PumpController c;
    run(c, 0x1234, 1000, 0, 5000, 0);
    c.tick(1000);
    c.tick(1000 + 0x0102);
    uint8_t s[PumpController::STATUS_SIZE];
    c.encodeStatus(s);
    const uint8_t expected[] = {1, 2, 0x34, 0x12, 1, 0xE8, 3, 0, 0, 2, 1, 0xE8, 3, 0, 0, 0x88, 0x13};
    static_assert(sizeof(expected) == PumpController::STATUS_SIZE && sizeof(expected) <= 20,
                  "a status must fit in the smallest Bluetooth message");
    for (size_t i = 0; i < sizeof(expected); i++) CHECK(s[i] == expected[i]);
  }
  {  // Bounce and short noise do not count as a press. One hold is one press.
    Debounced b(false);
    CHECK(!b.update(true, 0) && !b.update(false, 5) && !b.update(true, 10) && !b.update(true, 39));
    CHECK(b.update(true, 40) && b.value());
    CHECK(!b.update(true, 5000));
    CHECK(!b.update(false, 6000) && b.update(false, 6030) && !b.value());
  }
  {  // A button held down at power-on is not a press.
    Debounced b(true);
    CHECK(!b.update(true, 0) && !b.update(true, 1000));
  }
  std::puts("All pump controller tests passed.");
}
