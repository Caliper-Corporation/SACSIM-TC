"""Decompose the skim-vs-reference residual: is it additive or proportional?

Reads the SAME inputs score3_score.py reads -- the extracted skim values in
`working\\analysis\\score\\refskim_*.bin` and the DaySim trip reference -- and
asks one question the score report cannot answer:

    the shortfall against Cube, is it a CONSTANT number of minutes per trip,
    or a constant FRACTION of the trip?

That distinction decides which parameter is worth sweeping, and it costs
nothing because both inputs are already on disk.

WHY IT DECIDES ANYTHING
-----------------------
Our comparable sum is `ivtt + iwait + xwait`. On a no-transfer trip there is no
transfer wait, so the sum is `ivtt + iwait` and only two things can be short:

  * INITIAL WAIT is a per-trip quantity that barely moves with trip length. A
    shortfall in it appears as a roughly CONSTANT deficit in minutes, so the
    RATIO gets worse on short trips and approaches 1.0 on long ones.
  * IN-VEHICLE TIME scales with the trip. A shortfall in it appears as a
    roughly constant FRACTION, so the ratio is flat across trip lengths and the
    deficit in minutes grows with the trip.

The hyperpath combination factor and the initial-wait override both act on
initial wait alone. So if the deficit is proportional rather than additive,
sweeping them cannot close it however far they are pushed, and the ceiling
computed below says how far they could get.

THE CEILING IS THE POINT. Initial wait cannot go below zero and cannot exceed
the headway, so the reachable band is bounded by our own numbers whatever the
pathfinder is asked to do. If the reference sum sits above `ivtt + headway`,
the missing minutes are not wait minutes and no wait parameter will find them.

Reads only. Writes a report next to the score reports.

Run:  python diag_decompose.py [output-name]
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


def load_ours():
    """(period, class, otaz, dtaz) -> our extracted skim row."""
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
    if not xs:
        return float("nan")
    xs = sorted(xs)
    k = min(len(xs) - 1, max(0, int(round((len(xs) - 1) * p))))
    return xs[k]


def main():
    tag = sys.argv[1] if len(sys.argv) > 1 else "diag_decompose"
    out_path = os.path.join(OUT_DIR, tag + ".txt")

    ours = load_ours()
    out = []
    add = out.append

    add("SACSIM23 transit skim -- is the residual ADDITIVE or PROPORTIONAL?")
    add("2020 scenario, tier 1 rows only, NO-TRANSFER stratum unless stated.")
    add("`ours` is ivtt + iwait + xwait; `ref` is travtime minus the two")
    add("DaySim walk terms. deficit = ref - ours, in minutes.")
    add("")

    # (cls, period, xfers, ivtt, iwait, xwait, ref)
    rows = []
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            cls = CLASS_MAP.get(r["cube_class"])
            if cls is None:
                continue
            o = ours.get((r["period"], cls, int(r["otaz"]), int(r["dtaz"])))
            if o is None:
                continue
            ivtt = o["IVTT"] or 0
            if ivtt <= 0:
                continue
            if r["ambiguous"] == "1":
                continue
            ref = float(r["resid_lo"])
            if ref <= 0:
                continue
            rows.append((cls, r["period"], int(o["XFERS"] or 0), ivtt,
                         o["IWAIT"] or 0, o["XWAIT"] or 0, ref,
                         o["AWALK"] or 0, o["EWALK"] or 0, o["IVDIST"] or 0,
                         float(r["walk_lo"]), float(r["travdist"])))

    zero = [t for t in rows if t[2] == 0]
    add("tier 1 rows        : %d" % len(rows))
    add("of them 0-transfer : %d" % len(zero))
    add("")

    # ---- what our own sum is made of ---------------------------------------
    add("== WHAT OUR SUM IS MADE OF (0-transfer) ==")
    add("%-22s %8s %8s %8s %8s %8s" % ("quantity", "p10", "p25", "MEDIAN",
                                       "p75", "p90"))
    for name, idx in (("in-vehicle time", 3), ("initial wait", 4)):
        xs = [t[idx] for t in zero]
        add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
            % (name, pct(xs, .10), pct(xs, .25), statistics.median(xs),
               pct(xs, .75), pct(xs, .90)))
    xs = [t[3] + t[4] for t in zero]
    add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
        % ("our sum", pct(xs, .10), pct(xs, .25), statistics.median(xs),
           pct(xs, .75), pct(xs, .90)))
    xs = [t[6] for t in zero]
    add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
        % ("REFERENCE sum", pct(xs, .10), pct(xs, .25), statistics.median(xs),
           pct(xs, .75), pct(xs, .90)))
    xs = [t[6] - t[3] - t[4] - t[5] for t in zero]
    add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
        % ("DEFICIT (ref-ours)", pct(xs, .10), pct(xs, .25),
           statistics.median(xs), pct(xs, .75), pct(xs, .90)))
    add("")
    add("Initial wait is %.1f%% of our no-transfer sum at the median."
        % (100.0 * statistics.median([t[4] for t in zero])
           / statistics.median([t[3] + t[4] for t in zero])))
    add("")

    # ---- the discriminating test -------------------------------------------
    # Bin by REFERENCE magnitude. An additive fault holds the deficit flat in
    # minutes while the ratio climbs; a proportional one holds the ratio flat
    # while the deficit grows.
    add("== THE DISCRIMINATING TEST: deficit by trip length (0-transfer) ==")
    add("A WAIT shortfall holds `median deficit` FLAT and lets `median ratio`")
    add("climb toward 1.0. An IN-VEHICLE shortfall holds `median ratio` flat")
    add("and lets `median deficit` grow with the trip.")
    add("")
    edges = [0, 10, 15, 20, 25, 30, 40, 50, 70, 100, 10 ** 9]
    add("%-16s %8s %10s %10s %10s %10s"
        % ("ref band (min)", "n", "med ref", "med defic", "med ratio",
           "med iwait"))
    for i in range(len(edges) - 1):
        lo, hi = edges[i], edges[i + 1]
        b = [t for t in zero if lo <= t[6] < hi]
        if len(b) < 30:
            continue
        label = "%d - %d" % (lo, hi) if hi < 10 ** 9 else "%d +" % lo
        add("%-16s %8d %10.2f %10.2f %10.3f %10.2f"
            % (label, len(b),
               statistics.median([t[6] for t in b]),
               statistics.median([t[6] - t[3] - t[4] - t[5] for t in b]),
               statistics.median([(t[3] + t[4] + t[5]) / t[6] for t in b]),
               statistics.median([t[4] for t in b])))
    add("")

    # ---- the ceiling --------------------------------------------------------
    # Every wait parameter available acts on initial wait alone. Initial wait
    # cannot be negative, so the most any of them can add is bounded by the
    # deficit itself; what matters is how much of the deficit sits BEYOND any
    # plausible wait. Report the share of rows whose deficit already exceeds
    # our whole initial wait, i.e. rows that would still be short if initial
    # wait were DOUBLED.
    add("== THE CEILING: how far can a wait parameter reach? ==")
    add("Every knob under review (the hyperpath combination factor, the")
    add("initial-wait override) moves INITIAL WAIT and nothing else.")
    add("")
    for name, sub in (("0 transfers", zero), ("ALL tier 1", rows)):
        n = len(sub)
        if not n:
            continue
        d = [t[6] - t[3] - t[4] - t[5] for t in sub]
        iw = [t[4] for t in sub]
        beyond_double = sum(1 for k in range(n) if d[k] > iw[k])
        beyond_triple = sum(1 for k in range(n) if d[k] > 2 * iw[k])
        already_over = sum(1 for k in range(n) if d[k] <= 0)
        add("%-14s n %6d" % (name, n))
        add("    already at or above the reference        : %6d  (%.1f%%)"
            % (already_over, 100.0 * already_over / n))
        add("    still short if initial wait were DOUBLED : %6d  (%.1f%%)"
            % (beyond_double, 100.0 * beyond_double / n))
        add("    still short if initial wait were TRIPLED : %6d  (%.1f%%)"
            % (beyond_triple, 100.0 * beyond_triple / n))
        # The median ratio reachable if initial wait alone were scaled to
        # whatever value closes each row, capped at the headway-free bound of
        # simply doubling it. This is an upper bound on the sweep, not a target.
        r_now = [(t[3] + t[4] + t[5]) / t[6] for t in sub]
        r_dbl = [(t[3] + 2 * t[4] + t[5]) / t[6] for t in sub]
        add("    median ratio now                         : %6.3f"
            % statistics.median(r_now))
        add("    median ratio with initial wait DOUBLED   : %6.3f"
            % statistics.median(r_dbl))
        add("")

    # ---- what the compared sum cannot see ----------------------------------
    # The reference substitutes DaySim's OWN walk terms for Cube's, so walk is
    # absent from both sides of the comparison. A path that walks a long way to
    # a faster ride therefore scores as a SHORT trip. These blocks are the only
    # view of that, and they are why the walk cores are extracted at all.
    add("== WHAT THE COMPARED SUM CANNOT SEE: WALK (0-transfer) ==")
    add("`our walk` is access + egress walk out of our own skim. `DaySim walk`")
    add("is the term the reference subtracted, from DaySim's own parcel data.")
    add("The two are not the same quantity, so read the MAGNITUDES, not a ratio.")
    add("")
    add("%-22s %8s %8s %8s %8s %8s" % ("quantity", "p10", "p25", "MEDIAN",
                                       "p75", "p90"))
    for name, f in (("our access walk", lambda t: t[7]),
                    ("our egress walk", lambda t: t[8]),
                    ("our walk, both ends", lambda t: t[7] + t[8]),
                    ("DaySim walk term", lambda t: t[10])):
        xs = [f(t) for t in zero]
        add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
            % (name, pct(xs, .10), pct(xs, .25), statistics.median(xs),
               pct(xs, .75), pct(xs, .90)))
    add("")

    add("== DEFICIT AGAINST OUR OWN WALK (0-transfer) ==")
    add("If we are buying a short ride with a long walk, the deficit rises")
    add("with our walk. If walk is irrelevant to it, these rows are flat.")
    add("")
    wedges = [0, 5, 10, 15, 20, 30, 40, 10 ** 9]
    add("%-16s %8s %10s %10s %10s %10s"
        % ("our walk (min)", "n", "med ref", "med ours", "med defic",
           "med ratio"))
    for i in range(len(wedges) - 1):
        lo, hi = wedges[i], wedges[i + 1]
        b = [t for t in zero if lo <= t[7] + t[8] < hi]
        if len(b) < 30:
            continue
        label = "%d - %d" % (lo, hi) if hi < 10 ** 9 else "%d +" % lo
        add("%-16s %8d %10.2f %10.2f %10.2f %10.3f"
            % (label, len(b),
               statistics.median([t[6] for t in b]),
               statistics.median([t[3] + t[4] + t[5] for t in b]),
               statistics.median([t[6] - t[3] - t[4] - t[5] for t in b]),
               statistics.median([(t[3] + t[4] + t[5]) / t[6] for t in b])))
    add("")

    # ---- in-vehicle speed ---------------------------------------------------
    # Distance over time is the check on whether a short in-vehicle time means
    # a short RIDE or an impossibly fast one. A local bus that averages 40 mph
    # is a link-time fault; one that averages 13 mph is simply a short ride.
    add("== IN-VEHICLE SPEED, distance over time (0-transfer) ==")
    add("The check on whether a short in-vehicle time is a short ride or a")
    add("fast one. A local bus averages roughly 10-15 mph door to door.")
    add("")
    add("%-22s %8s %8s %8s %8s %8s" % ("quantity", "p10", "p25", "MEDIAN",
                                       "p75", "p90"))
    for name, f in (("in-vehicle miles", lambda t: t[9]),
                    ("mph", lambda t: 60.0 * t[9] / t[3])):
        xs = [f(t) for t in zero if t[3] > 0]
        add("%-22s %8.2f %8.2f %8.2f %8.2f %8.2f"
            % (name, pct(xs, .10), pct(xs, .25), statistics.median(xs),
               pct(xs, .75), pct(xs, .90)))
    add("")
    add("by reference band:")
    add("%-16s %8s %10s %10s %10s %10s"
        % ("ref band (min)", "n", "med miles", "med mph", "med ivtt",
           "med walk"))
    for i in range(len(edges) - 1):
        lo, hi = edges[i], edges[i + 1]
        b = [t for t in zero if lo <= t[6] < hi and t[3] > 0]
        if len(b) < 30:
            continue
        label = "%d - %d" % (lo, hi) if hi < 10 ** 9 else "%d +" % lo
        add("%-16s %8d %10.2f %10.2f %10.2f %10.2f"
            % (label, len(b),
               statistics.median([t[9] for t in b]),
               statistics.median([60.0 * t[9] / t[3] for t in b]),
               statistics.median([t[3] for t in b]),
               statistics.median([t[7] + t[8] for t in b])))
    add("")

    # ---- the alternatives test ---------------------------------------------
    # Cube's TIMEA / IWAITA / XWAITA are AVERAGE SKIMS: "because multiple routes
    # might connect zone pairs, average skims weighting each route according to
    # its probability of use" (Bentley PT theory). So Cube reports a
    # probability-weighted mean over every route inside its spread band, which
    # is at or above the best route, while a pathfinder skim reports the
    # hyperpath. The more alternatives a pair has, the further Cube's mean sits
    # above the minimum.
    #
    # That predicts something the length gradient alone does not: AT THE SAME
    # TRIP LENGTH, the path type with the most alternatives should be the worst.
    # `onlyloc` admits every local route; `mustlrt` and `mustcom` restrict to a
    # handful of rail and commuter services. Length is controlled for by
    # comparing within a band, which matters because the restricted path types
    # carry the LONGER trips and length pushes the other way.
    add("== THE ALTERNATIVES TEST: path type within a length band ==")
    add("Cube's skims are probability-weighted averages over every route in")
    add("its spread band; ours is a hyperpath. The more alternatives a pair")
    add("has, the higher Cube's average sits above the best route.")
    add("`onlyloc` admits every local route. `mustlrt` and `mustcom` admit a")
    add("handful. If that is the mechanism, onlyloc is WORSE at equal length.")
    add("")
    add("%-16s %10s %10s %10s"
        % ("ref band (min)", "onlyloc", "mustlrt", "mustcom"))
    for i in range(len(edges) - 1):
        lo, hi = edges[i], edges[i + 1]
        cells = []
        for c in ("onlyloc", "mustlrt", "mustcom"):
            b = [t for t in zero if lo <= t[6] < hi and t[0] == c]
            cells.append("%.3f (%d)" % (statistics.median(
                [(t[3] + t[4] + t[5]) / t[6] for t in b]), len(b))
                if len(b) >= 30 else "--")
        if all(x == "--" for x in cells):
            continue
        label = "%d - %d" % (lo, hi) if hi < 10 ** 9 else "%d +" % lo
        add("%-16s %10s %10s %10s" % (label, cells[0], cells[1], cells[2]))
    add("")

    # ---- does our path physically COVER the trip? --------------------------
    # The independent check on S-11. Everything above says our in-vehicle TIME
    # is short; this asks whether our in-vehicle DISTANCE is short too, and
    # against a yardstick that owes nothing to our own skim.
    #
    # `travdist` on a DaySim trip record is the HOV2 AUTO skim -- the road
    # distance for the same O-D pair. It is emphatically NOT a transit
    # distance and must never be compared to one as though it were, but that
    # is exactly what makes it the right DENOMINATOR here: it is an
    # independent measure of how far apart the two ends are.
    #
    # Coverage = (our in-vehicle miles + our walk miles) / auto miles, with
    # walk converted at Cube's own four miles an hour. Two readings, and they
    # point at completely different next steps:
    #
    #   coverage AT OR ABOVE 1  our path spans the O-D and then some, which is
    #                           normal -- transit is less direct than driving.
    #                           The short in-vehicle time is then about WHICH
    #                           route, not about failing to make the trip, and
    #                           S-11 stands as the explanation.
    #   coverage WELL BELOW 1   our path does not physically get there. That
    #                           would be a supply or connectivity fault and
    #                           S-11 would not be the whole story.
    add("== DOES OUR PATH COVER THE TRIP? The independent check on S-11 ==")
    add("`auto miles` is DaySim's travdist, the HOV2 AUTO skim -- an")
    add("independent road distance for the same O-D pair, used here ONLY as a")
    add("denominator. Walk miles are our walk minutes at Cube's 4 mph.")
    add("Coverage at or above 1.0 means our path spans the O-D; transit is")
    add("less direct than driving, so slightly above is the expected reading.")
    add("")
    add("%-16s %8s %10s %10s %10s %10s"
        % ("ref band (min)", "n", "auto mi", "our ivt mi", "our walk mi",
           "COVERAGE"))
    zero_d = [t for t in zero if t[11] > 0]
    for i in range(len(edges) - 1):
        lo, hi = edges[i], edges[i + 1]
        b = [t for t in zero_d if lo <= t[6] < hi]
        if len(b) < 30:
            continue
        label = "%d - %d" % (lo, hi) if hi < 10 ** 9 else "%d +" % lo
        add("%-16s %8d %10.2f %10.2f %10.2f %10.3f"
            % (label, len(b),
               statistics.median([t[11] for t in b]),
               statistics.median([t[9] for t in b]),
               statistics.median([(t[7] + t[8]) / 15.0 for t in b]),
               statistics.median([(t[9] + (t[7] + t[8]) / 15.0) / t[11]
                                  for t in b])))
    cov = [(t[9] + (t[7] + t[8]) / 15.0) / t[11] for t in zero_d]
    add("")
    add("ALL 0-transfer, n %d: p10 %.3f  p25 %.3f  MEDIAN %.3f  p75 %.3f  p90 %.3f"
        % (len(cov), pct(cov, .10), pct(cov, .25), statistics.median(cov),
           pct(cov, .75), pct(cov, .90)))
    add("trips covering LESS than 80%% of the auto distance: %d (%.1f%%)"
        % (sum(1 for c in cov if c < 0.8),
           100.0 * sum(1 for c in cov if c < 0.8) / len(cov)))
    add("")

    # ---- is initial wait quantised? ----------------------------------------
    # A combination factor near zero shows up as wait values sitting exactly on
    # single-route curve points rather than spread between them.
    add("== IS OUR INITIAL WAIT QUANTISED? ==")
    add("A LOW combination factor combines almost nothing, so wait lands on")
    add("single-route curve points. A high one spreads it between them.")
    add("")
    hist = defaultdict(int)
    for t in zero:
        hist[round(t[4], 2)] += 1
    top = sorted(hist.items(), key=lambda kv: -kv[1])[:12]
    covered = sum(c for _, c in top)
    add("%-12s %10s %8s" % ("iwait", "n", "share"))
    for v, c in top:
        add("%-12.2f %10d %7.1f%%" % (v, c, 100.0 * c / len(zero)))
    add("the 12 commonest values cover %.1f%% of no-transfer rows"
        % (100.0 * covered / len(zero)))
    add("distinct values: %d" % len(hist))

    text = "\n".join(out)
    print(text)
    with open(out_path, "w") as fh:
        fh.write(text + "\n")
    print("\nwritten to %s" % out_path)


if __name__ == "__main__":
    main()
