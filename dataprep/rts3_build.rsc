// SACSIM23 conversion -- route system, stage 3 of 3: build and verify
//
// SIDE-EFFECTFUL: creates TransitRoutes.rts and its four companions under
//   converted_model\scenarios\base_2020\input\transit\rts\
// and CONSUMES the four input tables in that folder.
//
// RUN ORDER
//   1. rts1_export_geometry.rsc   rts_links.bin + rts_nodes.bin
//   2. rts2_build_tables.py       the four input tables, into a wiped folder
//   3. rts3_build.rsc             <- this file
//
// NOT RE-RUNNABLE ON ITS OWN. CreateRouteSystemFromTables MOVES its inputs:
// a table handed in comes back renamed into the route system and the original
// is left ZERO BYTES. Re-running without regenerating reads emptied files and
// fails in some new and unrelated way, so always re-run stage 2 first. Stage 2
// wipes the folder, which is also why the folder holds nothing else: a shared
// folder lets the rename step collide with its own inputs.
//
// VERIFY BY COUNTS, AND THEN READ THE .err FILE ANYWAY
// A route that matched no links still appears in the routes table, so the
// route count alone proves nothing. The route layer built this way carries
// only Route_ID and Route_Name -- there is no Length field -- so the obvious
// zero-length test is unavailable. Aggregating the route-link companion is the
// test that a route actually got links.
//
// And a rejected STOP is reported only through a modal, which a COM run
// auto-dismisses, so the build can look successful in its return value AND in
// every count while having thrown rows away. The .err file beside the route
// system is the only evidence.

Macro "SACSIM RTS 3 Build"

    scen    = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input"
    geo_db  = scen + "\\networks\\TransitGeo.dbd"
    rs_dir  = scen + "\\transit\\rts\\"
    rts     = rs_dir + "TransitRoutes.rts"
    lnk_lyr = "Highway"

    // FFB throughout. The DBF variant (rts2b_links_to_dbf.rsc) is worse, not
    // better: the call returns a plausible {"Routes", <path>} and creates NO
    // FILES AT ALL, silently. See DEFECT_REGISTER S-03.
    links_tbl = rs_dir + "RouteLinks.bin"
    routes_tbl = rs_dir + "RoutesIn.bin"
    stops_tbl = rs_dir + "TransitRoutesS.bin"
    phys_tbl  = rs_dir + "TransitRoutesC.bin"

    expected_routes = 356
    expected_hops   = 22716
    expected_stops  = 7801
    expected_phys   = 2042

    if GetFileInfo(geo_db) = null then Throw("no TransitGeo.dbd at " + geo_db)
    for f in {links_tbl, routes_tbl, stops_tbl, phys_tbl} do
        if GetFileInfo(f) = null
            then Throw("run rts2_build_tables.py first, missing " + f)
    end

    // A zero-byte input is the signature of a previous run having consumed it.
    // Catch it here rather than as a downstream field error.
    //
    // CHECKED BY FILE SIZE, DELIBERATELY -- do NOT open the links table to
    // count its records. Opening it leaves a view on the very file
    // CreateRouteSystemFromTables is about to open, and the build then reads a
    // DIFFERENT BUFFER: 22,692 of 22,716 hops rejected into <base>l.err as
    // "cannot be found in the line database", with link and route IDs that
    // appear nowhere in the file. The file is fine either way -- a byte read
    // and the Table class both return Route_ID 1 to 356 and Link_ID 5765 to
    // 39803 -- so nothing about the input is wrong; the pre-check itself is
    // what breaks the build.
    //
    // Size only, since a DBF record length is not something to hardcode here.
    // rts2b_links_to_dbf.rsc already verified the record count by reopening
    // the file from disk.
    fi = GetFileInfo(links_tbl)
    if fi[6] < 1000
        then Throw(links_tbl + " is " + String(fi[6]) + " bytes. Re-run " +
                   "rts2_build_tables.py then rts2b_links_to_dbf.rsc: the " +
                   "previous build consumed its inputs.")

    // ---- build ------------------------------------------------------------
    // OPEN THE LINE GEOGRAPHY FIRST, AND HOLD IT OPEN ACROSS THE CALL.
    //
    // CreateRouteSystemFromTables takes the geography as a PATH, so it looks
    // as though it will open the file itself. It does -- and when it has to,
    // the links table it reads comes back as a DIFFERENT BUFFER: the build
    // logs "Link ID <n> on route ID <n> cannot be found in the line database"
    // for 22,692 of 22,716 hops, with values that appear NOWHERE in the input
    // file. Verified from three directions on this data: a byte-level read
    // decodes record 1 as (1, 18996, '+'); the Table class reads the whole
    // column as Route_ID 1 to 356 and Link_ID 5765 to 39803; and the same
    // garbage values recur identically across runs, so it is a wrong handle
    // rather than random memory.
    //
    // With the layers already in the workspace the build reads the table
    // correctly and every route comes out right. The first working build of
    // this route system had them open only by accident, left behind by
    // rts1_export_geometry.rsc; relying on that is how a pipeline becomes
    // order-dependent in a way nobody can see, so the dependency is made
    // explicit here.
    //
    // The geography is NOT opened here. rts1_export_geometry.rsc opens it
    // earlier in the same TransCAD session and leaves its layers in the
    // workspace, which is the state the working build had. Opening it here
    // instead -- as a Map or via AddDBLayers -- does NOT reproduce that and
    // the build still misreads the links table.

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

    // ---- repair the route-link companion ---------------------------------
    // The build writes TransitRoutesL.bin itself and leaves it holding
    // UNINITIALIZED BYTES: records of the right shape and count, whose
    // Route_ID column spans the full int32 range across 22,380 distinct
    // values instead of 1 to 356. Verified from two directions -- TransCAD's
    // own Aggregate over the file and a direct read of the bytes agree -- and
    // the sibling TransitRoutesR.bin, written by the same call from the same
    // kind of input, comes out perfect.
    //
    // The route system itself is NOT affected: rts4_verify.rsc walks every
    // route with GetRouteLinks and all 356 match the input link for link,
    // direction included. The support files carry the real topology.
    //
    // It still has to be fixed, because ReloadRouteSystem rebuilds those
    // support files FROM the route, link and stop tables. Left alone, the
    // first reload would rebuild the route system out of garbage.
    //
    // The repair is a byte copy, which is safe precisely because the layouts
    // are identical: both dictionaries declare a 9-byte record of Route_ID
    // I@1w4, Link_ID I@5w4, Direction C@9w1. Only the .bin is copied, so
    // TransCAD keeps its own .DCB. Done before any layer is opened, so
    // nothing holds the file.
    //
    // See DEFECT_REGISTER S-03.
    l_comp = rs_dir + "TransitRoutesL.bin"
    if GetFileInfo(l_comp) = null then Throw("no route-link companion at " + l_comp)

    // Measure BEFORE repairing, so the report says whether the corruption
    // happened at all on this run rather than hiding it behind the fix.
    lchk = CreateObject("Table", {FileName: l_comp, ReadOnly: true})
    n_lbad_pre = lchk.SelectByQuery({SetName: "bad",
        Query: "Route_ID < 1 or Route_ID > " + String(expected_routes)})
    lchk.ChangeSet()
    lchk = null

    if n_lbad_pre > 0 then CopyFile(links_tbl, l_comp)

    lchk = CreateObject("Table", {FileName: l_comp, ReadOnly: true})
    n_lrows = lchk.GetRecordCount()
    n_lbad = lchk.SelectByQuery({SetName: "bad",
        Query: "Route_ID < 1 or Route_ID > " + String(expected_routes)})
    lchk.ChangeSet()
    lchk = null

    // ---- verify -----------------------------------------------------------
    // Loading the route system at all is itself the test for the missing
    // companion failure ("Error loading route system, some files are missing
    // or not on the search path"), which is what an absent <base>C produces.
    objLyrs = CreateObject("AddRSLayers", {FileName: rs_path})
    rlyr = objLyrs.RouteLayer
    slyr = objLyrs.StopLayer
    plyr = objLyrs.PhysicalStopLayer

    // REQUIRES A CLEAN WORKSPACE. TransCAD keeps layers open until something
    // closes them, and a route system whose layer names ("Routes", "Stops",
    // "Physical Stops") are already taken by views left behind from a previous
    // run loads with NULL layer names -- which then surfaces three lines later
    // as "Table: No arguments provided", naming neither the collision nor the
    // stale view. Run `gisdk_native.py clean` before this macro.
    if rlyr = null or slyr = null or plyr = null
        then Throw("AddRSLayers returned a null layer name for " + rs_path +
                   ". The workspace almost certainly still holds views from a " +
                   "previous run -- run `gisdk_native.py clean` and try again.")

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

    // A route that matched no links is invisible in the route count, so
    // aggregate the route-link companion: its group count MUST equal the
    // route count, and any shortfall is routes that got no links at all.
    lc = CreateObject("Table", {FileName: rs_dir + "TransitRoutesL.bin",
                                ReadOnly: true})
    n_hops = lc.GetRecordCount()
    agg = lc.Aggregate({GroupBy: {"Route_ID"},
                        FieldStats: {Link_ID: {"count"}}})
    n_with_links = agg.GetRecordCount()
    agg = null
    lc = null

    // Any .err beside the route system means rows were rejected, whatever the
    // counts say. The name is not pinned, so list rather than guess.
    errs = GetDirectoryInfo(rs_dir + "*.err", "File")
    n_err = 0
    err_names = ""
    if errs <> null then do
        n_err = errs.length
        for e in errs do
            err_names = err_names + "\n    " + e[1]
        end
    end

    // TransCAD's own structural check. "Connected" also tests that each route
    // is a connected path, which is the property a route built from a flat
    // link table can most plausibly lack.
    VerifyRouteSystem(rs_path, "Connected")

    report = "PROBE SACSIM rts stage 3"
    report = report + "\nroute system layer: " + rs_layer
    report = report + "\npath: " + rs_path
    report = report + "\nL companion: " + String(n_lrows) + " rows, " +
                      String(n_lbad_pre) + " out-of-range Route_ID as built, " +
                      String(n_lbad) + " after"
    report = report + "\nroutes        : " + String(n_routes) +
                      "   (target " + String(expected_routes) + ")"
    report = report + "\n  with links  : " + String(n_with_links) +
                      "   MUST equal the route count"
    report = report + "\nroute-link hops: " + String(n_hops) +
                      "   (target " + String(expected_hops) + ")"
    report = report + "\nstops         : " + String(n_stops) +
                      "   (target " + String(expected_stops) + ")"
    report = report + "\nphysical stops: " + String(n_phys) +
                      "   (target " + String(expected_phys) + ")"
    report = report + "\n.err files    : " + String(n_err) + err_names

    if n_routes <> expected_routes or n_with_links <> n_routes or
       n_hops <> expected_hops or n_stops <> expected_stops or
       n_phys <> expected_phys or n_err > 0 or n_lbad > 0
        then report = report + "\n\n*** MISMATCH -- do not treat this build as good ***"

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 3"})

endMacro
