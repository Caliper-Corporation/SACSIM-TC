"""
Lift the LINE-level attributes out of the Cube deck onto a table the route
layer can take.

A route system built by CreateRouteSystemFromTables carries ONLY Route_ID and
Route_Name. Everything the transit network build and the pathfinder reference
-- mode, operator, fare system, headway, time factor -- lives in the .LIN deck
and has to be attached separately. Without it `Network.CreatePublic` has no
`RouteFilter` to apply, no `UseModes` field to stamp, and no headway to skim.

Emits <scen>\\input\\transit\\route_attrs.bin, keyed by Route_ID in the same
order the route-system tables are written, so the two align row for row.

THE BUILDER LIVES IN THE CUBE SKILL, in `cube_route_tables.py` -- the SAME
tool that writes the routes table. That is deliberate rather than incidental:
the alignment above is positional, and the ONEWAY=F expansion is what decides
the order. Building both from ONE expansion in one place makes the alignment
structural; building them in two tools makes it a convention that holds until
someone changes an expansion rule in one of them. It was accepted by
reproducing this project's validated route_attrs.bin BYTE FOR BYTE on all
three scenarios (2026-08-15).

The attributes need only the deck, so this passes no geometry -- `--attrs-out`
without `--out-dir` builds the attributes alone and touches no route system.

Run:  python tnw1_route_attributes.py [scenario ...]
"""

import os
import sys

CUBE_SKILL_SCRIPTS = os.path.expanduser(
    os.path.join("~", ".claude", "skills", "cube-to-transcad", "scripts"))
sys.path.insert(0, CUBE_SKILL_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cube_route_tables import build   # noqa: E402

from scenarios import selected        # noqa: E402

PERIODS = 5


def main(scen):
    build(lines=[scen["lin_deck"]],
          attrs_out=os.path.join(scen["scen_dir"], "input", "transit",
                                 "route_attrs.bin"),
          expect_routes=scen["expected_routes"],
          periods=PERIODS)


if __name__ == "__main__":
    for _s in selected(sys.argv):
        print("[%s]" % _s["name"])
        main(_s)
