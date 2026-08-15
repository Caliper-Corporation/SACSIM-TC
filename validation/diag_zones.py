"""Is the skim residual concentrated in particular places, or everywhere?

Reads the same two inputs as score3_score.py and diag_decompose.py, and asks
the question that decides whether the next investigation is a SUPPLY problem or
a PATH RULE problem:

    is the shortfall against Cube spread evenly over the region, or does it
    live in specific origins and destinations?

A residual that concentrates in a handful of zones is a connector, a stop, or a
piece of coded supply in those zones, and it is found by looking at them. One
that is uniform is the path rule, and looking at zones will never find it.

HOW TO READ IT. The between-zone spread is reported against the WITHIN-zone
spread. If zone medians vary far more than trips within a zone do, place
matters. If they vary about the same, place does not, and the apparent
variation is just the usual scatter re-labelled.

The zone lists at the end are only worth reading if the spread says place
matters. A "worst zones" list always EXISTS; that is the trap it is printed
under a condition to avoid.

Reads only.

Run:  python diag_zones.py [output-name]
"""

import csv
import os
import statistics
import sys
from collections import defaultdict

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb            # noqa: E402
from score1_pairs import CLASS_MAP  # noqa: E402

REF = r"C:\projects\SACOG\working\analysis\daysim_transit_reference.csv"
DIR = r"C:\projects\SACOG\working\analysis\score"
OUT_DIR = r"C:\projects\SACOG\converted_model\validation"

MIN_TRIPS = 30      # a zone below this has no stable median


def load_ours():
    ours = {}
    for fn in os.listdir(DIR):
        if not fn.startswith("refskim_") or not fn.lower().endswith(".bin"):
            continue
        stem = fn[len("refskim_"):-len(".bin")]
        period, cls = stem.split("_", 1)
        _, rows = read_ffb(os.path.join(DIR, fn))
        for r in rows:
            ours[(period, cls, r["OTAZ"], r["DTAZ"])] = r
    return ours


def pct(xs, p):
    xs = sorted(xs)
    k = min(len(xs) - 1, max(0, int(round((len(xs) - 1) * p))))
    return xs[k]


def main():
    tag = sys.argv[1] if len(sys.argv) > 1 else "diag_zones"
    out_path = os.path.join(OUT_DIR, tag + ".txt")

    ours = load_ours()
    out = []
    add = out.append
    add("SACSIM23 transit skim residual -- is it concentrated by ZONE?")
    add("2020, tier 1 rows. Ratio is ours / reference on ivtt + iwait + xwait.")
    add("")

    by_o = defaultdict(list)
    by_d = defaultdict(list)
    allr = []
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            cls = CLASS_MAP.get(r["cube_class"])
            if cls is None or r["ambiguous"] == "1":
                continue
            o = ours.get((r["period"], cls, int(r["otaz"]), int(r["dtaz"])))
            if o is None or (o["IVTT"] or 0) <= 0:
                continue
            lo = float(r["resid_lo"])
            if lo <= 0:
                continue
            ratio = ((o["IVTT"] or 0) + (o["IWAIT"] or 0)
                     + (o["XWAIT"] or 0)) / lo
            by_o[int(r["otaz"])].append(ratio)
            by_d[int(r["dtaz"])].append(ratio)
            allr.append(ratio)

    add("trips scored : %d" % len(allr))
    add("overall median ratio : %.3f" % statistics.median(allr))
    add("")

    add("== BETWEEN-ZONE SPREAD AGAINST WITHIN-ZONE SPREAD ==")
    add("`between` is the p10-p90 range of the ZONE MEDIANS. `within` is the")
    add("median zone's own p10-p90 range. If between is much the SMALLER, the")
    add("residual does not live in particular places and a zone list is noise.")
    add("")
    add("%-12s %7s %9s %9s %9s %9s"
        % ("end", "zones", "med", "between", "within", "ratio"))
    for name, groups in (("origin", by_o), ("destination", by_d)):
        keep = {k: v for k, v in groups.items() if len(v) >= MIN_TRIPS}
        if not keep:
            add("%-12s  no zone reaches %d trips" % (name, MIN_TRIPS))
            continue
        meds = [statistics.median(v) for v in keep.values()]
        between = pct(meds, .90) - pct(meds, .10)
        withins = [pct(v, .90) - pct(v, .10) for v in keep.values()]
        within = statistics.median(withins)
        add("%-12s %7d %9.3f %9.3f %9.3f %9.2f"
            % (name, len(keep), statistics.median(meds), between, within,
               between / within if within else float("nan")))
    add("")

    add("== HOW MUCH OF THE SHORTFALL SITS IN THE WORST ZONES ==")
    add("If a small share of origins carried most of it, fixing those places")
    add("would fix the score. This says whether that is on offer.")
    add("")
    keep = {k: v for k, v in by_o.items() if len(v) >= MIN_TRIPS}
    ranked = sorted(keep.items(), key=lambda kv: statistics.median(kv[1]))
    total = sum(len(v) for v in keep.values())
    add("%-28s %9s %9s" % ("origin zones", "trips", "share"))
    for share in (0.05, 0.10, 0.25, 0.50):
        n = max(1, int(len(ranked) * share))
        trips = sum(len(v) for _, v in ranked[:n])
        med = statistics.median(
            [x for _, v in ranked[:n] for x in v])
        add("worst %3d%% (%4d zones), median %.3f %9d %8.1f%%"
            % (int(share * 100), n, med, trips, 100.0 * trips / total))
    add("")
    add("for comparison, the BEST 25%% of origins: median %.3f"
        % statistics.median([x for _, v in ranked[-max(1, len(ranked) // 4):]
                             for x in v]))
    add("")

    add("== THE TWENTY WORST ORIGIN ZONES ==")
    add("Read this ONLY if the spread block above says place matters.")
    add("")
    add("%-10s %8s %9s %9s" % ("zone", "trips", "median", "p90"))
    for z, v in ranked[:20]:
        add("%-10d %8d %9.3f %9.3f" % (z, len(v), statistics.median(v),
                                       pct(v, .90)))

    text = "\n".join(out)
    print(text)
    with open(out_path, "w") as fh:
        fh.write(text + "\n")
    print("\nwritten to %s" % out_path)


if __name__ == "__main__":
    main()
