// SACSIM23 conversion -- prepare each route system for the transit network
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: adds fields to
// the ROUTE and STOP layers of TransitRoutes.rts and a TransitTime field to
// the TransitGeo link layer.
//
// RUN ORDER
//   ... rts1 -> rts2 -> rts3 -> rts4 (route systems built and verified)
//   tnw1_route_attributes.py   route_attrs.bin from the .LIN deck
//   tnw2_prepare.rsc           <- this file
//   tnw3_build.rsc             Network.CreatePublic
//
// THREE THINGS THE BUILD CANNOT PROCEED WITHOUT
//
// 1. ROUTE ATTRIBUTES. A route system built by CreateRouteSystemFromTables
//    carries only Route_ID and Route_Name, so there is no Mode for UseModes to
//    stamp and no headway for RouteFilter to test. These come from the .LIN
//    deck via tnw1_route_attributes.py.
//
// 2. STOP-TO-NODE TAGS. Network.CreatePublic's StopToNodeTagField is required:
//    CanRun throws "PT: Missing stop to node tag information" without it.
//    TagRouteStopsWithNode populates it and returns the number of stops it
//    could NOT tag, which is the number to watch.
//
// 3. A LINK TIME FIELD. AddLinkField needs one, and it needs both a transit
//    and a non-transit spec.
//
// THE LINK TIME IS A DOCUMENTED SUBSTITUTION -- SEE S-04.
// Cube step 11 derives each period's transit time from the CONGESTED times in
// five assignment output networks (vo.h07.net, vo.md5.net, vo.h15.net,
// vo.ev2.net, vo.n11.net). NONE of those is in the delivery; only the base
// networks are. So the congested term cannot be reproduced yet.
//
// What IS reproduced is the rest of step 11's chain, with the congested time
// standing at free flow. That is exact rather than approximate under no
// congestion, because the chain is
//     am4time = max(fftime, 0.35*fftime + 0.65*congested)
// and substituting congested = fftime returns fftime. The transit_links speed
// override and the 15 mph floor for disabled links are reproduced as coded.
// When the converted assignment produces the equivalent of vo.*.net, only the
// congested term has to be swapped in.

Macro "SACSIM TNW 2 Prepare"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    report = "PROBE SACSIM tnw prepare"
    for i = 1 to n_scen do
        report = report + "\n" + RunMacro("SACSIM TNW 2 One", v_name[i], v_dir[i])
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM tnw prepare"})

endMacro


Macro "SACSIM TNW 2 One" (label, scen)

    geo_db  = scen + "\\input\\networks\\TransitGeo.dbd"
    rts     = scen + "\\input\\transit\\rts\\TransitRoutes.rts"
    attrs   = scen + "\\input\\transit\\route_attrs.bin"

    for f in {geo_db, rts, attrs} do
        if GetFileInfo(f) = null then Throw(label + ": missing " + f)
    end

    // ---- link time on the transit geography -------------------------------
    // Done first, and in its own map, so the route system is not open while
    // the line layer is edited.
    gmap = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})
    ltbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})

    ltbl.DropFields({FieldNames: {"TransitTime", "WalkTime"}, NotFoundError: false})
    ltbl.AddFields({Fields: {
        {FieldName: "TransitTime", Type: "Real", Width: 10, Decimals: 4,
         Description: "Minutes on a transit vehicle. Cube step 11's chain with "  +
                      "the congested term at free flow, because the five "        +
                      "vo.*.net assignment networks it reads are not in the "     +
                      "delivery. Exact under no congestion: "                     +
                      "max(ff, 0.35*ff + 0.65*congested) with congested = ff "    +
                      "returns ff. See DEFECT_REGISTER S-04."},
        {FieldName: "WalkTime", Type: "Real", Width: 10, Decimals: 4,
         Description: "Minutes on foot at 3 mph over the coded Length2. The "     +
                      "walk speed is a PLACEHOLDER: the real value lives in "     +
                      "PTsystem.txt, which is not converted yet. See S-04."}
    }})

    // Free-flow minutes from the coded length and the coded speed. Length2 is
    // the coded distance, never the geometric Length.
    v_len = nz(ltbl.Length2)
    v_spd = nz(ltbl.[AB SPEED])
    v_tsp = nz(ltbl.TransitSpeed)

    n = v_len.length
    dim tt[n], wt[n]
    n_override = 0
    n_floor = 0
    for i = 1 to n do
        d = v_len[i]
        t = 0
        if v_spd[i] > 0 then t = d * 60 / v_spd[i]
        // transit_links.csv speed overrides everything else in step 11
        if v_tsp[i] > 0 then do
            t = d * 60 / v_tsp[i]
            n_override = n_override + 1
        end
        // step 11's floor: 15 mph when no time could be derived
        if t = 0 then do
            t = d * 4
            n_floor = n_floor + 1
        end
        tt[i] = t
        wt[i] = d * 20            // 3 mph -> 20 minutes per mile
    end
    ltbl.TransitTime = a2v(tt)
    ltbl.WalkTime    = a2v(wt)

    ltbl = null
    gmap = null

    // ---- clear the consumed stops table's husk ----------------------------
    // THIS MUST HAPPEN BEFORE THE ROUTE SYSTEM IS OPENED. Added stop fields
    // live in a hard-linked companion named <base>S, and the build leaves an
    // input table of exactly that name beside the route system, so a later
    // AddFields on the stop layer fails with "Unable to modify table (by
    // adding a hard-link) when the ...TransitRoutesS.BIN, .DCB or .BX files
    // exist". Once AddRSLayers has opened the route system the file is held
    // open too, and the delete then fails with error code 32 instead.
    //
    // Do what the message says. The stop GEOGRAPHY is in TransitRoutesS.DBD
    // and its own companions, which are NOT touched here, and TransitRoutesC
    // is left alone because the route system loads through it. Only the flat
    // input husk goes.
    rs_dir = scen + "\\input\\transit\\rts\\"
    n_husk = 0
    for ext in {".bin", ".DCB", ".BXU", ".BX"} do
        f = rs_dir + "TransitRoutesS" + ext
        if GetFileInfo(f) <> null then do
            DeleteFile(f)
            n_husk = n_husk + 1
        end
    end

    // ---- route attributes --------------------------------------------------
    objLyrs = CreateObject("AddRSLayers", {FileName: rts})
    rlyr = objLyrs.RouteLayer
    slyr = objLyrs.StopLayer
    if rlyr = null or slyr = null
        then Throw(label + ": AddRSLayers returned a null layer name for " + rts)

    at = CreateObject("Table", {FileName: attrs, ReadOnly: true})
    n_attr = at.GetRecordCount()

    rt = CreateObject("Table", rlyr)
    n_routes = rt.GetRecordCount()
    if n_attr <> n_routes
        then Throw(label + ": route_attrs.bin has " + String(n_attr) +
                   " rows, the route layer has " + String(n_routes) +
                   ". Re-run tnw1_route_attributes.py.")

    // The attribute table is keyed by Route_ID in the same order the route
    // system was built from, so an index array by Route_ID aligns them without
    // a join. joined_views.md prefers exactly this for a small dense key space.
    a_rid = at.Route_ID
    a_mode = at.Mode
    a_oper = at.Operator
    a_fare = at.FareSystem
    max_rid = r2i(ArrayMax(v2a(a_rid)))

    flds = {"Mode", "Operator", "FareSystem",
            "Headway1", "Headway2", "Headway3", "Headway4", "Headway5",
            "TimeFac1", "TimeFac2", "TimeFac3", "TimeFac4", "TimeFac5"}
    rt.DropFields({FieldNames: flds, NotFoundError: false})
    rt.AddFields({Fields: {
        {FieldName: "Mode", Type: "Integer",
         Description: "Cube LINE MODE=. UseModes stamps the network from this."},
        {FieldName: "Operator", Type: "Integer", Description: "Cube LINE OPERATOR="},
        {FieldName: "FareSystem", Type: "Integer",
         Description: "Cube LINE FARESYSTEM=; indexes PTfare.txt, not yet converted"},
        {FieldName: "Headway1", Type: "Real", Width: 8, Decimals: 2,
         Description: "Headway in transit period 1 (am4), minutes. 0 means the " +
                      "route does not run, which is what RouteFilter tests."},
        {FieldName: "Headway2", Type: "Real", Width: 8, Decimals: 2,
         Description: "Headway in period 2 (md6), minutes; 0 means no service"},
        {FieldName: "Headway3", Type: "Real", Width: 8, Decimals: 2,
         Description: "Headway in period 3 (pm3), minutes; 0 means no service"},
        {FieldName: "Headway4", Type: "Real", Width: 8, Decimals: 2,
         Description: "Headway in period 4 (ev2), minutes; 0 means no service"},
        {FieldName: "Headway5", Type: "Real", Width: 8, Decimals: 2,
         Description: "Headway in period 5 (ni9), minutes; 0 means no service"},
        {FieldName: "TimeFac1", Type: "Real", Width: 8, Decimals: 4,
         Description: "Cube LINE TIMEFAC for period 1"},
        {FieldName: "TimeFac2", Type: "Real", Width: 8, Decimals: 4,
         Description: "Cube LINE TIMEFAC for period 2"},
        {FieldName: "TimeFac3", Type: "Real", Width: 8, Decimals: 4,
         Description: "Cube LINE TIMEFAC for period 3"},
        {FieldName: "TimeFac4", Type: "Real", Width: 8, Decimals: 4,
         Description: "Cube LINE TIMEFAC for period 4"},
        {FieldName: "TimeFac5", Type: "Real", Width: 8, Decimals: 4,
         Description: "Cube LINE TIMEFAC for period 5"}
    }})

    v_rid = rt.Route_ID
    dim k_mode[max_rid], k_oper[max_rid], k_fare[max_rid]
    for i = 1 to n_attr do
        k = r2i(a_rid[i])
        k_mode[k] = a_mode[i]
        k_oper[k] = a_oper[i]
        k_fare[k] = a_fare[i]
    end

    dim o_mode[n_routes], o_oper[n_routes], o_fare[n_routes]
    for i = 1 to n_routes do
        k = r2i(v_rid[i])
        o_mode[i] = k_mode[k]
        o_oper[i] = k_oper[k]
        o_fare[i] = k_fare[k]
    end
    rt.Mode       = a2v(o_mode)
    rt.Operator   = a2v(o_oper)
    rt.FareSystem = a2v(o_fare)

    // The ten period fields follow the same shape, so they are filled by name
    // rather than hand-listed. Dynamic field access works on both sides of the
    // assignment (tables.md, "Field access is property access").
    for p = 1 to 5 do
        hname = "Headway" + String(p)
        tname = "TimeFac" + String(p)
        a_h = at.(hname)
        a_t = at.(tname)
        dim k_h[max_rid], k_t[max_rid]
        for i = 1 to n_attr do
            k = r2i(a_rid[i])
            k_h[k] = a_h[i]
            k_t[k] = a_t[i]
        end
        dim o_h[n_routes], o_t[n_routes]
        for i = 1 to n_routes do
            k = r2i(v_rid[i])
            o_h[i] = k_h[k]
            o_t[i] = k_t[k]
        end
        rt.(hname) = a2v(o_h)
        rt.(tname) = a2v(o_t)
    end

    at = null

    n_mode0 = rt.SelectByQuery({SetName: "nomode", Query: "Mode <= 0 or Mode = null"})
    rt.ChangeSet()
    rt = null

    // ---- tag stops to nodes ------------------------------------------------
    st = CreateObject("Table", slyr)
    st.DropFields({FieldNames: {"Node_ID"}, NotFoundError: false})
    st.AddFields({Fields: {
        {FieldName: "Node_ID", Type: "Integer",
         Description: "Nearest node id, written by TagRouteStopsWithNode. "     +
                      "Network.CreatePublic REQUIRES this via "                 +
                      "StopToNodeTagField and throws 'PT: Missing stop to "     +
                      "node tag information' without it."}
    }})
    n_stops = st.GetRecordCount()
    st = null

    // SetLayer is Tier-2, used deliberately: TagRouteStopsWithNode acts on the
    // current route-system layer and there is no Tier-1 equivalent.
    SetLayer(rlyr)
    // Returns the number of stops it could NOT tag. Every stop here sits on a
    // node by construction, so anything above 0 is a real problem.
    n_untagged = TagRouteStopsWithNode(rlyr, null, "Node_ID", 0.5)

    objLyrs = null

    line = label + ": routes " + String(n_routes) + " attributed" +
           "  mode<=0 " + String(n_mode0) +
           "  stops " + String(n_stops) + " untagged " + String(n_untagged) +
           "  links: speed override " + String(n_override) +
           ", 15mph floor " + String(n_floor) +
           "  husk files removed " + String(n_husk)
    if n_mode0 > 0 or n_untagged > 0 then line = line + "   *** CHECK ***"

    Return(line)

endMacro
