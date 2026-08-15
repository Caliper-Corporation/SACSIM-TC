"""
Build the four input tables CreateRouteSystemFromTables reads, from the Cube
.LIN deck and the TransitGeo geometry.

RUN ORDER
    1. rts1_export_geometry.rsc   rts_links.bin + rts_nodes.bin
    2. rts2_build_tables.py       <- this file
    3. rts3_build.rsc             runs the build and verifies it

THE BUILDER LIVES IN THE CUBE SKILL. This file is the SACOG wrapper: it maps
each scenario's paths onto `cube_route_tables.py` and nothing else. The
construction rules -- ONEWAY=F expansion, arriving-link stop attachment,
per-link pass counts, geometric mileposts, the wipe-every-run discipline,
the FFB-with-bare-dictionaries requirement -- live in that tool's docstring
and code. It was accepted by reproducing this project's validated tables
byte for byte on all three scenarios (2026-08-15).

Run:  python rts2_build_tables.py [scenario ...] [--limit N] [--dir FOLDER]
    scenario  one or more scenario names; default is every scenario
    --limit   keep only the first N routes, a reduced-sample test run
    --dir     write there instead of the scenario's build folder, so a
              reduced run cannot clobber the real inputs

NOTE the expected-counts table (rts_expected.bin) always goes to the REAL
scenario tree, --dir or not, because rts3_build.rsc reads it from there.
"""

import os
import sys

CUBE_SKILL_SCRIPTS = os.path.expanduser(
    os.path.join("~", ".claude", "skills", "cube-to-transcad", "scripts"))
sys.path.insert(0, CUBE_SKILL_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cube_route_tables import build  # noqa: E402

from scenarios import selected       # noqa: E402

RS_BASE = "TransitRoutes"          # -> TransitRoutes.rts + R / L / S / C


def main(scen, limit=None, out_dir=None):
    inp = os.path.join(scen["scen_dir"], "input")
    print("=" * 70)
    print("scenario %s   target %d routes"
          % (scen["name"], scen["expected_routes"]))
    print("=" * 70)
    build(
        lines=[scen["lin_deck"]],
        links=os.path.join(inp, "transit", "rts_links.bin"),
        nodes=os.path.join(inp, "transit", "rts_nodes.bin"),
        out_dir=out_dir or os.path.join(inp, "transit", "rts"),
        base=RS_BASE,
        expect_routes=scen["expected_routes"],
        limit=limit,
        expected_out=os.path.join(inp, "transit", "rts_expected.bin"))


if __name__ == "__main__":
    argv = sys.argv
    n = None
    d = None
    if "--limit" in argv:
        n = int(argv[argv.index("--limit") + 1])
    if "--dir" in argv:
        d = argv[argv.index("--dir") + 1]
    consumed = set()
    for flag in ("--limit", "--dir"):
        if flag in argv:
            consumed.add(argv[argv.index(flag) + 1])
    names = [a for a in argv[1:] if not a.startswith("-") and a not in consumed]
    for _s in selected([argv[0]] + names):
        main(_s, limit=n, out_dir=d)
