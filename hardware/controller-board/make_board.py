"""Builds dosis-controller.kicad_pcb from design.py and runs KiCad's design rule check."""
import os
import subprocess
import sys
from collections import Counter

import pcbnew
from pcbnew import FromMM, VECTOR2I

import design as d

NAME = "dosis-controller"
FOOTPRINTS = "/usr/share/kicad/footprints"
os.environ.setdefault("KICAD7_FOOTPRINT_DIR", FOOTPRINTS)


def pos(x, y):
    return VECTOR2I(FromMM(100 + x - d.LEFT), FromMM(100 + d.TOP - y))


def zone(board, layer, corners, net=None, keepout=False):
    z = pcbnew.ZONE(board)
    if keepout:
        both = pcbnew.LSET()
        both.AddLayer(pcbnew.F_Cu)
        both.AddLayer(pcbnew.B_Cu)
        z.SetLayerSet(both)
    else:
        z.SetLayerSet(pcbnew.LSET(layer))
    outline = z.Outline()
    outline.NewOutline()
    for x, y in corners:
        p = pos(x, y)
        outline.Append(p.x, p.y)
    if keepout:
        z.SetIsRuleArea(True)
        z.SetDoNotAllowCopperPour(True)
        z.SetDoNotAllowTracks(True)
        z.SetDoNotAllowVias(True)
        z.SetDoNotAllowPads(False)
        z.SetDoNotAllowFootprints(False)
        z.SetZoneName("ESP32 antenna")
    else:
        z.SetNet(net)
        z.SetLocalClearance(FromMM(0.3))
        z.SetMinThickness(FromMM(0.25))
        z.SetThermalReliefGap(FromMM(0.3))
        z.SetThermalReliefSpokeWidth(FromMM(0.5))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
        z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    board.Add(z)


def text(board, s, x, y, size=1.0, rot=0, layer=pcbnew.F_SilkS):
    t = pcbnew.PCB_TEXT(board)
    t.SetText(s)
    t.SetPosition(pos(x, y))
    t.SetLayer(layer)
    t.SetTextSize(VECTOR2I(FromMM(size), FromMM(size)))
    t.SetTextThickness(FromMM(max(0.15, size * 0.15)))
    t.SetTextAngle(pcbnew.EDA_ANGLE(rot, pcbnew.DEGREES_T))
    if layer == pcbnew.B_SilkS:
        t.SetMirrored(True)
    board.Add(t)


def line(board, a, b, layer, width=0.15):
    s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pos(*a))
    s.SetEnd(pos(*b))
    s.SetLayer(layer)
    s.SetWidth(FromMM(width))
    board.Add(s)


def box(board, x0, y0, x1, y1, layer, width=0.15):
    c = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for i in range(4):
        line(board, c[i], c[(i + 1) % 4], layer, width)


def set_rules(board):
    ds = board.GetDesignSettings()
    ds.m_TrackMinWidth = FromMM(0.2)
    ds.m_ViasMinSize = FromMM(0.6)
    ds.m_MinThroughDrill = FromMM(0.3)
    ds.m_CopperEdgeClearance = FromMM(0.4)
    ds.m_HoleClearance = FromMM(0.25)
    ds.m_MinResolvedSpokes = 1  # every ground pin also reaches the plane on the other side


def place():
    board = pcbnew.NewBoard(NAME + ".kicad_pcb")
    nets = {n for p in d.PARTS for n in p["pins"] if n}
    for n in sorted(nets):
        board.Add(pcbnew.NETINFO_ITEM(board, n))
    set_rules(board)

    for p in d.PARTS:
        lib, name = p["footprint"].split(":")
        fp = pcbnew.FootprintLoad(f"{FOOTPRINTS}/{lib}.pretty", name)
        fp.SetFPIDAsString(p["footprint"])
        fp.SetReference(p["ref"])
        fp.SetValue(p["value"])
        fp.SetPosition(pos(*p["at"]))
        fp.SetOrientationDegrees(p["rot"])
        fp.Value().SetVisible(False)
        label(board, fp, p)
        if not p["fitted"]:
            fp.SetAttributes(fp.GetAttributes() | pcbnew.FP_EXCLUDE_FROM_BOM)
        for i, net in enumerate(p["pins"], 1):
            for pad in fp.Pads():
                if pad.GetNumber() == str(i) and net:
                    pad.SetNet(board.FindNet(net))
        board.Add(fp)
    for i, h in enumerate(d.HOLES, 1):
        fp = pcbnew.FootprintLoad(f"{FOOTPRINTS}/MountingHole.pretty", "MountingHole_3.2mm_M3")
        fp.SetFPIDAsString("MountingHole:MountingHole_3.2mm_M3")
        fp.SetReference(f"H{i}")
        fp.SetPosition(pos(*h))
        fp.Reference().SetVisible(False)
        fp.Value().SetVisible(False)
        fp.SetAttributes(pcbnew.FP_EXCLUDE_FROM_BOM | pcbnew.FP_EXCLUDE_FROM_POS_FILES)
        board.Add(fp)

    for net, layer, width, points in d.TRACKS:
        for a, b in zip(points, points[1:]):
            track = pcbnew.PCB_TRACK(board)
            track.SetStart(pos(*a))
            track.SetEnd(pos(*b))
            track.SetWidth(FromMM(width))
            track.SetLayer({"F": pcbnew.F_Cu, "B": pcbnew.B_Cu}[layer])
            track.SetNet(board.FindNet(net))
            board.Add(track)
    for net, x, y in d.VIAS:
        via = pcbnew.PCB_VIA(board)
        via.SetPosition(pos(x, y))
        via.SetWidth(FromMM(1.2 if net == "+5V" else 0.8))
        via.SetDrill(FromMM(0.4))
        via.SetNet(board.FindNet(net))
        board.Add(via)

    x0, x1 = d.LEFT, d.LEFT + d.WIDTH
    y1, y0 = d.TOP, d.TOP - d.HEIGHT
    box(board, x0, y0, x1, y1, pcbnew.Edge_Cuts, 0.1)
    ant = d.ESP_USB_EDGE - 48.26 - 6.04
    zone(board, None, [(ant - 3, d.ESP_Y - 11), (ant + 6.6, d.ESP_Y - 11), (ant + 6.6, d.ESP_Y + 8.5), (ant - 3, d.ESP_Y + 8.5)],
         keepout=True)
    draw_silk(board, ant)
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        m = 0.5
        zone(board, layer, [(x0 + m, y0 + m), (x1 - m, y0 + m), (x1 - m, y1 - m), (x0 + m, y1 - m)], board.FindNet("GND"))
    board.Save(NAME + ".kicad_pcb")


def label(board, fp, p):
    """Prints the part number and value where the part will sit."""
    kind = p["ref"][0]
    fp.Reference().SetVisible(False)
    if p["ref"] in ("J6", "J7", "J8"):
        if p["ref"] == "J8":  # shares its place with J7: only one of them is fitted
            for item in list(fp.GraphicalItems()):
                if item.GetLayer() in (pcbnew.F_CrtYd, pcbnew.F_SilkS):
                    fp.Delete(item)
        return
    shape = fp.GetBoundingBox(False, False).GetCenter()
    x = pcbnew.ToMM(shape.x) - 100 + d.LEFT
    y = 100 + d.TOP - pcbnew.ToMM(shape.y)
    upright = p["rot"] in (90, 270)
    value = p["value"].replace(" nF", "n")
    for item in list(fp.GraphicalItems()):  # the band already marks the cathode
        if isinstance(item, pcbnew.FP_TEXT) and item.GetText() == "K":
            fp.Delete(item)
    if p["ref"] in ("C3", "C4", "C5", "C6", "C7", "C8", "C9", "C10"):
        text(board, p["ref"], x, y, 0.8, 90 if upright else 0)
    elif kind == "R" or p["ref"] == "D1":
        text(board, value if kind == "D" else f"{p['ref']} {value}", x + (1 if kind == "D" else 0), y, 0.8, 90 if upright else 0)
    elif kind == "D" and p["symbol"].endswith("Schottky"):
        text(board, p["ref"], x + (0.7 if p["rot"] == 0 else -0.7), y, 0.8)
    elif p["ref"] in ("U1", "F1"):
        text(board, p["ref"], x, y - (2.2 if kind == "U" else 0.2), 1.0)


def draw_silk(board, ant):
    y = d.ESP_Y
    box(board, d.ESP_USB_EDGE - 48.26, y - 10.95, d.ESP_USB_EDGE, y + 8.4, pcbnew.F_SilkS)
    box(board, ant, y - 9, d.ESP_USB_EDGE - 48.26, y + 8.4, pcbnew.F_SilkS)
    text(board, "ANTENNA", ant + 3, y - 0.7, 1.0, 90)
    text(board, "ESP32-DevKitC V4", 47, y - 7.0, 1.2)
    text(board, "Hole 1 stays empty at this end", 45, y - 15.2, 0.8)
    text(board, "USB >", 79.5, y - 1.8, 1.2)
    text(board, "3V3", 37, y - 10.0 + 1.0, 0.8)
    text(board, "5V", 82.0, y - 10.0 + 1.0, 0.8)
    for p in d.PARTS:
        if p["ref"] in ("J2", "J3", "J4", "J5"):
            stop = p["ref"] == "J2"
            x = {"J2": 8, "J3": 26.2}.get(p["ref"], 21.5)
            text(board, p["value"], x, p["at"][1] - (5.1 if stop else 2.1), 1.0 if p["ref"] == "J3" else 1.2)
            if not stop:
                text(board, "+", -0.35, p["at"][1], 0.9)
                text(board, "-", -0.35, p["at"][1] - 5, 0.9)
    text(board, "12 V DC, centre +", 70.5, 27.9, 0.8)
    text(board, "100u", 26.5, 13.3, 0.8)
    text(board, "5 V", 33.9, 21.3, 0.8)
    text(board, "12 V in", 40.5, 21.3, 0.8)
    text(board, "BUTTONS", 71, -20.7, 1.1)
    for i, s in enumerate(("1", "2", "3", "GND")):
        text(board, s, 67.2 + 2.54 * i + (0.3 if s == "GND" else 0), -23.1, 0.8)
    text(board, "SENSORS", 21.2, 22.2, 0.9)
    for i, s in enumerate(("5V", "GND", "S1", "S2", "S3", "3V3", "A")):
        text(board, s, 18.5, 20.0 - 2.54 * i, 0.8)
    text(board, "Dosis controller 5", 18.5, -25.9, 1.1)
    text(board, "2026-12-28", 18.5, -27.7, 0.9)


def fill_and_check():
    board = pcbnew.LoadBoard(NAME + ".kicad_pcb")
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.BuildConnectivity()
    board.Save(NAME + ".kicad_pcb")
    report = NAME + "-drc.txt"
    pcbnew.WriteDRCReport(board, report, pcbnew.EDA_UNITS_MILLIMETRES, True)
    with open(report) as f:
        found = Counter(line.split("]")[0] + "]" for line in f if line.startswith("["))
    print(dict(found))
    # The jack is meant to stick out over the edge, and J8 has its outline removed.
    if set(found) - {"[silk_edge_clearance]", "[lib_footprint_mismatch]"}:
        sys.exit("The design rule check found problems, see " + report)


if sys.argv[1:] == ["fill"]:
    fill_and_check()
else:
    place()
    # A new process, so that the ground planes are filled with the saved rules.
    sys.exit(subprocess.run([sys.executable, __file__, "fill"]).returncode)
