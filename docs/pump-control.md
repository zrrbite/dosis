# Controlling the pumps

The app holds a list of drinks, such as Coffee and Beer. Each drink says which minerals go in, how many ml of each, and how much water that is for. You enter how much water you have, and the doses scale. You can dispense in two ways:

- **From the phone:** Dispense runs the drink's pumps one after another, from pump 1 to pump 3. "Dispense only this" runs one of them.
- **From the board:** each pump has a button that gives its dose from the drink last chosen on the phone. The phone doesn't have to be there.

```
iPhone app  --Bluetooth LE-->  ESP32  --3.3 V signals-->  MOSFETs  --12 V-->  one pump at a time
                                 ^
                     three dispense buttons
```

**Status:** the controller logic and app logic pass their tests, and the controller program compiles. Nothing has run on a real ESP32, pump or iPhone yet.

## Who does what

- **The app** knows about bottles, drinks, ml and calibration. It turns a dose into a run time: `ms = ml / (ml per second) × 1000`.
- **The controller** knows only run times. It keeps the time itself, so a slow Bluetooth connection does not change the dose. It also stores the run time for each button, and remembers it without power.

Bottles, drinks and calibration are stored on the phone. Deleting the app loses them, but the buttons keep working until a pump has been calibrated again.

## Bottles

There are three pumps, but any number of bottles. The app starts with magnesium in pump 1, calcium in pump 2 and bicarbonate in pump 3. To change one, tap the pump's number in the app. A bottle has a name, a mineral (from the list, or your own) and optionally a strength.

The app guides you through a change:

1. **Rinse** the tube with clean water, because leftovers can react. Calcium forms solids with sulfate and with bicarbonate.
2. **Swap** the bottle and confirm that it is in place.
3. **Prime** the tube with the new solution.

- **Drinks ask for bottles, not pumps.** If a drink needs a bottle that is not in a pump, it can't be dispensed until you load the bottle or leave it out of the drink. The new bottle is never given in its place. A drink works again when its bottle is back, in any pump.
- **Buttons** change with the bottle. The new bottle's button does nothing until a drink uses it. If the phone is not connected during the swap, the buttons still have the old doses until it connects, and the app warns you not to press them.
- **Calibration** belongs to the pump and its tube, so it is kept. Calibrate again if you change the tube too.
- Changing a bottle's strength does not change the ml in your drinks.

## Water amount

A drink's doses belong to an amount of water, 1 L unless you change it. With 5 ml per 1 L, entering 0.5 L gives 2.5 ml:

```
dose = recipe ml × your water / the recipe's water
```

The app remembers the water amount for each drink, and the Dispense button shows it.

One run gives 0.5–20 ml of each mineral and lasts at most 60 seconds per pump. The app splits a bigger dose into equal parts, up to 10, and starts each run when the one before has ended. Stop ends the whole dose. If a run ended while the app was in the background, the app waits for you instead of starting the next one.

If the dose is too small for one run or too big for 10, the app does not dispense, and shows the least or most water that works. It never changes the dose to fit, because the water would come out at the wrong strength.

## Bottle strength

The strength can be entered in three ways, and uses the molar mass of the compound, crystal water included:

- **Grams per litre** of finished solution.
- **What you mixed:** the grams of salt and the ml it became.
- **Times a level,** such as ×100 of water with 100 ppm as CaCO₃. For MgSO₄·7H₂O that is 24.6 g per litre. The level can also be of one ion, such as magnesium.

## Doses from ppm

"Set doses from ppm" works out the ml from the levels you want in the water, for any drink. It is filled in like [Brewer's Friend's calculator](https://www.brewersfriend.com/water-chemistry/):

1. How much water you have, and how much of it is distilled or RO water.
2. The levels in your tap water, and the target levels. A target can be left empty. Some of Brewer's Friend's target profiles can be filled in from a list.
The app uses the bottles that are in the pumps. Each needs a mineral from the list and a strength.

One gram of salt in one litre of water adds:

| Salt | Adds, in ppm |
|---|---|
| MgSO₄·7H₂O | Mg 98.6, SO₄ 389.7 |
| CaCl₂·2H₂O | Ca 272.6, Cl 482.3 |
| NaHCO₃ | Na 273.7, HCO₃ 726.3 |
| NaCl | Na 393.4, Cl 606.6 |
| MgCl₂·6H₂O | Mg 119.6, Cl 348.8 |
| KHCO₃ | HCO₃ 609.5, and potassium, which is not counted |
| CaSO₄·2H₂O, gypsum | Ca 232.8, SO₄ 557.9 |

```
grams per litre of water = (target − start) / ppm per gram
ml to dose               = grams per litre × litres of water / bottle strength × 1000
```

With several minerals, the app finds the doses with the smallest differences from the target, as a sum of squares.

The app also counts the water in the doses themselves, which matters with weak bottles.

- **Each mineral adds two things at once,** so not every target can be met. The app shows the level every ion ends at. By default no level goes over its target. You can allow that, which often gets closer overall.
- **Which three minerals?** If others would get clearly closer to the target than the loaded ones, the app names them.
- **You choose which bottles take part.** It starts with the ones the drink uses, so Coffee keeps calcium out until you turn it on.
- **Small batches** can need less than 0.5 ml, which the pumps can't measure. The app then shows how much water or how weak a bottle would work.
- **Nothing can be taken out.** If the tap water is already over a target, mix in distilled or RO water.
- **Gypsum is weighed in by hand,** because only about 2 g dissolves in a litre. Enter the grams you add and the doses make room for them, or let the app suggest an amount. The ppm count it as spread over all the water you entered.

The results match Brewer's Friend within 1.5 ppm for a 20 L test batch. Its sodium from baking soda is about 4% higher than the figure above, which is from the molar masses.

A 20 L batch needs stronger bottles than coffee does. For example, 75 ppm calcium in 20 L of distilled water takes 5.5 g of CaCl₂·2H₂O: 22 ml of a 250 g/L solution, but 374 ml of a 14.7 g/L one, which is more than the app dispenses. **Calibrate with plain water when a bottle is strong,** because the app turns grams into ml with 1.01 g/ml, and strong solutions are heavier.

## The dispense buttons

- A press gives the full dose of the bottle in that pump, for the water amount last entered in the app. The board can't know that you have a different amount this time.
- Pressing the running pump's button again stops it. The next press gives a full dose, not the rest.
- The button of a pump whose bottle is off in the drink, not calibrated, or given a dose that doesn't fit in one run does nothing.
- During a run, the other pumps' buttons do nothing.
- For one second after a run, a press does nothing. A press meant to stop the pump can land just too late, and would otherwise give a second dose.
- Changing the drink, a dose or the water amount in the app updates the buttons. If the phone is not connected, they update when it next connects.

## Safety

- Only one pump can run at a time. A start message is ignored during a run.
- Each pump runs for at most 60 seconds, checked by the controller. The app also limits a run to 0.5–20 ml of each mineral, and a dose to 10 runs.
- A separate hardware timer switches the pump off on time, even if the rest of the program hangs.
- Losing the phone stops a run that the phone started. After reconnecting, the app shows how much went in and offers the rest. A run started with a button carries on.
- A repeated start message is ignored, so it cannot dose twice.
- The pumps stay off while the ESP32 starts. A button held down at power-on does not count.
- **Stop button:** on our own controller board, the ESP32 notices when it cuts the 12 V. The run ends, nothing can start, and releasing the button does not restart a pump.

**With the ready-made MOSFET board** the ESP32 cannot see the stop button, so set `SENSES_STOP_BUTTON` to `false` in the program. The controller then keeps counting while the power is cut, and releasing the button during a run restarts the pump. Press Stop in the app before releasing it.

Anyone in Bluetooth range can connect while your phone is not connected. The limits above still apply. Pairing can be added if that matters.

## Pins

| | Pump 1 | Pump 2 | Pump 3 |
|---|---|---|---|
| Pump, on when high | GPIO 25 | GPIO 26 | GPIO 27 |
| Dispense button, to GND when pressed | GPIO 21 | GPIO 19 | GPIO 18 |

GPIO 34 is high while the pumps have 12 V.

## Set it up

1. Build [our controller board](../hardware/controller-board/README.md), or wire the ready-made MOSFET board as in [this drawing](../hardware/wiring/pump-wiring-esp32.png) and set `SENSES_STOP_BUTTON` to `false`. That drawing does not show the dispense buttons.
2. In the Arduino IDE, install the board package "esp32 by Espressif Systems", version 4.0.0 or later. Earlier versions have a different Bluetooth library.
3. Open `firmware/dosis_controller`, choose "ESP32 Dev Module" and upload. The Serial Monitor at 115200 baud should say "Dosis is ready."
4. Open `ios/Dosis.xcodeproj` in Xcode 16 or later. Under Signing & Capabilities, choose your team, then run it on your iPhone (iOS 17 or later).
5. Calibrate each pump in the app, with a cup on a scale. Use water first.

With a free Apple account the app stops opening after [7 days](https://developer.apple.com/support/compare-memberships) and has to be installed again from Xcode.

To try the app without hardware, run it in the iOS Simulator. It uses simulated pumps there.

## Priming the tubes

A primed tube is full of solution, with no air in it. Air takes the place of solution, so the dose comes out too small. Check for air before the first use, after changing or refilling a bottle, when Dosis has not been used for some days, and whenever you see a bubble. The app has this guide too, just above the Dispense button.

To prime a tube:

1. Put both ends of the tube in the bottle, so nothing is wasted.
2. Press "Prime tube" for that bottle in the app and run the pump until no bubbles are left. It stops by itself after 30 seconds, and you can run it again.
3. Wipe the tip and put it back over the glass.

## Calibration

Calibration is done by hand, with a kitchen scale that shows 0.1 g or better. The app starts with priming the tube. It then runs the pump five times for 5 seconds into one cup, and you enter the total weight:

```
ml per second = total grams / 1.01 / (runs × 5)
```

1.01 g/ml is an estimate for a ×100 concentrate. With plain water the result is about 1% off. Short runs are used because starting and stopping matter most in small doses. Recalibrate after changing a tube.

The pumps run faster on a higher voltage, so doses follow the supply too. Calibrate with the supply you will use, and again when you move from a bench supply to a 12 V adapter.

## Bluetooth messages

The controller advertises as "Dosis". Numbers are little-endian.

| | UUID |
|---|---|
| Service | `7D9A0001-5C3B-4E0E-9A55-D05150000001` |
| Command (write with response) | `7D9A0002-5C3B-4E0E-9A55-D05150000001` |
| Status (read, notify) | `7D9A0003-5C3B-4E0E-9A55-D05150000001` |
| Buttons (read, notify) | `7D9A0004-5C3B-4E0E-9A55-D05150000001` |

**Pump times** are 6 bytes: 2 bytes for each pump, in milliseconds. 0 leaves a pump out. Other values must be 50–60000.

| Command | Bytes |
|---|---|
| Stop | `0` |
| Run | `1`, run ID (2 bytes, not 0), pump times |
| Set the buttons | `2`, pump times |

**Buttons** holds the pump times stored for the buttons. It is sent when they change.

**Status** is sent on every change, and every 200 ms during a run:

| Bytes | Meaning |
|---|---|
| 0 | State |
| 1 | Pump that is running or ran last, 0–2, or 255 for none |
| 2–3 | Run ID. 0 means it was started with a button |
| 4 | 1 while the pumps have power |
| 5–10 | Pump times run so far |
| 11–16 | Pump times asked for |

| State | Meaning |
|---|---|
| 0 | Nothing has run since power-on |
| 1 | Running |
| 2 | Finished |
| 3 | Stopped from the app or with a dispense button |
| 4 | Stopped because the phone disconnected |
| 5 | Refused: a time was out of range |
| 6 | Stopped or refused because the pumps have no power |

The app picks a new run ID each time. If no status with that ID arrives within 2 seconds, it sends Stop and asks you to check the water.

## Tests

```
c++ -std=c++17 -Wall -Wextra -o /tmp/pump_test firmware/test/pump_controller_test.cpp && /tmp/pump_test
swift test --package-path ios
```
