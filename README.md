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

- **Pumps:** three stepper-driven peristaltic pumps, one per mineral (Kamoer KAS is the leading candidate)
- **Drivers:** TMC2209
- **Controller:** ESP32 with Bluetooth LE
- **App:** native iPhone app in SwiftUI

## Roadmap

1. Run one pump on the bench and measure its accuracy. The goal is ±3% per dose.
2. Control one channel from the phone, with calibration, dose limits and a stop button.
3. Add the other two channels, recipes and bottle tracking.
4. Build an enclosure, with an optional scale to measure the water.
