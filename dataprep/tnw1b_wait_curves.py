"""Evaluate Cube's wait curves per route and emit the pathfinder's wait fields.

THE BUILDER LIVES IN THE CUBE SKILL. This file is the SACOG wrapper: it maps
each scenario's paths onto `cube_wait_curves.py` and nothing else. The
reasoning -- Cube reads wait off the WAITCRVDEF curve rather than half the
headway; WAITFACTOR is a weight and never enters the ACTUAL-wait fields; the
node-keyed pulse overrides cannot ride a per-route field -- lives in that
tool's docstring. It was accepted by reproducing this project's validated
route_wait.bin byte for byte on all three scenarios (2026-08-15), parsing
the raw PT files directly rather than the pt1-staged tables.

SACSIM specifics the wrapper carries:

  - All four PT factor files are passed, so the tool VERIFIES the wait
    configuration is identical across the path types instead of assuming it
    (one set of route fields serves every class).
  - The PT support files are shared across scenarios (byte-identical
    between 2035 and 2050; 2020 has no PT support files of its own either,
    estimated-tier, so every scenario reads the same set from the 2035
    delivery). This is unrelated to S-01 (station links), which 2020 now
    ships its own copy of, CLOSED 2026-09-15.
  - Curve 1 (initial) is a real curve; curve 2 (transfer) is exactly half
    the headway, so `InterArrival: 0.5` carries it and TN_XWAIT needs no
    override. The tool re-proves both on every run.

Run:  python tnw1b_wait_curves.py [scenario ...]
"""

import os
import sys

CUBE_SKILL_SCRIPTS = os.path.expanduser(
    os.path.join("~", ".claude", "skills", "cube-to-transcad", "scripts"))
sys.path.insert(0, CUBE_SKILL_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cube_wait_curves            # noqa: E402

from scenarios import selected     # noqa: E402

PT_DIR = r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\input"
FACTOR_FILES = ["PTfactor.txt", "PTfactor.mustcom.txt",
                "PTfactor.mustlrt.txt", "PTfactor.onlyloc.txt"]
PERIODS = 5


def run(scen):
    print("[%s]" % scen["name"])
    argv = ["--system", os.path.join(PT_DIR, "PTsystem.txt"),
            "--lines", scen["lin_deck"],
            "--periods", str(PERIODS),
            "--route-wait-out",
            os.path.join(scen["scen_dir"], "input", "transit",
                         "route_wait.bin")]
    for f in FACTOR_FILES:
        argv += ["--factor", os.path.join(PT_DIR, f)]
    cube_wait_curves.main(argv)


if __name__ == "__main__":
    for _s in selected(sys.argv):
        run(_s)
