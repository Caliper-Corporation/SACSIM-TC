"""Read what DaySim produced, without TransCAD.

The pipeline test asks one question -- does the chain execute end to end --
so these checks are about STRUCTURE and PLUMBING, not about numbers. A
sampled run's numbers mean nothing (U-15); what it can prove is that every
file the next step reads exists, has the right shape, and carries the
expansion factor that makes a sample usable.

Checks:

  1  the six runs      DaySim is launched once per work/school pass plus once
                       for trips. At ShadowPriceIters = N that is N+1 wkscloc
                       runs and one trips run. Each leaves an .err.txt, and a
                       NON-EMPTY one is a failure even if a later run passed.
  2  shadow prices     one shadow_prices_<n>.txt per pass, plus the _save
                       copies the trips run restores from.
  3  _trip.tsv         the file the whole downstream chain reads. Checks it
                       exists, has a header, and reports the row count.
  4  trexpfac          THE sampling check. DaySimOutputs writes the expansion
                       factor into the trip records, so at a 1-in-20 sample
                       every trip should carry 20. At full population it is 1.
                       A sampled run whose factor is 1 would silently
                       understate demand by the sample rate.
  5  the other outputs _person, _household, _tour, _person_day,
                       _household_day: written by DaySim, read by nothing in
                       the converted scope, but their presence says the run
                       completed rather than stopped early.

Run:  python check_daysim_outputs.py [report-name]
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
from report_out import report_path, write_report          # noqa: E402

RUN = ROOT / "scenarios" / "mtp_2035" / "output" / "daysim_run"


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024:
            return "%.1f %s" % (n, unit)
        n /= 1024.0
    return "%.1f TB" % n


def main():
    out_path = report_path(HERE, "daysim_outputs",
                           "  (what the DaySim seam produced)")
    L = []

    def say(s=""):
        L.append(s)

    say("DaySim outputs -- mtp_2035, pipeline test scenario")
    say("=" * 72)
    say("run folder: %s" % RUN)
    say()
    say("A SAMPLED RUN IS NOT A VALIDATION RUN (U-15). Everything below is")
    say("about shape and plumbing; none of it says a number is right.")
    say()

    # ---- 1. the runs and their error files -------------------------------
    say("-" * 72)
    say("1. the DaySim invocations")
    say("-" * 72)
    errs = sorted(RUN.glob("daysim.*.err.txt"))
    if not errs:
        say("  no run logs at all -- DaySim was never launched")
    for e in errs:
        n = e.stat().st_size
        tag = e.name[len("daysim."):-len(".err.txt")]
        verdict = "clean" if n == 0 else "*** %d bytes, FAILED ***" % n
        say("  %-16s %s" % (tag, verdict))
        if n:
            first = e.open("r", errors="replace").read().strip().splitlines()
            for line in first[:3]:
                say("      | " + line[:100])
    say()

    # ---- 2. shadow prices ------------------------------------------------
    say("-" * 72)
    say("2. shadow prices")
    say("-" * 72)
    w = RUN / "working"
    for pat in ("shadow_prices*.txt", "park_and_ride_shadow_prices*.txt"):
        for f in sorted(w.glob(pat)):
            say("  %-44s %s" % (f.name, human(f.stat().st_size)))
    say()

    # ---- 3/4. the trip file and the expansion factor ---------------------
    say("-" * 72)
    say("3/4. _trip.tsv and the sample expansion factor")
    say("-" * 72)
    trip = RUN / "_trip.tsv"
    if not trip.exists():
        say("  _trip.tsv MISSING -- the trips run did not finish")
    else:
        with trip.open("r", errors="replace") as fh:
            header = fh.readline().rstrip("\n").split("\t")
            rows = 0
            fac = {}
            idx = header.index("trexpfac") if "trexpfac" in header else None
            for line in fh:
                rows += 1
                if idx is not None:
                    parts = line.rstrip("\n").split("\t")
                    if len(parts) > idx:
                        fac[parts[idx]] = fac.get(parts[idx], 0) + 1
        say("  _trip.tsv          %s, %d trip records" % (
            human(trip.stat().st_size), rows))
        say("  columns            %d, first few: %s" % (
            len(header), ", ".join(header[:8])))
        if idx is None:
            say("  trexpfac           *** COLUMN ABSENT ***")
        else:
            say("  trexpfac values    %s" % dict(sorted(
                fac.items(), key=lambda kv: -kv[1])[:5]))
            say("      At a 1-in-N sample every record should carry N. A")
            say("      sampled run reporting 1 would understate demand by N.")
    say()

    # ---- 5. the rest -----------------------------------------------------
    say("-" * 72)
    say("5. the other DaySim outputs")
    say("-" * 72)
    for name in ("_person.tsv", "_household.tsv", "_tour.tsv",
                 "_person_day.tsv", "_household_day.tsv"):
        f = RUN / name
        say("  %-22s %s" % (name, human(f.stat().st_size) if f.exists()
                            else "MISSING"))
    say()
    say("=" * 72)
    write_report(out_path, chr(10).join(L))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
