# Dosis

Automatic mineral dosing for coffee water. Dosis will use peristaltic pumps, controlled from an iPhone app, to add mineral concentrates to a vessel of water.

*Dosis* is Danish for "dose".

**Status:** early design. There is an interactive app prototype, but no hardware or iPhone app yet.

## App prototype

[`prototype/index.html`](prototype/index.html) is a clickable version of the planned iPhone app. Open it in a browser; there is nothing to install or build.

The pumps are simulated, and the recipes and bottle levels are samples. It assumes the calcium salt is CaCl₂·2H₂O. Recipes you make are kept in that browser only.

## How it works

Each mineral has its own bottle of concentrate, typically mixed at 100 times (×100) the strength wanted in the finished water:

- Magnesium sulfate, MgSO₄·7H₂O
- Calcium chloride, CaCl₂ (which hydrate is still to be confirmed)
- Sodium bicarbonate, NaHCO₃

For each mineral *i*, with starting water volume *y*, target concentration *cᵢ* and bottle strength *Cᵢ* in the same units:

```
V   = y / (1 − Σ cⱼ/Cⱼ)     final volume, including the added concentrates
x_i = (c_i / C_i) · V       volume of concentrate to dose
```

With all three minerals at ×100, 1000 ml of water needs about 10.31 ml of each concentrate.

The concentrates stay apart until they reach the water, because calcium can form gypsum with sulfate and limescale with bicarbonate.

## Proposed design

These choices are proposals and may change:

- **Pumps:** three stepper-driven peristaltic pumps, one per mineral (Kamoer KFS-ST is the leading candidate)
- **Drivers:** TMC2209
- **Controller:** ESP32 with Bluetooth LE
- **App:** native iPhone app in SwiftUI

## Bill of materials

A full three-pump build comes to about 2,000 kr for the priced parts. **Order one pump and one driver first**, for about 850 kr with the shared parts, and check that the pump meets the ±3% goal before buying the other two.

Prices were checked on 26 December 2026, for delivery in Denmark. They include VAT, except that eBits does not say whether its prices do, and VAT has been added to Danbit's. Euro prices are converted at 7.46 kr.

| Part | First order | Full build | Unit price | Shop |
|---|---|---|---|---|
| Kamoer KFS-ST stepper pump, 1–65 ml/min | 1 | 3 | €70.69 (527 kr) | [Funduino](https://funduino.com/en/products/kamoer-kfs-st-peristaltic-pump-dosing-pump-with-stepper-motor-1-65ml-min) |
| TMC2209 V1.2 stepper driver | 1 | 3 | 50 kr | [Filament23D](https://filament23d.dk/da-Da/tmc2209-v1-2-driver-tmc2209-v1-2-driver) |
| ESP32-DevKitC V4 board, with Bluetooth | 1 | 1 | 65 kr | [eBits](https://ebits.dk/en/products/esp32-devkitc-v4) |
| 24 V, 3 A power supply, 5.5 mm plug | 1 | 1 | 79 kr | [LEDprodukter](https://ledprodukter.dk/v/24v-stromforsyning-til-led-72w-3a/) |
| LM2596 step-down converter, set to 5 V for the ESP32 | 1 | 1 | 23 kr | [eBits](https://ebits.dk/en/products/dc-dc-step-down-konverter) |
| DC socket with screw terminals, 5.5/2.1 mm | 1 | 1 | about 43 kr | [Danbit](https://www.danbit.dk/en/terminal-blocks/13333-terminalblok-dc-hun-55-x-21-mm-terminalblokke.html) |
| Funduino shipping to Denmark | 1 | 1 | €7.90 (59 kr) | [Funduino](https://funduino.com/en/policies/shipping-policy) |
| **Total** | **about 850 kr** | **about 2,000 kr** | | |

Ordering in two rounds adds a second Funduino shipping charge. Shipping from the other shops is not included.

Also needed, not priced:

- **Electronics:** one 100 µF capacitor per driver, rated 35 V or more. The common assorted kits often have only 16 V ones at that size, which are unsafe on 24 V.
- **Stop button:** a latching, normally closed push button for the drivers' enable line, and a 10 kΩ resistor.
- **Wiring:** prototype board, pin headers and hook-up wire.
- **Tubing:** food-grade silicone or BPT to match the tube fitted in the pump.
- **Bottles:** three 250 ml lab bottles, about 70 mm across.
- **Stand:** about 512 g of PETG, M3 screws and nuts, and 2.5 mm zip ties. See [`hardware/stand`](hardware/stand/README.md).

Check before ordering:

- **Tube:** ask Funduino which tube is fitted. The pump's manual lists food-contact standards for its silicone and BPT tubes, but the shop page does not name the material.
- **Voltage:** the shop page lists both 12 V and 24 V, while the manual rates the motor at 24 V. Confirm it before connecting the pump. Set the driver's current limit to no more than 1 A.
- **Stand:** the pump plate was drawn for a different pump. Do not print the plates until the new pump has been measured.

## Roadmap

1. Run one pump on the bench and measure its accuracy. The goal is ±3% per dose.
2. Control one channel from the phone, with calibration, dose limits and a stop button.
3. Add the other two channels, recipes and bottle tracking.
4. Build an enclosure, with an optional scale to measure the water.
