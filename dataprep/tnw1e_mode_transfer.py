"""Build the mode-transfer table: Cube's per-boarding fare and penalty.

Emits <scen>\\input\\transit\\mode_transfer.bin, one row per ordered pair of
transit modes in that scenario's mode table.

THE BUILDER LIVES IN THE CUBE SKILL. This file is the SACOG wrapper. The
reasoning -- why the table exists at all, the MODEXFARE enabler and its
clamp, why the diagonal is written even though it may be inert, the fixed
`From, To, Stop, Time, Fare` schema and the NULL `Stop` -- lives in
`cube_mode_table.py`'s `build_transfers` and `write_transfers`. It was
accepted by reproducing this project's validated `mode_transfer.bin` BYTE FOR
BYTE on all three scenarios (2026-08-15), parsing `FAREFROMFS` out of the raw
`PTfare.txt` rather than the pt1-staged table.

IT IS PASSED THIS PROJECT'S OWN MODE TABLE, NOT A REBUILT ONE. The skill tool
can assign mode ids itself, but SACSIM's mode table is a superset of what that
tool emits (IMP_FLD per period, timefac_fields, the linter's `Mode` column),
so `tnw1d_mode_table.py` stays the authority. Handing `build_transfers` the
rows of `mode_table.bin` means the transfer table is keyed by the ids this
project actually assigned; letting the skill tool re-derive them would work
today and could drift silently tomorrow.

WHAT SACSIM SPECIFICALLY CODES, checked rather than assumed:

  - **`XFERPEN` is NOT CODED ANYWHERE** in SACSIM's factor files, so Cube
    defaults the mode-pair penalty to 0 and the `Time` column carries the
    boarding penalty alone. The file does code `xferfactor=2.0`, which reads
    like a transfer penalty and is not one -- Bentley defines XFERFACTOR as
    the weighting factor APPLIED TO XFERPEN, and 2.0 x 0 is 0. The skill
    tool's `check_xferpen` detector re-confirms this on every run and prints
    nothing while it holds.
  - `Prohibit` is not emitted: Cube bans nothing between modes here. A
    submode network's exclusions come from `DELMODE`, which lands in the mode
    table's net-definition columns.
  - `Wait Override` is not emitted: SACSIM's timed transfers are keyed by
    NODE, so they belong in the transfer WAIT table `tnw1c` builds.

Run:  python tnw1e_mode_transfer.py [scenario ...]
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
CUBE_SKILL_SCRIPTS = os.path.expanduser(
    os.path.join("~", ".claude", "skills", "cube-to-transcad", "scripts"))
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, CUBE_SKILL_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb                                    # noqa: E402
from cube_mode_table import (parse_fare, parse_factor,      # noqa: E402
                             build_transfers, write_transfers,
                             check_xferpen)

from scenarios import selected                              # noqa: E402
from tnw1b_wait_curves import PT_DIR, FACTOR_FILES          # noqa: E402


def run(scen):
    name = scen["name"]
    tr = os.path.join(scen["scen_dir"], "input", "transit")

    _, modes = read_ffb(os.path.join(tr, "mode_table.bin"))
    fare = parse_fare(os.path.join(PT_DIR, "PTfare.txt"))

    rows, n_clamped = build_transfers(modes, fare)
    out = os.path.join(tr, "mode_transfer.bin")
    write_transfers(out, rows)

    # Re-confirm the XFERPEN assumption on every run rather than trusting the
    # docstring above. Silence means the mode-pair penalty is genuinely 0.
    factors = {c: parse_factor(os.path.join(PT_DIR, f))
               for c, f in zip(("walk", "mustcom", "mustlrt", "onlyloc"),
                               FACTOR_FILES)}
    coded = check_xferpen(factors)
    if coded:
        raise SystemExit("%s: XFERPEN is coded (%s) and this table does not "
                         "carry it. The Time column would understate the "
                         "transfer penalty." % (name, coded))

    transit = [m for m in modes if (m["TYPE"] or "").strip() == "T"]
    diag = [r for r in rows if r["From"] == r["To"]]
    print("[%s] %d transit modes -> %d rows in %s"
          % (name, len(transit), len(rows), os.path.basename(out)))
    print("   fare  min %.2f  max %.2f  zero cells %d"
          % (min(r["Fare"] for r in rows), max(r["Fare"] for r in rows),
             sum(1 for r in rows if r["Fare"] == 0)))
    print("   time  distinct boarding penalties %s"
          % sorted({r["Time"] for r in rows}))
    print("   diagonal rows %d, of which %d carry a nonzero fare"
          % (len(diag), sum(1 for r in diag if r["Fare"] > 0)))
    print("   enabler clamped %d cells to 0 -- those transfers will be "
          "charged %.2f where Cube charges 0.00"
          % (n_clamped, transit[0]["MODEXFARE"]))
    print("   XFERPEN not coded, re-confirmed")


def main(argv):
    for scen in selected(argv):
        run(scen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
