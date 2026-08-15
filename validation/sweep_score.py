"""Score every case of a one-cell calibration sweep against the reference.

TEMPORARY MEASUREMENT CODE, the Python half of sweep_walk.rsc. Deleted with it
once the question is settled.

Reads `working\\analysis\\sweep\\refskim_<tag>.bin`, joins each to the DaySim
trip reference on the swept cell, and prints one line per case so the cases can
be read against each other rather than one at a time.

The columns are chosen to separate the two things a walk parameter moves: what
the score SEES (`ratio`, on `ivtt + iwait + xwait`) and what it CANNOT see
(`walk`, the access-plus-egress time out of our own skim). A change that
improves the ratio by walking less is a real improvement; one that improves it
while walking the same distance is something else.

Run:  python sweep_score.py <period> <class> [tag ...]
      python sweep_score.py md6 onlyloc
"""

import csv
import os
import statistics
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb            # noqa: E402
from score1_pairs import CLASS_MAP  # noqa: E402

REF = r"C:\projects\SACOG\working\analysis\daysim_transit_reference.csv"
SWEEP = r"C:\projects\SACOG\working\analysis\sweep"


def pct(xs, p):
    if not xs:
        return float("nan")
    xs = sorted(xs)
    k = min(len(xs) - 1, max(0, int(round((len(xs) - 1) * p))))
    return xs[k]


def load_reference(period, cls):
    """(otaz, dtaz) -> list of reference residuals on this cell, tier 1 only."""
    ref = {}
    for r in csv.DictReader(open(REF, newline="")):
        if CLASS_MAP.get(r["cube_class"]) != cls or r["period"] != period:
            continue
        if r["ambiguous"] == "1":
            continue
        lo = float(r["resid_lo"])
        if lo <= 0:
            continue
        ref.setdefault((int(r["otaz"]), int(r["dtaz"])), []).append(lo)
    return ref


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    period, cls = sys.argv[1], sys.argv[2]
    tags = sys.argv[3:]
    if not tags:
        tags = sorted(f[len("refskim_"):-len(".bin")]
                      for f in os.listdir(SWEEP)
                      if f.startswith("refskim_") and f.endswith(".bin"))

    ref = load_reference(period, cls)

    print("one-cell sweep, %s / %s -- %d reference O-D pairs, tier 1"
          % (period, cls, len(ref)))
    print("`ratio` is ours / reference on ivtt + iwait + xwait, the compared")
    print("sum. `walk` is access + egress out of our own skim, which the")
    print("compared sum CANNOT see. Read the two together.")
    print()
    print("%-8s %7s %8s %8s %8s %8s %8s %8s %8s"
          % ("case", "n", "MEDIAN", "p25", "p75", "med ivtt", "med iwt",
             "med walk", "p90 walk"))

    for tag in tags:
        path = os.path.join(SWEEP, "refskim_%s.bin" % tag)
        if not os.path.exists(path):
            print("%-8s   (no file)" % tag)
            continue
        _, rows = read_ffb(path)
        ratios, ivtt, iwait, walk = [], [], [], []
        for r in rows:
            iv = r["IVTT"] or 0
            if iv <= 0:
                continue
            hits = ref.get((r["OTAZ"], r["DTAZ"]))
            if not hits:
                continue
            mine = iv + (r["IWAIT"] or 0) + (r["XWAIT"] or 0)
            w = (r["AWALK"] or 0) + (r["EWALK"] or 0)
            # One entry per TRIP, matching how score3 joins: several trips can
            # share an O-D pair and each reads the same cell.
            for lo in hits:
                ratios.append(mine / lo)
                ivtt.append(iv)
                iwait.append(r["IWAIT"] or 0)
                walk.append(w)
        if not ratios:
            print("%-8s   (no joined rows)" % tag)
            continue
        print("%-8s %7d %8.3f %8.3f %8.3f %8.2f %8.2f %8.2f %8.2f"
              % (tag, len(ratios), statistics.median(ratios),
                 pct(ratios, .25), pct(ratios, .75),
                 statistics.median(ivtt), statistics.median(iwait),
                 statistics.median(walk), pct(walk, .90)))


if __name__ == "__main__":
    main()
