# Dispenser stand

A 3D-printable stand for the three concentrate bottles and their pumps. It has deep wells in a spill tray, a swappable mounting plate for each pump, hose clips with zip-tie slots, and a spout arm over the cup.

**Not yet printed or load tested.** Have someone qualified check the design before you use it.

**Measure before printing.** These sizes are guesses:

| What | Assumed | Change it in |
|---|---|---|
| Bottle (250 ml lab bottle) | 70 mm across, 143 mm high | `source/base.part` (`bottle_d`), `source/bottle.part` |
| Pump | 27 mm motor, flange holes about 50 mm apart | `source/pump_plate.part` (`motor_d`, `hole_gap`) |
| Hose | 4 mm outside diameter | `source/panel.part` (`hose_od`) |

The STL, 3MF and STEP files are exported from these guesses, so they need exporting again after a size changes.

## Files

| Folder | Contents |
|---|---|
| `source/` | The design itself, in Partdown, the text CAD language of Claude's 3D Builds. `main.asm` puts the parts together. |
| `print/` | Three 3MF plates for a 256 x 256 mm bed, with walls and infill set |
| `stl/` | One file per printed part, laid flat. Print `pump_plate.stl` three times and each of the others once. |
| `step/` | The whole assembly, for other CAD programs. It includes stand-ins for the pumps, bottles and screws. |

The pumps, bottles and screws in `source/` are stand-ins for bought parts.

## Printing and hardware

- PETG, about 512 g in all. The parts need no supports.
- The largest part is 238 mm wide.
- M3 screws and nuts, and 2.5 mm zip ties.
