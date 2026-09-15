// ===========================================================================
// TransitSkimming.rsc -- SACSIM23, Cube steps 10, 11 and 12
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 934-1237.
// Block map: converted_model\analysis\BLOCK_MAP.md, "TransitSkimming.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "TransitSkimming.rsc".
//
// WHAT IS HERE
// ------------
//   steps 10+11  transit link times, per period    "TS Link Times"
//   step 11      the transit network, per period   "TS Build Network"
//   step 12      the four-class skim               "TS Skim Class"
//   (post-12)    15 CONVERTMAT calls               "TS Export OMX"
//
// This runs INSIDE the feedback loop: Cube rebuilds `transitbackground.net`
// from the loaded highway on every pass. Five transit periods times four path
// classes is 20 skims per iteration.
//
// THE SUPPLY IS BUILT BY dataprep, AND THAT IS THE HARD HALF
// ----------------------------------------------------------
// Everything that does NOT depend on the loaded highway is produced offline by
// `dataprep\geo1`, `geo2`, `rts0..rts4` and `tnw1*` / `tnw2`, and arrives as
// scenario input: the transit line geography with Cube's transit-only, station
// and park-and-ride links merged in; the route system; per-route headways,
// time factors, wait-curve values, modes and fares; the mode table; the
// mode-transfer table; and the timed-transfer wait tables.
//
// What is left for this step, and the reason it cannot be done offline, is the
// one input that changes every feedback iteration: the CONGESTED link time.
//
//   dataprep tnw2   walk time, walk eligibility, link mode, route attributes,
//                   wait fields, stop tags, mode ids, fares -- and a FREE-FLOW
//                   seed of the time fields so the supply chain can be built
//                   and validated standing alone
//   this step       the per-period, per-DIRECTION congested times, the network
//                   built on them, the skim, and everything downstream
//
// The seed and the production value are computed differently on purpose (see
// "The reverse direction" below), so do not read tnw2's `TransitTime` as this
// step's input. This step writes its own `AB_TransitTime` / `BA_TransitTime`
// pair and never reads the non-directional one.
//
// STEPS 10 AND 11 ARE ONE COMPUTATION, AND MOST OF IT IS ALREADY DONE
// -------------------------------------------------------------------
// Cube step 10 dumps every base link to `templink.dbf`, and step 11 reads it
// back with A and B SWAPPED so the transit background network is two-way
// throughout. In TransCAD a link is one record with an AB and a BA side, so
// `dataprep\geo2_build.rsc` reproduced that as `Dir = 0` on every link rather
// than as thousands of extra records. There is no `templink` here, and there
// is no `Args.TempLinkTable`.
//
// Step 11's DISTANCE chain -- base distance, overridden by `transit_links.csv`
// then `station_links.csv`, falling back to the reverse direction, capped at
// 0.10 miles into a park-and-ride, and finally computed straight-line from the
// endpoint coordinates -- was likewise resolved once, into `Length2`. `Length`
// is a TransCAD system field computed from the geometry and cannot carry a
// coded value; the two differ by up to 76% on a base link.
//
// So what step 11 still owes is the TIME chain, and this file carries it in
// full:
//
//     fftime  = distance * 60 / speed                    (base network speed)
//     t       = max(fftime, 0.35*fftime + 0.65*congested)
//     t       = max(fftime, 0.85*fftime + 0.15*congested)   where a bus lane
//     t       = reverse fftime * factor                  where fftime is 0
//     t       = distance * 4                             where t is 0, or the
//                                                        assignment disabled
//                                                        the link
//     t       = distance * 60 / transit_links speed      where one is coded
//
// The 0.35/0.65 blend is the deck's "John Gibb method", added 2022-09-16: it
// starts from free flow rather than from the congested time, which stops
// transit times inheriting the whole of auto congestion. `distance * 4` is 15
// mph and `distance * 20` is 3 mph; both are Cube's own spellings.
//
// THE REVERSE DIRECTION, WHICH IS WHY THE TIME FIELDS ARE DIRECTIONAL
// -------------------------------------------------------------------
// Cube's merged network carries a record per direction, so the reverse of a
// ONE-WAY link is a record with no counterpart in the base or loaded networks.
// Its `fftime` is therefore 0, and step 11 gives it the FORWARD free-flow time
// scaled by a per-period factor: 1.2 in am4 and pm3, 1.1 in md6, 1.05 in ev2,
// 1.0 in ni9. A two-way link never reaches that branch, because the flipped
// record merges onto the existing one and its speed is coded.
//
// A single non-directional link time cannot express that, so `AddLinkField`
// takes the `{AB, BA}` pair form here and the layer carries
// `AB_TransitTime` / `BA_TransitTime`. The same applies to the per-TIMEFAC
// `TT_<n>` fields, which are that time scaled.
//
// `WalkTime` stays non-directional. A walk leg is the coded length at 4 mph in
// either direction, and Cube's two GENERATE blocks both code `ONEWAY=F`.
//
// WHAT THE FEEDBACK ITERATION MEANS HERE, AND ONE THING IT CANNOT REPRODUCE
// -------------------------------------------------------------------------
// Cube reads its congested times from `vo.h07.net`, `vo.md5.net`,
// `vo.h15.net`, `vo.ev2.net` and `vo.n11.net` -- one representative HOUR per
// transit period, not an average over the hours it spans. U-01 and U-12
// collapse those into per-period fields on the one working link database, so
// the five files become `AB_<per>_TIME` and `AB_<per>_BUSLANE` and the
// representative-hour pick is `Args.transitPeriodNet`.
//
// On feedback iterations 2 and 3 those fields hold the previous pass's
// assignment and this reproduces Cube exactly. **On iteration 1 they hold free
// flow, and Cube's do not**: the deck's own comment says the `vo.*.net` files
// "are result of an assignment-only model run following main model run", so
// Cube starts warm from a previous run's loaded network and we start cold.
// None of those files is in the delivery. See S-04.
//
// ONE .tnw PER PERIOD, REBUILT EVERY ITERATION
// ---------------------------------------------
// Cube keeps ONE `transitbackground.net` carrying all five periods' times as
// separate link fields and selects one with `PARAMETERS TRANTIME=(li.@trper@time)`.
// A TransCAD `.tnw` bakes its link attribute VALUES at build time, so the
// period has to be chosen before the build and there is one network per
// period.
//
// `Network.CreatePublic` over an existing `.tnw` silently reverts the
// pathfinder configuration to platform defaults -- walk-only paths permitted,
// ZERO centroids designated so the path builder routes straight through zones,
// max transfers 5. Nothing errors and a skim over it still returns numbers. So
// every build is followed immediately by `Model Transit Pathfinder`, which is
// the single owner of the calibrated settings and is shared with
// `dataprep\tnw4_pathfinder.rsc`.
//
// WHAT CUBE SKIMS, AND WHAT COMES BACK
// -------------------------------------
//   Cube                       here
//   mw01 timea(0,tmodes)       In-Vehicle Time
//   mw02 timea(0,1)            SUM of the per-mode cores whose CUBE_MODE is 1
//   mw03 timea(0,2)            SUM of the per-mode cores whose CUBE_MODE is 2
//   mw04 timea(0,12,-17)       Access + Egress + Transfer Walk Time, summed
//   mw05 iwaita(0)             Initial Wait Time
//   mw06 xwaita(0)             Transfer Wait Time
//   mw07 farea(0,tmodes)       Fare
//   mw08 brdings(0,tmodes)     NOTHING -- reconstructed as transfers + 1
//   mw09 brdings(0,1)          NOTHING -- reconstructed where certain
//   mw10 brdings(0,2)          NOTHING -- reconstructed where certain
//   mw11 compcost(0)           Generalized Cost
//
// A pathfinder skim has no boarding variable at all. Total boardings is Cube's
// own identity `transfers + 1`, exact to stored precision on a pair that has a
// path and zero on one that does not. The per-mode split is recoverable only
// where the mode group carries none or all of the in-vehicle time, and the
// mixed cells are LEFT NULL rather than allocated in proportion. S-13.
//
// mw02 and mw03 come from the QUALIFIED skim variable `"<MODE_NAME>.<field>"`,
// not from the `SkimModes` property, which is a different mechanism measured
// never to decompose. The qualifier names the mode's OWN `IMP_FLD` link field
// and not `TransitTime`: since S-09 each mode reads its in-vehicle time from a
// `TT_<n>` field carrying Cube's `TIMEFAC`, so asking for `"<mode>.TransitTime"`
// would return the UNFACTORED time -- the exact error S-09 exists to fix,
// reintroduced in the one place it would look right.
//
// Because a TransCAD mode here is a (Cube mode, fare system, TIMEFAC) TRIPLE
// (S-06, S-09), each of Cube's two numbers is the SUM over a GROUP of ours.
// The group members are read off the mode table rather than listed, because
// the ids and the membership differ per scenario.
//
// THE MUST-USE-MODE MASK
// -----------------------
// `MUSTUSEMODE` converts as a PRIORITY of 2 in the submode's `MODEUSED_*`
// column PLUS a post-skim zero-in-vehicle-time mask, and `MainModeField` stays
// unset. That decision is counter-intuitive, a later session reversed it once
// on one paragraph of Bentley's PT reference, and the full reasoning is in
// `MODEUSE_vs_MAINMODE.md`. Read it before changing anything here.
//
// In one line: Cube searches over ALL modes, sets a cost band around that
// unconstrained optimum, enumerates inside the band, and only THEN deletes the
// routes that do not use the required mode. Priority reproduces the first
// half and the mask the second. `MainModeField` optimises the CONSTRAINED
// problem and has no reference to the unconstrained optimum anywhere in it.
//
// Which classes get masked is read off the mode table, not listed: a priority
// of 2 in a class's column IS its `MUSTUSEMODE`. `onlyloc` is built by
// DELETION and takes no mask; the general class restricts nothing.
//
// WHAT THE MASK DOES NOT CLOSE. Cube bounds must-use enumeration by a cost
// cutoff of `min(SPREAD, GCost(min) + MUMEXTRACOST)` over the best ALL-MODE
// route. SACSIM codes SPREADFACT 1.10 and SPREADCONST 10 and no MUMEXTRACOST,
// so a rail route more than ten percent or ten minutes worse than the best
// all-mode route is never enumerated. Nothing here expresses that, so our
// must-use skims carry rail paths Cube would have rejected as too expensive.
// The mask removes pairs with NO service on the mode, not pairs whose service
// is too slow to qualify. S-11 and ROADMAP 4.4.
//
// THE OMX SEAM
// -------------
// DaySim's roster names FIFTEEN transit OMX files, not twenty: Cube converts
// `onlyloc`, `mustrail` and `mustcomm` for each of the five periods and leaves
// the general class as a `.mat`. It addresses seven of the eleven cores --
// `ivtt`, `railt`, `commt`, `iwait`, `xwait`, `fare`, `brds` -- by name, as
// `skim.tran.am4.onlyloc.omx/data/ivttam4lo`. All eleven are exported anyway,
// because Cube writes all eleven.
//
// The two hard requirements are S-18's, the same as the auto skims': the rows
// must be the full ascending zone set, because DaySim ignores the OMX lookup
// group whenever it holds more than one dataset and falls back to
// `zone = row + 1`; and the cores must be DOUBLE, because DaySim reads each
// dataset into a `double[,]` while passing the file's own datatype as the
// memory type.
//
// DEFECTS REPRODUCED DELIBERATELY
// --------------------------------
//   D-02  Cube's four `FILEO routeo[1..4]` all name ONE file, so three of the
//         four enumerated route sets overwrite each other. Nothing reads any
//         of them (I-05), so no route-set output is produced here at all.
//   I-04  The source loops `p=1,6`. The sixth pass is a Cube Cluster dummy
//         thread carrying `Wait4Files` and has no modelling content.
//   S-01  2020's station links, filtered (CLOSED 2026-09-15: SACOG's own
//         file replaces the earlier borrow from 2035).
//   S-04  The congested term is cold on iteration 1, above.
//   S-05  Cube's walk-link exclusion is per direction and TransCAD's
//         `WalkLinkFilter` is a link-level selection set. 96 links follow
//         their AB value.
//   S-08  Cube's `REWAITMIN` / `REWAITMAX` are deliberately not bound, and
//         the platform's own [2, 60] clamps are widened explicitly instead.
//   S-11  Cube's skims are route-set AVERAGES over the enumerated set; a
//         pathfinder skim is a single best path. Standing and unresolved.
//   S-13  Boardings by mode are reconstructed and the mixed cells are null.
//
// LEGACY CALLS IN THIS FILE
//   CreateDirectory   the only way to make a folder from GISDK
//
// TWO TIER-CHECK CAUTIONS ARE EXPECTED HERE AND BOTH ARE CROSS-FILE
// ------------------------------------------------------------------
// `missing_centroid_filter` and `createpublic_without_pathfinder` both fire on
// this file, and both are the linter reading one file at a time. The centroid
// designation and the whole pathfinder configuration live in
// `Utilities.rsc`'s `Model Transit Pathfinder`, which `TS Skim Class` calls
// before every skim, because that macro is shared with
// `dataprep	nw4_pathfinder.rsc` and a second copy here would be exactly the
// drift it exists to prevent. Do not silence them by inlining the settings.
// ===========================================================================

Macro "TransitSkimming" (Args, Result)
    RunMacro("TS Require Inputs", Args)

    tt_fields = RunMacro("TS TimeFac Fields", Args)

    for p = 1 to Args.transitPeriods.length do
        tper = Args.transitPeriods[p]
        RunMacro("TS Link Times", Args, p, tper, tt_fields)
        RunMacro("TS Build Network", Args, p, tper, tt_fields)

        for c = 1 to Args.transitClasses.length do
            RunMacro("TS Skim Class", Args, p, tper, c)
        end
    end

    RunMacro("TS Export OMX", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything this step reads that it does not produce. Named individually
// rather than checked where they are used, because the transit supply arrives
// from a dataprep chain with a strict internal order and a missing file
// halfway through a five-period loop wastes the periods already built.
//
// A STAGE BUILT BEFORE ITS INPUTS EXIST DOES NOT ERROR: TransCAD writes a
// full, well-formed, EMPTY output. A route-system import against a network
// missing the transit links once produced a complete attribute schema and ZERO
// of 356 routes. So the check is presence of every file, up front.
// ---------------------------------------------------------------------------
Macro "TS Require Inputs" (Args)
    need = {{"the working highway network", Args.Links},
            {"the working transit geography", Args.TransitGeo},
            {"the working route system", Args.Routes},
            {"the mode table", Args.TransitModeTable},
            {"the mode-transfer table", Args.TransitModeTransfer},
            {"the TIMEFAC field list", Args.TransitTimeFacFields}}
    for tper in Args.transitPeriods do
        need = need + {{"the " + tper + " transfer-wait table",
                        Args.("TransitXferWait" + RunMacro("Model Period Suffix", tper))}}
    end

    for item in need do
        if item[2] = null or GetFileInfo(item[2]) = null
            then Throw("TransitSkimming: " + item[1] + " is missing: " +
                       (if item[2] = null then "(the Args entry is null)"
                                          else item[2]) +
                       ". The transit supply is built by dataprep -- geo1, " +
                       "geo2, rts0..rts4, tnw1* and tnw2 -- and copied to the " +
                       "output tree by Init Copy Transit.")
    end

    if GetDirectoryInfo(Args.SkimFolder, "All") = null
        then CreateDirectory(Args.SkimFolder)
    if GetDirectoryInfo(Args.NetworkFolder, "All") = null
        then CreateDirectory(Args.NetworkFolder)

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The `TT_<n>` link fields, one per distinct Cube LINE `TIMEFAC`, as
// {name, factor} pairs. `dataprep\tnw1d_mode_table.py` writes the list and
// the mode table's `IMP_FLD<period>` column names one of them per mode.
//
// `TT_100` duplicates the unscaled time by construction. It is built anyway:
// the non-transit rows point at it, and a field that exists only when some
// route happens to code a factor of 1.00 would be a conditional schema.
// ---------------------------------------------------------------------------
Macro "TS TimeFac Fields" (Args)
    tbl = CreateObject("Table", {FileName: Args.TransitTimeFacFields,
                                 ReadOnly: true})
    // COUNT THE RECORDS, DO NOT TEST THE VECTOR AGAINST null. `if v = null` on
    // a populated VECTOR does not mean what it means on a scalar -- the first
    // run of this step threw "timefac_fields.bin is empty" against a table
    // holding six perfectly good rows, because the guard fired, not because
    // the read failed. Every emptiness guard in this file goes through
    // GetRecordCount for that reason.
    n = tbl.GetRecordCount()
    if n = 0
        then Throw("TS TimeFac Fields: " + Args.TransitTimeFacFields +
                   " is empty. Re-run dataprep\\tnw1d_mode_table.py.")
    v_name = tbl.FieldName
    v_fact = tbl.Factor
    tbl = null

    out = null
    for i = 1 to n do
        out = out + {{Trim(v_name[i]), v_fact[i]}}
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Cube steps 10 and 11's time chain, for one transit period, on the working
// transit geography.
//
// The congested time and the bus-lane flag come from the working HIGHWAY
// database, which is a different `.dbd`. They are matched by link id, which is
// sound by construction: `dataprep\geo1_topology.rsc` created the transit
// geography with `CopyDatabase` from the highway one, so every base link keeps
// its id, and `geo2_build.rsc` only ADDED links above the existing maximum. An
// added transit, station or park-and-ride link has no highway counterpart and
// therefore no congested time, which is also true in Cube: none of them exists
// in a `vo.*.net` either.
//
// THE CHAIN IS TRANSCRIBED IN CUBE'S OWN ORDER and the order matters twice.
// The reverse-direction branch comes BEFORE the 15 mph floor, so a
// reverse-direction time survives it; and the `transit_links.csv` speed
// override comes LAST, so it beats everything including the floor.
// ---------------------------------------------------------------------------
Macro "TS Link Times" (Args, p, tper, tt_fields)
    hper = Args.transitPeriodNet.(tper)
    if hper = null
        then Throw("TS Link Times: Args.transitPeriodNet has no highway " +
                   "period for '" + tper + "'. The five representative hours " +
                   "are the whole of Cube step 11's neti[1..5].")

    rev_fac = Args.transitReverseFactor[p]
    w_cong = Args.TransitCongestedWeight
    w_bus  = Args.TransitBusLaneWeight
    floor_speed = Args.TransitFloorSpeed
    rev_speed   = Args.TransitReverseSpeed
    dead_time   = Args.TransitDeadTime

    // ---- the loaded highway, keyed by link id ------------------------------
    hwy = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    n_hwy = hwy.GetRecordCount()
    h_id = hwy.ID
    h_ab_t = nz(hwy.("AB_" + hper + "_TIME"))
    h_ba_t = nz(hwy.("BA_" + hper + "_TIME"))
    h_ab_b = nz(hwy.("AB_" + hper + "_BUSLANE"))
    h_ba_b = nz(hwy.("BA_" + hper + "_BUSLANE"))
    hwy = null

    if n_hwy = 0
        then Throw("TS Link Times: the working highway network has no links.")

    max_id = r2i(ArrayMax(v2a(h_id)))
    dim k_ab_t[max_id], k_ba_t[max_id], k_ab_b[max_id], k_ba_b[max_id]
    for i = 1 to n_hwy do
        k = r2i(h_id[i])
        k_ab_t[k] = h_ab_t[i]
        k_ba_t[k] = h_ba_t[i]
        k_ab_b[k] = h_ab_b[i]
        k_ba_b[k] = h_ba_b[i]
    end

    // ---- the transit geography ---------------------------------------------
    // The map is opened first and held: editing a line layer's fields without
    // one has bitten this conversion before.
    gmap = CreateObject("Map", {FileName: Args.TransitGeo, LayerType: "Line"})
    lyr = CreateObject("Table", {FileName: Args.TransitGeo, LayerType: "Line"})

    names = {"AB_TransitTime", "BA_TransitTime"}
    specs = {{FieldName: "AB_TransitTime", Type: "Real", Width: 12, Decimals: 4,
              Description: "Minutes on a transit vehicle, A to B, in the " +
                           "period this network was last built for. Cube step " +
                           "11's chain against the loaded highway. REWRITTEN " +
                           "once per period per feedback iteration"},
             {FieldName: "BA_TransitTime", Type: "Real", Width: 12, Decimals: 4,
              Description: "The same, B to A. Directional because Cube gives " +
                           "the reverse of a ONE-WAY link the forward " +
                           "free-flow time scaled by a per-period factor"}}
    for f in tt_fields do
        for d in {"AB", "BA"} do
            names = names + {d + "_" + f[1]}
            specs = specs + {{FieldName: d + "_" + f[1], Type: "Real",
                              Width: 12, Decimals: 4,
                              Description: "TransitTime scaled by Cube LINE " +
                                           "TIMEFAC " + String(f[2]) + ". Read " +
                                           "by the modes whose IMP_FLD<period> " +
                                           "names it. See S-09"}}
        end
    end
    lyr.DropFields({FieldNames: names, NotFoundError: false})
    lyr.AddFields({Fields: specs})

    g_id  = lyr.ID
    g_len = nz(lyr.Length2)
    g_ab_s = nz(lyr.("AB SPEED"))
    g_ba_s = nz(lyr.("BA SPEED"))
    g_tsp = nz(lyr.TransitSpeed)

    n = lyr.GetRecordCount()
    dim ab_t[n], ba_t[n]
    n_override = 0
    n_floor = 0
    n_reverse = 0
    n_congested = 0
    n_buslane = 0

    for i = 1 to n do
        k = r2i(g_id[i])
        d_i = g_len[i]

        // Free-flow minutes from the coded length and the CODED speed. Length2
        // is Cube's coded distance, never the geometric Length.
        ff_ab = 0
        ff_ba = 0
        if g_ab_s[i] > 0 then ff_ab = d_i * 60 / g_ab_s[i]
        if g_ba_s[i] > 0 then ff_ba = d_i * 60 / g_ba_s[i]

        cong_ab = 0
        cong_ba = 0
        bus_ab = 0
        bus_ba = 0
        if k >= 1 and k <= max_id then do
            cong_ab = nz(k_ab_t[k])
            cong_ba = nz(k_ba_t[k])
            bus_ab = nz(k_ab_b[k])
            bus_ba = nz(k_ba_b[k])
        end

        for d = 1 to 2 do
            if d = 1 then do
                ff = ff_ab
                ff_other = ff_ba
                cong = cong_ab
                bus = bus_ab
                s_other = g_ba_s[i]
            end
            else do
                ff = ff_ba
                ff_other = ff_ab
                cong = cong_ba
                bus = bus_ba
                s_other = g_ab_s[i]
            end

            // The John Gibb blend. Under no congestion it returns ff exactly,
            // because substituting cong = ff gives max(ff, ff).
            w = w_cong
            if bus > 0 then w = w_bus
            t = (1 - w) * ff + w * cong
            if ff > t then t = ff
            if cong > ff and cong < dead_time then n_congested = n_congested + 1
            if bus > 0 then n_buslane = n_buslane + 1

            // No coded speed in this direction: the reverse of a one-way link.
            // Cube reads the FORWARD free-flow time out of templink and scales
            // it. `distance * 20` is the 3 mph Cube falls back to when the
            // forward speed is zero too.
            if ff = 0 then do
                rev = ff_other
                if s_other <= 0 then rev = d_i * 60 / rev_speed
                t = rev * rev_fac
                n_reverse = n_reverse + 1
            end

            // 15 mph where no time could be derived, or where the assignment
            // disabled the link. Initialization writes 9999 on those.
            if t = 0 or cong >= dead_time then do
                t = d_i * 60 / floor_speed
                n_floor = n_floor + 1
            end

            // Speeds coded in transit_links.csv -- light rail, fully separated
            // bus rapid transit -- override all others, in both directions.
            if g_tsp[i] > 0 then do
                t = d_i * 60 / g_tsp[i]
                if d = 1 then n_override = n_override + 1
            end

            if d = 1 then ab_t[i] = t else ba_t[i] = t
        end
    end

    v_ab = a2v(ab_t)
    v_ba = a2v(ba_t)
    lyr.AB_TransitTime = v_ab
    lyr.BA_TransitTime = v_ba

    // One scaled copy per distinct Cube TIMEFAC. `TIMEFAC` is per LINE and a
    // link time is per LINK, so the MODE dimension carries it: the modes are
    // split on the factor and each points its IMP_FLD<period> at one of these.
    for f in tt_fields do
        lyr.("AB_" + f[1]) = v_ab * f[2]
        lyr.("BA_" + f[1]) = v_ba * f[2]
    end

    lyr = null
    gmap = null

    AppendToLogFile(0, "TransitSkimming " + tper + " link times from " + hper +
                   ": links " + String(n) +
                   ", congested " + String(n_congested) +
                   ", bus lane " + String(n_buslane) +
                   ", reverse direction " + String(n_reverse) +
                   ", 15 mph floor " + String(n_floor) +
                   ", transit_links speed " + String(n_override))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 11's `neto=transitbackground.net`, as one `.tnw` for this period,
// immediately followed by the pathfinder configuration.
//
// A ROUTE ENTERS THIS PERIOD'S NETWORK ONLY IF IT RUNS IN IT, which is what
// `RouteFilter` tests against the `Headway<n>` fields. Cube expresses the same
// thing through `HDWAYPERIOD`.
//
// `LayerRS` FIRST, always: the class notes say so explicitly and the shipped
// models honour it.
//
// Without `UseModes` the network carries no mode information and the
// pathfinder's `ModeTable` throws, taking every per-mode skim core with it.
// Both fields point at `TN_` columns and NOT at Cube's own mode numbers,
// because a TransCAD mode here stands for a (Cube mode, fare system, TIMEFAC)
// triple. The route layer keeps `Mode` as Cube coded it and nothing reads it.
// ---------------------------------------------------------------------------
Macro "TS Build Network" (Args, p, tper, tt_fields)
    suffix = RunMacro("Model Period Suffix", tper)
    tnw = Args.("TransitNet" + suffix)
    hw = "Headway" + String(p)

    if GetFileInfo(tnw) <> null then DeleteFile(tnw)

    o = CreateObject("Network.CreatePublic")
    o.LayerRS = Args.Routes
    o.OutNetworkName = tnw

    o.UseModes({TransitModeField: "TN_MODE",
                NonTransitModeField: "TN_LINKMODE"})
    o.RouteFilter = hw + " > 0"

    o.AddRouteField({Name: "Headway", Field: hw})
    o.AddRouteField({Name: "TimeFac", Field: "TimeFac" + String(p)})
    o.AddRouteField({Name: "FareSystem", Field: "FareSystem"})
    o.AddRouteField({Name: "Operator", Field: "Operator"})
    o.AddRouteField({Name: "TN_FARE", Field: "TN_FARE"})

    // Registered here because a field-taking pathfinder setter validates
    // against the NETWORK's attribute lists rather than against the route
    // layer, and its error names the OPTION instead of the missing build step,
    // so the failure points at the wrong file. The name deliberately keeps its
    // period suffix even though this network is one period: the class data
    // calls InitialWaitOverride a "Route layer field" while every sibling
    // option in the same setter is a "Network route field", so identical names
    // on both sides make the question moot.
    iw = "TN_IWAIT" + String(p)
    o.AddRouteField({Name: iw, Field: iw})

    // REQUIRED. CanRun throws "PT: Missing stop to node tag information"
    // without it. dataprep tnw2 populated Node_ID with TagRouteStopsWithNode.
    o.StopToNodeTagField = "Node_ID"

    // AddLinkField requires BOTH specs and throws if either is missing. Length
    // is added automatically as the first link attribute and cannot be added
    // here; naming it is silently skipped.
    //
    // The transit spec is the {AB, BA} PAIR, which is what carries the
    // reverse-direction rule. The non-transit spec is the single WalkTime on
    // every one of them: TIMEFAC applies to transit lines, and a walk leg's
    // time must not be scaled by it.
    o.AddLinkField({Name: "TransitTime",
                    TransitFields: {"AB_TransitTime", "BA_TransitTime"},
                    NonTransitFields: "WalkTime"})
    for f in tt_fields do
        o.AddLinkField({Name: f[1],
                        TransitFields: {"AB_" + f[1], "BA_" + f[1]},
                        NonTransitFields: "WalkTime"})
    end

    // WALK IS ON. Cube's step 12 codes two GENERATE blocks, one for zonal
    // access and egress and one for stop-to-stop transfers, and both admit the
    // same links: everything except `capclass mod 10` in {1, 6, 8, 9}. tnw2
    // transcribed that test into WalkOK, so this filter is a transcription
    // rather than invented access policy. Their differing cost caps have no
    // home on a link and live in the pathfinder's TimeGlobals instead.
    //
    // DRIVE IS OFF, and that is faithful rather than unfinished. PTsystem.txt
    // declares mode 15 (park-and-ride, zone to stop) but NO GENERATE block in
    // the delivered script emits legs for it, so Cube builds no drive access
    // either. I-03. Note that IncludeDriveLinks without a DriveLinkFilter
    // builds a broken drive-link reference, so turning it on needs the filter
    // in the same edit.
    o.IncludeWalkLinks = true
    o.WalkLinkFilter = "WalkOK = 1"
    o.IncludeDriveLinks = false

    ok = o.CanRun()
    if !ok
        then Throw("TS Build Network: " + tper + ": CanRun refused the " +
                   "configuration for " + tnw)
    ok = o.Run()
    if !ok then Throw("TS Build Network: " + tper + ": Run failed on " + tnw)
    o = null

    if GetFileInfo(tnw) = null
        then Throw("TS Build Network: " + tper + ": no network written at " + tnw)

    sz = GetFileInfo(tnw)
    AppendToLogFile(0, "TransitSkimming " + tper + " network built: " +
                   String(sz[6]) + " bytes")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 12 for one path class: point the network at the class, skim it,
// and turn the engine's cores into Cube's eleven.
//
// The pathfinder re-runs for every class because a transit network carries ONE
// current user class and the skimmer follows it. See `Model Transit Pathfinder`
// for why that cannot be a one-line poke.
//
// THE O-D SET IS EVERY ZONE NODE, and deliberately NOT the range the
// pathfinder designates as centroids. Cube writes its skim over the whole zone
// system, and the external stations come out EMPTY because its access GENERATE
// starts above them. Filtering them here would produce a short matrix against
// a full zone system, and every downstream join would have to know.
// ---------------------------------------------------------------------------
Macro "TS Skim Class" (Args, p, tper, c)
    cls = RunMacro("Model Transit Class", c)
    suffix = RunMacro("Model Period Suffix", tper)
    tnw = Args.("TransitNet" + suffix)
    mtx = Args.("TranSkim" + suffix + cls.ArgsSuffix)
    label = tper + " " + cls.PFName

    RunMacro("Model Transit Pathfinder", {
        Label: label,
        RS: Args.Routes,
        Network: tnw,
        ModeTable: Args.TransitModeTable,
        ModeTransfer: Args.TransitModeTransfer,
        XferWaitTable: Args.("TransitXferWait" + suffix),
        Period: p,
        Class: cls.PFName,
        MinZone: Args.ExternalZoneMax + 1,
        MaxZone: Args.MaxTransitZone,
        VOT: Args.TransitVOT,
        MaxTransfers: Args.TransitMaxTransfers,
        InterArrival: Args.TransitInterArrival,
        MaxWalkAccessPaths: Args.TransitMaxWalkAccessPaths,
        MaxAccessWalk: Args.TransitMaxAccessWalk,
        MaxTransferWalk: Args.TransitMaxTransferWalk,
        CombinationFactor: Args.TransitCombinationFactor,
        InitialWaitWeight: Args.TransitInitialWaitWeight,
        TransferWaitWeight: Args.TransitTransferWaitWeight,
        WalkTimeFactor: Args.TransitWalkTimeFactor})

    groups = RunMacro("TS Mode Groups", Args, p, cls)

    if GetFileInfo(mtx) <> null then DeleteFile(mtx)

    obj = CreateObject("Network.PublicTransportSkims")
    obj.Method = "PF"
    obj.LayerRS = Args.Routes
    obj.Network = tnw
    obj.SkimByNodes = true
    obj.OriginFilter = "ID <= " + String(Args.MaxTransitZone)
    obj.DestinationFilter = "ID <= " + String(Args.MaxTransitZone)

    // Exactly what Cube reports, and nothing else. Total Time, Transfer
    // Penalty Time, Dwelling Time and In-Vehicle Distance are all available
    // and all absent from Cube's eleven, so asking for them would cost a
    // 43 MB core apiece on twenty matrices per iteration for nothing.
    obj.SkimVariables = {"Generalized Cost",
                         "In-Vehicle Time",
                         "Initial Wait Time",
                         "Transfer Wait Time",
                         "Access Walk Time",
                         "Egress Walk Time",
                         "Transfer Walk Time",
                         "Number of Transfers",
                         "Fare"} + groups.Cores

    obj.OutputMatrix({MatrixFile: mtx,
                      MatrixLabel: "SACSIM transit skim " + tper + " " +
                                   cls.PFName,
                      Compression: true})

    ok = obj.Run()
    if !ok then Throw("TS Skim Class: " + label + ": the skim failed.")
    obj = null

    RunMacro("TS Cube Cores", Args, tper, cls, mtx, groups)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The per-mode in-vehicle cores this class needs, and which of them the
// must-use mask tests against.
//
// Cube skims `timea(0,1)` and `timea(0,2)` in EVERY path type, so both mode
// groups are needed on all four classes and not only where a mode is required.
//
// The group members are read off the mode table because the ids and the
// membership differ per scenario -- 2035 and 2050 carry a light-rail mode that
// 2020 has not -- and because the qualifier must name each mode's OWN
// `IMP_FLD` field for this period rather than the shared `TransitTime`.
// ---------------------------------------------------------------------------
Macro "TS Mode Groups" (Args, p, cls)
    tbl = CreateObject("Table", {FileName: Args.TransitModeTable,
                                 ReadOnly: true})
    v_nm = tbl.Mode_Name
    v_cm = tbl.CUBE_MODE
    v_tp = tbl.TYPE
    v_if = tbl.("IMP_FLD" + String(p))
    v_use = tbl.("MODEUSED_" + cls.ModeUsed)
    n_mode = tbl.GetRecordCount()
    tbl = null

    if n_mode = 0
        then Throw("TS Mode Groups: " + Args.TransitModeTable + " is empty. " +
                   "Re-run dataprep\\tnw1d_mode_table.py.")

    // Accumulated as locals and packed at the end. `out = null` followed by
    // `out.Key = null` does not reliably create the key, and a Return of a
    // still-null array reads downstream as a missing group rather than as an
    // empty one.
    cores = null
    rail = null
    comm = null
    testcore = null

    for i = 1 to n_mode do
        if Trim(v_tp[i]) <> "T" then continue
        nm = Trim(v_nm[i])
        fld = Trim(v_if[i])
        // The skim is REQUESTED as "<MODE_NAME>.<field>" and comes BACK as
        // "<field> (<MODE_NAME>)". The two spellings are not interchangeable.
        cores = cores + {nm + "." + fld}
        core = fld + " (" + nm + ")"
        if v_cm[i] = 1 then rail = rail + {core}
        if v_cm[i] = 2 then comm = comm + {core}
        // A priority of 2 in this class's column IS the MUSTUSEMODE. Reading
        // it rather than listing the classes keeps this correct if a future
        // deck changes the path types.
        if v_use[i] = 2 then do
            if v_cm[i] = 1 then testcore = "railt"
            if v_cm[i] = 2 then testcore = "commt"
        end
    end

    if rail = null and comm = null
        then Throw("TS Mode Groups: the mode table names no Cube mode 1 or 2 " +
                   "row, so railt and commt would both be all zeros.")
    Return({Cores: cores, Rail: rail, Comm: comm, TestCore: testcore})
endMacro


// ---------------------------------------------------------------------------
// Cube's eleven cores, under Cube's own names, out of what the engine returned.
//
// The order is: build the derived cores, APPLY THE MASK, then reconstruct the
// boardings from the masked values. Boardings last is not a detail -- `0 + 1`
// on a masked pair would declare one boarding on a pair with no service at
// all, silently, in a core that otherwise looks right.
// ---------------------------------------------------------------------------
Macro "TS Cube Cores" (Args, tper, cls, mtx, groups)
    tag = tper + cls.CoreSuffix

    m = CreateObject("Matrix", mtx)

    // ---- railt and commt ---------------------------------------------------
    n_rail = RunMacro("TS Sum Cores", m, groups.Rail, "railt")
    n_comm = RunMacro("TS Sum Cores", m, groups.Comm, "commt")

    // ---- walk: Cube's mw[04] = timea(0,12,-17), the non-transit modes -------
    m.AddCores({"walk"})
    // No `nz()` on a matrix currency. The measured versions of this arithmetic
    // (dataprep tnw6 and tnw7) do without it, and null propagation is the
    // WANTED behaviour: these three are null only where there is no path, and
    // a null walk time on an unserved pair is truthful. The mask and the
    // boarding reconstruction both key on In-Vehicle Time regardless.
    m.("walk") := m.("Access Walk Time") + m.("Egress Walk Time") +
                  m.("Transfer Walk Time")

    // ---- the must-use-mode mask --------------------------------------------
    // Cube's required mode is a CUBE mode, so the test is against that mode's
    // AGGREGATE and not against any single TransCAD mode: a path using any
    // fare system within the required Cube mode satisfies the condition.
    n_masked = 0
    if groups.TestCore <> null then do
        if groups.TestCore = "railt" and n_rail = 0
            then Throw("TS Cube Cores: " + tag + " requires Cube mode 1 and " +
                       "the skim returned no mode-1 cores, so the mask would " +
                       "blank the whole matrix.")
        if groups.TestCore = "commt" and n_comm = 0
            then Throw("TS Cube Cores: " + tag + " requires Cube mode 2 and " +
                       "the skim returned no mode-2 cores, so the mask would " +
                       "blank the whole matrix.")

        test = groups.TestCore
        for nm in m.GetCoreNames() do
            if nm = test then continue
            m.(nm) := if m.(test) > 0 then m.(nm) else 0
        end
        n_masked = RunMacro("TS Count", m, "In-Vehicle Time", "= 0")
    end

    // ---- brds: exact on connected pairs, zero where there is no path -------
    // Cube's own identity: a path with n transfers boarded n+1 times, by the
    // definition of a transfer. The connectivity test is In-Vehicle Time > 0,
    // which is exact here because PermitWalkOnly is false on every class: a
    // path that exists must ride something.
    m.AddCores({"brds"})
    m.("brds") := if m.("In-Vehicle Time") > 0
                  then m.("Number of Transfers") + 1
                  else 0

    n_rab = RunMacro("TS By Mode", m, "railt", "rabrds")
    n_cob = RunMacro("TS By Mode", m, "commt", "cobrds")
    n_cells = RunMacro("TS Count", m, "brds", "> -1")

    // ---- compti: DOLLARS BACK INTO MINUTES ---------------------------------
    // Cube's `COMPCOST` is PERCEIVED MINUTES. Bentley gives the identity
    // `ValOfChoice(0) = (IWAITP + XWAITP + TIMEP + BRDPEN + XFERPENP) -
    // COMPCOST(0)`, and every term on the left is a perceived TIME, so the
    // term on the right is one too.
    //
    // TransCAD's "Generalized Cost" is MONEY. Measured by regression on the
    // delivered mtp_2035 skim, R2 = 1.000000:
    //
    //     GC = (VOT/60) * (ivtt + 2*iwait + 2*xwait + 2*walk + 7*brds) + fare
    //
    // with VOT the 6.13 dollars per hour this model codes. So the two differ
    // by a scalar and the conversion is exact rather than approximate:
    //
    //     GC * 60/VOT = weighted_minutes + fare/(VOT/60) = Cube's COMPCOST
    //
    // the second term being how Cube itself converts a fare into perceived
    // time. Without this the core came out 0.10217 of Cube's value.
    //
    // WHAT IT REACHED. DaySim's roster names seven of these eleven cores and
    // `compti` is not among them, so the seam was unaffected. The consumer is
    // `AM PNR Exp Utility` in `AirportModel.rsc`, which feeds it Cube's own
    // `-0.07` per-MINUTE coefficient (deck line 2416). A tenth of the right
    // magnitude there makes the exponent a tenth as negative and the transit
    // alternative far too attractive in the airport mode choice.
    //
    // Found by the Phase 6 semantic review, 2026-08-23. D-33.
    m.("Generalized Cost") := m.("Generalized Cost") * 60 / Args.TransitVOT

    // ---- Cube's names, and only Cube's cores -------------------------------
    m.RenameCores({CurrentNames: {"In-Vehicle Time", "railt", "commt", "walk",
                                  "Initial Wait Time", "Transfer Wait Time",
                                  "Fare", "brds", "rabrds", "cobrds",
                                  "Generalized Cost"},
                   NewNames: {"ivtt" + tag, "railt" + tag, "commt" + tag,
                              "walk" + tag, "iwait" + tag, "xwait" + tag,
                              "fare" + tag, "brds" + tag, "rabrds" + tag,
                              "cobrds" + tag, "compti" + tag}})

    // The per-mode cores are consumed, not delivered: Cube reports railt and
    // commt, and the (Cube mode, fare system, TIMEFAC) decomposition is our own
    // device. The three walk components and the transfer count go the same way,
    // having been folded into `walk` and `brds`.
    drop = {"Access Walk Time", "Egress Walk Time", "Transfer Walk Time",
            "Number of Transfers"}
    have = m.GetCoreNames()
    for nm in have do
        if Left(nm, 3) = "TT_" then drop = drop + {nm}
    end
    keep = null
    for nm in drop do
        if ArrayPosition(have, {nm}, ) > 0 then keep = keep + {nm}
    end
    if keep <> null then m.DropCores(keep)

    // Connectivity is read off the in-vehicle core rather than off any total:
    // a pair with zero in-vehicle time was not served by transit, whatever
    // else its vector says. ORIGINS rather than pairs, because a pair count
    // cannot say which END is failing, and an access cap that binds one way
    // produces zones with hundreds of inbound connections and no outbound.
    n_o = RunMacro("TS Nonzero Marginal", m, "ivtt" + tag, "Row Sum")
    n_d = RunMacro("TS Nonzero Marginal", m, "ivtt" + tag, "Column Sum")
    m = null

    line = "TransitSkimming " + tag + " skim: origins " + String(n_o) +
           ", destinations " + String(n_d) +
           ", railt from " + String(n_rail) + " modes, commt from " +
           String(n_comm)
    if groups.TestCore = null then line = line + ", no MUSTUSEMODE"
    else line = line + ", MASKED on " + groups.TestCore +
                " leaving " + String(n_masked) + " unserved cells"
    line = line + ", boardings by mode known " + String(n_rab) + " / " +
           String(n_cob) + " of " + String(n_cells)
    // The supply is undirected here, so a gap between the two counts is an
    // access-or-egress asymmetry rather than a shortage of paths, and it is
    // worth seeing before anything else is diagnosed.
    if n_o <> n_d then line = line + "   *** ASYMMETRIC ***"
    AppendToLogFile(0, line)

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Sum a group of per-mode cores into one named core. Returns how many members
// were actually present, which is the number to watch: a group that comes back
// EMPTY yields an all-zero core, and an all-zero core used as a mask test
// blanks everything.
// ---------------------------------------------------------------------------
Macro "TS Sum Cores" (m, group, outname)
    have = m.GetCoreNames()
    present = null
    for c in group do
        if ArrayPosition(have, {c}, ) > 0 then present = present + {c}
    end

    if ArrayPosition(have, {outname}, ) = 0 then m.AddCores({outname})
    m.(outname) := 0
    for c in present do
        m.(outname) := m.(outname) + m.(c)
    end

    if present = null then Return(0)
    Return(present.length)
endMacro


// ---------------------------------------------------------------------------
// One mode group's boarding core, filled ONLY where the answer is certain.
// Returns the number of cells it could fill.
//
//   In-Vehicle Time = 0    -> 0.  No path, so no boardings of any kind.
//   group time = 0         -> 0.  The path rides none of this group, so it
//                                 boarded it zero times.
//   group time = all of it -> brds. Every ridden minute belongs to the group.
//   0 < group < total      -> UNKNOWN, and LEFT NULL.
//
// THE UNKNOWN CELLS ARE NOT FILLED BY ALLOCATION. Splitting the boardings in
// proportion to time would produce a full, plausible, fractional core nobody
// could distinguish from a measured one. A null says "not known"; a number
// says "this many", and only one of those is true. S-13.
//
// TEST FOR THE GROUP POSITIVELY (`> 0`), NEVER WITH `<= 0`. Written as
// `timecore <= 0` the certain-zero branch does not fire -- measured, 3,512,967
// of 3,571,637 served pairs came back unknown when most paths in a
// bus-dominated network ride no rail at all and are the easiest cells to be
// certain about. The `<=` comparison itself fails to classify those cells on a
// matrix currency; it is not null propagation. Do not write `<= 0` here.
//
// The comparison uses a tolerance rather than equality because the group core
// is a SUM of per-mode cores while In-Vehicle Time comes from the engine, so
// the two agree mathematically and can differ in the last bits.
// ---------------------------------------------------------------------------
Macro "TS By Mode" (m, timecore, outcore)
    tol = 0.000001

    if ArrayPosition(m.GetCoreNames(), {outcore}, ) = 0
        then m.AddCores({outcore})

    grp = "_ts_grp"
    alls = "_ts_all"
    for c in {grp, alls} do
        if ArrayPosition(m.GetCoreNames(), {c}, ) = 0 then m.AddCores({c})
    end
    m.(grp)  := if m.(timecore) > 0 then 1 else 0
    m.(alls) := if m.(grp) = 1 and m.("In-Vehicle Time") - m.(timecore) < tol
                then 1 else 0

    // Start from "not known", so any cell the rules below do not reach stays a
    // null rather than inheriting whatever AddCores happened to leave.
    m.(outcore) := null
    m.(outcore) := if m.("In-Vehicle Time") > 0 and m.(grp) = 1
                   then m.(outcore) else 0
    m.(outcore) := if m.(alls) = 1 then m.("brds") else m.(outcore)

    m.DropCores({grp, alls})
    Return(RunMacro("TS Count", m, outcore, "> -1"))
endMacro


// ---------------------------------------------------------------------------
// Count the cells of a core satisfying a comparison, through a scratch
// indicator core summed over its row marginal. A null fails every comparison,
// which is what makes "> -1" a count of the NON-NULL cells.
// ---------------------------------------------------------------------------
Macro "TS Count" (m, core, cmp)
    tmp = "_ts_count"
    if ArrayPosition(m.GetCoreNames(), {tmp}, ) = 0 then m.AddCores({tmp})
    m.(tmp) := 0
    if cmp = "= 0"
        then m.(tmp) := if m.(core) = 0 then 1 else 0
        else m.(tmp) := if m.(core) > -1 then 1 else 0

    a = v2a(m.GetVector({Core: tmp, Marginal: "Row Sum"}))
    n = 0
    for x in a do
        n = n + nz(x)
    end
    m.DropCores({tmp})
    Return(r2i(n))
endMacro


// ---------------------------------------------------------------------------
// How many rows (or columns) of a core carry a positive marginal.
// ---------------------------------------------------------------------------
Macro "TS Nonzero Marginal" (m, core, marginal)
    a = v2a(m.GetVector({Core: core, Marginal: marginal}))
    n = 0
    for x in a do
        if x <> null and x > 0 then n = n + 1
    end
    Return(n)
endMacro


// ---------------------------------------------------------------------------
// Cube's fifteen `CONVERTMAT` calls, deck lines 1216-1237.
//
// FIFTEEN AND NOT TWENTY: the general path class is written as a `.mat` and
// never converted, because DaySim's roster does not name it. The eleven cores
// carry Cube's own names already, so the roster's addresses -- `data/ivttam4lo`
// and its siblings -- reproduce exactly and the roster needs no edit.
//
// This is not `CONVERTMAT`. The skim matrix is copied to OMX with
// `CopyMatrix({{"OMX", "True"}})`; with no `Cores` option it copies every
// core, so one call writes all eleven datasets. `Type` is DOUBLE because
// DaySim reads each dataset into a `double[,]` buffer while passing the file's
// own datatype as the memory type -- a float32 dataset would be misread rather
// than converted. S-18.
// ---------------------------------------------------------------------------
Macro "TS Export OMX" (Args)
    n = 0
    for tper in Args.transitPeriods do
        suffix = RunMacro("Model Period Suffix", tper)
        // Three, not four: the general class is index 4 and Cube leaves it as
        // a .mat.
        for c = 1 to 3 do
            cls = RunMacro("Model Transit Class", c)
            mtx_file = Args.("TranSkim" + suffix + cls.ArgsSuffix)
            omx_file = Args.("TranSkimOMX" + suffix + cls.ArgsSuffix)

            if GetFileInfo(mtx_file) = null
                then Throw("TS Export OMX: " + mtx_file + " was not written.")
            if GetFileInfo(omx_file) <> null then DeleteFile(omx_file)

            m = CreateObject("Matrix", mtx_file)
            // OMX has no null and TransCAD writes one as -DBL_MAX, which
            // DaySim reads as a travel time. Eight of these eleven cores carry
            // it on every pair the pathfinder could not serve. See
            // "Model Zero Nulls", and S-13 for what it costs.
            RunMacro("Model Zero Nulls", m)
            names = m.GetCoreNames()
            // CopyMatrix takes a matrix CURRENCY, which is what `m.(core)` is.
            mc = m.(names[1])
            newm = CopyMatrix(mc, {{"File Name", omx_file},
                                   {"Label", "transit skim " + tper + " " +
                                             cls.FileToken},
                                   {"OMX", "True"},
                                   {"Type", "Double"}})
            newm = null
            mc = null
            m = null

            if GetFileInfo(omx_file) = null
                then Throw("TS Export OMX: the OMX for " + tper + " " +
                           cls.FileToken + " was not written.")
            n = n + 1
        end
    end

    if n <> 15
        then Throw("TS Export OMX: wrote " + String(n) + " files where " +
                   "DaySim's roster names 15.")
    Return(1)
endMacro
