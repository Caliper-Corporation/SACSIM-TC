"""Write the O-D pairs the DaySim reference covers, one table per skim cell.

Step 1 of the scoring chain (ROADMAP 4.8):

    score1_pairs.py    <- this file: which pairs to look up
    score2_extract.rsc   read those pairs out of the 15 skim matrices
    score3_score.py      join, stratify, report

WHY A TABLE PER CELL. The reference covers 15 (period, path type) cells of the
2020 scenario, and each row names one O-D pair in one of them. A matrix read is
cheapest by ROW, so each table is sorted by origin: the extractor re-reads a row
vector only when the origin changes, rather than once per pair.

THE PATH-TYPE NAMES DIFFER ON THE TWO SIDES and there is no safe default:

    DaySim `cube_class`     our skim class     Cube factor file
    onlyloc                 onlyloc            PTfactor.onlyloc.txt
    mustrail                mustlrt            PTfactor.mustlrt.txt
    mustcomm                mustcom            PTfactor.mustcom.txt

The fourth class, the unrestricted one, has no reference: DaySim never reads
it, though Cube produces it.

WHAT THE TARGET IS. `resid_lo`..`resid_hi` is `travtime` minus the two DaySim
walk terms, which leaves the sum of exactly three Cube skim cores:

    ivtt + iwait + xwait

It is an INTERVAL rather than a number on 14,557 of 91,053 rows, where the
walk term could not be pinned to a single value. Those rows are kept and
scored as a looser second tier; `ambiguous` marks them.

`travcost` is the fare, on the undiscounted tier.

Run:  python score1_pairs.py
"""

import csv
import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import write_ffb, Field  # noqa: E402

REF = r"C:\projects\SACOG\working\analysis\daysim_transit_reference.csv"
OUT_DIR = r"C:\projects\SACOG\working\analysis\score"

# DaySim's name for the path type -> the class name our skim files use.
CLASS_MAP = {"onlyloc": "onlyloc", "mustrail": "mustlrt", "mustcomm": "mustcom"}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)

    cells = {}
    n_rows = 0
    unknown = set()
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            cls = CLASS_MAP.get(r["cube_class"])
            if cls is None:
                unknown.add(r["cube_class"])
                continue
            n_rows += 1
            cells.setdefault((r["period"], cls), set()).add(
                (int(r["otaz"]), int(r["dtaz"])))

    if unknown:
        raise SystemExit("reference names path types with no mapping: %s"
                         % sorted(unknown))

    fields = [Field("OTAZ", "I", 1, 4, descr="Origin zone"),
              Field("DTAZ", "I", 5, 4, descr="Destination zone")]

    total_pairs = 0
    print("%-6s %-9s %9s %9s" % ("period", "class", "pairs", "origins"))
    for key in sorted(cells):
        period, cls = key
        # Sorted by origin then destination: the extractor walks this in order
        # and re-reads a matrix row only when the origin changes.
        pairs = sorted(cells[key])
        rows = [{"OTAZ": o, "DTAZ": d} for o, d in pairs]
        out = os.path.join(OUT_DIR, "refpairs_%s_%s.bin" % (period, cls))
        write_ffb(out, fields, rows)
        total_pairs += len(rows)
        print("%-6s %-9s %9d %9d"
              % (period, cls, len(rows), len({o for o, _ in pairs})))

    print()
    print("reference rows mapped : %d" % n_rows)
    print("DISTINCT pairs        : %d" % total_pairs)
    print("cells                 : %d -> %s" % (len(cells), OUT_DIR))
    print()
    print("Distinct pairs is lower than reference rows because the reference")
    print("is one row per TRIP: many trips share an O-D pair in a period, and")
    print("they all read the same skim cell. The join in score3 is back onto")
    print("the trip rows, so a pair's value is compared once per trip.")


if __name__ == "__main__":
    main()
