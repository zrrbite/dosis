# Dispenser stand

A 3D-printable stand for the three concentrate bottles and their pumps. It has deep wells in a spill tray, a swappable mounting plate for each pump, hose clips with zip-tie slots, a spout arm over the cup, and a lidded electronics box on the back, above the motors.

**Not yet printed or load tested.** Have someone qualified check the design before you use it.

**Measure before printing.** These sizes are guesses:

| What | Assumed | Change it in |
|---|---|---|
| Bottle (250 ml lab bottle) | 70 mm across, 143 mm high | `source/base.part` (`bottle_d`), `source/bottle.part` |
| Pump | 27 mm motor, flange holes about 50 mm apart | `source/pump_plate.part` (`motor_d`, `hole_gap`) |
| Hose | 4 mm outside diameter | `source/panel.part` (`hose_od`) |
| Driver board holes | 41 x 25 mm apart (the shop's figures don't add up) | `source/mosfet_carrier.part` (`gap_x`, `gap_y`) |
| Controller | Arduino Uno (your model may differ) | `source/box.part` |

The STL, 3MF and STEP files are exported from these guesses, so they need exporting again after a size changes.

## Files

| Folder | Contents |
|---|---|
| `source/` | The design itself, in Partdown, the text CAD language of Claude's 3D Builds. `main.asm` puts the parts together. |
| `print/` | 3MF plates for a 256 x 256 mm bed, with walls and infill set |
| `stl/` | One file per printed part, laid flat. Print `pump_plate.stl` three times and each of the others once. `driver_plate.stl` holds the driver board. |
| `step/` | The whole assembly, for other CAD programs. It includes stand-ins for the pumps, bottles, boards and screws. |

The pumps, bottles, boards and screws in `source/` are stand-ins for bought parts.

## Printing and hardware

- PETG, about 650 g in all. The parts need no supports.
- The largest part is 238 mm wide.
- M3 screws and nuts, and 2.5 mm zip ties.

## Electronics box

- The Arduino screws onto four posts, with its USB and power plug at the side opening.
- The [4-channel MOSFET board](https://www.electrokit.com/en/mosfet-drivkort-4-kan-50v-10a) screws onto the driver plate, which you tape inside the box.
- A 12 mm hole on top takes the stop button. Check that yours fits and is no deeper than the box.
- Motor wires and the 12 V lead go in from underneath, so drips can't run in.
- The lid takes four M3 x 8 screws. The box bolts to the back panel with four M3 x 10 screws and nuts.
