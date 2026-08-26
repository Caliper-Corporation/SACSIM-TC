// SACSIM23 conversion -- configure the transit pathfinder on every .tnw
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: bakes the
// routing configuration onto each of the five transit networks under
// <scen>\output\transit\.
//
// RUN ORDER, and the last two are ONE OPERATION SPLIT ACROSS TWO FILES
//   tnw1_route_attributes.py    LINE attributes
//   tnw1b_wait_curves.py        route_wait.bin, the WAITCRVDEF curves evaluated
//   tnw1c_xfer_wait_table.py    xferwait_<period>.bin, the 110 pulse nodes
//   tnw1d_mode_table.py         mode_table.bin + route_modes.bin
//   tnw1e_mode_transfer.py      mode_transfer.bin
//   tnw2_prepare.rsc            attributes, stop tags, link times, walk flags
//   tnw3_build.rsc              Network.CreatePublic
//   tnw4_pathfinder.rsc         <- this file
//
// THIS FILE NO LONGER HOLDS THE CONFIGURATION. On 2026-08-19 the whole of it
// moved to `Model Transit Pathfinder` in `src\Utilities.rsc`, because
// `src\TransitSkimming.rsc` became the second caller and a calibrated
// parameter set with two copies drifts silently. What is left here is the
// scenario-sweep driver: the paths, the loop over scenarios and periods, and
// the sweep override plumbing.
//
// SO THIS FILE MUST NOW BE COMPILED WITH `src\Utilities.rsc` IN THE SAME
// `.lst`. A missing macro returns NULL rather than erroring, so leaving it out
// produces a pathfinder that silently did nothing and a report line saying it
// worked.
//
// RUN THIS AFTER EVERY tnw3 REBUILD, WITHOUT EXCEPTION. The settings live
// inside the network file, so Network.CreatePublic over an existing .tnw
// silently reverts it to platform defaults -- walk-only paths permitted, ZERO
// centroids designated so the path builder routes straight through zones, max
// trip cost 999, max transfers 5. Nothing errors and a skim still returns
// numbers. Splitting build from config is deliberate, because a behavioural
// parameter change should not force a network rebuild, but it makes the order a
// hard dependency rather than a convention.
//
// WHAT THIS FILE IS. Cube's step 12 runs four PT factor files against one
// network and writes four skim matrices. Those four files differ ONLY in their
// submode selection, which is why this reproduces them as four USER CLASSES on
// one network rather than as four networks: everything else they carry is
// identical, and a per-class array on ModeTable is exactly the mechanism for
// it. The class order mirrors Cube's own FACTORI[1..4] order so the outputs
// line up with mato[1..4] without a lookup.
//
// WHAT IT DELIBERATELY DOES NOT BIND
//
// Cube's REWAITMIN=5 and REWAITMAX=30 are NOT mapped onto TimeGlobals. Cube
// applies them during route ENUMERATION, to a different quantity --
// (60/frequency)/2, not the wait curves -- and route EVALUATION, which is what
// produces the skim, reads the curves unclamped. Binding 5 and 30 to
// Min/MaxInitialWait would clip curve 1 at both ends and would override the
// InterArrival: 0.5 that reproduces curve 2 exactly.
//
// NOT BINDING THEM IS NOT THE SAME AS NOT CLAMPING, and that took a read-back
// of the built network to notice: the platform's own defaults are [2, 60] on
// both waits. So the clamps are widened EXPLICITLY in TimeGlobals below. See
// the block there, and S-08.
//
// MainModeField is NOT set, on purpose. See tnw1d_mode_table.py.
//
// MaxTripCost is left at the platform default. SACSIM codes no RECOSTMAX, so
// Cube's own limit is its default of 999999 minutes. Note the two are not the
// same UNIT if one is ever coded: Cube's is minutes, TransCAD's is money.

Macro "SACSIM TNW 4 Pathfinder"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    periods = {"am4", "md6", "pm3", "ev2", "ni9"}

    report = "PROBE SACSIM tnw pathfinder"
    for i = 1 to n_scen do
        for p = 1 to periods.length do
            report = report + "\n" +
                     RunMacro("SACSIM TNW 4 One", v_name[i], v_dir[i], p,
                              periods[p], "walk")
        end
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM tnw pathfinder"})

endMacro


// `class` names which of the four user classes the network is left POINTING AT.
//
// THE FOUR CLASSES ARE ALL WRITTEN EVERY TIME; only the pointer moves. A
// network carries one current class, and the skimmer follows it, so producing
// Cube's four skim matrices means re-running this macro once per class rather
// than skimming a configured network four ways.
//
// The reason it is a re-run and not a one-line poke is that
// SetPublicPathFinder starts from PLATFORM DEFAULTS on construction. An object
// created to set nothing but CurrentClass would write those defaults over
// every setting in this file and report success doing it.
//
// `Network.PublicTransportSkims.AddSkimClass` would have made this
// unnecessary -- it takes a ClassName per skim and produces one matrix per
// class from a single run. It is fully documented in the class reference and
// is NOT AVAILABLE IN BUILD 10.0.40755 OR EARLIER, which answers `Object macro
// "AddSkimClass" not found` (tested 2026-08-14). The scraped help runs ahead
// of the installed product, so presence in the reference is not proof of
// availability any more than absence is proof of the opposite. See
// tnw5_skim.rsc for what to do if a newer released build has it.
//
// THE PRODUCTION ENTRY POINT, and the one every step calls. It holds NO
// settings of its own; it delegates with no overrides, so the calibrated values
// below have exactly one home.
Macro "SACSIM TNW 4 One" (label, scen, period, pname, class)
    Return(RunMacro("SACSIM TNW 4 Core", label, scen, period, pname, class,
                    null))
endMacro


// `over` is null in production. A CALIBRATION SWEEP passes an options array to
// replace ONE setting for the duration of a measurement, so the sweep never
// carries a second copy of the parameter set -- two copies drift, and the run
// succeeds against whichever one it read. Keys, all optional:
//
//   CombinationFactor        real   the hyperpath combination factor
//   WalkTimeFactor           real   the global walk-time weight
//   MaxAccessWalk            real   minutes, access and egress alike
//   SkipModeWeights          1      omit ModeWeights entirely
//   SkipInitialWaitOverride  1      omit InitialWaitOverride, leaving TransCAD
//                                   to compute initial wait from the headway
//
// EVERY OVERRIDE MUST BE TEMPORARY. When a sweep settles a value, the value is
// written into the literal below with its reasoning, and the sweep is deleted.
// An override left live is a second configuration nobody is measuring.
Macro "SACSIM TNW 4 Core" (label, scen, period, pname, class, over)

    // THE CALIBRATED VALUES AND THE WHOLE CONFIGURATION MOVED OUT OF THIS FILE
    // ON 2026-08-19. They now live in ONE place, `Model Transit Pathfinder` in
    // `src\Utilities.rsc`, because `src\TransitSkimming.rsc` became the second
    // caller and two copies of a calibrated parameter set drift silently: the
    // run succeeds against whichever one it read.
    //
    // The values below are the same numbers the model declares as
    // `Args.Transit*` in `src\flow_chart\sacsim23.parameters`. THEY ARE A
    // SECOND COPY OF THE NUMBERS, which is unavoidable here -- this file
    // compiles outside the model and has no `Args` -- but they are no longer a
    // second copy of the LOGIC. When one of them is re-swept, change both, and
    // `validation\audit_parameters.py` will not catch it for you.
    //
    // COMPILING THIS FILE NOW REQUIRES `src\Utilities.rsc` IN THE SAME `.lst`.
    // A missing macro returns NULL rather than erroring, so leaving it out
    // produces a pathfinder that silently did nothing.
    v_comb = 1.0
    v_wtf  = 1.0
    // 30, not Cube's 40 -- S-37. DaySim refuses a transit path beyond 2.0
    // miles of access walk, which is 30 minutes at our 15 minutes a mile.
    // Kept in step with `Args.TransitMaxAccessWalk`, which the MODEL step
    // reads; this default serves the dataprep chain and the sweep.
    v_walk = 30

    spec = {Label:               label + " " + pname,
            RS:                  scen + "\\input\\transit\\rts\\TransitRoutes.rts",
            Network:             scen + "\\output\\transit\\transit_" + pname + ".tnw",
            ModeTable:           scen + "\\input\\transit\\mode_table.bin",
            ModeTransfer:        scen + "\\input\\transit\\mode_transfer.bin",
            XferWaitTable:       scen + "\\input\\transit\\xferwait_" + pname + ".bin",
            Period:              period,
            Class:               class,
            MinZone:             31,
            MaxZone:             2999,
            VOT:                 6.13,
            MaxTransfers:        3,
            InterArrival:        0.5,
            MaxWalkAccessPaths:  5,
            MaxAccessWalk:       v_walk,
            MaxTransferWalk:     10,
            CombinationFactor:   v_comb,
            InitialWaitWeight:   2.0,
            TransferWaitWeight:  2.0,
            WalkTimeFactor:      v_wtf}

    if over <> null then do
        if over.CombinationFactor <> null then do
            v_comb = over.CombinationFactor
            spec.CombinationFactor = v_comb
        end
        if over.WalkTimeFactor <> null then do
            v_wtf = over.WalkTimeFactor
            spec.WalkTimeFactor = v_wtf
        end
        if over.MaxAccessWalk <> null then do
            v_walk = over.MaxAccessWalk
            spec.MaxAccessWalk = v_walk
        end
        // The walk WEIGHT has no override of its own and cannot get one:
        // `WalkTimeFactor` is inert on this build (I-10) and
        // `SkipModeWeights` is all-or-nothing. The weight lives in the mode
        // table's RUNFACTOR column, so swapping the TABLE is how a sweep
        // varies it. Production never passes this.
        if over.ModeTable <> null then spec.ModeTable = over.ModeTable
        if over.SkipModeWeights = 1 then spec.SkipModeWeights = 1
        if over.SkipInitialWaitOverride = 1 then spec.SkipInitialWaitOverride = 1
    end

    RunMacro("Model Transit Pathfinder", spec)

    // A CLEAN Run() IS NECESSARY AND NOWHERE NEAR SUFFICIENT. Some field
    // references are validated and raise; others are accepted and silently do
    // nothing. Run() has returned 1 elsewhere with a stop-fare-zone field that
    // did not exist on the stop layer at all. The only proof the configuration
    // took is a skim that CHANGED, so the checks that matter cannot happen in
    // this file:
    //
    //   1. Open Public Transport > Public Transport Network Settings and read
    //      the Pathfinder pages back. The dialog refuses to open on a bad mode
    //      table or transfer table and NAMES the missing field, where the API
    //      accepts the same file and returns 1. That is the only check on the
    //      transfer wait table's column names, for which Caliper ships no
    //      example at all.
    //   2. Skim, then re-skim with one setting changed, and diff. An
    //      identical-to-the-unit result means the setting is inert whatever
    //      Run() said -- and beware of concluding more than that, because
    //      several of these options need two or three set together and every
    //      partial combination is silently inert.
    //   3. The uniform-fare test: set every route to the same fare and read
    //      fare per connected path. Per-boarding charging gives fare x
    //      boardings, per-path gives exactly the fare.

    sz = GetFileInfo(spec.Network)

    line = label + " " + pname + ": pathfinder applied, 4 classes, current " +
           class + "   comb " + String(v_comb) + "   wtf " + String(v_wtf) +
           "   maxwalk " + String(v_walk)
    if spec.SkipModeWeights = 1 then line = line + "   *** RUNFACTOR OFF ***"
                                else line = line + "   RUNFACTOR on"
    if spec.SkipInitialWaitOverride = 1
        then line = line + "   *** NO IWAIT OVERRIDE ***"
        else line = line + "   iwait TN_IWAIT" + String(period)
    line = line + "   .tnw " + String(sz[6]) + " bytes"

    Return(line)

endMacro
