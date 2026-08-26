// ===========================================================================
// HighwaySkimming.rsc -- SACSIM23, Cube steps 8 and 9 plus the OMX export
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 692-928.
// Block map: converted_model\analysis\BLOCK_MAP.md, "HighwaySkimming.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "HighwaySkimming.rsc".
//
// WHAT IS HERE
// ------------
//   step 8   Highway skims                 "Hwy Skim Period Class"
//   step 9   Iteration progress statistics  "Hwy Skim Deltas"
//   OMX      27 CONVERTMAT calls            "Hwy Skim Export OMX"
//
// This runs INSIDE the feedback loop, 9 periods x 3 VOT classes, and each
// combination skims THREE classes (drive alone, shared ride 2, shared ride
// 3+). So one pass is 81 shortest-path runs and 27 output matrices.
//
// The impedance Cube minimizes is, per mode:
//
//     imped_da = time_1 + (tollda * ivot + AOCost * ivot)
//     imped_s2 = time_1 + (tolls2 * ivot + AOCost * ivot) / HOV2Divisor
//     imped_s3 = time_1 + (tolls3 * ivot + AOCost * ivot) / HOV3Divisor
//     AOCost   = distance * (CostPerMile + Link_UserFee)
//
// `time_1` is the PERIOD's own time field, free flow on the first feedback
// iteration and congested afterwards (U-05, and step 11 reads the same field
// to build transit background speeds). `ivot` is minutes per dollar,
// `60 / VOT`, by VOT class. Both divisors are 1.0 in the delivered deck and
// the division is applied to the COST term only, not to the time.
//
// TIME AND MONEY: `ivot` is `60 / VOT` -- MINUTES PER DOLLAR -- so the
// impedance is in minutes and the money terms are converted INTO minutes.
// That is the opposite direction from a generalized cost in dollars, and
// mixing them up scales every path by the square of the value of time.
//
// FOUR THINGS THIS STEP DOES DIFFERENTLY, AND WHY
// -----------------------------------------------
// 1. **The class exclusion is an impedance, not a link disable.** Cube
//    assigns links to groups by USECLASS and excludes groups per PATHLOAD
//    (S-15's mechanism again): drive alone cannot use groups 2 and 3, shared
//    ride 2 cannot use group 3, shared ride 3+ has no exclusion. `USECLASS`
//    is a DIRECTIONAL field, and `Network.Update.DisableLinks` removes a
//    whole link, so the exclusion is carried as a prohibitive per-direction
//    impedance and the unreachable cells are zeroed afterwards, which is
//    exactly Cube's own `noaccess=0`.
// 2. **The working fields are transient.** Cube computes `lw.AOCost`,
//    `lw.cost_*` and `lw.imped_*` inside each HIGHWAY run, so they exist
//    only for that period and VOT class. Here they are seven link fields
//    that get overwritten 27 times per feedback iteration and refreshed into
//    the period network with `Network.Update`. Do not read them off the
//    layer afterwards.
// 3. **The RAD user fee clamps, and that is D-09.** `RAD_UserFee.csv` codes
//    keys 1..99; 219 links per scenario carry `RAD = 0`, and Cube's
//    unspecified `FAIL[1]` CLAMPS to the lowest row rather than returning
//    zero. Those links therefore get RAD 1's fee factor of 2.0 where the
//    deck's own comment says the factor defaults to 1. Reproduced.
// 4. **The OMX export is not CONVERTMAT.** Cube converts a `.mat` to a
//    `.omx` in 27 separate calls; here the skim matrix is written and then
//    copied to OMX with `CopyMatrix({{"OMX", "True"}})`. What DaySim needs
//    out of that is exact and was verified live -- see the next block.
//
// THE OMX SEAM (decision D1: OMX, not the Caliper matrix reader)
// -------------------------------------------------------------
// DaySim's roster addresses every auto skim as
// `skim.auto.h07.2.omx/data/datih07_2` with `filetype=omx`, on all 1,164
// rows. Verified live 2026-08-17 by exporting a probe matrix: TransCAD's OMX
// writer produces `OMX_VERSION` 0.2, a `data` group holding one dataset PER
// CORE NAME, and a `lookup` group holding the row and column index names.
// So naming the cores as Cube names them reproduces the roster's addresses
// exactly, and the roster needs no edit.
//
// Two hard requirements come out of DaySim's own OMX reader, and both are
// implemented below:
//
//   - **The rows must be the full, ascending zone set.** DaySim reads the
//     `lookup` group ONLY when it holds exactly ONE dataset
//     (`H5G.getNumObjects(luGroup) == 1L`). TransCAD writes TWO, one per
//     dimension, so the lookup map is IGNORED and the reader falls back to
//     `mappingKey = row + 1`. That fallback is correct only if row N holds
//     zone N. Exporting all 2,315 centroids in ascending order satisfies it,
//     and the two retired zones (10 and 14) are then skipped by DaySim's own
//     zone mapping, which is what it does with them anyway. S-18.
//   - **The cores must be DOUBLE.** DaySim reads each dataset into a
//     `double[,]` buffer while passing the FILE's own datatype as the memory
//     type, and its comment says "OMX is a square matrix of doubles". A
//     float32 dataset would be misread rather than converted.
//
// The alternative -- `filetype=transcad`, reading `.mtx` through
// `CaliperMtxS.dll` -- is registered in DaySim and rejected on evidence.
// `TranscadFileSkimReader` addresses cores by NUMBER rather than name (so
// the roster's 1,164 rows would all have to change), and its zone mapping is
// COMMENTED OUT with the note "mapping doesn't seem to be needed for TransCAD
// matrices?", writing `_matrix[row][col]` by raw position. On a zone system
// with gaps -- which SACOG's is, 2,315 centroids against DaySim's 2,313
// zones -- that is silently wrong. Recorded as I-14.
// ===========================================================================

Macro "HighwaySkimming" (Args, Result)
    periods = Args.periods
    vot = {Args.VOTBreak1, Args.VOTBreak2, Args.VOTBreak3}

    RunMacro("Hwy Skim Fee Fields", Args)
    kept = 0

    for p = 1 to periods.length do
        per = periods[p]
        RunMacro("Hwy Skim Cost Fields", Args, per, p)

        for v = 1 to Args.TollClasses do
            // Cube: tolls.ivot1 = 60 / 7.25, MINUTES per dollar.
            ivot = 60.0 / vot[v]
            // BEFORE the new skim overwrites it. Cube lines 677-679, in this
            // same loop and with this same guard:
            //
            //     if (iter.i > 1)
            //         *copy skim.auto.@per@.@votcl@.mat *.old.mat
            //     endif
            //
            // Without it `Hwy Skim Deltas` has nothing to compare against and
            // skips every period and class, which is what it did on the first
            // feedback iteration that reached it: 27 of 27 skipped, and the
            // step 9 convergence report was never written on any pass.
            kept = kept + RunMacro("Hwy Skim Keep Previous", Args, per, v)
            RunMacro("Hwy Skim Period Class", Args, per, p, v, ivot)
            RunMacro("Hwy Skim Deltas", Args, per, p, v, ivot)
        end
    end

    // ONE line, not twenty-seven, and it exists because the block was
    // INVISIBLE WHEN IT WORKED. `Hwy Skim Keep Previous` logged only on its
    // nothing-to-keep path, so a reader checking whether it had run saw
    // silence, plus the PREVIOUS iteration's skip lines still sitting at the
    // tail of an accumulating log -- which reads exactly like the copy having
    // failed again. It cost a wrong conclusion on 2026-08-22. A step that is
    // silent on success cannot be told apart from a step that did not run.
    AppendToLogFile(0, "Hwy Skim Keep Previous: kept " + String(kept) +
                       " of " + String(periods.length * Args.TollClasses) +
                       " previous skims for the step 9 delta report")

    RunMacro("Hwy Skim Export OMX", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 728-738. The per-mile user fee, by the link's RAD district.
//
//     Link_UserFee = (UserFeePerMile * FeeFactor) + PeakAdj      peak periods
//                  = (UserFeePerMile * FeeFactor) + OffPeakAdj   md5, ev2, n11
//
// Two fields rather than nine, because the fee depends on the period only
// through that peak / off-peak choice.
//
// D-09 lives here. The lookup codes no `FAIL`, so Cube CLAMPS: a link whose
// RAD is below the lowest coded key gets the LOWEST ROW, not zero. 219 links
// per scenario carry RAD 0 and therefore take RAD 1's fee factor of 2.0.
// The clamp is implemented explicitly, because a join would return null here
// and null is not what Cube returns.
// ---------------------------------------------------------------------------
Macro "Hwy Skim Fee Fields" (Args)
    fee_per_mile = Args.UserFeePerMile

    tbl = CreateObject("Table", {FileName: Args.RADUserFee})
    v_rad = tbl.RAD
    v_factor = tbl.FEE_FACTOR
    v_peak = tbl.PEAK_ADJ
    v_offpeak = tbl.OFFPEAK_ADJ

    n = v_rad.length
    if n = 0 then Throw("Hwy Skim Fee Fields: the RAD user fee table is empty.")

    // A vector has no `.Min` PROPERTY -- verified live, it raises
    // `Property "Max" invalid on "vector"`. `Statistics` is the Table
    // class's own single-field summary.
    rad_min = tbl.Statistics({FieldName: "RAD", Method: "Min"})
    rad_max = tbl.Statistics({FieldName: "RAD", Method: "Max"})

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    drops = null
    fields = null
    for d in {"AB", "BA"} do
        for nm in {"FEEPK", "FEEOP"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 6,
                                Description: "Cube Link_UserFee, " +
                                             (if nm = "FEEPK" then "peak" else "off peak")}}
        end
    end
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: fields})

    // Cube reads ONE RAD per link record, `li.RAD`, so the AB value applies
    // to the link. `BA RAD` is populated on two-way links and is used for the
    // BA direction; where it is null the AB value stands in, which is what a
    // single-record Cube network would have done.
    for d in {"AB", "BA"} do
        present = if d = "AB" then null else "[BA_DISTANCE] <> null"
        for i = 1 to n do
            rad = r2i(v_rad[i])
            peak_fee = fee_per_mile * v_factor[i] + v_peak[i]
            offpeak_fee = fee_per_mile * v_factor[i] + v_offpeak[i]

            // The clamped key set: the lowest row also serves every RAD below
            // it, and the highest row every RAD above it. D-09.
            if rad = rad_min then test = "nz([" + d + "_RAD]) <= " + String(rad)
            else if rad = rad_max then test = "nz([" + d + "_RAD]) >= " + String(rad)
            else test = "nz([" + d + "_RAD]) = " + String(rad)

            if present <> null then test = test + " and " + present

            cnt = lyr.SelectByQuery({SetName: "radsel", Filter: test})
            if cnt > 0 then do
                lyr.(d + "_FEEPK") = peak_fee
                lyr.(d + "_FEEOP") = offpeak_fee
            end
            lyr.ChangeSet()
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 745-748, per period. Auto operating cost and the three
// per-mode money costs the skim reports.
//
//     AOCost  = distance * (CostPerMile + Link_UserFee)
//     cost_da = AOCost + tollda        (and s2, s3)
//
// The three cost fields are what Cube's `tollda` / `tolls2` / `tolls3` skim
// cores actually carry. Note the naming: the core Cube calls `tollda@per@_@v@`
// is `pathtrace(lw.cost_da)`, which is the toll PLUS the operating cost, and
// the core it calls `daac...` is the operating cost alone. Carried as named.
// ---------------------------------------------------------------------------
Macro "Hwy Skim Cost Fields" (Args, per, p)
    // Cube: `if ((@p@=4) | (@p@=8) | (@p@=9))` -- md5, ev2 and n11 are the
    // off-peak periods for the user fee adjustment.
    off_peak = (p = 4 or p = 8 or p = 9)
    cost_per_mile = Args.AutoCostPerMile

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    for d in {"AB", "BA"} do
        if d = "BA" then do
            n = lyr.SelectByQuery({SetName: "hasdir", Filter: "[BA_DISTANCE] <> null"})
            if n = 0 then do
                lyr.ChangeSet()
                continue
            end
        end

        dist = nz(lyr.(d + "_DISTANCE"))
        fee = if off_peak then nz(lyr.(d + "_FEEOP")) else nz(lyr.(d + "_FEEPK"))

        // PERIOD-SUFFIXED, and it has to be: the assignment reads this field
        // back one step later, per period, and an unsuffixed one would hold
        // whichever period this loop ran last. D-38.
        lyr.(d + "_" + per + "_AOCOST") = dist * (cost_per_mile + fee)
        aoc = lyr.(d + "_" + per + "_AOCOST")
        lyr.(d + "_COSTDA") = aoc + nz(lyr.(d + "_" + per + "_TOLLDA"))
        lyr.(d + "_COSTS2") = aoc + nz(lyr.(d + "_" + per + "_TOLLS2"))
        lyr.(d + "_COSTS3") = aoc + nz(lyr.(d + "_" + per + "_TOLLS3"))

        lyr.ChangeSet()
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One period and VOT class: the three impedances, the three skims, and the
// twelve-core output matrix.
// ---------------------------------------------------------------------------
Macro "Hwy Skim Period Class" (Args, per, p, v, ivot)
    net_file = Args.("HwyNet" + RunMacro("Model Period Suffix", per))
    out_file = Args.("HwySkim" + RunMacro("Model Period Suffix", per) + "V" + String(v))

    RunMacro("Hwy Skim Impedance Fields", Args, per, v, ivot)

    // The impedance fields changed on the layer; push them into the compiled
    // network, along with the period's time field, which the previous
    // iteration's assignment may have rewritten.
    u = CreateObject("Network.Update")
    u.LayerDB = Args.Links
    u.Network = net_file
    u.UpdateLinkField({Name: "Time",
                       Field: {"AB_" + per + "_TIME", "BA_" + per + "_TIME"},
                       IsTimeField: true})
    for nm in {"COSTDA", "COSTS2", "COSTS3", "IMPDA", "IMPS2", "IMPS3"} do
        u.UpdateLinkField({Name: nm, Field: {"AB_" + nm, "BA_" + nm}})
    end
    // D-38. The network field is unsuffixed, the layer field is not.
    u.UpdateLinkField({Name: "AOCOST",
                       Field: {"AB_" + per + "_AOCOST", "BA_" + per + "_AOCOST"}})
    u.Run()
    u = null

    // Cube's core order and names, MO=1-12. The period and class are IN the
    // name because the OMX dataset name is what DaySim's roster addresses.
    tag = per + "_" + String(v)
    cores = {"dati" + tag, "tollda" + tag, "dadi" + tag,
             "s2ti" + tag, "tolls2" + tag, "s2di" + tag,
             "s3ti" + tag, "tolls3" + tag, "s3di" + tag,
             "daac" + tag, "s2ac" + tag, "s3ac" + tag}

    zone_ids = RunMacro("Model Zone IDs", Args)
    obj = CreateObject("Matrix", {Empty: TRUE})
    obj.CreateFromArrays({
        // V2A, and it is not optional: CreateFromArrays takes ARRAYS and
        // rejects a vector with "Invalid inputs to method 'CreateFromArray'".
        // `Model Zone IDs` returns a VECTOR.
        RowIDs: V2A(zone_ids),
        ColIDs: V2A(zone_ids),
        MatrixNames: cores,
        RowIndexName: "RowZoneIndex",
        ColIndexName: "ColumnZoneIndex",
        // Double, because DaySim's OMX reader reads every dataset into a
        // double buffer. See the header block.
        NewMatrixInfo: {FileName: out_file, MatrixLabel: "auto skim " + tag,
                        DataType: "Double", Compressed: 1, ColumnMajor: 0}})

    out = CreateObject("Matrix", out_file)

    // {impedance field, time core, cost core, distance core, aocost core}
    classes = {{"IMPDA", 1, 2, 3, 10, "COSTDA"},
               {"IMPS2", 4, 5, 6, 11, "COSTS2"},
               {"IMPS3", 7, 8, 9, 12, "COSTS3"}}

    for c = 1 to classes.length do
        spec = classes[c]
        tmp_file = Args.SkimFolder + "\\_work_skim_" + spec[1] + ".mtx"

        sk = CreateObject("Network.Skims")
        sk.Network = net_file
        sk.LayerDB = Args.Links
        sk.Origins = "[Zone Centroid] = 'Y'"
        sk.Destinations = "[Zone Centroid] = 'Y'"
        sk.Minimize = spec[1]
        sk.AddSkimField({"Time", "All"})
        sk.AddSkimField({spec[6], "All"})
        sk.AddSkimField({"Distance", "All"})
        sk.AddSkimField({"AOCOST", "All"})
        sk.OutputMatrix({MatrixFile: tmp_file, Matrix: "work"})
        ok = sk.Run()
        if !ok
            then Throw("Hwy Skim Period Class: the " + spec[1] + " skim failed for " +
                       per + " class " + String(v) + ".")
        sk = null

        src = CreateObject("Matrix", tmp_file)

        // Cube's `noaccess=0`: a pair the class cannot reach reports zero on
        // every core. Here it is a pair whose minimized impedance came back
        // prohibitive, which is how the per-direction class exclusion is
        // carried (see the header block).
        reach = src.(spec[1])
        out.(cores[spec[2]]) := if reach >= 100000 then 0 else src.[Time (Skim)]
        out.(cores[spec[3]]) := if reach >= 100000 then 0 else src.(spec[6] + " (Skim)")
        out.(cores[spec[4]]) := if reach >= 100000 then 0 else src.[Distance (Skim)]
        out.(cores[spec[5]]) := if reach >= 100000 then 0 else src.[AOCOST (Skim)]

        // `reach` is a matrix CURRENCY into tmp_file, not a copy of its
        // values, so it holds the file open exactly as `src` does. Releasing
        // only `src` leaves the file locked and the delete fails with
        // "this matrix file is currently in use by the program" -- which then
        // breaks the NEXT period as well, because every class reuses the same
        // work-file name. Release the currency first, then the object.
        reach = null
        src = null
        DeleteFile(tmp_file)
    end

    // Cube lines 780-793: intrazonals on the TIME and DISTANCE cores only,
    // as the nearest neighbour halved. The cost and operating-cost cores
    // (2, 5, 8, 10, 11, 12) are deliberately left at zero on the diagonal,
    // which is what Cube does.
    //
    // CORRECTED 2026-08-23 by the Phase 6 semantic review. This call carried
    // the PRE-RETRACTION S-14 form: `Neighbours`, the British spelling, which
    // is not a property of the class and so was a SILENT NO-OP leaving the
    // neighbour count at an undocumented class default; and no `MinimumValue`
    // or `MaximumValue`, so Cube's own `lowest(core, 1, 0.005, 10000)` floor
    // and ceiling were dropped. S-14 was retracted on 2026-08-19 and the
    // corrected form went into `Initialization.rsc` and
    // `BikeAndDailyVolume.rsc`; this file runs the same call 162 times per
    // feedback iteration and was missed.
    //
    // No number moves on mtp_2035: measured across four period-class skims and
    // all six filled cores, the smallest off-diagonal candidate is 0.51 min
    // and 0.17 mi against a floor of 0.005, and the largest value anywhere is
    // 210 min against a ceiling of 10000, so neither bound binds. The 2020 and
    // 2050 networks are unmeasured, which is exactly what S-14 warns about.
    for i in {1, 3, 4, 6, 7, 9} do
        iz = CreateObject("Distribution.Intrazonal")
        iz.SetMatrix({MatrixFile: out_file, Matrix: cores[i]})
        iz.OperationType = "Replace"
        iz.TreatMissingAsZero = false
        iz.Neighbors = 1
        iz.Factor = 0.5
        iz.MinimumValue = Args.IntrazonalFloor
        iz.MaximumValue = Args.IntrazonalCeiling
        ok = iz.Run()
        if !ok
            then Throw("Hwy Skim Period Class: the intrazonal fill failed on core " +
                       cores[i] + ".")
    end

    // CUBE'S ZEROS, RESTORED AT THE POINT CUBE HAS THEM. Also 2026-08-23, and
    // this one moves a reported number.
    //
    // The intrazonal fill above covers six of the twelve cores, so the three
    // cost and three toll cores carry NULL on the diagonal (S-18's third
    // finding measured it: 6 cores, 600 cells each). Cube's matrices are
    // zero-initialised and every `PATHLOAD` codes `noaccess=0`, so Cube has a
    // ZERO there, not a missing value.
    //
    // `Hwy Skim Deltas` reads this matrix, and null propagates through its
    // whole `:=` chain -- so every intrazonal cell dropped out of `VxT`,
    // `AbsDiff` and `SSq` while the intrazonal TRIPS stayed in `TotTrips`.
    // Cube divides (off-diagonal + diagonal) by (off-diagonal + diagonal);
    // that divided (off-diagonal) by (off-diagonal + diagonal), so `ATL`,
    // `AvgAbs` and `RMS` in `skimdeltas.txt` were all biased low.
    //
    // Zeroing here rather than in `Hwy Skim Export OMX` puts it where Cube's
    // zeros already are, which also means the external, airport and auxiliary
    // steps read a zero where Cube reads a zero. The export's own call becomes
    // a no-op and is left in place.
    RunMacro("Model Zero Nulls", out)

    out = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 740-754. The three impedances, and the class exclusion.
//
// Cube's link groups, from USECLASS:
//     group 1  USECLASS 0   general purpose
//     group 2  USECLASS 2   HOV2+
//     group 3  USECLASS 3   HOV3+
//     group 4  USECLASS 4   3+ axle commercial, which is what an off-peak
//                           period's HOV lanes become (Cube step 1)
// and the exclusions: drive alone EXCLUDEGRP=2,3; shared ride 2
// EXCLUDEGRP=3; shared ride 3+ none. USECLASS 1 is in NO group, so it is
// never excluded from anything.
//
// An excluded direction gets a prohibitive impedance rather than a disabled
// link, because `USECLASS` is directional and a link disable is not (S-15).
// ---------------------------------------------------------------------------
Macro "Hwy Skim Impedance Fields" (Args, per, v, ivot)
    hov2_divisor = Args.HOV2Divisor
    hov3_divisor = Args.HOV3Divisor
    if nz(hov2_divisor) = 0 or nz(hov3_divisor) = 0
        then Throw("Hwy Skim Impedance Fields: an occupancy divisor is zero.")

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    for d in {"AB", "BA"} do
        if d = "BA" then do
            n = lyr.SelectByQuery({SetName: "hasdir", Filter: "[BA_DISTANCE] <> null"})
            if n = 0 then do
                lyr.ChangeSet()
                continue
            end
        end

        time = nz(lyr.(d + "_" + per + "_TIME"))
        aocost = nz(lyr.(d + "_" + per + "_AOCOST"))
        uc = nz(lyr.(d + "_" + per + "_USECLASS"))

        // Note the parenthesisation: Cube divides the MONEY term only, never
        // the time.
        imp_da = time + (nz(lyr.(d + "_" + per + "_TOLLDA")) * ivot + aocost * ivot)
        imp_s2 = time + (nz(lyr.(d + "_" + per + "_TOLLS2")) * ivot + aocost * ivot) / hov2_divisor
        imp_s3 = time + (nz(lyr.(d + "_" + per + "_TOLLS3")) * ivot + aocost * ivot) / hov3_divisor

        lyr.(d + "_IMPDA") = if (uc = 2 or uc = 3) then 999999 else imp_da
        lyr.(d + "_IMPS2") = if uc = 3 then 999999 else imp_s2
        lyr.(d + "_IMPS3") = imp_s3

        lyr.ChangeSet()
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 9, lines 808-883. Skim convergence statistics, weighted by the
// previous iteration's vehicle trips. Reported only from feedback iteration 2
// onward, because it compares the current skim against the previous one.
//
// Cube's own comment at line 863 notes that the toll cores are zero on this
// deck, so the toll perception factor cannot matter; that is carried as
// written rather than simplified.
// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// Cube lines 677-679. The previous iteration's skim, kept aside so the
// convergence report has something to difference against.
//
// The guard is `iter.i > 1` in the source, and it matters in both directions:
// on iteration 1 there is no previous skim to keep, and from iteration 2 the
// copy has to happen BEFORE the rebuild or the file it wants is already gone.
//
// `Hwy Skim Deltas` degrades quietly when the copy is missing -- it logs a
// skip and returns 1 -- which is the right behaviour for a diagnostic but
// means the absence of this block cost nothing visible until someone read the
// log. It produced 27 skips on the first feedback iteration to reach it.
// ---------------------------------------------------------------------------
Macro "Hwy Skim Keep Previous" (Args, per, v)
    // Returns 1 if it kept a skim and 0 if it did not, so the caller can
    // report a count rather than this macro reporting twenty-seven lines.
    if Args.Iteration <= 1 then Return(0)

    suffix = RunMacro("Model Period Suffix", per)
    cur = Args.("HwySkim" + suffix + "V" + String(v))
    old = Args.("HwySkim" + suffix + "V" + String(v) + "Old")

    // Nothing to keep is not an error: a scenario resumed mid-loop, or a
    // period whose skim has not been built yet, both land here legitimately.
    if GetFileInfo(cur) = null then do
        AppendToLogFile(0, "Hwy Skim Keep Previous: nothing to keep for " +
                           per + " class " + String(v) + "; " + cur +
                           " does not exist yet")
        Return(0)
    end

    if GetFileInfo(old) <> null then DeleteFile(old)
    CopyFile(cur, old)
    if GetFileInfo(old) = null
        then Throw("Hwy Skim Keep Previous: could not copy " + cur + " to " +
                   old + ". The step 9 convergence report differences the " +
                   "two, so a silent failure here would read as a converged " +
                   "skim rather than a missing one.")
    Return(1)
endMacro


Macro "Hwy Skim Deltas" (Args, per, p, v, ivot)
    if Args.Iteration <= 1 then Return(1)

    suffix = RunMacro("Model Period Suffix", per)
    new_file = Args.("HwySkim" + suffix + "V" + String(v))
    old_file = Args.("HwySkim" + suffix + "V" + String(v) + "Old")
    trip_file = Args.("Veh" + suffix)

    for f in {old_file, trip_file} do
        if GetFileInfo(f) = null then do
            AppendToLogFile(0, "Hwy Skim Deltas: skipped " + per + " class " +
                               String(v) + ", missing " + f)
            Return(1)
        end
    end

    tag = per + "_" + String(v)
    hov2_divisor = Args.HOV2Divisor
    hov3_divisor = Args.HOV3Divisor

    older = CreateObject("Matrix", old_file)
    newer = CreateObject("Matrix", new_file)
    trips = CreateObject("Matrix", trip_file)

    // Cube counts commercial vehicles as drive-alone toll payers, and
    // accumulates its statistics cell by cell. Here every accumulator is a
    // core and the totals come off marginal vectors, which is the same
    // arithmetic without an interpreted loop over 5.4 million cells.
    work_file = Args.SkimFolder + "\\_work_deltas.mtx"
    if GetFileInfo(work_file) <> null then DeleteFile(work_file)

    zone_ids = RunMacro("Model Zone IDs", Args)
    stats = CreateObject("Matrix", {Empty: TRUE})
    stats.CreateFromArrays({RowIDs: V2A(zone_ids), ColIDs: V2A(zone_ids),
        MatrixNames: {"TripDA", "TripS2", "TripS3", "DelDA", "DelS2", "DelS3",
                      "AbsDA", "AbsS2", "AbsS3", "WAbs", "WSq", "VxT",
                      "ImpDA", "ImpS2", "ImpS3"},
        RowIndexName: "RowZoneIndex", ColIndexName: "ColumnZoneIndex",
        NewMatrixInfo: {FileName: work_file, MatrixLabel: "skim deltas " + tag,
                        DataType: "Double", Compressed: 1, ColumnMajor: 0}})
    st = CreateObject("Matrix", work_file)

    vc = String(v)
    st.TripDA := trips.("da" + vc) + trips.("c2" + vc) + trips.("c3" + vc)
    st.TripS2 := trips.("s2" + vc)
    st.TripS3 := trips.("s3" + vc)

    // The impedance each skim implies, new minus old. Cube rebuilds it from
    // the reported cores rather than saving it, so the same arithmetic that
    // produced the skim's minimand is repeated here.
    //
    // The new impedance is held in THREE CORES rather than three variables.
    // Matrix currency arithmetic exists only inside a `:=` statement, so
    // `imp_da_new = newer.(...) + ...` on its own line raises "Wrong types to
    // binary operator" at run time. This macro returns early on iteration 1,
    // so the shape was never exercised until the feedback loop closed.
    st.ImpDA := newer.("dati" + tag) +
                (newer.("tollda" + tag) * ivot + newer.("daac" + tag) * ivot)
    st.ImpS2 := newer.("s2ti" + tag) +
                (newer.("tolls2" + tag) * ivot + newer.("s2ac" + tag) * ivot) / hov2_divisor
    st.ImpS3 := newer.("s3ti" + tag) +
                (newer.("tolls3" + tag) * ivot + newer.("s3ac" + tag) * ivot) / hov3_divisor

    st.DelDA := st.ImpDA -
                (older.("dati" + tag) +
                 (older.("tollda" + tag) * ivot + older.("daac" + tag) * ivot))
    st.DelS2 := st.ImpS2 -
                (older.("s2ti" + tag) +
                 (older.("tolls2" + tag) * ivot + older.("s2ac" + tag) * ivot) / hov2_divisor)
    st.DelS3 := st.ImpS3 -
                (older.("s3ti" + tag) +
                 (older.("tolls3" + tag) * ivot + older.("s3ac" + tag) * ivot) / hov3_divisor)

    st.AbsDA := Abs(st.DelDA)
    st.AbsS2 := Abs(st.DelS2)
    st.AbsS3 := Abs(st.DelS3)
    st.WAbs := st.AbsDA * st.TripDA + st.AbsS2 * st.TripS2 + st.AbsS3 * st.TripS3
    st.WSq := st.DelDA * st.DelDA * st.TripDA +
              st.DelS2 * st.DelS2 * st.TripS2 +
              st.DelS3 * st.DelS3 * st.TripS3
    st.VxT := st.ImpDA * st.TripDA + st.ImpS2 * st.TripS2 +
              st.ImpS3 * st.TripS3

    tot_trips = RunMacro("Hwy Core Total", st, "TripDA") +
                RunMacro("Hwy Core Total", st, "TripS2") +
                RunMacro("Hwy Core Total", st, "TripS3")
    if tot_trips <= 0 then do
        AppendToLogFile(0, "Hwy Skim Deltas: no trips for " + per + " class " + vc)
        st = null
        DeleteFile(work_file)
        Return(1)
    end

    w_abs = RunMacro("Hwy Core Total", st, "WAbs")
    w_sq = RunMacro("Hwy Core Total", st, "WSq")
    vxt = RunMacro("Hwy Core Total", st, "VxT")

    max_abs = Max(Max(RunMacro("Hwy Core Max", st, "AbsDA"),
                      RunMacro("Hwy Core Max", st, "AbsS2")),
                  RunMacro("Hwy Core Max", st, "AbsS3"))

    line = String(Args.Iteration) + " " + per + " " + vc + " " +
           String(Round(tot_trips, 0)) + " " +
           String(Round(vxt / tot_trips, 4)) + " " +
           String(Round(w_abs / tot_trips, 4)) + " " +
           String(Round(Sqrt(w_sq / tot_trips), 4)) + " " +
           String(Round(max_abs, 3))

    fh = OpenFile(Args.SkimDeltaLog, "a")
    WriteLine(fh, line)
    CloseFile(fh)

    st = null
    DeleteFile(work_file)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 900-928: 27 `CONVERTMAT ... FORMAT=OMX` calls, one per period
// and VOT class. `CopyMatrix` with the OMX option is the equivalent; the
// dataset names inside come from the CORE names, which is why the cores are
// named as Cube names them.
//
// The export is deliberately OUTSIDE the period loop, exactly where Cube
// puts it: DaySim reads all 27 at once, so a partial set is never useful.
// ---------------------------------------------------------------------------
Macro "Hwy Skim Export OMX" (Args)
    for per in Args.periods do
        suffix = RunMacro("Model Period Suffix", per)
        for v = 1 to Args.TollClasses do
            mtx_file = Args.("HwySkim" + suffix + "V" + String(v))
            omx_file = Args.("HwySkimOMX" + suffix + "V" + String(v))

            if GetFileInfo(mtx_file) = null
                then Throw("Hwy Skim Export OMX: " + mtx_file + " was not written.")
            if GetFileInfo(omx_file) <> null then DeleteFile(omx_file)

            m = CreateObject("Matrix", mtx_file)
            // OMX has no null and TransCAD writes one as -DBL_MAX, which
            // DaySim reads as a number. Six of these twelve cores carry it on
            // their diagonal, because the intrazonal fill does not reach the
            // cost and toll cores. See "Model Zero Nulls".
            RunMacro("Model Zero Nulls", m)
            names = m.GetCoreNames()

            // CopyMatrix takes a matrix CURRENCY, which is what `m.(core)`
            // is. With no `Table` or `Cores` option it copies EVERY core, so
            // one call writes all twelve datasets.
            mc = m.(names[1])
            newm = CopyMatrix(mc, {{"File Name", omx_file},
                                   {"Label", "auto skim " + per + "_" + String(v)},
                                   {"OMX", "True"},
                                   {"Type", "Double"}})
            newm = null
            m = null

            if GetFileInfo(omx_file) = null
                then Throw("Hwy Skim Export OMX: the OMX for " + per + " class " +
                           String(v) + " was not written.")
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// A core's total and its maximum, off marginal vectors.
//
// Chaining a method onto a class-method result is legal and verified live;
// chaining onto a standalone function or a parenthesised expression is a
// COMPILE error, which is why these are two small macros rather than inline
// arithmetic.
// ---------------------------------------------------------------------------
Macro "Hwy Core Total" (m, core)
    Return(m.GetVector({Core: core, Marginal: "Row Sum"}).Sum())
endMacro


Macro "Hwy Core Max" (m, core)
    Return(m.GetVector({Core: core, Marginal: "Row Maximum"}).Max())
endMacro
