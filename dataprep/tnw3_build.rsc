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
// It is a TRANSIT-ONLY network: IncludeWalkLinks and IncludeDriveLinks are
// both off. That is deliberate, not an oversight. Cube generates its
// nontransit legs with GENERATE statements governed by PTsystem.txt and the
// PTfactor files, none of which is converted yet, so any walk or drive filter
// written today would be invented access policy rather than a conversion.
// Adding them is R2.2's remainder.
//
// IT IS ALSO NOT CONFIGURED. Network.CreatePublic and
// Network.SetPublicPathFinder are effectively one operation split by history:
// a built network that has not had the pathfinder run over it is on PLATFORM
// DEFAULTS, and for travel-demand work every one of those defaults is wrong --
// walk-only trips permitted, ZERO centroids designated so the path builder
// routes straight through zones, max cost 999, max transfers 5. Nothing
// errors; a skim over it returns numbers. The pathfinder needs the fare,
// weight and transfer settings out of PTfare.txt and the PTfactor files, so it
// waits on the same conversion. Until then these networks are a structural
// result, not a usable supply model.
//
// REBUILDING REVERTS PATHFINDER SETTINGS. Once the pathfinder does run, any
// re-run of this macro silently discards its configuration, because the
// settings live in the network file. Re-apply it after every rebuild.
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
    out_dir = scen + "\\output\\transit\\"
    tnw     = out_dir + "transit_" + pname + ".tnw"

    if GetFileInfo(rts) = null then Throw(label + ": no route system at " + rts)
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
    // layer, where TransitMode is the coded mode from transit_links.csv.
    o.UseModes({TransitModeField: "Mode", NonTransitModeField: "TransitMode"})

    // A route enters this period's network only if it runs in it.
    o.RouteFilter = hw + " > 0"

    o.AddRouteField({Name: "Headway", Field: hw})
    o.AddRouteField({Name: "TimeFac", Field: "TimeFac" + String(period)})
    o.AddRouteField({Name: "FareSystem", Field: "FareSystem"})
    o.AddRouteField({Name: "Operator", Field: "Operator"})

    // REQUIRED. CanRun throws "PT: Missing stop to node tag information"
    // without it. tnw2_prepare populated Node_ID with TagRouteStopsWithNode.
    o.StopToNodeTagField = "Node_ID"

    // AddLinkField requires BOTH specs and throws if either is missing. Length
    // is added automatically as the first link attribute and cannot be added
    // here; naming it is silently skipped.
    o.AddLinkField({Name: "TransitTime",
                    TransitFields: "TransitTime", NonTransitFields: "WalkTime"})

    // Transit-only, deliberately. See the header: the nontransit-leg rules
    // live in PT support files that are not converted yet, so a walk or drive
    // filter here would be invented policy.
    o.IncludeWalkLinks  = false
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
           "   .tnw " + String(sz[6]) + " bytes")

endMacro
