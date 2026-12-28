"""Writes dosis-controller.kicad_sch from design.py, then checks KiCad's netlist
of the drawing against design.py and against the board.

Wires are drawn as named labels: pins with the same name are connected.
"""
import re
import subprocess
import uuid
import xml.etree.ElementTree as ET

import design as d

NAME = "dosis-controller"
SYMBOLS = "/usr/share/kicad/symbols"
SPACE = uuid.UUID("7d9a0001-5c3b-4e0e-9a55-d05150000001")

# Block title, top left corner and size on the A3 sheet, then the parts in it.
BLOCKS = [
    ("12 V in and 5 V for the ESP32", (15, 15), (265, 60), "power"),
    ("Stop button, and how the ESP32 sees it", (15, 80), (265, 55), "stop"),
    ("Pump 1: magnesium (GPIO 25)", (15, 140), (265, 44), "pump1"),
    ("Pump 2: calcium (GPIO 26)", (15, 188), (265, 44), "pump2"),
    ("Pump 3: bicarbonate (GPIO 27)", (15, 236), (265, 44), "pump3"),
    ("ESP32-DevKitC V4 sockets (hole 1 stays empty)", (285, 15), (120, 78), "esp32"),
    ("Dispense buttons (GPIO 21, 19 and 18)", (285, 96), (120, 46), "buttons"),
    ("For sensors later: three signals and one analog input", (285, 145), (120, 92), "sensors"),
]


def uid(*key):
    return str(uuid.uuid5(SPACE, "/".join(map(str, key))))


def library_symbol(full):
    lib, name = full.split(":")
    text = open(f"{SYMBOLS}/{lib}.kicad_sym").read()
    start = text.index(f'(symbol "{name}"')
    depth, i = 0, start
    while True:
        depth += {"(": 1, ")": -1}.get(text[i], 0)
        i += 1
        if depth == 0:
            break
    body = text[start:i]
    pins = {}
    for x, y, angle, number in re.findall(
            r'\(pin \w+ \w+ \(at (\S+) (\S+) (\S+)\).*?\(number "([^"]*)"', body, re.S):
        pins[number] = (float(x), float(y), int(float(angle)))
    return body.replace(f'(symbol "{name}"', f'(symbol "{full}"', 1), pins


def text_effects(size=1.27, justify=""):
    j = f" (justify {justify})" if justify else ""
    return f"(effects (font (size {size} {size})){j})"


def draw():
    out, used = [], {}
    for title, (bx, by), (bw, bh), block in BLOCKS:
        out.append(f'(rectangle (start {bx} {by}) (end {bx + bw} {by + bh}) (stroke (width 0.15) (type dash)) '
                   f'(fill (type none)) (uuid {uid(block, "box")}))')
        out.append(f'(text "{title}" (at {bx + 2} {by + 5} 0) {text_effects(2, "left bottom")} (uuid {uid(block, "title")}))')
        parts = [p for p in d.PARTS if p["block"] == block]
        flags = [("GND", 0), ("+12V", 1)] if block == "power" else []
        step = (bw - 8) / (len(parts) + (1 if flags else 0))
        for i, p in enumerate(parts):
            if block == "esp32":
                x, y = [(304, 57), (345, 57), (386, 57)][i]
            else:
                x, y = bx + 4 + step * (i + 0.5), by + bh / 2 + 3
            if p["ref"] == "J9":  # its labels are on the right, so give them room
                x -= 5
            if block == "sensors":  # two rows: connector and MOSFETs, then resistors
                top, n = i < 4, 4 if i < 4 else len(parts) - 4
                x = bx + 4 + (bw - 8) / n * ((i if top else i - 4) + 0.5) - (6 if i == 0 else 0)
                y = by + (27 if top else 70)
            x, y = round(x / 1.27) * 1.27, round(y / 1.27) * 1.27
            add_part(out, used, p, x, y)
        for net, k in flags:
            x, y = round((bx + bw - 14) / 1.27) * 1.27, round((by + 24 + 18 * k) / 1.27) * 1.27
            add_part(out, used, dict(ref=f"#FLG0{k + 1}", symbol="power:PWR_FLAG", value="PWR_FLAG", footprint="",
                                     pins=[net], fitted=True), x, y)
    notes = ("Dosis controller, revision 5. Not built or tested yet.\\n"
             "U1 can be a TSR 1-2450, or an LM2596 module set to 5 V and wired to the same three holes.\\n"
             "J8 repeats J7 for lookalike ESP32 boards with narrower rows. Fit only one of them.")
    out.append(f'(text "{notes}" (at 287 250 0) {text_effects(1.6, "left bottom")} (uuid {uid("notes")}))')
    symbols = "\n".join(used.values())
    with open(NAME + ".kicad_sch", "w") as f:
        f.write(f'(kicad_sch (version 20230121) (generator eeschema)\n(uuid {uid("sheet")})\n(paper "A3")\n'
                f'(title_block (title "Dosis pump controller") (date "2026-12-28") (rev "5"))\n'
                f'(lib_symbols\n{symbols}\n)\n' + "\n".join(out) +
                '\n(sheet_instances (path "/" (page "1")))\n)\n')


def add_part(out, used, p, x, y):
    body, pins = library_symbol(p["symbol"])
    used[p["symbol"]] = body
    ref, small = p["ref"], len(pins) < 10
    ys = [-py for _, py, _ in pins.values()]
    vertical = all(a in (90, 270) for _, _, a in pins.values())
    top = y + (min(ys) - 5 if not vertical else 0)
    tx = x + (2.5 if vertical else 0)
    if p["symbol"].endswith("NMOS_GSD"):
        tx, top = x - 7, y - 3.5
    hide = " hide" if ref.startswith("#") else ""

    def prop(name, value, px, py, extra=""):
        j = " (justify left)" if vertical else ""
        return (f'(property "{name}" "{value}" (at {px:.2f} {py:.2f} 0) '
                f'(effects (font (size 1.27 1.27)){j}{extra}))')

    out.append(
        f'(symbol (lib_id "{p["symbol"]}") (at {x:.2f} {y:.2f} 0) (unit 1) (in_bom {"yes" if p["fitted"] else "no"}) '
        f'(on_board yes) (dnp {"no" if p["fitted"] else "yes"}) (uuid {uid(ref)})\n'
        + prop("Reference", ref, tx, top - (1.27 if vertical else 2.2), hide) + "\n"
        + prop("Value", p["value"], tx, top + (1.27 if vertical else 0), hide) + "\n"
        + prop("Footprint", p["footprint"], x, y, " hide") + "\n"
        + "\n".join(f'(pin "{n}" (uuid {uid(ref, n)}))' for n in pins)
        + f'\n(instances (project "{NAME}" (path "/{uid("sheet")}" (reference "{ref}") (unit 1))))\n)')
    for number, (px, py, angle) in pins.items():
        net = p["pins"][int(number) - 1]
        ax, ay = x + px, y - py
        if net is None:
            out.append(f'(no_connect (at {ax:.2f} {ay:.2f}) (uuid {uid(ref, number, "nc")}))')
            continue
        dx, dy = {0: (-1, 0), 180: (1, 0), 90: (0, 1), 270: (0, -1)}[angle]
        ex, ey = ax + 2.54 * dx, ay + 2.54 * dy
        out.append(f'(wire (pts (xy {ax:.2f} {ay:.2f}) (xy {ex:.2f} {ey:.2f})) (stroke (width 0) (type default)) '
                   f'(uuid {uid(ref, number, "wire")}))')
        turn, side = {(-1, 0): (180, "right"), (1, 0): (0, "left"), (0, 1): (270, "right"), (0, -1): (90, "left")}[(dx, dy)]
        out.append(f'(global_label "{net}" (shape passive) (at {ex:.2f} {ey:.2f} {turn}) (fields_autoplaced) '
                   f'(effects (font (size 1.27 1.27)) (justify {side})) (uuid {uid(ref, number, "label")}))')


def check():
    subprocess.run(["kicad-cli", "sch", "export", "netlist", "--format", "kicadxml", "-o", "/tmp/netlist.xml",
                    NAME + ".kicad_sch"], check=True, stdout=subprocess.DEVNULL)
    drawn = {(n.get("ref"), n.get("pin")): net.get("name").lstrip("/")
             for net in ET.parse("/tmp/netlist.xml").iter("net") for n in net.iter("node")}
    drawn = {k: v for k, v in drawn.items() if not v.startswith("unconnected-")}
    wanted = {(p["ref"], str(i)): net for p in d.PARTS for i, net in enumerate(p["pins"], 1) if net}
    assert drawn == wanted, set(drawn.items()) ^ set(wanted.items())

    import pcbnew
    board = pcbnew.LoadBoard(NAME + ".kicad_pcb")
    laid = {(f.GetReference(), pad.GetNumber()): pad.GetNetname()
            for f in board.GetFootprints() for pad in f.Pads() if pad.GetNetname()}
    assert laid == wanted, set(laid.items()) ^ set(wanted.items())
    print(f"Drawing, board and design agree on all {len(wanted)} connected pins.")


draw()
check()
