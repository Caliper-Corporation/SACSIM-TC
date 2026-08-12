"""
Lift the LINE-level attributes out of the Cube deck onto a table the route
layer can take.

A route system built by CreateRouteSystemFromTables carries ONLY Route_ID and
Route_Name. Everything the transit network build and the pathfinder reference
-- mode, operator, fare system, headway, time factor -- lives in the .LIN deck
and has to be attached separately. Without it `Network.CreatePublic` has no
`RouteFilter` to apply, no `UseModes` field to stamp, and no headway to skim.

Emits <scen>\\input\\transit\\route_attrs.bin, keyed by Route_ID in the same
order rts2_build_tables.py writes RoutesIn.bin, so the two align row for row.

FIVE TIME PERIODS, AND THE INDEX IS PART OF THE NAME. Cube writes period 1 as
bare `HEADWAY=` and periods 2-5 as `HEADWAY[2]=` .. `HEADWAY[5]=`, and the same
for TIMEFAC. The model's five transit periods are am4, md6, pm3, ev2 and ni9.
A route carries a headway only in the periods it runs, so a missing value is
0 and means "does not run", which is exactly what a `Headway > 0` RouteFilter
keys on. TIMEFAC is present in all five periods on every record.

ONEWAY=F ROUTES INHERIT THEIR PARENT'S ATTRIBUTES. Cube treats the reverse
direction as a separate line for processing, and everything except the node
order is the same line, so the reverse takes the same mode, operator, fare
system, headways and time factors. Expansion here mirrors
rts2_build_tables.py exactly, including the _R suffix, so the two tables stay
row-aligned.

Run:  python tnw1_route_attributes.py [scenario ...]
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import write_ffb, Field  # noqa: E402
from lin_parse import parse_lin    # noqa: E402
from scenarios import selected     # noqa: E402

PERIODS = 5
REVERSE_SUFFIX = "_R"


def attr(rec, base, period, default=0.0):
    """Read a possibly period-indexed LINE keyword. Period 1 is the bare name."""
    key = base if period == 1 else "%s[%d]" % (base, period)
    raw = rec["attrs"].get(key)
    if raw is None or raw.strip() == "":
        return default
    try:
        return float(raw)
    except ValueError:
        return default


def main(scen):
    recs = parse_lin(scen["lin_deck"])

    rows = []
    rid = 0
    for r in recs:
        variants = [(r["name"], r)]
        if r["attrs"].get("ONEWAY", "T").strip().upper() in ("F", "FALSE"):
            variants.append((r["name"] + REVERSE_SUFFIX, r))
        for nm, src in variants:
            rid += 1
            row = {
                "Route_ID": rid,
                "Route_Name": nm,
                "Mode": int(attr(src, "MODE", 1)),
                "Operator": int(attr(src, "OPERATOR", 1)),
                "FareSystem": int(attr(src, "FARESYSTEM", 1)),
                "Circular": 1 if src["attrs"].get("CIRCULAR", "F").strip().upper()
                            in ("T", "TRUE") else 0,
                "Reversed": 1 if nm.endswith(REVERSE_SUFFIX) else 0,
            }
            for p in range(1, PERIODS + 1):
                row["Headway%d" % p] = attr(src, "HEADWAY", p, 0.0)
                row["TimeFac%d" % p] = attr(src, "TIMEFAC", p, 1.0)
            rows.append(row)

    if len(rows) != scen["expected_routes"]:
        raise SystemExit("%s: built %d attribute rows, expected %d"
                         % (scen["name"], len(rows), scen["expected_routes"]))

    fields = [
        Field("Route_ID", "I", 1, 4, descr="Matches RoutesIn.bin row for row"),
        Field("Route_Name", "C", 5, 32, descr="Cube LINE NAME=, _R on a reverse"),
        Field("Mode", "I", 37, 4, descr="Cube LINE MODE=; route-layer transit mode"),
        Field("Operator", "I", 41, 4, descr="Cube LINE OPERATOR="),
        Field("FareSystem", "I", 45, 4, descr="Cube LINE FARESYSTEM="),
        Field("Circular", "I", 49, 4, descr="1 if CIRCULAR=T"),
        Field("Reversed", "I", 53, 4,
              descr="1 if this is the reverse of a ONEWAY=F line"),
    ]
    start = 57
    for p in range(1, PERIODS + 1):
        fields.append(Field("Headway%d" % p, "R", start, 8, 2,
                            descr="Headway in period %d, minutes; 0 means the "
                                  "route does not run in that period" % p))
        start += 8
    for p in range(1, PERIODS + 1):
        fields.append(Field("TimeFac%d" % p, "R", start, 8, 4,
                            descr="Cube LINE TIMEFAC for period %d" % p))
        start += 8

    out = os.path.join(scen["scen_dir"], "input", "transit", "route_attrs.bin")
    write_ffb(out, fields, rows, description="")

    runs = {p: sum(1 for r in rows if r["Headway%d" % p] > 0)
            for p in range(1, PERIODS + 1)}
    modes = {}
    for r in rows:
        modes[r["Mode"]] = modes.get(r["Mode"], 0) + 1
    print("%s: %d routes -> %s" % (scen["name"], len(rows), out))
    print("   routes running by period: %s" % runs)
    print("   mode split: %s   reversed: %d"
          % (modes, sum(r["Reversed"] for r in rows)))


if __name__ == "__main__":
    for _s in selected(sys.argv):
        main(_s)
