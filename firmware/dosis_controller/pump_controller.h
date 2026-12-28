// Decides which pump may run and for how long.
// Plain C++ with no Arduino code, so it can be tested on a computer.
// The message layout is described in docs/pump-control.md.
#pragma once

#include <stddef.h>
#include <stdint.h>

constexpr uint8_t PUMP_COUNT = 3;

// Run time for each pump, in milliseconds. 0 leaves the pump out.
struct PumpTimes {
  uint16_t ms[PUMP_COUNT] = {};

  bool valid() const {
    for (uint16_t t : ms) {
      if (t != 0 && (t < 50 || t > 60000)) return false;
    }
    return true;
  }

  bool operator==(const PumpTimes &other) const {
    for (uint8_t i = 0; i < PUMP_COUNT; i++) {
      if (ms[i] != other.ms[i]) return false;
    }
    return true;
  }

  static constexpr size_t SIZE = 2 * PUMP_COUNT;

  void decode(const uint8_t *in) {
    for (uint8_t i = 0; i < PUMP_COUNT; i++) ms[i] = in[2 * i] | (in[2 * i + 1] << 8);
  }

  void encode(uint8_t *out) const {
    for (uint8_t i = 0; i < PUMP_COUNT; i++) {
      out[2 * i] = ms[i] & 0xFF;
      out[2 * i + 1] = ms[i] >> 8;
    }
  }
};

// Ignores contact bounce and electrical noise shorter than HOLD_MS.
class Debounced {
public:
  static constexpr uint32_t HOLD_MS = 30;

  explicit Debounced(bool initial) : value_(initial), last_(initial) {}

  // Returns true when the settled value has just changed.
  bool update(bool raw, uint32_t now) {
    if (raw != last_) {
      last_ = raw;
      changedAt_ = now;
    }
    if (last_ == value_ || now - changedAt_ < HOLD_MS) return false;
    value_ = last_;
    return true;
  }

  bool value() const { return value_; }

private:
  bool value_;
  bool last_;
  uint32_t changedAt_ = 0;
};

class PumpController {
public:
  static constexpr uint8_t NO_PUMP = 0xFF;
  static constexpr uint16_t BUTTON_RUN_ID = 0;
  static constexpr uint32_t BUTTON_PAUSE_MS = 1000;
  static constexpr size_t STATUS_SIZE = 5 + 2 * PumpTimes::SIZE;

  enum class State : uint8_t {
    Idle = 0,       // nothing has run since power-on
    Running = 1,
    Completed = 2,  // every pump ran for its full time
    Stopped = 3,    // stopped from the app or with a dispense button
    LinkLost = 4,   // stopped because the phone disconnected
    Rejected = 5,   // the times were not valid, so nothing ran
    NoPower = 6,    // the stop button had cut the power to the pumps
  };

  // Returns true if the status or the button times changed.
  bool handleCommand(const uint8_t *data, size_t size, uint32_t now) {
    if (size == 1 && data[0] == STOP) return end(State::Stopped, now);

    if (size == 1 + PumpTimes::SIZE && data[0] == SET_BUTTONS) {
      PumpTimes times;
      times.decode(data + 1);
      if (!times.valid() || times == buttonTimes_) return false;
      buttonTimes_ = times;
      return true;
    }

    if (size == 3 + PumpTimes::SIZE && data[0] == RUN) {
      uint16_t id = data[1] | (data[2] << 8);
      // One run at a time. The status keeps describing the current run, so the
      // app sees that its new run ID was not taken.
      if (state_ == State::Running) return false;
      // A repeated message must never dose twice.
      if (id == BUTTON_RUN_ID || id == lastAppId_) return false;
      lastAppId_ = id;
      PumpTimes times;
      times.decode(data + 3);
      return start(id, times, now);
    }
    return false;
  }

  // A press gives that pump's stored dose. A second press stops it.
  bool buttonPressed(uint8_t pump, uint32_t now) {
    if (pump >= PUMP_COUNT) return false;
    if (state_ == State::Running) return pump == pump_ && end(State::Stopped, now);
    if (buttonTimes_.ms[pump] == 0 || !powered_) return false;
    // A press meant to stop a pump can land just after it has finished.
    if (state_ != State::Idle && now - endedAt_ < BUTTON_PAUSE_MS) return false;
    PumpTimes times;
    times.ms[pump] = buttonTimes_.ms[pump];
    return start(BUTTON_RUN_ID, times, now);
  }

  // The phone is only needed for runs it started.
  bool linkLost(uint32_t now) { return runId_ != BUTTON_RUN_ID && end(State::LinkLost, now); }

  // Call when a run cannot go on, such as when the cutoff timer fails.
  bool abort(uint32_t now) { return end(State::Stopped, now); }

  // The stop button cuts the pumps' power. Ending the run here keeps the pump
  // from starting again when the button is released.
  bool setPowered(bool powered, uint32_t now) {
    if (powered == powered_) return false;
    powered_ = powered;
    if (!powered) end(State::NoPower, now);
    return true;
  }

  // Call often. Returns true when a pump has just finished.
  bool tick(uint32_t now) {
    if (state_ != State::Running) return false;
    if (!measure(now)) return false;
    if (!startNextPump(pump_ + 1, now)) {
      state_ = State::Completed;
      endedAt_ = now;
    }
    return true;
  }

  uint8_t activePump() const { return state_ == State::Running ? pump_ : NO_PUMP; }
  uint32_t activeDuration() const { return state_ == State::Running ? times_.ms[pump_] : 0; }
  State state() const { return state_; }

  const PumpTimes &buttonTimes() const { return buttonTimes_; }
  void restoreButtonTimes(const PumpTimes &times) {
    if (times.valid()) buttonTimes_ = times;
  }

  void encodeStatus(uint8_t out[STATUS_SIZE]) const {
    out[0] = (uint8_t)state_;
    out[1] = pump_;
    out[2] = runId_ & 0xFF;
    out[3] = runId_ >> 8;
    out[4] = powered_ ? 1 : 0;
    elapsed_.encode(out + 5);
    times_.encode(out + 5 + PumpTimes::SIZE);
  }

private:
  static constexpr uint8_t STOP = 0;
  static constexpr uint8_t RUN = 1;
  static constexpr uint8_t SET_BUTTONS = 2;

  bool start(uint16_t id, const PumpTimes &times, uint32_t now) {
    runId_ = id;
    pump_ = NO_PUMP;
    times_ = times;
    elapsed_ = PumpTimes();
    if (!times.valid() || times == PumpTimes()) {
      state_ = State::Rejected;
    } else if (!powered_) {
      state_ = State::NoPower;
    } else {
      state_ = State::Running;
      startNextPump(0, now);
    }
    return true;
  }

  bool startNextPump(uint8_t first, uint32_t now) {
    for (uint8_t i = first; i < PUMP_COUNT; i++) {
      if (times_.ms[i] == 0) continue;
      pump_ = i;
      startedAt_ = now;
      return true;
    }
    return false;
  }

  // Updates the running pump's time. Returns true if it has run in full. The
  // hardware timer cuts the pump at its full time, even if this is called late.
  bool measure(uint32_t now) {
    uint32_t ran = now - startedAt_;
    bool full = ran >= times_.ms[pump_];
    elapsed_.ms[pump_] = full ? times_.ms[pump_] : ran;
    return full;
  }

  bool end(State result, uint32_t now) {
    if (state_ != State::Running) return false;
    bool full = measure(now);
    bool more = false;
    for (uint8_t i = pump_ + 1; i < PUMP_COUNT; i++) more |= times_.ms[i] != 0;
    state_ = full && !more ? State::Completed : result;
    endedAt_ = now;
    return true;
  }

  State state_ = State::Idle;
  uint8_t pump_ = NO_PUMP;
  uint16_t runId_ = 0;
  uint16_t lastAppId_ = 0;
  bool powered_ = true;
  uint32_t startedAt_ = 0;
  uint32_t endedAt_ = 0;
  PumpTimes times_;
  PumpTimes elapsed_;
  PumpTimes buttonTimes_;
};
