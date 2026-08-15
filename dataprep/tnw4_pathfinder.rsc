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

    // The calibrated values, and the ONLY place they are written. Each is
    // justified in the block that consumes it.
    v_comb = 1.0
    v_wtf  = 1.0
    v_walk = 40
    use_modeweights = 1
    use_iwoverride  = 1

    if over <> null then do
        if over.CombinationFactor <> null then v_comb = over.CombinationFactor
        if over.WalkTimeFactor    <> null then v_wtf  = over.WalkTimeFactor
        if over.MaxAccessWalk     <> null then v_walk = over.MaxAccessWalk
        if over.SkipModeWeights         = 1 then use_modeweights = 0
        if over.SkipInitialWaitOverride = 1 then use_iwoverride  = 0
    end

    rts   = scen + "\\input\\transit\\rts\\TransitRoutes.rts"
    mtbl  = scen + "\\input\\transit\\mode_table.bin"
    mxfer = scen + "\\input\\transit\\mode_transfer.bin"
    xwait = scen + "\\input\\transit\\xferwait_" + pname + ".bin"
    tnw   = scen + "\\output\\transit\\transit_" + pname + ".tnw"

    for f in {rts, mtbl, mxfer, xwait, tnw} do
        if GetFileInfo(f) = null then Throw(label + " " + pname + ": missing " + f)
    end

    o = CreateObject("Network.SetPublicPathFinder",
                     {RS: rts, NetworkName: tnw})

    // ---- the four Cube path types, as user classes -------------------------
    // FACTORI[1..4] in step 12, in that order, so class i writes what Cube's
    // mato[i] holds. UserClasses is REQUIRED -- every setter below sizes its
    // per-class arrays from it, and a per-class array of the wrong LENGTH
    // misaligns the classes silently rather than erroring.
    ucls = {"onlyloc", "mustlrt", "mustcom", "walk"}
    o.UserClasses = ucls

    // Which of them the network is left pointing at. Set AFTER UserClasses,
    // since it is validated against that list.
    //
    // The guard tests the LOCAL array, not o.UserClasses. Reading the property
    // back does not return the array that was written -- ArrayPosition against
    // it found nothing for a name that was plainly in the list.
    ok_cls = 0
    for u in ucls do
        if u = class then ok_cls = 1
    end
    if ok_cls = 0
        then Throw(label + " " + pname + ": '" + class +
                   "' is not one of the four user classes")
    o.CurrentClass = class

    // ---- centroids ---------------------------------------------------------
    // Cube's access GENERATE runs `fromnode=31-2999`, so zones 1-30 -- the
    // external stations -- get NO walk access to transit and appear in Cube's
    // skim as empty rows and columns. Designating only 31-2999 reproduces that
    // AND fixes the platform default of zero centroids, under which the path
    // builder treats every zone as a through-node and routes straight through
    // it. 2,285 of the 2,315 zone nodes qualify in 2020.
    o.CentroidFilter = "ID >= 31 and ID <= 2999"

    // ---- link impedance ----------------------------------------------------
    // A PROPERTY assignment, not a setter; written as a method call it does not
    // bind and does not complain. One global field rather than a per-mode
    // TimeByMode column, because AddLinkField already resolved the split: the
    // network attribute "TransitTime" reads vehicle minutes on a route link and
    // walk minutes on a walk link. See tnw1d_mode_table.py.
    o.LinkImpedance = "TransitTime"

    // ---- the timed-transfer overrides --------------------------------------
    // Also a PROPERTY, not a setter. It OUTRANKS both the InterArrival
    // half-headway default and any per-route wait field, but only where it has
    // a row -- which by construction is only at the 110 pulse nodes Cube names
    // with XWAITCURVE ... NODES=. Skipping it overstated transfer wait by a
    // median of 17 minutes per route-node-period in 2020, at exactly the
    // stations whose purpose is to make transfers cheap.
    o.TransferWaitTable = xwait

    // ---- global parameters -------------------------------------------------
    // MaxTransfers 3 is Cube's MAXFERS. It is NOT equivalent: Cube's real cap
    // is adaptive per O-D pair, min(MINXOD + EXTRAXFERS2, EXTRAXFERS1, MAXFERS)
    // with EXTRAXFERS1=2 and EXTRAXFERS2=1 here, so an alternative route is
    // held to a tighter limit than the minimum-cost one. No single flat value
    // reproduces that, and 3 is the loosest of the three, so expect more
    // transferring paths than Cube. Registered, not tuned.
    //
    // VOTPerHour is DOLLARS PER HOUR and Cube's `valueoftime=3*6.13` is the
    // same quantity in the same units, so 6.13 carries across unchanged. Cube
    // converts fares INTO minutes and TransCAD converts time INTO money; the
    // direction is inverse and the rate is the same number. Writing this into a
    // `VOT` key instead would silently leave the model on the platform default
    // of 12, roughly doubling the weight fares carry in path cost.
    //
    // InterArrival 0.5 is the platform default and is stated anyway, because it
    // is load-bearing here: SACSIM's transfer curve is XWAITCURVE 2, which is
    // exactly half the headway at every headway, so this ONE number reproduces
    // it to the digit and no transfer-wait override is needed. Leaving it
    // implicit would make that look like an omission.
    o.Parameters({MaxTransfers: 3,
                  VOTPerHour:   6.13,
                  InterArrival: 0.5})

    // ---- access ------------------------------------------------------------
    // PermitWalkOnly must ALWAYS be false and its default is true. A walk-only
    // path satisfies an O-D pair without boarding anything, and it is written
    // into the skim indistinguishable from real transit level of service, so
    // mode choice reads a walk trip as a transit trip and a pair with no
    // service gets a plausible number instead of an empty one. Cube's own
    // convention is the opposite: a zero in-vehicle time zeroes the whole skim
    // vector, which is the no-service signal downstream steps rely on.
    //
    // MaxWalkAccessPaths 5 is the access GENERATE's `MAXNTLEGS=10*5`, i.e. five
    // legs per each of ten modes. Its sibling on the TRANSFER block,
    // `MAXNTLEGS=10*3`, has NO TransCAD analogue at all -- there is no per-stop
    // transfer-leg count -- and that is one of the five structural gaps, not an
    // option waiting to be found.
    o.AccessControl({PermitWalkOnly: false, MaxWalkAccessPaths: 5})

    // ---- time globals ------------------------------------------------------
    // The two GENERATE blocks' MAXCOST values, which is the only place they
    // differ from each other. Access and egress share one block coded
    // DIRECTION=3, so both take 40; the transfer block takes 10.
    //
    // ONE ACCESS CAP PER NETWORK IS ALL THERE IS. The mode table has exactly
    // the right column for a per-target-mode cap and the pathfinder ignores it
    // for access -- measured both ways, the global wins whether it is tighter
    // OR looser. That costs nothing here, because SACSIM codes a single uniform
    // 40 minutes rather than the 30-to-bus / 45-to-rail shape that makes the
    // defect expensive elsewhere.
    //
    // MaxTransferWalk is also the only lever acting on the transfer-leg COUNT
    // cap Cube applies and TransCAD cannot express, so it ends up absorbing two
    // Cube rules at once. It is set to Cube's own coded 10 and NOT tuned below
    // it: tightening it further would be an approximation of a rule TransCAD
    // has no way to state, and it should be swept against a skim core rather
    // than guessed at here.
    //
    // THE REST OF THIS CALL EXISTS TO TURN PLATFORM DEFAULTS OFF, and every
    // number in it was found by reading the baked configuration back off a
    // built .tnw rather than by reasoning about it. Leaving an option unset
    // does NOT mean the behaviour is absent; it means the platform's own value
    // applies, and none of these five has a counterpart in SACSIM.
    //
    //   read back before this block existed        Cube's value
    //   XPENT = 3     global transfer penalty      XFERPEN is not coded: 0
    //   MINIW = 2     min initial wait             evaluation does not clamp
    //   MAXIW = 60    max initial wait             evaluation does not clamp
    //   MINXW = 2     min transfer wait            evaluation does not clamp
    //   MAXXW = 60    max transfer wait            evaluation does not clamp
    //   LYOVR = 5     layover                      not coded
    //   DWLON = 0.25  dwell on                     not coded
    //   DWLOF = 0.25  dwell off                    not coded
    //   MAXTT = 240   max modal total impedance    RECOSTMAX defaults to 999999
    //
    // The wait clamps are the ones that matter and they are the reason this
    // block is not optional. S-08 decided NOT to bind Cube's REWAITMIN=5 /
    // REWAITMAX=30, on the grounds that Cube clamps only during enumeration
    // while evaluation reads the curves unclamped. That decision stands, but
    // the reasoning behind it was incomplete: "not bound" left the PLATFORM
    // clamping at [2, 60] instead, which floors curve 1 below roughly a
    // four-minute headway and caps transfer wait above a two-hour one. Getting
    // the unclamped behaviour actually requires SAYING SO. 999 rather than a
    // computed bound because the point is to be out of the way, not to be a
    // limit of our own invention.
    //
    // MaxModalTotal is widened for the same reason. A 240-minute ceiling on
    // total modal impedance is a real limit on a region that runs from Yuba
    // City to Placerville, and with wait weighted 2.0 and walk weighted 2.0 it
    // binds sooner than the raw travel time suggests. Cube's own equivalent,
    // RECOSTMAX, is uncoded and defaults to effectively nothing.
    o.TimeGlobals({MaxAccessWalk: v_walk, MaxEgressWalk: v_walk,
                   MaxTransferWalk: 10,
                   TransferPenalty: 0,
                   MinInitialWait: 0, MaxInitialWait: 999,
                   MinTransferWait: 0, MaxTransferWait: 999,
                   Layover: 0, DwellOn: 0, DwellOff: 0,
                   MaxModalTotal: 9999})

    // ---- route time fields -------------------------------------------------
    // Headway drives everything TransCAD computes from frequency. The initial
    // wait then OVERRIDES what it would have computed, because Cube reads
    // initial wait off IWAITCURVE 1, a real curve that half the headway does
    // not reproduce -- 7 minutes at a 15-minute headway against 7.5, 45 at 240
    // against 120.
    //
    // The field carries a period suffix even though this network is one period,
    // because the class data calls InitialWaitOverride a "Route layer field"
    // while every sibling option in this same setter is a "Network route
    // field". tnw2 wrote it to the layer and tnw3 registered it on the network
    // under the identical name, so it resolves either way.
    iw = "TN_IWAIT" + String(period)
    if use_iwoverride = 1
        then o.RouteTimeFields({Headway: "Headway", InitialWaitOverride: iw})
        else o.RouteTimeFields({Headway: "Headway"})

    // ---- the mode table ----------------------------------------------------
    // MUST come before every mode-level setter; ModeTimeFields, ModeWeights and
    // the mode fare options all throw "Mode table is not defined" ahead of it.
    //
    // ModesUsedField is an ARRAY parallel to UserClasses, and this is the whole
    // reason four Cube factor files become four classes rather than four
    // networks. Each column carries that path type's DELMODE as nulls and its
    // MUSTUSEMODE as a priority of 2.
    //
    // NEVER OMIT ModesUsedField. With no column named it falls back to Mode_ID
    // and reads every id of 2 or more as a PRIORITY, so a table numbered 1..N
    // comes back ranked by its own numbering. Nothing errors and the skim can
    // run for a very long time.
    //
    // OnlyCombineSameMode is false. A TransCAD mode here is a (Cube mode, fare
    // system) pair, so "same mode" is far narrower than Cube's own notion and
    // restricting combination to it would prevent two RT bus routes on
    // different fare systems from sharing a wait. Cube's nearest control is
    // FREQBYMODE, which only bites under BESTPATHONLY, and SACSIM leaves
    // BESTPATHONLY at its default of false.
    // TimeByMode names the mode-table column holding, per mode, the LINK FIELD
    // that mode reads its in-vehicle time from. That is how Cube's per-LINE
    // TIMEFAC reaches a per-LINK network (S-09): the modes are split on the
    // factor and each points at a TT_<n> field holding TransitTime scaled by
    // it. The column is per PERIOD because a route can carry different factors
    // in different periods -- 16 routes in 2035 do -- and this network is one
    // period.
    o.ModeTable({TableName: mtbl,
                 TimeByMode: "IMP_FLD" + String(period),
                 ModesUsedField: {"MODEUSED_LOC", "MODEUSED_LRT",
                                  "MODEUSED_COM", "MODEUSED_ALL"},
                 OnlyCombineSameMode: "false"})

    // ---- per-mode times and weights ----------------------------------------
    // BRDPEN as an InitialPenalty is charged ONCE PER PATH -- the option is
    // documented as the penalty for the FIRST boarding -- while Cube charges it
    // at every boarding. The difference is not cosmetic: measured elsewhere it
    // shows up as a transfer COUNT 1.23x the reference while the reported
    // per-transfer penalty is exactly right, so the number you would check
    // looks fine and the paths are wrong. Every LATER boarding is charged in
    // mode_transfer.bin's Time column instead, which is why the same BRDPEN
    // appears in two places and they are not duplicates.
    o.ModeTimeFields({InitialPenalty: "BRDPEN"})

    // Cube's RUNFACTOR, verbatim off the mode table: 1.0 on every transit mode
    // and 2.0 on the walk modes. The transit rows sitting at 1.0 is a fact
    // about SACSIM, not a placeholder -- `runfactor[12]=4*2.0` touches modes
    // 12-15 only, so there are no in-vehicle perception weights to carry.
    if use_modeweights = 1 then o.ModeWeights({Time: "RUNFACTOR"})
    // ---- global weights ----------------------------------------------------
    // WAITFACTOR = 2.0 belongs HERE and nowhere else. Cube separates actual
    // wait from perceived wait and SACSIM skims the actual pair, IWAITA and
    // XWAITA, so the factor is a path-cost weight rather than part of the wait
    // value. Folding it into TN_IWAIT would have doubled every wait in the skim
    // and looked plausible doing it.
    //
    // WalkTimeFactor is 1.0 and DOES NOTHING. It is stated as an intention, not
    // relied on. Measured 2026-08-15, skims at 1.0, 2.0 and 3.0 are identical
    // to three decimals on every quantity, so the option does not bind on a
    // pathfinder skim in this build -- and therefore the platform default of 3
    // it was believed to cancel was never applying either. The whole of Cube's
    // walk weighting reaches the model through ModeWeights above, which the
    // same sweep proved DOES bind: dropping it moved median walk from 14.20 to
    // 20.30 minutes and the reference ratio from 0.828 to 0.532.
    //
    // So the effective walk weight is Cube's 2.0, applied once. The doubling
    // concern is closed, in the only way that closes it: by measurement rather
    // than by reading two settings back. I-10.
    o.GlobalWeights({InitialWait: 2.0, TransferWait: 2.0,
                     WalkTimeFactor: v_wtf})

    // ---- hyperpath combination ---------------------------------------------
    // 1.0, NOT the platform default of 0.10. Cube builds trunk links from
    // overlapping route segments with a liberal tolerance, so a Cube rider at a
    // stop served by three 30-minute routes waits about 5 minutes rather than
    // 15. A low factor combines almost nothing and shows up as QUANTISED wait
    // values -- 7.50, 10.00, 15.00 -- against a reference's curve points.
    //
    // This does NOT compose independently with the initial-wait override. The
    // override sets the PER-ROUTE wait and the hyperpath then combines routes
    // below it, so the two push the reported wait in opposite directions and
    // have to be swept together, against the DaySim reference and only as a sum
    // with in-vehicle time. Cube's own reported values are pure single-route
    // curve points, i.e. Cube does not take that second step at all.
    o.Combination({CombinationFactor: v_comb})

    // ---- fares -------------------------------------------------------------
    // All twenty SACSIM fare systems are STRUCTURE=flat, so there are no fare
    // matrices, no fare zones and no mixed type. TN_FARE is the route's own
    // IBOARDFARE and is charged ONCE PER PATH.
    //
    // ModeXFareField is an ENABLER, not a fare. The transfer-fare stage needs
    // three things at once and every partial combination is a byte-identical
    // do-nothing skim with Run() returning 1: this column nonzero somewhere, a
    // FareMethod on ModeTransfers, and a pair-fare column with no negative in
    // it. A column of zeros reads as the option being ABSENT. The charge is
    // MODEXFARE[to] + the pair cell, and tnw1e already subtracted the enabler
    // back out of every cell.
    //
    // TransferFareValue is stated because the read-back showed the global
    // sitting at 0.4 -- a platform default, not anything this file asked for.
    // With ModeXFareField bound the mode column should win, but "should" is
    // not a thing to leave in a fare configuration, and zeroing the global
    // removes the question rather than answering it.
    o.Fare({Type: "Flat",
            RouteFareField: "TN_FARE",
            ModeXFareField: "MODEXFARE",
            FareValue: 0,
            TransferFareValue: 0})

    // ---- transfers ---------------------------------------------------------
    // Cube's FAREFROMFS matrix and its per-boarding BRDPEN, in one table.
    //
    // FareMethod is absent from the documented option list and appears only in
    // the class's shipped examples; it is nonetheless required, per above. Add
    // rather than Replace because the base it adds to is 0 for a flat route
    // fare at a transfer -- the two are equivalent here, and Add is the form
    // that would still be right if a zonal system were ever introduced.
    //
    // PenaltyTime carries the BOARDED mode's BRDPEN alone. Cube's own mode-pair
    // penalty, XFERPEN, is not coded anywhere in SACSIM and defaults to 0. The
    // factor file does code `xferfactor=2.0`, which reads like a transfer
    // penalty and is not one -- it is the weighting applied TO XFERPEN, and
    // 2.0 x 0 is 0.
    o.ModeTransfers({TableName:   mxfer,
                     FromMode:    "From",
                     ToMode:      "To",
                     AtStop:      "Stop",
                     PenaltyTime: "Time",
                     Fare:        "Fare",
                     FareMethod:  "Add"})

    ok = o.Run()
    if !ok then Throw(label + " " + pname + ": SetPublicPathFinder.Run failed")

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
    //      boardings, per-path gives exactly the fare. That is what settles
    //      whether the mode-transfer diagonal fires, which is worth a
    //      same-fare-system reboarding -- RT bus to RT bus at 0.25, a common
    //      Sacramento movement.
    o = null

    sz = GetFileInfo(tnw)

    line = label + " " + pname + ": pathfinder applied, 4 classes, current " +
           class + "   comb " + String(v_comb) + "   wtf " + String(v_wtf) +
           "   maxwalk " + String(v_walk)
    if use_modeweights = 1 then line = line + "   RUNFACTOR on"
                           else line = line + "   *** RUNFACTOR OFF ***"
    if use_iwoverride = 1 then line = line + "   iwait " + iw
                          else line = line + "   *** NO IWAIT OVERRIDE ***"
    line = line + "   .tnw " + String(sz[6]) + " bytes"

    Return(line)

endMacro
