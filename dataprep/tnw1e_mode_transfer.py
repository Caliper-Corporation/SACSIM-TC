"""Build the mode-transfer table: Cube's per-boarding fare and penalty.

Emits <scen>\\input\\transit\\mode_transfer.bin, one row per ordered pair of
transit modes in that scenario's mode table.

WHY THIS TABLE EXISTS AT ALL
----------------------------
Cube charges TWO things at every boarding that TransCAD charges once per path:

    IBOARDFARE / FAREFROMFS   the fare
    BRDPEN                    the boarding penalty, by Cube mode

`Fare({Type: "Flat", RouteFareField: "TN_FARE"})` charges the boarded route's
fare ONCE PER PATH, and `ModeTimeFields({InitialPenalty: "BRDPEN"})` is
documented as "the penalty assessed for the FIRST boarding". So a two-boarding
trip comes out one fare and one penalty short unless the second boarding is
priced somewhere else. This table is that somewhere else.

The failure it prevents is not cosmetic. Measured on MWCOG Gen3, leaving the
boarding penalty out of the transfer machinery produced a transfer COUNT 1.23x
the reference while the reported per-transfer penalty was exactly right -- the
paths were wrong, and the number you would have checked looked fine.

THE FIXED SCHEMA: `From, To, Stop, Time, Fare`
----------------------------------------------
Those spellings come from the example Caliper ships at
`<My Documents>\\Caliper\\TransCAD 10.0\\Tutorial\\ModeTransferTable.bin`, read
out of its `.DCB`. The product help writes them as prose labels ("From-Mode",
"Transfer Penalty") that match no real column.

It matters even though `ModeTransfers()` names every column explicitly: the
API accepts any names and returns 1, while the FARE reader and the Public
Transport Network Settings dialog reject anything else. The dialog is the check
that catches it, with `Not a valid Mode-to-mode Transfer Table: Field "FROM"
not found`.

`Stop` is left NULL on every row. The help: "Leaving a missing value in the
Stop field means that this transfer will be applied at any stop where the
public transport lines of these modes intersect." Cube's penalties and fares
are not stop-specific, so a null is the transcription, not a shortcut.

THE DIAGONAL IS DELIBERATE, AND IT IS THE UNCERTAIN PART
--------------------------------------------------------
Rows with `From = To` are written. Cube certainly charges on them: `FAREFROMFS`
has a live diagonal (boarding RT light rail having come from RT light rail
costs 0.25, not nothing), and `BRDPEN` applies to every boarding regardless of
what preceded it.

Whether TransCAD FIRES them is the open question. Caliper's own shipped example
carries a `1 -> 1` row with a 3-minute penalty, which is good evidence they are
meant to fire. Against that, a conversion elsewhere measured the charge firing
at mode CHANGES only. The two are not reconcilable from documentation, so the
rows go in -- they cost nothing if inert -- and the question is settled at skim
time by the uniform-fare test: set every route to the same fare, then read fare
per connected path against boardings. Per-boarding gives fare x boardings,
per-path gives exactly the fare.

If the diagonal turns out inert, what is lost is a same-fare-system reboarding,
which for SACSIM means RT bus to RT bus at 0.25. That is a common movement in
Sacramento, so the answer is worth having as a number rather than an assumption.

WHAT IS **NOT** IN THIS TABLE, AND WHY
--------------------------------------
`XFERPEN`, the mode-pair transfer penalty, is NOT CODED ANYWHERE in SACSIM's
factor files. Cube's default is 0. The file does code `xferfactor=2.0`, which
reads like a transfer penalty and is not one: Bentley defines XFERFACTOR as the
weighting factor APPLIED TO XFERPEN, and 2.0 x 0 is 0. So the whole mode-pair
penalty is zero and the `Time` column carries only the boarding penalty.

`Prohibit` is not emitted. Cube bans nothing between modes here; a submode
network's exclusions come from `DELMODE`, which lands in the mode table's
net-definition columns, not here.

`Wait Override` is not emitted. SACSIM's timed transfers are keyed by NODE, not
by mode pair, so they belong in the transfer WAIT table that
tnw1c_xfer_wait_table.py builds.

Run:  python tnw1e_mode_transfer.py [scenario ...]
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb, write_ffb, Field  # noqa: E402
from scenarios import selected              # noqa: E402


def run(scen):
    name = scen["name"]
    tr = os.path.join(scen["scen_dir"], "input", "transit")
    pt = os.path.join(tr, "pt")

    _, modes = read_ffb(os.path.join(tr, "mode_table.bin"))
    _, fromfs = read_ffb(os.path.join(pt, "pt_farefromfs.bin"))

    transit = [m for m in modes if (m["TYPE"] or "").strip() == "T"]
    if not transit:
        raise SystemExit("%s: mode_table.bin has no TYPE='T' rows" % name)

    # FAREFROMFS[from system][to system]. pt1_parse_support writes FromFS as the
    # system ALIGHTED from and ToFS as the system BOARDED, which is the
    # direction Cube states and the OPPOSITE of the way the statement reads.
    fare = {(r["FromFS"], r["ToFS"]): r["Fare"] for r in fromfs}

    # THE CHARGE IS MODEXFARE[to] + THIS CELL, so the enabler comes back out.
    # The stage will not run at all unless the mode-table column is nonzero
    # somewhere, and there is no way to say "enabled, charging nothing", so the
    # enabler is unavoidable and subtracting it is how the total lands on Cube's
    # number. It is read from the mode table rather than redeclared here: two
    # copies of the constant would drift, and the drift would show up as a
    # one-cent fare error nobody would chase.
    rows = []
    missing = set()
    n_clamped = 0
    for a in transit:
        for b in transit:
            key = (a["FARESYS"], b["FARESYS"])
            if key not in fare:
                missing.add(key)
                continue
            cell = fare[key] - b["MODEXFARE"]
            if cell < 0:
                n_clamped = n_clamped + 1
                cell = 0.0
            rows.append({"From": a["Mode_ID"], "To": b["Mode_ID"],
                         "Stop": None,
                         "Time": b["BRDPEN"],
                         "Fare": cell})
    if missing:
        raise SystemExit("%s: FAREFROMFS has no cell for fare-system pairs %s"
                         % (name, sorted(missing)))

    # A NEGATIVE ANYWHERE IN THE FARE COLUMN SILENTLY DISABLES THE WHOLE
    # TRANSFER-FARE STAGE. Cube permits negative FAREFROMFS as an interchange
    # discount, so this is a real possibility rather than a paranoid check, and
    # the failure gives no message at all -- the skim simply comes back with no
    # transfer fares in it. SACSIM codes none, and if a future fare year adds
    # one it has to be clamped and registered rather than carried.
    neg = [r for r in rows if r["Fare"] < 0]
    if neg:
        raise SystemExit("%s: %d negative transfer fares. A single negative "
                         "disables the entire transfer-fare stage with no "
                         "error. Clamp and register instead of carrying them."
                         % (name, len(neg)))
    # The stage also needs a nonzero fare SOMEWHERE to run at all.
    if not any(r["Fare"] > 0 for r in rows):
        raise SystemExit("%s: every transfer fare is zero -- the stage will "
                         "not run and the column will read as bound" % name)

    fields = [
        Field("From", "I", 1, 4, descr="Mode_ID alighted from"),
        Field("To", "I", 5, 4, descr="Mode_ID boarded"),
        Field("Stop", "I", 9, 4,
              descr="NULL means any stop where the two modes' lines intersect. "
                    "Cube's penalties and fares are not stop-specific."),
        Field("Time", "R", 13, 8, decimals=4,
              descr="Cube BRDPEN of the BOARDED mode, in minutes. XFERPEN is "
                    "not coded in SACSIM and defaults to 0, so the mode-pair "
                    "penalty contributes nothing and this column carries the "
                    "boarding penalty alone."),
        Field("Fare", "R", 21, 8, decimals=4,
              descr="Cube FAREFROMFS minus the mode table's MODEXFARE enabler, "
                    "clamped at zero. The engine charges MODEXFARE[To] plus "
                    "this, so the pair sums back to Cube's own fare except "
                    "where Cube codes exactly 0.00, which comes out at the "
                    "enabler. Bound with FareMethod 'Add'; the base it adds to "
                    "is 0 because a flat route fare is charged once per path."),
    ]

    out = os.path.join(tr, "mode_transfer.bin")
    write_ffb(out, fields, rows)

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
    print("   enabler clamped %d cells to 0 -- those transfers will be charged "
          "%.2f where Cube charges 0.00"
          % (n_clamped, transit[0]["MODEXFARE"]))


def main(argv):
    for scen in selected(argv):
        run(scen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
