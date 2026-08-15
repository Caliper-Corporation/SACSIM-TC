"""Build the timed-transfer wait table from Cube's node-keyed XWAITCURVE overrides.

THE BUILDER LIVES IN THE CUBE SKILL. This file is the SACOG wrapper: it maps
each scenario's paths onto `cube_wait_curves.py` and nothing else. The
reasoning -- a per-route wait field cannot hold a node-keyed override; the
transfer wait table is keyed (FROM_LINE, TO_LINE, BOARD_STOP); WAIT_TIME=0
declares a BRANCH, never a zero wait; BOARD_STOP is recovered positionally
and VERIFIED against the deck's stop sequence before anything is written --
lives in that tool's docstring. It was accepted by reproducing this
project's validated xferwait tables byte for byte, 15 of 15, on all three
scenarios (2026-08-15).

RUNS AFTER rts3 + tnw2: the stop table it reads is the BUILT route system's,
with Node_ID filled by TagRouteStopsWithNode. Emits one table per transit
period, because each period has its own `.tnw` and `TransferWaitTable`
names ONE table. Bind with the PROPERTY, not a setter:

    o.TransferWaitTable = <path>

Run:  python tnw1c_xfer_wait_table.py [scenario ...]
"""

import os
import sys

CUBE_SKILL_SCRIPTS = os.path.expanduser(
    os.path.join("~", ".claude", "skills", "cube-to-transcad", "scripts"))
sys.path.insert(0, CUBE_SKILL_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cube_wait_curves            # noqa: E402

from scenarios import selected     # noqa: E402

from tnw1b_wait_curves import PT_DIR, FACTOR_FILES, PERIODS  # noqa: E402

PERIOD_NAMES = "am4,md6,pm3,ev2,ni9"


def run(scen):
    print("[%s]" % scen["name"])
    tr = os.path.join(scen["scen_dir"], "input", "transit")
    argv = ["--system", os.path.join(PT_DIR, "PTsystem.txt"),
            "--lines", scen["lin_deck"],
            "--periods", str(PERIODS),
            "--stops-table", os.path.join(tr, "rts", "TransitRoutesS.bin"),
            "--routes-table", os.path.join(tr, "rts", "RoutesIn.bin"),
            "--xfer-out-dir", tr,
            "--period-names", PERIOD_NAMES]
    for f in FACTOR_FILES:
        argv += ["--factor", os.path.join(PT_DIR, f)]
    cube_wait_curves.main(argv)


if __name__ == "__main__":
    for _s in selected(sys.argv):
        run(_s)
