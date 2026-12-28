# Pump controller board

One board that holds the ESP32, switches the three pumps and takes the 12 V supply. It is 97 x 58 mm and fits the electronics box in [`hardware/stand`](../stand/README.md).

**Not built or tested yet.** KiCad's design rule check finds no electrical faults, and the drawing and the board agree on every connection. That does not prove the circuit works.

![The board with its parts, and everything that is wired to it](wired-up.png)

This is a computer model, with the outside parts spread out so the wires are easy to follow. Below is the empty board.

![The empty board, from above](fabrication/board-top.png)

- [Circuit drawing](fabrication/schematic.pdf)
- [Files for the board factory](fabrication/dosis-controller-gerbers.zip)

## What it does

- **Pumps:** one MOSFET each for pump 1, 2 and 3, on GPIO 25, 26 and 27 as the controller program expects. The board only knows the numbers, so any pump can give any mineral. Today that is magnesium, calcium and bicarbonate, in that order. The pumps stay off while the ESP32 starts. A light per pump shows when it is on, so the board can be tested before any pump is connected.
- **Stop button:** cuts the 12 V to all pumps. GPIO 34 reads high while the pumps have power and low when they don't. That is only certain from about 10.3 V at the 12 V socket, so set a bench supply to 12 V, not lower.
- **Dispense buttons:** one per pump, on wires so they can sit in the top of the electronics box. They connect GPIO 21 (pump 1), 19 (pump 2) and 18 (pump 3) to ground when pressed.
- **Sensors later:** a 7-pin `SENSORS` connector, so a flow meter per pump can be added without a new board. The controller program does not read it yet. Calibration is done by hand.
- **Power:** 12 V, centre positive. A resettable fuse holds 1.1 A. The three pumps are listed at 80 mA each, so about 0.24 A together. A motor draws more as it starts. A diode protects against a reversed plug. Another diode stops USB power from reaching the pumps.

## The sensor connector

| Pin | Goes to | Use |
|---|---|---|
| `5V` | about 4.7 V, after a diode | supply for the sensors |
| `GND` | ground | shared by all sensors |
| `S1`, `S2`, `S3` | GPIO 33, 32 and 23 | on-off signals of 3.3 V or 5 V, such as pulses from a flow meter |
| `3V3` | the ESP32's 3.3 V | supply for 3.3 V sensors, and the level the signals are held at |
| `A` | GPIO 36, analog | a voltage from 0 to 5 V, halved on the way |

- Three flow meters share `5V` and `GND` and use one signal pin each.
- A MOSFET per signal pin keeps 5 V away from the ESP32. The pins also work outwards, so an HX711 scale amplifier could use `S1` for data and `S2` for its clock, with 3.3 V as its supply. The clock must run slowly, with about 20 µs per step.
- A TDS module with a voltage output could use `A`.
- Choose flow meters for the pumps' real flow. The [pumps on hand](https://bitbyg.dk/shop/12v-peristaltic-doserings-pumpe/) are listed at 20 to 60 ml a minute. The common YF-S401 is [rated from 300 ml a minute](https://www.tinytronics.nl/shop/en/sensors/liquid/yf-s401-water-flow-sensor), so it does not suit them.
- The parts for this are Q4 to Q6, R17 to R24, C10 and J10. The board works without them, but they sit under the ESP32 and Q4 to Q6 are tiny, so they are easiest to solder with the rest.

## Order list

Nothing has been ordered. Prices include VAT, except that eBits does not say. Shop prices are the latest I could see, some from October 2026, so check the basket. Swedish prices are converted at 0.68 kr and euros at 7.46 kr. Shipping from eBits and Electrokit is shown only at checkout.

### eBits, about 88 kr

| Part | Quantity | Price |
|---|---|---|
| [ESP32-DevKitC V4](https://ebits.dk/en/products/esp32-devkitc-v4) | 1 | 65 kr |
| [LM2596 step-down module](https://ebits.dk/en/products/dc-dc-step-down-konverter) | 1 | 23 kr |

### Electrokit, about 368 SEK (250 kr)

| Part | On the board | Buy | Price, SEK |
|---|---|---|---|
| [AO3400A MOSFET](https://www.electrokit.com/ao3400a-sot-23-n-ch-30v-5.7a-logic-level) | Q1 to Q6 | 15 | 12 |
| [1N5819 diode](https://www.electrokit.com/en/1n5819-do-41-40v-1a) | D2 to D6 | 6 | 7.50 |
| [1N5822 diode](https://www.electrokit.com/en/1n5822-do-201-40v-3a) | D1 | 1 | 1.90 |
| [RXEF110 resettable fuse](https://www.electrokit.com/en/ptc-sakring-72v-1.1a-aterstallningsbar) | F1 | 1 | 7.50 |
| [470 µF 25 V capacitor](https://www.electrokit.com/en/el.lyt-470uf-25v-85c-10x16mm) | C1 | 1 | 1.20 |
| [100 µF 25 V capacitor](https://www.electrokit.com/en/el.lyt-100uf-25v-105c-6.3x11mm) | C2 | 1 | 3.50 |
| [100 nF capacitor](https://www.electrokit.com/en/keramisk-mlcc-100nf-50v-x7r-5mm) | C3 to C10 | 8 | 28.80 |
| [Red 3 mm LED](https://www.electrokit.com/en/led-3mm-rod-diffus-1300mcd) | D7 to D9 | 3 | 4.50 |
| [10 kΩ resistor](https://www.electrokit.com/en/motstand-kolfilm-0.25w-10kohm-10k) | R1 to R7, R11 to R24 | 25 | 15 |
| [220 Ω resistor](https://www.electrokit.com/en/motstand-metallfilm-0.125w-1220ohm-220r) | R8 to R10 | 10 | 10 |
| [Socket strip, 20 holes](https://www.electrokit.com/en/hylslist-2.54mm-1x20p) | J6, J7 | 2 | 32 |
| [2-way screw terminal, 5 mm](https://www.electrokit.com/en/skruvplint-5mm-2-pol) | J2 to J5 | 4 | 19.20 |
| DC jacks for circuit boards, articles [41002168 and 41013585](https://www.electrokit.com/en/dc-1/) | J1 | 1 of each | 15 |
| [Red off-on push button, 12 mm](https://www.electrokit.com/en/tryckknapp-12.2mm-1-pol-off-on-rod) | stop button | 1 | 19 |
| Push buttons that spring back, 12 mm: [green](https://www.electrokit.com/en/tryckknapp-12.2mm-1-pol-off-ongron), [yellow](https://www.electrokit.com/en/tryckknapp-12.2mm-1-pol-off-ongul) and [blue](https://www.electrokit.com/en/push-buttons/), article 41032455 | dispense buttons | 1 of each | 57 |
| [4-pin header, 2.54 mm](https://www.electrokit.com/stiftlist-2.54mm-1x4p) | J9 | 1 | 1.50 |
| [8-pin header, 2.54 mm](https://www.electrokit.com/stiftlist-2.54mm-1x8p), snap off one pin | J10 | 1 | 3.50 |
| [12 V 1.5 A power supply](https://www.electrokit.com/en/batterieliminator-12vdc-1.5a) | | 1 | 129 |

The button colours only tell the pumps apart. The pictures use blue for pump 1, green for pump 2 and yellow for pump 3.

Buy both DC jacks, because I could not find their dimensions. The board needs the common type with three flat legs. If neither fits, solder wires from a jack to the same holes.

The shop does not say outright that the button latches. It must stay in when pressed. Pressed in means the pumps can run; press again to stop them.

The dispense buttons need thin wire. Ready-made [jumper wires with sockets](https://www.electrokit.com/en/labbsladd-40-pin-30cm-hona/hona) (55 SEK, 30 cm) push onto the header. To save that, leave the header out and solder any thin wire into its four holes. The black version of these buttons was out of stock when I looked.

### The bare boards

| Factory | You get | Price |
|---|---|---|
| [AISLER](https://aisler.net/products/boards), Germany | 3 boards | about €29 (217 kr), shipping included |
| [JLCPCB](https://jlcpcb.com), China | 5 to 10 boards | roughly 155 kr with shipping, VAT and import fees, 9 to 11 days |

Both are estimates, not quotes. AISLER's comes from its [price formula](https://community.aisler.net/t/our-simple-pricing/102). JLCPCB's comes from [a price comparison for Germany](https://comparepcb.com/pcb-shipping-to-germany) and its [note on EU fees](https://jlcpcb.com/help/article/eu-customs-reform-faq). Upload the zip file above and choose two layers, 1.6 mm. Any colour will do.

### The rest of a prototype, about 486 kr

These are not in the table below, because they are needed with either board.

| Part | Quantity | Price | Shop |
|---|---|---|---|
| [2 m lead with a 12 V plug](https://www.electrokit.com/en/dc-kabel-2.1/5.5mm-hane-till-open-end-2m-svart/rod). A short piece connects a bench supply, the rest is pump wire. | 1 | 22 SEK | Electrokit |
| [Thin black wire, AWG24](https://www.electrokit.com/kopplingstrad-awg24-flertradig-svart-/m), for the buttons and the 5 V module | 5 m | 30 SEK | Electrokit |
| [Screw and nut set, M2.5 and M3](https://www.electrokit.com/skruvsats-180-st) | 1 | 59 SEK | Electrokit |
| [M3 x 8 screws](https://www.electrokit.com/en/screw-hex-socket-head-cap-m3x8-black), for the board and the box lid. Longer ones hit the bottom of the holes under the board. | 10 | 10 SEK | Electrokit |
| [Zip ties, 2.5 x 100 mm](https://www.electrokit.com/buntband-100-x-2.5mm-polyamid-max-22mm-svart-100-pack) | 100 | 14 SEK | Electrokit |
| [Tube, connectors and shipping](../../README.md#tubing) | | about 210 kr | ESSKA |
| [250 ml bottles, 70 x 143 mm](https://www.frederiksen-scientific.dk/produkt/standflaske-250-ml-gl45-skruelaag-borosil/054820). Check that the shop sells to private customers. | 3 | 183.75 kr | Frederiksen Scientific |

One prototype comes to about **950 kr** with this board, without filament for the stand, and using pumps you already have and a bench supply instead of the 129 SEK power supply above. Shipping from eBits, Electrokit and Frederiksen comes on top.

### Total, and the ready-made alternative

| | This board | [Ready-made MOSFET board](https://www.electrokit.com/en/mosfet-drivkort-4-kan-50v-10a) |
|---|---|---|
| Parts, without pumps and shop shipping | about 555 kr | about 390 kr, plus wire |
| Soldering | about 175 joints, six of the parts tiny | far fewer, mostly screw terminals |
| Wiring | pumps, buttons and 5 V module | also loose wires between all the boards |
| ESP32 sees the stop button | built in | needs a few extra resistors |
| Dispense buttons | filtered against noise from the pump wires | straight to the ESP32's pins, unfiltered |

## Putting it together

1. Set the LM2596 module to 5.0 V with a multimeter **before** connecting it. Too much voltage destroys the ESP32.
2. Solder the six small MOSFETs first, then the low parts, then the tall ones. R14 to R24 and C7 to C10 sit under the ESP32, so press them close to the board. Push the ESP32 in before you solder C1, the large capacitor, so that C1 can lean away from it. The model leaves only about 0.7 mm between them. The striped end of a diode goes to the square hole. The long leg of a capacitor goes to `+`. The short leg of an LED goes to the square hole.
3. Wire the module to the three holes at `U1`: IN+ to `12 V in`, OUT+ to `5 V`, and both minus sides to the middle hole. A [TRACO TSR 1-2450](https://www.elextra.dk/p/dc-dc-converter-65-36vdc-ind-til-5vdc-ud-1a-sip3/H43411) (109 kr) fits straight into the holes instead.
4. Push the ESP32 in with USB at the edge of the board. The sockets have one hole more than the ESP32 has pins. The spare hole is at the antenna end.
5. If your ESP32 is narrower, put the upper socket in the inner row of holes. Those boards vary, so check that the pin names match first.
6. Dispense buttons: one leg of each goes to `1`, `2` or `3` at `BUTTONS`. Join the other three legs and take them to `GND`. Mixing them up harms nothing.
7. Test without pumps. Put a wire across `STOP` or connect the button and press it in, connect 12 V, and check for 5 V. Then run each pump from the app and watch its light. A bench supply set to 12 V works for this too, through a lead with a 5.5/2.1 mm plug, plus in the centre.

## Changing it

`design.py` holds the parts, connections, positions and tracks. With KiCad 7 installed:

```
python3 make_board.py        # writes the board and runs the design rule check
python3 make_schematic.py    # writes the drawing and compares it with the board
```

Then export the factory files again. The positions use the same coordinates as `hardware/stand/source/box.part`. If the outline, holes or connectors move, change `controller.part` there too.
