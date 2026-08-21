"""Did the ENGINE drive the delay-function plugin, or did a slot read its default?

    python vdf_engine_check.py vdf_engine_mtp_2035_h07.csv [report_name]
    python vdf_engine_check.py --selftest        prove the check can FAIL

WHAT THIS ANSWERS THAT `vdf\\README.md` DOES NOT
--------------------------------------------------
The two verification layers under `vdf\\` prove the PLUGIN: layer 1 matches
`VDFValue` against the deck's own `TC[n]=` expressions on 832 grid rows, layer
2 confirms the slot order TransCAD reads. Both hand the plugin its inputs
directly.

Nothing there proves the ASSIGNMENT ENGINE hands it the same inputs.
`DelayFunction` binds its `Fields` list POSITIONALLY, and a slot that never
arrives reads as its DEFAULT rather than raising. The run then converges,
reports a healthy relative gap, and writes a loaded network computed from a
different curve. There is no symptom anywhere in our own output.

So this is the total test, on real assigned data: for every link direction,

    TC[spdcurv](t0 = fftime, vc = vol / asgncap, ramp = rampmtr)

must equal the congested `time` the assignment wrote back. The left side is
evaluated by `vdf/oracle.py`, which PARSES the three `TC[n]=` lines out of the
Cube deck rather than reimplementing them, so this compares the engine against
the source text and not against a second copy of our own constants.

HOW TO READ THE RESULT
----------------------
A correct run is EXACT, not close. The plugin returns a double, the engine
writes a double, and both sides evaluate the same expression, so the residual
is floating-point noise -- around 1e-12 relative, not 1e-3.

The failure shapes are what the per-slot breakdown is for:

  slot 3 (curve) not bound   every link evaluates as curve 1. Links whose
                             SPDCURV is 2 or 3 are wrong, curve-1 links are
                             exact, and the split is clean along SPDCURV.
  slot 4 (ramp) not bound    only metered links are wrong, and every one of
                             them is short by the additive ramp term.
  slot 2 (capacity) not      v/c is wrong everywhere, so nothing matches and
             bound           the residual grows with volume.
  slot 1 (time) not bound    every link reads the same free-flow time.

That is why the report groups by curve and by ramp flag rather than printing
one number: a single RMS hides which slot failed, and "which slot" is the whole
question.

Links that carry no volume are reported separately. They are not evidence
either way -- at v/c = 0 the three curves nearly coincide and the ramp term
vanishes -- so a run whose only agreement is on empty links has proved nothing,
and the report says so rather than averaging them in.
"""

import csv
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "vdf"))

import oracle                                            # noqa: E402
from report_out import report_path, write_report         # noqa: E402

OUT_DIR = HERE

# A relative residual above this is a real disagreement, not arithmetic noise.
# Both sides evaluate the same expression in double precision, so the honest
# threshold is a few ULP of the accumulated expression, not an engineering
# tolerance.
TOL = 1e-9


def load(path):
    rows = []
    with open(path, "r", newline="") as fh:
        for r in csv.DictReader(fh):
            try:
                rows.append({
                    "id": int(r["id"]),
                    "dir": r["dir"],
                    "fftime": float(r["fftime"]),
                    "spdcurv": int(float(r["spdcurv"])),
                    "asgncap": float(r["asgncap"]),
                    "rampmtr": int(float(r["rampmtr"])),
                    "vol": float(r["vol"]),
                    "time": float(r["time"]),
                })
            except (TypeError, ValueError) as exc:
                raise SystemExit("row %r will not parse: %s" % (r, exc))
    if not rows:
        raise SystemExit("%s has no rows" % path)
    return rows


def summarize(name, sample):
    """One line per group: count, worst relative residual, and where."""
    if not sample:
        return "  %-22s     0 links" % name
    worst = max(sample, key=lambda s: s[0])
    rel, link, side, got, want = worst
    return ("  %-22s %5d links   worst rel %.3e   link %d %s "
            "got %.6f want %.6f" % (name, len(sample), rel, link, side,
                                    got, want))


def selftest():
    """Prove the check can FAIL, by planting a fault it is supposed to catch.

    A checker that has only ever been run against correct data is not evidence
    of anything: "no disagreement" and "the comparison is broken" look
    identical from the outside. This builds a tiny export in memory -- four
    correct links, one empty, one centroid connector at the infinite-capacity
    sentinel -- plus ONE link whose curve-3 time was computed as curve 1,
    which is exactly what a slot 3 that never bound would look like. It then
    asserts that the correct rows come out EXACT and that the planted one is
    caught.
    """
    deck = oracle.parse_tc(oracle.DECK)
    tc = oracle.make_eval(deck)

    rows = []
    good = [(1, 0, 2000.0, 1800.0, 5.0),
            (2, 0, 1500.0, 2000.0, 3.0),
            (3, 1,  850.0,  400.0, 1.5),
            (3, 0,   1e9,   900.0, 0.8),
            (1, 1, 2000.0,    0.0, 4.0)]
    for i, (curv, ramp, cap, vol, ff) in enumerate(good):
        rows.append({"id": i + 1, "spdcurv": curv, "rampmtr": ramp,
                     "asgncap": cap, "vol": vol, "fftime": ff,
                     "time": tc(curv, ff, vol / cap, ramp)})
    rows.append({"id": 99, "spdcurv": 3, "rampmtr": 0, "asgncap": 850.0,
                 "vol": 1200.0, "fftime": 2.0,
                 "time": tc(1, 2.0, 1200.0 / 850.0, 0)})
    planted = 1

    loaded, caught = [], []
    for r in rows:
        want = tc(r["spdcurv"], r["fftime"], r["vol"] / r["asgncap"],
                  r["rampmtr"])
        rel = abs(r["time"] - want) / max(abs(want), 1e-9)
        if r["vol"] > 0:
            loaded.append(rel)
            if rel > TOL:
                caught.append((r["id"], rel))

    exact = [r for r in loaded if r <= TOL]
    print("self-test: %d loaded rows, %d exact, %d caught"
          % (len(loaded), len(exact), len(caught)))
    for link, rel in caught:
        print("  caught link %d at rel %.3e" % (link, rel))
    if len(caught) != planted:
        raise SystemExit("SELF-TEST FAILED: expected %d planted fault(s), "
                         "caught %d" % (planted, len(caught)))
    if len(exact) != len(loaded) - planted:
        raise SystemExit("SELF-TEST FAILED: a correct row did not come out "
                         "exact, so the tolerance or the oracle is wrong")
    print("self-test PASSED: correct rows are exact and the planted slot-3 "
          "fault is caught.")
    return 0


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if argv and argv[0] == "--selftest":
        return selftest()
    if not argv or argv[0].startswith("-"):
        raise SystemExit(__doc__.strip().split("\n\n")[1].strip())
    csv_path = argv[0]
    if not os.path.isabs(csv_path):
        csv_path = os.path.join(OUT_DIR, csv_path)
    if not os.path.exists(csv_path):
        raise SystemExit("no export at %s -- run "
                         "validation\\vdf_engine_export.rsc first" % csv_path)

    # argv[1], if given, is the report name; report_out reads sys.argv itself,
    # so shift the CSV out of the way first.
    sys.argv = [sys.argv[0]] + argv[1:]
    out_path = report_path(OUT_DIR, "vdf_engine_check",
                           hint=" (e.g. vdf_engine_mtp_2035_h07)")

    deck = oracle.parse_tc(oracle.DECK)
    tc = oracle.make_eval(deck)
    rows = load(csv_path)

    loaded, empty, zerocap = [], [], []
    by_curve = {}
    by_ramp = {0: [], 1: []}

    for r in rows:
        if r["asgncap"] <= 0:
            zerocap.append(r)
            continue
        vc = r["vol"] / r["asgncap"]
        want = tc(r["spdcurv"], r["fftime"], vc, r["rampmtr"])
        got = r["time"]
        denom = max(abs(want), 1e-9)
        rel = abs(got - want) / denom
        item = (rel, r["id"], r["dir"], got, want)
        if r["vol"] > 0:
            loaded.append(item)
            by_curve.setdefault(r["spdcurv"], []).append(item)
            by_ramp[1 if r["rampmtr"] else 0].append(item)
        else:
            empty.append(item)

    bad = [i for i in loaded if i[0] > TOL]
    worst_rel = max((i[0] for i in loaded), default=0.0)

    lines = []
    lines.append("Did the ENGINE drive the delay function?")
    lines.append("=" * 72)
    lines.append("")
    lines.append("export     : %s" % csv_path)
    lines.append("deck       : %s" % oracle.DECK)
    lines.append("tolerance  : %.0e relative" % TOL)
    lines.append("")
    lines.append("link directions      : %d" % len(rows))
    lines.append("  carrying volume    : %d   <- the only ones that prove "
                 "anything" % len(loaded))
    lines.append("  empty              : %d" % len(empty))
    lines.append("  zero capacity      : %d   (skipped; see S-25)"
                 % len(zerocap))
    lines.append("")

    if not loaded:
        lines.append("NO LINK CARRIES VOLUME. The assignment has not run on "
                     "this period, or it")
        lines.append("loaded nothing. This report proves NOTHING either way.")
        write_report(out_path, "\n".join(lines))
        return 1

    lines.append("Per SPDCURV -- a clean split here means slot 3 never bound")
    for k in sorted(by_curve):
        lines.append(summarize("curve %d" % k, by_curve[k]))
    lines.append("")
    lines.append("Per ramp-meter flag -- a clean split here means slot 4 "
                 "never bound")
    lines.append(summarize("rampmtr 0", by_ramp[0]))
    lines.append(summarize("rampmtr 1", by_ramp[1]))
    lines.append("")
    lines.append("Empty links, for completeness only -- the three curves "
                 "nearly coincide at v/c = 0")
    lines.append(summarize("vol = 0", empty))
    lines.append("")

    if not bad:
        lines.append("VERDICT: PASS")
        lines.append("")
        lines.append("Every loaded link direction reproduces the deck's own "
                     "TC expression to")
        lines.append("%.3e relative. The engine passed all five slots to the "
                     "plugin, and the" % worst_rel)
        lines.append("congested times on this network are the SACSIM curve "
                     "rather than a default.")
        rc = 0
    else:
        lines.append("VERDICT: FAIL -- %d of %d loaded link directions "
                     "disagree" % (len(bad), len(loaded)))
        lines.append("")
        lines.append("Worst relative residual %.3e. Read the two breakdowns "
                     "above before" % worst_rel)
        lines.append("anything else: a disagreement confined to one SPDCURV "
                     "value or to the")
        lines.append("metered links names the slot that failed to bind. A "
                     "disagreement spread")
        lines.append("evenly across every group is more likely a capacity or "
                     "free-flow-time")
        lines.append("field that the assignment and this export disagree "
                     "about.")
        lines.append("")
        lines.append("The twenty worst:")
        for rel, link, side, got, want in sorted(bad, reverse=True)[:20]:
            lines.append("  link %-8d %s  got %12.6f  want %12.6f  "
                         "rel %.3e" % (link, side, got, want, rel))
        rc = 1

    write_report(out_path, "\n".join(lines))
    return rc


if __name__ == "__main__":
    sys.exit(main())
