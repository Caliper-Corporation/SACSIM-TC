"""Trips, person-minutes and person-miles by mode, straight off DaySim's `_trip.tsv`.

    python score_trip_totals.py <scenario> [report_name]

    e.g. python score_trip_totals.py mtp_2035

WHY THIS EXISTS
---------------
`persontripslog.txt` counts trips by mode and APPENDS one block per feedback
iteration, so trip COUNTS compare across iterations for free. Travel TIME does
not appear in it at all, and the only place it exists is `_trip.tsv`, which
each iteration overwrites.

That cost a measurement. S-04's standing acceptance test names two quantities
-- the transit trip count and person MINUTES -- and when feedback iteration 2
finished on 2026-08-22 only the first could be computed, because iteration 1's
trip file was already gone. The register records the loss.

So: run this after every DaySim, before the next iteration overwrites the
file. The report is dated and refuses to overwrite, so a series of them is a
per-iteration record that survives the runs.

WHAT IT MEASURES, AND THE ONE THING TO BE CAREFUL OF
------------------------------------------------------
Every row of `_trip.tsv` is one modelled trip carrying an expansion factor
(`trexpfac`), so all three totals are weighted by it. Reporting an unweighted
count would be wrong on any sampled run and would silently agree with the
weighted one at a sampling rate of 1, which is what this delivery uses --
exactly the kind of agreement that hides a defect until a scenario changes.

`travtime` is minutes and `travdist` is miles, both per trip and both already
whole-trip rather than per-leg.
"""

import io
import os
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

from report_out import report_path, write_report          # noqa: E402

# DaySim's mode enumeration, confirmed against DSO Auto Trips By Period, which
# selects `mode = 3 or 4 or 5` as the vehicle trips.
MODES = {1: "walk", 2: "bike", 3: "SOV", 4: "HOV2", 5: "HOV3+",
         6: "transit", 7: "park and ride", 8: "school bus", 9: "TNC / other"}
AUTO = {3, 4, 5}


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    positional = [a for a in argv if not a.startswith("-")]
    if not positional:
        raise SystemExit("usage: score_trip_totals.py <scenario> [report_name]")
    scenario = positional[0]

    trips = os.path.join(ROOT, "scenarios", scenario, "output", "daysim_run",
                         "_trip.tsv")
    if not os.path.exists(trips):
        raise SystemExit("no trip file at %s -- DaySim has not run on %s"
                         % (trips, scenario))

    sys.argv = [sys.argv[0]] + positional[1:]
    out_path = report_path(HERE, "trip_totals_%s" % scenario)

    n_rows = 0
    cnt = defaultdict(float)
    mins = defaultdict(float)
    mils = defaultdict(float)

    with io.open(trips, encoding="utf-8", errors="replace") as fh:
        header = fh.readline().rstrip("\n").split("\t")
        idx = {name: i for i, name in enumerate(header)}
        for col in ("mode", "travtime", "travdist", "trexpfac"):
            if col not in idx:
                raise SystemExit("the trip file has no '%s' column; it "
                                 "carries %d columns beginning %s"
                                 % (col, len(header), ", ".join(header[:6])))
        im, it, id_, ie = (idx["mode"], idx["travtime"], idx["travdist"],
                           idx["trexpfac"])
        for line in fh:
            p = line.rstrip("\n").split("\t")
            if len(p) <= ie:
                continue
            n_rows += 1
            try:
                m = int(float(p[im]))
                f = float(p[ie])
                cnt[m] += f
                mins[m] += float(p[it]) * f
                mils[m] += float(p[id_]) * f
            except ValueError:
                continue

    tot_c = sum(cnt.values())
    tot_m = sum(mins.values())
    tot_d = sum(mils.values())
    if tot_c <= 0:
        raise SystemExit("the trip file parsed to zero weighted trips")

    L = []
    L.append("DaySim trip totals by mode -- %s" % scenario)
    L.append("=" * 72)
    L.append("")
    L.append("trip file : %s" % trips)
    L.append("rows read : %d   (weighted by trexpfac)" % n_rows)
    L.append("")
    L.append("%-14s %14s %16s %16s %9s %9s"
             % ("mode", "trips", "person-min", "person-mi", "min/trip",
                "mi/trip"))
    for m in sorted(set(cnt)):
        c = cnt[m]
        L.append("%-14s %14.0f %16.0f %16.0f %9.2f %9.2f"
                 % (MODES.get(m, "mode %d" % m), c, mins[m], mils[m],
                    mins[m] / c if c else 0, mils[m] / c if c else 0))

    ac = sum(cnt[m] for m in AUTO)
    am = sum(mins[m] for m in AUTO)
    ad = sum(mils[m] for m in AUTO)
    L.append("")
    L.append("%-14s %14.0f %16.0f %16.0f %9.2f %9.2f"
             % ("AUTO 3/4/5", ac, am, ad, am / ac if ac else 0,
                ad / ac if ac else 0))
    L.append("%-14s %14.0f %16.0f %16.0f %9.2f %9.2f"
             % ("non-auto", tot_c - ac, tot_m - am, tot_d - ad,
                (tot_m - am) / (tot_c - ac) if tot_c > ac else 0,
                (tot_d - ad) / (tot_c - ac) if tot_c > ac else 0))
    L.append("%-14s %14.0f %16.0f %16.0f %9.2f %9.2f"
             % ("TOTAL", tot_c, tot_m, tot_d, tot_m / tot_c, tot_d / tot_c))
    L.append("")
    L.append("auto share of trips : %.3f%%" % (ac / tot_c * 100))
    L.append("")
    L.append("Compare two of these across feedback iterations. The trip file "
             "is overwritten by")
    L.append("each iteration, so a report that was not taken cannot be taken "
             "later.")

    write_report(out_path, "\n".join(L))
    return 0


if __name__ == "__main__":
    sys.exit(main())
