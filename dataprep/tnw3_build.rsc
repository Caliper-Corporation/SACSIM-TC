// SACSIM23 conversion -- build the transit networks with Network.CreatePublic
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: writes one
// .tnw per transit period under <scen>\output\transit\.
//
// RUN ORDER
//   tnw1_route_attributes.py
//   tnw2_prepare.rsc            attributes, stop tags, link times
//   tnw3_build.rsc              <- this file
//
// ONE .tnw PER PERIOD. The route system is the source of truth and a .tnw is a
// derived, disposable file. SACSIM runs five transit periods -- am4, md6, pm3,
// ev2, ni9 -- and a route enters a period's network only when it runs in that
// period, which is what RouteFilter tests against the Headway<n> fields
// tnw2_prepare attached.
//
// WHAT THIS NETWORK IS, AND IS NOT
//
// It carries transit routes AND a walk network, and no drive network. All
// three follow the delivered Cube script rather than a judgement: step 12
// codes two walk GENERATE blocks and none for park-and-ride. The block near
// IncludeWalkLinks below carries the detail.
//
// IT IS NOT CONFIGURED WHEN THIS MACRO FINISHES. Network.CreatePublic and
// Network.SetPublicPathFinder are effectively one operation split by history:
// a built network that has not had the pathfinder run over it is on PLATFORM
// DEFAULTS, and for travel-demand work every one of those defaults is wrong --
// walk-only trips permitted, ZERO centroids designated so the path builder
// routes straight through zones, max cost 999, max transfers 5. Nothing
// errors; a skim over it returns numbers.
//
// RUN tnw4_pathfinder.rsc IMMEDIATELY AFTER THIS. Splitting build from config
// across two files is deliberate -- a behavioural parameter change should not
// force a network rebuild -- but it makes the ORDER a hard dependency rather
// than a convention.
//
// REBUILDING REVERTS PATHFINDER SETTINGS. Any re-run of this macro silently
// discards the configuration, because the settings live in the network file.
// Re-apply it after every rebuild, every time.
//
// See DEFECT_REGISTER S-04 for the link-time substitution these networks carry.

Macro "SACSIM TNW 3 Build"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    // The five SACSIM transit periods, in Cube's HEADWAY slot order.
    periods = {"am4", "md6", "pm3", "ev2", "ni9"}

    report = "PROBE SACSIM tnw build"
    for i = 1 to n_scen do
        for p = 1 to periods.length do
            report = report + "\n" +
                     RunMacro("SACSIM TNW 3 One", v_name[i], v_dir[i], p, periods[p])
        end
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM tnw build"})

endMacro


Macro "SACSIM TNW 3 One" (label, scen, period, pname)

    rts     = scen + "\\input\\transit\\rts\\TransitRoutes.rts"
    tfacs   = scen + "\\input\\transit\\timefac_fields.bin"
    out_dir = scen + "\\output\\transit\\"
    tnw     = out_dir + "transit_" + pname + ".tnw"

    if GetFileInfo(rts) = null then Throw(label + ": no route system at " + rts)
    if GetFileInfo(tfacs) = null then Throw(label + ": no " + tfacs)
    if GetDirectoryInfo(out_dir, "Directory") = null then CreateDirectory(out_dir)

    hw = "Headway" + String(period)

    o = CreateObject("Network.CreatePublic")

    // LayerRS FIRST, always. The class notes say so explicitly ("Has to be set
    // before all other properties") and the shipped models honour it.
    o.LayerRS        = rts
    o.OutNetworkName = tnw

    // Without UseModes the network carries no mode information and the
    // pathfinder's ModeTable throws, taking every per-mode skim core with it.
    // TransitModeField reads the ROUTE layer, NonTransitModeField the LINE
    // layer.
    //
    // BOTH POINT AT TN_ FIELDS, NOT AT CUBE'S OWN MODE NUMBERS. A TransCAD mode
    // here stands for one (Cube mode, fare system) pair, because Cube prices
    // transfers over twenty fare systems and TransCAD's only per-transfer fare
    // mechanism is keyed by mode. tnw1d_mode_table.py assigns the ids and
    // tnw2_prepare attaches them. The route layer keeps `Mode` as Cube coded it,
    // and nothing reads it.
    //
    // An earlier version pointed NonTransitModeField at `TransitMode`, which is
    // the transit_links.csv SPEED-override mode and has nothing to do with walk
    // legs.
    o.UseModes({TransitModeField: "TN_MODE", NonTransitModeField: "TN_LINKMODE"})

    // A route enters this period's network only if it runs in it.
    o.RouteFilter = hw + " > 0"

    o.AddRouteField({Name: "Headway", Field: hw})
    o.AddRouteField({Name: "TimeFac", Field: "TimeFac" + String(period)})
    o.AddRouteField({Name: "FareSystem", Field: "FareSystem"})
    o.AddRouteField({Name: "Operator", Field: "Operator"})

    // The initial-wait override, which tnw4_pathfinder binds as
    // RouteTimeFields({InitialWaitOverride: iw}). Registered here because a
    // field-taking pathfinder setter validates against the NETWORK's attribute
    // lists, not against the route layer, and its error names the OPTION rather
    // than the missing build step -- so the failure points at the wrong file.
    //
    // The network name deliberately KEEPS the period suffix even though each
    // .tnw carries exactly one period, unlike Headway and TimeFac above. The
    // class data describes InitialWaitOverride as a "Route layer field" while
    // every sibling option in that same setter is a "Network route field", so
    // which side it resolves against is unsettled. Identical names on both
    // sides make the question moot.
    iw = "TN_IWAIT" + String(period)
    o.AddRouteField({Name: iw, Field: iw})

    // The flat boarding fare, bound by Fare({Type: "Flat", RouteFareField:}).
    // Same reason as above: a fare field on the route layer alone draws
    // "'RouteFareField' is not in the route network", which reads as a wrong
    // option name.
    o.AddRouteField({Name: "TN_FARE", Field: "TN_FARE"})

    // REQUIRED. CanRun throws "PT: Missing stop to node tag information"
    // without it. tnw2_prepare populated Node_ID with TagRouteStopsWithNode.
    o.StopToNodeTagField = "Node_ID"

    // AddLinkField requires BOTH specs and throws if either is missing. Length
    // is added automatically as the first link attribute and cannot be added
    // here; naming it is silently skipped.
    o.AddLinkField({Name: "TransitTime",
                    TransitFields: "TransitTime", NonTransitFields: "WalkTime"})

    // ---- one link field per distinct Cube TIMEFAC (S-09) ------------------
    // TransitTime above stays as the global LinkImpedance. These carry the
    // SCALED times that ModeTable({TimeByMode:}) reads per mode, which is how
    // Cube's per-LINE time factor reaches a per-LINK network. The non-transit
    // spec is WalkTime on every one of them: TIMEFAC applies to transit lines,
    // and a walk leg's time must not be scaled by it.
    tfl = CreateObject("Table", {FileName: tfacs, ReadOnly: true})
    n_tf = tfl.GetRecordCount()
    f_name = tfl.FieldName
    tfl = null
    for i = 1 to n_tf do
        nm = Trim(f_name[i])
        o.AddLinkField({Name: nm, TransitFields: nm,
                        NonTransitFields: "WalkTime"})
    end

    // ---- the nontransit legs ----------------------------------------------
    // WALK IS ON. Cube's step 12 codes two GENERATE blocks, one for zonal
    // access/egress and one for stop-to-stop transfers, and both admit the same
    // links: everything except capclass mod 10 in {1,6,8,9}. tnw2_prepare
    // transcribes that test into WalkOK, so the filter here is a transcription
    // rather than invented access policy.
    //
    // The two blocks differ in their cost cap -- 40 minutes to reach a stop
    // from a zone, 10 minutes between stops -- and that difference has no home
    // on a link. It lives in tnw4_pathfinder's TimeGlobals instead, as
    // MaxAccessWalk / MaxEgressWalk / MaxTransferWalk.
    //
    // DRIVE IS OFF, and that is faithful rather than unfinished. PTsystem.txt
    // declares mode 15 (PNRS, park-and-ride zone to stop) but NO GENERATE block
    // in the delivered script emits legs for it, so Cube builds no drive access
    // either. Turning it on here would add supply the source does not have.
    // Registered as I-03. Note that IncludeDriveLinks without a DriveLinkFilter
    // builds a broken drive-link reference, so if it is ever turned on it needs
    // the filter in the same edit.
    o.IncludeWalkLinks  = true
    o.WalkLinkFilter    = "WalkOK = 1"
    o.IncludeDriveLinks = false

    ok = o.CanRun()
    if !ok then Throw(label + " " + pname + ": CanRun refused the configuration")

    ok = o.Run()
    if !ok then Throw(label + " " + pname + ": Run failed")

    res = o.GetResults()
    o = null

    if GetFileInfo(tnw) = null
        then Throw(label + " " + pname + ": no .tnw written at " + tnw)

    // How many routes should have entered: the ones with a headway in this
    // period. Read from the route layer rather than assumed.
    objLyrs = CreateObject("AddRSLayers", {FileName: rts})
    rt = CreateObject("Table", objLyrs.RouteLayer)
    n_run = rt.SelectByQuery({SetName: "runs", Query: "[" + hw + "] > 0"})
    rt.ChangeSet()
    rt = null
    objLyrs = null

    sz = GetFileInfo(tnw)

    Return(label + " " + pname + ": routes with service " + String(n_run) +
           "   timefac link fields " + String(n_tf) +
           "   .tnw " + String(sz[6]) + " bytes")

endMacro
