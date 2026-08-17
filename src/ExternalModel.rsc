// ===========================================================================
// ExternalModel.rsc -- SACSIM23, Cube steps 17 through 22
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 1465-1774.
// Block map: converted_model\analysis\BLOCK_MAP.md, "ExternalModel.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "ExternalModel.rsc".
//
// THE SIX BLOCKS, in the order the flowchart node runs them
// ---------------------------------------------------------
//   (1465)   token `run pgm=network` for _zones      folded away, U-06 class
//   step 17  workers by residence and workplace      "EM Worker PA"
//   step 18  worker-workplace gravity model          "EM Worker Distribution"
//   step 19  IX and XI worker fractions, for DaySim  "EM IXXI Fractions"
//   step 20  external non-work trip generation
//            and distribution                        "EM External Trips"
//   step 21  the assignable external trip matrix     "EM External Trips Matrix"
//   step 22  the IX/XI text matrix                   "EM IXXI Matrix Text"
//
// WHAT THIS STEP IS FOR, AND WHY IT RUNS BEFORE DaySim
// -----------------------------------------------------
// Everything crossing the model boundary is handled here rather than by the
// activity model. There are two distinct products:
//
//   `worker_ixxifractions.dat` is an INPUT TO DaySim. It states, per internal
//   zone, the share of that zone's resident workers who work outside the
//   region and the share of its jobs held by workers who live outside it.
//   DaySim reads it as `IxxiPath` in both delivered configs, so this file has
//   to exist before DaySim runs, which is why steps 17 to 22 sit ahead of
//   step 23 rather than beside the rest of the demand models.
//
//   `trips.external.mat` is assignable vehicle demand, four purposes, and it
//   is read by step 46 and by `sacsim23_ixxi_cveh_taz.s`.
//
// The two are built from the same gravity run and are easy to conflate. The
// first is WORKERS, the second is TRIPS, and the factor between them is 1.7
// home-based-work trips per worker (`Args.HBWTripsPerWorker`).
//
// ZONES 1 TO 30 ARE THE GATEWAYS, AND THE ARITHMETIC LEANS ON IT
// ---------------------------------------------------------------
// `?_ixxi.dbf` carries exactly THIRTY records, one per external station,
// keyed 1 to 30. Cube's zonal data reader returns zero for a zone with no
// record, so every `zi.*` reference to that file is the coded value on a
// gateway and zero everywhere else. Three of the six blocks use that as a
// filter rather than testing the zone number, and the conversion reproduces
// it the same way: frame the 30 records onto the full zone vector, zero-
// filled, and let the zeros do the selecting.
//
// The blocks that DO test the number explicitly (`i<=30`, `j<=30`) are steps
// 18, 21 and 22, and those tests are carried as `Args.ExternalZoneMax`.
//
// THE ONE LEGACY CALL, AND WHY IT IS HERE
// ----------------------------------------
// `tier_check.py` reports `contains_legacy` on this file, deliberately, and
// on `OpenFile` only, at three sites. Two are outputs no Tier-1 writer can
// produce: `worker_ixxifractions.dat` (space separated, no header, read
// positionally by DaySim) and `ixximat.txt`. The third is the READER for
// `sacfftpp.txt`, whose first two lines are Cube `;` comments that a table
// open would take for a header and a data row.
//
// `workpa.txt` is NOT among them. Cube writes it as fixed-width text and
// reads it back by column position, both ends are ours, so it is a named
// table here instead (U-10).
//
// A NEW legacy call that is not `OpenFile` is a defect.
//
// THE GRAVITY MODEL: WHY THE FRICTION FACTORS ARE A MATRIX
// ---------------------------------------------------------
// Cube's step 18 reads its friction factors from a 200-row table with
// `INTERPOLATE=Y`, so the factor for an impedance of 12.4 minutes is the
// linear blend of the rows for 12 and 13.
//
// `Distribution.Gravity`'s `Table:` friction option does NOT interpolate. It
// is a STEP function that takes the LOWER row, which is exactly Cube's
// `INTERPOLATE=N` and exactly not what this deck codes. `Distribution.UTPS`
// does offer `FrictionFactorMethod: "Interpolate"`, but it is documented only
// by a help example, it is in no shipped model, and it applies K-factors
// globally rather than per purpose.
//
// So the friction factors are computed HERE, cell by cell, into a matrix, and
// handed to `Distribution.Gravity` through its `FFMatrix` option. That
// reproduces Cube's interpolation exactly and keeps the validated class. The
// cost is 199 whole-matrix passes in "EM Friction Matrix", one per interval
// between consecutive table rows, which runs once per feedback iteration.
//
// The same matrix carries Cube's `LOSRANGE=1-200`: a cell whose impedance
// falls outside the table's key range gets a friction factor of zero, which
// removes it from the distribution exactly as the range test does.
//
// D-07 DOES NOT FIRE IN THIS STEP, AND THAT IS WORTH KNOWING
// -----------------------------------------------------------
// D-07 records that this lookup's `FAIL=999999,0,0` gives a sub-minute
// impedance the MAXIMUM friction factor in the table. In step 18 that branch
// is unreachable: the impedance is the skim plus an origin and a destination
// terminal time, and both terminal times are floored at 1 minute
// (`tti = max(1, ...)`), so the impedance is at least 2 minutes on every
// cell. `LOSRANGE=1-200` would exclude a sub-minute cell in any case.
//
// The commercial vehicle distribution at step 43 reads the same table and is
// also floored, at a flat two minutes, so its FAIL branch is unreachable too.
// It is NOT safe for the reason this step is, and D-14 is why: two minutes is
// inside the table and lands on its most attractive row, so an unconnected
// pair arrives there looking maximally attractive rather than being excluded.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   S-20  The gravity model's stopping rule does not convert. Cube stops on a
//         root-mean-square error of 10 trips against the desired attractions;
//         `Distribution.Gravity` has no equivalent criterion.
//   S-21  2020 has no `?_ixxi.dbf` in the delivery, so this whole step has no
//         inputs for the reference scenario.
//   I-21  Six variables are explicitly zeroed at the top of a block that
//         zeroes them anyway.
//   I-22  Step 22's output is written for DaySim and read by nothing, and the
//         guard protecting its column alignment defends a Cube text-matrix
//         behaviour the converted writer does not have.
//
// WHERE THE CALIBRATED NUMBERS LIVE
// ----------------------------------
// Step 20 carries about thirty calibrated coefficients inline: three trip
// production rates per household and per job, three deterrence coefficients,
// and three attraction-rate vectors over eleven employment and enrolment
// categories. They are declared in "EM Trip Rates" as named arrays with their
// Cube line numbers, NOT scattered through the arithmetic.
//
// They belong in a parameter table, and that is a Phase 3 job rather than a
// Phase 2 one: the model has no `.parameters` file yet, and moving them now
// would mean inventing one file's worth of it in isolation. The three
// deterrence coefficients ARE exposed as Args, because they are the
// behavioural core of the block and the most likely thing anyone recalibrates.
// ===========================================================================

Macro "ExternalModel" (Args, Result)
    RunMacro("EM Check Inputs", Args)
    RunMacro("EM Worker PA", Args)
    RunMacro("EM Worker Distribution", Args)
    RunMacro("EM IXXI Fractions", Args)
    RunMacro("EM External Trips", Args)
    RunMacro("EM External Trips Matrix", Args)
    RunMacro("EM IXXI Matrix Text", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// S-21. The external model cannot run without `?_ixxi.dbf`, and the delivery
// has one for 2035 and 2050 only. The 2020 scenario -- which is the
// validation reference -- has none anywhere. This fails here, naming the
// file, rather than producing a plausible all-zero external demand.
// ---------------------------------------------------------------------------
Macro "EM Check Inputs" (Args)
    for f in {Args.ExternalIXXI, Args.ZonalSummary15, Args.FrictionFactors,
              Args.HwySkimH08V1, Args.HwySkimMd5V1} do
        if GetFileInfo(f) = null
            then Throw("ExternalModel: required input not found: " + String(f) +
                       ". The 2020 delivery contains no ixxi table (S-21); " +
                       "the external model cannot run without one.")
    end
    if GetFileInfo(Args.Links) = null
        then Throw("ExternalModel: the working network is missing: " +
                   String(Args.Links))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 17, lines 1471-1494. Workers by where they live and by where they
// work, over the full zone system including the gateways.
//
//     p[1] = zi.1.empres + zi.2.hbwxi/1.7
//     a[1] = zi.1.emptot + zi.1.univenr + zi.2.hbwix/1.7
//
// A gateway has no residents and no jobs of its own, so its production is
// entirely the external-to-internal commuters it stands for, and its
// attraction entirely the internal-to-external ones. Dividing by 1.7 turns
// home-based-work TRIPS, which is how the gateway table codes them, into
// WORKERS, which is what the gravity model in step 18 distributes. Step 21
// multiplies the same factor back out.
//
// University enrolment is added to the attraction side and not to the
// production side, so a student commuting in from outside the region is
// counted as a destination but never as an origin. Carried as coded.
//
// Cube's `phase=adjust` then scales the attractions to the production total:
//
//     a[1] = a[1] * p[1][0] / a[1][0]
//
// `[0]` is Cube's total-over-all-zones subscript. This is what makes the
// doubly-constrained gravity run in step 18 legal, since that requires both
// marginals to carry the same grand total.
//
// The two column names for one column are worth noting: step 17 calls column
// 6 of the zonal summary `univenr` and step 20 calls it `stuuni`. It is
// university enrolment either way, and the converted table names it `STUUNI`.
// Reading by NAME rather than by position is what U-04 bought.
// ---------------------------------------------------------------------------
Macro "EM Worker PA" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    n = zone_ids.length

    zsum = CreateObject("Table", {FileName: Args.ZonalSummary15})
    RunMacro("EM Require Fields", zsum, {"TAZ", "WKRS", "EMPTOT", "STUUNI"},
             "the zonal summary")
    v_z = RunMacro("EM Frame By Zone", zone_ids, zsum.TAZ,
                   {zsum.WKRS, zsum.EMPTOT, zsum.STUUNI})

    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("EM Require Fields", ixxi, {"Z", "HBWIX", "HBWXI"},
             "the gateway table")
    v_x = RunMacro("EM Frame By Zone", zone_ids, ixxi.Z,
                   {ixxi.HBWIX, ixxi.HBWXI})

    f = Args.HBWTripsPerWorker
    v_p = v_z[1] + v_x[2] / f
    v_a = v_z[2] + v_z[3] + v_x[1] / f

    tot_p = v_p.Sum()
    tot_a = v_a.Sum()
    if tot_a <= 0
        then Throw("EM Worker PA: total attractions are zero, so the " +
                   "balance to the production total cannot be applied.")
    v_a = v_a * (tot_p / tot_a)

    // Cube writes a fixed-width text file that only steps 18 and 19 read, and
    // reads it back by COLUMN POSITION. Both ends are ours, so it is a named
    // table instead. U-10.
    out = CreateObject("Table", {Fields: {
        {FieldName: "TAZ", Type: "Integer", Description: "Zone"},
        {FieldName: "P1", Type: "Real", Decimals: 4,
         Description: "Workers living here, gateways carry XI commuters"},
        {FieldName: "A1", Type: "Real", Decimals: 4,
         Description: "Jobs and university places here, balanced to P1"}}})
    out.AddRows({EmptyRows: n})
    out.TAZ = zone_ids
    out.P1 = v_p
    out.A1 = v_a
    out.Export({FileName: Args.WorkPA})

    AppendToLogFile(0, "EM Worker PA: " + String(tot_p) + " workers, " +
                       "attractions balanced by " + String(tot_p / tot_a))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 18, lines 1498-1538. The worker-workplace gravity model, doubly
// constrained. The units are WORKERS, not trips, which is what the block's own
// comment says and what step 21 undoes.
//
// THE IMPEDANCE, Cube lines 1519-1532
// ------------------------------------
//     tti = max(1, zi.2.termtime[i])
//     if (tti > 100) tti = tti*0.01
//     ... same for ttj ...
//     if (i<=30 && j<=30)  mw[8] = 32767      ; suppress thru trips
//     else                 mw[8] = mi.1.1 + tti + ttj
//
// Terminal time is coded per gateway in the ixxi table, as an integer, and
// the rescale exists because the author was not sure of the units: a value
// above 100 is taken to be hundredths of a minute. Measured on the delivered
// 2035 table, every coded terminal time is between 5 and 30, so the rescale
// never fires. It is carried because the next scenario's table could code
// hundredths and the guard is the source's.
//
// The floor of 1 minute applies to every zone, including the internal ones
// that have no gateway record and therefore read zero. So an internal-to-
// internal cell carries two minutes of terminal time it did not earn. That is
// what the source computes.
//
// 32767 on a gateway-to-gateway cell is the through-trip barrier. It lands far
// outside the friction table's 1-to-200 range, so the friction factor is zero
// and the cell receives nothing.
// ---------------------------------------------------------------------------
Macro "EM Worker Distribution" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax

    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("EM Require Fields", ixxi, {"Z", "TERMTIME"}, "the gateway table")
    v_t = RunMacro("EM Frame By Zone", zone_ids, ixxi.Z, {ixxi.TERMTIME})
    v_tt = v_t[1]
    v_tt = if v_tt > 100 then v_tt * 0.01 else v_tt
    v_tt = if v_tt < 1 then 1 else v_tt

    // A gateway marker, 1 on zones 1 to 30 and 0 elsewhere, so the
    // through-trip barrier can be applied as arithmetic rather than as a test
    // on the zone number.
    v_ext = Vector(n, "Double", {{"Constant", 0}})
    for z = 1 to n do
        if zone_ids[z] <= ext_max then v_ext[z] = 1
    end

    // A default vector broadcasts along the DESTINATION dimension; setting
    // `rowbased` false puts it on the ORIGIN. Both are needed here, because
    // the impedance carries an origin terminal time and a destination one.
    v_tt_o = CopyVector(v_tt)
    v_tt_o.rowbased = false
    v_ext_o = CopyVector(v_ext)
    v_ext_o.rowbased = false

    work = Args.DemandFolder + "\\_work_workerimp.mtx"
    m = RunMacro("EM New Matrix", work, zone_ids,
                 {"Impedance", "Friction"}, "Worker distribution working")

    skim = CreateObject("Matrix", Args.HwySkimH08V1)
    core = RunMacro("EM Time Core", skim)
    m.Impedance := skim.(core) + v_tt_o + v_tt
    m.Impedance := if (v_ext_o * v_ext) = 1 then 32767 else m.Impedance
    skim = null

    // Column 2 of the table is the home-based-work factor.
    RunMacro("EM Friction Matrix", Args, m, "Impedance", "Friction", 2)

    pa = CreateObject("Table", {FileName: Args.WorkPA})
    if GetFileInfo(Args.WorkerGravityDist) <> null
        then DeleteFile(Args.WorkerGravityDist)

    obj = CreateObject("Distribution.Gravity")
    obj.AddDatasource({TableName: Args.WorkPA})
    obj.OutputMatrix({MatrixFile: Args.WorkerGravityDist,
                      MatrixLabel: "Workers",
                      Compression: "true",
                      ColumnMajor: "false"})
    obj.ResetPurposes()
    obj.AddPurpose({Name: "Workers",
                    Production: "P1",
                    Attraction: "A1",
                    ConstraintType: "Doubly",
                    // S-20. Cube's `MAXITERS=25 MAXRMSE=10` is 25 iterations
                    // or a root-mean-square error of 10 trips against the
                    // desired attractions, whichever comes first. The
                    // iteration cap converts; the RMSE criterion does not.
                    Iterations: Args.GravityIterations,
                    Convergence: Args.GravityConvergence,
                    ImpedanceMatrix: {MatrixFile: work, Matrix: "Impedance"},
                    FFMatrix: {MatrixFile: work, Matrix: "Friction"}})
    obj.Run()
    r = obj.GetResult()
    if r = null
        then Throw("EM Worker Distribution: the gravity model returned no " +
                   "result. Both marginals must carry the same grand total, " +
                   "which step 17's balance is what supplies.")

    m = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube's friction lookup, evaluated onto a matrix.
//
//     LOOKUP FAIL=999999,0,0 LIST=N, FILE=..\input\sacfftpp.txt, NAME=FF,
//            LOOKUP[1]=1, RESULT=2, INTERPOLATE=Y, SETUPPER=N
//
// Column 1 is the impedance in whole minutes, 1 through 200; column 2 is the
// home-based-work factor. The other seven columns belong to the other
// purposes and are read by the airport and commercial vehicle models.
//
// `INTERPOLATE=Y` blends the two bracketing rows, and that is the whole reason
// this macro exists rather than a `Table:` option -- see the file header.
// `SETUPPER=N` with `FAIL[2]=0` means an impedance above 200 gets a factor of
// zero rather than the top row's, so a distant pair receives nothing.
//
// One pass per interval, accumulating into the friction core. Cells outside
// the table's range are matched by no interval and stay at zero, which is
// also what `LOSRANGE=1-200` does to them.
// ---------------------------------------------------------------------------
Macro "EM Friction Matrix" (Args, m, imp_core, ff_core, ff_column)
    tbl = RunMacro("EM Read Friction Table", Args, ff_column)
    keys = tbl.Keys
    vals = tbl.Values
    n = tbl.Count
    if n < 2
        then Throw("EM Friction Matrix: the friction table parsed to " +
                   String(n) + " rows.")

    m.(ff_core) := 0
    for k = 1 to n - 1 do
        t0 = keys[k]
        t1 = keys[k + 1]
        f0 = vals[k]
        f1 = vals[k + 1]
        slope = (f1 - f0) / (t1 - t0)
        // The last interval closes on its upper bound so the final row is
        // reachable; every earlier one is half open, so no cell is counted
        // twice.
        if k = n - 1
            then m.(ff_core) := m.(ff_core) +
                 if (m.(imp_core) >= t0 and m.(imp_core) <= t1)
                 then f0 + slope * (m.(imp_core) - t0) else 0
            else m.(ff_core) := m.(ff_core) +
                 if (m.(imp_core) >= t0 and m.(imp_core) < t1)
                 then f0 + slope * (m.(imp_core) - t0) else 0
    end

    AppendToLogFile(0, "EM Friction Matrix: " + String(n) + " rows, keys " +
                       String(keys[1]) + " to " + String(keys[n]))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `sacfftpp.txt`, parsed rather than opened as a table: its first two lines
// are Cube `;` comments, which a table open would take for data and for a
// header. 200 data rows, whitespace separated.
// ---------------------------------------------------------------------------
Macro "EM Read Friction Table" (Args, ff_column)
    max_rows = 400
    dim keys[max_rows]
    dim vals[max_rows]
    count = 0

    fh = OpenFile(Args.FrictionFactors, "r")
    while not FileAtEOF(fh) do
        line = ReadLine(fh)
        parts = null
        if line <> null then parts = ParseString(line, " \t")
        if parts <> null and parts.length >= ff_column then do
            if Left(parts[1], 1) <> ";" then do
                if count >= max_rows then do
                    CloseFile(fh)
                    Throw("EM Read Friction Table: more than " +
                          String(max_rows) + " rows in " +
                          String(Args.FrictionFactors))
                end
                count = count + 1
                keys[count] = s2r(parts[1])
                vals[count] = s2r(parts[ff_column])
            end
        end
    end
    CloseFile(fh)

    out = null
    out.Keys = keys
    out.Values = vals
    out.Count = count
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Cube step 19, lines 1542-1574. The two shares DaySim needs.
//
//     jloop j=1,30
//         ixworkers = ixworkers + mw[1]       ; mw[1] = mi.1.1
//         xiworkers = xiworkers + mw[2]       ; mw[2] = mi.1.1.t
//     endjloop
//     ixfrac = min(0.9, ixworkers / zi.1.P1[i])     if P1 > 0, else 0
//     xifrac = min(0.9, xiworkers / zi.1.A1[i])     if A1 > 0, else 0
//
// Row i of the workers matrix is workers who LIVE in zone i, by workplace, so
// summing its first thirty columns gives the residents of i who work outside
// the region. Row i of the TRANSPOSE is workers who WORK in zone i, by
// residence, so the same sum gives the jobs in i held from outside. Hence one
// row-sum and one column-sum over the gateway columns and rows respectively,
// which is how they are taken here.
//
// The 0.9 cap is the source's, and it binds: a zone whose entire workforce
// commutes out would otherwise hand DaySim a fraction of 1.0 and leave it no
// internal workers to locate. Carried, and the number of zones it clips is
// logged, because a run where it clips many zones is telling you something
// about the gravity model rather than about the region.
//
// The file is written for zones ABOVE 30 only. DaySim reads it with
// `IxxiDelimiter=32` and `IxxiFirstLineIsHeader=false`, positionally, and its
// reader drops empty fields -- so every line carries three values and no
// blanks, and there is no header.
//
// I-21. Cube sets `ixworkers = 0` and `xiworkers = 0` before the loop. All
// variables are already zeroed at the start of each I-loop pass, so the two
// statements are redundant. They are correct and harmless, and they are not
// reproduced as anything because a vectorized sum has nothing to zero.
// ---------------------------------------------------------------------------
Macro "EM IXXI Fractions" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax

    gateways = null
    for z = 1 to n do
        if zone_ids[z] <= ext_max then gateways = gateways + {zone_ids[z]}
    end
    if gateways = null
        then Throw("EM IXXI Fractions: no zone id is at or below " +
                   String(ext_max) + ", so there are no gateways.")

    // Two Matrix objects rather than one, so neither has to restore an index
    // it changed. Each carries its own index state; the "Gateways" index
    // itself is written into the file by the first and read by the second.
    m1 = CreateObject("Matrix", Args.WorkerGravityDist)
    names = m1.GetCoreNames()
    core = names[1]
    existing = m1.GetIndexNames()
    if ArrayPosition(existing, {"Gateways"}, ) > 0
        then m1.DeleteMatrixIndex("Gateways")
    m1.AddIndexFromIDs("Gateways", {List: gateways})

    // Sum over the gateway COLUMNS: workers living in each zone who work
    // outside the region.
    m1.SetColIndex("Gateways")
    v_ix = m1.GetVector({Core: core, Marginal: "Row Sum"})
    m1 = null

    // Sum over the gateway ROWS: jobs in each zone held from outside.
    m2 = CreateObject("Matrix", Args.WorkerGravityDist)
    m2.SetRowIndex("Gateways")
    v_xi = m2.GetVector({Core: core, Marginal: "Column Sum"})
    m2 = null

    // A column-sum marginal comes back column oriented, and the two are
    // combined element by element below rather than with `+`, because mixing
    // orientations in vector arithmetic is a runtime error.
    pa = CreateObject("Table", {FileName: Args.WorkPA})
    v_pa = RunMacro("EM Frame By Zone", zone_ids, pa.TAZ, {pa.P1, pa.A1})
    v_p = v_pa[1]
    v_a = v_pa[2]

    cap = Args.IXXIFractionCap
    clipped = 0
    written = 0

    fh = OpenFile(Args.WorkerIXXIFractions, "w")
    for z = 1 to n do
        id = zone_ids[z]
        if id <= ext_max then continue

        ixfrac = 0
        xifrac = 0
        if nz(v_p[z]) > 0 then ixfrac = nz(v_ix[z]) / v_p[z]
        if nz(v_a[z]) > 0 then xifrac = nz(v_xi[z]) / v_a[z]
        if ixfrac > cap then do
            ixfrac = cap
            clipped = clipped + 1
        end
        if xifrac > cap then do
            xifrac = cap
            clipped = clipped + 1
        end

        WriteLine(fh, String(r2i(id)) + " " + Format(ixfrac, "*.000") + " " +
                      Format(xifrac, "*.000"))
        written = written + 1
    end
    CloseFile(fh)

    AppendToLogFile(0, "EM IXXI Fractions: " + String(written) +
                       " internal zones written, " + String(clipped) +
                       " fractions clipped at " + String(cap))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 20, lines 1578-1705. External non-work trips: a singly-constrained
// distribution, run once per purpose and direction, six matrices in all.
//
// The gateway is ALWAYS the I zone and the internal zone always the J zone,
// in both directions, so an IX matrix here is stored transposed relative to
// how it will be assigned. Step 21 is where that is undone.
//
// The size term is the INTERNAL zone's rate and the control total is the
// GATEWAY's coded total, and the two cross over between directions:
//
//   IX (internal to external) is produced internally, so it uses the internal
//   PRODUCTION rate as its size term, and is controlled to the gateway's
//   ATTRACTION total.
//   XI is the mirror: the internal ATTRACTION rate, controlled to the
//   gateway's PRODUCTION total.
//
// That crossover reads like a transposition error and is not one.
//
// Deterrence is `exp(coefficient * half the round-trip time)`, and the
// round trip is the midday skim plus its own transpose. The three
// coefficients are `Args.DeterrenceP*`.
//
// THE GATE ON THE WHOLE BLOCK IS NOT REPRODUCED, AND DOES NOT NEED TO BE
// -----------------------------------------------------------------------
// Cube wraps everything below the size terms in
//
//     if (zi.1.pbprod + zi.1.pbattr + ... + zi.1.srattr > 0)   ;if I is a
//                                                              ;gateway with trips
//
// so a row that is not a gateway, or a gateway with nothing coded, never has
// its working matrices assigned. Whether Cube then writes zeros or the
// previous row's values for that row is not stated anywhere in Bentley's
// documentation, and it would matter a great deal: step 21 reads every row of
// this matrix, including the internal ones, and feeds the result to
// assignment.
//
// The conversion does not depend on the answer. The row factor is
// `gateway total / row sum`, and a row whose gateway total is zero therefore
// factors to zero whether or not it was ever assigned. Applying the factor to
// every row unconditionally gives the same result as Cube's gate under either
// reading, so the ungated form is used and the question does not arise.
// ---------------------------------------------------------------------------
Macro "EM External Trips" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    rates = RunMacro("EM Trip Rates", Args)
    cores = {"ixpb", "xipb", "ixsh", "xish", "ixsr", "xisr"}

    zsum = CreateObject("Table", {FileName: Args.ZonalSummary15})
    need = {"TAZ", "TOTHH", "EMPTOT", "STUGRD", "STUHGH", "STUUNI", "EMPEDU",
            "EMPFOO", "EMPGOV", "EMPIND", "EMPMED", "EMPOFC", "EMPRET",
            "EMPSVC", "EMPOTH"}
    RunMacro("EM Require Fields", zsum, need, "the zonal summary")

    cols = null
    for f in need do
        if f <> "TAZ" then cols = cols + {zsum.(f)}
    end
    v = RunMacro("EM Frame By Zone", zone_ids, zsum.TAZ, cols)
    z = null
    for i = 2 to need.length do
        z.(need[i]) = v[i - 1]
    end

    // Cube lines 1614-1616. Production rates per household and per job.
    v_size = null
    v_size.ixpb = rates.PBProdHH * z.TOTHH + rates.PBProdEmp * z.EMPTOT
    v_size.ixsh = rates.SHProdHH * z.TOTHH + rates.SHProdEmp * z.EMPTOT
    v_size.ixsr = rates.SRProdHH * z.TOTHH + rates.SRProdEmp * z.EMPTOT

    // Cube lines 1619-1650. Attraction rates over eleven categories.
    v_size.xipb = RunMacro("EM Weighted Sum", z, rates.PBAttr)
    v_size.xish = RunMacro("EM Weighted Sum", z, rates.SHAttr)
    v_size.xisr = RunMacro("EM Weighted Sum", z, rates.SRAttr)

    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("EM Require Fields", ixxi,
             {"Z", "PBPROD", "PBATTR", "SHPROD", "SHATTR", "SRPROD", "SRATTR"},
             "the gateway table")
    g = RunMacro("EM Frame By Zone", zone_ids, ixxi.Z,
                 {ixxi.PBATTR, ixxi.PBPROD, ixxi.SHATTR, ixxi.SHPROD,
                  ixxi.SRATTR, ixxi.SRPROD})

    if GetFileInfo(Args.TripsExternal1) <> null
        then DeleteFile(Args.TripsExternal1)
    m = RunMacro("EM New Matrix", Args.TripsExternal1, zone_ids, cores,
                 "External non-work trips, gateway as origin")

    skim = CreateObject("Matrix", Args.HwySkimMd5V1)
    score = RunMacro("EM Time Core", skim)
    tskim = skim.Transpose({OutputFile: Args.DemandFolder + "\\_work_md5t.mtx",
                            Cores: {score}})
    coef = {Args.DeterrencePB, Args.DeterrencePB,
            Args.DeterrenceSH, Args.DeterrenceSH,
            Args.DeterrenceSR, Args.DeterrenceSR}

    for k = 1 to cores.length do
        c = cores[k]
        m.(c) := Exp(coef[k] * 0.5 * (skim.(score) + tskim.(score))) *
                 v_size.(c)
    end
    skim = null
    tskim = null

    // Row normalization, Cube lines 1672-1701. The control total is the
    // gateway's, so the factor is origin indexed and the vector has to be
    // turned to broadcast along the rows.
    for k = 1 to cores.length do
        c = cores[k]
        rs = m.GetVector({Core: c, Marginal: "Row Sum"})
        ctl = g[k]
        fac = Vector(zone_ids.length, "Double", {{"Constant", 0}})
        for i = 1 to zone_ids.length do
            if nz(rs[i]) > 0 then fac[i] = nz(ctl[i]) / rs[i]
        end
        fac.rowbased = false
        m.(c) := m.(c) * fac
    end

    tf = Args.DemandFolder + "\\_work_md5t.mtx"
    m = null
    if GetFileInfo(tf) <> null then DeleteFile(tf)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 21, lines 1709-1732. One production-attraction matrix per purpose,
// oriented for assignment.
//
//     if (i<=30 || j<=30)  mw[1] = mi.2.1 * 1.7    ;workers to trips
//     else                 mw[1] = 0
//     mw[2] = mi.1.1.t + mi.1.2                    ;pb
//     mw[3] = mi.1.3.t + mi.1.4                    ;sh
//     mw[4] = mi.1.5.t + mi.1.6                    ;sr
//
// The work matrix is the gravity output over the FULL zone system, so it also
// holds internal-to-internal workers that DaySim will locate itself. The
// `i<=30 || j<=30` test is what keeps only the cells with a foot outside the
// region, and 1.7 turns workers back into home-based-work trips.
//
// The transpose on each IX core is where step 20's gateway-as-origin storage
// is undone: adding the transposed IX to the untransposed XI puts both
// directions in one production-to-attraction matrix.
// ---------------------------------------------------------------------------
Macro "EM External Trips Matrix" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax

    v_ext = Vector(n, "Double", {{"Constant", 0}})
    for z = 1 to n do
        if zone_ids[z] <= ext_max then v_ext[z] = 1
    end
    v_ext_o = CopyVector(v_ext)
    v_ext_o.rowbased = false

    if GetFileInfo(Args.TripsExternal) <> null
        then DeleteFile(Args.TripsExternal)
    out = RunMacro("EM New Matrix", Args.TripsExternal, zone_ids,
                   {"xwk", "xpb", "xsh", "xsr"},
                   "External trips, production to attraction")

    wk = CreateObject("Matrix", Args.WorkerGravityDist)
    wknames = wk.GetCoreNames()
    wkcore = wknames[1]
    ext1 = CreateObject("Matrix", Args.TripsExternal1)

    // A cell qualifies when EITHER end is a gateway, which is one minus the
    // product of the two internal markers.
    out.xwk := if (1 - v_ext_o) * (1 - v_ext) = 1
               then 0
               else wk.(wkcore) * Args.HBWTripsPerWorker
    wk = null

    tf = Args.DemandFolder + "\\_work_ext1t.mtx"
    if GetFileInfo(tf) <> null then DeleteFile(tf)
    t1 = ext1.Transpose({OutputFile: tf, Cores: {"ixpb", "ixsh", "ixsr"}})

    out.xpb := t1.ixpb + ext1.xipb
    out.xsh := t1.ixsh + ext1.xish
    out.xsr := t1.ixsr + ext1.xisr

    ext1 = null
    t1 = null
    out = null
    if GetFileInfo(tf) <> null then DeleteFile(tf)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 22, lines 1736-1774. Ten values per gateway-to-internal pair,
// written as a text matrix.
//
// I-22. The block's comment says "for DaySim", and the delivered DaySim
// configuration names no such input: `IxxiPath` points at
// `worker_ixxifractions.dat`, which step 19 writes, and nothing else in this
// deck or in either auxiliary script reads `ixximat.txt`. It is reproduced
// because it is the only place the model states the IX and XI split by purpose,
// which is worth having in front of a modeller.
//
// The one piece of arithmetic that is not a copy is the student split, Cube
// lines 1756-1762. Incoming workers are divided between workers and college
// students in proportion to the destination zone's employment and university
// enrolment, and the incoming direction only: the comment records the
// assumption that nobody commutes OUT of the region to attend college.
//
// The 0.00001 added to the denominator keeps a zone with neither jobs nor
// enrolment from dividing by zero, and the `max(0, min(...))` around the
// result is the source's own guard against the rounding that follows.
//
// THE COLUMN-ALIGNMENT GUARD, Cube lines 1764-1769
// -------------------------------------------------
//     mw[11] = mw[1]+...+mw[10]
//     if (mw[11]>0)
//         mw[1]  = max(mw[1],  0.00001)
//         mw[10] = max(mw[10], 0.00001)
//     endif
//
// Cube's text matrix writer compresses runs of zeros: it stops writing and
// starts a new record at the next non-zero cell, which shifts every later
// field left. Forcing the FIRST and LAST of the ten values to be non-zero
// stops that happening on a row that carries any data at all. The converted
// writer emits all ten fields unconditionally and has no such behaviour, so
// the guard defends nothing here -- but it CHANGES TWO VALUES, turning a zero
// into 0.00001, so it is reproduced rather than dropped.
// ---------------------------------------------------------------------------
Macro "EM IXXI Matrix Text" (Args)
    zone_ids = RunMacro("EM Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax
    floor = Args.IXXIWriteFloor

    zsum = CreateObject("Table", {FileName: Args.ZonalSummary15})
    RunMacro("EM Require Fields", zsum, {"TAZ", "STUUNI", "EMPTOT"},
             "the zonal summary")
    v_z = RunMacro("EM Frame By Zone", zone_ids, zsum.TAZ,
                   {zsum.STUUNI, zsum.EMPTOT})
    v_uni = v_z[1]
    v_emp = v_z[2]

    wk = CreateObject("Matrix", Args.WorkerGravityDist)
    wknames = wk.GetCoreNames()
    wkcore = wknames[1]
    tf = Args.DemandFolder + "\\_work_wkt.mtx"
    if GetFileInfo(tf) <> null then DeleteFile(tf)
    twk = wk.Transpose({OutputFile: tf, Cores: {wkcore}})
    ext1 = CreateObject("Matrix", Args.TripsExternal1)

    fh = OpenFile(Args.IXXIMatrixText, "w")
    rows = 0
    for z = 1 to n do
        id = zone_ids[z]
        if id > ext_max then continue

        // Cube's mw[1] and mw[2]: workers IX is the transpose, workers XI is
        // the matrix as stored.
        v1 = twk.GetVector({Core: wkcore, Row: id})
        v2 = wk.GetVector({Core: wkcore, Row: id})
        v3 = ext1.GetVector({Core: "ixpb", Row: id})
        v4 = ext1.GetVector({Core: "xipb", Row: id})
        v5 = ext1.GetVector({Core: "ixsh", Row: id})
        v6 = ext1.GetVector({Core: "xish", Row: id})
        v7 = ext1.GetVector({Core: "ixsr", Row: id})
        v8 = ext1.GetVector({Core: "xisr", Row: id})

        for j = 1 to n do
            w_ix = nz(v1[j])
            w_xi = nz(v2[j])
            pb_ix = nz(v3[j])
            pb_xi = nz(v4[j])
            sh_ix = nz(v5[j])
            sh_xi = nz(v6[j])
            sr_ix = nz(v7[j])
            sr_xi = nz(v8[j])

            // No college out-commuters, by assumption.
            stu_ix = 0
            stu_xi = w_xi * v_uni[j] / (v_emp[j] + v_uni[j] + 0.00001)
            if stu_xi < 0 then stu_xi = 0
            if stu_xi > w_xi then stu_xi = w_xi
            w_xi = w_xi - stu_xi

            total = w_ix + w_xi + pb_ix + pb_xi + sh_ix + sh_xi +
                    sr_ix + sr_xi + stu_ix + stu_xi
            if total > 0 then do
                if w_ix < floor then w_ix = floor
                if stu_xi < floor then stu_xi = floor
            end

            WriteArraySeparated(fh,
                {r2i(id), r2i(zone_ids[j]), w_ix, w_xi, pb_ix, pb_xi,
                 sh_ix, sh_xi, sr_ix, sr_xi, stu_ix, stu_xi}, " ", )
            rows = rows + 1
        end
    end
    CloseFile(fh)

    wk = null
    twk = null
    ext1 = null
    if GetFileInfo(tf) <> null then DeleteFile(tf)

    AppendToLogFile(0, "EM IXXI Matrix Text: " + String(rows) + " rows")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The calibrated numbers of step 20, Cube lines 1614-1650, in one place.
//
// The three production rates are per household and per job. The attraction
// rates are per unit of each employment or enrolment category, and each
// vector is normalized so its largest category is 1.0, which is why one
// entry in each is exactly 1: medical for personal business, retail for
// shopping, services for social and recreation.
//
// These belong in a parameter table rather than in code. They are here
// because Phase 2 has no `.parameters` file to put them in yet; moving them
// is a Phase 3 task and is recorded in TODO.md.
// ---------------------------------------------------------------------------
Macro "EM Trip Rates" (Args)
    r = null

    // Cube lines 1614-1616.
    r.PBProdHH = 0.76
    r.PBProdEmp = 0.20
    r.SHProdHH = 0.88
    r.SHProdEmp = 0.18
    r.SRProdHH = 1.01
    r.SRProdEmp = 0.21

    // Cube lines 1619-1630. Personal business.
    pb = null
    pb.EMPEDU = 0.26
    pb.EMPFOO = 0.107
    pb.EMPGOV = 0.286
    pb.EMPOFC = 0.324
    pb.EMPRET = 0.244
    pb.EMPSVC = 0.538
    pb.EMPMED = 1
    pb.EMPIND = 0.063
    pb.TOTHH = 0.035
    pb.STUGRD = 0.113
    pb.STUHGH = 0.113
    r.PBAttr = pb

    // Cube lines 1632-1636. Shopping.
    sh = null
    sh.EMPFOO = 0.136
    sh.EMPOFC = 0.022
    sh.EMPRET = 1
    sh.EMPSVC = 0.088
    r.SHAttr = sh

    // Cube lines 1638-1650. Social and recreation.
    sr = null
    sr.EMPEDU = 0.213
    sr.EMPFOO = 0.351
    sr.EMPGOV = 0.112
    sr.EMPOFC = 0.146
    sr.EMPOTH = 0.095
    sr.EMPRET = 0.142
    sr.EMPSVC = 1
    sr.EMPMED = 0.467
    sr.TOTHH = 0.092
    sr.STUUNI = 0.266
    sr.STUGRD = 0.173
    sr.STUHGH = 0.173
    r.SRAttr = sr

    Return(r)
endMacro


// A weighted sum of the framed zonal vectors, one term per named rate.
Macro "EM Weighted Sum" (z, rates)
    out = null
    for i = 1 to rates.length do
        pair = rates[i]
        name = pair[1]
        coef = pair[2]
        term = coef * z.(name)
        if out = null then out = term else out = out + term
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// A new matrix over the full zone set, cores zeroed.
//
// Row major, because these matrices reach `Network.Assignment` through step
// 47 and a column-major demand matrix fails there.
// ---------------------------------------------------------------------------
Macro "EM New Matrix" (path, zone_ids, cores, label)
    obj = CreateObject("Matrix", {Empty: TRUE})
    obj.CreateFromArrays({
        RowIDs: V2A(zone_ids),
        ColIDs: V2A(zone_ids),
        MatrixNames: cores,
        RowIndexName: "Origin",
        ColIndexName: "Destination",
        NewMatrixInfo: {FileName: path,
                        MatrixLabel: label,
                        DataType: "Double",
                        Compressed: 1,
                        ColumnMajor: 0}})
    m = CreateObject("Matrix", path)
    for c in cores do
        m.(c) := 0
    end
    Return(m)
endMacro


// ---------------------------------------------------------------------------
// The time core of an auto skim. `HighwaySkimming.rsc` names it, and this
// macro exists so that a rename there fails HERE with a message rather than
// silently minimizing on the wrong quantity.
// ---------------------------------------------------------------------------
Macro "EM Time Core" (m)
    names = m.GetCoreNames()
    for want in {"Time", "CongTime", "TravelTime"} do
        if ArrayPosition(names, {want}, ) > 0 then Return(want)
    end
    Throw("EM Time Core: the auto skim carries no time core. Looked for " +
          "Time, CongTime and TravelTime; it has " + String(names.length) +
          " cores, the first being " + String(names[1]) + ".")
endMacro


Macro "EM Require Fields" (tbl, fields, what)
    have = tbl.GetFieldNames()
    for f in fields do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("ExternalModel: " + what + " has no '" + f +
                       "' column.")
    end
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The zone ids: the centroid nodes of the working network, which is where
// Cube's `log var=_zones` comes from and what the token network run at line
// 1465 exists to fetch.
// ---------------------------------------------------------------------------
Macro "EM Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids", Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("EM Zone IDs: the network has no centroid nodes.")
    ids = SortVector(nodes.ID)
    nodes.ChangeSet()
    Return(ids)
endMacro


// ---------------------------------------------------------------------------
// A zonal table covers only the zones it has records for. Cube's zonal data
// reader returns ZERO for a zone with no record, which is what makes the
// 30-record gateway table usable as a filter over 2,315 zones. A zone with
// nothing in it must therefore come back as a zero rather than as a gap.
// ---------------------------------------------------------------------------
Macro "EM Frame By Zone" (zone_ids, keys, values)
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
