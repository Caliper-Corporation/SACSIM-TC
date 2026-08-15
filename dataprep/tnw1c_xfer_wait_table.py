"""Build the timed-transfer wait table from Cube's node-keyed XWAITCURVE overrides.

Cube codes timed transfers by binding a flat wait curve to a NODE LIST:

    XWAITCURVE = 105, NODES = 6104,3551,6325   ; glenn

At a pulse station everything meets, so the transfer wait is a short fixed
value whatever the headway, and the curve goes flat beyond its knee. SACSIM
codes 110 such nodes across three curves.

A per-route wait field cannot hold this -- it applies at every stop the route
makes. TransCAD's transfer wait table can, because it is keyed by
(FROM_LINE, TO_LINE, BOARD_STOP). Bounded to the named stations it is around
12,000 rows, not the million-row general case that makes this object the wrong
tool for an ordinary transfer curve.

Emits, per scenario, five tables (one per transit period, because each period
has its own `.tnw` and `TransferWaitTable` names ONE table):

    <scen>\\input\\transit\\xferwait_<period>.bin

Bind with the PROPERTY, not a setter:

    o.TransferWaitTable = <path>

WHY THIS CAN RUN WITHOUT TRANSCAD
---------------------------------
`BOARD_STOP` is a STOP id, not a node number, and stop ids are assigned by the
route system build. The stop table `TransitRoutesS.bin` carries only `ID` and
`Node_ID` -- no `Route_ID` -- so the route each stop belongs to is not stated.

It is recoverable because the table is written in ROUTE ORDER, and that is
verified rather than assumed: expanding the `.LIN` deck the same way
`rts2_build_tables.py` does yields 7,801 stops whose ORDERED NODE SEQUENCE is
identical to `TransitRoutesS.bin` row for row, in a network with 2,042 distinct
physical stop nodes. A wrong association would diverge somewhere in 7,801
positions. `verify_stop_alignment` re-runs that check on every build and raises
rather than emitting a table on an unverified mapping.

If a future route-system build ever writes stops in a different order, this
check fails loudly instead of silently mislabelling every board stop.

THE ZERO TRAP
-------------
**`WAIT_TIME = 0` is a SENTINEL, not a zero wait.** TransCAD's own help:
"Every record in the transfer wait table with WAIT_TIME = 0 indicates a branch.
A route can have multiple branches." A zero row declares TO_LINE to be a BRANCH
of FROM_LINE and restructures the route network.

Cube's wait curves floor at 0.5 minutes so a faithful evaluation cannot produce
one, but a headway of 0 -- which in a Cube deck means "does not run in this
period" -- would. Rows are only emitted where BOTH routes run, and every row is
asserted `> 0` before it is written.

Run:  python tnw1c_xfer_wait_table.py [scenario ...]
"""

import os
import sys
from collections import Counter, defaultdict

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb, write_ffb, Field    # noqa: E402
from lin_parse import parse_lin               # noqa: E402
from scenarios import selected                # noqa: E402
from tnw1b_wait_curves import build_curves, evaluate  # noqa: E402

PERIODS = ["am4", "md6", "pm3", "ev2", "ni9"]
REVERSE_SUFFIX = "_R"


def expand_routes(lin_path):
    """Routes in the same order rts2_build_tables.py writes them.

    Returns [(name, [stop nodes in travel order], [headway per period])].
    A ONEWAY=F record becomes two routes and the reverse walks its stops
    backwards, which is what puts the stop table in the order this file
    depends on.
    """
    out = []
    for r in parse_lin(lin_path):
        stops = [n for n, is_stop in zip(r["nodes"], r["stops"]) if is_stop]
        hw = [float(r["attrs"].get("HEADWAY" if p == 1 else "HEADWAY[%d]" % p, 0) or 0)
              for p in range(1, len(PERIODS) + 1)]
        out.append((r["name"], stops, hw))
        if r["attrs"].get("ONEWAY", "T").upper().startswith("F"):
            out.append((r["name"] + REVERSE_SUFFIX, list(reversed(stops)), hw))
    return out


def verify_stop_alignment(routes, stop_rows, routes_in):
    """Prove the stop table is in route order before trusting positional ids.

    Raises rather than returning a flag: an unverified mapping must not be able
    to reach the output by way of a warning nobody reads.
    """
    if len(routes) != len(routes_in):
        raise SystemExit("route count %d != RoutesIn %d" % (len(routes), len(routes_in)))
    names = [x["Route_Name"] for x in routes_in]
    if [r[0] for r in routes] != names:
        raise SystemExit("route NAMES differ from RoutesIn; expansion order changed")

    flat = [n for _, stops, _ in routes for n in stops]
    seq = [x["Node_ID"] for x in stop_rows]
    if len(flat) != len(seq):
        raise SystemExit("stop count %d != TransitRoutesS %d" % (len(flat), len(seq)))
    if flat != seq:
        bad = next(i for i, (a, b) in enumerate(zip(flat, seq)) if a != b)
        raise SystemExit("stop node sequence diverges at row %d: deck %d, table %d"
                         % (bad, flat[bad], seq[bad]))
    return len(seq)


def assign_stop_ids(routes, stop_rows):
    """route index -> {node: [stop_id, ...]}, consuming the stop table in order.

    A node is a LIST because a looping route can stop at the same node twice,
    and both are genuine boarding points.
    """
    out = []
    k = 0
    for _, stops, _ in routes:
        at = defaultdict(list)
        for n in stops:
            at[n].append(stop_rows[k]["ID"])
            k += 1
        out.append(at)
    return out


def run(scen):
    name = scen["name"]
    tr = os.path.join(scen["scen_dir"], "input", "transit")
    pt = os.path.join(tr, "pt")

    _, curve_rows = read_ffb(os.path.join(pt, "pt_waitcurves.bin"))
    curves = build_curves(curve_rows)
    _, pulse = read_ffb(os.path.join(pt, "pt_pulsenodes.bin"))
    node_curve = {r["Node"]: r["Curve"] for r in pulse}

    _, routes_in = read_ffb(os.path.join(tr, "rts", "RoutesIn.bin"))
    _, stop_rows = read_ffb(os.path.join(tr, "rts", "TransitRoutesS.bin"))

    routes = expand_routes(scen["lin_deck"])
    n_stops = verify_stop_alignment(routes, stop_rows, routes_in)
    stop_at = assign_stop_ids(routes, stop_rows)
    route_id = {i: routes_in[i]["Route_ID"] for i in range(len(routes))}

    print(f"[{name}] {len(routes)} routes, {n_stops} stops -- alignment VERIFIED")

    # Which routes touch each pulse node.
    serving = defaultdict(list)
    for i in range(len(routes)):
        for n in stop_at[i]:
            if n in node_curve:
                serving[n].append(i)

    dead = [n for n in node_curve if n not in serving]
    print(f"  pulse nodes: {len(node_curve)} coded, {len(serving)} served, "
          f"{len(dead)} with no route stopping (I-07)")

    doubles = sum(1 for i in range(len(routes)) for n, ids in stop_at[i].items()
                  if n in node_curve and len(ids) > 1)
    if doubles:
        print(f"  {doubles} route/pulse-node pairs stop TWICE; both boarding points emitted")

    fields = [
        Field("FROM_LINE", "I", 1, 4, descr="Route_ID alighted from"),
        Field("TO_LINE", "I", 5, 4, descr="Route_ID boarded"),
        Field("BOARD_STOP", "I", 9, 4, descr="Stop ID of TO_LINE at the pulse node"),
        Field("WAIT_TIME", "R", 13, 8, decimals=4,
              descr="Cube XWAITCURVE at the node, on TO_LINE's headway. NEVER 0"),
    ]

    for p, per in enumerate(PERIODS):
        rows = []
        for node, idxs in serving.items():
            curve = curves[node_curve[node]]
            running = [i for i in idxs if routes[i][2][p] > 0]
            for t in running:
                wait = evaluate(curve, routes[t][2][p])
                # The zero trap: a 0 here would declare TO_LINE a branch.
                if not wait > 0:
                    raise SystemExit(
                        "WAIT_TIME %r for route %s at node %d period %s -- a zero "
                        "declares a BRANCH, not a wait" % (wait, routes[t][0], node, per))
                for board in stop_at[t][node]:
                    for f in running:
                        if f == t:
                            continue           # not a transfer
                        rows.append({"FROM_LINE": route_id[f], "TO_LINE": route_id[t],
                                     "BOARD_STOP": board, "WAIT_TIME": wait})

        out = os.path.join(tr, f"xferwait_{per}.bin")
        write_ffb(out, fields, rows)
        waits = [r["WAIT_TIME"] for r in rows]
        span = f"{min(waits):.1f}-{max(waits):.1f}" if waits else "n/a"
        print(f"  {per}: {len(rows):>7,} rows, {len(set(r['TO_LINE'] for r in rows)):>4} "
              f"boarding routes, wait {span} min -> {os.path.basename(out)}")


def main(argv):
    for scen in selected(argv):
        run(scen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
