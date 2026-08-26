"""Did the ENGINE drive the delay-function plugin, or did a slot read its default?

    python vdf_engine_check.py [scenario] [period] [report_name]
    python vdf_engine_check.py --selftest        prove the check can FAIL

    defaults: mtp_2035 h07

WHAT THIS ANSWERS THAT `vdf\\README.md` DOES NOT
--------------------------------------------------
The two verification layers under `vdf\\` prove the PLUGIN: layer 1 matches
`VDFValue` against the deck's own `TC[n]=` expressions on 832 grid rows, layer
2 confirms the slot order a live TransCAD reads. Both hand the plugin its
inputs directly.

Nothing there proves the ASSIGNMENT ENGINE hands it the same inputs.
`DelayFunction` binds its `Fields` list POSITIONALLY, and a slot that never
arrives reads as its DEFAULT rather than raising. The run then converges,
reports a healthy relative gap, and writes a loaded network computed from a
different curve. There is no symptom anywhere in our own output.

So this is the total test, on real assigned data: for every link direction,

    TC[spdcurv](t0 = AB_T0, vc = vol / asgncap, ramp = rampmtr)

must equal the congested `time` the assignment wrote back. The left side is
evaluated by `vdf/oracle.py`, which PARSES the three `TC[n]=` lines out of the
Cube deck rather than reimplementing them, so this compares the engine against
the source text and not against a second copy of our own constants.

IT READS THE NETWORK DIRECTLY, AND THAT IS NOT AN OPTIMISATION
---------------------------------------------------------------
The first version of this check exported the six fields to CSV from GISDK and
read that. It reported FAIL on a correct network: 29,828 of 31,101 loaded link
directions "disagreed", worst residual 1.97e-04 relative.

All of it was the export. GISDK's `String()` writes a double to six decimal
places, and `t0` on a short link is 0.00954, so the rounding lands in the
fourth significant figure and the curve multiplies it by up to ten near
capacity. Worst absolute residual: 4.69e-06 minutes, exactly that arithmetic.

The link layer stores these as 8-byte reals -- the `4` in the data dictionary
is display precision, not storage -- so reading the `.bin` through
`scripts/ffb.py` gets the full double and the comparison is exact again. It
also means this check needs no TransCAD and can run while a model run holds
the workspace.

The lesson is the one this project keeps relearning: a check that loses
precision in its own plumbing produces a FAIL that looks exactly like the
defect it was built to find. Verify the instrument before believing the
reading.

HOW TO READ THE RESULT
----------------------
A correct run sits at FLOAT32 EPSILON, not at zero. The plugin receives its
parameters as `float **Cost`, so the engine evaluates the curve on
single-precision inputs while this oracle uses the doubles on the link layer.
Measured on a correct network: 1.14e-07 relative. A real slot failure is five
orders of magnitude larger -- the self-test plants one and it lands at
4.5e-01.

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
question. A residual that is UNIFORM across every group is not a slot failure
-- look at the plumbing first, as above.

Links that carry no volume are reported separately. They are not evidence
either way -- at v/c = 0 the three curves nearly coincide and the ramp term
vanishes -- so a run whose only agreement is on empty links has proved nothing,
and the report says so rather than averaging them in.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "vdf"))
sys.path.insert(0, os.path.expanduser(r"~\.claude\skills\gisdk\scripts"))

import oracle                                            # noqa: E402
from ffb import read_ffb                                 # noqa: E402
from report_out import report_path, write_report         # noqa: E402

OUT_DIR = HERE

# THE PLUGIN RECEIVES ITS PARAMETERS AS FLOAT32, so this cannot be a
# double-precision tolerance and it was wrong when it was one.
#
# The SDK entry point is
#     double VDFValue(double *FlowVal, long *link, float **Cost, short *Disabled)
# and `Cost` is where free-flow time, capacity, curve id and ramp flag arrive.
# The engine therefore evaluates the curve on single-precision inputs while
# this oracle evaluates it on the doubles stored in the link layer, so a
# relative difference around float32 epsilon (1.19e-07) is STRUCTURAL and not
# a defect. Measured on mtp_2035 h07: worst 1.14e-07 relative, 1.04e-06
# minutes absolute, uniform across all three curves.
#
# 1e-6 sits comfortably above that and five orders of magnitude below a real
# slot failure, which the self-test plants and catches at 4.5e-01. The worst
# observed residual is printed on every run so drift toward the threshold is
# visible rather than silently absorbed.
TOL = 1e-6


def nz(v):
    return 0.0 if v is None else float(v)


def load(scenario, period):
    """Every link direction, straight off the working network at full precision."""
    path = os.path.join(ROOT, "scenarios", scenario, "output", "networks",
                        "Highway.bin")
    if not os.path.exists(path):
        raise SystemExit("no working network at %s" % path)
    fields, recs = read_ffb(path)
    names = {f.name for f in fields}

    rows = []
    for d in ("AB", "BA"):
        # `_T0` AND NOT `_FFTIME` -- D-37. The delay function's free-flow slot
        # is Cube step 49's recomputed `t0`, which is never a sentinel;
        # `_FFTIME` carries step 1's `time_1` and is 9999 on a dead link. This
        # check read `_FFTIME` until 2026-08-23, when the binding was corrected.
        need = ["%s_T0" % d, "%s_SPDCURV" % d,
                "%s_%s_ASGNCAP" % (d, period), "%s_%s_RAMPMTR" % (d, period),
                "%s_%s_VOL" % (d, period), "%s_%s_TIME" % (d, period)]
        for n in need:
            if n not in names:
                raise SystemExit(
                    "the network has no '%s' field. Highway Assignment has "
                    "not run on %s period %s." % (n, scenario, period))
        for r in recs:
            rows.append({
                "id": r["ID"], "dir": d,
                "t0": nz(r[need[0]]), "spdcurv": int(nz(r[need[1]])),
                "asgncap": nz(r[need[2]]), "rampmtr": int(nz(r[need[3]])),
                "vol": nz(r[need[4]]), "time": nz(r[need[5]]),
            })
    return path, rows


def summarize(name, sample):
    if not sample:
        return "  %-22s     0 links" % name
    worst = max(sample, key=lambda s: s[0])
    rel, link, side, got, want = worst
    return ("  %-22s %5d links   worst rel %.3e   link %s %s "
            "got %.9f want %.9f" % (name, len(sample), rel, link, side,
                                    got, want))


def selftest():
    """Prove the check can FAIL, by planting a fault it is supposed to catch.

    A checker that has only ever been run against correct data is not evidence
    of anything: "no disagreement" and "the comparison is broken" look
    identical from the outside -- and this check has already produced one
    false FAIL from its own plumbing, so that is not hypothetical. Four
    correct links, one empty, one centroid connector at the infinite-capacity
    sentinel, plus ONE link whose curve-3 time was computed as curve 1, which
    is what a slot 3 that never bound looks like.
    """
    tc = oracle.make_eval(oracle.parse_tc(oracle.DECK))
    rows = []
    good = [(1, 0, 2000.0, 1800.0, 5.0),
            (2, 0, 1500.0, 2000.0, 3.0),
            (3, 1,  850.0,  400.0, 1.5),
            (3, 0,   1e9,   900.0, 0.8),
            (1, 1, 2000.0,    0.0, 4.0)]
    for i, (curv, ramp, cap, vol, ff) in enumerate(good):
        rows.append({"id": i + 1, "spdcurv": curv, "rampmtr": ramp,
                     "asgncap": cap, "vol": vol, "t0": ff,
                     "time": tc(curv, ff, vol / cap, ramp)})
    rows.append({"id": 99, "spdcurv": 3, "rampmtr": 0, "asgncap": 850.0,
                 "vol": 1200.0, "t0": 2.0,
                 "time": tc(1, 2.0, 1200.0 / 850.0, 0)})
    planted = 1

    loaded, caught = [], []
    for r in rows:
        want = tc(r["spdcurv"], r["t0"], r["vol"] / r["asgncap"],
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

    positional = [a for a in argv if not a.startswith("-")]
    scenario = positional[0] if len(positional) > 0 else "mtp_2035"
    period = positional[1] if len(positional) > 1 else "h07"

    # report_out reads sys.argv itself; the report name is the THIRD
    # positional, so hide the first two from it.
    sys.argv = [sys.argv[0]] + positional[2:]
    out_path = report_path(OUT_DIR, "vdf_engine_check_%s_%s"
                           % (scenario, period))

    deck = oracle.parse_tc(oracle.DECK)
    tc = oracle.make_eval(deck)
    net_path, rows = load(scenario, period)

    loaded, empty, zerocap = [], [], []
    by_curve, by_ramp = {}, {0: [], 1: []}
    for r in rows:
        if r["asgncap"] <= 0:
            zerocap.append(r)
            continue
        vc = r["vol"] / r["asgncap"]
        want = tc(r["spdcurv"], r["t0"], vc, r["rampmtr"])
        got = r["time"]
        rel = abs(got - want) / max(abs(want), 1e-9)
        item = (rel, r["id"], r["dir"], got, want)
        if r["vol"] > 0:
            loaded.append(item)
            by_curve.setdefault(r["spdcurv"], []).append(item)
            by_ramp[1 if r["rampmtr"] else 0].append(item)
        else:
            empty.append(item)

    bad = [i for i in loaded if i[0] > TOL]
    worst_rel = max((i[0] for i in loaded), default=0.0)
    worst_abs = max((abs(i[3] - i[4]) for i in loaded), default=0.0)

    L = []
    L.append("Did the ENGINE drive the delay function?")
    L.append("=" * 72)
    L.append("")
    L.append("network    : %s" % net_path)
    L.append("scenario   : %s   period: %s" % (scenario, period))
    L.append("deck       : %s" % oracle.DECK)
    L.append("tolerance  : %.0e relative" % TOL)
    L.append("")
    L.append("link directions      : %d" % len(rows))
    L.append("  carrying volume    : %d   <- the only ones that prove "
             "anything" % len(loaded))
    L.append("  empty              : %d" % len(empty))
    L.append("  zero capacity      : %d   (skipped; see S-25)" % len(zerocap))
    L.append("")

    if not loaded:
        L.append("NO LINK CARRIES VOLUME. The assignment has not run on this "
                 "period, or it")
        L.append("loaded nothing. This report proves NOTHING either way.")
        write_report(out_path, "\n".join(L))
        return 1

    L.append("Per SPDCURV -- a clean split here means slot 3 never bound")
    for k in sorted(by_curve):
        L.append(summarize("curve %d" % k, by_curve[k]))
    L.append("")
    L.append("Per ramp-meter flag -- a clean split here means slot 4 never "
             "bound")
    L.append(summarize("rampmtr 0", by_ramp[0]))
    L.append(summarize("rampmtr 1", by_ramp[1]))
    L.append("")
    L.append("Empty links, for completeness only -- the three curves nearly "
             "coincide at v/c = 0")
    L.append(summarize("vol = 0", empty))
    L.append("")

    if not bad:
        L.append("VERDICT: PASS")
        L.append("")
        L.append("Every loaded link direction reproduces the deck's own TC "
                 "expression to")
        L.append("%.3e relative and %.3e minutes absolute. The engine passed "
                 "all five" % (worst_rel, worst_abs))
        L.append("slots to the plugin, and the congested times on this "
                 "network are the SACSIM")
        L.append("curve rather than a default.")
        rc = 0
    else:
        L.append("VERDICT: FAIL -- %d of %d loaded link directions disagree"
                 % (len(bad), len(loaded)))
        L.append("")
        L.append("Worst residual %.3e relative, %.3e minutes absolute."
                 % (worst_rel, worst_abs))
        L.append("")
        L.append("Read the two breakdowns above before anything else. A "
                 "disagreement confined")
        L.append("to one SPDCURV value or to the metered links names the slot "
                 "that failed to")
        L.append("bind. A residual UNIFORM across every group is not a slot "
                 "failure at all --")
        L.append("suspect the plumbing, and check the precision of every "
                 "value on both sides")
        L.append("before reading it as a model fault.")
        L.append("")
        L.append("The twenty worst:")
        for rel, link, side, got, want in sorted(bad, reverse=True)[:20]:
            L.append("  link %-8s %s  got %15.9f  want %15.9f  rel %.3e"
                     % (link, side, got, want, rel))
        rc = 1

    write_report(out_path, "\n".join(L))
    return rc


if __name__ == "__main__":
    sys.exit(main())
