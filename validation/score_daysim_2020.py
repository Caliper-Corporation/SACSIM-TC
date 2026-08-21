"""Score our 2020 DaySim run against SACOG's own delivered 2020 run.

    python score_daysim_2020.py [report_tag]

WHY THIS ONE MATTERS MORE THAN THE OTHERS
-----------------------------------------
Nearly every check in this folder is INTERNAL -- it asks whether the
conversion is self-consistent. `from_client\\DaySim Outs\\` is different: it
is SACOG's own production run of the base year, and it is the ONLY set of
model outputs the delivery contains for any scenario. So this is the one
place the conversion can be scored against the source model's actual answers
rather than against its own arithmetic.

WHAT A DIFFERENCE HERE MEANS, AND WHAT IT DOES NOT
--------------------------------------------------
The random seed is fixed (1234, stated in the run log), so run-to-run noise
is not the explanation for anything below. Differences trace to INPUTS -- our
skims against Cube's -- and to shadow-price convergence, which is iterative
and need not land in the same place.

**Exact agreement is NOT the target and would be suspicious.** The skims
feeding this run are ours: converted networks, converted transit pathfinding,
a bike network built a different way. The register carries the reasons they
must differ -- S-04's cold start, S-11's route-set averaging, D-20, D-21 and
the rest. What this measures is whether those known differences stay small
where they reach behaviour.

THE TABLES SPLIT INTO TWO KINDS, AND ONLY ONE IS A TEST
-------------------------------------------------------
`_household` and `_person` are PASS-THROUGH: DaySim copies the synthetic
population it was handed. Matching row counts there confirms the seam, not
the model. `_household_day` and `_person_day` are one row per household or
person per day, so they follow the population.

`_tour` and `_trip` are the BEHAVIOUR. Those two counts, and the trip
composition below them, are the actual comparison.
"""

from __future__ import annotations

import collections
import csv
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from report_out import report_path, write_report  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PROJECT = os.path.dirname(ROOT)

OURS = os.path.join(ROOT, "scenarios", "base_2020", "output", "daysim_run")
REF = os.path.join(PROJECT, "from_client", "DaySim Outs")

PASS_THROUGH = ["_household", "_person", "_household_day", "_person_day"]
BEHAVIOUR = ["_tour", "_trip"]

# DaySim mode codes, from the delivered configuration's own numbering.
MODES = {1: "walk", 2: "bike", 3: "drive alone", 4: "shared ride 2",
         5: "shared ride 3+", 6: "transit walk-access", 7: "park and ride",
         8: "school bus", 9: "other"}


def count_rows(path):
    n = 0
    with open(path, "rb") as fh:
        for _ in fh:
            n += 1
    return n


def trip_summary(path):
    """One pass: trips by mode, plus distance and time totals.

    Weighted by `trexpfac`, because a sampled run carries the expansion
    factor there and an unweighted total would silently understate it.
    """
    by_mode = collections.Counter()
    tot = {"trips": 0.0, "dist": 0.0, "time": 0.0}
    with open(path, newline="", encoding="utf-8", errors="replace") as fh:
        rd = csv.reader(fh, delimiter="\t")
        hdr = next(rd)
        i_m, i_d = hdr.index("mode"), hdr.index("travdist")
        i_t, i_f = hdr.index("travtime"), hdr.index("trexpfac")
        for row in rd:
            if len(row) <= max(i_m, i_d, i_t, i_f):
                continue
            try:
                f = float(row[i_f])
                by_mode[int(row[i_m])] += f
                tot["trips"] += f
                tot["dist"] += float(row[i_d]) * f
                tot["time"] += float(row[i_t]) * f
            except ValueError:
                continue
    return by_mode, tot


def pct(ours, ref):
    if ref == 0:
        return "n/a"
    return "%+.2f%%" % (100.0 * (ours - ref) / ref)


def main(argv):
    out_path = report_path(HERE, "daysim_2020_score",
                           hint=" (e.g. daysim_2020_score_2026-08-21)")

    lines = ["Our 2020 DaySim run against SACOG's own 2020 run",
             "=" * 70,
             "",
             "ours      : " + OURS,
             "reference : " + REF,
             "",
             "The random seed is fixed at 1234 in both, so nothing below is",
             "run-to-run noise. Differences trace to the skims and to",
             "shadow-price convergence.",
             ""]

    missing = [t for t in PASS_THROUGH + BEHAVIOUR
               if not os.path.exists(os.path.join(OURS, t + ".tsv"))
               or not os.path.exists(os.path.join(REF, t + ".tsv"))]
    if missing:
        lines.append("MISSING: " + ", ".join(missing))
        write_report(out_path, "\n".join(lines))
        return 1

    ok = True

    lines += ["-" * 70,
              "PASS-THROUGH -- confirms the seam, not the model",
              "-" * 70]
    for t in PASS_THROUGH:
        o = count_rows(os.path.join(OURS, t + ".tsv"))
        r = count_rows(os.path.join(REF, t + ".tsv"))
        flag = "" if o == r else "   *** DIFFERS ***"
        lines.append("  %-16s ours %10d   reference %10d   %s%s"
                     % (t, o, r, pct(o, r), flag))
        if o != r:
            ok = False
    lines += ["",
              "  These four must match exactly. DaySim copies the synthetic",
              "  population it was handed, so a difference here is a seam",
              "  fault rather than a behavioural one.",
              ""]

    lines += ["-" * 70,
              "BEHAVIOUR -- this is the actual comparison",
              "-" * 70]
    for t in BEHAVIOUR:
        o = count_rows(os.path.join(OURS, t + ".tsv"))
        r = count_rows(os.path.join(REF, t + ".tsv"))
        lines.append("  %-16s ours %10d   reference %10d   %s"
                     % (t, o, r, pct(o, r)))
    lines.append("")

    o_mode, o_tot = trip_summary(os.path.join(OURS, "_trip.tsv"))
    r_mode, r_tot = trip_summary(os.path.join(REF, "_trip.tsv"))

    lines += ["-" * 70,
              "TRIPS BY MODE, expanded by trexpfac",
              "-" * 70,
              "  %-22s %14s %14s %10s %9s"
              % ("mode", "ours", "reference", "diff", "share pt")]
    for code in sorted(set(o_mode) | set(r_mode)):
        o, r = o_mode.get(code, 0.0), r_mode.get(code, 0.0)
        os_share = 100.0 * o / o_tot["trips"] if o_tot["trips"] else 0.0
        rs_share = 100.0 * r / r_tot["trips"] if r_tot["trips"] else 0.0
        lines.append("  %-22s %14.0f %14.0f %10s %+9.2f"
                     % (MODES.get(code, "mode %d" % code), o, r,
                        pct(o, r), os_share - rs_share))
    lines += ["",
              "  The last column is the SHARE difference in percentage points,",
              "  which is what mode choice is judged on. A mode that moves with",
              "  the total is not a finding; a mode whose SHARE moves is.",
              ""]

    lines += ["-" * 70,
              "TOTALS",
              "-" * 70]
    for key, label, unit in (("trips", "trips", ""),
                             ("dist", "person miles", ""),
                             ("time", "person minutes", "")):
        o, r = o_tot[key], r_tot[key]
        lines.append("  %-16s ours %16.0f   reference %16.0f   %s"
                     % (label + unit, o, r, pct(o, r)))
    for label, key in (("miles per trip", "dist"), ("minutes per trip", "time")):
        o = o_tot[key] / o_tot["trips"] if o_tot["trips"] else 0.0
        r = r_tot[key] / r_tot["trips"] if r_tot["trips"] else 0.0
        lines.append("  %-16s ours %16.3f   reference %16.3f   %s"
                     % (label, o, r, pct(o, r)))

    lines += ["",
              "=" * 70,
              "Read the per-trip averages before the totals. A total moves",
              "with the trip count; an average moves only if the trips",
              "THEMSELVES are different, which is what the skims would do."]

    write_report(out_path, "\n".join(lines))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
