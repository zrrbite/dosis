# Controlling the pumps from an iPhone

The app sets a dose in ml for each mineral and runs one pump at a time. Recipes that run all three in order come later and build on this.

```
iPhone app  --Bluetooth LE-->  ESP32  --3.3 V signals-->  MOSFET board  --12 V-->  one pump
```

**Status:** the controller logic and app logic pass their tests, and the controller program compiles. Nothing has run on a real ESP32, pump or iPhone yet.

## Who does what

- **The app** knows about minerals, ml and calibration. It turns a dose into a run time: `ms = ml / (ml per second) × 1000`.
- **The controller** knows only "run pump 2 for 5200 ms" and "stop". It keeps the time itself, so a slow Bluetooth connection does not change the dose.

Calibration is stored on the phone. Deleting the app means calibrating again.

## Safety

- Only one pump can run. A start message is ignored while another pump is running.
- A run is at most 60 seconds, checked by the controller. The app also limits a dose to 0.5–20 ml.
- A separate hardware timer switches the pump off on time, even if the rest of the program hangs.
- Losing the phone stops the pump. After reconnecting, the app shows how much went in and offers the rest.
- A repeated start message is ignored, so it cannot dose twice.
- The pumps stay off while the ESP32 starts.

**The physical stop button is not seen by the ESP32.** It cuts the 12 V supply, but the controller keeps counting, so the app may show a full dose that was not given. Releasing the button during a run also restarts the pump. After using it, press Stop in the app before releasing it.

Anyone in Bluetooth range can connect while your phone is not connected. The limits above still apply. Pairing can be added if that matters.

## Set it up

1. Wire it as in [the ESP32 drawing](../hardware/wiring/pump-wiring-esp32.png): GPIO 25 is magnesium, 26 calcium and 27 bicarbonate.
2. In the Arduino IDE, install the board package "esp32 by Espressif Systems", version 4.0.0 or later. Earlier versions have a different Bluetooth library.
3. Open `firmware/dosis_controller`, choose "ESP32 Dev Module" and upload. The Serial Monitor at 115200 baud should say "Dosis is ready."
4. Open `ios/Dosis.xcodeproj` in Xcode 16 or later. Under Signing & Capabilities, choose your team, then run it on your iPhone (iOS 17 or later).
5. Calibrate each pump in the app, with a cup on a scale. Use water first.

With a free Apple account the app stops opening after [7 days](https://developer.apple.com/support/compare-memberships) and has to be installed again from Xcode.

To try the app without hardware, run it in the iOS Simulator. It uses simulated pumps there.

## Calibration

The app runs the pump five times for 5 seconds into one cup, and you enter the total weight:

```
ml per second = total grams / 1.01 / (runs × 5)
```

1.01 g/ml is an estimate for a ×100 concentrate. With plain water the result is about 1% off. Short runs are used because starting and stopping matter most in small doses. Recalibrate after changing a tube.

## Bluetooth messages

The controller advertises as "Dosis". Numbers are little-endian.

| | UUID |
|---|---|
| Service | `7D9A0001-5C3B-4E0E-9A55-D05150000001` |
| Command (write with response) | `7D9A0002-5C3B-4E0E-9A55-D05150000001` |
| Status (read, notify) | `7D9A0003-5C3B-4E0E-9A55-D05150000001` |

**Run**, 8 bytes: `1`, pump (0–2), run ID (2 bytes), milliseconds (4 bytes, 50–60000).

**Stop**, 1 byte: `0`.

**Status**, 8 bytes: state, pump, run ID (2 bytes), milliseconds run so far (4 bytes). It is sent on every change and every 200 ms during a run.

| State | Meaning |
|---|---|
| 0 | Nothing has run since power-on |
| 1 | Running |
| 2 | Finished |
| 3 | Stopped by the app |
| 4 | Stopped because the phone disconnected |
| 5 | Refused: pump or time out of range |

The app picks a new run ID each time. If no status with that ID arrives within 2 seconds, it sends Stop and asks you to check the water.

## Tests

```
c++ -std=c++17 -Wall -Wextra -o /tmp/pump_test firmware/test/pump_controller_test.cpp && /tmp/pump_test
swift test --package-path ios
```
