/*
  Dosis pump controller for an ESP32 (ESP32-DevKitC V4).

  Runs three 12 V pumps, never more than one at a time. A run is started from
  the iPhone app over Bluetooth, or with the dispense button for one pump.
  Wiring and messages: docs/pump-control.md.

  Build with the "esp32 by Espressif Systems" board package, version 4.0.0 or
  later (earlier versions have a different Bluetooth library). No other
  libraries are needed. Board: "ESP32 Dev Module".
*/

#include <BLE.h>
#include <Preferences.h>
#include <esp_timer.h>

#include "pump_controller.h"

// true for our own controller board, where GPIO 34 is high while the pumps have
// 12 V. Set to false for the ready-made MOSFET board, which leaves it unconnected.
const bool SENSES_STOP_BUTTON = true;

// Magnesium, calcium, bicarbonate. These pins stay quiet while the ESP32 boots.
const uint8_t PUMP_PINS[PUMP_COUNT] = {25, 26, 27};
// Each button connects its pin to GND when pressed.
const uint8_t BUTTON_PINS[PUMP_COUNT] = {21, 19, 18};
const uint8_t POWER_PIN = 34;

const char *SERVICE_UUID = "7d9a0001-5c3b-4e0e-9a55-d05150000001";
const char *COMMAND_UUID = "7d9a0002-5c3b-4e0e-9a55-d05150000001";
const char *STATUS_UUID = "7d9a0003-5c3b-4e0e-9a55-d05150000001";
const char *BUTTONS_UUID = "7d9a0004-5c3b-4e0e-9a55-d05150000001";
const uint32_t STATUS_INTERVAL_MS = 200;

// Bluetooth callbacks run in another task, so they only queue events for loop().
struct Event {
  bool linkLost;
  uint8_t size;
  uint8_t data[16];
};

PumpController controller;
// A button held down at power-on must be released before it counts.
Debounced buttons[PUMP_COUNT] = {Debounced(true), Debounced(true), Debounced(true)};
Debounced power(false);
Preferences storage;
PumpTimes storedTimes;
QueueHandle_t events;
BLECharacteristic statusChr;
BLECharacteristic buttonsChr;
uint32_t lastStatusAt = 0;

uint8_t runningPump = PumpController::NO_PUMP;
esp_timer_handle_t cutoff;
portMUX_TYPE pumpLock = portMUX_INITIALIZER_UNLOCKED;
int64_t cutoffAt = 0;  // microseconds, guarded by pumpLock

void allPumpsOff() {
  for (uint8_t pin : PUMP_PINS) digitalWrite(pin, LOW);
}

// Turns the pump off on time even if loop() is held up. The time check keeps a
// late call for one pump from switching off the next.
void onCutoff(void *) {
  portENTER_CRITICAL(&pumpLock);
  if (esp_timer_get_time() >= cutoffAt) allPumpsOff();
  portEXIT_CRITICAL(&pumpLock);
}

void applyPumpState() {
  uint8_t wanted = controller.activePump();
  if (wanted == runningPump) return;

  esp_timer_stop(cutoff);
  allPumpsOff();
  runningPump = PumpController::NO_PUMP;
  if (wanted == PumpController::NO_PUMP) return;

  int64_t duration = (int64_t)controller.activeDuration() * 1000;
  portENTER_CRITICAL(&pumpLock);
  cutoffAt = esp_timer_get_time() + duration;
  portEXIT_CRITICAL(&pumpLock);
  // No timer, no pump.
  if (esp_timer_start_once(cutoff, duration) != ESP_OK) {
    controller.abort(millis());
    return;
  }
  digitalWrite(PUMP_PINS[wanted], HIGH);
  runningPump = wanted;
}

void publishStatus() {
  uint8_t status[PumpController::STATUS_SIZE];
  controller.encodeStatus(status);
  statusChr.setValue(status, sizeof(status));
  statusChr.notify();
  lastStatusAt = millis();
}

void publishButtonTimes() {
  uint8_t times[PumpTimes::SIZE];
  controller.buttonTimes().encode(times);
  buttonsChr.setValue(times, sizeof(times));
  buttonsChr.notify();
}

void loadButtonTimes() {
  uint8_t saved[PumpTimes::SIZE];
  if (storage.getBytes("buttons", saved, sizeof(saved)) == sizeof(saved)) {
    PumpTimes times;
    times.decode(saved);
    controller.restoreButtonTimes(times);
  }
  storedTimes = controller.buttonTimes();
}

void saveButtonTimes() {
  if (controller.buttonTimes() == storedTimes) return;
  uint8_t times[PumpTimes::SIZE];
  controller.buttonTimes().encode(times);
  if (storage.putBytes("buttons", times, sizeof(times)) != sizeof(times)) {
    Serial.println("Could not save the button doses. They are lost at power-off.");
  }
  storedTimes = controller.buttonTimes();
  publishButtonTimes();
}

void onCommand(BLECharacteristic &chr, const BLEConnInfo &) {
  size_t size = 0;
  const uint8_t *data = chr.getValue(&size);
  Event event = {};
  if (size == 0 || size > sizeof(event.data)) return;
  event.size = size;
  memcpy(event.data, data, size);
  xQueueSend(events, &event, 0);
}

void onDisconnect(BLEServer &, const BLEConnInfo &, uint8_t) {
  Event event = {};
  event.linkLost = true;
  xQueueSend(events, &event, 0);
}

void halt(const char *what) {
  Serial.printf("Could not start: %s\n", what);
  while (true) delay(1000);
}

void setup() {
  for (uint8_t pin : PUMP_PINS) {
    digitalWrite(pin, LOW);
    pinMode(pin, OUTPUT);
  }
  for (uint8_t pin : BUTTON_PINS) pinMode(pin, INPUT_PULLUP);
  pinMode(POWER_PIN, INPUT);
  Serial.begin(115200);

  if (!storage.begin("dosis")) Serial.println("Could not open the saved button doses.");
  loadButtonTimes();
  if (SENSES_STOP_BUTTON) controller.setPowered(false, millis());

  events = xQueueCreate(16, sizeof(Event));
  if (!events) halt("event queue");
  esp_timer_create_args_t timer = {};
  timer.callback = onCutoff;
  timer.name = "pump cutoff";
  if (esp_timer_create(&timer, &cutoff) != ESP_OK) halt("cutoff timer");

  if (!BLE.begin("Dosis")) halt("Bluetooth");
  BLEServer server = BLE.createServer();
  server.onDisconnect(onDisconnect);
  server.advertiseOnDisconnect(true);
  BLEService service = server.createService(BLEUUID(SERVICE_UUID));
  BLECharacteristic command =
    service.createCharacteristic(BLEUUID(COMMAND_UUID), BLEProperty::Write, BLEPermission::WriteOpen);
  statusChr = service.createCharacteristic(
    BLEUUID(STATUS_UUID), BLEProperty::Read | BLEProperty::Notify, BLEPermission::ReadOpen);
  buttonsChr = service.createCharacteristic(
    BLEUUID(BUTTONS_UUID), BLEProperty::Read | BLEProperty::Notify, BLEPermission::ReadOpen);
  if (!command || !statusChr || !buttonsChr) halt("Bluetooth service");
  command.onWrite(onCommand);
  publishStatus();
  publishButtonTimes();
  if (!server.start()) halt("Bluetooth server");

  BLEAdvertising advertising = BLE.getAdvertising();
  advertising.addServiceUUID(BLEUUID(SERVICE_UUID));
  if (!advertising.start()) halt("Bluetooth advertising");
  Serial.println("Dosis is ready.");
}

void loop() {
  bool changed = false;
  Event event;
  // Waits up to 5 ms for a message, then checks the buttons and the running pump.
  if (xQueueReceive(events, &event, pdMS_TO_TICKS(5)) == pdTRUE) {
    changed = event.linkLost ? controller.linkLost(millis())
                             : controller.handleCommand(event.data, event.size, millis());
  }
  uint32_t now = millis();
  if (SENSES_STOP_BUTTON && power.update(digitalRead(POWER_PIN) == HIGH, now)) {
    changed |= controller.setPowered(power.value(), now);
  }
  for (uint8_t i = 0; i < PUMP_COUNT; i++) {
    if (buttons[i].update(digitalRead(BUTTON_PINS[i]) == LOW, now) && buttons[i].value()) {
      changed |= controller.buttonPressed(i, now);
    }
  }
  changed |= controller.tick(now);
  applyPumpState();

  bool running = controller.activePump() != PumpController::NO_PUMP;
  if (changed || (running && millis() - lastStatusAt >= STATUS_INTERVAL_MS)) publishStatus();
  // Writing to flash can hold up the program, so it waits until the pumps are off.
  if (!running) saveButtonTimes();
}
