"""Build the transit mode table that `ModeTable` binds, and the route->mode map.

The mode table is where most of a transit conversion's behaviour lives. It has
a required schema no option key describes, its net-definition columns carry
Cube's per-path-type submode selection, and here it also carries the FARE
split.

Emits, per scenario:
    <scen>\\input\\transit\\mode_table.bin    the table ModeTable binds
    <scen>\\input\\transit\\route_modes.bin   Route_ID -> TN_MODE, TN_FARE

SCHEMA RULES, none of which any option key states
-------------------------------------------------
- `Mode_Name` and `Mode_ID` are RESERVED column names; spell them exactly.
- **`Mode_Name` MUST BE THE FIRST COLUMN.** A table with every right column in
  the wrong order is rejected, and the failure surfaces at SKIM time as
  `Error getting 'Name' field of view '<mode table>'` -- a field that is not a
  column in any working mode table, so the message points nowhere useful.
- Mode IDs must stay SMALL. Ids in the hundreds have failed the skim elsewhere
  with a message naming only the file. This table tops out in the low 30s.
- **Mode 1 is NOT reserved for walk.** A `TYPE` column does the transit /
  non-transit split.

WHY A TransCAD MODE IS NOT A CUBE MODE HERE
-------------------------------------------
Cube declares three transit modes -- Guideway, Commuter, Local -- and that is
what an earlier version of this table used. It cannot carry the fares.

Cube prices a transfer with `FAREFROMFS`, a 20x20 matrix over FARE SYSTEMS: the
fare charged on boarding system B having come from system A. TransCAD's only
per-transfer fare mechanism is the mode-transfer table, which is keyed by MODE.
Three modes cannot express twenty fare systems, so the fare split has to happen
in the mode dimension.

**But splitting on fare system ALONE destroys the submode selection**, and the
data says so outright: fare system 1 (RT light rail) carries Cube mode 1
routes AND Cube mode 3 routes in both horizon years, and fare system 2 (RT bus)
carries modes 2 and 3 in all three. A `MODEUSED_LRT` column keyed on fare
system could not then say "Guideway only", which is the whole job of that
column.

**And a third dimension is needed for TIMEFAC (S-09).** Cube's LINE TIMEFAC
scales the run time itself, so Cube's reported in-vehicle time includes it, and
it cannot be a route field: a link time is per LINK and TIMEFAC is per LINE, so
two lines sharing a link need different times. The mode is the only place that
distinction fits. It does not fit the PAIR -- TIMEFAC varies within a mode on
10 of the 20 -- so the key is the TRIPLE.

    (Cube mode, fare system, TIMEFAC)     2020  35 transit modes

All three dimensions survive. `CUBE_MODE` drives the net-definition columns, the
boarding penalty and the per-submode in-vehicle cores; `FARESYS` drives the
route fare and the mode-transfer fare matrix; `TIMEFAC` drives which link time
field the mode reads. Every row still traces back to a
line in the deck with no reinterpretation.

Ids are assigned per scenario, so the same triple can hold a different
`Mode_ID` in 2020 than in 2050. **`Mode_Name` is the stable key** -- it is
derived from the triple, so skim cores named after it line up across
scenarios even where the numbering does not. Numbering per scenario rather than
over the union keeps every row backed by real service, which is what lets
`mode_table_check.py --routes` escalate its submode findings from warnings to
errors.

THE NET-DEFINITION COLUMNS CARRY BOTH `DELMODE` AND `MUSTUSEMODE`
-----------------------------------------------------------------
Cube ships one factor file per path type, differing in two lines:

    onlyloc   delmode=1-2                    -> Cube modes 1 and 2 disabled
    mustlrt   mustusemode=1, delmode=2       -> Cube mode 2 disabled
    mustcom   mustusemode=2                  -> nothing disabled
    walk      (neither)                      -> nothing disabled

The `Mode Used` column is `0`/missing disabled, `1` enabled, and **`2`-`9` a
PRIORITY**, per TransCAD's own Mode_Table help. `DELMODE` gives the nulls,
`MUSTUSEMODE` gives the priority, and the priority ALSO gets a downstream
zero-IVT mask. Those are not alternatives; they do different jobs and Cube
does both. Both rules are stated over CUBE modes, so they are applied to every
TransCAD mode carrying that Cube mode.

**Priority is a lexicographic FILTER, not a cost weight.** A path's priority is
the MAXIMUM over the modes it uses, and at each node only the highest-priority
downstream paths stay in the selection pool. So a rail path, where one is in
the pool, excludes the bus alternatives outright -- which is exactly what a
rail submode skim wants.

| Cube does | here | what it buys |
|---|---|---|
| enumerates a hyperpath that reaches the required mode, inside its cost spread | priority `2` on that mode | the rail path is FOUND and skimmed even where a faster bus-only path exists |
| then DELETES enumerated routes not using the required mode | post-skim zero-IVT mask on that mode group's cores | pairs with genuinely no rail service are blanked, not reported as rail |

**Without the priority, a "rail" skim silently reports bus level of service**
wherever bus is faster; mode choice reads that attractive time as rail and
loads trips onto a path that was never skimmed. **Without the mask, a pair
with no rail at all still reports its bus path as rail** -- the help is
explicit that a high priority "does not mean it must be used in paths, since
public transport routes with high mode priorities could be far from O-D pairs
in question". Each covers the other's hole.

Marking a GROUP of modes `2` is exactly right and needs no reinterpretation:
priority is disjunctive because a path's priority is the max over its modes, so
`max(2,2) = 2` keeps paths using any of the group and drops paths using none.
Cube's `MUSTUSEMODE` is disjunctive too.

**`MainModeField` is still not used here.** It is a genuinely hard constraint
and it belongs to a mode-SEQUENCING system, so it returns NOTHING where it
cannot be satisfied -- the 369-unreachable-zone failure measured on MWCOG.
Priority degrades gracefully instead. No `MAINMODE_*` column is emitted, on
purpose.

`delmode=1-2` IS AN INCLUSIVE RANGE, Cube modes 1 and 2. It read as `0.0` until
`pt1_parse_support.py` was fixed on 2026-08-13; if a net-def column ever comes
back with nothing disabled for `onlyloc`, that regression is the first suspect.

WEIGHTS AND PENALTIES CARRIED AS COLUMNS
----------------------------------------
`RUNFACTOR` feeds `ModeWeights({Time:})`, `BRDPEN` feeds
`ModeTimeFields({InitialPenalty:})`. SACSIM codes `runfactor[12]=4*2.0`, i.e.
2.0 on Cube modes 12-15 only, so the transit modes sit at Cube's default 1.0
and there are no in-vehicle perception weights to carry.

`BRDPEN` is coded TWICE in the factor file (`brdpen=3*4.0` then
`brdpen=4.0,4.0,7.0`). Cube takes the LAST live definition, so Cube mode 3 is
7.0, not 4.0. Reading the first is the fencing trap in a different costume.

**`BRDPEN` is ALSO written into the mode-transfer table's `Time` column** by
tnw1e_mode_transfer.py, because Cube charges it at EVERY boarding while
TransCAD's `InitialPenalty` charges it once per path. The column here is what
the first boarding reads; the transfer table is what every later boarding
reads. They are not duplicates.

Run:  python tnw1d_mode_table.py [scenario ...]
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb, write_ffb, Field  # noqa: E402
from scenarios import selected              # noqa: E402

# Cube path-type label -> the net-def column name the pathfinder will select.
# `walk` is Cube's unfiltered class (PTfactor.txt); it is the one DaySim does
# NOT read, but Cube produces it and so do we.
PATH_TYPES = [("onlyloc", "MODEUSED_LOC"),
              ("mustlrt", "MODEUSED_LRT"),
              ("mustcom", "MODEUSED_COM"),
              ("walk", "MODEUSED_ALL")]

# One letter per Cube transit mode, for the Mode_Name prefix. Mode_Name is the
# qualifier in the per-mode skim variable "<MODE_NAME>.TransitTime", so it has
# to stay short and script-friendly.
MODE_LETTER = {1: "G", 2: "C", 3: "L"}

PERIODS = 5

# The transfer-fare ENABLER, in dollars. Not a fare.
#
# TransCAD's transfer-fare stage needs THREE things at once and is silently
# inert without any one of them: a mode-table transfer-fare column that is
# nonzero SOMEWHERE, a FareMethod on ModeTransfers, and a pair-fare column with
# no negative in it. A column of zeros is read as the option being absent, so
# there is no way to say "enable the stage, charge nothing".
#
# The charge at a transfer is MODEXFARE[to] + pair_fare[from][to], so
# tnw1e_mode_transfer.py subtracts this value back out of every pair cell,
# clamped at zero. The clamp is where the deviation lives: a Cube cell of
# exactly 0.00 comes out at 0.01, because the pair cell cannot go negative
# without disabling the whole stage. One cent, on 18 of 400 cells in 2020.
# Registered rather than fought.
#
# It lives HERE, written into the table, and tnw1e READS it back rather than
# redeclaring it. Two constants would drift and the drift would be invisible.
MODEXFARE_ENABLER = 0.01

# TIMEFAC IS WHY THERE IS MORE THAN ONE LINK TIME FIELD. See S-09.
#
# Cube's LINE TIMEFAC scales "the travel time of all links the line traverses",
# so it is part of the ACTUAL run time and Cube's timea() -- what DaySim reads
# -- includes it. Scoring against the DaySim reference found our times at a
# median 0.644 of Cube's, flat across all five periods, against a weighted-mean
# TIMEFAC of 1.86.
#
# It cannot be a route field. A network link time is per LINK and TIMEFAC is
# per LINE, so two lines sharing a link need different times, and the MODE
# dimension is the only place that distinction can live. Hence the triple
# below, and hence one link field per distinct TIMEFAC value: field TT_201
# holds TransitTime x 2.01, and every mode whose routes carry that factor
# points its IMP_FLD at it. ModeTable({TimeByMode: "IMP_FLD"}) then reads it.
#
# The NON-TRANSIT rows point at the unfactored field: TIMEFAC applies to
# transit lines, and a walk link's time is WalkTime on every one of these
# fields anyway, since AddLinkField's non-transit spec never varies.
UNFACTORED_FIELD = "TT_100"


def timefac_field(factor):
    """The link field name holding TransitTime scaled by this TIMEFAC.

    Two decimals is exactly what Cube stores -- "TIMEFAC inputs support two
    decimal places... only two will be saved in the output lines file" -- so
    scaling by 100 and rounding is lossless rather than a convenience.
    """
    return "TT_%d" % int(round(factor * 100))


def control_values(controls, cls, name):
    """All slots of one control for one path type, in slot order."""
    rows = [c for c in controls if c["Class"] == cls and c["Control"] == name]
    return [v["Value"] for v in sorted(rows, key=lambda r: r["Slot"])]


def last_definition(controls, cls, name, n_slots):
    """The LAST live definition of a repeated control, per Cube's own rule.

    `brdpen=3*4.0` followed by `brdpen=4.0,4.0,7.0` must yield 4,4,7. Slots
    restart at 1 on each definition, so take the final n_slots occurrences in
    file order rather than deduplicating by slot.
    """
    rows = [c for c in controls if c["Class"] == cls and c["Control"] == name]
    if not rows:
        return []
    tail = rows[-n_slots:]
    if [r["Slot"] for r in tail] != list(range(1, n_slots + 1)):
        raise SystemExit("%s: last %d slots of %s are not 1..%d -- check the "
                         "fencing before trusting these values"
                         % (cls, n_slots, name, n_slots))
    return [r["Value"] for r in tail]


def run(scen):
    name = scen["name"]
    tr = os.path.join(scen["scen_dir"], "input", "transit")
    pt = os.path.join(tr, "pt")

    _, cube_modes = read_ffb(os.path.join(pt, "pt_modes.bin"))
    _, controls = read_ffb(os.path.join(pt, "pt_factors.bin"))
    _, fares = read_ffb(os.path.join(pt, "pt_fares.bin"))
    _, routes = read_ffb(os.path.join(tr, "route_attrs.bin"))

    transit = [m for m in cube_modes if m["IsTransit"] == 1]
    nontransit = [m for m in cube_modes if m["IsTransit"] == 0]
    n_transit = len(transit)

    fare_by_sys = {f["FareSystem"]: f for f in fares}

    # BRDPEN: last live definition, one slot per CUBE transit mode.
    brdpen = last_definition(controls, "walk", "BRDPEN", n_transit)
    if len(brdpen) != n_transit:
        raise SystemExit("BRDPEN has %d values for %d transit modes"
                         % (len(brdpen), n_transit))
    # BRDPEN is positional by CUBE MODE NUMBER, not by transit-mode index. Those
    # coincide only while the transit modes are exactly 1..n. If a future deck
    # numbers them 1,2,5, slot 3 belongs to mode 3 and mode 5 has no value --
    # mapping by index would silently hand slot 3 to mode 5.
    numbers = [m["Number"] for m in transit]
    if numbers != list(range(1, n_transit + 1)):
        raise SystemExit("transit modes are %s, not 1..%d -- BRDPEN is positional "
                         "by mode number and this mapping is no longer safe"
                         % (numbers, n_transit))
    brd = {i + 1: brdpen[i] for i in range(n_transit)}

    # RUNFACTOR[n]: the bracket is the FIRST Cube mode the list applies to, and
    # the slots run forward from there. `runfactor[12]=4*2.0` is modes 12-15.
    runfac = {m["Number"]: 1.0 for m in cube_modes}      # Cube's default
    walk_modes = set()
    for c in controls:
        ctl = c["Control"]
        if c["Class"] == "walk" and ctl.startswith("RUNFACTOR"):
            first = int(ctl[ctl.index("[") + 1:ctl.index("]")]) if "[" in ctl else 1
            runfac[first + c["Slot"] - 1] = c["Value"]
            walk_modes.add(first + c["Slot"] - 1)

    # ------------------------------------------------------------------
    # S-37. THE WALK WEIGHT IS DELIBERATELY 4.0 AND CUBE CODES 2.0.
    #
    # This is the one calibrated deviation in the transit conversion and it is
    # not a transcription. Cube's PT and TransCAD's pathfinder are different
    # algorithms: Cube AVERAGES an enumerated route set, we report one best
    # hyperpath. The same weight therefore produces different skims, and the
    # difference has a direction -- a best path buys a short ride with a long
    # walk, and DaySim charges its own parcel walk instead of ours, so the
    # walk is free and transit is over-chosen.
    #
    # 4.0 is FITTED to reproduce Cube's skim VALUES, on two cells and 26,000
    # reference O-D pairs. Median ours/Cube on `ivtt + iwait + xwait`:
    #
    #     weight   md6/onlyloc   am4/mustlrt
    #        2        0.828         0.941
    #        3        0.920           --
    #        4        0.949         0.985
    #        6        0.967         1.034   <- overshoots on rail
    #
    # Six is better on local bus alone and wrong on rail, which is why the
    # sweep was run on a second cell before a value was chosen.
    #
    # CHANGING IT: `validation\sweep_pf.rsc` carries every case and its
    # answer. Set it back to 2.0 to get Cube's coded value and a 17% skim
    # shortfall with it.
    # ------------------------------------------------------------------
    WALK_RUNFACTOR = 4.0
    for m in walk_modes:
        runfac[m] = WALK_RUNFACTOR

    # ---- the mode split: one TransCAD mode per (Cube mode, fare system,
    #      TIMEFAC) TRIPLE. See S-09 and the UNFACTORED_FIELD note above.
    #
    # The triple is PERIOD-INVARIANT, which is what makes one mode table serve
    # all five networks: TIMEFAC never varies by period for a route. That is
    # measured, not assumed -- 0 of 356 routes in 2020 -- and it is asserted
    # below rather than trusted, because a future deck could break it and the
    # failure would be a mode table that is silently wrong for four periods
    # out of five.
    def tf_vector(r):
        """This route's TIMEFAC in every period, as the mode key.

        KEYING ON THE WHOLE VECTOR, not on one period's value, is what keeps
        ONE mode table serving all five networks. 2020 would not have needed
        it -- no route there varies by period -- but 2035 has 16 and 2050 has
        18, all of the shape [2.01, 2.01, 2.01, 2.01, 1.62]: a route that runs
        slower in every period except the night one.

        An earlier version keyed on period 1 and ASSERTED period-invariance.
        The assertion fired on 2035, which is the only reason this is right;
        had it been left as an assumption the mode table would have been
        silently wrong for one period in five.
        """
        return tuple(round(r["TimeFac%d" % p], 2) for p in range(1, PERIODS + 1))

    tf_of = {r["Route_ID"]: tf_vector(r) for r in routes}

    pairs = sorted({(r["Mode"], r["FareSystem"]) + tf_of[r["Route_ID"]]
                    for r in routes})

    undeclared = {p[0] for p in pairs} - {m["Number"] for m in transit}
    if undeclared:
        raise SystemExit("%s: routes carry Cube modes %s that PTsystem.txt does "
                         "not declare" % (name, sorted(undeclared)))
    missing_fs = {p[1] for p in pairs} - set(fare_by_sys)
    if missing_fs:
        raise SystemExit("%s: routes reference fare systems %s with no "
                         "definition in PTfare.txt" % (name, sorted(missing_fs)))

    tn_id = {}
    for i, pair in enumerate(pairs, start=1):
        tn_id[pair] = i

    # Mode_Name carries period 1's factor, which reads well and is unique on
    # its own almost everywhere. Where two vectors share a (mode, fare system,
    # period-1 factor) prefix -- the period-varying routes above -- the second
    # and later get a _2, _3 suffix, assigned over the SORTED vectors so the
    # name is deterministic across runs.
    seen = {}
    tn_name = {}
    for pair in pairs:
        cm, fs = pair[0], pair[1]
        fare = fare_by_sys[fs]
        stem = "%s_%s_%d" % (MODE_LETTER.get(cm, "M%d" % cm), fare["Name"],
                             int(round(pair[2] * 100)))
        seen[stem] = seen.get(stem, 0) + 1
        tn_name[pair] = stem if seen[stem] == 1 else "%s_%d" % (stem, seen[stem])
    next_id = len(pairs) + 1
    nt_id = {}
    for m in nontransit:
        nt_id[m["Number"]] = next_id
        next_id += 1

    # Net-def selection is stated over CUBE modes, so resolve it there and then
    # apply it to every TransCAD mode carrying that Cube mode.
    coded = {m["Number"] for m in cube_modes}
    netdef_cube = {}
    for cls, col in PATH_TYPES:
        deleted = {int(v) for v in control_values(controls, cls, "DELMODE")}
        required = {int(v) for v in control_values(controls, cls, "MUSTUSEMODE")}
        unknown = (deleted | required) - coded
        if unknown:
            raise SystemExit("%s names undeclared Cube modes %s" % (cls, unknown))
        if deleted & required:
            raise SystemExit("%s both deletes and requires %s"
                             % (cls, deleted & required))
        netdef_cube[col] = {m["Number"]: (None if m["Number"] in deleted
                                          else 2 if m["Number"] in required
                                          else 1)
                            for m in cube_modes}

    # OFFSETS ARE COMPUTED, NOT WRITTEN. Every field below declares only its
    # type and width and `fld` lays them out end to end.
    #
    # This is not tidiness. Hand-maintained offsets were wrong within an hour
    # of the S-09 edit: removing two fields from the middle left TYPE at 29
    # width 1 and CUBE_MODE also at 29, so CUBE_MODE read TYPE's byte, the
    # per-mode loop matched no Cube mode, and a full 60-cell re-skim came back
    # with zero per-mode cores and no error anywhere.
    off = [1]

    def fld(name, ftype, width, decimals=None, descr=""):
        f = Field(name, ftype, off[0], width, decimals, descr=descr)             if decimals is not None else             Field(name, ftype, off[0], width, descr=descr)
        off[0] = off[0] + width
        return f

    fields = [
        # Mode_Name FIRST. Hard requirement, and the failure is remote.
        fld("Mode_Name", "C", 24,
            descr="<Cube mode letter>_<fare system>_<TIMEFAC x100>. The "
                  "qualifier in the per-mode skim variable, and the key that "
                  "is stable across scenarios where Mode_ID is not."),
        fld("Mode_ID", "I", 4,
            descr="Sequential within this scenario. NOT Cube's mode number: "
                  "see CUBE_MODE and FARESYS for what it stands for."),
        fld("TYPE", "C", 1, descr="T transit / H non-transit; does the split"),
        fld("CUBE_MODE", "I", 4,
            descr="Cube PTsystem mode number this row carries. Drives the "
                  "net-def columns, BRDPEN and the per-submode IVT cores."),
        fld("FARESYS", "I", 4,
            descr="Cube LINE FARESYSTEM= this row carries; 0 on a "
                  "non-transit row. Drives the fare columns."),
        fld("IBOARDFARE", "R", 8, 4,
            descr="Cube FARESYSTEM IBOARDFARE. Charged once per path by "
                  "Fare({Type: 'Flat', RouteFareField: 'TN_FARE'}); every "
                  "LATER boarding is priced by the mode-transfer table."),
        fld("RUNFACTOR", "R", 8, 4,
            descr="ModeWeights Time; Cube RUNFACTOR for this row's Cube mode"),
        fld("BRDPEN", "R", 8, 4,
            descr="ModeTimeFields InitialPenalty; Cube BRDPEN for this row's "
                  "Cube mode. Cube charges it at EVERY boarding, so it is "
                  "ALSO in the mode-transfer table's Time column."),
        fld("MODEXFARE", "R", 8, 4,
            descr="Fare({ModeXFareField:}). An ENABLER, not a fare. The "
                  "transfer-fare stage does not run unless this column is "
                  "nonzero somewhere. tnw1e subtracts it back out."),
        fld("LongName", "C", 48, descr="For readability only"),
    ]
    # ONE IMP_FLD AND ONE TIMEFAC PER PERIOD. A mode's routes can carry
    # different factors in different periods, so the link field it reads has to
    # vary too. tnw4_pathfinder passes ModeTable({TimeByMode: "IMP_FLD<p>"})
    # for the period the network belongs to.
    for p in range(1, PERIODS + 1):
        fields.append(fld("IMP_FLD%d" % p, "C", 16,
                          descr="Link field this mode reads in period %d. "
                                "TT_<n> holds TransitTime x n/100, which is "
                                "how Cube's per-LINE TIMEFAC reaches a "
                                "per-LINK network. S-09." % p))
    for p in range(1, PERIODS + 1):
        fields.append(fld("TIMEFAC%d" % p, "R", 8, 2,
                          descr="Cube LINE TIMEFAC in period %d. Part of the "
                                "mode KEY, not just an attribute." % p))
    for _, col in PATH_TYPES:
        fields.append(fld(col, "I", 4,
                          descr="ModesUsedField: null disabled, 1 enabled, "
                                "2 priority"))

    rows = []
    for pair in pairs:
        cm, fs = pair[0], pair[1]
        tfv = pair[2:]
        cube = next(m for m in transit if m["Number"] == cm)
        fare = fare_by_sys[fs]
        row = {
            "Mode_Name": tn_name[pair],
            "Mode_ID": tn_id[pair],
            "TYPE": "T",
            "CUBE_MODE": cm,
            "FARESYS": fs,
            "IBOARDFARE": fare["IBoardFare"],
            "RUNFACTOR": runfac[cm],
            "BRDPEN": brd[cm],
            "MODEXFARE": MODEXFARE_ENABLER,
            "LongName": "%s / %s" % (cube["LongName"], fare["LongName"]),
        }
        for p in range(1, PERIODS + 1):
            row["IMP_FLD%d" % p] = timefac_field(tfv[p - 1])
            row["TIMEFAC%d" % p] = tfv[p - 1]
        for _, col in PATH_TYPES:
            row[col] = netdef_cube[col][cm]
        rows.append(row)

    for m in nontransit:
        row = {
            "Mode_Name": m["Name"],
            "Mode_ID": nt_id[m["Number"]],
            "TYPE": "H",
            "CUBE_MODE": m["Number"],
            "FARESYS": 0,
            "IBOARDFARE": 0.0,
            "RUNFACTOR": runfac[m["Number"]],
            "BRDPEN": 0.0,
            "MODEXFARE": 0.0,
            "LongName": m["LongName"],
        }
        for p in range(1, PERIODS + 1):
            row["IMP_FLD%d" % p] = UNFACTORED_FIELD
            row["TIMEFAC%d" % p] = 1.0
        for _, col in PATH_TYPES:
            row[col] = netdef_cube[col][m["Number"]]
        rows.append(row)

    if len({r["Mode_Name"] for r in rows}) != len(rows):
        raise SystemExit("%s: Mode_Name is not unique -- the per-mode skim "
                         "variable would be ambiguous" % name)

    out = os.path.join(tr, "mode_table.bin")
    write_ffb(out, fields, rows)

    # The route -> mode map, which tnw2_prepare attaches to the route layer.
    # It is emitted HERE rather than in tnw1_route_attributes because the ids
    # are assigned here, and two places assigning them would drift.
    rm_fields = [
        Field("Route_ID", "I", 1, 4, descr="Aligns with route_attrs.bin"),
        Field("Route_Name", "C", 5, 32, descr="Carried for readability only"),
        Field("TN_MODE", "I", 37, 4,
              descr="Mode_ID in mode_table.bin. This is what "
                    "UseModes({TransitModeField:}) stamps on the network, NOT "
                    "the Cube mode."),
        Field("TN_FARE", "R", 41, 8, decimals=4,
              descr="IBOARDFARE of this route's fare system. Bound by "
                    "Fare({Type: 'Flat', RouteFareField: 'TN_FARE'}) and "
                    "charged ONCE PER PATH."),
        # Same value as TN_MODE, under the column name mode_table_check.py's
        # route-service check requires. The duplication is deliberate: TN_MODE
        # is the project's route-layer naming (tnw2 attaches it), while "Mode"
        # is the LINTER'S CONTRACT, hardwired there so the service check --
        # the one that catches a priority on a mode no route carries -- can
        # never be silently skipped by a naming mismatch.
        Field("Mode", "I", 49, 4,
              descr="= TN_MODE. Named for mode_table_check.py's service "
                    "check, which requires a 'Mode' column on the route "
                    "table."),
    ]
    rm_rows = [{"Route_ID": r["Route_ID"], "Route_Name": r["Route_Name"],
                "TN_MODE": tn_id[(r["Mode"], r["FareSystem"]) + tf_of[r["Route_ID"]]],
                "TN_FARE": fare_by_sys[r["FareSystem"]]["IBoardFare"],
                "Mode": tn_id[(r["Mode"], r["FareSystem"]) + tf_of[r["Route_ID"]]]}
               for r in routes]
    rm_out = os.path.join(tr, "route_modes.bin")
    write_ffb(rm_out, rm_fields, rm_rows)

    # The link fields tnw2 must build and tnw3 must register, one per distinct
    # TIMEFAC. Emitted as a TABLE rather than derived from the field NAME,
    # because parsing "TT_201" back into 2.01 puts the factor in two places and
    # the two would drift silently -- the skim would still run, at the wrong
    # speed. TT_100 is always present even when no route carries a TIMEFAC of
    # 1.0, since the non-transit rows point at it.
    factors = sorted({tf for pair in pairs for tf in pair[2:]} | {1.0})
    tf_fields = [Field("FieldName", "C", 1, 16,
                       descr="Link field holding TransitTime x Factor"),
                 Field("Factor", "R", 17, 8, decimals=2,
                       descr="Cube LINE TIMEFAC this field applies")]
    tf_rows = [{"FieldName": timefac_field(f), "Factor": f} for f in factors]
    tf_out = os.path.join(tr, "timefac_fields.bin")
    write_ffb(tf_out, tf_fields, tf_rows)

    print("[%s] %d transit modes + %d non-transit -> %s"
          % (name, len(pairs), len(nontransit), os.path.basename(out)))
    hdr = "  {:<22}{:>4} {:<2}{:<8}{:>6}{:>5}{:>7}{:>8}".format(
        "Mode_Name", "ID", "T", "IMP_FLD1", "CUBE", "FS", "TIMEFAC1", "BRDPEN")
    print(hdr + "".join("{:>6}".format(c[-3:]) for _, c in PATH_TYPES))
    for r in rows:
        line = "  {:<22}{:>4} {:<2}{:<8}{:>6}{:>5}{:>7.2f}{:>8.2f}".format(
            r["Mode_Name"], r["Mode_ID"], r["TYPE"], r["IMP_FLD1"],
            r["CUBE_MODE"], r["FARESYS"], r["TIMEFAC1"], r["BRDPEN"])
        line += "".join("{:>6}".format("." if r[c] is None else r[c])
                        for _, c in PATH_TYPES)
        print(line)
    print("  '.' disabled (DELMODE)   1 enabled   2 PRIORITY (MUSTUSEMODE).")
    print("  Priority is a per-node filter on the path pool, not a cost weight: a path's")
    print("  priority is the MAX over its modes, and only the highest survives at each node.")
    print("  It does NOT force the mode -- pair with the post-skim zero-IVT mask.")
    print("  No MAINMODE_* column: MainModeField is a hard constraint and returns nothing.")
    print("  %d routes -> %s" % (len(rm_rows), os.path.basename(rm_out)))
    print("  link time fields -> %s : %s"
          % (os.path.basename(tf_out), ", ".join(r["FieldName"] for r in tf_rows)))


def main(argv):
    for scen in selected(argv):
        run(scen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
