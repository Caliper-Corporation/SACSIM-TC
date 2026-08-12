// SACSIM23 conversion -- route system, stage 3 of 3: build and verify
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: creates
// TransitRoutes.rts and its companions under <scen>\input\transit\rts\ and
// CONSUMES the four input tables in that folder.
//
// RUN ORDER
//   1. rts1_export_geometry.rsc
//   2. rts2_build_tables.py       writes the inputs AND rts_expected.bin
//   3. rts3_build.rsc             <- this file
//   4. rts4_verify.rsc            the real topology check
//
// NOT RE-RUNNABLE ON ITS OWN. CreateRouteSystemFromTables consumes its inputs,
// so always re-run stage 2 first. Stage 2 wipes the folder, which is also why
// the folder holds nothing else: a shared folder lets the rename step collide
// with its own inputs.
//
// RUN IT IN A FRESHLY LAUNCHED TRANSCAD, and restart TransCAD after any failed
// build. A failed build writes <base>l.err and KEEPS THE HANDLE OPEN, so the
// next run cannot clear it and reads a STALE error file as fresh evidence.
// See DEFECT_REGISTER S-03; that mistake cost most of a session.
//
// COUNTS ARE NOT VERIFICATION. A route that matched no links still appears in
// the routes table, and the route layer carries only Route_ID and Route_Name
// -- no Length field -- so the obvious zero-length test is unavailable. The
// route-link companion cannot stand in either; see the note beside it below.
// rts4_verify.rsc is the real check.
//
// A rejected STOP is reported only through a modal, which a COM run
// auto-dismisses, so a build can look successful in its return value AND in
// every count while having thrown rows away. The .err check below is the only
// evidence of that.

Macro "SACSIM RTS 3 Build"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    report = "PROBE SACSIM rts stage 3"
    for i = 1 to n_scen do
        report = report + "\n" + RunMacro("SACSIM RTS 3 One", v_name[i], v_dir[i])
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 3"})

endMacro


Macro "SACSIM RTS 3 One" (label, scen)

    geo_db  = scen + "\\input\\networks\\TransitGeo.dbd"
    rs_dir  = scen + "\\input\\transit\\rts\\"
    exp_bin = scen + "\\input\\transit\\rts_expected.bin"
    rts     = rs_dir + "TransitRoutes.rts"
    lnk_lyr = "Highway"

    links_tbl  = rs_dir + "RouteLinks.bin"
    routes_tbl = rs_dir + "RoutesIn.bin"
    stops_tbl  = rs_dir + "TransitRoutesS.bin"
    phys_tbl   = rs_dir + "TransitRoutesC.bin"

    if GetFileInfo(geo_db) = null
        then Throw(label + ": no TransitGeo.dbd at " + geo_db)
    for f in {links_tbl, routes_tbl, stops_tbl, phys_tbl, exp_bin} do
        if GetFileInfo(f) = null
            then Throw(label + ": run rts2_build_tables.py first, missing " + f)
    end

    // The counts this build must reproduce, written by stage 2 rather than
    // carried here as per-scenario constants.
    et = CreateObject("Table", {FileName: exp_bin, ReadOnly: true})
    e_routes = et.ROUTES[1]
    e_hops   = et.HOPS[1]
    e_stops  = et.STOPS[1]
    e_phys   = et.PHYS[1]
    et = null

    // Record counts on the way in. A zero-byte input is the signature of a
    // previous build having consumed it, and that reads as a field error much
    // further downstream.
    chk = CreateObject("Table", {FileName: links_tbl, ReadOnly: true})
    n_in_links = chk.GetRecordCount()
    chk = null
    chk = CreateObject("Table", {FileName: routes_tbl, ReadOnly: true})
    n_in_routes = chk.GetRecordCount()
    chk = null

    if n_in_links <> e_hops
        then Throw(label + ": RouteLinks.bin holds " + String(n_in_links) +
                   " rows, expected " + String(e_hops) +
                   ". Re-run rts2_build_tables.py: the previous build " +
                   "consumed its inputs.")
    if n_in_routes <> e_routes
        then Throw(label + ": RoutesIn.bin holds " + String(n_in_routes) +
                   " rows, expected " + String(e_routes))

    // ---- build ------------------------------------------------------------
    // The option names carry spaces, so the options array is written in the
    // pair form rather than the {Key: value} shorthand.
    opts = {{"Label", "SACSIM " + label + " transit routes"},
            {"Name", "Routes"},
            {"Units", "miles"},
            {"Routes Table", routes_tbl},
            {"Stops Table", stops_tbl},
            {"Physical Stops Table", phys_tbl}}

    info = CreateRouteSystemFromTables(links_tbl, geo_db, lnk_lyr, rts, opts)
    if info = null then Throw(label + ": CreateRouteSystemFromTables returned null")
    rs_path = info[2]

    if GetFileInfo(rs_path) = null
        then Throw(label + ": returned " + rs_path + " but wrote no .rts. It " +
                   "does this silently when handed DBF inputs; check that " +
                   "stage 2 wrote FFB.")

    // ---- verify -----------------------------------------------------------
    // Loading the route system at all is itself the test for the missing
    // companion failure ("Error loading route system, some files are missing
    // or not on the search path"), which is what an absent <base>C produces.
    objLyrs = CreateObject("AddRSLayers", {FileName: rs_path})
    rlyr = objLyrs.RouteLayer
    slyr = objLyrs.StopLayer
    plyr = objLyrs.PhysicalStopLayer

    if rlyr = null or slyr = null or plyr = null
        then Throw(label + ": AddRSLayers returned a null layer name. Either " +
                   "the build rejected its input (read " + rs_dir +
                   "TransitRoutesl.err, and CHECK ITS TIMESTAMP -- a locked " +
                   "one survives from an earlier run) or the workspace already " +
                   "holds views named Routes / Stops / Physical Stops.")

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
    // NOT REPAIR IT. The build leaves its Route_ID column spanning the full
    // int32 range instead of 1..N, while the sibling TransitRoutesR.bin comes
    // out perfect. Its RECORD COUNT is still right and worth checking; its
    // contents are not. Overwriting it with the build's own input -- which
    // matches the verified topology exactly -- CORRUPTS the route system, even
    // from a fresh process. Leave it alone.
    lc = CreateObject("Table", {FileName: rs_dir + "TransitRoutesL.bin",
                                ReadOnly: true})
    n_hops = lc.GetRecordCount()
    lc = null

    // Any .err beside the route system means rows were rejected, whatever the
    // counts say. The name is not pinned, so list rather than guess.
    errs = GetDirectoryInfo(rs_dir + "*.err", "File")
    n_err = 0
    if errs <> null then n_err = errs.length

    // TransCAD's own structural check. "Connected" also tests that each route
    // is a connected path, which is the property a route built from a flat
    // link table can most plausibly lack.
    VerifyRouteSystem(rs_path, "Connected")

    line = label + ": routes " + String(n_routes) + "/" + String(e_routes) +
           "  hops " + String(n_hops) + "/" + String(e_hops) +
           "  stops " + String(n_stops) + "/" + String(e_stops) +
           "  phys " + String(n_phys) + "/" + String(e_phys) +
           "  err " + String(n_err)
    if n_routes <> e_routes or n_hops <> e_hops or n_stops <> e_stops or
       n_phys <> e_phys or n_err > 0
        then line = line + "   *** MISMATCH ***"

    Return(line)

endMacro
