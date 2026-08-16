// ===========================================================================
// Initialization.rsc -- SACSIM23, Cube steps 0 through 7
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 100-620.
// Block map: converted_model\analysis\BLOCK_MAP.md, "Initialization.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "Initialization.rsc".
//
// WHAT IS HERE, AND WHAT IS NOT
// -----------------------------
//   step 0  Calculate toll segment length     "Init Toll Segment Length"
//   step 1  Initialize network                "Init Network Fields"
//                                             "Init Highway Networks"
//   step 2  Initialize MSA vehicle matrices   "Init MSA Matrices"
//   step 4  Highway distance skim             "Init Distance Skim"
//   step 5  Get zones from network            "Init Zone IDs" (helper, folded in)
//
//   step 3  Prepare park-and-ride data        NOT YET CONVERTED
//   step 6  Compile zonal housing             NOT YET CONVERTED
//   step 7  Compile zonal employment          NOT YET CONVERTED
//
// The three that are missing all read the delivered DaySim population text
// files (?_raw_parcel, ?_raw_household) and step 3 also WRITES one that
// DaySim itself reads back. Three questions have to be settled before they
// can be written faithfully, and none of them is a GISDK question:
//   1. how the converted model READS those files (they are staged with the
//      names DaySim's config expects, and a `.txt` extension is not a table
//      format TransCAD opens by inference);
//   2. the delivered 2020 parcel file carries a leading `ID` column and 104
//      columns where the 2035 file has 102 and starts at `parcelid`, so
//      "field 1" is a different thing per scenario, and Cube's step 3 reads
//      field 1 as the parcel id;
//   3. the delivered `raw_parcel_pnr.dat` that Cube produced is SPACE
//      delimited with several integer columns run together, so the output
//      format has to be established from what DaySim accepts rather than
//      from the writer.
// Doing them on assumptions would produce a file DaySim reads without
// complaint and misparses. They are the next item, with that investigation
// in front of them.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   I-11  `AllLaneToll` is hard-coded 0 in the deck, so the branch that
//         replaces a toll segment's length with its general-purpose twin
//         never fires. Carried as Args.AllLaneToll, defaulting to 0.
//   I-12  tolls.csv codes ZERO in every reversible-lane column (R_AM, R_PM,
//         S_AM, S_PM) on all 711 rows of both delivered scenarios, so the
//         reversible-lane arithmetic is inert. The auxiliary-lane columns
//         (A_AM, A_PM) ARE coded and do fire. Measured 2026-08-16.
//   I-13  TOLL_S3 / MINTOLL_S3 / MAXTOLL_S3 are zero on every row: HOV3 is
//         never charged on a priced segment. Carried as coded.
//   S-14  Cube's intrazonal distance is `lowest(1,1,0.005,10000)*0.5`, which
//         ignores neighbour distances below 0.005 miles.
//         `Distribution.Intrazonal` has no minimum-value option, so our
//         diagonal is the nearest neighbour halved with no floor.
//   S-15  Cube excludes links from the distance skim with EXCLUDEGRP, which
//         acts per DIRECTION; TransCAD's link disable acts on the whole
//         link. Reproduced with a directional prohibitive impedance instead
//         (see "Init Network Fields"), which is exact. 99 / 57 / 46 links
//         in 2020 / 2035 / 2050 qualify in one direction only, so a whole
//         link disable would NOT have been exact.
//
// TWO THINGS THE SOURCE DOES THAT DO NOT SURVIVE AS CODE
// ------------------------------------------------------
//   Cube writes NINE networks, vo.<per>.net, that differ only in the
//   per-period link attributes. This file writes ONE working `.dbd` with
//   per-period FIELDS and builds nine `.net` from it. Same numbers, and it
//   is what lets the later steps write nine periods of loaded volume onto
//   one layer. Recorded in UPGRADES.md.
//
//   `v_1 = 0` and `vt_1 = 0` at Cube lines 185-186 initialise the assignment
//   program's own volume and time work arrays on the output network. They
//   are not link attributes and have no TransCAD analogue at build time;
//   the converted assignment step owns its own accumulators.
//
// THE FIELD NAMES WITH SPACES
// ---------------------------
// `ImportTPPlus` names every Cube attribute `AB <NAME>` / `BA <NAME>`.
// `Network.Create` cannot resolve a field name containing a space -- it
// fails with "Cannot create column X, field name X not found in view" even
// though the Table class reads it happily. "Init Base Fields" copies every
// column the rest of this file needs to a space-free twin, once.
// Note also that the import creates its own `AB_Speed` / `AB_Capacity`
// columns and leaves them EMPTY. They are not Cube data. Cube's values are
// in `AB SPEED` and `AB DISTANCE`.
// ===========================================================================

Macro "Initialization" (Args, Result)
    RunMacro("Init Check Folders", Args)
    RunMacro("Init Copy Network", Args)
    RunMacro("Init Base Fields", Args)
    RunMacro("Init Toll Segment Length", Args)
    RunMacro("Init Network Fields", Args)
    RunMacro("Init Highway Networks", Args)
    RunMacro("Init MSA Matrices", Args)
    RunMacro("Init Distance Skim", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The output tree must exist before anything writes into it. The model
// framework does not create it, and a write into a missing folder fails far
// from its cause.
// ---------------------------------------------------------------------------
Macro "Init Check Folders" (Args)
    folders = {Args.OutputFolder, Args.NetworkFolder, Args.SkimFolder,
               Args.DemandFolder, Args.SummaryFolder}
    for f in folders do
        if GetDirectoryInfo(f, "All") = null
            then Throw("Initialization: output folder does not exist: " + f)
    end
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The scenario input tree is never written during a run, so every step works
// on a copy. This is the copy.
// ---------------------------------------------------------------------------
Macro "Init Copy Network" (Args)
    CopyDatabase(Args.InputLinks, Args.Links)
    if GetFileInfo(Args.Links) = null
        then Throw("Initialization: the working network was not written: " + Args.Links)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Space-free twins of the imported Cube columns, plus the two derived link
// attributes Cube computes in step 1 that do not vary by period.
//
// Cube, lines 189-204:
//     if (capclass=1,6,8,9,16,18,26,36,40,46,51,56)  spdcurv=1
//     elseif (capclass=2,22,24)                      spdcurv=2
//     else                                           spdcurv=3
//     if ((capclass=0,7,99,61) || speed=0)  spdcurv=0, time_1=9999
//     else                                  time_1 = 60*distance/li.1.speed
//
// `SKIMDIST` is the distance-skim impedance and carries S-15: it is the
// coded distance, or a prohibitive value on a link Cube's EXCLUDEGRP would
// have removed. Prohibitive rather than removed, because Cube's exclusion is
// per direction and a TransCAD link disable is not.
// ---------------------------------------------------------------------------
Macro "Init Base Fields" (Args)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    src = {"TOLLID", "GPID", "DISTANCE", "CAPCLASS", "SPEED", "LANES",
           "USECLASS", "BUSLANE"}

    drops = null
    fields = null
    for nm in src do
        for d in {"AB", "BA"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 4,
                                Description: "Cube " + nm + ", copied from '" + d + " " + nm + "'"}}
        end
    end
    for nm in {"SPDCURV", "FFTIME", "SKIMDIST"} do
        for d in {"AB", "BA"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 4,
                                Description: "Cube step 1 " + nm}}
        end
    end

    // Drop first so a re-run re-declares the fields rather than inheriting
    // whatever types the first run happened to establish. Every name here is
    // underscore-separated and cannot collide case-insensitively with the
    // space-separated imported columns.
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: fields})

    for nm in src do
        lyr.("AB_" + nm) = lyr.("AB " + nm)
        lyr.("BA_" + nm) = lyr.("BA " + nm)
    end

    excluded_ab = "([AB_CAPCLASS] = 0 or [AB_CAPCLASS] = 7 or [AB_CAPCLASS] = 99 or " +
                  "[AB_CAPCLASS] = 61 or nz([AB_SPEED]) = 0 or nz([AB_DISTANCE]) = 0)"
    excluded_ba = "([BA_CAPCLASS] = 0 or [BA_CAPCLASS] = 7 or [BA_CAPCLASS] = 99 or " +
                  "[BA_CAPCLASS] = 61 or nz([BA_SPEED]) = 0 or nz([BA_DISTANCE]) = 0)"

    RunMacro("Init Derive Direction", lyr, "AB", excluded_ab, null)
    RunMacro("Init Derive Direction", lyr, "BA", excluded_ba,
             "[BA_DISTANCE] <> null or [BA_CAPCLASS] <> null")

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One direction's speed curve, free-flow time and skim impedance.
//
// `present` scopes the writes to the links that HAVE this direction. A
// direction that does not exist must stay NULL: the network build reads a
// null as "no such direction", and a zero as a real direction carrying zero,
// which fails preprocessing.
// ---------------------------------------------------------------------------
Macro "Init Derive Direction" (lyr, d, excluded, present)
    if present <> null then do
        n = lyr.SelectByQuery({SetName: "hasdir", Filter: present})
        if n = 0 then do
            lyr.ChangeSet()
            Return(1)
        end
    end

    cc = lyr.(d + "_CAPCLASS")
    spd = lyr.(d + "_SPEED")
    dist = lyr.(d + "_DISTANCE")

    dead = (cc = 0 or cc = 7 or cc = 99 or cc = 61 or nz(spd) = 0)

    lyr.(d + "_SPDCURV") =
        if dead then 0
        else if (cc = 1 or cc = 6 or cc = 8 or cc = 9 or cc = 16 or cc = 18 or
                 cc = 26 or cc = 36 or cc = 40 or cc = 46 or cc = 51 or cc = 56) then 1
        else if (cc = 2 or cc = 22 or cc = 24) then 2
        else 3

    // The guard keeps the division defined on the rows the conditional
    // discards; Cube never evaluates it there at all.
    safe_spd = if nz(spd) = 0 then 1 else spd
    lyr.(d + "_FFTIME") = if dead then 9999 else 60 * dist / safe_spd

    // S-15. 999999 is prohibitive against a region whose longest real path is
    // a few hundred miles, and the skim step zeroes any cell that reached it.
    lyr.(d + "_SKIMDIST") = if (dead or nz(dist) = 0) then 999999 else dist

    lyr.ChangeSet()
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 0, lines 100-150. Total length of each toll segment and of its
// general-purpose twin, so step 1 can apportion a segment toll onto links by
// length share.
//
// Cube accumulates in phase=linkmerge, one pass per link RECORD, and a Cube
// network stores one record per direction of travel. The import merged the
// two directions into one AB/BA link, so both directions are summed here.
// Measured 2026-08-16: no delivered scenario codes a TOLLID or GPID in the
// BA direction, so the BA sum contributes nothing today -- it is here so a
// network that does code one is not silently half counted.
//
// Cube exits the run when a toll segment and its general-purpose twin differ
// by more than a quarter mile. Reproduced as a Throw: it is a data check on
// the network, and continuing past it apportions tolls with the wrong
// denominator.
// ---------------------------------------------------------------------------
Macro "Init Toll Segment Length" (Args)
    max_seg = 200                       // Cube `array tseg_length = 200`
    all_lane_toll = nz(Args.AllLaneToll)

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // Cube's ARRAY is zero-filled; a GISDK dim array is NULL-filled, and the
    // sums below add into it.
    dim toll_len[max_seg]
    dim gp_len[max_seg]
    for s = 1 to max_seg do
        toll_len[s] = 0
        gp_len[s] = 0
    end

    num_seg = 0
    for spec in {{"AB_TOLLID", "AB_DISTANCE", "toll"}, {"BA_TOLLID", "BA_DISTANCE", "toll"},
                 {"AB_GPID", "AB_DISTANCE", "gp"}, {"BA_GPID", "BA_DISTANCE", "gp"}} do
        id_field = spec[1]
        len_field = spec[2]
        agg = lyr.Aggregate({GroupBy: id_field,
                             FieldStats: {(len_field): "sum"}})
        v_id = agg.(id_field)
        v_len = agg.("sum_" + len_field)
        for i = 1 to v_id.length do
            id = v_id[i]
            if id = null then continue
            id = r2i(id)
            if id < 1 or id > max_seg then continue
            if spec[3] = "toll" then do
                toll_len[id] = toll_len[id] + nz(v_len[i])
                if id > num_seg then num_seg = id
            end
            else gp_len[id] = gp_len[id] + nz(v_len[i])
        end
    end

    dim out_seg[max_seg]
    dim out_toll[max_seg]
    dim out_gp[max_seg]
    count = 0
    for s = 1 to max_seg do
        if toll_len[s] <= 0 then continue

        // I-11. AllLaneToll is 0 in the delivered deck, so this never fires.
        if all_lane_toll > 0 then toll_len[s] = gp_len[s]

        gap = abs(toll_len[s] - gp_len[s])
        if gap > 0.25
            then Throw("Init Toll Segment Length: toll segment " + String(s) +
                       " is " + String(toll_len[s]) + " miles against " +
                       String(gp_len[s]) + " for its general-purpose twin. " +
                       "Cube exits the run on a gap over 0.25 miles.")

        count = count + 1
        out_seg[count] = s
        out_toll[count] = toll_len[s]
        out_gp[count] = gp_len[s]
    end

    if count = 0
        then Throw("Init Toll Segment Length: no link carries a TOLLID. " +
                   "Either the network has no priced facilities or the TOLLID " +
                   "column did not survive the import.")

    v_seg = Vector(count, "Long", {Constant: 0})
    v_toll = Vector(count, "Double", {Constant: 0})
    v_gp = Vector(count, "Double", {Constant: 0})
    for i = 1 to count do
        v_seg[i] = out_seg[i]
        v_toll[i] = out_toll[i]
        v_gp[i] = out_gp[i]
    end

    out = CreateObject("Table", {Fields: {
        {FieldName: "TOLLSEG", Type: "Integer", Description: "Toll segment id, = TOLLID / GPID on the link"},
        {FieldName: "TOLL_LEN", Type: "Real", Decimals: 5, Description: "Total length of the tolled links, miles"},
        {FieldName: "GP_LEN", Type: "Real", Decimals: 5, Description: "Total length of the general-purpose twin, miles"}}})
    out.AddRows({EmptyRows: count})
    out.TOLLSEG = v_seg
    out.TOLL_LEN = v_toll
    out.GP_LEN = v_gp
    out.Export({FileName: Args.TollSegLength})

    AppendToLogFile(0, "Init Toll Segment Length: " + String(count) +
                       " segments, highest TOLLID " + String(num_seg))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 1, lines 170-345. The per-period link attributes.
//
// Per period and direction: USECLASS, LANES, BUSLANE, the four tolls, and
// the four minimum and four maximum tolls the toll optimization loop reads.
// Everything else step 1 computes is period-invariant and was done in
// "Init Base Fields".
//
// Order matters and follows Cube's, because the lane adjustments accumulate:
//   a. copy USECLASS, LANES, BUSLANE from the network
//   b. off-peak periods (md5, ev2, n11) turn HOV and HOV3 lanes into general
//      purpose, and tolled capclass-8 links with them
//   c. toll segments get their apportioned tolls and their added lanes
//   d. general-purpose twins lose the lanes the toll segment gained
//   e. bus lanes take general-purpose lanes away
//
// The lookups have no FAIL coded, so Cube CLAMPS at both ends of the key
// range and returns 0 for an in-range miss. Measured 2026-08-16 against the
// delivered data: all 711 keys the network can generate are present, so no
// clamp and no in-range miss can fire. The guard below turns a future
// network that breaks that into an error rather than a silent clamp.
// ---------------------------------------------------------------------------
Macro "Init Network Fields" (Args)
    periods = Args.periods
    toll_names = {"TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV",
                  "MINTOLLDA", "MINTOLLS2", "MINTOLLS3", "MINTOLLCV",
                  "MAXTOLLDA", "MAXTOLLS2", "MAXTOLLS3", "MAXTOLLCV"}
    toll_cols = {"TOLL_DA", "TOLL_S2", "TOLL_S3", "TOLL_CV",
                 "MINTOLL_DA", "MINTOLL_S2", "MINTOLL_S3", "MINTOLL_CV",
                 "MAXTOLL_DA", "MAXTOLL_S2", "MAXTOLL_S3", "MAXTOLL_CV"}

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // One AddFields call for the whole per-period schema. Adding fields to a
    // populated table a second time can null what the first call wrote.
    drops = null
    fields = null
    for per in periods do
        for d in {"AB", "BA"} do
            for nm in {"USECLASS", "LANES", "BUSLANE"} do
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Integer",
                                    Description: "Cube step 1 " + nm + ", period " + per}}
            end
            for nm in toll_names do
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Real", Decimals: 4,
                                    Description: "Cube step 1 " + nm + ", period " + per}}
            end
        end
    end
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: fields})

    seg_len = RunMacro("Init Segment Lengths", Args)

    for p = 1 to periods.length do
        per = periods[p]

        for d in {"AB", "BA"} do
            // (a) and (b). A one-way link's BA columns stay null throughout,
            // because every write below is scoped to a query that a null
            // direction does not satisfy.
            n = lyr.SelectByQuery({SetName: "hasdir",
                                   Filter: "[" + d + "_DISTANCE] <> null"})
            if n > 0 then do
                uc = lyr.(d + "_USECLASS")
                lyr.(d + "_" + per + "_LANES") = lyr.(d + "_LANES")
                lyr.(d + "_" + per + "_BUSLANE") = lyr.(d + "_BUSLANE")
                if p = 4 or p = 8 or p = 9 then do
                    tid = nz(lyr.(d + "_TOLLID"))
                    cc = nz(lyr.(d + "_CAPCLASS"))
                    lyr.(d + "_" + per + "_USECLASS") =
                        if (uc = 2 or uc = 3 or (tid > 0 and cc = 8)) then 4 else uc
                end
                else lyr.(d + "_" + per + "_USECLASS") = uc

                for nm in toll_names do
                    lyr.(d + "_" + per + "_" + nm) = 0
                end
            end
            lyr.ChangeSet()
        end

        RunMacro("Init Apply Tolls", Args, lyr, per, p, seg_len, toll_names, toll_cols)
        RunMacro("Init Apply Bus Lanes", Args, lyr, per, p)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Step 0's output, as an array keyed by segment id, for the apportionment
// denominator.
// ---------------------------------------------------------------------------
Macro "Init Segment Lengths" (Args)
    tbl = CreateObject("Table", {FileName: Args.TollSegLength})
    v_seg = tbl.TOLLSEG
    v_len = tbl.TOLL_LEN

    dim seg_len[200]
    for i = 1 to v_seg.length do
        seg_len[r2i(v_seg[i])] = v_len[i]
    end
    Return(seg_len)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 254-316. One period's toll apportionment and lane adjustments.
//
//     TOLLDA = tolls(4,idx) * DISTANCE / tollseg_length(2,TOLLID)
//
// so a segment toll is spread over its links by length share, while the
// minimum and maximum tolls are segment-level values copied onto every link
// of the segment unchanged.
//
// The toll branch is guarded `TOLLID > 0 && GPID = 0`, so a link that is both
// a toll segment and a general-purpose twin is priced by neither. Carried as
// coded.
// ---------------------------------------------------------------------------
Macro "Init Apply Tolls" (Args, lyr, per, p, seg_len, toll_names, toll_cols)
    if Args.TollTable = null or GetFileInfo(Args.TollTable) = null then do
        // 2020 has no tolls.csv anywhere in the delivery. Registered as a
        // delivery gap; a base year with no priced facilities is the only
        // reading available, and it must be visible in the log.
        AppendToLogFile(0, "Init Apply Tolls: no toll table for this scenario, " +
                           "period " + per + " left unpriced")
        Return(1)
    end

    tolls = CreateObject("Table", {FileName: Args.TollTable})
    key_min = tolls.IDX.Min
    key_max = tolls.IDX.Max

    n = tolls.SelectByQuery({SetName: "thisperiod", Filter: "PERIOD = " + String(p)})
    if n = 0
        then Throw("Init Apply Tolls: the toll table has no rows for period " +
                   String(p) + ". Cube would clamp to the nearest coded period.")

    v_seg = tolls.TOLLSEG
    v_a_am = tolls.A_AM
    v_a_pm = tolls.A_PM
    v_r_am = tolls.R_AM
    v_r_pm = tolls.R_PM
    v_s_am = tolls.S_AM
    v_s_pm = tolls.S_PM

    dim v_toll[toll_cols.length]
    for c = 1 to toll_cols.length do
        v_toll[c] = tolls.(toll_cols[c])
    end

    for i = 1 to v_seg.length do
        seg = r2i(v_seg[i])
        idx = seg * 100 + p
        if idx < key_min or idx > key_max
            then Throw("Init Apply Tolls: key " + String(idx) + " is outside the " +
                       "coded range of the toll table. Cube CLAMPS here rather " +
                       "than failing, which is silent; this network needs a toll " +
                       "table that covers it.")

        length_here = seg_len[seg]

        for d in {"AB", "BA"} do
            // (c) the tolled links of this segment
            n = lyr.SelectByQuery({SetName: "tolled",
                Filter: "[" + d + "_TOLLID] = " + String(seg) + " and nz([" + d + "_GPID]) = 0"})
            if n > 0 then do
                if nz(length_here) <= 0
                    then Throw("Init Apply Tolls: toll segment " + String(seg) +
                               " has no length, so the apportionment would divide " +
                               "by zero. Check step 0's output.")
                dist = lyr.(d + "_DISTANCE")
                for c = 1 to 4 do
                    lyr.(d + "_" + per + "_" + toll_names[c]) = v_toll[c][i] * dist / length_here
                end
                for c = 5 to toll_cols.length do
                    lyr.(d + "_" + per + "_" + toll_names[c]) = v_toll[c][i]
                end
                // I-12: R_AM / R_PM / S_AM / S_PM are zero on every delivered
                // row, so only the auxiliary-lane terms move a lane count.
                added = max(0, v_r_am[i]) + max(0, v_r_pm[i]) +
                        v_s_am[i] + v_s_pm[i] + v_a_am[i] + v_a_pm[i]
                if added <> 0
                    then lyr.(d + "_" + per + "_LANES") = lyr.(d + "_" + per + "_LANES") + added
            end
            lyr.ChangeSet()

            // (d) the general-purpose twin gives up what the toll gained
            n = lyr.SelectByQuery({SetName: "gptwin",
                Filter: "[" + d + "_GPID] = " + String(seg)})
            if n > 0 then do
                removed = min(0, v_r_am[i]) + min(0, v_r_pm[i]) -
                          max(0, v_a_am[i]) - max(0, v_a_pm[i])
                if removed <> 0
                    then lyr.(d + "_" + per + "_LANES") = lyr.(d + "_" + per + "_LANES") + removed
            end
            lyr.ChangeSet()
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 320-340. Bus-only lanes take general-purpose lanes away, and a
// period with no transit lanes coded clears BUSLANE so the transit background
// speeds are set from an ordinary link.
// ---------------------------------------------------------------------------
Macro "Init Apply Bus Lanes" (Args, lyr, per, p)
    if Args.TransitLanes = null or GetFileInfo(Args.TransitLanes) = null
        then Throw("Init Apply Bus Lanes: transit_lanes table not found: " +
                   String(Args.TransitLanes))

    tbl = CreateObject("Table", {FileName: Args.TransitLanes})
    key_min = tbl.IDX.Min
    key_max = tbl.IDX.Max

    n = tbl.SelectByQuery({SetName: "thisperiod", Filter: "PERIOD = " + String(p)})
    if n = 0
        then Throw("Init Apply Bus Lanes: the transit lane table has no rows for " +
                   "period " + String(p) + ".")

    v_fac = tbl.FACTYPE
    v_trn = tbl.TRN_LANES
    v_taken = tbl.GP_TAKEN

    for i = 1 to v_fac.length do
        fac = r2i(v_fac[i])
        idx = fac * 100 + p
        if idx < key_min or idx > key_max
            then Throw("Init Apply Bus Lanes: key " + String(idx) + " is outside " +
                       "the coded range of the transit lane table.")

        for d in {"AB", "BA"} do
            n = lyr.SelectByQuery({SetName: "buslane",
                Filter: "[" + d + "_BUSLANE] = " + String(fac)})
            if n > 0 then do
                if v_taken[i] <> 0
                    then lyr.(d + "_" + per + "_LANES") =
                             lyr.(d + "_" + per + "_LANES") - v_taken[i]
                if v_trn[i] = 0 then lyr.(d + "_" + per + "_BUSLANE") = 0
            end
            lyr.ChangeSet()
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 1's `neto=vo.@per@.net`, as nine compiled routing networks.
//
// The link fields registered here are what every later step can minimize or
// read. `Network.Settings` designates the centroids; without it the path
// finder routes traffic THROUGH zones.
//
// The toll MECHANISM is deliberately not configured here. SACSIM charges
// tolls inside the assignment's own generalized-cost FUNCTION (Cube line
// 3826, `time + (li.tollda + lw.AOcost) * ivot`), not through a platform toll
// field, so `LinkTollFilter` belongs to whichever step decides that, and
// setting it here would imply a decision this step does not make.
// ---------------------------------------------------------------------------
Macro "Init Highway Networks" (Args)
    periods = Args.periods

    for per in periods do
        net_file = Args.("HwyNet" + RunMacro("Init Period Suffix", per))

        o = CreateObject("Network.Create")
        o.LayerDB = Args.Links
        o.OutNetworkName = net_file
        o.TimeUnits = "Minutes"
        o.AddLinkField({Name: "FFTime", Field: {"AB_FFTIME", "BA_FFTIME"}, IsTimeField: true})
        o.AddLinkField({Name: "Distance", Field: {"AB_DISTANCE", "BA_DISTANCE"}, IsTimeField: false})
        o.AddLinkField({Name: "SkimDist", Field: {"AB_SKIMDIST", "BA_SKIMDIST"}, IsTimeField: false})
        o.AddLinkField({Name: "CapClass", Field: {"AB_CAPCLASS", "BA_CAPCLASS"}, IsTimeField: false})
        o.AddLinkField({Name: "SpdCurv", Field: {"AB_SPDCURV", "BA_SPDCURV"}, IsTimeField: false})
        o.AddLinkField({Name: "Speed", Field: {"AB_SPEED", "BA_SPEED"}, IsTimeField: false})
        o.AddLinkField({Name: "UseClass",
                        Field: {"AB_" + per + "_USECLASS", "BA_" + per + "_USECLASS"},
                        IsTimeField: false})
        o.AddLinkField({Name: "Lanes",
                        Field: {"AB_" + per + "_LANES", "BA_" + per + "_LANES"},
                        IsTimeField: false})
        o.AddLinkField({Name: "BusLane",
                        Field: {"AB_" + per + "_BUSLANE", "BA_" + per + "_BUSLANE"},
                        IsTimeField: false})
        for nm in {"TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV"} do
            o.AddLinkField({Name: nm,
                            Field: {"AB_" + per + "_" + nm, "BA_" + per + "_" + nm},
                            IsTimeField: false})
        end
        o.Run()

        ns = CreateObject("Network.Settings")
        ns.LayerDB = Args.Links
        ns.LoadNetwork(net_file)
        ns.CentroidFilter = "[Zone Centroid] = 'Y'"
        ns.Run()
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// "h07" -> "H07", "md5" -> "Md5". The Args registry names the nine networks
// and the nine matrices with the period code in Pascal case.
// ---------------------------------------------------------------------------
Macro "Init Period Suffix" (per)
    Return(Upper(Left(per, 1)) + Right(per, 2))
endMacro


// ---------------------------------------------------------------------------
// The zone ids: the centroid nodes of the working network, which is where
// Cube's `log var=_zones` (step 5) comes from.
// ---------------------------------------------------------------------------
Macro "Init Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids", Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("Init Zone IDs: the network has no centroid nodes. Everything " +
                   "zonal downstream depends on this.")
    ids = SortVector(nodes.ID, {Order: "Ascending"})
    nodes.ChangeSet()
    Return(ids)
endMacro


// ---------------------------------------------------------------------------
// Cube step 2, lines 348-396. Nine zero matrices to seed the method of
// successive averages on the first feedback iteration.
//
// Cube writes 24 cores and names none of them. Only the first 15 are ever
// read: step 47 reads `mi.3.01` through `mi.3.15` from this file and writes
// 15 NAMED cores back over it (line 3484, `da1,s21,s31,c21,c31, da2,...`).
// The nine dead cores are dropped and the 15 live ones carry step 47's own
// names from the start, so nothing downstream has to address a core by
// position. Recorded in UPGRADES.md; the numbers are unchanged.
// ---------------------------------------------------------------------------
Macro "Init MSA Matrices" (Args)
    cores = {"da1", "s21", "s31", "c21", "c31",
             "da2", "s22", "s32", "c22", "c32",
             "da3", "s23", "s33", "c23", "c33"}

    zone_ids = RunMacro("Init Zone IDs", Args)

    for per in Args.periods do
        out_file = Args.("VehAvg" + RunMacro("Init Period Suffix", per))

        obj = CreateObject("Matrix", {Empty: TRUE})
        obj.CreateFromArrays({
            RowIDs: zone_ids,
            ColIDs: zone_ids,
            MatrixNames: cores,
            RowIndexName: "RowZoneIndex",
            ColIndexName: "ColumnZoneIndex",
            NewMatrixInfo: {
                FileName: out_file,
                MatrixLabel: "MSA vehicle trips " + per,
                DataType: "Float",
                Compressed: 1,
                // Row major: an assignment demand matrix must be, and this
                // file becomes one on the first feedback iteration.
                ColumnMajor: 0
            }})

        m = CreateObject("Matrix", out_file)
        for c in cores do
            m.(c) := 0
        end
        m = null
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 4, lines 462-494. The free-flow highway distance skim.
//
// Cube skims `vo.md5.net`, described in its own comment as "any network with
// the exclusion groups worked out" -- the network choice is arbitrary and the
// result is period-independent, because the impedance is coded distance.
//
// The exclusion is S-15: `SkimDist` is prohibitive in the direction Cube
// would have excluded, so a pair reachable only through excluded links comes
// back at an absurd value rather than being merely unreachable. Cube codes
// `noaccess=0` for those, so they are zeroed, and the intrazonal fill then
// replaces the diagonal.
// ---------------------------------------------------------------------------
Macro "Init Distance Skim" (Args)
    net_file = Args.HwyNetMd5

    obj = CreateObject("Network.Skims")
    obj.Network = net_file
    obj.LayerDB = Args.Links
    obj.Origins = "[Zone Centroid] = 'Y'"
    obj.Destinations = "[Zone Centroid] = 'Y'"
    obj.Minimize = "SkimDist"
    obj.OutputMatrix({MatrixFile: Args.DistanceSkim, Matrix: "AutoDistance"})
    ok = obj.Run()
    if !ok then Throw("Init Distance Skim: the distance skim failed.")

    // Cube's `noaccess=0`. The threshold is far above any real path length
    // and far below one prohibitive link.
    m = CreateObject("Matrix", Args.DistanceSkim)
    m.SkimDist := if m.SkimDist >= 100000 then 0 else m.SkimDist
    m = null

    // Cube: iz1 = lowest(1,1,0.005,10000)*0.5, the nearest neighbour halved.
    // S-14: the 0.005 floor has no equivalent option here.
    iz = CreateObject("Distribution.Intrazonal")
    iz.SetMatrix({MatrixFile: Args.DistanceSkim, Matrix: "SkimDist"})
    iz.OperationType = "Replace"
    iz.TreatMissingAsZero = false
    iz.Neighbours = 1
    iz.Factor = 0.5
    ok = iz.Run()
    if !ok then Throw("Init Distance Skim: the intrazonal fill failed.")

    Return(1)
endMacro
