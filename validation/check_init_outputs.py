"""Read what `Initialization` actually produced, without TransCAD.

The first run of a converted step is the first chance to find out whether it
produced plumbing or produced nothing, and the cheapest evidence is the files
themselves. Everything here reads `.bin` tables through `ffb.py` and plain
text directly, so it needs no TransCAD and cannot disturb a session.

Checks, in the order Cube's steps 0-7 produce them:

  0  tollseg_length   one row per toll segment coded on the network, with a
                      tolled length and a free-alternative length. The toll
                      optimizer divides by the first and compares against the
                      second, so a missing segment propagates into the toll on
                      every link carrying it.
  1  the link layer   the per-period field explosion. Cube writes nine
                      networks; U-01 writes one layer with per-period fields,
                      so the field count is the evidence that happened.
  1b nine .net files  one built highway network per period.
  2  MSA matrices     nine files, fifteen cores, every cell zero. These seed
                      the successive average, so a non-zero cell here is
                      demand nobody generated.
  3  park and ride    the three raw files step 3 writes. `p_r_Nodes.dat` is
                      D-08: the deck writes it without a header and DaySim's
                      reader always consumes line 1 as one.
  4  distance skim    a full square skim with a filled diagonal.
  6/7 zonal summaries one row per zone in each.

Run:  python check_init_outputs.py [report-name]
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, r"C:\Users\kyle\.claude\skills\gisdk\scripts")
from report_out import report_path, write_report          # noqa: E402
import ffb                                                # noqa: E402

SCEN = ROOT / "scenarios" / "mtp_2035"
OUT = SCEN / "output"
PERIODS = ["h07", "h08", "h09", "md5", "h15", "h16", "h17", "ev2", "n11"]


def load(p):
    a, b = ffb.read_ffb(str(p))
    return (b, a) if hasattr(a[0], "name") else (a, b)


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024:
            return "%.1f %s" % (n, unit)
        n /= 1024.0
    return "%.1f TB" % n


def main():
    out_path = report_path(HERE, "init_outputs",
                           "  (what Initialization produced on mtp_2035)")
    L = []

    def say(s=""):
        L.append(s)

    say("Initialization outputs -- mtp_2035")
    say("=" * 72)
    say("scenario output tree: %s" % OUT)
    say()

    # ---- 0. toll segment lengths ----------------------------------------
    say("-" * 72)
    say("0. tollseg_length.bin  (Cube step 0)")
    say("-" * 72)
    ts = OUT / "networks" / "tollseg_length.bin"
    links = SCEN / "input" / "networks" / "Highway.bin"
    if not ts.exists():
        say("  MISSING -- the step did not get this far")
    else:
        rows, flds = load(ts)
        names = [f.name for f in flds]
        say("  fields : %s" % names)
        say("  rows   : %d" % len(rows))
        lrows, _ = load(links)
        net = sorted({r.get("AB TOLLID") for r in lrows
                      if r.get("AB TOLLID") not in (None, 0)})
        key = names[0]
        have = {r.get(key) for r in rows}
        missing = [s for s in net if s not in have]
        say("  toll segments on the network : %d" % len(net))
        say("  segments missing from table  : %s"
            % (missing if missing else "none"))
        for f in flds[1:]:
            vals = [r.get(f.name) for r in rows if r.get(f.name) is not None]
            if vals:
                z = sum(1 for v in vals if v == 0)
                say("  %-10s min=%.4f max=%.4f  zero on %d of %d rows"
                    % (f.name, min(vals), max(vals), z, len(vals)))
    say()

    # ---- 1. the working link layer --------------------------------------
    say("-" * 72)
    say("1. the working link layer  (Cube step 1, U-01)")
    say("-" * 72)
    wl = OUT / "networks" / "Highway.bin"
    il = SCEN / "input" / "networks" / "Highway.bin"
    if not wl.exists():
        say("  MISSING")
    else:
        wrows, wflds = load(wl)
        irows, iflds = load(il)
        say("  input  : %6d links, %4d fields, %s"
            % (len(irows), len(iflds), human(il.stat().st_size)))
        say("  working: %6d links, %4d fields, %s"
            % (len(wrows), len(wflds), human(wl.stat().st_size)))
        say("  fields added by the conversion: %d" % (len(wflds) - len(iflds)))
        wn = [f.name for f in wflds]
        import re as _re
        # _V1..._V15 needs an anchored pattern: a bare "_V1" substring test
        # counts _V1 and _V10.._V15 and misses _V2.._V9 entirely.
        vclass = _re.compile(r"_V(?:[1-9]|1[0-5])$")
        for tag, hit in (
                ("per-period volume", lambda n: n.endswith("_VOL")),
                ("per-period time", lambda n: n.endswith("_TIME")),
                ("per-period V/C", lambda n: n.endswith("_VC")),
                ("per-class volume V1..V15", lambda n: bool(vclass.search(n)))):
            say("    %-26s %d fields" % (tag, sum(1 for n in wn if hit(n))))
        say("    (expected per row: 18, 18, 18, 270 -- 9 periods x 2 "
            "directions, times 15 classes for the last)")
        # every period must be represented, or a later step reads a null field
        for per in PERIODS:
            n = sum(1 for x in wn if ("_" + per + "_") in x)
            flag = "" if n else "   <-- NONE"
            say("    %-6s %4d fields%s" % (per, n, flag))
    say()

    # ---- 1b. the nine built networks ------------------------------------
    say("-" * 72)
    say("1b. built highway networks  (nine, one per period)")
    say("-" * 72)
    for per in PERIODS:
        f = OUT / "networks" / ("hwy_" + per + ".net")
        say("  %-16s %s" % (f.name, human(f.stat().st_size) if f.exists()
                            else "MISSING"))
    say()

    # ---- 2. the MSA seed matrices ---------------------------------------
    say("-" * 72)
    say("2. MSA seed matrices  (Cube step 2, U-02)")
    say("-" * 72)
    say("  Nine files expected, fifteen cores each, every cell zero.")
    for per in PERIODS:
        f = OUT / "demand" / ("veh.avg." + per + ".mtx")
        say("  %-20s %s" % (f.name, human(f.stat().st_size) if f.exists()
                            else "MISSING"))
    say()
    say("  Core names and cell values need a TransCAD read; this only shows")
    say("  the files exist and are the same size as each other.")
    say()

    # ---- 3. park and ride ------------------------------------------------
    say("-" * 72)
    say("3. park-and-ride raw files  (Cube step 3; p_r_Nodes.dat is D-08)")
    say("-" * 72)
    for name in ("raw_parcel_pnr.txt", "p_r_Nodes.dat", "p_r_lookup.dat"):
        f = OUT / "daysim_run" / name
        if not f.exists():
            say("  %-22s MISSING" % name)
            continue
        with f.open("r", encoding="utf-8", errors="replace") as fh:
            head = [next(fh, "").rstrip(chr(10)) for _ in range(2)]
        n = sum(1 for _ in f.open("r", encoding="utf-8", errors="replace"))
        say("  %-22s %8d lines  %s" % (name, n, human(f.stat().st_size)))
        for h in head:
            if h:
                say("      | " + h[:96])
    say()

    # ---- 4. the distance skim -------------------------------------------
    say("-" * 72)
    say("4. free-flow distance skim  (Cube step 4)")
    say("-" * 72)
    f = OUT / "skims" / "skim.auto.distance.mtx"
    say("  %-28s %s" % (f.name, human(f.stat().st_size) if f.exists()
                        else "MISSING"))
    say()

    # ---- 6 / 7. zonal summaries -----------------------------------------
    say("-" * 72)
    say("6/7. zonal summaries  (Cube steps 6 and 7)")
    say("-" * 72)
    say("  Cube writes these with `print file=` as fixed-width text read back")
    say("  by COLUMN POSITION; U-04 makes them named .bin tables because both")
    say("  ends are ours. One row per zone INCLUDING zones with nothing in")
    say("  them -- a zone with no record must come back as a zero, not a gap.")
    say()
    nzone = None
    for name in ("tazhhsums.bin", "tazsumdata_15.bin"):
        f = OUT / "_summaries" / name
        if not f.exists():
            say("  %-22s MISSING" % name)
            continue
        rows, flds = load(f)
        say("  %-22s %6d rows  %s" % (name, len(rows), human(f.stat().st_size)))
        say("      fields: %s" % [x.name for x in flds])
        tazs = [r.get("TAZ") for r in rows]
        say("      TAZ    min=%s max=%s  unique=%d"
            % (min(tazs), max(tazs), len(set(tazs))))
        if nzone is None:
            nzone = len(rows)
        elif len(rows) != nzone:
            say("      <-- ROW COUNT DIFFERS from the other summary (%d)" % nzone)
        for x in flds[1:]:
            vals = [r.get(x.name) for r in rows if r.get(x.name) is not None]
            if vals:
                z = sum(1 for v in vals if v == 0)
                say("      %-9s total=%14.2f  zero on %d of %d zones"
                    % (x.name, sum(vals), z, len(vals)))
    say()

    say("=" * 72)
    say("Read this as PLUMBING evidence, not validation. A file of the right")
    say("size in the right place says the step ran and wrote; whether the")
    say("numbers match Cube is Phase 7 and needs the Cube outputs beside it.")
    write_report(out_path, chr(10).join(L))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
