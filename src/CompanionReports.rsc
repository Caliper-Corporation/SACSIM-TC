// ===========================================================================
// CompanionReports.rsc -- the two hand-run companion scripts (S-34)
//
// `sacsim23 attach skims to trips_MTP_181.s` and `sacsim23_ixxi_cveh_taz.s`.
// The third companion, `sacsim23 DayNet vmt_new.s`, is NOT here: it converts
// as `PP Daily VMT` in PostProcess.rsc, because daily VMT is a headline
// output rather than a side report.
//
// THIS IS A HAND-RUN MACRO, NOT A FLOWCHART NODE, and that is both faithful
// and load-bearing. Neither source script is invoked by the master deck --
// there is no shell escape naming either one, and neither is among the deck's
// 64 RUN PGM blocks. They are post-processing a modeller runs by hand, so the
// converted form runs by hand too.
//
// IT WAS A NODE FOR THREE DAYS AND THAT BROKE THE MODEL. Adding a fifteenth
// FlowChartNode stopped `Initialization` executing at all: the framework
// reported being at step Initialization while running the HighwaySkimming
// macro, so the output tree was never created and the first step to touch a
// missing file was the one that failed. D-44. The macro below is unchanged;
// only its wiring was at fault.
//
// TO RUN IT: call `RunMacro("CompanionReports", Args, )` with an Args from a
// completed run, the way validation drivers do. Do NOT re-add a node.
//
// WHY IT STAYS OPT-IN
// -------------------
// `attach skims to trips` BUILDS ITS OWN NINE-PERIOD AUTO SKIM, on constants
// that are not this model's:
//
//     cost per mile   0.181 peak / 0.16 off peak   vs Args.AutoCostPerMile
//     value of time   60/17.80                     vs Args.VOT of 6.13
//
// It is a second, parallel auto skim that contradicts the one the rest of the
// model runs on. It needs its own NINE NETWORKS as well as its own skims,
// because a pathfinder minimises a field registered on the network at build
// time and this impedance is not among the fields `Init Highway Networks`
// registers. Nine builds plus twenty-seven skims plus a nine-and-a-half
// million row join, to produce outputs nothing else in the model reads.
//
// The constants are reproduced, not reconciled. That the peak figure and
// `Args.AutoCostPerMile` agree numerically for 2020 and 2035 is a coincidence
// of vintage: 2050 runs the model at 0.1856 and this script still at 0.181.
//
// WHAT IT PRODUCES
//   Args.TripsWithSkims   the DaySim trip file with three columns appended:
//                         timeau, distau, distcong. Declared since the first
//                         Args pass and unwritten until now
//   Args.IXXITazTable     external-trip zonal indicators, fourteen columns
//   Args.CVehTazTable     commercial-vehicle zonal indicators, nine columns
//
// DEFECTS REPRODUCED HERE
//   D-42  the evening shared-ride external trips keep only the last of four
//         purposes, because three of four lines drop their accumulator
//   D-43  off-peak shared-ride externals are priced on the drive-alone skim
//         mid-expression, where the two peak periods use the shared-ride mean
// ===========================================================================

Macro "CompanionReports" (Args, Result)
    RunMacro("CR Require Inputs", Args)
    RunMacro("CR Companion Skims", Args)
    RunMacro("CR Attach Skims To Trips", Args)
    RunMacro("CR IXXI Zonal", Args)
    RunMacro("CR CVeh Zonal", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything this step reads comes from a run that has already finished.
// Enabling the node on a scenario whose loop has not run gives one clear
// sentence here rather than a null-matrix failure nine skims later.
// ---------------------------------------------------------------------------
Macro "CR Require Inputs" (Args)
    need = {{"the working highway network",   Args.Links},
            {"the DaySim trip file",          Args.DaySimTrips},
            {"the external trip matrix",      Args.TripsExternal},
            {"the commercial vehicle matrix", Args.TripsCV},
            {"the parcel file",               Args.RawParcels}}
    for item in need do
        if item[2] = null or GetFileInfo(item[2]) = null
            then Throw("CompanionReports: " + item[1] + " is missing: " +
                       (if item[2] = null then "(the Args entry is null)"
                                          else item[2]) +
                       ". This step reports on a COMPLETED run. Run the " +
                       "scenario through Post Process first, then enable " +
                       "'Companion Reports'.")
    end
    if GetDirectoryInfo(Args.SummaryFolder, "All") = null
        then CreateDirectory(Args.SummaryFolder)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// THE SECOND AUTO SKIM. Nine periods, nine cores each.
//
// Cube's `loop p=1,9` holds two RUN PGM=HIGHWAY bodies that differ in exactly
// one value, `CostPerMile`: 0.181 for the six peak periods and 0.16 for md5,
// ev2 and n11. Everything else in the two bodies is character-identical, so
// this is one macro with the cost passed in.
//
// THE IMPEDANCE, transcribed:
//
//     lw.AOCost   = li.distance * CostPerMile
//     lw.imped_da = li.time_1 + (li.tollda*tollivot + lw.AOCost*ivot)
//     lw.imped_s2 = li.time_1 + (li.tolls2*tollivot + lw.AOCost*ivot) / 1.00
//     lw.imped_s3 = li.time_1 + (li.tolls3*tollivot + lw.AOCost*ivot) / 1.00
//
// `HOV2Divisor` and `HOV3Divisor` are both 1.00 and the source says why:
// "No need to divide by occupancy since DaySim places shared ride trips in
// higher VOT class". They were 1.66 and 2.23. The division by one is written
// out rather than dropped, so the two retired constants stay visible in the
// expression that would carry them.
//
// `tollivot` takes 150 for the no-toll class and `ivot` otherwise. The script
// fixes `tnt=1`, so the 150 branch cannot be reached. It is recorded in
// `Args.CompanionTollPerception` and not coded, because coding a branch that
// cannot be taken invites someone to take it.
//
// THE THREE CLASSES are the USECLASS link groups: general purpose 1, HOV2 2,
// HOV3+ 3. Drive alone excludes groups 2 and 3, shared-2 excludes 3, and
// shared-3 excludes nothing.
//
// `vc10dist` is link distance where the loaded volume-capacity ratio is at or
// above 1.0 and zero otherwise, so its skim core is congested distance.
// ---------------------------------------------------------------------------
Macro "CR Companion Skims" (Args)
    ivot = 60.0 / Args.CompanionVOT

    for per in Args.periods do
        sfx = RunMacro("Model Period Suffix", per)

        // Peak is the six the source names as `IF (p=1,2,3,5,6,7)`, which is
        // h07 h08 h09 h15 h16 h17. Naming them reads against the deck's own
        // `if (p=NN) per='xxx'` block; testing a position would not.
        peak = (per = "h07" or per = "h08" or per = "h09" or
                per = "h15" or per = "h16" or per = "h17")
        cpm  = if peak then Args.CompanionCostPerMilePeak
                       else Args.CompanionCostPerMileOffPeak

        RunMacro("CR Skim One Period", Args, per, sfx,
                 Args.("CompanionSkim" + sfx), cpm, ivot)
    end

    AppendToLogFile(0, "CR Companion Skims: nine periods, nine cores each, " +
                       "at cost per mile " +
                       String(Args.CompanionCostPerMilePeak) + " peak / " +
                       String(Args.CompanionCostPerMileOffPeak) +
                       " off peak and VOT " + String(Args.CompanionVOT) +
                       ". NOT the model's own constants -- S-34.")
    Return(1)
endMacro


Macro "CR Skim One Period" (Args, per, sfx, out, cpm, ivot)
    // AB and BA are SEPARATE FIELDS on this layer, not one field the
    // platform splits: the network carries `AB_h07_VC` and `BA_h07_VC` as
    // two columns, and `AddFields` on "CR_VC10" would make a single
    // undirected column that `lyr.AB_CR_VC10` then cannot find.
    base    = {"CR_AOCost", "CR_VC10", "CR_ImpedDA", "CR_ImpedS2", "CR_ImpedS3"}
    scratch = null
    specs   = null
    for b in base do
        for d in {"AB", "BA"} do
            scratch = scratch + {d + "_" + b}
            specs   = specs + {{FieldName: d + "_" + b, Type: "Real"}}
        end
    end

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    lyr.DropFields({FieldNames: scratch, NotFoundError: false})
    lyr.AddFields({Fields: specs})

    // AB and BA carry their own values on every one of these, so the whole
    // impedance is built per direction. A single-field version would price
    // the reverse direction with the forward direction's toll.
    for d in {"AB", "BA"} do
        vc   = lyr.(d + "_" + per + "_VC")
        dist = lyr.(d + "_DISTANCE")
        tm   = lyr.(d + "_" + per + "_TIME")
        tda  = lyr.(d + "_" + per + "_TOLLDA")
        ts2  = lyr.(d + "_" + per + "_TOLLS2")
        ts3  = lyr.(d + "_" + per + "_TOLLS3")

        uc  = nz(lyr.(d + "_" + per + "_USECLASS"))
        aoc = nz(dist) * cpm
        lyr.(d + "_CR_VC10")   = if nz(vc) >= 1.0 then nz(dist) else 0.0
        lyr.(d + "_CR_AOCost") = aoc

        imp_da = nz(tm) + (nz(tda) * ivot + aoc * ivot)
        imp_s2 = nz(tm) + (nz(ts2) * ivot + aoc * ivot) / 1.00
        imp_s3 = nz(tm) + (nz(ts3) * ivot + aoc * ivot) / 1.00

        // THE CLASS EXCLUSION IS A PROHIBITIVE IMPEDANCE, not a link disable,
        // and that is this model's established reading of Cube's EXCLUDEGRP:
        // `USECLASS` is DIRECTIONAL and a link disable is not, so disabling
        // the link would exclude the reverse direction too. S-15, and the
        // same 999999 `Hwy Skim Impedance Fields` uses.
        //
        // Cube's groups from USECLASS: 1 is general purpose (USECLASS 0),
        // 2 is HOV2+ (2), 3 is HOV3+ (3). Drive alone excludes 2 and 3,
        // shared-2 excludes 3, shared-3 excludes nothing. USECLASS 1 is in no
        // group and is therefore never excluded.
        lyr.(d + "_CR_ImpedDA") = if (uc = 2 or uc = 3) then 999999 else imp_da
        lyr.(d + "_CR_ImpedS2") = if uc = 3 then 999999 else imp_s2
        lyr.(d + "_CR_ImpedS3") = imp_s3
    end
    lyr = null

    // The pathfinder minimises a field registered ON THE NETWORK, so this
    // impedance needs its own build. `Init Highway Networks` registers Time,
    // T0, Distance, SkimDist, CapClass, SpdCurv, Speed, UseClass, Lanes,
    // BusLane and AOCOST, and none of them is this.
    net = Args.NetworkFolder + "\\companion_" + per + ".net"
    o = CreateObject("Network.Create")
    o.LayerDB = Args.Links
    o.TimeUnits = "Minutes"
    o.LengthField = "Length"
    o.AddLinkField({Name: "CR_ImpedDA",
                    Field: {"AB_CR_ImpedDA", "BA_CR_ImpedDA"},
                    IsTimeField: true})
    o.AddLinkField({Name: "CR_ImpedS2",
                    Field: {"AB_CR_ImpedS2", "BA_CR_ImpedS2"},
                    IsTimeField: true})
    o.AddLinkField({Name: "CR_ImpedS3",
                    Field: {"AB_CR_ImpedS3", "BA_CR_ImpedS3"},
                    IsTimeField: true})
    o.AddLinkField({Name: "CR_Time",
                    Field: {"AB_" + per + "_TIME", "BA_" + per + "_TIME"},
                    IsTimeField: true})
    o.AddLinkField({Name: "CR_Dist",
                    Field: {"AB_DISTANCE", "BA_DISTANCE"},
                    IsTimeField: false})
    o.AddLinkField({Name: "CR_VC10",
                    Field: {"AB_CR_VC10", "BA_CR_VC10"},
                    IsTimeField: false})
    o.AddLinkField({Name: "UseClass",
                    Field: {"AB_" + per + "_USECLASS",
                            "BA_" + per + "_USECLASS"},
                    IsTimeField: false})
    o.OutNetworkName = net
    if !o.Run()
        then Throw("CR Skim One Period: the companion network build failed " +
                   "for " + per + ".")
    o = null

    // REQUIRED, and omitting it was a real bug rather than a tidiness point.
    // `Init Highway Networks` says why in its own comment: "Network.Settings
    // designates the centroids; without it the path finder routes traffic
    // THROUGH zones." A companion network built without it skims a different
    // network from the model's, on the same links.
    ns = CreateObject("Network.Settings")
    ns.LayerDB = Args.Links
    ns.LoadNetwork(net)
    ns.CentroidFilter = "[Zone Centroid] = 'Y'"
    ns.Run()
    ns = null

    // Three classes into three scratch matrices, then one nine-core output in
    // the source's own core order: da time/dist/cdist, then s2, then s3. The
    // trip join addresses them by that order, exactly as Cube's `matval(f, n,
    // otaz, dtaz)` does.
    tmp = null
    // No exclusion query: the exclusion is already baked into each class's
    // impedance above, per S-15.
    specs = {{"da", "CR_ImpedDA"}, {"s2", "CR_ImpedS2"}, {"s3", "CR_ImpedS3"}}
    for sp in specs do
        t = Args.SkimFolder + "\\_cr_" + per + "_" + sp[1] + ".mtx"
        if GetFileInfo(t) <> null then DeleteFile(t)
        sk = CreateObject("Network.Skims")
        sk.Network = net
        sk.LayerDB = Args.Links
        sk.Origins = "[Zone Centroid] = 'Y'"
        sk.Destinations = "[Zone Centroid] = 'Y'"
        sk.Minimize = sp[2]
        sk.AddSkimField({"CR_Time", "All"})
        sk.AddSkimField({"CR_Dist", "All"})
        sk.AddSkimField({"CR_VC10", "All"})
        sk.OutputMatrix({MatrixFile: t,
                         Matrix: "companion " + per + " " + sp[1]})
        if !sk.Run()
            then Throw("CR Skim One Period: the " + sp[1] + " skim failed " +
                       "for " + per + ".")
        sk = null
        tmp = tmp + {{sp[1], t}}
    end

    RunMacro("CR Assemble Skim", Args, per, out, tmp)
    for t in tmp do
        DeleteFile(t[2])
    end
    DeleteFile(net)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Nine cores in one matrix, named as the source names them and ordered as the
// source indexes them:
//
//     1 da_time  2 da_dist  3 da_cdist
//     4 s2_time  5 s2_dist  6 s2_cdist
//     7 s3_time  8 s3_dist  9 s3_cdist
//
// THE INTRAZONALS ARE SET ON SIX CORES AND NOT NINE, and that asymmetry is
// the source's. Cube computes `lowest(...)*0.5` for cores 1, 2, 4, 5, 7 and 8
// -- the time and distance cores -- and NOT for 3, 6 and 9, the
// congested-distance cores, which keep the zero the skim leaves on the
// diagonal. An intrazonal trip accruing no congested distance is defensible,
// so this is reproduced without a defect entry.
//
// `lowest(n, 1, 0.005, 10000)` is the smallest value in the row at or above
// 0.005 and at or below 10000, halved. The floor is what skips the zeros a
// no-path cell leaves.
// ---------------------------------------------------------------------------
Macro "CR Assemble Skim" (Args, per, out, tmp)
    names = {{"da", {"da_time", "da_dist", "da_cdist"}},
             {"s2", {"s2_time", "s2_dist", "s2_cdist"}},
             {"s3", {"s3_time", "s3_dist", "s3_cdist"}}}

    // `Model New Matrix` is the house constructor and names its indices
    // Origin / Destination, which U-22 made the single convention. Building
    // by hand here would reintroduce the second one.
    if GetFileInfo(out) <> null then DeleteFile(out)
    zone_ids = RunMacro("Model Zone IDs", Args)
    m = RunMacro("Model New Matrix", out,
                 zone_ids,
                 {"da_time", "da_dist", "da_cdist",
                  "s2_time", "s2_dist", "s2_cdist",
                  "s3_time", "s3_dist", "s3_cdist"},
                 "companion " + per)

    // ADDRESS THE SOURCE CORES BY NAME, NOT BY INDEX.
    //
    // `Network.Skims` emits the MINIMISED FIELD as core 1 and the
    // `AddSkimField` cores after it, each suffixed " (Skim)". So a skim that
    // minimises CR_ImpedDA and skims CR_Time, CR_Dist and CR_VC10 produces
    //
    //     1 CR_ImpedDA   2 CR_Time (Skim)   3 CR_Dist (Skim)   4 CR_VC10 (Skim)
    //
    // Taking cores[1..3] shifted every quantity one place: da_time received
    // the generalized cost, da_dist received MINUTES, da_cdist received
    // distance, and the congested distance was dropped. It read as plausible
    // because 29.5 miles over 45 minutes is 39 mph, so an implied-speed check
    // could not tell the shift from the truth. S-40.
    src_names = {"CR_Time (Skim)", "CR_Dist (Skim)", "CR_VC10 (Skim)"}
    for grp in names do
        src = CreateObject("Matrix", RunMacro("CR Find Tmp", tmp, grp[1]))
        have = src.GetCoreNames()
        for i = 1 to 3 do
            if ArrayPosition(have, {src_names[i]}, ) = 0
                then Throw("CR Assemble Skim: the " + grp[1] + " skim for " +
                           per + " has no core '" + src_names[i] +
                           "'. It carries " + String(have.length) + ". A " +
                           "renamed skim core silently shifts every quantity " +
                           "one place -- see S-40.")
            m.(grp[2][i]) := src.(src_names[i])
        end
        src = null
    end

    // The six cores the source gives an intrazonal, and the three it does not.
    //
    // `lowest(n, 1, 0.005, 10000)` is the smallest value in the row WITHIN
    // [0.005, 10000], halved. The lower bound is the whole point: a plain row
    // minimum would find the ZEROS that unreachable cells leave and set every
    // intrazonal to zero. So the window is applied first, on a scratch core,
    // by pushing everything outside it above any real value.
    m.AddCores({"_cr_win"})
    for cn in {"da_time", "da_dist", "s2_time", "s2_dist",
               "s3_time", "s3_dist"} do
        m._cr_win := if m.(cn) >= 0.005 and m.(cn) <= 10000
                         then m.(cn) else 99999.0
        v = m.GetVector({Core: "_cr_win", Marginal: "Row Minimum"})

        // A row with no value inside the window has no intrazonal to find and
        // takes zero, which is what Cube's `lowest` returns when it finds
        // nothing.
        v = if v >= 99999.0 then 0.0 else v * 0.5
        m.SetVector({Core: cn, Vector: v, Diagonal: "True"})
    end
    m.DropCores({"_cr_win"})
    m = null
    Return(1)
endMacro


Macro "CR Find Tmp" (tmp, tag)
    for t in tmp do
        if t[1] = tag then Return(t[2])
    end
    Throw("CR Find Tmp: no scratch skim tagged '" + tag + "'.")
endMacro


// ---------------------------------------------------------------------------
// THE TRIP JOIN. Cube's second RUN PGM=MATRIX in `attach skims to trips`.
//
// Every trip is split across the nine highway periods by the fraction of its
// duration falling in each, and auto time, distance and congested distance
// are the period-weighted sums of the matching skim cells.
//
// THE PERIOD BOUNDARIES are the source's `seghr` array, in hours:
//
//     a1 07-08   a2 08-09   a3 09-10   md 10-15   p1 15-16
//     p2 16-17   p3 17-18   ev 18-20   ni the remainder
//
// The loop runs `s=1,8` and `ni` is one minus the other eight, floored at
// zero, so the night period is defined by SUBTRACTION and absorbs any
// rounding. Those nine map onto the model's nine periods in order.
//
// A TRIP THAT CROSSES MIDNIGHT is split in two, `dephr` to 24 and 0 to the
// arrival hour, and both halves are measured against the same eight bands.
// A zero-duration trip is given 0.0001 hours so the division cannot fail.
//
// THE CORE TRIPLE IS CHOSEN BY MODE, and TNC rides on the drive-alone cores.
// The source says why: "4/30/2018 - using drive-alone skims for now, but this
// should be changed in future to reflect shared TNCs". Non-auto modes take
// zero on all three columns rather than a missing value.
//
// THE JOIN IS `FillViewFromMatrix`, which fills a table field from a matrix
// keyed on the table's own origin and destination columns. It is the only way
// to do this that is not a per-row lookup: 9.5 million rows times nine
// periods is not a GISDK loop.
// ---------------------------------------------------------------------------
Macro "CR Attach Skims To Trips" (Args)
    if GetFileInfo(Args.TripsWithSkims) <> null
        then DeleteFile(Args.TripsWithSkims)

    // `_trip.tsv` is TAB-delimited text, which the Table class will not open
    // directly -- it wants FFB, CSV, DBF, DBD/CDF or RTS. `Model Open Text
    // Table` is the house reader for it and is what DaySimOutputs uses on
    // this same file, twice.
    src = RunMacro("Model Open Text Table", "crtrip", Args.DaySimTrips, "	")
    n = src.GetRecordCount()
    if n = 0
        then Throw("CR Attach Skims To Trips: the trip file is empty: " +
                   Args.DaySimTrips)

    // Worked on a copy, and it has to be: a text-backed table refuses
    // AddFields with "cannot change values of protected column", which is the
    // same reason `Init Zonal Households` exports before it weights. The
    // export is also where the appended columns belong -- the trip file is
    // DaySim's output and the seam reads it.
    trips = src.Export({FileName: Args.TripsWithSkims})
    RunMacro("Model Close Text Table", "crtrip")

    RunMacro("CR Trip Period Shares", Args, trips)
    RunMacro("CR Trip Skim Sums", Args, trips)
    trips = null

    AppendToLogFile(0, "CR Attach Skims To Trips: " + String(n) +
                       " trips written to " + Args.TripsWithSkims +
                       " with timeau, distau and distcong appended")
    Return(1)
endMacro


Macro "CR Trip Period Shares" (Args, trips)
    seghr = {7, 8, 9, 10, 15, 16, 17, 18, 20}
    pers  = Args.periods

    flds = {{FieldName: "CR_dephr", Type: "Real"},
            {FieldName: "CR_arrhr", Type: "Real"},
            {FieldName: "CR_arr2",  Type: "Real"},
            {FieldName: "CR_durhr", Type: "Real"},
            {FieldName: "timeau",   Type: "Real", Decimals: 2},
            {FieldName: "distau",   Type: "Real", Decimals: 2},
            {FieldName: "distcong", Type: "Real", Decimals: 2}}
    for p in pers do
        flds = flds + {{FieldName: "CR_f_" + p, Type: "Real"}}
    end
    trips.AddFields({Fields: flds})

    trips.CR_dephr = trips.deptm / 60.0
    trips.CR_arrhr = trips.arrtm / 60.0

    // `durhr = arrhr - dephr`, then the source's two corrections in its own
    // order: a zero duration becomes 0.0001 and nudges the arrival with it,
    // and a negative duration is a trip that crossed midnight and gains 24.
    d0 = trips.CR_arrhr - trips.CR_dephr
    trips.CR_arrhr = if d0 = 0 then trips.CR_arrhr + 0.0001
                               else trips.CR_arrhr
    trips.CR_durhr = if d0 = 0 then 0.0001
                     else if d0 < 0 then d0 + 24
                     else d0

    // The midnight split tests the ORIGINAL arrival against departure, which
    // is what the source does -- the `durhr < 0` branch above adjusts the
    // duration and leaves `arrhr` alone.
    trips.CR_arr2  = if d0 < 0 then trips.CR_arrhr else 0
    trips.CR_arrhr = if d0 < 0 then 24             else trips.CR_arrhr

    // Eight explicit bands, and the ninth by subtraction.
    rem = 1.0
    for s = 1 to 8 do
        hrbeg = seghr[s]
        hrend = seghr[s + 1]
        a = trips.CR_arrhr
        b = trips.CR_dephr
        c = trips.CR_arr2
        part = (max(0, min(hrend, a) - max(hrbeg, b)) +
                max(0, min(hrend, c) - hrbeg)) / trips.CR_durhr
        trips.("CR_f_" + pers[s]) = part
    end

    sum8 = 0
    for s = 1 to 8 do
        sum8 = sum8 + trips.("CR_f_" + pers[s])
    end
    trips.("CR_f_" + pers[9]) = max(0, 1.0 - sum8)
    Return(1)
endMacro


Macro "CR Trip Skim Sums" (Args, trips)
    pers = Args.periods
    vw   = trips.GetView()

    // Mode codes are DaySim's. The core triple each auto mode reads is the
    // source's `matval(f, n, otaz, dtaz)` column group.
    //   3 drive alone and 9 TNC -> cores 1 2 3
    //   4 shared-2              -> cores 4 5 6
    //   5 shared-3              -> cores 7 8 9
    // 1 walk, 2 bike, 6 transit, 7 school bus and 8 other take the zero
    // branch and are never filled.
    classes = {{"mode = 3 or mode = 9", {"da_time", "da_dist", "da_cdist"}},
               {"mode = 4",             {"s2_time", "s2_dist", "s2_cdist"}},
               {"mode = 5",             {"s3_time", "s3_dist", "s3_cdist"}}}

    trips.AddFields({Fields: {{FieldName: "CR_t", Type: "Real"},
                              {FieldName: "CR_d", Type: "Real"},
                              {FieldName: "CR_c", Type: "Real"}}})
    trips.timeau   = 0
    trips.distau   = 0
    trips.distcong = 0

    for i = 1 to pers.length do
        per = pers[i]
        sfx = RunMacro("Model Period Suffix", per)
        m = CreateObject("Matrix", Args.("CompanionSkim" + sfx))

        for cl in classes do
            // FillViewFromMatrix raises notfound if any origin or destination
            // in the set is absent from the matrix index, so the selection
            // carries a zone guard as well as the mode test.
            // , not . The house pattern is
            // `lyr.SelectByQuery({SetName:, Filter:})` in Hwy Skim Impedance
            // Fields; an unrecognised option name does not raise here.
            n = trips.SelectByQuery({SetName: "cr_fill",
                                     Filter: "(" + cl[1] + ") and otaz >= 1 " +
                                             "and dtaz >= 1"})
            if n = 0 then continue

            trips.CR_t = 0
            trips.CR_d = 0
            trips.CR_c = 0
            FillViewFromMatrix(vw + "|cr_fill", vw + ".otaz", vw + ".dtaz",
                               {{vw + ".CR_t", m.(cl[2][1])},
                                {vw + ".CR_d", m.(cl[2][2])},
                                {vw + ".CR_c", m.(cl[2][3])}})

            f = trips.("CR_f_" + per)
            trips.timeau   = trips.timeau   + f * nz(trips.CR_t)
            trips.distau   = trips.distau   + f * nz(trips.CR_d)
            trips.distcong = trips.distcong + f * nz(trips.CR_c)
        end
        m = null
    end

    trips.DropFields({FieldNames: {"CR_t", "CR_d", "CR_c", "CR_dephr",
                                   "CR_arrhr", "CR_arr2", "CR_durhr"},
                      NotFoundError: false})
    for p in pers do
        trips.DropFields({FieldNames: {"CR_f_" + p}, NotFoundError: false})
    end
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// EXTERNAL TRIP ZONAL INDICATORS. Cube's second and fourth RUN PGM=MATRIX in
// `sacsim23_ixxi_cveh_taz.s`.
//
// Four external purposes -- work, personal business, shopping and social
// recreation -- are split across four periods by a production-attraction
// share and its transposed attraction-production share, then split into
// drive-alone and shared-ride by a mode share, with shared ride divided by a
// per-purpose vehicle occupancy. The result is vehicle trips, which are
// priced with the companion skim to give VHT, VMT and congested VMT.
//
// The four periods here are a3, md, p3 and ev, and they read the companion
// skims for h09, md5, h16 and ev2 -- the source's `mati[2..5]`. That is four
// of the nine, not all nine: this block is a coarser time-of-day than the
// trip join above.
//
// D-42 LIVES IN THIS MACRO. `x_sr_ev` is built by four assignments of which
// three drop the accumulator, so it keeps only the social-recreation term.
// It is written that way here, deliberately, with the discarded terms
// computed and thrown away exactly as Cube computes and throws them away.
//
// D-43 LIVES HERE TOO. The a3 and p3 shared-ride terms are priced on the mean
// of the shared-2 and shared-3 skims; md and ev are priced on drive alone.
// ---------------------------------------------------------------------------
Macro "CR IXXI Zonal" (Args)
    ext = CreateObject("Matrix", Args.TripsExternal)

    // period -> the companion skim it reads, from the source's mati order.
    sk = {{"a3", "H09"}, {"md", "Md5"}, {"p3", "H16"}, {"ev", "Ev2"}}

    // purpose -> {core, drive-alone share, shared-ride share, occupancy}
    pur = {{"xwk", 0.890, 0.110, 2.34},
           {"xpb", 0.540, 0.460, 2.55},
           {"xsh", 0.450, 0.550, 2.41},
           {"xsr", 0.290, 0.710, 2.85}}

    // period -> per-purpose {pa share, ap share}, in purpose order.
    tod = {{"a3", {{0.295, 0.018}, {0.088, 0.037},
                   {0.028, 0.027}, {0.060, 0.029}}},
           {"md", {{0.101, 0.098}, {0.264, 0.226},
                   {0.231, 0.217}, {0.173, 0.149}}},
           {"p3", {{0.035, 0.300}, {0.112, 0.165},
                   {0.181, 0.178}, {0.147, 0.117}}},
           {"ev", {{0.069, 0.084}, {0.036, 0.072},
                   {0.060, 0.078}, {0.120, 0.205}}}}

    RunMacro("CR IXXI Build", Args, ext, sk, pur, tod)
    ext = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The arithmetic, kept apart from the coefficient tables above so those read
// as data and this reads as the source's expression order.
// ---------------------------------------------------------------------------
Macro "CR IXXI Build" (Args, ext, sk, pur, tod)
    // Cube writes the attraction-to-production direction as `mi.1.xwk.t`.
    // There is no `.t` on a matrix currency here: the house pattern is one
    // transposed COPY built once, which is what `AD Directional Split` does
    // to this same matrix with these same four cores.
    tex = Args.DemandFolder + "\\_cr_ixxi_t.mtx"
    if GetFileInfo(tex) <> null then DeleteFile(tex)
    t_ext = ext.Transpose({OutputFile: tex,
                           Cores: {"xwk", "xpb", "xsh", "xsr"}})

    tmp = Args.DemandFolder + "\\_cr_ixxi.mtx"
    if GetFileInfo(tmp) <> null then DeleteFile(tmp)
    o = RunMacro("Model New Matrix", tmp,
                 RunMacro("Model Zone IDs", Args),
                 {"x_vt", "x_vht", "x_vmt", "x_cvmt",
                  "da_a3", "da_md", "da_p3", "da_ev",
                  "sr_a3", "sr_md", "sr_p3", "sr_ev"},
                 "cr ixxi")

    for t = 1 to tod.length do
        per = tod[t][1]
        shr = tod[t][2]

        // Drive alone accumulates across all four purposes, in every period.
        o.("da_" + per) := 0
        for k = 1 to pur.length do
            c  = pur[k][1]
            da = pur[k][2]
            pa = shr[k][1]
            ap = shr[k][2]
            o.("da_" + per) := o.("da_" + per) +
                               da * (ext.(c) * pa + t_ext.(c) * ap)
        end

        // D-42. Shared ride accumulates for a3, md and p3 and DOES NOT for
        // ev: three of that period's four lines drop the `+ x_sr_ev`, so the
        // work, personal-business and shopping terms are computed and then
        // overwritten. Reproduced by assigning rather than accumulating on
        // the evening period, which is what the source does.
        o.("sr_" + per) := 0
        for k = 1 to pur.length do
            c   = pur[k][1]
            srs = pur[k][3]
            occ = pur[k][4]
            pa  = shr[k][1]
            ap  = shr[k][2]
            if per = "ev"
                then o.("sr_" + per) := srs * (ext.(c) * pa +
                                               t_ext.(c) * ap) / occ
                else o.("sr_" + per) := o.("sr_" + per) +
                                        srs * (ext.(c) * pa +
                                               t_ext.(c) * ap) / occ
        end
    end

    // Vehicle trips: every period's drive alone and shared ride, summed.
    o.x_vt := o.da_a3 + o.da_md + o.da_p3 + o.da_ev +
              o.sr_a3 + o.sr_md + o.sr_p3 + o.sr_ev

    RunMacro("CR IXXI Price", Args, o, sk, "x_vht",  "time",  60.0)
    RunMacro("CR IXXI Price", Args, o, sk, "x_vmt",  "dist",  1.0)
    RunMacro("CR IXXI Price", Args, o, sk, "x_cvmt", "cdist", 1.0)

    RunMacro("CR IXXI Write", Args, o)
    o = null
    t_ext = null
    DeleteFile(tmp)
    DeleteFile(tex)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// D-43 IS HERE. Drive alone is priced on the drive-alone cores in every
// period. Shared ride is priced on the mean of shared-2 and shared-3 for a3
// and p3, and on DRIVE ALONE for md and ev. The split is the source's, it
// appears identically in all three of its expressions, and it is reproduced.
// ---------------------------------------------------------------------------
Macro "CR IXXI Price" (Args, o, sk, out, quantity, divisor)
    o.(out) := 0
    for s = 1 to sk.length do
        per = sk[s][1]
        m = CreateObject("Matrix", Args.("CompanionSkim" + sk[s][2]))

        o.(out) := o.(out) + o.("da_" + per) * m.("da_" + quantity)

        if per = "a3" or per = "p3"
            then o.(out) := o.(out) + o.("sr_" + per) *
                            (m.("s2_" + quantity) + m.("s3_" + quantity)) * 0.5
            else o.(out) := o.(out) + o.("sr_" + per) * m.("da_" + quantity)
        m = null
    end
    if divisor <> 1.0 then o.(out) := o.(out) / divisor
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The zonal table. Eight row and column sums off the matrix, and five zonal
// quantities off the parcel file, which Cube reaches through a `zdati` on a
// dbf its own first block builds from `?_raw_parcel.txt`.
//
// THAT FIRST BLOCK IS NOT CONVERTED AS A STEP. It exists only to get five
// parcel columns into a form `zdati` can read, and here the parcel file is
// aggregated to zone directly. Same five quantities, one fewer intermediate
// file, and U-04's reasoning applies since both ends are ours.
// ---------------------------------------------------------------------------
Macro "CR IXXI Write" (Args, o)
    zone_ids = RunMacro("Model Zone IDs", Args)

    cols = {{"ix_vt_i",   "x_vt",   "Row"},
            {"ix_vt_j",   "x_vt",   "Column"},
            {"ix_vht_i",  "x_vht",  "Row"},
            {"ix_vht_j",  "x_vht",  "Column"},
            {"ix_vmt_i",  "x_vmt",  "Row"},
            {"ix_vmt_j",  "x_vmt",  "Column"},
            {"ix_cvmt_i", "x_cvmt", "Row"},
            {"ix_cvmt_j", "x_cvmt", "Column"}}

    flds = {{FieldName: "i", Type: "Integer", Description: "Zone"}}
    for c in cols do
        flds = flds + {{FieldName: c[1], Type: "Real", Decimals: 4}}
    end
    for nm in {"hhs", "emptot", "food", "ret", "svc"} do
        flds = flds + {{FieldName: nm, Type: "Real", Decimals: 4}}
    end

    out = CreateObject("Table", {Fields: flds})
    out.AddRows({EmptyRows: zone_ids.length})
    out.i = zone_ids
    for c in cols do
        out.(c[1]) = o.GetVector({Core: c[2], Marginal: c[3] + " Sum"})
    end

    zsum = RunMacro("CR Parcel Zone Sums", Args, zone_ids)
    out.hhs    = zsum[1]
    out.emptot = zsum[2]
    out.food   = zsum[3]
    out.ret    = zsum[4]
    out.svc    = zsum[5]

    if GetFileInfo(Args.IXXITazTable) <> null
        then DeleteFile(Args.IXXITazTable)
    out.Export({FileName: Args.IXXITazTable})
    out = null

    AppendToLogFile(0, "CR IXXI Zonal: " + String(zone_ids.length) +
                       " zones written to " + Args.IXXITazTable +
                       ". Carries D-42 in its ix_* columns.")
    Return(1)
endMacro


Macro "CR Parcel Zone Sums" (Args, zone_ids)
    p = RunMacro("Model Open Text Table", "cr_parcel", Args.RawParcels, ",")
    w = Args.OutputFolder + "\\_cr_parcelsum.bin"
    t = p.Export({FileName: w,
                  FieldNames: {"taz_p", "hh_p", "emptot_p", "empfoo_p",
                               "empret_p", "empsvc_p"}})
    RunMacro("Model Close Text Table", "cr_parcel")

    agg = t.Aggregate({GroupBy: "taz_p",
                       FieldStats: {hh_p: "sum", emptot_p: "sum",
                                    empfoo_p: "sum", empret_p: "sum",
                                    empsvc_p: "sum"}})
    v = RunMacro("Model Frame By Zone", zone_ids, agg.taz_p,
                 {agg.sum_hh_p, agg.sum_emptot_p, agg.sum_empfoo_p,
                  agg.sum_empret_p, agg.sum_empsvc_p})
    t = null
    agg = null
    DeleteFile(w)
    Return(v)
endMacro


// ---------------------------------------------------------------------------
// COMMERCIAL VEHICLE ZONAL INDICATORS. Cube's third RUN PGM=MATRIX.
//
// Two- and three-axle commercial vehicle trips are spread over the same four
// periods by a per-axle time-of-day share and priced on the DRIVE-ALONE cores
// of the same four companion skims. There is no shared-ride question here, so
// D-43 does not arise.
//
// The shares do not sum to one in either class: two-axle totals 0.975 and
// three-axle 0.974. Four periods out of nine do not cover a day, so a sum
// below one is expected rather than wrong.
// ---------------------------------------------------------------------------
Macro "CR CVeh Zonal" (Args)
    cv = CreateObject("Matrix", Args.TripsCV)
    zone_ids = RunMacro("Model Zone IDs", Args)

    sk = {{"H09", 0.224, 0.287}, {"Md5", 0.407, 0.319},
          {"H16", 0.136, 0.089}, {"Ev2", 0.208, 0.279}}

    tmp = Args.DemandFolder + "\\_cr_cv.mtx"
    if GetFileInfo(tmp) <> null then DeleteFile(tmp)
    o = RunMacro("Model New Matrix", tmp, zone_ids,
                 {"c2_vht", "c3_vht", "c2_vmt", "c3_vmt",
                  "c2_cvmt", "c3_cvmt"},
                 "cr cveh")

    for s = 1 to sk.length do
        m  = CreateObject("Matrix", Args.("CompanionSkim" + sk[s][1]))
        f2 = sk[s][2]
        f3 = sk[s][3]
        o.c2_vht  := o.c2_vht  + cv.CV2X * f2 * m.da_time / 60.0
        o.c3_vht  := o.c3_vht  + cv.CV3X * f3 * m.da_time / 60.0
        o.c2_vmt  := o.c2_vmt  + cv.CV2X * f2 * m.da_dist
        o.c3_vmt  := o.c3_vmt  + cv.CV3X * f3 * m.da_dist
        o.c2_cvmt := o.c2_cvmt + cv.CV2X * f2 * m.da_cdist
        o.c3_cvmt := o.c3_cvmt + cv.CV3X * f3 * m.da_cdist
        m = null
    end

    flds = {{FieldName: "i", Type: "Integer", Description: "Zone"}}
    for nm in {"c2_vt_i", "c3_vt_i", "c2_vht_i", "c3_vht_i", "c2_vmt_i",
               "c3_vmt_i", "c2_cvmt_i", "c3_cvmt_i"} do
        flds = flds + {{FieldName: nm, Type: "Real", Decimals: 4}}
    end
    out = CreateObject("Table", {Fields: flds})
    out.AddRows({EmptyRows: zone_ids.length})
    out.i = zone_ids

    out.c2_vt_i   = cv.GetVector({Core: "CV2X",   Marginal: "Row Sum"})
    out.c3_vt_i   = cv.GetVector({Core: "CV3X",   Marginal: "Row Sum"})
    out.c2_vht_i  = o.GetVector({Core: "c2_vht",  Marginal: "Row Sum"})
    out.c3_vht_i  = o.GetVector({Core: "c3_vht",  Marginal: "Row Sum"})
    out.c2_vmt_i  = o.GetVector({Core: "c2_vmt",  Marginal: "Row Sum"})
    out.c3_vmt_i  = o.GetVector({Core: "c3_vmt",  Marginal: "Row Sum"})
    out.c2_cvmt_i = o.GetVector({Core: "c2_cvmt", Marginal: "Row Sum"})
    out.c3_cvmt_i = o.GetVector({Core: "c3_cvmt", Marginal: "Row Sum"})

    if GetFileInfo(Args.CVehTazTable) <> null
        then DeleteFile(Args.CVehTazTable)
    out.Export({FileName: Args.CVehTazTable})
    out = null
    o = null
    cv = null
    DeleteFile(tmp)

    AppendToLogFile(0, "CR CVeh Zonal: " + String(zone_ids.length) +
                       " zones written to " + Args.CVehTazTable)
    Return(1)
endMacro
