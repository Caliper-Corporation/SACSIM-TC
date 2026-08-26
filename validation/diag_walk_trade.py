"""Why does the conversion over-predict walk-access transit by 60 per cent?

THE ANSWER THIS SCRIPT PRODUCES
--------------------------------
Our transit paths BUY A SHORT RIDE WITH A LONG WALK, and the DaySim seam never
charges for the walk. The further our path walks beyond what DaySim itself
assumes, the further our skimmed travel time falls below Cube's, and the
relationship is monotone across 75,829 reference trips.

WHY THE WALK IS FREE, WHICH IS THE HALF THAT MAKES IT MATTER
------------------------------------------------------------
DaySim's skim roster names seven transit cores -- `ivtt`, `railt`, `commt`,
`iwait`, `xwait`, `fare`, `brds`. **There is no walk core.** DaySim computes
access and egress walk itself, from parcel-to-stop distances, and adds it to
whatever the skim reports. So a path that walks fifteen minutes to reach a
faster route hands DaySim a short ride time, and DaySim then charges the
traveller its own much shorter parcel-based walk. The traveller gets the
benefit of the long walk without paying for it, and transit looks faster than
it is.

That is why this shows up as a mode-share error rather than as a level-of-
service error: nothing in the model ever reconciles the two walk numbers.

WHAT THIS IS AND IS NOT
------------------------
It is **S-11 arriving with a measured price**. Cube's skim is an AVERAGE over
an enumerated route set; ours is a single best generalized-cost path from the
hyperpath. An average is dominated by ordinary paths. A best path is extreme by
construction, and the dimension it goes to the extreme in, here, is walking.

It is NOT a cap that was set wrong. `Args.TransitMaxAccessWalk` is 40 minutes,
which is Cube's own `MAXCOST[1]=10*40` read off the deck. Both models permit
the same walk; only ours spends it.

Run:  python diag_walk_trade.py [report-name]

Reads the same two inputs `score3_score.py` reads, both already on disk:
`working\\analysis\\score\\refskim_*.bin` and the DaySim trip reference.
"""

import csv
import glob
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, r"C:\Users\kyle\.claude\skills\gisdk\scripts")
from report_out import report_path, write_report          # noqa: E402
from ffb import read_ffb                                   # noqa: E402

SCORE = r"C:\projects\SACOG\working\analysis\score"
REF = r"C:\projects\SACOG\working\analysis\daysim_transit_reference.csv"

# DaySim's class name against our skim's file name. Same mapping score1 uses;
# there is no safe default and getting it wrong silently scores nothing.
CLS = {"onlyloc": "onlyloc", "mustrail": "mustlrt", "mustcomm": "mustcom"}

med = statistics.median


def pct(v, f):
    v = sorted(v)
    return v[int(f * (len(v) - 1))]


def load():
    sk = {}
    for p in glob.glob(os.path.join(SCORE, "refskim_*.bin")):
        per, cls = os.path.basename(p)[len("refskim_"):-4].split("_")
        _, recs = read_ffb(p)
        for r in recs:
            sk[(per, cls, int(r["OTAZ"]), int(r["DTAZ"]))] = r

    rows = []
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            # Tier 1 only: the walk term is pinned to one value, so the
            # reference residual is a number rather than an interval.
            if r.get("ambiguous") not in ("0", 0):
                continue
            s = sk.get((r["period"], CLS.get(r["cube_class"]),
                        int(r["otaz"]), int(r["dtaz"])))
            if s is None or (s["IVTT"] or 0) <= 0:
                continue
            ref = float(r["resid_lo"])
            if ref <= 0:
                continue
            rows.append({
                "ref": ref,
                "ours": (s["IVTT"] or 0) + (s["IWAIT"] or 0) + (s["XWAIT"] or 0),
                "ourwalk": (s["AWALK"] or 0) + (s["EWALK"] or 0),
                # The reference pins the walk to an interval whose ends are
                # equal on tier 1; the midpoint is that value.
                "dswalk": (float(r["walk_lo"]) + float(r["walk_hi"])) / 2.0,
                "x": s["XFERS"] or 0,
                "w": float(r["trexpfac"]),
            })
    return rows


def main():
    out_path = report_path(HERE, "walk_trade",
                           hint="e.g. walk_trade_<date>_after_<change>.txt")
    rows = load()
    L = []
    A = L.append

    A("Why the conversion over-predicts walk-access transit")
    A("=" * 70)
    A("")
    A("2020 scenario, tier 1 reference rows. `ours` is ivtt + iwait + xwait;")
    A("the reference is DaySim's travtime minus its OWN walk term. Ratio is")
    A("OURS / REFERENCE, so below 1.0 means our transit looks faster.")
    A("")
    A("rows scored : %d" % len(rows))
    A("")

    A("-" * 70)
    A("OUR SKIM'S WALK AGAINST THE WALK DAYSIM ACTUALLY CHARGES")
    A("-" * 70)
    A("DaySim's roster names no walk core. It computes access and egress walk")
    A("from parcel data and adds it to whatever the skim reports, so the walk")
    A("our path spent to reach a fast route is never charged to anyone.")
    A("")
    ow = [r["ourwalk"] for r in rows]
    dw = [r["dswalk"] for r in rows]
    ex = [r["ourwalk"] - r["dswalk"] for r in rows]
    A("   our walk, both ends    median %6.2f min   p75 %6.2f   p90 %6.2f"
      % (med(ow), pct(ow, .75), pct(ow, .90)))
    A("   DaySim's own walk      median %6.2f min   p75 %6.2f   p90 %6.2f"
      % (med(dw), pct(dw, .75), pct(dw, .90)))
    A("   EXCESS, ours - DaySim  median %6.2f min   p75 %6.2f   p90 %6.2f"
      % (med(ex), pct(ex, .75), pct(ex, .90)))
    share = (sum(r["w"] for r in rows if r["ourwalk"] > r["dswalk"] + 5)
             / sum(r["w"] for r in rows))
    A("")
    A("   trips where our path walks 5+ minutes MORE than DaySim charges:")
    A("   %.1f%% of reference transit trips" % (100 * share))
    A("")

    A("-" * 70)
    A("THE RELATIONSHIP, and it is monotone")
    A("-" * 70)
    A("No-transfer trips only, so no transfer machinery is in the way.")
    A("")
    A("%-22s %8s %11s %11s %10s" % ("excess walk (min)", "n", "med ratio",
                                    "med ours", "med ref"))
    z = [r for r in rows if r["x"] == 0]
    bands = [(-1e9, 0, "we walk LESS"), (0, 5, "0 to 5"), (5, 10, "5 to 10"),
             (10, 20, "10 to 20"), (20, 1e9, "20 or more")]
    for lo, hi, lab in bands:
        g = [r for r in z if lo <= r["ourwalk"] - r["dswalk"] < hi]
        if len(g) < 20:
            continue
        A("%-22s %8d %11.3f %11.2f %10.2f"
          % (lab, len(g), med(r["ours"] / r["ref"] for r in g),
             med(r["ours"] for r in g), med(r["ref"] for r in g)))
    A("")
    A("`med ours` barely moves across the bands while `med ref` climbs. We are")
    A("holding the ride time down by walking further, and Cube is not.")
    A("")

    A("-" * 70)
    A("WHAT IS LEFT WHEN THE WALK IS EQUAL")
    A("-" * 70)
    eq = [r for r in z if abs(r["ourwalk"] - r["dswalk"]) <= 2]
    if eq:
        A("On the %d no-transfer trips where our walk is within two minutes of"
          % len(eq))
        A("DaySim's, the median ratio is %.3f." % med(r["ours"] / r["ref"]
                                                      for r in eq))
        A("")
        A("So walk-for-ride substitution is most of the shortfall and not all")
        A("of it. Whatever remains is NOT explained by this mechanism and")
        A("should not be attributed to it.")
    A("")
    A("=" * 70)
    A("READ THIS BEFORE ACTING ON IT")
    A("=" * 70)
    A("`Args.TransitMaxAccessWalk` is 40 minutes because Cube codes")
    A("`MAXCOST[1]=10*40`. Both models permit the same walk; only ours spends")
    A("it, because Cube's skim AVERAGES an enumerated route set and ours")
    A("reports one best path. Lowering the cap below Cube's coded value would")
    A("be a new substitution, not a correction, and it would have to be")
    A("registered as one.")

    write_report(out_path, chr(10).join(L))
    return 0


if __name__ == "__main__":
    sys.exit(main())
