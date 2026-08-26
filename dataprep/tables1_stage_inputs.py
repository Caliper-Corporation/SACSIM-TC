"""R2.3 -- stage the shared and per-scenario table / DaySim inputs.

Copies the files `analysis\\DATA_INVENTORY.md` classifies as GENUINE MODEL
INPUT into each scenario tree, and copies nothing else.

    <scen>\\input\\tables\\    lookup and parameter tables the deck reads
    <scen>\\input\\daysim\\    what the DaySim seam needs

WHY THIS IS A SCRIPT AND NOT A COPY COMMAND
-------------------------------------------
The delivery mixes real inputs with the prototype conversion's own OUTPUTS in
the same folders, and a feedback model additionally saves a prior run's output
back as a warm-start seed. Copying a directory wholesale therefore imports
files the converted model is supposed to PRODUCE, and nothing downstream ever
reports it -- the model reads a stale answer and looks like it worked.

So every file here is named individually and traced to its classification.
`DATA_INVENTORY.md` is the authority; this script is that document made
executable. If a file is not listed there as input, it does not get copied,
and adding one to this list means updating that document in the same change.

WHAT IS DELIBERATELY NOT STAGED
-------------------------------
- `_trip.bin` / `_trip.tsv` and the rest of `DaySim Outs`. That is the 2020
  run's OUTPUT. It is the validation reference (see `validation\\`), and it is
  what the converted model must eventually reproduce, so staging it as an
  input would let the seam appear to close without ever running DaySim.
- `ODTrips.mtx`, `sacog_flow_*.bin`, `LinkID.bin`, `acname.bin`, `tp.bin`.
  Prototype output, per DATA_INVENTORY.
- `capclass.bin`. Genuine lookup, but the converted model derives capclass
  from the network; it is kept as a cross-check, not an input.

Run:  python tables1_stage_inputs.py [scenario ...] [--dry-run]
"""

import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scenarios import PARAMS_DIR, selected  # noqa: E402

CLIENT = r"C:\projects\SACOG\from_client"
WORK35 = r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035"
WORK50 = r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2050"

# ---- shared across every scenario, per DATA_INVENTORY "Shared across scenarios"
# Sourced from the 2035 tree, which is where the delivery puts them. They are
# byte-compared against 2050 below, so a silent difference cannot pass.
# These five are byte-identical across the three delivered scenarios, but
# that is a fact about the delivery and not a rule: every one of them is a
# POLICY LEVER or a district geography an agency may legitimately vary by
# scenario. A fare-policy scenario is exactly as valid as a network scenario.
# So they are staged PER SCENARIO even though today all three copies agree.
# What must not vary by scenario is ESTIMATED, and that list is below.
SHARED_TABLES = [
    (WORK35 + r"\run_folder\RAD_UserFee.csv", "RAD_UserFee.csv"),
    (WORK35 + r"\run_folder\TAZ21.dbf", "TAZ21.dbf"),
    (WORK35 + r"\run_folder\TAZ21RAD07.txt", "TAZ21RAD07.txt"),
    (WORK35 + r"\run_folder\transit_lanes.csv", "transit_lanes.csv"),
    (WORK35 + r"\input\PTfare.txt", "PTfare.txt"),
]

# ---- THE ESTIMATED TIER. Staged ONCE, into `converted_model\parameters\`,
# and never into a scenario folder.
#
# The test that puts a file here is not "identical in all three delivered
# scenarios" -- that is a sample of size three, and it says what SACOG
# happened not to vary rather than what an agency may vary. The test is
# whether the value was derived from observed data (a household survey, a
# boarding count, an estimated logit) or, put more usefully, whether a
# competent modeller would change it between scenarios. Two scenarios that
# disagree about an estimated relationship are not comparable, and the model
# then measures the analyst rather than the policy.
#
# `airport_mc_coef.bin` belongs to this tier too but is not listed here: it
# is BUILT by `airport1_coefficients.py`, which writes it into this folder.
#
# `PTfare_old.txt` is deliberately not staged anywhere: it is the superseded
# fare year that `live_lines` exists to skip, and staging it invites reading
# it.
ESTIMATED = [
    (WORK35 + r"\input\sacfftpp.txt", "sacfftpp.txt"),
    (WORK35 + r"\input\airportsurvey.dbf", "airportsurvey.dbf"),
    (WORK35 + r"\input\todfactors.txt", "todfactors.txt"),
    (WORK35 + r"\input\PTsystem.txt", "PTsystem.txt"),
    (WORK35 + r"\input\PTfactor.txt", "PTfactor.txt"),
    (WORK35 + r"\input\PTfactor.onlyloc.txt", "PTfactor.onlyloc.txt"),
    (WORK35 + r"\input\PTfactor.mustlrt.txt", "PTfactor.mustlrt.txt"),
    (WORK35 + r"\input\PTfactor.mustcom.txt", "PTfactor.mustcom.txt"),
]
SHARED_DAYSIM = [
    (WORK35 + r"\run_folder\sacsim_roster_mat.csv", "sacsim_roster_mat.csv"),
    (WORK35 + r"\daysim\sacog_taz_indexes.dat", "sacog_taz_indexes.dat"),
    (WORK35 + r"\daysim\sacog_roster.combinations.csv",
     "sacog_roster.combinations.csv"),
    # NOT an input. This is an OUTPUT of Cube step 3, and an earlier vintage
    # of one: 46 lots keyed by network node id and carrying a header, where
    # the delivered script writes 76 keyed by record number and no header.
    # Staged as a BOOTSTRAP so the DaySim seam can be exercised before
    # Initialization.rsc has run; `Init Park And Ride Data` overwrites it.
    # S-17. Delete this line once the converted model produces it in a run.
    (WORK35 + r"\daysim\p_r_Nodes.dat", "p_r_Nodes.dat"),
]


# The two DaySim `.properties` files are PER SCENARIO, not shared, and this
# script's own 2035-against-2050 guard is what caught it -- DATA_INVENTORY
# had them in the shared list.
#
# They differ in exactly THREE lines, all of them input PATHS
# (RawParcelPath, RawHouseholdPath, RawPersonPath); every behavioural
# parameter is byte-identical between the two years. That is worth recording
# rather than just working around, because it is what makes
# `validation/ref_walk_term.py` legitimate: it reads its walk-speed and
# availability constants out of the 2035 file and applies them to the 2020
# reference run, which is only sound if the behavioural half is
# scenario-invariant. It is.
#
# 2020 has no properties file anywhere in the delivery, so it borrows 2035's
# -- the same class of substitution as S-01, and safe for the same measured
# reason: the paths the conversion parameterizes as Args anyway, and the
# behaviour is identical.
DAYSIM_PROPERTIES = {
    "2020": WORK35 + r"\run_folder",     # borrowed; see above
    "2035": WORK35 + r"\run_folder",
    "2050": WORK50 + r"\run_folder",
}

# ---- per scenario. `tolls.csv` is NOT shared: it differs between 2035 and
# 2050, which DATA_INVENTORY calls out explicitly.
PER_SCEN = {
    "2020": {
        # S-21, DECIDED 2026-08-24: 2020 BORROWS 2035's gateway tables.
        #
        # No 2020 `ixxi.dbf` or `thru.dbf` exists anywhere in the delivery and
        # none is being requested. Without them the base year cannot reach
        # External Model, Airport Model or Auxiliary Demand, and therefore
        # cannot reach the highway assignment -- which is the only route to
        # the three comparisons chapter 11 of the documentation publishes for
        # 2020 (regional VMT, the link validation statistics, and transit
        # boardings by service type).
        #
        # THIS IS NOT THE SAME CLASS OF BORROW AS THE PROPERTIES FILES ABOVE.
        # Those are behavioural constants and are byte-identical between
        # years. These are ABSOLUTE DAILY TRIP VOLUMES at the thirty gateways
        # and they grow with time, so 2035's numbers are too big for 2020.
        # Measured on the two years the delivery does contain, 2035 against
        # 2050 over fifteen years:
        #
        #     person IX/XI trips   +4.55%   (0.297% a year)
        #     through auto AUXX   +19.8%
        #     through 3+ axle     +26.5%
        #
        # Extrapolated back the same span, 2035 overstates a 2020 gateway
        # table by roughly those amounts. The trips are long, so the bias
        # lands on VMT; it is estimated at about 1 to 2 percent of regional
        # VMT and it is stated in S-21 rather than corrected here. Scaling
        # the tables back would substitute an invented number for a borrowed
        # one, and a borrowed one is at least traceable to a file.
        # The toll half of S-21, DECIDED 2026-08-24 on the same call. It is
        # a WEAKER act than the two above: all three networks code the
        # SAME 79 toll segments on the SAME 598 links, so 2020 is fully
        # tolled infrastructure that was delivered with no rates. This is
        # a price on infrastructure that is present, which is the S-01
        # class of borrow, not the demand class. Without it the 2020
        # assignment runs UNPRICED on 598 links.
        "tables": [(WORK35 + r"\run_folder\2035_ixxi.dbf", "ixxi.dbf"),
                   (WORK35 + r"\run_folder\2035_thru.dbf", "thru.dbf"),
                   (WORK35 + r"\run_folder\tolls.csv", "tolls.csv")],
        "daysim": [(CLIENT + r"\SACSIM inputs\2020_raw_parcel.csv",
                    "raw_parcel.csv"),
                   (CLIENT + r"\SACSIM inputs\2020_raw_household.txt",
                    "raw_household.txt"),
                   (CLIENT + r"\SACSIM inputs\2020_raw_person.txt",
                    "raw_person.txt")],
    },
    "2035": {
        "tables": [(WORK35 + r"\run_folder\tolls.csv", "tolls.csv"),
                   (WORK35 + r"\run_folder\2035_ixxi.dbf", "ixxi.dbf"),
                   (WORK35 + r"\run_folder\2035_thru.dbf", "thru.dbf")],
        "daysim": [(WORK35 + r"\run_folder\2035_raw_parcel.txt",
                    "raw_parcel.txt"),
                   (WORK35 + r"\run_folder\2035_raw_household.txt",
                    "raw_household.txt"),
                   (WORK35 + r"\run_folder\2035_raw_person.txt",
                    "raw_person.txt"),
                   (WORK35 + r"\daysim\raw_parcel_pnr.dat",
                    "raw_parcel_pnr.dat")],
    },
    "2050": {
        "tables": [(WORK50 + r"\run_folder\tolls.csv", "tolls.csv"),
                   (WORK50 + r"\run_folder\2050_ixxi.dbf", "ixxi.dbf"),
                   (WORK50 + r"\run_folder\2050_thru.dbf", "thru.dbf")],
        "daysim": [(WORK50 + r"\run_folder\2050_raw_parcel.txt",
                    "raw_parcel.txt"),
                   (WORK50 + r"\run_folder\2050_raw_household.txt",
                    "raw_household.txt"),
                   (WORK50 + r"\run_folder\2050_raw_person.txt",
                    "raw_person.txt"),
                   (WORK50 + r"\daysim\raw_parcel_pnr.dat",
                    "raw_parcel_pnr.dat")],
    },
}


def stage(pairs, dest, dry):
    """Copy (src, name) pairs into dest. Returns (copied, missing)."""
    copied, missing = [], []
    for src, name in pairs:
        if not os.path.exists(src):
            missing.append((src, name))
            continue
        if not dry:
            os.makedirs(dest, exist_ok=True)
            shutil.copy2(src, os.path.join(dest, name))
        copied.append((name, os.path.getsize(src)))
    return copied, missing


def main(argv):
    dry = "--dry-run" in argv
    scens = selected([a for a in argv if not a.startswith("-")])

    # The shared set is taken from the 2035 tree; prove it really is shared
    # rather than assuming, since a silent difference would put one
    # scenario's file into all three.
    print("shared-input check, 2035 against 2050:")
    for src, name in SHARED_TABLES + SHARED_DAYSIM + ESTIMATED:
        alt = src.replace(WORK35, WORK50)
        if os.path.exists(src) and os.path.exists(alt):
            same = open(src, "rb").read() == open(alt, "rb").read()
            print("  %-34s %s" % (name, "identical" if same else
                                  "*** DIFFERS -- treat as per-scenario ***"))
        elif os.path.exists(src):
            print("  %-34s only in 2035 (no 2050 copy to compare)" % name)
    print()

    # ---- the estimated tier, staged ONCE. This runs whichever scenarios
    # were named, because it is not a scenario's file: it is the model's.
    total_missing = []
    copied, missing = stage(ESTIMATED, PARAMS_DIR, dry)
    print("== estimated parameters (model-level, one copy) ==")
    print("  %-7s %2d file(s), %.1f MB -> %s"
          % ("params", len(copied),
             sum(sz for _, sz in copied) / 1e6, PARAMS_DIR))
    for n, sz in copied:
        print("      %-34s %10.1f KB" % (n, sz / 1e3))
    for src, n in missing:
        print("      MISSING %-26s <- %s" % (n, src))
    total_missing += missing
    print()

    for s in scens:
        name, root = s["name"], s["scen_dir"]
        spec = PER_SCEN.get(name, {"tables": [], "daysim": []})
        props = DAYSIM_PROPERTIES.get(name)
        extra_daysim = list(spec["daysim"])
        if props:
            for f in ("config.sacsim.trips.properties",
                      "config.sacsim.wkscloc.properties"):
                extra_daysim.append((os.path.join(props, f), f))
        spec = dict(spec, daysim=extra_daysim)
        print("== %s ==" % name)
        for kind, shared, extra in (
                ("tables", SHARED_TABLES, spec["tables"]),
                ("daysim", SHARED_DAYSIM, spec["daysim"])):
            dest = os.path.join(root, "input", kind)
            copied, missing = stage(shared + extra, dest, dry)
            print("  %-7s %2d file(s), %.1f MB -> %s"
                  % (kind, len(copied),
                     sum(sz for _, sz in copied) / 1e6, dest))
            for n, sz in copied:
                print("      %-34s %10.1f KB" % (n, sz / 1e3))
            for src, n in missing:
                print("      MISSING %-26s <- %s" % (n, src))
            total_missing += missing

        # The per-scenario transit SOURCE files. Paths come from
        # `scenarios.py` rather than being repeated here, so there is ONE
        # definition of where each scenario's deck lives -- and 2020's
        # station_links stays visibly the borrowed 2035 file (S-01) instead
        # of being silently re-pointed in a second place.
        tsrc = [(s["lin_deck"], "tranline.lin"),
                (s["transit_links"], "transit_links.csv"),
                (s["station_links"], "station_links.csv"),
                (s["pnr_dbf"], "PNR.dbf")]
        dest = os.path.join(root, "input", "transit", "source")
        copied, missing = stage(tsrc, dest, dry)
        print("  %-7s %2d file(s), %.1f MB -> %s"
              % ("transit", len(copied),
                 sum(sz for _, sz in copied) / 1e6, dest))
        for n, sz in copied:
            print("      %-34s %10.1f KB" % (n, sz / 1e3))
        for src, n in missing:
            print("      MISSING %-26s <- %s" % (n, src))
        total_missing += missing
        print()

    if dry:
        print("DRY RUN -- nothing was written.")
    if total_missing:
        print("%d file(s) missing. A missing input is a DELIVERY GAP to "
              "register, not a path to guess at." % len(total_missing))
        return 1
    print("All staged. Nothing classified as prototype output was copied;")
    print("see the module docstring for what is deliberately excluded.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
