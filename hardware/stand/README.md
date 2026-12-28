# Dispenser stand

A 3D-printable stand for the three concentrate bottles and their pumps. It has deep wells in a spill tray, a swappable mounting plate for each pump, hose clips with zip-tie slots, a spout arm over the cup, and a lidded electronics box on the back, above the motors.

**Not yet printed or load tested.** Have someone qualified check the design before you use it.

**The pump** is the [12 V dosing pump from bitbyg.dk](https://bitbyg.dk/shop/12v-peristaltic-doserings-pumpe/): motor 27.6 x 37.9 mm, head 31.7 x 20.1 mm, and a short tube of its own, 2.5 x 4.7 mm (inside x outside). The hose runs are 2 x 4 mm silicone tube, which the clips are sized for. A metre of it holds about 3 ml, and the model needs about 2.1 m in all.

**Measure before printing.** These sizes are guesses:

| What | Assumed | Change it in |
|---|---|---|
| Bottle (250 ml lab bottle) | 70 mm across, 143 mm high | `source/base.part` (`bottle_d`), `source/bottle.part` |
| Pump mounting holes (**don't print `pump_plate.stl` yet**) | on the motor's centre line, 45 to 53 mm apart. The shop's photos show two holes in each ear, probably closer in and above that line | `source/pump_plate.part` (`motor_d`, `hole_gap`) |
| Controller board | 97 x 58 mm, holes 89 x 51 mm apart, tallest part 27 mm, from its design | `source/box.part` (`pcb_holes`) |
| ESP32, ready-made modules only | DevKitC V4, 55 x 28 mm, pin rows 25.4 mm apart | `source/esp32_tray.part` (`len`, `wid`, `row_gap`) |

The STL, 3MF and STEP files are exported from these guesses, so they need exporting again after a size changes.

## Files

| Folder | Contents |
|---|---|
| `source/` | The design itself, in Partdown, the text CAD language of Claude's 3D Builds. `main.asm` puts the parts together. |
| `print/` | 3MF plates for a 256 x 256 mm bed, with walls and infill set |
| `stl/` | One file per printed part, laid flat. Print `pump_plate.stl` three times and each of the others once. The last section says which files the ready-made modules need. |
| `step/` | The whole assembly, for other CAD programs. It includes stand-ins for the pumps, bottles, boards and screws. |

The pumps, bottles, boards and screws in `source/` are stand-ins for bought parts.

## Printing and hardware

- PETG, about 650 g in all. The parts need no supports.
- The largest part is 238 mm wide.
- M3 screws and nuts, and 2.5 mm zip ties.

## Bottle caps

Each cap needs a hole for the 4 mm hose and a small second hole that lets air in. Make sure the hose end stays at the bottom of the bottle, because silicone hose curls up. Neither is part of the printed design.

## Electronics box

**Bolt the box to the back panel before you put the board in.** One of its four screws ends up under the board.

`box.stl` is for the single pump controller board (ESP32, MOSFETs and 12 V input on one circuit board). The board has not been built, so its outline and heights come from its design.

- The board screws onto four posts with four M3 x 8 screws. USB and the 12 V plug sit at the side opening.
- Tape the 5 V module (LM2596, size not confirmed) to the floor, on the far side from the plugs.
- Four 12.2 mm holes on top take the buttons: stop, and one dispense button for each pump, numbered 1, 2 and 3 on the box. The same numbers are above the pumps and under the bottles, and each bottle place has a shallow bed, 36 x 12 mm, for a stick-on label with the mineral in it now. Check that yours fit. The model allows 28 mm behind the panel for each, the depth the shop gives for its 12 mm buttons.
- The dispense buttons plug into a 4-pin header on the board. `box_modules.stl` has no holes for them.
- Pump and button wires leave through the openings underneath, so drips can't run in.
- The lid takes four M3 x 8 screws. The box bolts to the back panel with four M3 x 10 screws and nuts.

### With ready-made modules instead

To use an ESP32-DevKitC V4 or Arduino Uno with the [4-channel MOSFET board](https://www.electrokit.com/en/mosfet-drivkort-4-kan-50v-10a), print `box_modules.stl` in place of `box.stl`, plus `driver_plate.stl`. Its source is `source/box_modules.part`, and the 3MF plates and STEP file don't include it.

- The MOSFET board screws onto the driver plate, which you tape inside the box. Its holes are 27 x 25 mm apart.
- The ESP32 rides on `esp32_holder.stl`, which screws onto four posts. Zip-tie the board at each end, with USB at the side opening. The Uno screws straight onto the same posts.
- The 12 V lead goes in through the round hole underneath.
