"""
Parse the Cube PT support files into tables the TransCAD transit pathfinder can
be configured from.

    PTsystem.txt   modes, operators, wait curves
    PTfactor.txt   enumeration and evaluation controls, user-class weights,
                   timed-transfer pulse nodes; plus three submode variants
    PTfare.txt     one fare system per operator group, with a transfer-fare
                   vector from every other fare system

These carry calibrated numbers, so they are PARSED, never transcribed. A typo
in this material is indistinguishable from a modelling decision: nothing
downstream flags 1.75 mistyped as 1.57.

WHY `live_lines` AND NOT A PLAIN READ. PTfare.txt keeps every superseded fare
year in place, commented out, directly above the live one:

    ;2016
    ;    iboardfare=1.92,
    ;2020
        iboardfare=1.75,

A regex over the raw text picks up 1.92 and produces a well-formed, wrong fare
table. The cube skill's `live_lines` strips `;` to end of line, which is the
whole fix. Five fare years are present in this file and only the last is live.

WHAT COMES OUT, one .bin each, into <scen>\\input\\transit\\pt\\:

    pt_modes.bin      number, name, longname, transit flag
    pt_operators.bin  number, name, longname
    pt_waitcurves.bin curve number, breakpoint headway, resulting wait
    pt_factors.bin    one row per control, as name/value, per user class file
    pt_pulsenodes.bin node, curve number, per user class file
    pt_fares.bin      fare system, name, structure, initial boarding fare
    pt_farefromfs.bin from fare system, to fare system, transfer fare

The FILES ARE SHARED. PTsystem.txt, PTfare.txt and all four PTfactor variants
are byte-identical between the 2035 and 2050 deliveries, and 2020 ships none of
them at all, so every scenario reads the same set. That is a property of the
delivery, checked by hash, not an assumption.

Run:  python pt1_parse_support.py
"""

import os
import re
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
CUBE_SCRIPTS = r"C:\Users\kyle\.claude\skills\cube-to-transcad\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, CUBE_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import write_ffb, Field   # noqa: E402
from cube_parse import live_lines  # noqa: E402
from scenarios import SCENARIOS    # noqa: E402
from lin_parse import parse_lin    # noqa: E402

PT_DIR = (r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\input")

# The four PT factor files are one per PATH TYPE. Cube fans the transit skim
# and assignment across them with Cube Cluster, and they differ ONLY in submode
# selection, verified by diff 2026-08-12.
FACTOR_FILES = {
    "walk":    "PTfactor.txt",           # no submode restriction
    "mustcom": "PTfactor.mustcom.txt",   # mustusemode=2, commuter required
    "mustlrt": "PTfactor.mustlrt.txt",   # mustusemode=1 + delmode=2
    "onlyloc": "PTfactor.onlyloc.txt",   # delmode=1-2, local only
}

# Cube's repeat notation: `3*6.13` means three values of 6.13.
REPEAT = re.compile(r"^(\d+)\s*\*\s*(-?[\d.]+)$")
# Cube's INCLUSIVE RANGE inside a value list. `INLIST(32, '10-15,25,31-35')` in
# the vendor's own general-syntax reference is the statement of the form, and
# DELMODE is a value-list keyword (`|IKV999|`), so `delmode=1-2` means modes 1
# AND 2, not 1 minus 2 and not mode 0.
#
# Both sides must be unsigned digits. A negative literal is `-2`, which floats
# cleanly and never reaches this pattern, so honouring the range here cannot
# swallow a legitimate negative value.
RANGE = re.compile(r"^(\d+)\s*-\s*(\d+)$")


def live(text):
    """`live_lines`, with INLINE comments stripped too.

    `live_lines` skips lines that START with ';'. Cube's rule is broader: ';'
    comments to end of line wherever it appears, and this file annotates almost
    every pulse-node line -- `XWAITCURVE=105,NODES=8000,7253,5495  ;watt i80`.
    Left in place, a digit-hunting parse of the node list reads the `80` out of
    `i80` as a node number. Measured here: 48 invented node overrides across
    six imaginary nodes before this was stripped.
    """
    for line in live_lines(text):
        s = line.split(";", 1)[0].strip()
        if s:
            yield s


def expand(value_text):
    """Expand a Cube value list, honouring the n*value repeat form."""
    out = []
    for tok in value_text.split(","):
        tok = tok.strip()
        if not tok:
            continue
        m = REPEAT.match(tok)
        if m:
            out.extend([float(m.group(2))] * int(m.group(1)))
            continue
        m = RANGE.match(tok)
        if m:
            lo, hi = int(m.group(1)), int(m.group(2))
            if lo > hi:
                raise ValueError("descending range %r in a Cube value list" % tok)
            out.extend(float(v) for v in range(lo, hi + 1))
        else:
            try:
                out.append(float(tok))
            except ValueError:
                out.append(tok)
    return out


def parse_system(path):
    """modes, operators and wait curves out of PTsystem.txt."""
    text = open(path, encoding="latin-1").read()
    modes, operators, curves = [], [], []

    # A waitcrvdef's curve continues across lines as `headway-wait` pairs.
    cur_curve = None
    for line in live(text):
        low = line.lower()
        if low.startswith("mode "):
            num = int(re.search(r"number\s*=\s*(\d+)", line, re.I).group(1))
            nm = re.search(r"name\s*=\s*'([^']*)'", line, re.I)
            lng = re.search(r"longname\s*=\s*'([^']*)'", line, re.I)
            modes.append({"Number": num,
                          "Name": nm.group(1) if nm else "",
                          "LongName": lng.group(1) if lng else "",
                          # Cube separates transit modes from nontransit legs
                          # by number: 1-11 carry vehicles here, 12-15 are the
                          # generated walk / transfer / PNR legs.
                          "IsTransit": 1 if num <= 11 else 0})
            cur_curve = None
            continue
        if low.startswith("operator "):
            num = int(re.search(r"number\s*=\s*(\d+)", line, re.I).group(1))
            nm = re.search(r"name\s*=\s*'([^']*)'", line, re.I)
            lng = re.search(r"longname\s*=\s*'([^']*)'", line, re.I)
            operators.append({"Number": num,
                              "Name": nm.group(1) if nm else "",
                              "LongName": lng.group(1) if lng else ""})
            cur_curve = None
            continue
        if low.startswith("waitcrvdef"):
            cur_curve = int(re.search(r"number\s*=\s*(\d+)", line, re.I).group(1))
            line = line.split("curve=", 1)[-1] if "curve=" in low else ""
        if cur_curve is not None and line:
            for pair in re.findall(r"(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)", line):
                curves.append({"Curve": cur_curve,
                               "Headway": float(pair[0]),
                               "Wait": float(pair[1])})
    return modes, operators, curves


def parse_factor(path, label):
    """Controls, weights and pulse nodes out of one PTfactor variant."""
    text = open(path, encoding="latin-1").read()
    controls, pulses = [], []
    for line in live(text):
        # XWAITCURVE=nnn NODES=a,b,c  -- a timed-transfer override at a LIST of
        # nodes. The separator is a comma OR a space, both present here.
        #
        # THE NODE CLAUSE MUST BE CAPTURED WHOLE BEFORE TESTING IT. `nodes=` can
        # carry a RANGE rather than a list, and `3000-20000` is Cube's inclusive
        # range 3000 through 20000, not a node and not a subtraction. The file
        # uses both forms: the ranges set the DEFAULT initial and transfer wait
        # curves over all stop nodes, the lists are the timed-transfer pulses.
        #
        # A node pattern of `[\d,\s]+` stops dead at the hyphen, so the range
        # form matches as though it were the single node 3000 and the default
        # curve is silently recorded as a pulse override. Capture to end of
        # line, then reject anything containing a hyphen.
        m = re.match(r"xwaitcurve\s*=\s*(\d+)[,\s]+nodes\s*=\s*(\S.*)$",
                     line, re.I)
        if m and "-" not in m.group(2):
            curve = int(m.group(1))
            for nd in re.findall(r"\d+", m.group(2)):
                pulses.append({"Class": label, "Node": int(nd), "Curve": curve})
            continue
        m = re.match(r"([A-Za-z_]\w*)\s*(\[\d+\])?\s*=\s*(.+)$", line)
        if not m:
            continue
        name = m.group(1).upper() + (m.group(2) or "")
        # Strip any trailing qualifier: `waitfactor=2.0, nodes=3000-20000`
        raw = m.group(3).split(";")[0]
        qual = ""
        qm = re.search(r",\s*(nodes|from|to)\s*=", raw, re.I)
        if qm:
            qual = raw[qm.start():].strip(" ,")
            raw = raw[:qm.start()]
        vals = expand(raw)
        for i, v in enumerate(vals, start=1):
            controls.append({"Class": label, "Control": name,
                             "Slot": i, "Value": v if isinstance(v, float) else 0.0,
                             "Text": "" if isinstance(v, float) else str(v),
                             "Qualifier": qual})
    return controls, pulses


def parse_fare(path):
    """Fare systems and the fare-from-fare-system transfer matrix."""
    text = open(path, encoding="latin-1").read()
    fares, fromfs = [], []
    cur = None
    for line in live(text):
        m = re.match(r"faresystem\s+number\s*=\s*(\d+)", line, re.I)
        if m:
            cur = {"FareSystem": int(m.group(1)), "Name": "", "LongName": "",
                   "Structure": "", "IBoardFare": 0.0}
            fares.append(cur)
            continue
        if cur is None:
            continue
        for key, fld in (("longname", "LongName"), ("name", "Name")):
            mm = re.search(r"\b%s\s*=\s*'([^']*)'" % key, line, re.I)
            if mm and not cur[fld]:
                cur[fld] = mm.group(1)
        mm = re.search(r"structure\s*=\s*(\w+)", line, re.I)
        if mm:
            cur["Structure"] = mm.group(1).lower()
        mm = re.search(r"iboardfare\s*=\s*(-?[\d.]+)", line, re.I)
        if mm:
            cur["IBoardFare"] = float(mm.group(1))
        # FAREFROMFS READS INWARD, NOT OUTWARD, AND THE DIRECTION IS NOT
        # COSMETIC. The statement sits inside `faresystem number=N` and Cube
        # defines it as the fare charged on boarding N having come FROM system
        # i. So the block's own system is the DESTINATION of the transfer and
        # the slot index is the ORIGIN, which is the opposite of how it reads.
        #
        # An earlier version of this parser wrote the block's system as FromFS
        # and the slot as ToFS, and the table it produced was well formed and
        # wrong. The matrix is asymmetric, so the swap is worth real money: on
        # SACSIM, RT light rail (system 1) charges 1.75 to board from Yolobus
        # commuter (3) while Yolobus commuter charges 2.27 to board from RT.
        # Under the swap each pair got the other's fare.
        #
        # The bracketed index is the STARTING slot, not decoration. Every
        # SACSIM statement writes [1], but honouring it costs one line and a
        # deck that starts elsewhere would otherwise shift the whole vector.
        mm = re.search(r"farefromfs\s*\[\s*(\d+)\s*\]\s*=\s*(.+)$", line, re.I)
        if mm:
            start = int(mm.group(1))
            for i, v in enumerate(expand(mm.group(2)), start=start):
                if isinstance(v, float):
                    fromfs.append({"FromFS": i, "ToFS": cur["FareSystem"],
                                   "Fare": v})
    return fares, fromfs


def main():
    modes, operators, curves = parse_system(os.path.join(PT_DIR, "PTsystem.txt"))
    fares, fromfs = parse_fare(os.path.join(PT_DIR, "PTfare.txt"))

    controls, pulses = [], []
    for label, fn in FACTOR_FILES.items():
        c, p = parse_factor(os.path.join(PT_DIR, fn), label)
        controls.extend(c)
        pulses.extend(p)

    print("modes      : %d  (%d transit, %d nontransit)"
          % (len(modes), sum(m["IsTransit"] for m in modes),
             sum(1 - m["IsTransit"] for m in modes)))
    print("operators  : %d" % len(operators))
    print("wait curves: %d curves, %d breakpoints"
          % (len({c["Curve"] for c in curves}), len(curves)))
    print("fares      : %d systems, %d transfer-fare cells"
          % (len(fares), len(fromfs)))
    print("factors    : %d control values across %d path types"
          % (len(controls), len(FACTOR_FILES)))
    print("pulse nodes: %d overrides, %d distinct nodes"
          % (len(pulses), len({p["Node"] for p in pulses})))

    # Every fare system a deck REFERENCES must be defined. 2020 uses 1-17,
    # 2035 and 2050 use 1-19, and the file defines 20; the spare is headroom,
    # not a gap. Checking coverage this way rather than against a fixed count
    # is the point: an earlier version asserted 17 because that is what the
    # 2020 deck happened to use, and the horizon years would have tripped it.
    defined = {f["FareSystem"] for f in fares}
    for s in SCENARIOS:
        used = set()
        for r in parse_lin(s["lin_deck"]):
            try:
                used.add(int(float(r["attrs"].get("FARESYSTEM", 0))))
            except ValueError:
                pass
        missing = sorted(used - defined - {0})
        if missing:
            raise SystemExit("%s references fare systems with no definition: %s"
                             % (s["name"], missing))
        print("   %s uses %d fare systems, all defined" % (s["name"], len(used)))

    n_cells = len(fromfs)
    if n_cells != len(defined) ** 2:
        print("   NOTE: %d transfer-fare cells, not %d^2 -- some faresystem "
              "has a short farefromfs vector" % (n_cells, len(defined)))
    boards = sorted({f["IBoardFare"] for f in fares})
    print("   boarding fares present: %s" % boards)
    # Collect ALL slots per (class, control). A dict comprehension keyed on the
    # class keeps only the last slot, which is exactly how `delmode=1-2` read as
    # a single mode 2 and hid the inclusive-range bug this parser had.
    subm = {}
    for c in controls:
        if c["Control"] in ("MUSTUSEMODE", "DELMODE"):
            subm.setdefault((c["Class"], c["Control"]), []).append(int(c["Value"]))
    print("   submode selection by path type:")
    for (cls, ctl), vals in sorted(subm.items()):
        print("     %-8s %-11s modes %s" % (cls, ctl, ",".join(map(str, sorted(vals)))))

    out_dir = os.path.join(SCENARIOS[0]["scen_dir"], "input", "transit", "pt")
    for s in SCENARIOS:
        d = os.path.join(s["scen_dir"], "input", "transit", "pt")
        os.makedirs(d, exist_ok=True)
        write(d, modes, operators, curves, controls, pulses, fares, fromfs)
    print("\nwrote 7 tables into each scenario's input\\transit\\pt\\")


def write(d, modes, operators, curves, controls, pulses, fares, fromfs):
    write_ffb(os.path.join(d, "pt_modes.bin"), [
        Field("Number", "I", 1, 4, descr="Cube mode number"),
        Field("Name", "C", 5, 12, descr="Cube mode name"),
        Field("LongName", "C", 17, 40, descr="Cube mode longname"),
        Field("IsTransit", "I", 57, 4,
              descr="1 for a vehicle mode, 0 for a generated nontransit leg"),
    ], modes, description="")

    write_ffb(os.path.join(d, "pt_operators.bin"), [
        Field("Number", "I", 1, 4, descr="Cube operator number"),
        Field("Name", "C", 5, 12, descr="Cube operator name"),
        Field("LongName", "C", 17, 40, descr="Cube operator longname"),
    ], operators, description="")

    write_ffb(os.path.join(d, "pt_waitcurves.bin"), [
        Field("Curve", "I", 1, 4, descr="waitcrvdef number"),
        Field("Headway", "R", 5, 8, 2, descr="Breakpoint headway, minutes"),
        Field("Wait", "R", 13, 8, 2,
              descr="Wait at that headway, minutes. TransCAD has no wait-curve "
                    "object: evaluate this per route and bind the result."),
    ], curves, description="")

    write_ffb(os.path.join(d, "pt_factors.bin"), [
        Field("Class", "C", 1, 10, descr="Path type: walk/mustcom/mustlrt/onlyloc"),
        Field("Control", "C", 11, 20, descr="Cube control name, index kept"),
        Field("Slot", "I", 31, 4, descr="Position within a multi-value list"),
        Field("Value", "R", 35, 8, 5, descr="Numeric value"),
        Field("Text", "C", 43, 20, descr="Non-numeric value, if any"),
        Field("Qualifier", "C", 63, 40,
              descr="Trailing nodes=/from=/to= restriction, verbatim"),
    ], controls, description="")

    write_ffb(os.path.join(d, "pt_pulsenodes.bin"), [
        Field("Class", "C", 1, 10, descr="Path type the override applies to"),
        Field("Node", "I", 11, 4, descr="Node with a timed-transfer wait curve"),
        Field("Curve", "I", 15, 4, descr="waitcrvdef number to use there"),
    ], pulses, description="")

    write_ffb(os.path.join(d, "pt_fares.bin"), [
        Field("FareSystem", "I", 1, 4, descr="Cube faresystem number"),
        Field("Name", "C", 5, 12, descr="Fare system name"),
        Field("LongName", "C", 17, 40, descr="Fare system longname"),
        Field("Structure", "C", 57, 12, descr="flat / fromto / hilow"),
        Field("IBoardFare", "R", 69, 8, 4,
              descr="Initial boarding fare. Cube charges this at EVERY "
                    "boarding; a TransCAD flat route fare is charged once per "
                    "path, so the per-boarding part must come from the "
                    "transfer-fare table."),
    ], fares, description="")

    write_ffb(os.path.join(d, "pt_farefromfs.bin"), [
        Field("FromFS", "I", 1, 4,
              descr="Fare system ALIGHTED from. The slot index in FAREFROMFS."),
        Field("ToFS", "I", 5, 4,
              descr="Fare system BOARDED. The faresystem block the statement "
                    "sits in. Cube reads this vector inward, so this is the "
                    "destination of the transfer, not its origin."),
        Field("Fare", "R", 9, 8, 4,
              descr="Cube FAREFROMFS: the fare charged on boarding ToFS "
                    "having come from FromFS. For a FLAT system this is the "
                    "WHOLE fare paid at that boarding, not a surcharge."),
    ], fromfs, description="")


if __name__ == "__main__":
    main()
