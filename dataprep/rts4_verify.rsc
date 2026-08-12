// SACSIM23 conversion -- route system verification, every scenario
//
// READ-ONLY. Opens each scenario's route system and its input links table and
// compares them link for link.
//
// THIS IS THE REAL CHECK. Stage 3's counts cannot see a wrong link ID or a
// wrong traverse direction, and the route-link companion is written with a
// garbage Route_ID column so it cannot stand in either (DEFECT_REGISTER S-03).
// GetRouteLinks reads the route system's own topology, which is the only thing
// worth comparing. Each element is {Link ID, traverse direction as 1 or -1,
// side, start milepost, end milepost, unused}.
//
// Run it in a freshly launched TransCAD, after rts3_build.rsc.

Macro "SACSIM RTS 4 Verify"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    report = "PROBE SACSIM rts verify"
    for i = 1 to n_scen do
        report = report + "\n" + RunMacro("SACSIM RTS 4 One", v_name[i], v_dir[i])
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM rts verify"})

endMacro


Macro "SACSIM RTS 4 One" (label, scen)

    rs_dir = scen + "\\input\\transit\\rts\\"
    rts    = rs_dir + "TransitRoutes.rts"
    src    = rs_dir + "RouteLinks.bin"

    if GetFileInfo(rts) = null then Throw(label + ": no route system at " + rts)
    if GetFileInfo(src) = null
        then Throw(label + ": no input links table at " + src +
                   " -- re-run rts2_build_tables.py")

    // ---- the input, which the build leaves intact -------------------------
    // Rows are contiguous and in order per route, so a start offset and a
    // count per route is enough to address any route's slice.
    in_tbl = CreateObject("Table", {FileName: src, ReadOnly: true})
    n_in  = in_tbl.GetRecordCount()
    v_rid = in_tbl.Route_ID
    v_lid = in_tbl.Link_ID
    v_dir = in_tbl.Direction

    max_rid = r2i(ArrayMax(v2a(v_rid)))
    dim r_start[max_rid], r_cnt[max_rid]
    for i = 1 to n_in do
        r = r2i(v_rid[i])
        if r_cnt[r] = null then do
            r_start[r] = i
            r_cnt[r] = 0
        end
        r_cnt[r] = r_cnt[r] + 1
    end

    // ---- the route system's own topology ---------------------------------
    objLyrs = CreateObject("AddRSLayers", {FileName: rts})
    rlyr = objLyrs.RouteLayer
    if rlyr = null
        then Throw(label + ": AddRSLayers returned a null layer name for " + rts)

    rt = CreateObject("Table", rlyr)
    n_routes = rt.GetRecordCount()
    v_name = rt.Route_Name
    v_rtid = rt.Route_ID

    n_ok = 0
    n_bad = 0
    total_hops = 0
    first_bad = ""

    for i = 1 to n_routes do
        nm = v_name[i]
        r  = r2i(v_rtid[i])
        links = GetRouteLinks(rlyr, nm)
        if links = null then do
            n_bad = n_bad + 1
            if first_bad = "" then first_bad = nm + " has no links"
            continue
        end
        total_hops = total_hops + links.length
        if links.length <> r_cnt[r] then do
            n_bad = n_bad + 1
            if first_bad = ""
                then first_bad = nm + ": " + String(links.length) +
                                 " links, input has " + String(r_cnt[r])
            continue
        end
        bad = 0
        for k = 1 to links.length do
            one = links[k]
            want_l = r2i(v_lid[r_start[r] + k - 1])
            want_d = v_dir[r_start[r] + k - 1]
            if r2i(one[1]) <> want_l then bad = bad + 1
            // GetRouteLinks reports the traverse direction as 1 or -1; the
            // input table carries the same thing as "+" or "-".
            if (one[2] > 0 and want_d <> "+") or (one[2] < 0 and want_d <> "-")
                then bad = bad + 1
        end
        if bad > 0 then do
            n_bad = n_bad + 1
            if first_bad = ""
                then first_bad = nm + ": " + String(bad) + " link/direction mismatches"
        end
        else n_ok = n_ok + 1
    end

    rt = null
    in_tbl = null
    objLyrs = null

    line = label + ": " + String(n_ok) + "/" + String(n_routes) +
           " routes match, hops " + String(total_hops) + "/" + String(n_in)
    if n_bad > 0 or total_hops <> n_in
        then line = line + "   *** " + String(n_bad) + " BAD: " + first_bad + " ***"

    Return(line)

endMacro
