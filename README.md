# Dosis

Automatic mineral dosing for coffee water. Dosis will use peristaltic pumps, controlled from an iPhone app, to add mineral concentrates to a vessel of water.

*Dosis* is Danish for "dose".

**Status:** early build. The controller program and a first iPhone app exist, but have not run on real hardware yet.

## Controlling the pumps

In the iPhone app you say which mineral is in each of the three pumps, and can change that at any time. Then you choose a drink, such as Coffee or Beer, which minerals go in and how much water you have. For beer, it can work out the doses from target levels in ppm. Dispense from the phone, or with a button for each pump on the board. [`docs/pump-control.md`](docs/pump-control.md) explains the design, setup and Bluetooth messages.

- [`firmware/dosis_controller`](firmware/dosis_controller): program for the ESP32
- [`ios`](ios): SwiftUI app, opened with Xcode
- [`hardware/controller-board`](hardware/controller-board/README.md): circuit board that holds the ESP32 and drives the pumps, with an order list
- [`hardware/wiring`](hardware/wiring/pump-wiring-esp32.png): wiring for the ESP32 and a ready-made MOSFET board instead

## App prototype

[`prototype/index.html`](prototype/index.html) is a clickable version of the full planned app, with recipes and bottle levels. Open it in a browser; there is nothing to install or build.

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

- **Pumps:** three small 12 V DC peristaltic pumps, one per mineral, dosed by run time. Stepper pumps are the fallback if these are not accurate enough
- **Drivers:** a MOSFET for each pump, on our own [controller board](hardware/controller-board/README.md)
- **Controller:** ESP32 with Bluetooth LE
- **App:** native iPhone app in SwiftUI

## Bill of materials

Doses are about 5 ml or less and can run slowly, so cheap 12 V DC pumps come first. The priced parts cost about **400 kr with pumps you already have**, or about **680 kr with three new ones**.

This list uses a ready-made MOSFET board. Our own [controller board](hardware/controller-board/README.md#order-list) costs about 165 kr more and has its own order list, which includes a dispense button for each pump and a connector for sensors later. That list also has the wire, screws, tube and bottles for a whole prototype, about 950 kr without filament for the stand.

Prices were checked on 26 December 2026, for delivery in Denmark. They include VAT, except that eBits does not say whether its prices do, and VAT has been added to Danbit's. Euro prices are converted at 7.46 kr, and the Swedish price at roughly 0.68 kr.

| Part | Quantity | Unit price | Shop |
|---|---|---|---|
| ESP32-DevKitC V4 board, with Bluetooth | 1 | 65 kr | [eBits](https://ebits.dk/en/products/esp32-devkitc-v4) |
| 4-channel MOSFET board, works with 3.3 V signals | 1 | 169 SEK (about 115 kr) | [Electrokit](https://www.electrokit.com/en/mosfet-drivkort-4-kan-50v-10a) |
| 12 V, 1.5 A power supply, 5.5/2.1 mm plug | 1 | about 156 kr | [Danbit](https://www.danbit.dk/en/power-supplies-power-adapters-atx-ups/9138-12vdc-15amp-18watt-power-adapter-from-110-240vac-plug-55-21mm.html) |
| DC socket with screw terminals, 5.5/2.1 mm | 1 | about 43 kr | [Danbit](https://www.danbit.dk/en/terminal-blocks/13333-terminalblok-dc-hun-55-x-21-mm-terminalblokke.html) |
| LM2596 step-down converter, set to 5 V for the ESP32 | 1 | 23 kr | [eBits](https://ebits.dk/en/products/dc-dc-step-down-konverter) |
| **Total with pumps you already have** | | **about 400 kr** | |
| New 12 V peristaltic pump, 58 ml/min | 3 | €9.10 (68 kr) | [BerryBase](https://www.berrybase.de/peristaltikpumpe-fuer-fluessigkeiten-12v) |
| BerryBase shipping to Denmark | 1 | €9.90 (74 kr) | [BerryBase](https://www.berrybase.de/en/footer/information/payment-dispatch/) |
| **Total with three new pumps** | | **about 680 kr** | |

Shipping from the other shops is not included.

Also needed, not priced:

- **Diodes:** one 1N5819 across each pump, striped end to +12 V, unless the MOSFET board already has them.
- **Stop button:** a latching, normally closed push button in the 12 V line to the pumps.
- **Wiring:** prototype board, pin headers and hook-up wire.
- **Bottles:** three 250 ml lab bottles, about 70 mm across.
- **Stand:** about 650 g of PETG, M3 screws and nuts, and 2.5 mm zip ties. See [`hardware/stand`](hardware/stand/README.md). Measure the pumps before printing their plates.

### Tubing

The pumps on hand are [this 12 V dosing pump](https://bitbyg.dk/shop/12v-peristaltic-doserings-pumpe/), listed at 20 to 60 ml/min and 80 mA. Its own tube is 2.5 x 4.7 mm.

| Part | Quantity | Price | Shop |
|---|---|---|---|
| Silicone tube, 2 x 4 mm, listed as FDA compliant, article 707110020001 | 25 m roll | 77.68 kr | [ESSKA](https://www.esska-dk.com/shop/Silikonslange-transluscent-ikke-talkumbehandlet-til-fodevarer-ifolge-FDA-indvendig-%C3%98-1-til-25-mm-vaegtykkelse-1-til-4-mm-temperatur-60degC-til+250degC-pris-pr-rulle--707120010001-6990) |
| Straight 3 mm hose connector, article 977213841000 | 6 | about 13 kr | [ESSKA](https://www.esska-dk.com/shop/Lige-slangekoblinger-%C3%98-3-mm-til-25-mm--97721384xxxx-7860) |
| Shipping | 1 | 120 kr | |
| **Total** | | **about 210 kr** | |

- This is not in the totals above. The stand model uses about 2.1 m of tube, so 3 m is enough, but this food-grade tube only comes on a 25 m roll. The tube price was last seen in October 2026.
- The connectors are only needed if the pumps have loose tube ends instead of barbs. The shop does not say whether they are food approved.
- The 2 mm tube has to stretch onto the barbs. That should hold it tight, but the fit has not been tried.
- **The tube inside the pump also touches the minerals**, so a food-grade hose alone is not enough. The shop does not say what the pump's own tube is made of. Ask before using the pump for drinks.

### Is a cheap pump accurate enough?

Probably, but it has to be measured. In [DFRobot's test](https://www.dfrobot.com/blog-23157.html) of a different small peristaltic pump, 10-second runs of about 12 ml varied by 3.1%, and fixed doses of 20 ml or more by under 0.7%. Its roughly 10% shortfall was steady, which calibration can correct. It did not test 5 ml.

If small doses vary too much, try these in order:

1. Slow the pump down, so each dose runs longer.
2. Use weaker bottles. At ×50, each dose is about twice as large.
3. Use a slower pump. The [NKP-DC-S04B](https://www.berrybase.de/en/peristaltikpumpe-nkp-dc-s04b-fuer-fluessigkeiten-12v-schlauch-oe1-0mm) moves 11 ml/min, so 5 ml takes about 27 seconds. It costs €7.90 but was out of stock when checked.
4. Change to a stepper pump, such as the [Kamoer KFS-ST](https://funduino.com/en/products/kamoer-kfs-st-peristaltic-pump-dosing-pump-with-stepper-motor-1-65ml-min) at €70.69. It also needs a stepper driver and a 24 V supply.

## Roadmap

1. Run one pump on the bench and measure its accuracy. The goal is ±3% per dose.
2. Control one channel from the phone, with calibration, dose limits and a stop button.
3. Add the other two channels, recipes and bottle tracking.
4. Build an enclosure, with an optional scale to measure the water.
