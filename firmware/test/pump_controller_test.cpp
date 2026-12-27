// Run: c++ -std=c++17 -Wall -Wextra -o /tmp/pump_test firmware/test/pump_controller_test.cpp && /tmp/pump_test
#include "../dosis_controller/pump_controller.h"

#include <cstdio>
#include <cstdlib>
#include <vector>

using State = PumpController::State;

#define CHECK(condition)                                         \
  do {                                                           \
    if (!(condition)) {                                          \
      std::printf("FAILED line %d: %s\n", __LINE__, #condition); \
      std::exit(1);                                              \
    }                                                            \
  } while (0)

static bool run(PumpController &c, uint8_t pump, uint16_t id, uint32_t ms, uint32_t now) {
  std::vector<uint8_t> m = {1, pump, (uint8_t)id, (uint8_t)(id >> 8),
                            (uint8_t)ms, (uint8_t)(ms >> 8), (uint8_t)(ms >> 16), (uint8_t)(ms >> 24)};
  return c.handleCommand(m.data(), m.size(), now);
}

static bool stop(PumpController &c, uint32_t now) {
  const uint8_t m = 0;
  return c.handleCommand(&m, 1, now);
}

static uint32_t elapsed(const PumpController &c) {
  uint8_t s[PumpController::STATUS_SIZE];
  c.encodeStatus(s);
  return s[4] | (s[5] << 8) | (s[6] << 16) | ((uint32_t)s[7] << 24);
}

int main() {
  {  // Runs one pump for the requested time, then turns it off.
    PumpController c;
    CHECK(c.activePump() == PumpController::NO_PUMP);
    CHECK(run(c, 1, 700, 5000, 100));
    CHECK(c.activePump() == 1);
    CHECK(!c.tick(5099));
    CHECK(c.activePump() == 1);
    CHECK(c.tick(5100));
    CHECK(c.activePump() == PumpController::NO_PUMP);
    CHECK(c.state() == State::Completed);
    CHECK(elapsed(c) == 5000);
  }
  {  // A second pump cannot start while one is running.
    PumpController c;
    run(c, 0, 1, 5000, 0);
    CHECK(!run(c, 2, 2, 5000, 1000));
    CHECK(c.activePump() == 0);
    CHECK(c.tick(5000));
    CHECK(run(c, 2, 3, 5000, 6000));
    CHECK(c.activePump() == 2);
  }
  {  // A repeated message does not dose twice.
    PumpController c;
    run(c, 0, 9, 1000, 0);
    c.tick(1000);
    CHECK(!run(c, 0, 9, 1000, 2000));
    CHECK(c.activePump() == PumpController::NO_PUMP);
  }
  {  // Stop and a lost connection both turn the pump off and report the time run.
    PumpController c;
    run(c, 0, 1, 5000, 0);
    CHECK(stop(c, 1200));
    CHECK(c.activePump() == PumpController::NO_PUMP && c.state() == State::Stopped && elapsed(c) == 1200);
    CHECK(!stop(c, 1300));
    run(c, 0, 2, 5000, 2000);
    CHECK(c.linkLost(2500));
    CHECK(c.activePump() == PumpController::NO_PUMP && c.state() == State::LinkLost && elapsed(c) == 500);
  }
  {  // Out-of-range pumps and times never start a pump.
    PumpController c;
    CHECK(run(c, 3, 1, 5000, 0) && c.state() == State::Rejected);
    CHECK(run(c, 0, 2, 60001, 0) && c.state() == State::Rejected);
    CHECK(run(c, 0, 3, 0xFFFFFFFF, 0) && c.state() == State::Rejected);
    CHECK(run(c, 0, 4, 0, 0) && c.state() == State::Rejected);
    CHECK(c.activePump() == PumpController::NO_PUMP);
    CHECK(run(c, 0, 5, 60000, 0) && c.state() == State::Running);
  }
  {  // Malformed messages are ignored.
    PumpController c;
    const uint8_t junk[8] = {7, 0, 1, 0, 100, 0, 0, 0};
    CHECK(!c.handleCommand(junk, 8, 0));
    CHECK(!c.handleCommand(junk, 0, 0));
    const uint8_t cut[4] = {1, 0, 1, 0};
    CHECK(!c.handleCommand(cut, 4, 0));
    CHECK(c.state() == State::Idle);
  }
  {  // The clock wraps to zero after 49 days.
    PumpController c;
    run(c, 0, 1, 5000, 0xFFFFFF00u);
    CHECK(!c.tick(100));
    CHECK(c.activePump() == 0);
    CHECK(c.tick(5000 - 256));
  }
  {  // Status bytes, as the app reads them.
    PumpController c;
    run(c, 2, 0x1234, 5000, 0);
    c.tick(0x0102);
    uint8_t s[8];
    c.encodeStatus(s);
    const uint8_t expected[8] = {1, 2, 0x34, 0x12, 0x02, 0x01, 0, 0};
    for (int i = 0; i < 8; i++) CHECK(s[i] == expected[i]);
  }
  std::puts("All pump controller tests passed.");
}
