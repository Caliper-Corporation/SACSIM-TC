// ===========================================================================
// DaySimOutputs.rsc -- SACSIM23, Cube steps 24 through 29
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 1846-2335.
// Block map: converted_model\analysis\BLOCK_MAP.md, "DaySimOutputs.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "DaySimOutputs.rsc".
//
// THE SIX BLOCKS, in the order the flowchart node runs them
// ---------------------------------------------------------
//   step 24  Workers and students by zone   "DSO Workers And Students"
//   step 25  token network run for _zones   folded away, see below
//   step 26  DaySim trips into a table      "DSO All Trips"
//   step 27  Auto trips by time period      "DSO Auto Trips By Period"
//   step 28  Auto trips into matrices       "DSO Auto Trip Matrices"
//   step 29  Park-and-ride trips            "DSO Park And Ride Trips"
//
// This is the read-back half of the DaySim seam. `DaySim.rsc` launches the
// engine; this file turns its two text outputs, `_person.tsv` and
// `_trip.tsv`, into the tables and matrices the rest of the model assigns.
//
// STEP 25 IS A TOKEN RUN AND CONVERTS TO NOTHING
// -----------------------------------------------
// Cube lines 1896-1900 are a `run pgm=network` whose whole body is
// `log var=_zones`, with the comment "token run to get number of zones". It
// exists because Cube's catalog variable `@network._zones@` is only set by
// a NETWORK block, and steps 26, 28 and 29 all reference it. Initialization
// already establishes the same count (`Args.ZoneCount`, Cube step 5), and
// the zone ids themselves come off the working network's centroid nodes, so
// nothing here needs the block. Recorded in UPGRADES.md as U-06.
//
// THE TWO LEGACY CALLS, AND WHY THEY ARE HERE
// --------------------------------------------
// `tier_check.py` reports `contains_legacy` on this file, deliberately, and
// both calls are the same ones `Initialization.rsc` names in its own header:
//
//   `OpenTable` is the only way to open a delimited text file. `_person.tsv`
//   and `_trip.tsv` are TAB delimited (`OutputTripDelimiter=9` in the
//   delivered `config.sacsim.trips.properties`), which `OpenTable` reads as
//   table type "CSV" with a tab `Delimiter`. The view goes straight into the
//   Table class and the legacy surface stops there.
//
//   `OpenFile` is the only way to write a plain text file. Three of this
//   file's outputs are ones Cube writes with `print file=`, read by nobody,
//   and kept because a modeller reads them: `persontripslog.txt`,
//   `vehtripslog.txt` and `pnr_tot_load.txt`.
//
// A NEW legacy call that is not one of those two is a defect.
//
// WHAT READS WHAT, WHICH IS NOT WHAT THE FILE NAMES SUGGEST
// ----------------------------------------------------------
// Of this file's seven outputs, exactly two are read by anything:
//
//   alltrips             -> step 27, in this file
//   autotrips.<per>.mat  -> step 47, HighwayAssignment.rsc (`mi.1.1` to
//                           `mi.1.9`, positionally)
//
// `pnrtrips.dbf`, `pnr_tot_load.txt`, the workers-and-students table,
// `persontripslog.txt` and `vehtripslog.txt` are written and never read, in
// this deck or in either auxiliary script. That is why the defects below
// that live only in those files carry priority 3: they are real, they are
// reproduced, and no number downstream moves because of them.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-10  The VOT class boundary is 7.23 where the class it admits into is
//         worth 7.25. Deck line 1942 against lines 62-64. Carried as
//         Args.VOTClassBreak1, defaulting to 7.23.
//   D-11  Step 29 shifts `deptm` and `arrtm` by three hours to a "3am start"
//         convention the data does not use. Measured on the delivered
//         `_trip.tsv`: both columns run 0 to 1439, minutes since MIDNIGHT,
//         which is what step 26's own comment says. Reproduced.
//   D-12  `pnrtrips.dbf` declares a `votclass` column and never assigns it,
//         so every row is written EMPTY. The assignment is commented out at
//         deck lines 2269-2273.
//   D-13  Step 29's `loadindex` and `loadstart` carry across INPUT RECORDS,
//         so a depart-park-and-ride leg is paired with whatever drive-to leg
//         was seen last rather than with its own. The deck's own comment
//         admits the presumption. Reproduced, including the read of index 0.
//   S-19  Cube's ASCII/DBF matrix read is reproduced as an ADD. See "The one
//         reading this step rests on" below.
//   I-17  Step 27 sets `tollclass = 1` and never uses it; the whole tolling
//         branch beneath it is commented out. Inert.
//   I-18  Step 26 overrides DaySim's own `trexpfac` with the household
//         sampling rate. Both are 1 on this delivery, so it changes nothing.
//   I-19  Step 24 looks for a `pptype` column that `_person.tsv` does not
//         have (it is `pptyp`), and never uses the value. Inert.
//   I-20  The TNC autonomous-vehicle branches (`dorp` 21, 22, 23) never fire
//         on the delivered 2020 run: only 11, 12 and 13 occur.
//
// THE ONE READING THIS STEP RESTS ON, AND IT IS NOT IN THE VENDOR DOCS
// --------------------------------------------------------------------
// Step 28 reads `autotrips.<per>.dbf` as a matrix with
// `pattern=ijm:v, fields=otaz,dtaz,autoclass,<per>`. That file holds ONE ROW
// PER TRIP, so thousands of rows land on the same (i, j, m) cell. Bentley's
// MATI and PATTERN pages describe the field-to-letter alignment in full and
// say NOTHING about what happens when a cell is written twice.
//
// It has to ADD, and the deck says so three ways: the file carries a per-trip
// `id` column that the matrix read deliberately excludes from FIELDS; the
// `vehtripslog.txt` line right below it reports the row sums as regional
// vehicle-trip totals; and a REPLACE would silently reduce the region's
// demand to one trip per origin-destination-class cell. Reproduced as
// `UpdateFromTable({Method: "Add"})`. Registered as S-19 so that a future
// Cube run can settle it by measurement rather than by argument.
//
// PERFORMANCE: THE TRIP FILE IS 9.47 MILLION ROWS
// -----------------------------------------------
// Every step here is written as whole-vector work over a filtered table, and
// the filters are what make it tractable. Measured on the delivered 2020
// run:
//
//     _person.tsv                                     2,540,353 rows
//     _trip.tsv                                       9,467,559 rows
//     the auto subset step 27 works on                ~2.7M rows
//     the park-and-ride subset step 29 loops over         8,408 rows
//
// So the only per-record loop in this file is step 29's, and it runs over
// eight thousand rows because the sequential state D-13 describes cannot be
// vectorized. Everything else is a query, an aggregate, or a vector
// expression. Do not "simplify" any of it into a `for rec in view` loop.
//
// TWO THINGS TO WATCH ON THE FIRST RUN
// -------------------------------------
//   `SelectByQuery` against the CSV-backed view of a `.tsv` is the one call
//   in this file whose behaviour has not been confirmed live. It fails LOUDLY
//   if it does not work -- a zero count raises here rather than exporting an
//   empty table -- but if it turns out a CSV view cannot be queried, the fix
//   is to `Export` the needed columns to a `.bin` first and query that.
//
//   The DaySim trip `id` reaches 2,147,483,151 on the delivered run, which is
//   496 short of the 32-bit signed ceiling. Cube's `id(12.0)` holds twelve
//   digits, so `id` is carried as a Real with no decimals rather than as an
//   Integer. An Integer would round-trip today and overflow on a slightly
//   larger synthetic population.
// ===========================================================================

Macro "DaySimOutputs" (Args, Result)
    RunMacro("DSO Check Inputs", Args)
    RunMacro("DSO Workers And Students", Args)
    RunMacro("DSO All Trips", Args)
    RunMacro("DSO Auto Trips By Period", Args)
    RunMacro("DSO Auto Trip Matrices", Args)
    RunMacro("DSO Park And Ride Trips", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One of this file's two legacy calls. The Table class does not open a
// delimited text file; `OpenTable` with table type "CSV" does, whatever the
// extension, and the Table class takes it from there.
//
// The DaySim text outputs are TAB delimited. That is set by
// `OutputTripDelimiter=9` and its siblings in the delivered `.properties`
// files, which this conversion never edits, so the delimiter is a property
// of the delivered configuration and not a choice made here.
// ---------------------------------------------------------------------------
Macro "DSO Open Text Table" (name, file, delim)
    if GetFileInfo(file) = null
        then Throw("DSO Open Text Table: file not found: " + String(file))
    vw = OpenTable(name, "CSV", {file, null},
                   {{"Delimiter", delim}, {"Read Only", "True"}})
    Return(CreateObject("Table", {View: vw}))
endMacro


// ---------------------------------------------------------------------------
// Everything this file reads, checked before the first heavy pass. A missing
// DaySim output means the engine did not finish, and the cheapest place to
// say so is here rather than nine million rows into an export.
// ---------------------------------------------------------------------------
Macro "DSO Check Inputs" (Args)
    for f in {Args.DaySimTrips, Args.DaySimPersons, Args.PNRLookup} do
        if GetFileInfo(f) = null
            then Throw("DaySimOutputs: required input not found: " + String(f) +
                       ". DaySim.rsc must have run in this iteration.")
    end
    if GetFileInfo(Args.Links) = null
        then Throw("DaySimOutputs: the working network is missing: " +
                   String(Args.Links))

    // Cube writes the two log headers once, at deck lines 48-52, before the
    // feedback loop opens. There is no converted step that runs there, so
    // they are written on the first iteration instead.
    if Args.Iteration = 1 then do
        RunMacro("DSO Write Log Header", Args.PersonTripsLog,
                 {"Person trips from Daysim", "Iter Mode Pathtype Trips"})
        RunMacro("DSO Write Log Header", Args.VehTripsLog,
                 {"Vehicle trips from Daysim",
                  "Iter Period Occs-Pathtype-VOTclass Trips"})
    end
    Return(1)
endMacro


Macro "DSO Write Log Header" (file, lines)
    fh = OpenFile(file, "w")
    for line in lines do
        WriteLine(fh, line)
    end
    CloseFile(fh)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 24, lines 1846-1887. Workers and students by zone, each weighted
// by the person expansion factor.
//
//     if (pwtaz>0) Workers[pwtaz]  += psexpfac
//     if (pstaz>0) Students[pstaz] += psexpfac
//
// `pwtaz` is the person's WORK zone and `pstaz` the SCHOOL zone, so the two
// totals are attractions and a person contributes to both when they have
// both. The guard is what excludes the person who has neither: DaySim writes
// 0 for an unassigned location, and zone 0 does not exist.
//
// I-19. Cube also locates and parses `id`, `hhno`, `pno` and `pptype` and
// uses none of them. `pptype` does not even exist: the delivered
// `_person.tsv` calls that column `pptyp`, so Cube's field search never
// matches and the parse reads field 0, which Cube returns as zero. Harmless,
// because the value is dead either way. It is NOT read here.
//
// Cube writes every zone from 1 to `_zones`, so a zone with no workers gets a
// row of zeros rather than no row. Reproduced. Cube's own output is a
// fixed-width text file stamped with the feedback iteration; nothing reads
// it, so it is a named table here instead, with the same stamp. U-07.
// ---------------------------------------------------------------------------
Macro "DSO Workers And Students" (Args)
    persons = RunMacro("DSO Open Text Table", "dsperson", Args.DaySimPersons, "\t")
    have = persons.GetFieldNames()
    for f in {"pwtaz", "pstaz", "psexpfac"} do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("DSO Workers And Students: the person file has no '" +
                       f + "' column.")
    end

    wrk = persons.Aggregate({GroupBy: "pwtaz", FieldStats: {psexpfac: "sum"}})
    stu = persons.Aggregate({GroupBy: "pstaz", FieldStats: {psexpfac: "sum"}})

    zone_ids = RunMacro("DSO Zone IDs", Args)
    v_wrk = RunMacro("DSO Frame By Zone", zone_ids, wrk.pwtaz, {wrk.sum_psexpfac})
    v_stu = RunMacro("DSO Frame By Zone", zone_ids, stu.pstaz, {stu.sum_psexpfac})

    out = CreateObject("Table", {Fields: {
        {FieldName: "TAZ", Type: "Integer", Description: "Zone"},
        {FieldName: "WORKERS", Type: "Real", Decimals: 4,
         Description: "Workers whose work location is this zone, expanded"},
        {FieldName: "STUDENTS", Type: "Real", Decimals: 4,
         Description: "Students whose school location is this zone, expanded"}}})
    out.AddRows({EmptyRows: zone_ids.length})
    out.TAZ = zone_ids
    out.WORKERS = v_wrk[1]
    out.STUDENTS = v_stu[1]
    out.Export({FileName: RunMacro("DSO Stamp Iteration",
                                   Args.WorkersStudentsByTAZ, Args.Iteration)})

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 26, lines 1904-1972. Every DaySim trip becomes a row, with a
// value-of-time class attached.
//
// THE VALUE-OF-TIME CLASSIFICATION, AND D-10
// -------------------------------------------
// Cube, lines 1941-1948:
//
//     vot = max(1.00, vot)
//     if (vot <= 7.23)       votclass = 1     ;first quintile
//     elseif (vot <= 16.85)  votclass = 2     ;middle three quintiles
//     else                   votclass = 3     ;last quintile
//
// The upper boundary of class 1 is 7.23. The value class 1 is ASSIGNED at is
// 7.25, set 1,880 lines earlier as `tolls.ivot1 = 60/7.25` and described
// there as the 33rd percentile. The two numbers are meant to be the same
// number and are not, so a trip valuing time between 7.23 and 7.25 dollars an
// hour is assigned as though it valued time at 16.85. D-10; reproduced, and
// carried as `Args.VOTClassBreak1` so correcting it is a parameter change.
//
// (The comments disagree too, quintiles against percentiles. That one is
// cosmetic and changes nothing.)
//
// The `max(1.00, vot)` floor matters: the delivered run's lowest `vot` is
// 0.126 dollars an hour, and every value below 1.00 is lifted to 1.00 before
// the test. It changes no classification here, because 1.00 and 0.126 both
// fall in class 1, but it is what the source computes.
//
// I-18. `trexpfac` is NOT read from the trip file. Cube overrides it with
// `@iter.s@`, the household sampling rate, which the feedback loop sets to 1
// on every iteration (deck line 629). The trip file's own `trexpfac` is 1 on
// every one of its 9,467,559 rows, so the override is inert on this delivery.
// It is not inert in principle, and step 29 reads the file's value instead of
// overriding it, so the two blocks disagree about the same column.
// ---------------------------------------------------------------------------
Macro "DSO All Trips" (Args)
    trips = RunMacro("DSO Open Text Table", "dstrip1", Args.DaySimTrips, "\t")
    src = {"id", "otaz", "dtaz", "mode", "pathtype", "dorp", "deptm", "arrtm",
           "vot"}
    have = trips.GetFieldNames()
    for f in src do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("DSO All Trips: the trip file has no '" + f + "' column.")
    end

    // A CSV-backed table refuses AddFields, so the columns that matter go to
    // a real table first and everything derived happens there.
    work = Args.OutputFolder + "\\_work_alltrips.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    w = trips.Export({FileName: work, FieldNames: src})
    trips = null

    n = w.GetRecordCount()
    if n = 0 then Throw("DSO All Trips: the trip file exported zero rows.")

    // ONE AddFields call. A second one on a populated table can null what the
    // first wrote. `MPKEY` is the mode-and-pathtype key the summary below
    // aggregates on; it is dropped by naming the output columns explicitly.
    w.AddFields({Fields: {
        {FieldName: "votclass", Type: "Integer",
         Description: "Value-of-time class, 1 low to 3 high"},
        {FieldName: "trexpfac", Type: "Real", Decimals: 2,
         Description: "Trip expansion factor (I-18: the sampling rate, not the file's)"},
        {FieldName: "MPKEY", Type: "Integer",
         Description: "mode * 10 + pathtype, for the summary only"}}})

    v_vot = nz(w.vot)
    v_vot = if v_vot < 1.0 then 1.0 else v_vot
    w.votclass = if v_vot <= Args.VOTClassBreak1 then 1
                 else if v_vot <= Args.VOTClassBreak2 then 2
                 else 3

    fb = RunMacro("Feedback Iteration Params", Args)
    w.trexpfac = fb.SampleRate

    // Cube: `if (mode=1-10 && pathtype=0-9)`, two INCLUSIVE RANGE membership
    // tests. Anything outside is counted nowhere, which is Cube's array bound
    // (`array Trips=10,10`) showing through as a filter.
    md = nz(w.mode)
    pt = nz(w.pathtype)
    w.MPKEY = if (md >= 1 and md <= 10 and pt >= 0 and pt <= 9)
              then md * 10 + pt
              else 0

    w.RenameField({FieldName: "deptm", NewName: "deptime"})
    w.RenameField({FieldName: "arrtm", NewName: "arrtime"})

    // Cube's own column order, and `vot` and `MPKEY` left behind.
    out = w.Export({FileName: Args.AllTripsTable,
                    FieldNames: {"id", "otaz", "dtaz", "mode", "pathtype",
                                 "dorp", "deptime", "arrtime", "votclass",
                                 "trexpfac"}})
    if out.GetFieldNames().length <> 10
        then Throw("DSO All Trips: " + Args.AllTripsTable + " did not land " +
                   "with its ten columns. Something else in the session is " +
                   "holding the file open.")

    RunMacro("DSO Person Trips Log", Args, w)

    w = null
    out = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 1958-1970, the end-of-file summary. Person trips by mode and
// path type, appended to a log that spans the whole run.
//
// Cube loops mode 1 to 10 outside and path type 0 to 9 inside, printing only
// the combinations that carry trips. `MPKEY` sorts in exactly that order, so
// one aggregate reproduces both the values and the order.
// ---------------------------------------------------------------------------
Macro "DSO Person Trips Log" (Args, w)
    agg = w.Aggregate({GroupBy: "MPKEY", FieldStats: {trexpfac: "sum"}})
    sorted = SortVectors({agg.MPKEY, agg.sum_trexpfac})
    keys = sorted[1]
    vals = sorted[2]

    fh = OpenFile(Args.PersonTripsLog, "a")
    for k = 1 to keys.length do
        key = nz(keys[k])
        total = nz(vals[k])
        if key = 0 or total <= 0 then continue
        md = r2i(key / 10)
        pt = r2i(key) - md * 10
        WriteArraySeparated(fh, {Args.Iteration, md, pt, total}, " ", )
    end
    CloseFile(fh)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 27, lines 1976-2138. Person trips become vehicle trips, split
// into an assignment user class and spread across the nine highway periods.
//
// THE USER CLASS
// --------------
// Nine ordinary classes, three occupancies by three value-of-time bands:
//
//     autoclass = (votclass - 1) * 3 + 1   drive alone, mode 3
//                                   + 2   shared ride 2, mode 4
//                                   + 3   shared ride 3+, mode 5
//
// and a vehicle-trip factor per occupancy: 1.0, 0.5 and 0.3. The 0.3 is
// SACSIM's own average-occupancy assumption for the 3-or-more category and is
// carried as coded.
//
// TNC (mode 9) is different, and the difference is that its occupancy is
// encoded in `dorp`, a column that otherwise says driver-or-passenger:
//
//     dorp  vehicle  factor  class  what it is
//       11  HOV2      1.00     11   non-autonomous, 1 passenger
//       21  SOV       1.00     10   autonomous, 1 passenger
//       12  HOV3+     0.50     12   non-autonomous, 2 passengers
//       22  HOV2      0.50     11   autonomous, 2 passengers
//       13  HOV3+     0.25     12   non-autonomous, 3 or more
//       23  HOV3+     0.25     12   autonomous, 3 or more
//
// Classes 10, 11 and 12 are TEMPORARY. Step 28 folds them into the ordinary
// nine and they never reach assignment. I-20: only 11, 12 and 13 occur on the
// delivered 2020 run, so the three autonomous-vehicle rows are inert there.
//
// Note that a TNC trip is NOT split by value of time. Every one lands in the
// high band at step 28, and its deadheading lands in the middle band.
//
// I-17. `tollclass = 1` at line 2009 is set and never read; the branch that
// would have set it from the path type is commented out at lines 2011-2017,
// along with a drivers-only filter at lines 2070-2075. Both are carried as
// comments here and as nothing in the code, because that is what they are.
//
// THE TIME SPLIT
// --------------
// A trip is spread over the periods it overlaps, in proportion to the time it
// spends in each:
//
//     seghr = 7, 8, 9, 10, 15, 16, 17, 18, 20
//
// which bounds the eight named segments h07, h08, h09, md5, h15, h16, h17 and
// ev2. n11 is the REMAINDER, one minus the eight shares and floored at zero,
// so it collects both the overnight hours and any rounding.
//
// Two edge cases, both Cube's and both reproduced:
//   a trip that arrives in the minute it departs gets a duration of 0.0001
//   hours and its arrival nudged past its departure, which puts all of it in
//   one segment rather than dividing by zero;
//   a trip that arrives before it departs has straddled midnight, so its
//   duration gains 24 hours and it is split into a piece running to hour 24
//   and a piece running from hour 0.
//
// The order matters: the zero-duration nudge happens BEFORE the
// straddles-midnight test, and it is what keeps a zero-length trip out of the
// midnight branch.
// ---------------------------------------------------------------------------
Macro "DSO Auto Trips By Period" (Args)
    periods = Args.periods
    seghr = {7, 8, 9, 10, 15, 16, 17, 18, 20}
    core_names = RunMacro("DSO Auto Class Cores")

    all = CreateObject("Table", {FileName: Args.AllTripsTable})

    // Everything Cube would give autoclass 0 or zero trips is dropped here
    // instead, which is the same set and about a quarter of the rows.
    keep = "trexpfac > 0 and (mode = 3 or mode = 4 or mode = 5 or " +
           "(mode = 9 and (dorp = 11 or dorp = 21 or dorp = 12 or " +
           "dorp = 22 or dorp = 13 or dorp = 23)))"
    n = all.SelectByQuery({SetName: "vehicle", Filter: keep})
    if n = 0
        then Throw("DSO Auto Trips By Period: no vehicle trips in " +
                   Args.AllTripsTable + ". Either DaySim produced no auto " +
                   "trips, or SelectByQuery did not scope the export.")

    work = Args.OutputFolder + "\\_work_autotrips.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    veh = all.Export({FileName: work,
                      FieldNames: {"id", "otaz", "dtaz", "mode", "dorp",
                                   "votclass", "trexpfac", "deptime",
                                   "arrtime"}})
    all.ChangeSet()
    all = null

    md = nz(veh.mode)
    dp = nz(veh.dorp)
    vc = nz(veh.votclass)
    tx = nz(veh.trexpfac)

    v_class = if md = 3 then (vc - 1) * 3 + 1
              else if md = 4 then (vc - 1) * 3 + 2
              else if md = 5 then (vc - 1) * 3 + 3
              else if md = 9 and dp = 21 then 10
              else if md = 9 and (dp = 11 or dp = 22) then 11
              else if md = 9 and (dp = 12 or dp = 13 or dp = 23) then 12
              else 0

    v_trips = if md = 3 then tx
              else if md = 4 then tx * 0.5
              else if md = 5 then tx * 0.3
              else if md = 9 and (dp = 11 or dp = 21) then tx
              else if md = 9 and (dp = 12 or dp = 22) then tx * 0.5
              else if md = 9 and (dp = 13 or dp = 23) then tx * 0.25
              else 0

    // The hour arithmetic. `d0` is the raw duration and decides both branches.
    dephr = nz(veh.deptime) / 60
    arr0 = nz(veh.arrtime) / 60
    d0 = arr0 - dephr

    arrhr = if d0 = 0 then arr0 + 0.0001 else arr0
    durhr = if d0 = 0 then 0.0001 else if d0 < 0 then d0 + 24 else d0
    arr2 = if arrhr < dephr then arrhr else 0
    arrhr = if arrhr < dephr then 24 else arrhr

    fields = {{FieldName: "id", Type: "Real", Decimals: 0,
               Description: "DaySim trip id"},
              {FieldName: "otaz", Type: "Integer"},
              {FieldName: "dtaz", Type: "Integer"},
              {FieldName: "autoclass", Type: "Integer",
               Description: "Assignment user class, 1-9 plus TNC 10-12"},
              {FieldName: "CORE", Type: "String", Width: 10,
               Description: "The matrix core autoclass names (U-08)"}}
    for per in periods do
        fields = fields + {{FieldName: per, Type: "Real", Decimals: 2,
                            Description: "Vehicle trips in period " + per}}
    end

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n})
    out.id = veh.id
    out.otaz = veh.otaz
    out.dtaz = veh.dtaz
    out.autoclass = v_class

    // n11 is the remainder, so it starts at one whole trip and each named
    // segment takes its share out.
    v_rem = Vector(n, "Double", {{"Constant", 1.0}})
    for s = 1 to 8 do
        hrbeg = seghr[s]
        hrend = seghr[s + 1]

        // min(hrend, arrhr) - max(hrbeg, dephr), floored at zero: the part of
        // the trip inside this segment on the departure side of midnight.
        a = if arrhr < hrend then arrhr else hrend
        b = if dephr > hrbeg then dephr else hrbeg
        t1 = a - b
        t1 = if t1 > 0 then t1 else 0

        // min(hrend, arr2) - hrbeg, floored at zero: the after-midnight part,
        // which is zero unless the trip straddled.
        c = if arr2 < hrend then arr2 else hrend
        t2 = c - hrbeg
        t2 = if t2 > 0 then t2 else 0

        tseg = (t1 + t2) / durhr
        seg_field = periods[s]
        out.(seg_field) = tseg * v_trips
        v_rem = v_rem - tseg
    end
    v_rem = if v_rem > 0 then v_rem else 0
    last_field = periods[9]
    out.(last_field) = v_rem * v_trips

    // The core name per class, filled as twelve scoped scalar writes rather
    // than by building a string vector of a few million elements.
    for k = 1 to core_names.length do
        nk = out.SelectByQuery({SetName: "cls", Filter: "autoclass = " + String(k)})
        if nk > 0 then out.CORE = core_names[k]
    end
    out.ChangeSet()

    // Cube writes a record to period p only when that period's value is
    // positive, which is nine conditional writes off one pass.
    for p = 1 to periods.length do
        per = periods[p]
        np = out.SelectByQuery({SetName: "pos", Filter: per + " > 0"})
        tbl_arg = "AutoTrips" + RunMacro("DSO Period Suffix", per) + "Table"
        target = Args.(tbl_arg)
        if target = null
            then Throw("DSO Auto Trips By Period: Args." + tbl_arg +
                       " is not declared.")
        if GetFileInfo(target) <> null then DeleteFile(target)
        if np = 0 then do
            AppendToLogFile(0, "DSO Auto Trips By Period: no trips in " + per)
            continue
        end
        out.Export({FileName: target,
                    FieldNames: {"id", "otaz", "dtaz", "autoclass", per, "CORE"}})
    end
    out.ChangeSet()

    veh = null
    out = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 28, lines 2141-2191. One matrix per highway period, nine cores.
//
// Cube reads the period table as a matrix with `pattern=ijm:v`: I is the
// origin zone, J the destination, M the STARTING MATRIX NUMBER and V the one
// value on the record. So `autoclass` selects the core and the period column
// supplies the trips. See "The one reading this step rests on" in this file's
// header for why that read ADDS rather than replaces, and S-19.
//
// The TNC fold, Cube lines 2163-2173, is the whole point of the block:
//
//     class 4  += (40/60) * (class 10 + class 11 + class 12)
//     class 7  += class 10
//     class 8  += class 11
//     class 9  += class 12
//
// which is to say the TNC passenger legs all land in the HIGH value-of-time
// band, and their deadheading lands in the MIDDLE band as drive alone. The
// 40/60 is a cited share: 40 per cent of TNC vehicle miles are deadhead
// against 60 per cent carrying a passenger. The deck cites Fehr and Peers for
// it at line 2060.
//
// Note what that does to the class-4 core. Deadheading is added to drive
// alone at the middle value of time regardless of which band the passenger
// leg was in, and TNC trips are never split by value of time at all. That is
// how SACSIM codes it, and it is carried as coded.
//
// The three TNC cores are dropped once the fold is done, which is Cube's
// `mo=1-9`: the output matrix carries the nine assignment classes and nothing
// else. Step 47 reads them positionally as `mi.1.1` through `mi.1.9`.
//
// The zone set is EVERY centroid, 1 through 2,315, not just the internal
// zones. Cube sizes the matrix with `zones=@network._zones@` and DaySim only
// ever writes zones 31 and above, so rows 1 to 30 come out empty and stay
// empty. The external and through models fill them later.
// ---------------------------------------------------------------------------
Macro "DSO Auto Trip Matrices" (Args)
    periods = Args.periods
    core_names = RunMacro("DSO Auto Class Cores")
    tnc_cores = {"TNC_SOV", "TNC_HOV2", "TNC_HOV3"}
    zone_ids = RunMacro("DSO Zone IDs", Args)

    fh = OpenFile(Args.VehTripsLog, "a")

    for per in periods do
        suffix = RunMacro("DSO Period Suffix", per)
        src = Args.("AutoTrips" + suffix + "Table")
        dst = Args.("AutoTrips" + suffix)
        if dst = null
            then Throw("DSO Auto Trip Matrices: Args.AutoTrips" + suffix +
                       " is not declared.")
        if GetFileInfo(dst) <> null then DeleteFile(dst)

        obj = CreateObject("Matrix", {Empty: TRUE})
        obj.CreateFromArrays({
            RowIDs: V2A(zone_ids),
            ColIDs: V2A(zone_ids),
            MatrixNames: core_names,
            RowIndexName: "Origin",
            ColIndexName: "Destination",
            NewMatrixInfo: {
                FileName: dst,
                MatrixLabel: "Auto vehicle trips " + per,
                DataType: "Float",
                Compressed: 1,
                // Row major: this feeds the assignment demand at step 47, and
                // a column-major matrix fails there with "Matrices must be
                // row major".
                ColumnMajor: 0}})
        m = CreateObject("Matrix", dst)
        for c in core_names do
            m.(c) := 0
        end

        // A period with no trips leaves the matrix zeroed, which is what Cube
        // writes too.
        if GetFileInfo(src) <> null then do
            tbl = CreateObject("Table", {FileName: src})
            m.UpdateFromTable({Table: tbl,
                               RowIDField: "otaz",
                               ColumnIDField: "dtaz",
                               CoreNameField: "CORE",
                               ValueField: per,
                               Method: "Add",
                               MissingIsZero: "true"})
            tbl = null
        end
        else AppendToLogFile(0, "DSO Auto Trip Matrices: no table for " + per)

        // The TNC fold. Cores 10, 11 and 12 are the temporary ones.
        da2 = core_names[4]
        da3 = core_names[7]
        s23 = core_names[8]
        s33 = core_names[9]
        m.(da2) := m.(da2) +
                   (40.0 / 60.0) * (m.TNC_SOV + m.TNC_HOV2 + m.TNC_HOV3)
        m.(da3) := m.(da3) + m.TNC_SOV
        m.(s23) := m.(s23) + m.TNC_HOV2
        m.(s33) := m.(s33) + m.TNC_HOV3
        m.DropCores(tnc_cores)

        // Cube lines 2177-2186: the row sums of the nine kept cores, after
        // the fold, one log line per class that carries anything.
        for k = 1 to 9 do
            total = RunMacro("DSO Core Total", m, core_names[k])
            if total > 0
                then WriteArraySeparated(fh, {Args.Iteration, per, k, total}, " ", )
        end
        m = null
    end

    CloseFile(fh)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 29, lines 2196-2332. The park-and-ride trips, and the load on
// each lot through the day.
//
// This block reads `_trip.tsv` a SECOND time, which is Cube's structure and
// is kept. It needs six columns step 26 does not carry (`hhno`, `pno`,
// `opcl`, `dpcl`, `opurp`, `dpurp`) and it reads `trexpfac` from the file
// rather than overriding it, so `alltrips` cannot serve it.
//
// D-11. THE THREE-HOUR SHIFT IS WRONG AND IS REPRODUCED
// ------------------------------------------------------
// Cube lines 2263-2265:
//
//     deptime = (deptime + 1440 - 180) % 1440
//     arrtime = (arrtime + 1440 - 180) % 1440
//
// under a comment reading "minutes since start (3am?)", question mark and
// all. Step 26 reads the same two columns and its comment says "minutes since
// midnight 0...1440", with no shift. Measured on the delivered `_trip.tsv`:
// both columns run 0 to 1439, and DaySim writes them as minutes since
// midnight. So step 26 is right and this shift rotates the day by three
// hours. Reproduced.
//
// What the rotation costs: the interval index in the load profile is off by
// 180, and, worse, it changes WHICH trips look like they wrap around
// midnight, which is a different branch and not just a different label. It
// does not move `TotLoad`, `MaxLoad` or `TotTours`, and nothing reads the
// output either way.
//
// D-12. `votclass` is a declared output column with no assignment anywhere in
// the block; the four lines that would have set it are commented out at 2269
// to 2273. Cube leaves an unassigned RECO field EMPTY, so every row of
// `pnrtrips.dbf` carries a blank there. Reproduced by never writing it.
//
// D-13. THE PAIRING IS STATEFUL AND THE STATE IS NOT PER PERSON
// --------------------------------------------------------------
// Cube variables persist from one input record to the next, and this block
// leans on that:
//
//     if (mode=3,4,5 && dpurp=10)          loadindex = PNR(2, dpcl)
//     if (mode=3,4,5 && dorp=1)
//         if (dpurp=10)      loadstart = arrtime + 1
//         elseif (opurp=10)  Load[loadindex][loadstart..deptime+1] += trexpfac
//
// so a depart-park-and-ride leg is charged to whatever lot and whatever start
// minute the LAST drive-to leg in the file set, which is the same person's
// only if the file is ordered the way the deck assumes. The deck's own
// comment says so: "presumes records are in chronological sequence, properly
// matched". Reproduced exactly, which means the converted code has to keep
// the same two carried variables and the same file order.
//
// Note the two carries are not the same carry. `loadindex` updates on every
// mode 3, 4 or 5 record whose destination purpose is park-and-ride, driver or
// not; `loadstart` updates only on the ones that are also driving. So a
// passenger's drive-to leg moves the lot without moving the start minute.
//
// THE LOOKUP MISSES READ ARRAY INDEX ZERO, AND CUBE ALLOWS THAT
// --------------------------------------------------------------
// The lookup is declared `fail=0,0,0`, so a parcel that is not a
// park-and-ride lot returns 0, and Cube then reads and writes `TotTours[0]`
// and `Load[0][...]`. Cube's arrays tolerate a subscript of zero: the read
// returns zero and the write is discarded. GISDK raises on it. So index 0 is
// guarded here, and the guard REPRODUCES the behaviour rather than correcting
// it: the contribution is dropped, exactly as Cube drops it.
//
// The array bounds are Cube's too. `array Load=200,1440` caps the lots at
// 200, and Cube terminates fatally on a subscript past the end. Step 3 writes
// 76 lots on the 2035 delivery, so the cap is not close, but it is the source
// bound and it is enforced here with a message rather than a silent skip.
// ---------------------------------------------------------------------------
Macro "DSO Park And Ride Trips" (Args)
    max_lots = 200
    minutes = 1440

    pnr = RunMacro("DSO Read PNR Lookup", Args, max_lots)

    trips = RunMacro("DSO Open Text Table", "dstrip2", Args.DaySimTrips, "\t")
    src = {"id", "hhno", "pno", "otaz", "dtaz", "opcl", "dpcl", "opurp",
           "dpurp", "mode", "pathtype", "dorp", "deptm", "arrtm", "trexpfac"}
    have = trips.GetFieldNames()
    for f in src do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("DSO Park And Ride Trips: the trip file has no '" + f +
                       "' column.")
    end

    // Cube writes a record for every trip that starts or ends at a lot,
    // whatever its mode. That is the transit legs as well as the drive legs.
    n = trips.SelectByQuery({SetName: "pnr", Filter: "opurp = 10 or dpurp = 10"})
    if n = 0
        then Throw("DSO Park And Ride Trips: no trip has a park-and-ride " +
                   "purpose. DaySim purpose 10 is change-mode; if the trip " +
                   "file really has none, park-and-ride is switched off.")

    work = Args.OutputFolder + "\\_work_pnrtrips.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    sub = trips.Export({FileName: work, FieldNames: src})
    trips.ChangeSet()
    trips = null

    RunMacro("DSO Write PNR Trips", Args, sub)
    RunMacro("DSO PNR Load Profile", Args, sub, pnr, max_lots, minutes)

    sub = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `pnrtrips.dbf`, Cube's `FILEO reco[1]` at lines 2214-2217. Sixteen columns,
// in Cube's order, with `votclass` left empty (D-12) and the two times
// carrying the three-hour shift (D-11).
// ---------------------------------------------------------------------------
Macro "DSO Write PNR Trips" (Args, sub)
    n = sub.GetRecordCount()

    out = CreateObject("Table", {Fields: {
        {FieldName: "id", Type: "Real", Decimals: 0},
        {FieldName: "hhno", Type: "Real", Decimals: 0},
        {FieldName: "pno", Type: "Integer"},
        {FieldName: "otaz", Type: "Integer"},
        {FieldName: "dtaz", Type: "Integer"},
        {FieldName: "opcl", Type: "Real", Decimals: 0},
        {FieldName: "dpcl", Type: "Real", Decimals: 0},
        {FieldName: "opurp", Type: "Integer"},
        {FieldName: "dpurp", Type: "Integer"},
        {FieldName: "mode", Type: "Integer"},
        {FieldName: "dorp", Type: "Integer"},
        {FieldName: "pathtype", Type: "Integer"},
        {FieldName: "deptime", Type: "Integer",
         Description: "Departure minute, D-11: rotated three hours"},
        {FieldName: "arrtime", Type: "Integer",
         Description: "Arrival minute, D-11: rotated three hours"},
        {FieldName: "votclass", Type: "Integer",
         Description: "D-12: never assigned by the source, always empty"},
        {FieldName: "trexpfac", Type: "Real", Decimals: 2}}})
    out.AddRows({EmptyRows: n})
    out.id = sub.id
    out.hhno = sub.hhno
    out.pno = sub.pno
    out.otaz = sub.otaz
    out.dtaz = sub.dtaz
    out.opcl = sub.opcl
    out.dpcl = sub.dpcl
    out.opurp = sub.opurp
    out.dpurp = sub.dpurp
    out.mode = sub.mode
    out.dorp = sub.dorp
    out.pathtype = sub.pathtype
    out.deptime = RunMacro("DSO Shift To SP", sub.deptm)
    out.arrtime = RunMacro("DSO Shift To SP", sub.arrtm)
    out.trexpfac = sub.trexpfac

    if GetFileInfo(Args.PNRTrips) <> null then DeleteFile(Args.PNRTrips)
    out.Export({FileName: Args.PNRTrips})

    // Cube keeps a per-iteration copy at line 2334. Nothing reads it.
    CopyFile(Args.PNRTrips,
             RunMacro("DSO Stamp Iteration", Args.PNRTrips, Args.Iteration))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// D-11. Cube's `(t + 1440 - 180) % 1440`, on a whole vector.
//
// One subtraction is enough rather than a general modulo: the input is
// minutes since midnight, measured at 0 to 1439 on the delivered trip file,
// so the shifted value lands in 1,260 to 2,699 and wraps at most once. A
// value outside 0 to 1439 would need the general form, and DaySim does not
// write one.
// ---------------------------------------------------------------------------
Macro "DSO Shift To SP" (v)
    t = nz(v) + 1260
    Return(if t >= 1440 then t - 1440 else t)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 2284-2330, the part that cannot be vectorized. Sequential over
// the park-and-ride drive legs, because `loadindex` and `loadstart` carry
// from record to record (D-13).
//
// The subset is mode 3, 4 or 5 with a park-and-ride purpose at one end, which
// is every record that either SETS or READS the carried state. Filtering to
// it in file order preserves the semantics exactly, and it is 8,408 records
// on the delivered run against 9.47 million in the file.
// ---------------------------------------------------------------------------
Macro "DSO PNR Load Profile" (Args, sub, pnr, max_lots, minutes)
    n = sub.SelectByQuery({SetName: "drive",
        Filter: "(mode = 3 or mode = 4 or mode = 5) and " +
                "(dpurp = 10 or opurp = 10)"})
    if n = 0 then do
        AppendToLogFile(0, "DSO PNR Load Profile: no drive leg reaches a lot.")
        sub.ChangeSet()
        Return(1)
    end

    v_dpurp = sub.dpurp
    v_opurp = sub.opurp
    v_dorp = sub.dorp
    v_dpcl = sub.dpcl
    v_dept = RunMacro("DSO Shift To SP", sub.deptm)
    v_arrt = RunMacro("DSO Shift To SP", sub.arrtm)
    v_fac = sub.trexpfac
    sub.ChangeSet()

    dim tot_load[max_lots]
    dim tot_tours[max_lots]
    dim zeros[minutes]
    for k = 1 to max_lots do
        tot_load[k] = 0
        tot_tours[k] = 0
    end
    for k = 1 to minutes do
        zeros[k] = 0
    end
    // The load profile is only ever touched on lots that see a trip, so it is
    // held as one array per lot, created on first use.
    dim load[max_lots]

    // The two carried variables, and Cube starts them at zero.
    loadindex = 0
    loadstart = 0

    for i = 1 to n do
        dpurp = nz(v_dpurp[i])
        opurp = nz(v_opurp[i])
        dorp = nz(v_dorp[i])
        fac = nz(v_fac[i])

        // Cube lines 2285-2288. No `dorp` condition on this one.
        if dpurp = 10 then do
            loadindex = RunMacro("DSO PNR Index", pnr, v_dpcl[i])
            if loadindex > 0
                then tot_tours[loadindex] = tot_tours[loadindex] + fac
        end

        if dorp <> 1 then continue

        if dpurp = 10 then do
            loadstart = r2i(nz(v_arrt[i])) + 1
            if loadindex > 0
                then tot_load[loadindex] = tot_load[loadindex] + fac
        end
        else if opurp = 10 then do
            loadend = r2i(nz(v_dept[i])) + 1
            // Index 0 is a lookup miss. Cube writes into ARRAY[0] and the
            // write is discarded; dropping it here is the same outcome.
            if loadindex <= 0 or loadstart <= 0 then continue
            if load[loadindex] = null
                then load[loadindex] = CopyArray(zeros)
            prof = load[loadindex]
            if loadstart <= loadend then do
                for intv = loadstart to loadend do
                    prof[intv] = prof[intv] + fac
                end
            end
            else do
                // The tour wrapped past the end of the day.
                for intv = loadstart to minutes do
                    prof[intv] = prof[intv] + fac
                end
                for intv = 1 to loadend do
                    prof[intv] = prof[intv] + fac
                end
            end
            load[loadindex] = prof
        end
    end

    RunMacro("DSO Write PNR Load", Args, pnr, load, tot_load, tot_tours,
             max_lots, minutes)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 2316-2330. One line per lot that saw a trip: the lot index, its
// station node, the total load, the peak load across the 1,440 minutes, and
// the total tours.
//
// Cube's `form=(8)` makes it fixed width. Nothing reads it, in this deck or
// in either auxiliary script, so it is space separated here. U-09.
// ---------------------------------------------------------------------------
Macro "DSO Write PNR Load" (Args, pnr, load, tot_load, tot_tours, max_lots, minutes)
    sta = pnr.StaNode
    fh = OpenFile(Args.PNRTotLoad, "w")
    for k = 1 to max_lots do
        if tot_load[k] <= 0 then continue
        maxload = 0
        prof = load[k]
        if prof <> null then do
            for intv = 1 to minutes do
                if prof[intv] > maxload then maxload = prof[intv]
            end
        end
        stanode = nz(sta[k])
        WriteArraySeparated(fh, {k, stanode, tot_load[k], maxload,
                                 tot_tours[k]}, " ", )
    end
    CloseFile(fh)

    // Cube keeps a per-iteration copy at line 2335. Nothing reads it.
    CopyFile(Args.PNRTotLoad,
             RunMacro("DSO Stamp Iteration", Args.PNRTotLoad, Args.Iteration))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `p_r_lookup.dat`, which `Initialization.rsc` writes in step 3. Five
// space-separated columns and NO header row, which is what Cube's
// `lookup ... list=N` expects and what makes this a hand parse rather than a
// table open: an `OpenTable` would consume the first lot as a header.
//
//     1 PRindex   1 through the number of lots
//     2 ZoneID    the lot's zone
//     3 Capacity  parking spaces
//     4 ParcelID  the synthetic parcel step 3 appends for the lot
//     5 Sta_Node  the transit stop node the lot serves
//
// Cube declares four lookups over it and this block uses two: parcel id to
// lot index, and lot index to station node. Both are returned here as arrays
// indexed by lot, plus a parcel-to-lot map.
//
// `fail=0,0,0` means every miss returns 0, which is why the map returns 0
// rather than raising.
// ---------------------------------------------------------------------------
Macro "DSO Read PNR Lookup" (Args, max_lots)
    dim zone[max_lots]
    dim cap[max_lots]
    dim parcel[max_lots]
    dim sta[max_lots]
    highest = 0

    fh = OpenFile(Args.PNRLookup, "r")
    while not FileAtEOF(fh) do
        line = ReadLine(fh)
        parts = null
        if line <> null then parts = ParseString(line, " \t")
        if parts <> null and parts.length >= 5 then do
            idx = r2i(s2r(parts[1]))
            if idx > max_lots then do
                CloseFile(fh)
                Throw("DSO Read PNR Lookup: lot index " + String(idx) +
                      " exceeds Cube's array bound of " + String(max_lots) +
                      ". Cube terminates fatally on this; widen both together.")
            end
            if idx >= 1 then do
                zone[idx] = s2r(parts[2])
                cap[idx] = s2r(parts[3])
                parcel[idx] = s2r(parts[4])
                sta[idx] = s2r(parts[5])
                if idx > highest then highest = idx
            end
        end
    end
    CloseFile(fh)

    if highest = 0
        then Throw("DSO Read PNR Lookup: " + String(Args.PNRLookup) +
                   " parsed to zero lots. Initialization step 3 writes it " +
                   "space separated with no header row.")

    // The parcel-to-lot map, packed so the per-record lookup scans only the
    // lots that exist.
    dim pk[highest]
    dim pv[highest]
    m = 0
    for k = 1 to highest do
        if parcel[k] <> null then do
            m = m + 1
            pk[m] = parcel[k]
            pv[m] = k
        end
    end

    pnr = null
    pnr.Zone = zone
    pnr.Capacity = cap
    pnr.Parcel = parcel
    pnr.StaNode = sta
    pnr.Lots = highest
    pnr.ParcelKeys = pk
    pnr.ParcelLots = pv
    pnr.ParcelCount = m

    AppendToLogFile(0, "DSO Read PNR Lookup: " + String(highest) +
                       " park-and-ride lots.")
    Return(pnr)
endMacro


// ---------------------------------------------------------------------------
// Cube's `PNR(2, dpcl)`: the lot index for a parcel, or 0 on a miss.
//
// A linear scan over at most 200 entries, once per park-and-ride record. That
// is 8,408 scans of 76 entries on the delivered run, which is cheaper than
// building and maintaining an index.
// ---------------------------------------------------------------------------
Macro "DSO PNR Index" (pnr, parcel_id)
    if parcel_id = null then Return(0)
    target = nz(parcel_id)
    keys = pnr.ParcelKeys
    lots = pnr.ParcelLots
    n = pnr.ParcelCount
    for k = 1 to n do
        if keys[k] = target then Return(lots[k])
    end
    Return(0)
endMacro


// ---------------------------------------------------------------------------
// The twelve assignment user classes, in `autoclass` order. The first nine
// are what reaches assignment; the last three are the temporary TNC classes
// step 28 folds away.
//
// The names are the delivered prototype's own (`process_sacog.rsc` builds its
// assignment against `<per>_DA_VOT1` and its eight siblings), minus the
// period prefix, because these matrices are already per period.
// ---------------------------------------------------------------------------
Macro "DSO Auto Class Cores"
    Return({"DA_VOT1", "S2_VOT1", "S3_VOT1",
            "DA_VOT2", "S2_VOT2", "S3_VOT2",
            "DA_VOT3", "S2_VOT3", "S3_VOT3",
            "TNC_SOV", "TNC_HOV2", "TNC_HOV3"})
endMacro


// "h07" -> "H07", "md5" -> "Md5", matching the Args registry's suffixes.
Macro "DSO Period Suffix" (per)
    Return(Upper(Left(per, 1)) + Right(per, 2))
endMacro


// ---------------------------------------------------------------------------
// The zone ids: the centroid nodes of the working network, which is where
// Cube's `log var=_zones` comes from and what step 25's token network run
// exists to fetch.
// ---------------------------------------------------------------------------
Macro "DSO Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids", Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("DSO Zone IDs: the network has no centroid nodes.")
    ids = SortVector(nodes.ID)
    nodes.ChangeSet()
    Return(ids)
endMacro


// ---------------------------------------------------------------------------
// An aggregate covers only the zones that HAVE records. Cube's arrays are
// zero filled and its report loops every zone, so a zone with nothing in it
// must come back as a zero rather than as a missing row.
// ---------------------------------------------------------------------------
Macro "DSO Frame By Zone" (zone_ids, keys, values)
    n_zone = zone_ids.length
    max_zone = r2i(zone_ids[n_zone])

    dim slot[max_zone]
    for i = 1 to keys.length do
        k = keys[i]
        if k = null then continue
        k = r2i(k)
        if k >= 1 and k <= max_zone then slot[k] = i
    end

    out = null
    for c = 1 to values.length do
        v = Vector(n_zone, "Double", {{"Constant", 0}})
        src = values[c]
        for z = 1 to n_zone do
            i = slot[r2i(zone_ids[z])]
            if i <> null then v[z] = nz(src[i])
        end
        out = out + {v}
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// A core's total, off the row-sum marginal.
//
// Chaining a method onto a class-method result is legal; chaining onto a
// standalone function or a parenthesised expression is a COMPILE error, which
// is why this is a macro rather than inline arithmetic.
// ---------------------------------------------------------------------------
Macro "DSO Core Total" (m, core)
    Return(m.GetVector({Core: core, Marginal: "Row Sum"}).Sum())
endMacro


// ---------------------------------------------------------------------------
// Cube stamps its per-iteration diagnostics with `@iter.i@`, either in the
// file name (step 24) or with a `*copy` afterwards (step 29). Same thing here:
// "pnrtrips.bin" plus iteration 2 becomes "pnrtrips_2.bin".
// ---------------------------------------------------------------------------
Macro "DSO Stamp Iteration" (path, iteration)
    parts = SplitPath(path)
    Return(parts[1] + parts[2] + parts[3] + "_" + String(iteration) + parts[4])
endMacro
