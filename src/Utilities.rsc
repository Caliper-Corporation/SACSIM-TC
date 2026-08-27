// ===========================================================================
// Utilities.rsc -- the helpers every model-step file needs
//
// Args: converted_model\ARGS_REGISTRY.md, "Utilities.rsc".
//
// WHY THIS FILE EXISTS
// ---------------------
// Six step files were written before there was anywhere shared to put a
// helper, so each grew its own copy of the same four macros under its own
// prefix -- `EM Zone IDs`, `AM Zone IDs`, `AD Zone IDs`, and so on. By the
// seventh file that was 25 definitions of four things, and the copies had
// already started to drift:
//
//   `Init Zone IDs` and `Hwy Zone IDs` still passed
//   `SortVector(ids, {Order: "Ascending"})`. `SortVector` has NO `Order`
//   option -- only `Omit Missing` and `Unique` -- so the argument was
//   silently ignored. It happened to be right, because `SortVector` ascends
//   anyway, which is exactly the shape of drift nobody notices.
//
//   `Init Frame By Zone` wrote `Vector(n, "Double", {Constant: 0})` where
//   the other four wrote `{{"Constant", 0}}`. Both work here because
//   `Constant` is single valued, but the positional form is the one that
//   stays correct if an option ever takes two values, and one spelling
//   across the model is worth more than the argument.
//
// Neither difference changed a number. That is the point: a helper that
// drifts silently is a helper nobody re-reads, and the next drift will not
// be harmless.
//
// WHAT IS DELIBERATELY *NOT* HERE
// --------------------------------
// - **`* Require Fields`** stays per file. Its whole job is to raise an error
//   naming the MODULE, and folding it here would replace six specific
//   messages with one generic one. Three lines duplicated six times is the
//   cheaper half of that trade.
// (`* Time Core` USED to be listed here as deliberately per-file, on the
// grounds that `ExternalModel`'s and `AuxiliaryDemand`'s versions "search
// different core-name lists against different skims". That was simply untrue
// -- they searched the SAME list, `Time` / `CongTime` / `TravelTime`, and no
// skim this model writes carries any of those names, so BOTH were dead code
// that could only ever throw. They are now one `Model Auto Time Core` below.
//
// Worth keeping the story: the wrong note is part of why the bug survived a
// file-by-file review. It asserted a difference that justified not looking at
// the two together, and the difference did not exist. A comment claiming two
// things differ is a claim to CHECK, not a reason to skip the check.)
//
// A NEW helper that more than one step file needs belongs here on its FIRST
// duplication, not its fifth.
// ===========================================================================


// ---------------------------------------------------------------------------
// "h07" -> "H07", "md5" -> "Md5". The Args registry spells a period suffix
// with a leading capital, so every `Args.("HwySkim" + suffix + ...)` lookup
// goes through this.
// ---------------------------------------------------------------------------
Macro "Model Period Suffix" (per)
    Return(Upper(Left(per, 1)) + Right(per, 2))
endMacro


// ---------------------------------------------------------------------------
// The zone ids: the centroid nodes of the working network, ascending. This is
// where Cube's `log var=_zones` comes from, and it is what every token
// `RUN PGM=NETWORK` in the deck exists to fetch (U-06).
//
// Note there is no `{Order: "Ascending"}` on the sort. `SortVector` takes
// `Omit Missing` and `Unique` and nothing else; it ascends by default.
//
// **THIS RETURNS A VECTOR, AND `Matrix.CreateFromArrays` WILL NOT TAKE ONE.**
// Wrap it in `V2A()` at every `RowIDs:` / `ColIDs:`. The failure is a runtime
// "Invalid inputs to method 'CreateFromArray'" that names neither the option
// nor the type, and it cost a 2.5-minute run to locate. Three of the five
// call sites in this model shipped without the wrapper.
//
// It stays a vector because that is what its other consumers want: element
// indexing, `.length`, and arithmetic against other zone vectors all work on
// it directly, and converting here would push a `A2V` onto those instead.
// ---------------------------------------------------------------------------
Macro "Model Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids",
                             Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("Model Zone IDs: the network has no centroid nodes. " +
                   "Everything zonal downstream depends on this.")
    ids = SortVector(nodes.ID)
    nodes.ChangeSet()
    Return(ids)
endMacro


// ---------------------------------------------------------------------------
// A zonal table covers only the zones it has records for. Cube's zonal data
// reader returns ZERO for a zone with no record, which is what makes a
// 30-record gateway table usable as a filter over 2,315 zones. A zone with
// nothing in it must therefore come back as a zero rather than as a gap.
//
// `keys` is the table's zone column and `values` an array of its data
// columns; the return is an array of full-length zone vectors in the same
// order.
// ---------------------------------------------------------------------------
Macro "Model Frame By Zone" (zone_ids, keys, values)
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
// The drive-alone TIME core of an auto skim.
//
// `HighwaySkimming.rsc` names every core Cube's way, with the period and VOT
// class IN the name, because the OMX dataset name is what DaySim's roster
// addresses: the twelve cores of `skim.auto.h08.1.mtx` are `datih08_1`,
// `tolldah08_1`, `dadih08_1` and so on. So there is no core called "Time",
// and a consumer that looks for one finds nothing.
//
// Two files looked for `Time` / `CongTime` / `TravelTime` and therefore could
// never have worked (found on the first real run of `External Model`,
// 2026-08-18). They are replaced by this one macro rather than by two fixed
// copies, which is the same rule the other four helpers here are paying off.
//
// It matches on the `dati` PREFIX rather than rebuilding the full name,
// because each skim file carries exactly one drive-alone time core and the
// caller already chose the file. That keeps the period and class knowledge in
// one place -- the `Args` name the caller opened -- instead of restating it at
// three call sites where it could drift.
//
// It throws when the match is not exactly one, which is the point: the
// alternative to failing here is minimizing on the wrong quantity silently.
// ---------------------------------------------------------------------------
Macro "Model Auto Time Core" (m)
    names = m.GetCoreNames()
    hits = null
    n_hit = 0
    for nm in names do
        if Left(nm, 4) = "dati" then do
            n_hit = n_hit + 1
            hits = hits + {nm}
        end
    end

    // NOTE THE TWO FORMS IN THIS ONE MESSAGE, because neither is universally
    // safe and getting it wrong is silent in one direction:
    //
    //   String(v)  correct for a NUMBER. THROWS on a string
    //              ("Expected Real, found String").
    //   "" + v     correct for a STRING. On a number it returns the EMPTY
    //              STRING -- measured, not assumed: `"" + 42` has length 0.
    //
    // So a count goes through String() and a name is concatenated bare. Using
    // one form everywhere would either throw or silently drop the number.
    // Where a value's type is genuinely unknown, the only safe form is
    // `if TypeOf(v) = "string" then v else String(v)`.
    //
    // This matters more than it looks: it is on the ERROR path, so getting it
    // wrong replaces a diagnosis with a type error or a blank. That is exactly
    // how the bug this macro replaces stayed hidden.
    if n_hit <> 1
        then Throw("Model Auto Time Core: expected exactly one 'dati' core " +
                   "and found " + String(n_hit) + ". The skim carries " +
                   String(names.length) + " cores, the first being '" +
                   names[1] + "'. HighwaySkimming.rsc names them " +
                   "dati<per>_<votclass>; if that changed, change this too.")

    Return(hits[1])
endMacro


// ---------------------------------------------------------------------------
// A new matrix over the full zone set, cores zeroed, and the object returned
// LIVE for the caller to write into.
//
// Row major, because these matrices reach `Network.Assignment` and a
// column-major demand matrix fails there.
// ---------------------------------------------------------------------------
Macro "Model New Matrix" (path, zone_ids, cores, label)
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
// The feedback loop's per-iteration parameters, Cube lines 629-648.
//
//     iter.s        1        household sampling rate, 1-in-X
//     iter.m        1        sampling start offset
//     iter.ssi      1 on iteration 1, else 2      MSA step size denominator
//     iter.pnrss    1 on iteration 1, else 2/(i+1)
//     iter.relgap   0.0006, 0.0003, 0.0002        assignment convergence
//
// Note what `iter.ssi` is and is not. Cube sets it to 2 by default and to 1
// on the first iteration only, and the branches for iterations 2 and 3 do not
// touch it. So the MSA weight on the new matrix is 1, 0.5, 0.5 -- a FIXED
// half-step after the first pass, NOT the classic 1/n successive average the
// name suggests. `HighwayAssignment` step 47 depends on this exactly.
//
// Moved here from `DaySim.rsc` when `HighwayAssignment.rsc` became the second
// consumer, which is what that file's own comment said to do.
// ---------------------------------------------------------------------------
Macro "Feedback Iteration Params" (Args)
    i = Args.Iteration
    gaps = Args.AssignConvergence

    fb = null
    // Cube's `iter.s` and `iter.m`, the household sampling rate (1-in-X) and
    // its start offset. The delivered deck sets both to 1 on every iteration
    // -- its own comment records the change to "3 loops with 100% sample
    // each" -- so the DEFAULTS here reproduce it exactly.
    //
    // They are Args rather than literals so a PIPELINE TEST can run a sample
    // without editing code. Nothing else changes: at 1 the appended config
    // lines are identical to the delivered values. See U-15, and note that a
    // sampled run is NOT a validation run.
    fb.SampleRate = Args.DaySimSampleRate
    fb.SampleStart = Args.DaySimSampleStart
    fb.StepDenominator = if i = 1 then 1 else 2
    fb.PNRStepSize = if i = 1 then 1 else 2.0 / (i + 1)
    fb.RelativeGap = if i <= gaps.length then gaps[i] else gaps[gaps.length]

    Return(fb)
endMacro


// ---------------------------------------------------------------------------
// The four transit path classes, and the four different names each one has.
//
// Cube's step 12 runs one network against four PT factor files, and the names
// that come out of that are genuinely different vocabularies rather than
// spellings of one:
//
//   ArgsSuffix   the Args registry's family token   TranSkimAm4MustRail
//   PFName       the pathfinder user-class name     UserClasses / CurrentClass
//   ModeUsed     the mode table's net-def column    MODEUSED_LRT
//   FileToken    Cube's own file-name token         skim.tran.am4.mustrail.mat
//   CoreSuffix   Cube's own matrix-core suffix      ivttam4ra
//
// The ORDER IS CUBE'S FACTORI[1..4] and it is load-bearing: the pathfinder's
// per-class arrays are positional against UserClasses, and a per-class array
// in the wrong order misaligns the classes silently rather than erroring.
//
// Cube's inconsistency is reproduced, not tidied: the factor files say
// `mustlrt` / `mustcom` where the skim files for the same two classes say
// `mustrail` / `mustcomm`.
// ---------------------------------------------------------------------------
Macro "Model Transit Class" (i)
    cls = {{ArgsSuffix: "OnlyLoc",  PFName: "onlyloc", ModeUsed: "LOC",
            FileToken: "onlyloc",  CoreSuffix: "lo"},
           {ArgsSuffix: "MustRail", PFName: "mustlrt", ModeUsed: "LRT",
            FileToken: "mustrail", CoreSuffix: "ra"},
           {ArgsSuffix: "MustComm", PFName: "mustcom", ModeUsed: "COM",
            FileToken: "mustcomm", CoreSuffix: "co"},
           {ArgsSuffix: "All",      PFName: "walk",    ModeUsed: "ALL",
            FileToken: "",         CoreSuffix: ""}}
    if i < 1 or i > cls.length
        then Throw("Model Transit Class: " + String(i) + " is not one of the " +
                   "four Cube path classes.")
    Return(cls[i])
endMacro


// ---------------------------------------------------------------------------
// `Network.SetPublicPathFinder` over one built `.tnw`, for one user class.
//
// THIS MACRO IS THE ONLY PLACE THE PATHFINDER IS CONFIGURED. `TransitSkimming`
// calls it inside the feedback loop and `dataprep\tnw4_pathfinder.rsc` calls
// it for a standalone rebuild, so the calibrated set has exactly one home. Two
// copies of a parameter set drift, and the run succeeds against whichever one
// it read.
//
// It takes a plain options array rather than `Args`, because the dataprep
// caller has no `Args` and compiles outside the model.
//
// REQUIRED KEYS
//   Label RS Network ModeTable ModeTransfer XferWaitTable Period Class
//   MinZone MaxZone VOT MaxTransfers InterArrival MaxWalkAccessPaths
//   MaxAccessWalk MaxTransferWalk CombinationFactor
//   InitialWaitWeight TransferWaitWeight WalkTimeFactor
//
// OPTIONAL, AND ONLY FOR A CALIBRATION SWEEP
//   SkipModeWeights          1   omit ModeWeights entirely
//   SkipInitialWaitOverride  1   leave TransCAD to compute the initial wait
// Every such override must be TEMPORARY. When a sweep settles a value, the
// value goes into the parameter and the sweep is deleted.
//
// WHY IT RE-APPLIES EVERYTHING TO MOVE ONE POINTER. A transit network carries
// ONE current user class and the skimmer follows it, so Cube's four skim
// matrices need four passes. That cannot be a one-line poke, because
// `SetPublicPathFinder` starts from PLATFORM DEFAULTS on construction: an
// object created to set nothing but `CurrentClass` would write those defaults
// over every setting here and report success doing it.
//
// `Network.PublicTransportSkims.AddSkimClass` would collapse the four passes
// into one call. It is fully documented and is NOT AVAILABLE IN BUILD
// 10.0.40755 OR EARLIER, which answers `Object macro "AddSkimClass" not found`
// (tested 2026-08-14). Check `GetProgram()[4]` before assuming either way.
//
// A CLEAN `Run()` IS NECESSARY AND NOWHERE NEAR SUFFICIENT. Some field
// references are validated and raise; others are accepted and silently do
// nothing. The only proof a setting took is a skim that CHANGED.
// ---------------------------------------------------------------------------
Macro "Model Transit Pathfinder" (spec)
    for f in {spec.RS, spec.Network, spec.ModeTable, spec.ModeTransfer,
              spec.XferWaitTable} do
        if f = null or GetFileInfo(f) = null
            then Throw("Model Transit Pathfinder: " + spec.Label +
                       ": missing input " + (if f = null then "(null)" else f))
    end

    o = CreateObject("Network.SetPublicPathFinder",
                     {RS: spec.RS, NetworkName: spec.Network})

    // Cube's FACTORI[1..4], in that order, so class i writes what its mato[i]
    // holds. UserClasses is REQUIRED: every setter below sizes its per-class
    // arrays from it.
    ucls = null
    used = null
    for i = 1 to 4 do
        c = RunMacro("Model Transit Class", i)
        ucls = ucls + {c.PFName}
        used = used + {"MODEUSED_" + c.ModeUsed}
    end
    o.UserClasses = ucls

    // Set AFTER UserClasses, which validates it. The guard tests the LOCAL
    // array: reading the property back does not return what was written.
    ok_cls = 0
    for u in ucls do
        if u = spec.Class then ok_cls = 1
    end
    if ok_cls = 0
        then Throw("Model Transit Pathfinder: " + spec.Label + ": '" +
                   spec.Class + "' is not one of the four user classes.")
    o.CurrentClass = spec.Class

    // Cube's access GENERATE runs `fromnode=31-2999`, so the external stations
    // get NO walk access and appear in Cube's skim as empty rows and columns.
    // Designating only that range reproduces it AND fixes the platform default
    // of zero centroids, under which the path builder treats every zone as a
    // through-node and routes straight through it.
    o.CentroidFilter = "ID >= " + String(spec.MinZone) +
                       " and ID <= " + String(spec.MaxZone)

    // A PROPERTY assignment, not a setter; written as a method call it does
    // not bind and does not complain. One global field rather than a per-mode
    // column, because AddLinkField already resolved the split: the network
    // attribute reads vehicle minutes on a route link and walk minutes on a
    // walk link.
    o.LinkImpedance = "TransitTime"

    // Also a PROPERTY. It OUTRANKS both the InterArrival half-headway default
    // and any per-route wait field, but only where it has a row -- which by
    // construction is only at the pulse nodes Cube names with
    // XWAITCURVE ... NODES=. Skipping it overstated transfer wait by a median
    // of 17 minutes per route-node-period, at exactly the stations whose
    // purpose is to make transfers cheap.
    o.TransferWaitTable = spec.XferWaitTable

    // LogitScale is a PLATFORM DEFAULT of 0.1 that nothing here set until
    // 2026-08-27, when pf_readback surfaced it as THETA=0.1 on all four
    // classes. It is stated explicitly now rather than inherited, so that a
    // read-back and this file agree, and so a sweep can vary it.
    //
    // IT IS INERT ON THIS BUILD, and that is measured rather than assumed:
    // I-33. Four cases on md6/onlyloc at 0.02, 0.1, 0.5 and 1.0, everything
    // else held at the calibrated production configuration, produced
    // BYTE-IDENTICAL extracted skims -- the same MD5, not merely the same
    // percentiles. A fifty-fold change moved no cell.
    //
    // It was worth testing because the long-trip onlyloc residual is
    // dispersion-shaped and a logit scale is a dispersion parameter, while
    // the class data calls this one "used to determine which offsets between
    // stops and end-nodes". Neither reading survived: the walk terms did not
    // move and neither did the ride terms.
    //
    // Stated anyway, at its own default, for the same reason WalkTimeFactor
    // is (I-10): an option that is accepted and silently ignored looks exactly
    // like one that works, so naming it here keeps a read-back and this file
    // in agreement and stops a future build inheriting a different platform
    // default unnoticed.
    o.Parameters({MaxTransfers: spec.MaxTransfers,
                  VOTPerHour:   spec.VOT,
                  InterArrival: spec.InterArrival,
                  LogitScale:   0.1})

    // PermitWalkOnly must ALWAYS be false and its default is true. A walk-only
    // path satisfies an O-D pair without boarding anything and is written into
    // the skim indistinguishable from real transit level of service, so mode
    // choice reads a walk trip as a transit trip. Cube's own convention is the
    // opposite: a zero in-vehicle time zeroes the whole skim vector, which is
    // the no-service signal downstream steps rely on.
    o.AccessControl({PermitWalkOnly: false,
                     MaxWalkAccessPaths: spec.MaxWalkAccessPaths})

    // The two GENERATE blocks' MAXCOST values, which is the only place they
    // differ from each other. Access and egress share one block coded
    // DIRECTION=3, so both take the access cap.
    //
    // THE REST OF THIS CALL EXISTS TO TURN PLATFORM DEFAULTS OFF, and every
    // number in it was found by reading the baked configuration back off a
    // built .tnw rather than by reasoning about it. Leaving an option unset
    // does NOT mean the behaviour is absent; it means the platform's value
    // applies, and none of these has a counterpart in SACSIM.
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
    //   MAXTT = 240   max modal total impedance    RECOSTMAX defaults 999999
    //
    // S-08 decided NOT to bind Cube's REWAITMIN=5 / REWAITMAX=30, because Cube
    // clamps only during enumeration while evaluation reads the curves
    // unclamped. That stands -- but "not bound" left the PLATFORM clamping at
    // [2, 60] instead. Getting the unclamped behaviour requires SAYING SO.
    o.TimeGlobals({MaxAccessWalk: spec.MaxAccessWalk,
                   MaxEgressWalk: spec.MaxAccessWalk,
                   MaxTransferWalk: spec.MaxTransferWalk,
                   TransferPenalty: 0,
                   MinInitialWait: 0, MaxInitialWait: 999,
                   MinTransferWait: 0, MaxTransferWait: 999,
                   Layover: 0, DwellOn: 0, DwellOff: 0,
                   MaxModalTotal: 9999})

    // Headway drives everything TransCAD computes from frequency. The initial
    // wait then OVERRIDES what it would have computed, because Cube reads it
    // off IWAITCURVE 1, a real curve that half the headway does not reproduce
    // -- 7 minutes at a 15-minute headway against 7.5, 45 at 240 against 120.
    //
    // The field carries a period suffix even though a .tnw is one period,
    // because the class data calls InitialWaitOverride a "Route layer field"
    // while every sibling option in this same setter is a "Network route
    // field". It is registered under the identical name on both sides, so it
    // resolves either way.
    iw = "TN_IWAIT" + String(spec.Period)
    if spec.SkipInitialWaitOverride = 1
        then o.RouteTimeFields({Headway: "Headway"})
        else o.RouteTimeFields({Headway: "Headway", InitialWaitOverride: iw})

    // MUST come before every mode-level setter; ModeTimeFields, ModeWeights
    // and the mode fare options all throw "Mode table is not defined" ahead
    // of it.
    //
    // NEVER OMIT ModesUsedField. With no column named it falls back to Mode_ID
    // and reads every id of 2 or more as a PRIORITY, so a table numbered 1..N
    // comes back ranked by its own numbering. Nothing errors and the skim can
    // run for a very long time.
    //
    // TimeByMode names the mode-table column holding, per mode, the LINK FIELD
    // that mode reads its in-vehicle time from. That is how Cube's per-LINE
    // TIMEFAC reaches a per-LINK network (S-09). The column is per PERIOD
    // because a route can carry different factors in different periods.
    //
    // OnlyCombineSameMode is false. A TransCAD mode here is a (Cube mode, fare
    // system) pair, so "same mode" is far narrower than Cube's own notion, and
    // restricting combination to it would stop two bus routes on different
    // fare systems sharing a wait.
    o.ModeTable({TableName: spec.ModeTable,
                 TimeByMode: "IMP_FLD" + String(spec.Period),
                 ModesUsedField: used,
                 OnlyCombineSameMode: "false"})

    // BRDPEN as an InitialPenalty is charged ONCE PER PATH -- the option is
    // documented as the penalty for the FIRST boarding -- while Cube charges
    // it at every boarding. Every LATER boarding is charged in the
    // mode-transfer table's Time column instead, which is why the same BRDPEN
    // appears in two places and they are not duplicates.
    o.ModeTimeFields({InitialPenalty: "BRDPEN"})

    // Cube's RUNFACTOR, verbatim off the mode table: 1.0 on every transit mode
    // and 2.0 on the walk modes. The transit rows sitting at 1.0 is a fact
    // about SACSIM, not a placeholder.
    if spec.SkipModeWeights <> 1 then o.ModeWeights({Time: "RUNFACTOR"})

    // WAITFACTOR = 2.0 belongs HERE and nowhere else. Cube separates actual
    // wait from perceived wait and SACSIM skims the actual pair, IWAITA and
    // XWAITA, so the factor is a path-cost weight rather than part of the wait
    // value. Folding it into TN_IWAIT would have doubled every wait in the
    // skim and looked plausible doing it.
    o.GlobalWeights({InitialWait: spec.InitialWaitWeight,
                     TransferWait: spec.TransferWaitWeight,
                     WalkTimeFactor: spec.WalkTimeFactor})

    // NOT the platform default of 0.10. Cube builds trunk links from
    // overlapping route segments with a liberal tolerance, so a Cube rider at
    // a stop served by three 30-minute routes waits about 5 minutes rather
    // than 15. A low factor combines almost nothing and shows up as QUANTISED
    // wait values against a reference's curve points.
    o.Combination({CombinationFactor: spec.CombinationFactor})

    // All twenty SACSIM fare systems are STRUCTURE=flat, so there are no fare
    // matrices and no fare zones. TN_FARE is the route's own IBOARDFARE and is
    // charged ONCE PER PATH.
    //
    // ModeXFareField is an ENABLER, not a fare. The transfer-fare stage needs
    // three things at once and every partial combination is a byte-identical
    // do-nothing skim with Run() returning 1: this column nonzero somewhere, a
    // FareMethod on ModeTransfers, and a pair-fare column with no negative in
    // it. A column of zeros reads as the option being ABSENT.
    //
    // TransferFareValue is stated because a read-back showed the global
    // sitting at 0.4, a platform default nothing asked for.
    o.Fare({Type: "Flat",
            RouteFareField: "TN_FARE",
            ModeXFareField: "MODEXFARE",
            FareValue: 0,
            TransferFareValue: 0})

    // Cube's FAREFROMFS matrix and its per-boarding BRDPEN, in one table.
    // FareMethod is absent from the documented option list and appears only in
    // the class's shipped examples; it is nonetheless required. Add rather
    // than Replace because the base it adds to is 0 for a flat route fare at a
    // transfer, and Add is the form that stays right if a zonal system is ever
    // introduced.
    o.ModeTransfers({TableName:   spec.ModeTransfer,
                     FromMode:    "From",
                     ToMode:      "To",
                     AtStop:      "Stop",
                     PenaltyTime: "Time",
                     Fare:        "Fare",
                     FareMethod:  "Add"})

    ok = o.Run()
    if !ok
        then Throw("Model Transit Pathfinder: " + spec.Label +
                   ": SetPublicPathFinder.Run failed on " + spec.Network)
    o = null

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Turn every null and every negative sentinel in a matrix into a ZERO, across
// all cores. Call it on any matrix on its way to an OMX export.
//
// WHY THIS EXISTS, AND WHY IT IS NOT TIDYING
// -------------------------------------------
// TransCAD represents a missing matrix cell as a null. **OMX has no null**,
// and TransCAD's OMX writer emits one as the raw double
// -1.7976931348623157e+308, which is -DBL_MAX. DaySim reads every dataset
// into a `double[,]` with no missing-value handling at all, so it takes that
// value as a travel time, a distance, a toll or a fare.
//
// Measured on the first three converted skim families, 2026-08-19, over a
// 600 x 600 zone block:
//
//   skim.auto.h07.1.omx        6 of 12 cores, 600 cells each -- the DIAGONAL
//                              of the three cost and three toll cores, which
//                              the intrazonal fill does not reach
//   skim.tran.am4.onlyloc.omx  8 of 11 cores, 164,276 cells -- every pair the
//                              pathfinder could not serve
//   skim.bike.omx              the whole diagonal of any core that is
//                              entirely zero, because no neighbour qualifies
//
// None of it errors and none of it is visible in the `.mtx`, where a null
// displays as blank and reads as missing exactly as intended.
//
// ZERO IS CUBE'S OWN ANSWER, not a convenient one. `NOACCESS=0` on every
// PATHLOAD writes 0 for an unreachable pair; Cube's matrices are
// zero-initialised, so a `lowest()` that finds nothing leaves 0; and the
// transit convention downstream is that a zero in-vehicle time zeroes the
// whole vector for that pair. So the conversion is not choosing a fill value
// here -- it is restoring the one the source model uses.
//
// THE TEST IS `>= 0`, NEVER A NULL TEST. A null fails every comparison, so it
// falls to the else branch; -DBL_MAX fails it too. One expression covers both
// and never compares a matrix currency to null, which is not the scalar test
// it reads as.
//
// WHAT IT COSTS: S-13's deliberate nulls. `rabrds` and `cobrds` are left null
// on a mixed path to say "not known" rather than allocating a number, and
// this flattens them to 0. The distinction is not lost, because the rule that
// produced it is recoverable from the data -- an unknown cell is exactly one
// where `0 < railt < ivtt` -- but a reader of the matrix alone would no
// longer see it. Weighed against -DBL_MAX reaching a choice model, and
// against DaySim not reading those two cores at all, the flattening wins.
// S-13 and S-18 both say so.
// ---------------------------------------------------------------------------
Macro "Model Zero Nulls" (m)
    n = 0
    for c in m.GetCoreNames() do
        m.(c) := if m.(c) >= 0 then m.(c) else 0
        n = n + 1
    end
    Return(n)
endMacro


// ---------------------------------------------------------------------------
// A delimited TEXT file as a Table. THE ONE OPEN THE TABLE CLASS CANNOT DO,
// and therefore the one place a table open still goes through legacy
// `OpenTable`. The legacy surface stops at the open: the view name goes
// straight into the Table constructor and everything after is Tier 1.
//
// Moved here from `DaySimOutputs.rsc` when `TransitDemand` became the second
// consumer, which is the rule at the top of this file.
//
// There is NO "TSV" table type. `OpenTable(..., "TSV", ...)` compiles clean
// and fails at run time with `Unknown type: TSV.`, so the compiler cannot
// catch it. A tab separated file is type "CSV" with a tab `Delimiter`, and
// the DaySim text outputs are tab separated because `OutputTripDelimiter=9`
// and its siblings say so in the delivered `.properties` files.
//
// `OpenTable` WRITES a `.DCC` dictionary beside the data file even under
// Read Only, and a STALE one wins on the next open: it supplies the field
// names and types, so a changed header is ignored until it is gone. DaySim
// rewrites its outputs every feedback iteration under the same names, so the
// dictionary is deleted first, every time.
// ---------------------------------------------------------------------------
Macro "Model Open Text Table" (name, file, delim)
    if GetFileInfo(file) = null
        then Throw("Model Open Text Table: file not found: " + file)

    dcc = GetFilenamePart(file, "Path") + GetFilenamePart(file, "Title") +
          ".DCC"
    if GetFileInfo(dcc) <> null then DeleteFile(dcc)

    // Close a view of this name left over from an earlier step or an earlier
    // run BEFORE opening. Two reasons, and the second is the one that cost a
    // ten-hour run: a stale view holds the FILE open, and `OpenTable` given a
    // name already in use RENAMES the view it returns -- so a caller closing
    // by name afterwards would close the wrong one. See D-39.
    RunMacro("Model Close Text Table", name)

    vw = OpenTable(name, "CSV", {file, null},
                   {{"Delimiter", delim}, {"Read Only", "True"}})
    Return(CreateObject("Table", {View: vw}))
endMacro


// ---------------------------------------------------------------------------
// The other half of `Model Open Text Table`, and it is NOT optional. D-39.
//
// A `Table` object wrapping a view opened by `OpenTable` does not close that
// view when the object goes out of scope or is set to null: the object did
// not open it and does not own it. The view therefore outlives the macro,
// outlives the STEP, and holds an operating-system handle on the file for as
// long as the TransCAD process lives.
//
// THAT IS INVISIBLE UNTIL TWO STEPS SHARE ONE PROCESS. `Initialization` reads
// `raw_household.txt` and `raw_parcel.csv`; DaySim's `RawConverter` MD5s the
// same files and opens them with a share mode that denies any other handle.
// While every span was driven by its own `RunModel` invocation the leak was
// harmless, because the process ended and Windows released the handles. The
// first driver to put `Initialization` and `DaySim` in ONE process
// (`validation\run_full.rsc`, 2026-08-24) hit it on the first try:
//
//     System.IO.IOException: The process cannot access the file
//     '...\input\daysim\raw_household.txt' because it is being
//     used by another process.
//
// Call this when the caller is done with the table. Closing by NAME is safe
// because the opener guarantees the name was free.
// ---------------------------------------------------------------------------
Macro "Model Close Text Table" (name)
    vws = GetViewNames()
    if vws = null then Return(1)
    for v in vws do
        if v = name then do
            CloseView(name)
            Return(1)
        end
    end
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `todfactors.txt`, Cube's `zdati[1]`. Nine rows, one per highway period,
// keyed 1 to 9 in the same order as `Args.periods`.
//
// Read positionally because Cube reads it positionally (`z=#1, pb_pa=3, ...`,
// and `ap_pa=15, ap_ap=16` in the transit demand step). Column 2 is the
// period's own name and is skipped by both.
//
// The two leading `;` lines are a description and a column header, and the
// header is itself commented, which is why this is a hand parse rather than a
// table open.
//
// Moved here from `AuxiliaryDemand.rsc` when `TransitDemand` became the
// second consumer. `AuxiliaryDemand` reads the twelve auto and commercial
// columns; `TransitDemand` reads the last two, `ap_pa` and `ap_ap`. One
// parse, one column order.
// ---------------------------------------------------------------------------
Macro "Model Read TOD Factors" (Args, n_periods)
    names = {"pb_pa", "sh_pa", "sr_pa", "wk_pa", "pb_ap", "sh_ap", "sr_ap",
             "wk_ap", "cv2", "cv3", "xxcv", "xxau", "ap_pa", "ap_ap"}
    n_col = names.length + 2

    dim slot[n_periods]
    for k = 1 to n_periods do
        slot[k] = 0
    end
    out = null
    for nm in names do
        out.(nm) = CopyArray(slot)
    end

    count = 0
    fh = OpenFile(Args.TODFactors, "r")
    while not FileAtEOF(fh) do
        line = ReadLine(fh)
        parts = null
        if line <> null then parts = ParseString(line, " \t")
        if parts <> null and parts.length >= n_col then do
            if Left(parts[1], 1) <> ";" then do
                p = r2i(s2r(parts[1]))
                if p >= 1 and p <= n_periods then do
                    for k = 1 to names.length do
                        row = out.(names[k])
                        row[p] = s2r(parts[k + 2])
                        out.(names[k]) = row
                    end
                    count = count + 1
                end
            end
        end
    end
    CloseFile(fh)

    if count <> n_periods
        then Throw("Model Read TOD Factors: " + Args.TODFactors +
                   " parsed " + String(count) + " period rows, expected " +
                   String(n_periods) + ".")
    Return(out)
endMacro
