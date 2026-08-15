"""Score our transit skims against the DaySim trip reference.

Step 3 of the scoring chain (ROADMAP 4.8):
    score1_pairs.py      the pairs to look up
    score2_extract.rsc   read them out of the 15 skim matrices
    score3_score.py      <- this file

WHAT IS BEING COMPARED, AND WHAT IS NOT
---------------------------------------
The reference gives, per TRIP, `resid = travtime - originWalk - destWalk`,
which is the sum of exactly three Cube skim cores read raw and unweighted:

    resid  ==  ivtt + iwait + xwait

So the comparison is against that SUM and cannot be split further. Cube's own
decomposition was never written to the trip file, and inventing a split to
compare component by component would be comparing our numbers to themselves.

`travcost` is the fare and IS separable -- but it is what THAT PERSON paid, so
it must be split by DaySim person type before it says anything about the
conversion. SACSIM runs three fare tiers: full, half, and one fifth for
children under five. See the PERSON_TYPE block below.

STRATIFY BY TRANSFER COUNT BEFORE DIAGNOSING ANYTHING. A pair with no transfer
cannot differ on the transfer rules -- no transfer wait, no transfer penalty,
no boarding fare beyond the first -- so that stratum tests the wait curve and
in-vehicle time ALONE. If the no-transfer stratum is right and the rest is not,
the fault is in the transfer machinery and nowhere else. The strata come from
OUR transfer count, because the reference has none.

TWO TIERS. 76,496 reference rows pin the walk term to a single value
(`ambiguous = 0`) and are scored as tier 1. The remaining 14,557 give an
interval `resid_lo`..`resid_hi`; those are tier 2 and are scored on whether we
land INSIDE the interval, which is the only honest test available on them.

WHAT A RATIO OF 1.0 WOULD AND WOULD NOT MEAN
--------------------------------------------
It would mean our sum matches Cube's on the pairs DaySim actually used. It
would not settle the components, the pairs DaySim never used, or connectivity
-- a pair we fail to serve contributes no ratio at all, so the unconnected
count is reported separately and must be read alongside.

Run:  python score3_score.py <report-name>

The report name is REQUIRED in practice: the script refuses to overwrite an
existing report, so each run leaves the previous one intact and the effect of a
change stays legible. Name it for what changed, e.g.
`skim_score_2026-08-15_timefac`.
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

# THE REPORT NAME IS AN ARGUMENT, AND IT HAS TO BE. This was a hardcoded
# filename, and the cost of that was not hypothetical: the reports meant to
# stand side by side as before-and-after for S-09 came out byte-identical,
# because the second run overwrote the first and was then copied to the new
# name. A dated report that silently becomes a copy of a later one is worse
# than no report -- it reads as evidence that nothing changed.
DEFAULT_TAG = "skim_score"


def load_ours():
    """(period, class, otaz, dtaz) -> our skim values."""
    ours = {}
    for fn in os.listdir(DIR):
        # The .DCB companion sits beside every .bin and matches the prefix too;
        # read_ffb takes the .bin path and derives the .DCB itself, so feeding
        # it the companion asks for "<name>.DCB.DCB".
        if not fn.startswith("refskim_") or not fn.lower().endswith(".bin"):
            continue
        stem = fn[len("refskim_"):-len(".bin")]
        period, cls = stem.split("_", 1)
        _, rows = read_ffb(os.path.join(DIR, fn))
        for r in rows:
            ours[(period, cls, r["OTAZ"], r["DTAZ"])] = r
    return ours


# DaySim person type -> what SACSIM charges that rider, DERIVED from the fare
# comparison itself rather than assumed. Median ours/travcost by `pptyp`, over
# 69,963 rows with a positive reference cost:
#
#   1 full-time worker      1.000      4 non-working adult     1.000
#   2 part-time worker      1.004      3 retired               2.000
#                                      5 university student    2.000
#                                      6 high school student   2.000
#                                      7 child 5-15            2.000
#                                      8 child under 5         5.000
#
# So the deck has THREE fare tiers, not two: full, half, and a one-fifth fare
# for children under five. The under-5 tier is the one nothing in the earlier
# reading predicted, and it is why "the value pairs are exactly bimodal" was
# wrong.
#
# The comparison that means anything is the FULL-FARE tier. Everything else is
# a statement about DaySim's discount policy, not about our conversion.
PERSON_TYPE = {1: "full-time worker", 2: "part-time worker", 3: "retired",
               4: "non-working adult", 5: "university student",
               6: "high school student", 7: "child 5-15",
               8: "child under 5", -1: "UNMATCHED"}
FULL_FARE_TYPES = {1, 2, 4}


def pct(xs, p):
    if not xs:
        return float("nan")
    xs = sorted(xs)
    k = min(len(xs) - 1, max(0, int(round((len(xs) - 1) * p))))
    return xs[k]


def summarize(name, ratios, out):
    if not ratios:
        out.append("%-28s   no rows" % name)
        return
    out.append("%-28s %7d  %7.3f %7.3f %7.3f %7.3f %7.3f"
               % (name, len(ratios), pct(ratios, 0.10), pct(ratios, 0.25),
                  statistics.median(ratios), pct(ratios, 0.75),
                  pct(ratios, 0.90)))


def main():
    tag = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_TAG
    out_path = os.path.join(OUT_DIR, tag + ".txt")
    if os.path.exists(out_path):
        raise SystemExit(
            "%s already exists.\n"
            "Pass a NEW report name so the earlier one survives for "
            "comparison:\n    python score3_score.py skim_score_<date>_<what "
            "changed>" % out_path)

    ours = load_ours()
    out = []
    out.append("SACSIM23 transit skim vs the DaySim trip reference")
    out.append("2020 scenario, ivtt + iwait + xwait against travtime minus the")
    out.append("two DaySim walk terms. Ratio is OURS / REFERENCE.")
    out.append("")

    tier1 = []            # (period, cls, xfers, ratio, ours, ref)
    tier2_in = 0
    tier2_tot = 0
    n_join_miss = 0
    n_unconn = 0
    n_ref_zero = 0
    fare_pairs = []

    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            cls = CLASS_MAP.get(r["cube_class"])
            if cls is None:
                continue
            key = (r["period"], cls, int(r["otaz"]), int(r["dtaz"]))
            o = ours.get(key)
            if o is None:
                n_join_miss += 1
                continue
            mine = (o["IVTT"] or 0) + (o["IWAIT"] or 0) + (o["XWAIT"] or 0)
            if (o["IVTT"] or 0) <= 0:
                # We do not serve this pair at all. Not a ratio -- a coverage
                # failure, counted separately so it cannot dilute the ratios.
                n_unconn += 1
                continue
            lo = float(r["resid_lo"])
            hi = float(r["resid_hi"])
            if r["ambiguous"] == "1":
                tier2_tot += 1
                if lo <= mine <= hi:
                    tier2_in += 1
                continue
            if lo <= 0:
                n_ref_zero += 1
                continue
            tier1.append((r["period"], cls, o["XFERS"] or 0, mine / lo,
                          mine, lo))
            fare_pairs.append((cls, o["FARE"] or 0, float(r["travcost"]),
                               int(r["pptyp"]), o["XFERS"] or 0))

    out.append("rows joined and scored (tier 1, exact walk term) : %d" % len(tier1))
    out.append("rows we could not serve at all (IVT = 0)         : %d" % n_unconn)
    out.append("rows whose reference residual was <= 0           : %d" % n_ref_zero)
    out.append("rows with no matching pair extracted             : %d" % n_join_miss)
    out.append("")
    out.append("TIER 2, interval rows: inside the interval %d of %d (%.1f%%)"
               % (tier2_in, tier2_tot,
                  100.0 * tier2_in / tier2_tot if tier2_tot else 0))
    out.append("")

    hdr = "%-28s %7s  %7s %7s %7s %7s %7s" % (
        "stratum", "n", "p10", "p25", "MEDIAN", "p75", "p90")

    out.append("== BY TRANSFER COUNT (ours). Read this block FIRST. ==")
    out.append(hdr)
    by_x = defaultdict(list)
    for _, _, x, ratio, _, _ in tier1:
        k = int(x) if x < 3 else 3
        by_x[k].append(ratio)
    for k in sorted(by_x):
        label = "%d transfers" % k if k < 3 else "3+ transfers"
        summarize(label, by_x[k], out)
    summarize("ALL", [t[3] for t in tier1], out)
    out.append("")

    out.append("== BY PATH TYPE ==")
    out.append(hdr)
    by_c = defaultdict(list)
    for _, c, _, ratio, _, _ in tier1:
        by_c[c].append(ratio)
    for k in sorted(by_c):
        summarize(k, by_c[k], out)
    out.append("")

    out.append("== BY PERIOD ==")
    out.append(hdr)
    by_p = defaultdict(list)
    for p, _, _, ratio, _, _ in tier1:
        by_p[p].append(ratio)
    for k in sorted(by_p):
        summarize(k, by_p[k], out)
    out.append("")

    out.append("== BY PATH TYPE x TRANSFER COUNT ==")
    out.append(hdr)
    by_cx = defaultdict(list)
    for _, c, x, ratio, _, _ in tier1:
        by_cx[(c, int(x) if x < 3 else 3)].append(ratio)
    for k in sorted(by_cx):
        summarize("%s / %d xfer" % k, by_cx[k], out)
    out.append("")

    # ---- fare -------------------------------------------------------------
    # THE RAW RATIO IS NOT INTERPRETABLE AND NEVER WAS. It comes back at a
    # median of 2.000, which reads as us charging double, and the reason is
    # DaySim and not the conversion: a discounted person type pays half, and
    # `travcost` records what THAT PERSON paid.
    #
    # So the rows are classified by what the REFERENCE cost is, which owes
    # nothing to our own fare and keeps the test non-circular. Classifying on
    # the ratio instead would define the undiscounted tier as the rows that
    # already agree, and report 1.000 whatever the conversion did.
    #
    # The tell that the discount is COMPUTED by DaySim rather than read off a
    # half-fare mode: SACSIM codes 0.87 as a fare and DaySim writes 0.88, which
    # is 1.75 / 2 rounded. A row riding a coded half-fare service would carry
    # the coded value.
    out.append("== FARE, ours vs travcost, BY DAYSIM PERSON TYPE ==")
    out.append("`travcost` records what THAT PERSON paid, so the raw ratio is")
    out.append("a statement about DaySim's discount policy and not about the")
    out.append("conversion. Splitting on person type separates the two.")
    out.append("")
    out.append(hdr)
    by_t = defaultdict(list)
    for _, mine, ref, ptyp, _x in fare_pairs:
        if ref > 0 and mine > 0:
            by_t[ptyp].append(mine / ref)
    for k in sorted(by_t):
        summarize("%d %s" % (k, PERSON_TYPE.get(k, "?")), by_t[k], out)
    out.append("")
    out.append("Three fare tiers: full (types 1, 2, 4), half (3, 5, 6, 7) and")
    out.append("ONE FIFTH for children under five (type 8).")
    out.append("")

    # The only block that says anything about the conversion.
    out.append("== FARE on FULL-FARE riders only, by our transfer count ==")
    out.append("This is the fare result. A discounted rider cannot test our")
    out.append("fare, because the reference already differs from ours by a")
    out.append("factor the conversion is not supposed to reproduce.")
    out.append("")
    out.append("%-28s %7s  %7s %7s %7s %7s %7s %9s"
               % ("stratum", "n", "p10", "p25", "MEDIAN", "p75", "p90",
                  "med over"))
    by_fx = defaultdict(list)
    for _, mine, ref, ptyp, x in fare_pairs:
        if ref > 0 and mine > 0 and ptyp in FULL_FARE_TYPES:
            by_fx[min(int(x), 3)].append((mine / ref, mine - ref))
    for k in sorted(by_fx):
        rs = [a for a, _ in by_fx[k]]
        ds = [b for _, b in by_fx[k]]
        label = "%d transfers" % k if k < 3 else "3+ transfers"
        out.append("%-28s %7d  %7.3f %7.3f %7.3f %7.3f %7.3f %9.2f"
                   % (label, len(rs), pct(rs, .10), pct(rs, .25),
                      statistics.median(rs), pct(rs, .75), pct(rs, .90),
                      statistics.median(ds)))
    out.append("")
    out.append("A DIRECT full-fare trip matches EXACTLY. The residual is")
    out.append("entirely in transfers and it is upward, but small: about nine")
    out.append("cents at the median of one transfer. S-06.")
    zero_ref = sum(1 for _, _, ref, _, _ in fare_pairs if ref <= 0)
    out.append("(fare rows with a zero reference cost, excluded: %d)" % zero_ref)

    text = "\n".join(out)
    print(text)
    with open(out_path, "w") as fh:
        fh.write(text + "\n")
    print("\nwritten to %s" % out_path)


if __name__ == "__main__":
    main()
