"""The Dosis controller board: parts, connections and placement.

make_schematic.py and make_board.py both read this file, so the drawing and the
board can't drift apart. Positions are in mm in the electronics box's own
coordinates (hardware/stand/source/box.part): x towards the side opening, y up.
"""

WIDTH, HEIGHT = 97.0, 58.0
LEFT, TOP = -12.5, 29.0  # box coordinates of the board's top left corner
HOLES = [(-8.5, 25.5), (-8.5, -25.5), (80.5, 25.5), (80.5, -25.5)]

# ESP32-DevKitC V4: 2.54 mm pitch, rows 25.4 mm apart, last pin 1.3 mm from the
# USB end. The sockets have 20 positions for 19 pins, so socket hole 1 (at the
# antenna end) stays empty and module pin n goes in hole n + 1.
ESP_USB_EDGE = 84.0
ESP_HOLE_1 = ESP_USB_EDGE - 1.3 - 19 * 2.54
ESP_Y = -2.6
ESP_LEFT = ["3V3", "EN", "VP", "VN", "IO34", "IO35", "IO32", "IO33", "IO25", "IO26",
            "IO27", "IO14", "IO12", "GND", "IO13", "D2", "D3", "CMD", "5V"]
ESP_RIGHT = ["GND", "IO23", "IO22", "TX", "RX", "IO21", "GND", "IO19", "IO18", "IO5",
             "IO17", "IO16", "IO4", "IO0", "IO2", "IO15", "D1", "D0", "CLK"]
ESP_NETS = {"5V": "+5V", "3V3": "+3V3", "GND": "GND", "IO25": "PUMP1", "IO26": "PUMP2",
            "IO27": "PUMP3", "IO34": "SENSE", "IO21": "BTN1", "IO19": "BTN2", "IO18": "BTN3",
            "IO33": "IN1", "IO32": "IN2", "IO23": "IN3", "VP": "ANALOG"}

RES = "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P7.62mm_Horizontal"
CAP = "Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm"
SCHOTTKY = "Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal"
TERMINAL = "TerminalBlock_Phoenix:TerminalBlock_Phoenix_MKDS-1,5-2_1x02_P5.00mm_Horizontal"
SOCKET = "Connector_PinSocket_2.54mm:PinSocket_1x20_P2.54mm_Vertical"

PARTS = []


def part(ref, symbol, value, footprint, pins, at, rot=0, block="", fitted=True):
    """pins: nets in pin number order; None means not connected."""
    PARTS.append(dict(ref=ref, symbol=symbol, value=value, footprint=footprint, pins=pins,
                      at=at, rot=rot, block=block, fitted=fitted))


# 12 V in: jack, resettable fuse, reverse polarity diode, reservoir capacitor.
part("J1", "Connector:Barrel_Jack_Switch", "12 V DC 5.5/2.1", "Connector_BarrelJack:BarrelJack_Horizontal",
     ["VIN", "GND", "GND"], (71.0, 16.6), 180, "power")
part("F1", "Device:Polyfuse", "RXEF110 1.1 A", "Fuse:Fuse_BelFuse_0ZRE0055FF_L14.0mm_W4.1mm",
     ["VIN", "VFUSED"], (63.9, 15.3), 180, "power")
part("D1", "Device:D_Schottky", "1N5822", "Diode_THT:D_DO-201AD_P15.24mm_Horizontal",
     ["+12V", "VFUSED"], (50.5, 25.2), 0, "power")
part("C1", "Device:C_Polarized", "470 uF 25 V", "Capacitor_THT:CP_Radial_D10.0mm_P5.00mm",
     ["+12V", "GND"], (47.9, 19.6), 270, "power")

# 5 V for the ESP32. D2 stops USB power from reaching the pumps.
part("U1", "Regulator_Switching:TSR_1-2450", "TSR 1-2450", "Converter_DCDC:Converter_DCDC_TRACO_TSR-1_THT",
     ["+12V", "GND", "VREG"], (39.0, 18.2), 180, "power")
part("C2", "Device:C_Polarized", "100 uF 25 V", "Capacitor_THT:CP_Radial_D6.3mm_P2.50mm",
     ["VREG", "GND"], (26.5, 19.0), 270, "power")
part("D2", "Device:D_Schottky", "1N5819", SCHOTTKY, ["+5V", "VREG"], (41.5, 25.5), 180, "power")

# Stop button: breaks the 12 V to the pumps. D3 catches the motor's kick when it opens.
part("J2", "Connector:Screw_Terminal_01x02", "STOP", TERMINAL, ["+12V", "VPUMP"], (-6.6, 19.0), 270, "stop")
part("D3", "Device:D_Schottky", "1N5819", SCHOTTKY, ["VPUMP", "GND"], (3.0, 17.0), 0, "stop")

# The ESP32 reads the 12 V after the stop button, divided by four.
part("R1", "Device:R", "10k", RES, ["VPUMP", "DIV1"], (33.3, -20.0), 270, "stop")
part("R2", "Device:R", "10k", RES, ["DIV2", "DIV1"], (36.3, -20.0), 270, "stop")
part("R3", "Device:R", "10k", RES, ["DIV2", "SENSE"], (39.3, -20.0), 270, "stop")
part("R4", "Device:R", "10k", RES, ["GND", "SENSE"], (42.3, -20.0), 270, "stop")
part("C3", "Device:C", "100 nF", CAP, ["SENSE", "GND"], (45.3, -26.0), 90, "stop")

# Three identical pump channels.
for n in (1, 2, 3):
    y = 5.5 - 11 * (n - 1)
    gate, drain = f"GATE{n}", f"MOTOR{n}"
    part(f"J{n + 2}", "Connector:Screw_Terminal_01x02", f"PUMP {n}", TERMINAL,
         ["VPUMP", drain], (-6.6, y + 2.5), 270, f"pump{n}")
    part(f"D{n + 3}", "Device:D_Schottky", "1N5819", SCHOTTKY, ["VPUMP", drain], (1.5, y + 3.9), 0, f"pump{n}")
    part(f"D{n + 6}", "Device:LED", "LED 3 mm", "LED_THT:LED_D3.0mm", [drain, f"LED{n}"], (16.74, y + 0.4), 180, f"pump{n}")
    part(f"R{n + 4}", "Device:R", "10k", RES, ["VPUMP", f"LED{n}"], (1.6, y + 0.4), 0, f"pump{n}")
    part(f"C{n + 3}", "Device:C", "100 nF", CAP, ["VPUMP", drain], (1.6, y - 3.2), 0, f"pump{n}")
    part(f"Q{n}", "Device:Q_NMOS_GSD", "AO3400A", "Package_TO_SOT_SMD:SOT-23_Handsoldering",
         [gate, "GND", drain], (12.0, y - 3.6), 180, f"pump{n}")
    part(f"R{n + 7}", "Device:R", "220", RES, [f"PUMP{n}", gate], (51.3 + 6 * (n - 1), -20.0), 270, f"pump{n}")
    part(f"R{n + 10}", "Device:R", "10k", RES, ["GND", gate], (48.3 + 6 * (n - 1), -20.0), 270, f"pump{n}")

# Dispense buttons, on wires. Each one connects its pin to ground when pressed.
# The resistors and capacitors sit under the ESP32 and keep out noise from the pump wires.
part("J9", "Connector:Conn_01x04_Pin", "BUTTONS", "Connector_PinHeader_2.54mm:PinHeader_1x04_P2.54mm_Vertical",
     ["BTN1", "BTN2", "BTN3", "GND"], (67.2, -25.5), 90, "buttons")
for n in (1, 2, 3):
    x = 63.0 + 3 * n
    part(f"R{n + 13}", "Device:R", "10k", RES, ["+3V3", f"BTN{n}"], (x, 4.6), 270, "buttons")
    part(f"C{n + 6}", "Device:C", "100 nF", CAP, [f"BTN{n}", "GND"], (x, -5.6), 270, "buttons")

# Room for sensors later, such as a flow meter per pump. Each signal goes through a MOSFET with
# its gate at 3.3 V, so a sensor can send 5 V without it reaching the ESP32. The pull-ups on both
# sides also suit sensors that only pull low, and let the ESP32 send a signal out.
part("J10", "Connector:Conn_01x07_Pin", "SENSORS", "Connector_PinHeader_2.54mm:PinHeader_1x07_P2.54mm_Vertical",
     ["+5V", "GND", "SIG1", "SIG2", "SIG3", "+3V3", "AIN"], (21.2, 20.0), 0, "sensors")
for n in (1, 2, 3):
    x = 57.0 - 6 * n
    part(f"Q{n + 3}", "Device:Q_NMOS_GSD", "AO3400A", "Package_TO_SOT_SMD:SOT-23_Handsoldering",
         ["+3V3", f"IN{n}", f"SIG{n}"], (x + 1.5, -6.5), 180, "sensors")
for n in (1, 2, 3):
    x = 57.0 - 6 * n
    part(f"R{2 * n + 15}", "Device:R", "10k", RES, ["+3V3", f"SIG{n}"], (x, 4.6), 270, "sensors")
    part(f"R{2 * n + 16}", "Device:R", "10k", RES, ["+3V3", f"IN{n}"], (x + 3, 4.6), 270, "sensors")
# The analog input is halved, so 5 V arrives as 2.5 V.
part("R23", "Device:R", "10k", RES, ["AIN", "ANALOG"], (39.48, -11.8), 0, "sensors")
part("R24", "Device:R", "10k", RES, ["GND", "ANALOG"], (58.5, -4.48), 270, "sensors")
part("C10", "Device:C", "100 nF", CAP, ["GND", "ANALOG"], (61.5, -7.1), 270, "sensors")

part("J6", "Connector:Conn_01x20_Socket", "ESP32 left row", SOCKET,
     [None] + [ESP_NETS.get(p) for p in ESP_LEFT], (ESP_HOLE_1, ESP_Y - 12.7), 90, "esp32")
part("J7", "Connector:Conn_01x20_Socket", "ESP32 right row", SOCKET,
     [None] + [ESP_NETS.get(p) for p in ESP_RIGHT], (ESP_HOLE_1, ESP_Y + 12.7), 90, "esp32")
# Same signals as J7, one step closer, for lookalike boards with rows 22.86 mm apart.
part("J8", "Connector:Conn_01x20_Socket", "Row for narrow ESP32", SOCKET,
     [None] + [ESP_NETS.get(p) for p in ESP_RIGHT], (ESP_HOLE_1, ESP_Y + 10.16), 90, "esp32", fitted=False)

# The tracks. Ground is the copper plane on both sides.
# (net, layer, width, points)
TRACKS = [
    ("VIN", "F", 1.5, [(71.0, 16.6), (69.7, 15.3), (63.9, 15.3)]),
    ("VFUSED", "F", 1.5, [(58.8, 17.2), (58.8, 18.3), (65.7, 25.2)]),
    ("+12V", "F", 1.5, [(50.5, 25.2), (47.9, 22.6), (47.9, 19.6), (46.5, 18.2), (39.0, 18.2)]),
    ("+12V", "F", 1.5, [(47.9, 22.0), (-3.6, 22.0), (-6.6, 19.0)]),
    ("VREG", "F", 0.8, [(33.92, 18.2), (27.3, 18.2), (26.5, 19.0)]),
    ("VREG", "B", 0.8, [(33.92, 18.2), (33.92, 22.92), (31.34, 25.5)]),
    ("+5V", "B", 0.8, [(41.5, 25.5), (41.5, 15.5), (39.1, 13.1), (33.1, 13.1), (25.6, 5.6), (25.6, -16.5)]),
    ("+5V", "F", 0.8, [(25.6, -16.5), (26.4, -17.3), (80.7, -17.3), (82.7, -15.3)]),
    ("DIV1", "F", 0.4, [(33.3, -27.62), (36.3, -27.62)]),
    ("DIV2", "F", 0.4, [(36.3, -20.0), (39.3, -20.0)]),
    ("SENSE", "F", 0.4, [(39.3, -27.62), (42.3, -27.62)]),
    ("SENSE", "B", 0.4, [(42.3, -27.62), (43.8, -26.12), (43.8, -18.64), (47.14, -15.3)]),
    ("SENSE", "B", 0.4, [(43.8, -26.0), (45.3, -26.0)]),
    ("PUMP1", "B", 0.4, [(57.3, -15.3), (57.3, -16.9), (54.4, -16.9), (51.3, -20.0)]),
    ("PUMP2", "B", 0.4, [(59.84, -15.3), (59.84, -17.46), (57.3, -20.0)]),
    ("PUMP3", "B", 0.4, [(62.38, -15.3), (62.38, -19.08), (63.3, -20.0)]),
    # Gates 1 and 2 duck under gate 3 to reach their transistors.
    ("GATE1", "F", 0.4, [(51.3, -27.62), (48.3, -27.62), (48.3, -25.9), (46.8, -24.4), (24.0, -24.4)]),
    ("GATE1", "B", 0.4, [(24.0, -24.4), (24.0, -20.2)]),
    ("GATE1", "F", 0.4, [(24.0, -20.2), (24.0, -9.55), (13.5, 0.95)]),
    ("GATE2", "F", 0.4, [(57.3, -27.62), (54.3, -27.62), (50.18, -23.5), (22.0, -23.5)]),
    ("GATE2", "B", 0.4, [(22.0, -23.5), (22.0, -20.2)]),
    ("GATE2", "F", 0.4, [(22.0, -20.2), (22.0, -18.55), (13.5, -10.05)]),
    ("GATE3", "F", 0.4, [(63.3, -27.62), (60.3, -27.62), (55.28, -22.6), (15.05, -22.6), (13.5, -21.05)]),
    ("VPUMP", "B", 1.5, [(-6.6, 14.0), (1.55, 14.0)]),
    ("VPUMP", "B", 1.5, [(3.0, 17.0), (1.55, 15.55), (1.55, -19.7)]),
    ("VPUMP", "B", 0.4, [(1.55, -18.3), (31.6, -18.3), (33.3, -20.0)]),
    ("+3V3", "F", 0.4, [(36.98, -15.3), (36.98, 4.6), (72.0, 4.6)]),
    # Sensors. 3.3 V reaches the connector through the gap between the antenna and the upper socket.
    ("+3V3", "F", 0.3, [(36.98, 4.6), (36.98, 5.9), (36.58, 6.3), (22.2, 6.3), (21.2, 7.3)]),
    ("+3V3", "F", 0.4, [(36.98, -9.0), (54.0, -9.0)]),
    ("+5V", "B", 0.5, [(33.1, 13.1), (24.6, 13.1), (23.4, 14.3), (23.4, 17.8), (21.2, 20.0)]),
    ("SIG1", "B", 0.3, [(51.0, -3.0), (49.5, -1.5), (46.5, -1.5), (46.5, 5.3), (45.87, 5.93), (45.87, 13.3)]),
    ("SIG1", "F", 0.3, [(45.87, 13.3), (22.82, 13.3), (21.2, 14.92)]),
    ("SIG2", "B", 0.3, [(45.0, -3.0), (43.5, -1.5), (43.5, 5.8), (43.33, 5.97), (43.33, 12.5)]),
    ("SIG2", "F", 0.3, [(43.33, 12.5), (21.32, 12.5), (21.2, 12.38)]),
    ("SIG3", "B", 0.3, [(39.0, -3.0), (37.6, -1.6), (37.6, 5.3), (38.25, 5.95), (38.25, 11.7)]),
    ("SIG3", "F", 0.3, [(38.25, 11.7), (23.06, 11.7), (21.2, 9.84)]),
    ("IN1", "B", 0.3, [(54.76, -15.3), (55.5, -14.56), (55.5, -4.5), (54.0, -3.0)]),
    ("IN2", "B", 0.3, [(52.22, -15.3), (52.22, -13.52), (49.5, -10.8), (49.5, -4.5), (48.0, -3.0)]),
    ("IN3", "B", 0.3, [(39.52, 10.1), (39.52, 7.56), (40.5, 6.58), (40.5, -1.5), (42.0, -3.0)]),
    ("AIN", "B", 0.3, [(21.2, 4.76), (23.4, 2.56), (23.4, -17.2), (23.8, -17.6), (40.79, -17.6), (40.79, -13.11), (39.48, -11.8)]),
    ("ANALOG", "F", 0.3, [(42.06, -15.3), (43.96, -13.4), (45.5, -13.4), (47.1, -11.8), (58.2, -11.8), (58.5, -12.1), (61.5, -12.1)]),
    # Buttons: from the ESP32 to the resistor and capacitor, then between the lower socket's holes.
    ("BTN1", "B", 0.3, [(49.68, 10.1), (49.68, 2.5), (52.68, -0.5), (63.5, -0.5), (66.0, -3.0)]),
    ("BTN2", "B", 0.3, [(54.76, 10.1), (54.76, 7.56), (55.5, 6.82), (55.5, 2.26), (56.76, 1.0), (65.7, 1.0), (67.5, -0.8), (67.5, -1.5), (69.0, -3.0)]),
    ("BTN3", "B", 0.3, [(57.3, 10.1), (57.3, 4.4), (59.2, 2.5), (68.7, 2.5), (70.5, 0.7), (70.5, -1.5), (72.0, -3.0)]),
]
for n, gap in ((1, 66.19), (2, 68.73), (3, 71.27)):
    x, pin = 63.0 + 3 * n, 64.66 + 2.54 * n
    TRACKS.append((f"BTN{n}", "B", 0.3, [
        (x, -3.0), (x, -5.6), (x - 1.5, -7.1), (x - 1.5, -14.19 + (gap - x + 1.5)), (gap, -14.19), (gap, -25.5 + pin - gap), (pin, -25.5)]))
for n in (1, 2, 3):
    x = 57.0 - 6 * n
    TRACKS += [
        (f"SIG{n}", "F", 0.4, [(x, -3.0), (x, -6.5)]),
        (f"IN{n}", "F", 0.4, [(x + 3, -3.0), (x + 3, -5.55)]),
        ("+3V3", "F", 0.4, [(x + 3, -7.45), (x + 3, -9.0)]),
    ]
VIAS = [("SIG1", 45.87, 13.3), ("SIG2", 43.33, 12.5), ("SIG3", 38.25, 11.7)]
VIAS += [("+5V", 25.6, -16.5), ("GATE1", 24.0, -24.4), ("GATE1", 24.0, -20.2), ("GATE2", 22.0, -23.5), ("GATE2", 22.0, -20.2)]
VIAS += [("GND", x, y) for x, y in ((16, 13.5), (52, -11), (62, -4.5), (76, 3), (77, -20.5), (30, -25.8), (8, -26))]
for n in (1, 2, 3):
    y = 5.5 - 11 * (n - 1)
    drain = f"MOTOR{n}"
    TRACKS += [
        ("VPUMP", "B", 1.5, [(-6.6, y + 2.5), (1.55, y + 2.5)]),
        (drain, "F", 1.2, [(-6.6, y - 2.5), (-5.5, y - 1.4), (4.8, y - 1.4), (6.6, y - 3.2), (7.0, y - 3.6), (10.5, y - 3.6)]),
        (drain, "F", 1.2, [(10.5, y - 3.6), (11.4, y - 2.7), (11.4, y + 3.6), (11.66, y + 3.9)]),
        (drain, "F", 0.4, [(11.66, y + 3.9), (13.24, y + 3.9), (16.74, y + 0.4)]),
        (f"LED{n}", "B", 0.4, [(9.22, y + 0.4), (14.2, y + 0.4)]),
        ("GND", "F", 0.8, [(13.5, y - 2.65), (16.4, y - 2.65)]),
    ]
    VIAS += [("GND", 15.3, y - 2.65), ("GND", 16.4, y - 2.65)]
