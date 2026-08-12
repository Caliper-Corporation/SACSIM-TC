// SACSIM23 conversion -- route system, stage 3 of 3: build and verify
//
// SIDE-EFFECTFUL: creates TransitRoutes.rts and its companions under
//   converted_model\scenarios\base_2020\input\transit\rts\
// and CONSUMES the four input tables in that folder.
//
// RUN ORDER
//   1. rts1_export_geometry.rsc   rts_links.bin + rts_nodes.bin
//   2. rts2_build_tables.py       the four input tables, into a wiped folder
//   3. rts3_build.rsc             <- this file
//
// NOT RE-RUNNABLE ON ITS OWN. CreateRouteSystemFromTables consumes its inputs,
// so always re-run stage 2 first. Stage 2 wipes the folder, which is also why
// the folder holds nothing else: a shared folder lets the rename step collide
// with its own inputs.
//
// COUNTS ARE NOT VERIFICATION. A route that matched no links still appears in
// the routes table, and the route layer built this way carries only Route_ID
// and Route_Name -- there is no Length field -- so the obvious zero-length
// test is unavailable. The route-link companion cannot stand in either; see
// the long note beside it below. rts4_verify.rsc is the real check: it walks
// every route with GetRouteLinks and compares against the input link for link.
//
// A rejected STOP is reported only through a modal, which a COM run
// auto-dismisses, so a build can look successful in its return value AND in
// every count while having thrown rows away. The .err file beside the route
// system is the only evidence, so it is checked here explicitly.
//
// DO NOT "REPAIR" THE ROUTE-LINK COMPANION between the build and the load.
// Doing so is what turned a working build into a session of false leads: it
// corrupts the route system, AddRSLayers then returns null layer names, and
// the resulting <base>l.err is locked open by TransCAD so the next run cannot
// clear it and reads a STALE error file as fresh evidence. See
// DEFECT_REGISTER S-03.

Macro "SACSIM RTS 3 Build"

    scen    = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input"
    geo_db  = scen + "\\networks\\TransitGeo.dbd"
    rs_dir  = scen + "\\transit\\rts\\"
    rts     = rs_dir + "TransitRoutes.rts"
    lnk_lyr = "Highway"

    links_tbl  = rs_dir + "RouteLinks.bin"
    routes_tbl = rs_dir + "RoutesIn.bin"
    stops_tbl  = rs_dir + "TransitRoutesS.bin"
    phys_tbl   = rs_dir + "TransitRoutesC.bin"

    expected_routes = 356
    expected_hops   = 22716
    expected_stops  = 7801
    expected_phys   = 2042

    if GetFileInfo(geo_db) = null then Throw("no TransitGeo.dbd at " + geo_db)
    for f in {links_tbl, routes_tbl, stops_tbl, phys_tbl} do
        if GetFileInfo(f) = null
            then Throw("run rts2_build_tables.py first, missing " + f)
    end

    // Record counts on the way in. A zero-byte input is the signature of a
    // previous build having consumed it, and that reads as a field error much
    // further downstream.
    chk = CreateObject("Table", {FileName: links_tbl, ReadOnly: true})
    n_in_links = chk.GetRecordCount()
    chk = null
    chk = CreateObject("Table", {FileName: routes_tbl, ReadOnly: true})
    n_in_routes = chk.GetRecordCount()
    chk = null
    chk = CreateObject("Table", {FileName: stops_tbl, ReadOnly: true})
    n_in_stops = chk.GetRecordCount()
    chk = null

    if n_in_links <> expected_hops
        then Throw("RouteLinks.bin holds " + String(n_in_links) + " rows, expected " +
                   String(expected_hops) + ". Re-run rts2_build_tables.py: the " +
                   "previous build consumed its inputs.")
    if n_in_routes <> expected_routes
        then Throw("RoutesIn.bin holds " + String(n_in_routes) + " rows, expected " +
                   String(expected_routes))
    if n_in_stops <> expected_stops
        then Throw("TransitRoutesS.bin holds " + String(n_in_stops) +
                   " rows, expected " + String(expected_stops))

    // ---- build ------------------------------------------------------------
    // The option names carry spaces, so the options array is written in the
    // pair form rather than the {Key: value} shorthand.
    opts = {{"Label", "SACSIM 2020 transit routes from 2020_tranline.lin"},
            {"Name", "Routes"},
            {"Units", "miles"},
            {"Routes Table", routes_tbl},
            {"Stops Table", stops_tbl},
            {"Physical Stops Table", phys_tbl}}

    info = CreateRouteSystemFromTables(links_tbl, geo_db, lnk_lyr, rts, opts)
    if info = null then Throw("CreateRouteSystemFromTables returned null")
    rs_layer = info[1]
    rs_path  = info[2]

    if GetFileInfo(rs_path) = null
        then Throw("CreateRouteSystemFromTables returned " + rs_path +
                   " but wrote no .rts. It does this silently when handed DBF " +
                   "inputs; check that stage 2 wrote FFB.")

    // ---- verify -----------------------------------------------------------
    // Loading the route system at all is itself the test for the missing
    // companion failure ("Error loading route system, some files are missing
    // or not on the search path"), which is what an absent <base>C produces.
    objLyrs = CreateObject("AddRSLayers", {FileName: rs_path})
    rlyr = objLyrs.RouteLayer
    slyr = objLyrs.StopLayer
    plyr = objLyrs.PhysicalStopLayer

    if rlyr = null or slyr = null or plyr = null
        then Throw("AddRSLayers returned a null layer name for " + rs_path +
                   ". Either the build rejected its input (read " + rs_dir +
                   "TransitRoutesl.err) or the workspace already holds views " +
                   "named Routes / Stops / Physical Stops from a previous run.")

    rt = CreateObject("Table", rlyr)
    n_routes = rt.GetRecordCount()
    rt = null

    st = CreateObject("Table", slyr)
    n_stops = st.GetRecordCount()
    st = null

    pt = CreateObject("Table", plyr)
    n_phys = pt.GetRecordCount()
    pt = null

    objLyrs = null

    // THE ROUTE-LINK COMPANION IS NOT A WITNESS. DO NOT AGGREGATE IT, AND DO
    // NOT REPAIR IT.
    //
    // The build writes TransitRoutesL.bin itself and leaves its Route_ID
    // column spanning the full int32 range across 22,380 distinct values
    // instead of 1 to 356 -- reproducible on TransCAD 10.0 and Dev 20.0, while
    // the sibling TransitRoutesR.bin comes out perfect. Its RECORD COUNT is
    // still right and still worth checking; its contents are not.
    //
    // The route system itself is unaffected. rts4_verify.rsc walks every route
    // with GetRouteLinks and all 356 match the input link for link, direction
    // included, so the support files carry the real topology. THAT is the
    // verification; this file is not.
    //
    // Overwriting the companion with the build's own input -- which matches
    // the verified topology exactly -- CORRUPTS THE ROUTE SYSTEM: every route
    // then fails to resolve ("Cannot find route 1"), even when the copy is
    // done in a fresh process with nothing open. The support files are bound
    // to this file as the build wrote it. Leave it alone.
    lc = CreateObject("Table", {FileName: rs_dir + "TransitRoutesL.bin",
                                ReadOnly: true})
    n_hops = lc.GetRecordCount()
    lc = null

    // Any .err beside the route system means rows were rejected, whatever the
    // counts say. The name is not pinned, so list rather than guess.
    errs = GetDirectoryInfo(rs_dir + "*.err", "File")
    n_err = 0
    err_names = ""
    if errs <> null then do
        n_err = errs.length
        for e in errs do
            err_names = err_names + "\n    " + e[1] + "  " + String(e[2]) + " bytes"
        end
    end

    // TransCAD's own structural check. "Connected" also tests that each route
    // is a connected path, which is the property a route built from a flat
    // link table can most plausibly lack.
    VerifyRouteSystem(rs_path, "Connected")

    report = "PROBE SACSIM rts stage 3"
    report = report + "\nroute system layer: " + rs_layer
    report = report + "\npath: " + rs_path
    report = report + "\nroutes        : " + String(n_routes) +
                      "   (target " + String(expected_routes) + ")"
    report = report + "\nroute-link hops: " + String(n_hops) +
                      "   (target " + String(expected_hops) + ")"
    report = report + "\nstops         : " + String(n_stops) +
                      "   (target " + String(expected_stops) + ")"
    report = report + "\nphysical stops: " + String(n_phys) +
                      "   (target " + String(expected_phys) + ")"
    report = report + "\n.err files    : " + String(n_err) + err_names

    if n_routes <> expected_routes or
       n_hops <> expected_hops or n_stops <> expected_stops or
       n_phys <> expected_phys or n_err > 0
        then report = report + "\n\n*** MISMATCH -- do not treat this build as good ***"

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 3"})

endMacro
