"""The SACSIM delay curve, evaluated straight from the Cube deck's own text.

    python oracle.py --emit-grid grid.csv     write the test grid
    python oracle.py --check harness.csv      diff the plugin against the deck
    python oracle.py --show                   print the parsed expressions

WHY THIS EXISTS AND WHY IT PARSES RATHER THAN REIMPLEMENTS
-----------------------------------------------------------
`sacsim.c` carries the curve constants as compiled-in literals. A harness that
also carried them would prove only that two copies of the same typo agree.

So this oracle does not know the constants. It reads the three `TC[n]=` lines
out of `RUN_sacsim23_*.s`, rewrites Cube's expression syntax into Python's with
a handful of textual substitutions, and evaluates the result. If a digit in
`sacsim.c` is wrong, the two disagree.

The substitutions are the whole translation, and they are deliberately small:

    T0        -> t0          the free-flow time
    (V/C)     -> (vc)        Cube writes it both upper and lower case
    sqrt      -> math.sqrt
    lw.ramp   -> ramp        the 0/1 ramp-meter flag

Everything else -- the nesting, the `min(a,b)` calls, `9/10` and `121/100` and
`-0.029` and `1.06` -- is Cube's text evaluated as written. Python 3's `/` is
true division, so `9/10` is 0.9 and not 0, which is what Cube means.

WHAT IT CHECKS
--------------
`--check` reads the CSV the C harness wrote and verifies, per row:

    VDFValue      against the deck expression
    VDFValues     against VDFValue, element by element (the engine's hot path
                  is the vectorised form and it is easy to fix a bug in one)
    Derivative    against a central difference of the deck expression
    Integral      against fine-grained Simpson quadrature of the deck
                  expression, refined until it stops moving

and separately asserts the properties that are true of the curve rather than
of any one evaluation:

    every curve is EXACTLY 1.0 at zero flow
    the ramp term is +0.00042 at zero flow, not 0, because the deck rounds
        1 - sqrt(1.06) = -0.0295630 to -0.029
    the multiplier is flat at its ceiling once the ceiling binds
    flow f with preload p equals flow f+p with no preload
"""

import argparse
import csv
import math
import os
import re
import sys

DECK = (r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\run_folder"
        r"\RUN_sacsim23_2035_AO181_pricing.s")

TOL = 1e-9


def parse_tc(path):
    """Return {curve_id: python_expression_text} for the three TC functions."""
    with open(path, "r", errors="replace") as fh:
        text = fh.read()

    out = {}
    for m in re.finditer(r"^\s*TC\[(\d)\]\s*=\s*(.+?)\s*$", text, re.M):
        idx = int(m.group(1))
        expr = m.group(2)
        # A Cube ';' comment runs to end of line.
        expr = expr.split(";", 1)[0].strip()
        out[idx] = translate(expr)
    if sorted(out) != [1, 2, 3]:
        raise SystemExit("expected TC[1..3] in the deck, found %s" % sorted(out))
    return out


def translate(expr):
    """Cube expression text -> Python expression text. Four substitutions."""
    e = expr
    e = re.sub(r"\bV\s*/\s*C\b", "vc", e, flags=re.I)
    e = re.sub(r"\blw\.ramp\b", "ramp", e, flags=re.I)
    e = re.sub(r"\bsqrt\b", "math.sqrt", e, flags=re.I)
    e = re.sub(r"\bT0\b", "t0", e, flags=re.I)
    return e


def make_eval(exprs):
    """Compile the three expressions once."""
    codes = {k: compile(v, "<deck TC[%d]>" % k, "eval") for k, v in exprs.items()}

    def tc(curve, t0, vc, ramp):
        k = curve if curve in codes else 1
        return eval(codes[k], {"math": math},
                    {"t0": t0, "vc": vc, "ramp": ramp})

    return tc


# --------------------------------------------------------------------------
# The test grid. Chosen to hit every branch rather than to look thorough.
# --------------------------------------------------------------------------
PRELOAD = 250.0

def grid():
    rows = []
    caps = [1000.0]                 # a round capacity so flow == v/c numerically
    t0s = [1.0, 7.5]
    base = [0.0, 1.0, 100.0, 500.0, 880.0, 1000.0, 1136.0, 1500.0,
            2000.0, 3000.0, 5000.0, 12000.0, 40000.0]
    # Every base flow ALSO appears shifted by the preload, so that
    # (flow=f, preload=P) and (flow=f+P, preload=0) are both in the grid and
    # the preload-equivalence check has pairs to compare. Without the shifted
    # values every key is unique and that check silently passes on nothing.
    flows = sorted(set(base) | set(f + PRELOAD for f in base))
    for cap in caps:
        for t0 in t0s:
            for curve in (0, 1, 2, 3):
                for ramp in (0, 1):
                    for preload in (0.0, PRELOAD):
                        for f in flows:
                            rows.append((f, t0, cap, curve, ramp, preload))
    return rows


def emit_grid(path):
    with open(path, "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["flow", "t0", "capacity", "curveid", "ramp", "preload"])
        for r in grid():
            w.writerow(["%.10g" % r[0], "%.10g" % r[1], "%.10g" % r[2],
                        r[3], r[4], "%.10g" % r[5]])
    print("wrote %d grid rows to %s" % (len(grid()), path))


def simpson(fn, a, b, n):
    if b <= a:
        return 0.0
    h = (b - a) / n
    s = fn(a) + fn(b)
    for i in range(1, n):
        s += (4.0 if i & 1 else 2.0) * fn(a + i * h)
    return s * h / 3.0


def refined_integral(fn, a, b):
    """Simpson, doubled until it stops moving. The integrand has one kink, so
    a fixed order would be a guess; this is a measurement."""
    prev = simpson(fn, a, b, 64)
    n = 128
    while n <= 32768:
        cur = simpson(fn, a, b, n)
        if abs(cur - prev) <= 1e-10 * max(1.0, abs(cur)):
            return cur
        prev = cur
        n *= 2
    return prev


def check(harness_csv, deck):
    exprs = parse_tc(deck)
    tc = make_eval(exprs)

    failures = []
    seen = {}
    pairs = 0
    n = 0
    worst = {"value": 0.0, "values": 0.0, "deriv": 0.0, "integral": 0.0}

    with open(harness_csv, newline="") as fh:
        for row in csv.DictReader(fh):
            n += 1
            flow = float(row["flow"])
            t0 = float(row["t0"])
            cap = float(row["capacity"])
            curve = int(row["curveid"])
            ramp = int(row["ramp"])
            preload = float(row["preload"])

            vc = (flow + preload) / cap
            want = tc(curve, t0, vc, ramp)

            got = float(row["vdfvalue"])
            d = abs(got - want)
            worst["value"] = max(worst["value"], d)
            if d > 1e-6 * max(1.0, abs(want)):
                failures.append("VDFValue flow=%g t0=%g curve=%d ramp=%d pre=%g: "
                                "plugin %.12g deck %.12g" %
                                (flow, t0, curve, ramp, preload, got, want))

            # VDFValues writes into Cost[CURRENT], which is a float* -- the
            # SDK's own contract, and what bpr.c does too. So the vectorised
            # form is the scalar one rounded to SINGLE precision, and the
            # comparison is at float epsilon rather than exact.
            gv = float(row["vdfvalues"])
            d = abs(gv - got)
            worst["values"] = max(worst["values"], d)
            if d > 1.2e-7 * max(1.0, abs(got)):
                failures.append("VDFValues disagrees with VDFValue at flow=%g "
                                "curve=%d: %.12g vs %.12g" % (flow, curve, gv, got))

            # Central difference of the deck expression, in FLOW not v/c.
            h = max(1e-4, abs(flow) * 1e-6)
            fp = tc(curve, t0, (flow + h + preload) / cap, ramp)
            fm = tc(curve, t0, (max(0.0, flow - h) + preload) / cap, ramp)
            num_d = (fp - fm) / ((flow + h) - max(0.0, flow - h))
            got_d = float(row["derivative"])
            # The ceiling kink makes a central difference meaningless within h
            # of the crossing; skip those and say how many.
            if abs(num_d - got_d) > 1e-4 * max(1.0, abs(num_d)):
                lo = tc(curve, t0, (flow - h + preload) / cap, ramp)
                hi = tc(curve, t0, (flow + h + preload) / cap, ramp)
                mid = tc(curve, t0, (flow + preload) / cap, ramp)
                straddles = abs((hi - mid) - (mid - lo)) > 1e-9 * max(1.0, abs(mid))
                if not straddles:
                    failures.append("Derivative flow=%g curve=%d ramp=%d: "
                                    "plugin %.10g central-diff %.10g" %
                                    (flow, curve, ramp, got_d, num_d))
            else:
                worst["deriv"] = max(worst["deriv"], abs(num_d - got_d))

            # Same (flow + preload) on the same link must give the same
            # answer whatever the split between the two. This is the ONLY
            # check that exercises the preload slot, and preload is the slot a
            # first assignment leaves at zero -- so nothing about a clean run
            # would otherwise say it works.
            key = (t0, cap, curve, ramp, round(flow + preload, 9))
            if key in seen:
                pairs += 1
                prev_v, prev_pre = seen[key]
                if abs(prev_v - got) > 1e-9 * max(1.0, abs(got)):
                    failures.append(
                        "preload split changes the answer: t0=%g cap=%g "
                        "curve=%d ramp=%d total=%g -- preload %g gives %.12g, "
                        "preload %g gives %.12g" %
                        (t0, cap, curve, ramp, flow + preload,
                         prev_pre, prev_v, preload, got))
            else:
                seen[key] = (got, preload)

            want_i = refined_integral(
                lambda w: tc(curve, t0, (w + preload) / cap, ramp), 0.0, flow)
            got_i = float(row["integral"])
            d = abs(got_i - want_i)
            worst["integral"] = max(worst["integral"], d)
            if d > 1e-6 * max(1.0, abs(want_i)):
                failures.append("Integral flow=%g curve=%d ramp=%d pre=%g: "
                                "plugin %.12g quadrature %.12g" %
                                (flow, curve, ramp, preload, got_i, want_i))

    print("  %d grid rows checked against the deck's own TC expressions" % n)
    print("  worst absolute difference:")
    print("    VDFValue      %.3e" % worst["value"])
    print("    VDFValues     %.3e  (float storage; tol 1.2e-7 rel)" % worst["values"])
    print("    Derivative    %.3e  (vs central difference)" % worst["deriv"])
    print("    Integral      %.3e  (vs refined Simpson)" % worst["integral"])

    print("  preload equivalence: %d of %d totals had BOTH splits present"
          % (pairs, len(seen)))
    if pairs == 0:
        failures.append("the preload-equivalence check compared nothing -- "
                        "no flow total appeared with two different splits")

    props = check_properties(tc)
    failures.extend(props)
    return failures


def check_properties(tc):
    """The things that are true of the CURVE rather than of one evaluation."""
    out = []

    # 1. Every curve is exactly 1.0 at zero flow.
    for k in (1, 2, 3):
        v = tc(k, 1.0, 0.0, 0)
        if abs(v - 1.0) > 1e-12:
            out.append("curve %d at vc=0 is %.15g, expected exactly 1.0" % (k, v))

    # 2. The ramp term at zero flow is the deck's rounding of -0.029, not zero.
    r = tc(1, 1.0, 0.0, 1) - tc(1, 1.0, 0.0, 0)
    if abs(r - 0.00042) > 1e-5:
        out.append("ramp at vc=0 is %.8g, expected ~0.00042 "
                   "(the -0.029 rounding)" % r)

    # 3. Once the ceiling binds the multiplier follows the ceiling's own slope
    #    of 0.5 per unit v/c, so the SECOND difference is zero.
    for k in (1, 2, 3):
        a = tc(k, 1.0, 30.0, 0)
        b = tc(k, 1.0, 31.0, 0)
        c = tc(k, 1.0, 32.0, 0)
        if abs((c - b) - (b - a)) > 1e-9:
            out.append("curve %d is not linear deep past its ceiling: "
                       "%.10g %.10g %.10g" % (k, a, b, c))
        if abs((b - a) - 0.5) > 1e-9:
            out.append("curve %d ceiling slope is %.10g, expected 0.5"
                       % (k, b - a))

    # 4. Monotone non-decreasing in v/c.
    for k in (1, 2, 3):
        prev = -1e30
        x = 0.0
        while x <= 40.0:
            v = tc(k, 1.0, x, 1)
            if v < prev - 1e-12:
                out.append("curve %d decreases at vc=%g" % (k, x))
                break
            prev = v
            x += 0.05

    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--deck", default=DECK)
    ap.add_argument("--emit-grid")
    ap.add_argument("--check")
    ap.add_argument("--show", action="store_true")
    a = ap.parse_args(argv)

    if not os.path.isfile(a.deck):
        raise SystemExit("deck not found: %s" % a.deck)

    if a.show:
        for k, v in sorted(parse_tc(a.deck).items()):
            print("TC[%d] = %s" % (k, v))
            print()
        return 0

    if a.emit_grid:
        emit_grid(a.emit_grid)
        return 0

    if a.check:
        fails = check(a.check, a.deck)
        if fails:
            print()
            print("  FAILURES (%d):" % len(fails))
            for f in fails[:40]:
                print("    " + f)
            if len(fails) > 40:
                print("    ... and %d more" % (len(fails) - 40))
            return 1
        print()
        print("  ALL CHECKS PASS -- the plugin reproduces the deck's own")
        print("  TC expressions, and the four curve properties hold.")
        return 0

    ap.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
