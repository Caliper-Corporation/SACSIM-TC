// SACSIM23 conversion -- route system, verification
//
// READ-ONLY. Opens the route system and the input links table and compares
// them link for link.
//
// WHY A SEPARATE, STRONGER CHECK THAN THE BUILD'S OWN COUNTS
// The stage 3 build reported every target count correctly -- 356 routes,
// 22,716 hops, 7,801 stops, 2,042 physical stops, no .err file -- while its
// route-link companion TransitRoutesL.bin came back holding UNINITIALIZED
// BYTES: 22,716 records of the right shape whose Route_ID column spans
// -2147305175 to 2147324935 across 22,380 distinct values instead of 1 to 356.
// TransCAD's own Table read agrees with an outside read of the file, so the
// file really is garbage rather than a reader problem, and the sibling
// TransitRoutesR.bin reads perfectly through the same reader.
//
// That matters because ReloadRouteSystem rebuilds the support files FROM the
// route, link and stop tables. If the L companion is the authority, this route
// system is already corrupt and any reload destroys it. If the support files
// are the authority and L is scratch, the route system is sound.
//
// GetRouteLinks reads the route system's own topology, so it settles which.
// Each element is {Link ID, traverse direction as 1 or -1, side, start
// milepost, end milepost, unused}.

Macro "SACSIM RTS 4 Verify"

    scen   = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input"
    rs_dir = scen + "\\transit\\rts\\"
    rts    = rs_dir + "TransitRoutes.rts"
    src    = rs_dir + "RouteLinks.bin"

    if GetFileInfo(rts) = null then Throw("no route system at " + rts)
    if GetFileInfo(src) = null
        then Throw("no input links table at " + src + " -- re-run rts2_build_tables.py")

    // ---- the input, which the build left intact ---------------------------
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

    rt = CreateObject("Table", rlyr)
    n_routes = rt.GetRecordCount()
    v_name = rt.Route_Name
    v_rtid = rt.Route_ID

    n_ok = 0
    n_nolinks = 0
    n_badcount = 0
    n_badlink = 0
    n_baddir = 0
    total_hops = 0
    first_bad = ""

    for i = 1 to n_routes do
        nm = v_name[i]
        r  = r2i(v_rtid[i])
        links = GetRouteLinks(rlyr, nm)
        if links = null then do
            n_nolinks = n_nolinks + 1
            if first_bad = "" then first_bad = nm + ": no links at all"
            continue
        end
        total_hops = total_hops + links.length
        if links.length <> r_cnt[r] then do
            n_badcount = n_badcount + 1
            if first_bad = ""
                then first_bad = nm + ": " + String(links.length) +
                                 " links, input has " + String(r_cnt[r])
            continue
        end
        bad_l = 0
        bad_d = 0
        for k = 1 to links.length do
            one = links[k]
            want_l = r2i(v_lid[r_start[r] + k - 1])
            want_d = v_dir[r_start[r] + k - 1]
            if r2i(one[1]) <> want_l then bad_l = bad_l + 1
            // GetRouteLinks reports the traverse direction as 1 or -1; the
            // input table carries the same thing as "+" or "-".
            if (one[2] > 0 and want_d <> "+") or (one[2] < 0 and want_d <> "-")
                then bad_d = bad_d + 1
        end
        if bad_l > 0 then do
            n_badlink = n_badlink + 1
            if first_bad = ""
                then first_bad = nm + ": " + String(bad_l) + " link IDs differ"
        end
        else if bad_d > 0 then do
            n_baddir = n_baddir + 1
            if first_bad = ""
                then first_bad = nm + ": " + String(bad_d) + " directions differ"
        end
        else n_ok = n_ok + 1
    end

    rt = null
    in_tbl = null
    objLyrs = null

    report = "PROBE SACSIM rts verify"
    report = report + "\ninput hops    : " + String(n_in)
    report = report + "\nroutes        : " + String(n_routes)
    report = report + "\nhops in the route system: " + String(total_hops)
    report = report + "\nroutes matching link for link: " + String(n_ok)
    report = report + "\n  no links     : " + String(n_nolinks)
    report = report + "\n  wrong count  : " + String(n_badcount)
    report = report + "\n  wrong link ID: " + String(n_badlink)
    report = report + "\n  wrong direction: " + String(n_baddir)
    if first_bad <> "" then report = report + "\nfirst problem : " + first_bad

    ShowMessage(report, , {Caption: "Debug: SACSIM rts verify"})

endMacro
