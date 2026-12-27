/*
  Dosis pump controller for an ESP32 (ESP32-DevKitC V4).

  Runs one of three 12 V pumps at a time, when the iPhone app asks over
  Bluetooth. Wiring and messages: docs/pump-control.md.

  Build with the "esp32 by Espressif Systems" board package, version 4.0.0 or
  later (earlier versions have a different Bluetooth library). No other
  libraries are needed. Board: "ESP32 Dev Module".
*/

#include <BLE.h>
#include <esp_timer.h>

#include "pump_controller.h"

// Magnesium, calcium, bicarbonate. These pins stay quiet while the ESP32 boots.
const uint8_t PUMP_PINS[PumpController::PUMP_COUNT] = {25, 26, 27};

const char *SERVICE_UUID = "7d9a0001-5c3b-4e0e-9a55-d05150000001";
const char *COMMAND_UUID = "7d9a0002-5c3b-4e0e-9a55-d05150000001";
const char *STATUS_UUID = "7d9a0003-5c3b-4e0e-9a55-d05150000001";
const uint32_t STATUS_INTERVAL_MS = 200;

// Bluetooth callbacks run in another task, so they only queue events for loop().
struct Event {
  bool linkLost;
  uint8_t size;
  uint8_t data[8];
};

PumpController controller;
QueueHandle_t events;
esp_timer_handle_t cutoff;
BLECharacteristic statusChr;
uint8_t runningPump = PumpController::NO_PUMP;
uint32_t lastStatusAt = 0;

void allPumpsOff() {
  for (uint8_t pin : PUMP_PINS) digitalWrite(pin, LOW);
}

// Turns the pump off on time even if loop() is held up.
void onCutoff(void *) {
  allPumpsOff();
}

void applyPumpState() {
  uint8_t wanted = controller.activePump();
  if (wanted == runningPump) return;

  esp_timer_stop(cutoff);
  allPumpsOff();
  runningPump = PumpController::NO_PUMP;
  if (wanted == PumpController::NO_PUMP) return;

  // No timer, no pump.
  if (esp_timer_start_once(cutoff, (uint64_t)controller.duration() * 1000) != ESP_OK) {
    controller.linkLost(millis());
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
  Serial.begin(115200);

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
  if (!command || !statusChr) halt("Bluetooth service");
  command.onWrite(onCommand);
  publishStatus();
  if (!server.start()) halt("Bluetooth server");

  BLEAdvertising advertising = BLE.getAdvertising();
  advertising.addServiceUUID(BLEUUID(SERVICE_UUID));
  if (!advertising.start()) halt("Bluetooth advertising");
  Serial.println("Dosis is ready.");
}

void loop() {
  bool changed = false;
  Event event;
  // Waits up to 5 ms for a message, then checks the running pump.
  if (xQueueReceive(events, &event, pdMS_TO_TICKS(5)) == pdTRUE) {
    changed = event.linkLost ? controller.linkLost(millis())
                             : controller.handleCommand(event.data, event.size, millis());
  }
  changed |= controller.tick(millis());
  applyPumpState();

  bool running = controller.activePump() != PumpController::NO_PUMP;
  if (changed || (running && millis() - lastStatusAt >= STATUS_INTERVAL_MS)) publishStatus();
}
