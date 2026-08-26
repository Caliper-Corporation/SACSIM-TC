// ===========================================================================
// TransitDemand.rsc -- SACSIM23, Cube steps 57 through 60
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 4232-4536.
// Block map: converted_model\analysis\BLOCK_MAP.md, "TransitDemand.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "TransitDemand.rsc".
//
// THE SIX BLOCKS, in the order the flowchart node runs them
// ---------------------------------------------------------
//   4232-4306  DaySim trips into a table          "TD Trip Table"
//   4309-4313  token network run for _zones       folded away, U-06's case
//   4319-4408  transit trips by time period       "TD Trips By Period"
//   4413-4506  airport transit trips by period    "TD Airport By Period"
//   4510-4514  token network run for _zones       folded away
//   4526-4536  the four-core period matrices      "TD Combine"
//
// This is the FIRST step after the feedback loop closes. It reads the last
// iteration's `_trip.tsv` and the last iteration's transit skims, and it
// produces the five demand matrices `TransitAssignment` loads.
//
// WHY THE DEMAND SIDE IS ITS OWN FILE
// ------------------------------------
// The split from `TransitAssignment.rsc` is deliberate and is recorded in
// BLOCK_MAP: everything here is ordinary table and matrix work, while the
// assignment is a `PGM=PUBLIC TRANSPORT` run with its own system, factor and
// fare files. Keeping them apart means the risky part is isolated.
//
// THE FOUR DEMAND CORES ARE THE FOUR PATH CLASSES, AND THE MAPPING IS FIXED
// -------------------------------------------------------------------------
// Cube's step 60 writes `mo=1-4, name=allpath,loc,lrt,prem` and its step 63
// hands them to `tripsij[4]`, `tripsij[1]`, `tripsij[2]` and `tripsij[3]`
// respectively -- which is to say to `PTfactor.txt`, `PTfactor.onlyloc.txt`,
// `PTfactor.mustlrt.txt` and `PTfactor.mustcom.txt`. So a DaySim `pathtype`
// selects which of the four Cube factor files, and therefore which of the
// four TransCAD pathfinder user classes, will carry the trip:
//
//     pathtype 1  ->  allpath  ->  the general class      (`walk`)
//     pathtype 3  ->  loc      ->  local only             (`onlyloc`)
//     pathtype 4  ->  lrt      ->  must use rail          (`mustlrt`)
//     pathtype 5  ->  prem     ->  must use commuter      (`mustcom`)
//
// `Model Transit Class` already holds that order, because it is Cube's own
// `FACTORI[1..4]` order, and `TD Path Class Cores` below is keyed to it.
//
// PATHTYPE 2 IS NEVER READ. Cube's step 60 addresses `mi.1.1`, `mi.1.3`,
// `mi.1.4` and `mi.1.5` and never `mi.1.2`, so a transit trip carrying
// pathtype 2 is silently dropped. None exists on the delivered 2020 run --
// the transit trips carry pathtype 3, 4, 5 and 0 and nothing else -- so this
// is INERT rather than a live defect. I-30.
//
// DEFECTS REPRODUCED DELIBERATELY
// --------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-23  Step 58's `pathtype` remap is DEAD CODE, so the 21 trips DaySim
//         wrote with pathtype 0 are dropped rather than promoted to
//         `allpath`. See "The remap that does not reach the file" below.
//   I-30  Pathtype 2 is never read, above.
//   I-31  `transittrips.<per>.dbf` declares an `id` column that nothing
//         assigns and that the trip file does not carry, so every row is
//         written EMPTY. Reproduced by adding the field and never writing it,
//         the same way D-12's `votclass` is reproduced in DaySimOutputs.
//
// THE REMAP THAT DOES NOT REACH THE FILE (D-23)
// ----------------------------------------------
// Cube step 58, lines 4341-4345:
//
//     pathtype = ri.pathtype
//     if (ri.pathtype=0)
//         pathtype=1
//     endif
//
// with `pathtype` also a declared `RECO` field on all six outputs. Bentley's
// `RECOFIELDS` rule is that the `RO.` prefix may be dropped only when the
// name has NO matching `RECI` variable and `RO.name` appears nowhere in the
// script. This block reads `RI.pathtype`, so the input file HAS a field of
// that name, the first condition fails, and the bare `pathtype` is an
// ordinary local. `RO.pathtype` meanwhile already holds the input value,
// copied in when the record was read.
//
// So the override never reaches the file. Step 60 then reads the column as
// the matrix number M, a pathtype-0 row asks for matrix 0, and the trip is
// dropped. 21 trips on the delivered 2020 run. Reproduced: this file passes
// `pathtype` through unchanged and drops what falls outside 1..5.
//
// THE PERIOD BINNING, AND THE TWO OVERRIDES THAT ARE EASY TO MISS
// ----------------------------------------------------------------
// The period comes from the ARRIVAL time on an outbound half tour and the
// DEPARTURE time on the return, which is Cube's `if (ri.half=1) useTM=arrhr
// else useTM=dephr`. The bins are 5-9, 9-15, 15-18, 18-20, and 20-24 plus
// 0-5 folded together, which is BLOCK_MAP's resolved question 2 and
// contradicts section 3.6.1 of the model documentation (D-03).
//
// Then two undocumented overrides force drive-access work trips into the
// peaks regardless of the clock:
//
//     half=1 and useTM < 15  and pathtype=5 and dpurp=1  ->  am4
//     half=2 and useTM >= 15 and useTM <= 24 and pathtype=5 and opurp=1 -> pm3
//
// Both are transcribed exactly, including the `<= 24` upper bound, which
// cannot bind because `useTM` is a clock hour under 24 by construction.
//
// THE AIRPORT PRORATION READS THE SKIM TO DECIDE WHICH PERIODS EXIST
// -------------------------------------------------------------------
// Step 59 spreads one daily airport transit matrix across the five periods
// in proportion to the auto time-of-day factors -- but only across the
// periods that HAVE transit service for that origin-destination pair, which
// it tests as `mi.p.1 = 0.01-300` on that period's transit skim. That is an
// inclusive-range membership test on the IN-VEHICLE TIME core, and it is the
// reason this step depends on `TransitSkimming` having run.
//
// Cube's `mi.p.1` is the first core of `skim.tran.<per>.mat`, which is
// `mw01 = timea(0,tmodes)`, the in-vehicle time. Our skim writes the same
// eleven quantities under Cube's own names but in the ENGINE's core order,
// so core 1 is the generalized cost and not the in-vehicle time. This file
// therefore addresses the core BY NAME, `ivtt<per>`, which is the value Cube
// reads. Reading it by position would test the wrong quantity and the 300
// bound would exclude almost nothing.
//
// Five inclusive-range tests the R0.3 sweep missed
// (`analysis\INCLUSIVE_RANGES.md` said 25 and the count is 30); the sweep is
// corrected in that file.
//
// PERFORMANCE
// ------------
// `_trip.tsv` is 9.47 million rows and 1.36 GB, and `TD Trip Table`
// reproduces Cube's `?_trip.dbf` in full: 27 columns, every row. That is the
// only heavy pass here. The transit subset is about 100,000 rows, so
// everything after the first `SelectByQuery` is small.
//
// LEGACY CALLS IN THIS FILE
//   CreateDirectory   the only way to make a folder from GISDK
// The delimited-text open is NOT here: `Model Open Text Table` owns the one
// `OpenTable` for the whole model (U-13).
// ===========================================================================

Macro "TransitDemand" (Args, Result)
    RunMacro("TD Require Inputs", Args)
    RunMacro("TD Trip Table", Args)
    RunMacro("TD Trips By Period", Args)
    RunMacro("TD Airport By Period", Args)
    RunMacro("TD Combine", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything this step reads that it does not produce, checked before the
// nine-million-row pass rather than after it.
//
// The five transit skims are named individually because a missing one does
// not fail the airport proration -- it would silently remove that period from
// every pair's availability set and reweight the other four.
// ---------------------------------------------------------------------------
Macro "TD Require Inputs" (Args)
    need = {{"the DaySim trip file", Args.DaySimTrips},
            {"the time-of-day factor file", Args.TODFactors},
            {"the airport transit trip matrix", Args.TransitTripsAirport}}
    for tper in Args.transitPeriods do
        suffix = RunMacro("Model Period Suffix", tper)
        need = need + {{"the " + tper + " transit skim",
                        Args.("TranSkim" + suffix + "All")}}
    end

    for item in need do
        if item[2] = null or GetFileInfo(item[2]) = null
            then Throw("TransitDemand: " + item[1] + " is missing: " +
                       (if item[2] = null then "(the Args entry is null)"
                                          else item[2]) +
                       ". This step runs AFTER the feedback loop, so both " +
                       "DaySim and Transit Skimming must have completed on " +
                       "the last iteration.")
    end

    if GetDirectoryInfo(Args.DemandFolder, "All") = null
        then CreateDirectory(Args.DemandFolder)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The four path classes, as {pathtype, core name, Args suffix} rows in Cube's
// `mo=1-4` order.
//
// Read as a table rather than written out at three call sites, because the
// pathtype-to-core mapping is the one thing in this file that a future deck
// could change and that nothing downstream would flag: a wrong row here sends
// a trip to a pathfinder class that restricts a different mode, and the
// assignment still succeeds.
// ---------------------------------------------------------------------------
Macro "TD Path Class Cores"
    Return({{1, "allpath", "All"},
            {3, "loc",     "OnlyLoc"},
            {4, "lrt",     "MustRail"},
            {5, "prem",    "MustComm"}})
endMacro


// ---------------------------------------------------------------------------
// Cube step 57, lines 4232-4306: `_trip.tsv` into `?_trip.dbf`.
//
// Twenty-seven columns, all of them assigned with the `RO.` prefix, so this
// block has none of the bare-name ambiguity D-23 describes. `id` is the one
// column of the TSV the RECO does NOT declare, and it is left out here too.
//
// Cube re-reads the text file rather than reusing step 26's `alltrips.dbf`,
// and so does this: `alltrips` carries ten columns and this step needs
// `half`, `opurp`, `dpurp` and the unrounded `trexpfac` among others.
// ---------------------------------------------------------------------------
Macro "TD Trip Table" (Args)
    // Cube's `fields=` list, in Cube's order.
    cols = {"tour_id", "hhno", "pno", "day", "tour", "half", "tseg", "tsvid",
            "opurp", "dpurp", "oadtyp", "dadtyp", "opcl", "otaz", "dpcl",
            "dtaz", "mode", "pathtype", "dorp", "deptm", "arrtm", "endacttm",
            "travtime", "travcost", "travdist", "vot", "trexpfac"}

    trips = RunMacro("Model Open Text Table", "tdtrip", Args.DaySimTrips, "\t")
    have = trips.GetFieldNames()
    for f in cols do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("TD Trip Table: the trip file has no '" + f +
                       "' column. It carries " + String(have.length) +
                       " columns, the first being '" + have[1] + "'.")
    end

    // Delete before exporting. An `Export` over a `.bin` the session still
    // holds open silently does NOT replace it, and the handle it returns
    // proves nothing; the delete fails loudly instead.
    if GetFileInfo(Args.TripTable) <> null then DeleteFile(Args.TripTable)
    out = trips.Export({FileName: Args.TripTable, FieldNames: cols})
    trips = null

    n = out.GetRecordCount()
    got = out.GetFieldNames().length
    out = null

    if n = 0
        then Throw("TD Trip Table: " + Args.TripTable + " exported zero " +
                   "rows from " + Args.DaySimTrips + ".")
    if got <> cols.length
        then Throw("TD Trip Table: " + Args.TripTable + " landed with " +
                   String(got) + " columns where Cube's RECO declares " +
                   String(cols.length) + ".")

    AppendToLogFile(0, "TransitDemand trip table: " + String(n) + " rows, " +
                   String(got) + " columns")
    RunMacro("Model Close Text Table", "tdtrip")   // D-39
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 58, lines 4319-4408: the transit trips binned into the five
// periods.
//
// Cube writes six files off one pass -- one per period plus the combined one
// -- and writes a period record only where that period's value is positive.
// A trip lands in exactly one period, so the five period files partition the
// transit trips and the sixth holds all of them with the period as a number.
//
// `ro.all` is the PERIOD INDEX, not a trip count, despite sitting in the same
// column position as the five trip values. Nothing reads
// `transittrips.all.dbf`; it is written because Cube writes it.
// ---------------------------------------------------------------------------
Macro "TD Trips By Period" (Args)
    tpers = Args.transitPeriods

    all = CreateObject("Table", {FileName: Args.TripTable})
    n = all.SelectByQuery({SetName: "transit",
                           Filter: "mode = 6 and trexpfac > 0"})
    if n = 0
        then Throw("TD Trips By Period: no transit trips in " +
                   Args.TripTable + ". DaySim mode 6 is transit; either it " +
                   "produced none, or SelectByQuery did not scope the " +
                   "export.")

    work = Args.DemandFolder + "\\_work_transittrips.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    w = all.Export({FileName: work,
                    FieldNames: {"tour_id", "otaz", "dtaz", "pathtype",
                                 "half", "deptm", "arrtm", "opurp", "dpurp",
                                 "trexpfac"}})
    all.ChangeSet()
    all = null

    // ONE AddFields call. A second one on a populated table can null what the
    // first wrote.
    fields = {{FieldName: "id", Type: "Integer",
               Description: "Cube declares this column on all five period " +
                            "files and assigns it nowhere, and the trip " +
                            "table has no such field, so every row is " +
                            "EMPTY. I-31, reproduced"},
              {FieldName: "all", Type: "Integer",
               Description: "The PERIOD INDEX 1-5, not a trip count. Cube's " +
                            "`ro.all`"},
              {FieldName: "CORE", Type: "String", Width: 10,
               Description: "The demand core this row's pathtype selects. " +
                            "U-08's device, applied to the transit tables"}}
    for tper in tpers do
        fields = fields + {{FieldName: tper, Type: "Real", Decimals: 2,
                            Description: "Transit person trips in " + tper}}
    end
    w.AddFields({Fields: fields})

    v_half = nz(w.half)
    v_pt = nz(w.pathtype)
    v_op = nz(w.opurp)
    v_dp = nz(w.dpurp)
    v_tr = nz(w.trexpfac)

    // Arrival hour on the outbound half tour, departure hour on the return.
    v_use = if v_half = 1 then nz(w.arrtm) / 60 else nz(w.deptm) / 60

    // Cube's bins, in Cube's own order. The last two branches both give
    // period 5: `>= 20` and `>= 0 and < 5` are the two ends of ni9's night.
    v_all = if v_use >= 5 and v_use < 9 then 1
            else if v_use >= 9 and v_use < 15 then 2
            else if v_use >= 15 and v_use < 18 then 3
            else if v_use >= 18 and v_use < 20 then 4
            else if v_use >= 20 then 5
            else if v_use >= 0 and v_use < 5 then 5
            else 0

    // The two undocumented overrides. They run AFTER the bins and each other,
    // in Cube's order, and they are the only place `opurp` and `dpurp` are
    // read. `<= 24` is Cube's own upper bound and cannot bind.
    v_all = if v_half = 1 and v_use < 15 and v_pt = 5 and v_dp = 1
            then 1 else v_all
    v_all = if v_half = 2 and v_use >= 15 and v_use <= 24 and v_pt = 5 and
               v_op = 1
            then 3 else v_all

    w.all = v_all
    for p = 1 to tpers.length do
        w.(tpers[p]) = if v_all = p then v_tr else 0
    end

    // The core name per path class, as four scoped scalar writes. A row whose
    // pathtype is not one of the four is left with CORE unset, which is what
    // drops it in `TD Combine`: D-23's pathtype 0 and I-30's pathtype 2.
    classes = RunMacro("TD Path Class Cores")
    n_classed = 0
    for c in classes do
        nc = w.SelectByQuery({SetName: "cls",
                              Filter: "pathtype = " + String(c[1])})
        if nc > 0 then do
            w.CORE = c[2]
            n_classed = n_classed + nc
        end
    end
    w.ChangeSet()

    // Cube's `if (ro.<per> > 0) write reco=<p>`.
    counts = null
    for p = 1 to tpers.length do
        tper = tpers[p]
        target = Args.("TransitTrips" + RunMacro("Model Period Suffix", tper) +
                       "Tab")
        if target = null
            then Throw("TD Trips By Period: Args.TransitTrips" +
                       RunMacro("Model Period Suffix", tper) +
                       "Tab is not declared.")
        if GetFileInfo(target) <> null then DeleteFile(target)

        np = w.SelectByQuery({SetName: "pos", Filter: tper + " > 0"})
        counts = counts + {np}
        if np = 0 then do
            AppendToLogFile(0, "TD Trips By Period: no transit trips in " +
                           tper)
            continue
        end
        w.Export({FileName: target,
                  FieldNames: {"id", "otaz", "dtaz", "pathtype", tper,
                               "CORE"}})
    end
    w.ChangeSet()

    // Cube's `write reco=6`, unconditional within the transit filter.
    if GetFileInfo(Args.TransitTripsAll) <> null
        then DeleteFile(Args.TransitTripsAll)
    w.Export({FileName: Args.TransitTripsAll,
              FieldNames: {"tour_id", "otaz", "dtaz", "pathtype", "all"}})

    // Every transit trip falls in exactly one period, so the five counts must
    // sum to the row count. They do not if a `useTM` fell outside every bin,
    // which Cube would also write nowhere.
    total = 0
    line = "TransitDemand trips by period:"
    for p = 1 to tpers.length do
        total = total + counts[p]
        line = line + " " + tpers[p] + " " + String(counts[p])
    end
    line = line + ", of " + String(n) + " transit trips, " +
           String(n_classed) + " in a path class"
    if total <> n then line = line + "   *** " + String(n - total) +
                                     " BINNED NOWHERE ***"
    if n_classed <> n then line = line + "   *** " + String(n - n_classed) +
                                         " DROPPED, D-23 / I-30 ***"
    AppendToLogFile(0, line)

    w = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 59, lines 4413-4506: one daily airport transit matrix spread
// across the five periods.
//
// The daily matrix is directional already -- `mw[1]` is the production-to-
// attraction direction and `mw[2]` its transpose -- and each direction is
// spread by its OWN factor set, `ap_pa` and `ap_ap`. The two are then summed
// into one period core, so the output is a plain origin-destination matrix.
//
// THE PRORATION IS RENORMALIZED ONTO THE AVAILABLE PERIODS. Reading Cube's
// arithmetic in one line, for the production-to-attraction direction:
//
//     out[p] = pa[p] * trips_pa * patot / (patotav * grtot)
//
// where `patot` is the day's total pa factor, `grtot` is pa plus ap, and
// `patotav` is the sum of `pa[p]` over the periods this pair has transit
// service in. So a pair served in only two periods gets the whole day's
// trips in those two, and the `patot / grtot` term splits the daily total
// between the two directions in proportion to their day-total factors.
//
// The nine highway periods fold into five as 1-3, 4, 5-7, 8, 9, which is the
// AUTO time-of-day division and not the transit one: `a1`, `a2` and `a3` are
// the 7, 8 and 9 o'clock hours where `am4` spans 5 to 9. Reproduced as coded.
// ---------------------------------------------------------------------------
Macro "TD Airport By Period" (Args)
    tpers = Args.transitPeriods
    zone_ids = RunMacro("Model Zone IDs", Args)
    tod = RunMacro("Model Read TOD Factors", Args, Args.periods.length)

    // Cube lines 4431-4445. The highway periods each transit period takes.
    fold = {{1, 2, 3}, {4}, {5, 6, 7}, {8}, {9}}

    pa = null
    ap = null
    patot = 0
    aptot = 0
    for p = 1 to tpers.length do
        s_pa = 0
        s_ap = 0
        for k in fold[p] do
            s_pa = s_pa + nz(tod.ap_pa[k])
            s_ap = s_ap + nz(tod.ap_ap[k])
        end
        pa = pa + {s_pa}
        ap = ap + {s_ap}
        patot = patot + s_pa
        aptot = aptot + s_ap
    end
    grtot = patot + aptot

    if grtot <= 0
        then Throw("TD Airport By Period: the ap_pa and ap_ap columns of " +
                   Args.TODFactors + " sum to zero, so every proration " +
                   "would divide by zero.")

    scratch = Args.DemandFolder + "\\_work_aptran"
    for s in {"_t.mtx", "_w.mtx"} do
        if GetFileInfo(scratch + s) <> null then DeleteFile(scratch + s)
    end

    air = CreateObject("Matrix", Args.TransitTripsAirport)
    t_air = air.Transpose({OutputFile: scratch + "_t.mtx", Cores: {"Trips"}})

    wk = RunMacro("Model New Matrix", scratch + "_w.mtx", zone_ids,
                  {"PA", "AP", "TOT", "PATOTAV", "APTOTAV", "PAFAC", "APFAC"},
                  "Airport transit proration working")
    wk.PA := air.Trips
    wk.AP := t_air.Trips
    wk.TOT := wk.PA + wk.AP
    air = null
    t_air = null

    // Which periods serve this pair. `0.01-300` is Cube's inclusive-range
    // membership test on the in-vehicle time, addressed BY NAME because our
    // core order is the engine's and Cube's `mi.p.1` is the in-vehicle time.
    // A null fails both comparisons, which is the unserved answer.
    for p = 1 to tpers.length do
        tper = tpers[p]
        suffix = RunMacro("Model Period Suffix", tper)
        sk = CreateObject("Matrix", Args.("TranSkim" + suffix + "All"))
        core = "ivtt" + tper
        if ArrayPosition(sk.GetCoreNames(), {core}, ) = 0
            then Throw("TD Airport By Period: " +
                       Args.("TranSkim" + suffix + "All") + " has no '" +
                       core + "' core. TransitSkimming names the eleven " +
                       "cores Cube's way; if that changed, change this too.")
        wk.PATOTAV := wk.PATOTAV +
                      (if sk.(core) >= 0.01 and sk.(core) <= 300
                       then pa[p] else 0)
        wk.APTOTAV := wk.APTOTAV +
                      (if sk.(core) >= 0.01 and sk.(core) <= 300
                       then ap[p] else 0)
        sk = null
    end

    wk.PAFAC := if wk.TOT > 0 and wk.PATOTAV > 0
                then wk.PA * patot / (wk.PATOTAV * grtot) else 0
    wk.APFAC := if wk.TOT > 0 and wk.APTOTAV > 0
                then wk.AP * aptot / (wk.APTOTAV * grtot) else 0

    if GetFileInfo(Args.TransitTripsAirportOD) <> null
        then DeleteFile(Args.TransitTripsAirportOD)
    out = RunMacro("Model New Matrix", Args.TransitTripsAirportOD, zone_ids,
                   tpers, "Airport transit trips by period")
    for p = 1 to tpers.length do
        out.(tpers[p]) := pa[p] * wk.PAFAC + ap[p] * wk.APFAC
    end

    // The proration conserves trips only on pairs that ARE served in some
    // period. A pair with airport transit demand and no transit service in
    // any of the five loses its trips entirely, in Cube as here, so the two
    // totals are reported side by side rather than checked for equality.
    daily = RunMacro("TD Core Total", wk, "TOT")
    spread = 0
    for tper in tpers do
        spread = spread + RunMacro("TD Core Total", out, tper)
    end
    out = null
    wk = null
    for s in {"_t.mtx", "_w.mtx"} do
        if GetFileInfo(scratch + s) <> null then DeleteFile(scratch + s)
    end

    AppendToLogFile(0, "TransitDemand airport transit: daily both " +
                   "directions " + String(daily) + ", spread across the " +
                   "five periods " + String(spread))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 60, lines 4526-4536: the four-core demand matrix per period.
//
// Cube reads the period table as a matrix with `pattern=ijm:v`, in which
// `pathtype` supplies M, the matrix number. TransCAD's `UpdateFromTable`
// addresses a core by NAME and takes the name from a string column, which is
// the `CORE` column `TD Trips By Period` writes. U-08's device.
//
// The read ADDS, for the same reason step 28's does (S-19): the table holds
// one row per trip, so thousands of rows land on the same cell, and a
// replace would reduce the region's transit demand to one trip per
// origin-destination-pathtype cell.
//
// The airport trips join the GENERAL class only. Cube's `mw[01] = mi.1.1 +
// mi.2.@per@` adds them to `allpath` and to nothing else, so an airport
// transit trip is free to use any mode -- which is right, since the airport
// model never assigned it a path type.
// ---------------------------------------------------------------------------
Macro "TD Combine" (Args)
    tpers = Args.transitPeriods
    zone_ids = RunMacro("Model Zone IDs", Args)
    classes = RunMacro("TD Path Class Cores")

    cores = null
    for c in classes do
        cores = cores + {c[2]}
    end

    apod = CreateObject("Matrix", Args.TransitTripsAirportOD)

    for p = 1 to tpers.length do
        tper = tpers[p]
        suffix = RunMacro("Model Period Suffix", tper)
        src = Args.("TransitTrips" + suffix + "Tab")
        dst = Args.("TransitTrips" + suffix)
        if dst = null
            then Throw("TD Combine: Args.TransitTrips" + suffix +
                       " is not declared.")

        if GetFileInfo(dst) <> null then DeleteFile(dst)
        // Row major: this feeds Network.PublicTransportAssignment, and a
        // column-major demand matrix fails there.
        m = RunMacro("Model New Matrix", dst, zone_ids, cores,
                     "Transit trips " + tper)

        if GetFileInfo(src) <> null then do
            tbl = CreateObject("Table", {FileName: src})
            m.UpdateFromTable({Table: tbl,
                               RowIDField: "otaz",
                               ColumnIDField: "dtaz",
                               CoreNameField: "CORE",
                               ValueField: tper,
                               Method: "Add",
                               MissingIsZero: "true"})
            tbl = null
        end
        else AppendToLogFile(0, "TD Combine: no trip table for " + tper)

        m.allpath := m.allpath + apod.(tper)

        line = "TransitDemand " + tper + " demand:"
        for c in cores do
            line = line + " " + c + " " +
                   String(RunMacro("TD Core Total", m, c))
        end
        m = null
        AppendToLogFile(0, line)
    end

    apod = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One core's grand total, through its row marginal. Rounded to two decimals
// so a log line stays readable.
// ---------------------------------------------------------------------------
Macro "TD Core Total" (m, core)
    a = v2a(m.GetVector({Core: core, Marginal: "Row Sum"}))
    t = 0
    for x in a do
        t = t + nz(x)
    end
    Return(Round(t, 2))
endMacro
