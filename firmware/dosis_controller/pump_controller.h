// Decides which pump may run and for how long.
// Plain C++ with no Arduino code, so it can be tested on a computer.
// The message layout is described in docs/pump-control.md.
#pragma once

#include <stddef.h>
#include <stdint.h>

class PumpController {
public:
  static constexpr uint8_t PUMP_COUNT = 3;
  static constexpr uint8_t NO_PUMP = 0xFF;
  static constexpr uint32_t MIN_RUN_MS = 50;
  static constexpr uint32_t MAX_RUN_MS = 60000;
  static constexpr size_t STATUS_SIZE = 8;

  enum class State : uint8_t {
    Idle = 0,       // nothing has run since power-on
    Running = 1,
    Completed = 2,  // ran for the full time
    Stopped = 3,    // stopped by the app
    LinkLost = 4,   // stopped because the phone disconnected
    Rejected = 5,   // the command was not valid, so nothing ran
  };

  // Returns true if the status changed.
  bool handleCommand(const uint8_t *data, size_t size, uint32_t now) {
    if (size == 1 && data[0] == STOP) return end(State::Stopped, now);
    if (size != 8 || data[0] != RUN) return false;

    uint16_t id = data[2] | (data[3] << 8);
    uint32_t ms = (uint32_t)data[4] | ((uint32_t)data[5] << 8) | ((uint32_t)data[6] << 16) | ((uint32_t)data[7] << 24);

    // One pump at a time. The status keeps describing the current run, so the
    // app sees that its new run ID was not taken.
    if (state_ == State::Running) return false;
    // A repeated message must never dose twice.
    if (state_ != State::Idle && id == runId_) return false;

    pump_ = data[1];
    runId_ = id;
    elapsed_ = 0;
    if (pump_ >= PUMP_COUNT || ms < MIN_RUN_MS || ms > MAX_RUN_MS) {
      state_ = State::Rejected;
      return true;
    }
    duration_ = ms;
    startedAt_ = now;
    state_ = State::Running;
    return true;
  }

  bool linkLost(uint32_t now) { return end(State::LinkLost, now); }

  // Call often. Returns true when a run has just finished.
  bool tick(uint32_t now) {
    if (state_ != State::Running) return false;
    elapsed_ = now - startedAt_;
    if (elapsed_ < duration_) return false;
    return end(State::Completed, now);
  }

  uint8_t activePump() const { return state_ == State::Running ? pump_ : NO_PUMP; }
  uint32_t duration() const { return duration_; }
  State state() const { return state_; }

  void encodeStatus(uint8_t out[STATUS_SIZE]) const {
    out[0] = (uint8_t)state_;
    out[1] = pump_;
    out[2] = runId_ & 0xFF;
    out[3] = runId_ >> 8;
    for (int i = 0; i < 4; i++) out[4 + i] = (elapsed_ >> (8 * i)) & 0xFF;
  }

private:
  static constexpr uint8_t STOP = 0;
  static constexpr uint8_t RUN = 1;

  bool end(State result, uint32_t now) {
    if (state_ != State::Running) return false;
    elapsed_ = now - startedAt_;
    // The hardware timer cuts the pump at the full time, even if this runs late.
    if (elapsed_ >= duration_) {
      elapsed_ = duration_;
      result = State::Completed;
    }
    state_ = result;
    return true;
  }

  State state_ = State::Idle;
  uint8_t pump_ = NO_PUMP;
  uint16_t runId_ = 0;
  uint32_t duration_ = 0;
  uint32_t startedAt_ = 0;
  uint32_t elapsed_ = 0;
};
