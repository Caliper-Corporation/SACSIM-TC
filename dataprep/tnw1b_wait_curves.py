"""Evaluate Cube's wait curves per route and emit the pathfinder's wait fields.

Cube PT does NOT use half the headway unless the curve says so. It reads wait
off a piecewise-linear headway -> wait curve defined by `WAITCRVDEF`, selected
per node by `IWAITCURVE` / `XWAITCURVE`. TransCAD has no curve object, but the
curve is a pure function of headway, so it can be evaluated per route at
prep time and bound to a route field.

Emits <scen>\\input\\transit\\route_wait.bin, one row per route, with
TN_IWAIT1..5 and TN_XWAIT1..5, aligned row for row with route_attrs.bin.

WHAT SACSIM ACTUALLY CODES, and it is simpler than the general case
-------------------------------------------------------------------
All four PT user classes carry identical wait settings, so ONE set of route
fields serves every class:

    IWAITCURVE = 1   XWAITCURVE = 2   WAITFACTOR = 2.0   nodes=3000-20000

    curve 1  (1,0.5) (15,7) (40,16) (60,22) (90,28) (120,33) (180,40) (240,45)
    curve 2  (1,0.5) (10,5) (300,150)

**Curve 2 is EXACTLY half the headway at every headway**, proven rather than
eyeballed: the segment 1->10 has gradient (5-0.5)/(10-1) = 0.5 and passes
through the origin's extension, the segment 10->300 has gradient
(150-5)/(300-10) = 0.5, extrapolation beyond 300 continues at that gradient,
and below a one-minute headway Cube fixes wait at 0.5 = 0.5 x 1. So TransCAD's
own `Parameters({InterArrival: 0.5})` reproduces the transfer curve exactly and
**TN_XWAIT needs no override at all**. It is emitted anyway, for the check
below and so a future scenario with a different curve 2 does not silently
inherit this conclusion.

Curve 1 is a real curve and half-headway does NOT reproduce it. That is the
one that has to be bound.

WAITFACTOR IS NOT IN THE SKIM. DO NOT APPLY IT HERE.
---------------------------------------------------
Cube distinguishes actual from perceived wait, and SACSIM skims the ACTUAL:

    mw[05]=iwaita(0)   ; actual initial wait time, by wait curves on the node
    mw[06]=xwaita(0)   ; actual transfer wait time, by curves

`IWAITA` / `XWAITA` are documented as actual; `IWAITP` / `XWAITP` are the
perceived pair with `WAITFACTOR` applied. Bentley's own definition calls
`WAITFACTOR` a "wait-time WEIGHTING factor". So the 2.0 belongs in the
pathfinder's weights, never in these fields. Folding it in here would double
every wait value in the skim and would look plausible doing it.

The same reasoning applies to `mw[01]=timea(0,tmodes)`, which is actual
in-vehicle time, so `RUNFACTOR` is likewise absent from the IVT skim.

WHAT THIS CANNOT CARRY: the timed-transfer pulse nodes
-----------------------------------------------------
`XWAITCURVE` overrides bind curves 105 / 107 / 110 to 110 named
timed-transfer nodes (Watt I-80, Marconi, 29th Street, Zinfandel, Sunrise,
Iron Point, downtown Folsom and others). Each is flat beyond its knee -- 5
minutes past a 10-minute headway, 7 past 14, 10 past 20 -- which is the
signature of a pulse: everything meets, so you wait a fixed short time
whatever the headway.

Those overrides are keyed by NODE. TransCAD's per-route wait fields are keyed
by ROUTE and apply at every stop the route makes, so a route touching one
pulse node cannot be given the pulse curve without also applying it at every
other stop. This script therefore does NOT encode them; it reports their size
so the decision is informed. The object that WOULD express them exactly is the
transfer wait table (FROM_LINE, TO_LINE, BOARD_STOP, WAIT_TIME), which is
keyed by stop and is bounded here to route pairs meeting at 110 nodes rather
than the million-row general case.

Run:  python tnw1b_wait_curves.py [scenario ...]
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb, write_ffb, Field  # noqa: E402
from scenarios import selected              # noqa: E402

PERIODS = 5
IWAIT_CURVE = 1
XWAIT_CURVE = 2


def build_curves(rows):
    """curve number -> ascending list of (headway, wait) breakpoints."""
    out = {}
    for r in rows:
        out.setdefault(r["Curve"], []).append((float(r["Headway"]), float(r["Wait"])))
    for c in out:
        out[c].sort()
    return out


def evaluate(curve, headway):
    """Cube's WAITCRVDEF interpolation.

    Rules, from the vendor reference:
      - below the first coded X, wait is held at the first coded Y
        (Cube states 0.5 minutes below a one-minute headway, and every curve
        here codes (1, 0.5) as its first point, so the two agree)
      - linear interpolation between coded points
      - beyond the last coded point, extrapolate at the gradient immediately
        below it
    """
    if headway <= curve[0][0]:
        return curve[0][1]

    for (x0, y0), (x1, y1) in zip(curve, curve[1:]):
        if headway <= x1:
            if x1 == x0:
                return y1
            return y0 + (y1 - y0) * (headway - x0) / (x1 - x0)

    # Past the end: continue the final gradient.
    (x0, y0), (x1, y1) = curve[-2], curve[-1]
    if x1 == x0:
        return y1
    return y1 + (y1 - y0) * (headway - x1) / (x1 - x0)


def report_curve(name, curve, other=None):
    """Print the curve against half-headway, which is what TransCAD does by default."""
    print(f"  {name}: ", end="")
    probes = [10, 15, 20, 30, 60, 120, 240]
    worst = 0.0
    for h in probes:
        v = evaluate(curve, h)
        worst = max(worst, abs(v - h / 2.0))
    if worst < 1e-9:
        print("EXACTLY half the headway at every probe -- no override needed")
    else:
        print("differs from half-headway; override required")
        print("      headway   " + "".join(f"{h:>8d}" for h in probes))
        print("      curve     " + "".join(f"{evaluate(curve, h):>8.2f}" for h in probes))
        print("      half      " + "".join(f"{h/2.0:>8.2f}" for h in probes))
        print("      ratio     " + "".join(f"{(h/2.0)/evaluate(curve, h):>8.2f}" for h in probes))


def run(scen):
    pt = os.path.join(scen["scen_dir"], "input", "transit", "pt")
    tr = os.path.join(scen["scen_dir"], "input", "transit")

    _, curve_rows = read_ffb(os.path.join(pt, "pt_waitcurves.bin"))
    curves = build_curves(curve_rows)
    _, attrs = read_ffb(os.path.join(tr, "route_attrs.bin"))
    _, pulse = read_ffb(os.path.join(pt, "pt_pulsenodes.bin"))

    print(f"[{scen['name']}] {len(attrs)} routes, curves {sorted(curves)}")
    report_curve(f"IWAIT curve {IWAIT_CURVE}", curves[IWAIT_CURVE])
    report_curve(f"XWAIT curve {XWAIT_CURVE}", curves[XWAIT_CURVE])

    iw = curves[IWAIT_CURVE]
    xw = curves[XWAIT_CURVE]

    # Explicit 1-based byte offsets, same convention as tnw1_route_attributes.
    fields = [Field("Route_ID", "I", 1, 4, descr="Aligns with route_attrs.bin"),
              Field("Route_Name", "C", 5, 32, descr="Carried for readability only")]
    off = 37
    for p in range(1, PERIODS + 1):
        fields.append(Field(f"TN_IWAIT{p}", "R", off, 8, decimals=4,
                            descr=f"Cube IWAITCURVE {IWAIT_CURVE} at period {p} headway, ACTUAL"))
        off += 8
    for p in range(1, PERIODS + 1):
        fields.append(Field(f"TN_XWAIT{p}", "R", off, 8, decimals=4,
                            descr=f"Cube XWAITCURVE {XWAIT_CURVE} at period {p} headway, ACTUAL"))
        off += 8

    rows = []
    runs = [0] * (PERIODS + 1)
    for a in attrs:
        row = {"Route_ID": a["Route_ID"], "Route_Name": a["Route_Name"]}
        for p in range(1, PERIODS + 1):
            h = float(a[f"Headway{p}"])
            # Headway 0 means the route does not run in this period. Leave the
            # wait at 0 rather than evaluating the curve at 0, which would
            # return the 0.5-minute floor and read as a one-minute service.
            if h <= 0:
                row[f"TN_IWAIT{p}"] = 0.0
                row[f"TN_XWAIT{p}"] = 0.0
            else:
                runs[p] += 1
                row[f"TN_IWAIT{p}"] = evaluate(iw, h)
                row[f"TN_XWAIT{p}"] = evaluate(xw, h)
        rows.append(row)

    out = os.path.join(tr, "route_wait.bin")
    write_ffb(out, fields, rows)
    print(f"  wrote {len(rows)} rows -> {os.path.basename(out)}")
    print("  routes running, by period: " + ", ".join(
        f"p{p}={runs[p]}" for p in range(1, PERIODS + 1)))

    # What the override is worth, over the routes that actually run.
    tot = sum(runs[1:])
    if tot:
        ratio = 0.0
        n = 0
        for a in attrs:
            for p in range(1, PERIODS + 1):
                h = float(a[f"Headway{p}"])
                if h > 0:
                    ratio += (h / 2.0) / evaluate(iw, h)
                    n += 1
        print(f"  mean half-headway / curve1 over {n} route-periods: {ratio/n:.3f}")
        print("    (> 1 means TransCAD's default would OVERSTATE initial wait)")

    # The part this file cannot carry.
    by_curve = {}
    for r in pulse:
        by_curve.setdefault(r["Curve"], set()).add(r["Node"])
    nodes = {r["Node"] for r in pulse}
    print(f"  timed-transfer pulse nodes NOT encoded here: {len(nodes)} nodes, "
          + ", ".join(f"curve {c} at {len(v)}" for c, v in sorted(by_curve.items())))
    for c, v in sorted(by_curve.items()):
        knee = [p for p in curves[c] if p[0] > 1][0]
        print(f"    curve {c}: flat at {knee[1]:.0f} min beyond a {knee[0]:.0f}-min headway")


def main(argv):
    for scen in selected(argv):
        run(scen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
