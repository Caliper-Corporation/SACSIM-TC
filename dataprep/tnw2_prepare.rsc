// SACSIM23 conversion -- prepare each route system for the transit network
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: adds fields to
// the ROUTE and STOP layers of TransitRoutes.rts and a TransitTime field to
// the TransitGeo link layer.
//
// RUN ORDER
//   ... rts1 -> rts2 -> rts3 -> rts4 (route systems built and verified)
//   tnw1_route_attributes.py   route_attrs.bin from the .LIN deck
//   tnw1b_wait_curves.py       route_wait.bin, the WAITCRVDEF curves evaluated
//   tnw2_prepare.rsc           <- this file
//   tnw3_build.rsc             Network.CreatePublic
//   tnw4_pathfinder.rsc        Network.SetPublicPathFinder
//
// FOUR THINGS THE BUILD CANNOT PROCEED WITHOUT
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
// 4. WAIT FIELDS. Cube reads wait off a headway -> wait CURVE, not off half the
//    headway, so the pathfinder needs a per-route initial wait to override
//    with. These come from route_wait.bin via tnw1b_wait_curves.py. The block
//    below carries the full reasoning, including why the transfer curve needs
//    no override at all.
//
// THE LINK TIME HERE IS A SEED. `src\TransitSkimming.rsc` OWNS THE
// PRODUCTION VALUES.
// Since 2026-08-19 the model step recomputes the transit link times from the
// LOADED highway on every feedback iteration, into an `AB_TransitTime` /
// `BA_TransitTime` PAIR on its own output copy of the geography. What this
// file writes is the free-flow, non-directional version, which exists so the
// supply chain can be built and validated standing alone -- tnw3 through tnw7
// run against it with no model.
//
// The two are deliberately different and must not be unified. Cube gives the
// reverse direction of a ONE-WAY link the forward free-flow time scaled by a
// per-period factor, and a non-directional field cannot say that. See S-04.
//
// THE ORIGINAL NOTE, which still describes what this file does:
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
    waits   = scen + "\\input\\transit\\route_wait.bin"
    rmodes  = scen + "\\input\\transit\\route_modes.bin"
    mtbl    = scen + "\\input\\transit\\mode_table.bin"
    tfacs   = scen + "\\input\\transit\\timefac_fields.bin"

    for f in {geo_db, rts, attrs, waits, rmodes, mtbl, tfacs} do
        if GetFileInfo(f) = null then Throw(label + ": missing " + f)
    end

    // The non-transit mode id to stamp on walk links, read from the mode table
    // rather than hardcoded. Mode ids are assigned per scenario, so the WACC row
    // is 22 in 2020, 27 in 2035 and 28 in 2050; a literal would be right for one
    // scenario and silently wrong for the other two.
    mt = CreateObject("Table", {FileName: mtbl, ReadOnly: true})
    mt_name = mt.Mode_Name
    mt_id   = mt.Mode_ID
    walk_mode = 0
    for i = 1 to mt_name.length do
        if Trim(mt_name[i]) = "WACC" then walk_mode = r2i(mt_id[i])
    end
    mt = null
    if walk_mode = 0
        then Throw(label + ": mode_table.bin has no WACC row, so walk links " +
                   "have no mode to carry. Re-run tnw1d_mode_table.py.")

    // ---- link time on the transit geography -------------------------------
    // Done first, and in its own map, so the route system is not open while
    // the line layer is edited.
    gmap = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})
    ltbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})

    ltbl.DropFields({FieldNames: {"TransitTime", "WalkTime", "WalkOK",
                                  "TN_LINKMODE"}, NotFoundError: false})
    ltbl.AddFields({Fields: {
        {FieldName: "TransitTime", Type: "Real", Width: 10, Decimals: 4,
         Description: "Minutes on a transit vehicle. Cube step 11's chain with "  +
                      "the congested term at free flow, because the five "        +
                      "vo.*.net assignment networks it reads are not in the "     +
                      "delivery. Exact under no congestion: "                     +
                      "max(ff, 0.35*ff + 0.65*congested) with congested = ff "    +
                      "returns ff. See DEFECT_REGISTER S-04."},
        {FieldName: "WalkTime", Type: "Real", Width: 10, Decimals: 4,
         Description: "Minutes on foot over the coded Length2, at the rate the " +
                      "Cube GENERATE blocks cost walk legs at: COST = "          +
                      "li.distance*15, i.e. 15 minutes per mile, i.e. 4 mph. "   +
                      "Both the access/egress block and the transfer block use " +
                      "the same expression."},
        {FieldName: "WalkOK", Type: "Integer",
         Description: "1 if a generated walk leg may use this link. Cube "      +
                      "EXCLUDELINK on BOTH GENERATE blocks, transcribed: "      +
                      "excluded when capclass mod 10 is 1, 6, 8 or 9."},
        {FieldName: "TN_LINKMODE", Type: "Integer",
         Description: "The non-transit mode id UseModes stamps on walk links. " +
                      "Constant, and correctly so: Cube's access block codes "  +
                      "NTLEGMODE=13 and its transfer block 12, but the two "    +
                      "share one link set and one RUNFACTOR, and their only "   +
                      "real difference is the walk-cost cap, which lives in "   +
                      "TimeGlobals rather than on a link."}
    }})

    // Free-flow minutes from the coded length and the coded speed. Length2 is
    // the coded distance, never the geometric Length.
    v_len = nz(ltbl.Length2)
    v_spd = nz(ltbl.[AB SPEED])
    v_tsp = nz(ltbl.TransitSpeed)
    v_cca = nz(ltbl.[AB CAPCLASS])
    v_ccb = nz(ltbl.[BA CAPCLASS])

    n = v_len.length
    dim tt[n], wt[n], wok[n], lmode[n]
    n_override = 0
    n_floor = 0
    n_walk = 0
    n_split = 0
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
        // Cube's own walk cost, transcribed rather than assumed: both GENERATE
        // blocks in step 12 code COST = li.distance*15, which is 15 minutes per
        // mile and therefore 4 mph. An earlier version of this file used 20
        // minutes per mile as a placeholder and said the real value was in
        // PTsystem.txt. It is not; it is in the GENERATE expression, and 3 mph
        // would have overstated every walk leg by a third.
        wt[i] = d * 15

        // ---- Cube's EXCLUDELINK, transcribed ------------------------------
        // Both GENERATE blocks carry the same test:
        //     EXCLUDELINK = ((li.capclass-(10.0*int(li.capclass*0.1))) = 1,6,8,9)
        // which is capclass MOD 10 in {1,6,8,9}. Freeways, ramps and their kin.
        //
        // OUR LINK TABLE SPLITS CAPCLASS INTO AB AND BA AND CUBE'S TEST IS NOT
        // DIRECTIONAL. Take the AB value where it is coded and fall back to BA,
        // which resolves every one-way link (4,412 of 22,650 in 2020 carry a
        // value on one side only). That leaves 108 links coded differently in
        // both directions, of which 96 would be excluded one way and kept the
        // other. TransCAD's WalkLinkFilter is a link-level selection set and
        // cannot express a per-direction exclusion, so those 96 follow their AB
        // value and the count is REPORTED rather than buried. See S-05.
        //
        // A link with no capclass at all stays IN, which is Cube's own answer:
        // a blank numeric is zero, and zero mod 10 is not in the excluded set.
        // In 2020 that is the 513 added transit links, 162 miles of guideway
        // and station connectors that Cube likewise lets a pedestrian walk.
        cc = v_cca[i]
        if cc = 0 then cc = v_ccb[i]
        m10 = cc - 10 * r2i(Floor(cc / 10))
        ok = 1
        if m10 = 1 or m10 = 6 or m10 = 8 or m10 = 9 then ok = 0
        if v_cca[i] > 0 and v_ccb[i] > 0 and v_cca[i] <> v_ccb[i] then do
            b10 = v_ccb[i] - 10 * r2i(Floor(v_ccb[i] / 10))
            okb = 1
            if b10 = 1 or b10 = 6 or b10 = 8 or b10 = 9 then okb = 0
            if okb <> ok then n_split = n_split + 1
        end
        wok[i] = ok
        n_walk = n_walk + ok
        lmode[i] = walk_mode
    end
    ltbl.TransitTime = a2v(tt)
    ltbl.WalkTime    = a2v(wt)
    ltbl.WalkOK      = a2v(wok)
    ltbl.TN_LINKMODE = a2v(lmode)

    // ---- one link time per distinct Cube TIMEFAC (S-09) --------------------
    // Cube's LINE TIMEFAC scales "the travel time of all links the line
    // traverses", so it belongs to the ACTUAL run time and Cube's own reported
    // in-vehicle time carries it. It cannot be a route field: a link time is
    // per LINK and TIMEFAC is per LINE, so two lines sharing a link need
    // different times. The MODE is the only dimension that can hold that, so
    // tnw1d splits modes on the factor and each mode points its IMP_FLD<p> at
    // one of the fields built here.
    //
    // TT_100 duplicates TransitTime by construction. It is built anyway: the
    // non-transit rows point at it, and a field that exists only when some
    // route happens to code a factor of 1.00 would be a conditional schema.
    tfl = CreateObject("Table", {FileName: tfacs, ReadOnly: true})
    n_tf = tfl.GetRecordCount()
    f_name = tfl.FieldName
    f_fact = tfl.Factor
    tfl = null

    tnames = null
    tspecs = null
    for i = 1 to n_tf do
        nm = Trim(f_name[i])
        tnames = tnames + {nm}
        tspecs = tspecs + {{FieldName: nm, Type: "Real", Width: 12, Decimals: 4,
            Description: "TransitTime scaled by Cube LINE TIMEFAC " +
                         String(f_fact[i]) + ". Read by the modes whose "     +
                         "IMP_FLD<period> names it. See S-09."}}
    end
    ltbl.DropFields({FieldNames: tnames, NotFoundError: false})
    ltbl.AddFields({Fields: tspecs})
    for i = 1 to n_tf do
        fct = f_fact[i]
        dim ft[n]
        for k = 1 to n do
            ft[k] = tt[k] * fct
        end
        ltbl.(Trim(f_name[i])) = a2v(ft)
    end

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

    // ---- wait-curve fields -------------------------------------------------
    // Cube does NOT take wait as half the headway. It reads it off a piecewise
    // linear headway -> wait curve (WAITCRVDEF), selected per node by
    // IWAITCURVE / XWAITCURVE. tnw1b_wait_curves.py evaluates those curves per
    // route per period and writes route_wait.bin.
    //
    // TN_IWAIT<p> is the one that has to bind. SACSIM's initial-wait curve is
    // curve 1, a real curve that half the headway does not reproduce, so the
    // pathfinder consumes it as
    //     RouteTimeFields({InitialWaitOverride: "TN_IWAIT<p>"})
    // and tnw3_build ALSO registers it on the network with AddRouteField. Both,
    // deliberately: the class data calls InitialWaitOverride a "Route layer
    // field" while every sibling option in the same setter is a "Network route
    // field", so which side it resolves against is not settled. Registering it
    // under the SAME name on both sides makes the question moot, and costs one
    // network attribute.
    //
    // TN_XWAIT<p> is attached here but is NOT registered on the network and is
    // NOT bound to anything. SACSIM's transfer curve is curve 2, which is
    // exactly half the headway at every headway, and TransCAD already computes
    // that via Parameters({InterArrival: 0.5}). An override would be a second
    // way of saying the same thing. It is carried so the claim can be checked
    // against the layer, and so a future deck with a different curve 2 does not
    // silently inherit this conclusion.
    //
    // WAITFACTOR IS DELIBERATELY ABSENT from both. SACSIM skims IWAITA/XWAITA,
    // the ACTUAL wait; WAITFACTOR is the perceived-wait weighting and belongs
    // in the pathfinder's weights. Folding it in here would double every wait
    // value in the skim and would look plausible doing it.
    rwt = CreateObject("Table", {FileName: waits, ReadOnly: true})
    n_wait = rwt.GetRecordCount()
    if n_wait <> n_routes
        then Throw(label + ": route_wait.bin has " + String(n_wait) +
                   " rows, the route layer has " + String(n_routes) +
                   ". Re-run tnw1b_wait_curves.py.")
    w_rid = rwt.Route_ID

    wnames = null
    wspecs = null
    for p = 1 to 5 do
        wnames = wnames + {"TN_IWAIT" + String(p), "TN_XWAIT" + String(p)}
        wspecs = wspecs + {
            {FieldName: "TN_IWAIT" + String(p), Type: "Real", Width: 10, Decimals: 4,
             Description: "Cube IWAITCURVE 1 evaluated at this route's period "   +
                          String(p) + " headway, in minutes. ACTUAL wait, so "    +
                          "WAITFACTOR is not applied. 0 means the route does "    +
                          "not run in this period."},
            {FieldName: "TN_XWAIT" + String(p), Type: "Real", Width: 10, Decimals: 4,
             Description: "Cube XWAITCURVE 2 evaluated at this route's period "   +
                          String(p) + " headway, in minutes. Curve 2 is exactly " +
                          "half the headway, which InterArrival: 0.5 already "    +
                          "reproduces, so this field is CARRIED FOR CHECKING "    +
                          "and is bound to nothing."}}
    end
    rt.DropFields({FieldNames: wnames, NotFoundError: false})
    rt.AddFields({Fields: wspecs})

    n_iwait = 0
    for wname in wnames do
        a_w = rwt.(wname)
        dim k_w[max_rid]
        for i = 1 to n_wait do
            k_w[r2i(w_rid[i])] = a_w[i]
        end
        dim o_w[n_routes]
        for i = 1 to n_routes do
            o_w[i] = k_w[r2i(v_rid[i])]
            if Left(wname, 8) = "TN_IWAIT" and o_w[i] > 0
                then n_iwait = n_iwait + 1
        end
        rt.(wname) = a2v(o_w)
    end

    rwt = null

    // ---- the TransCAD mode id, and the flat boarding fare ------------------
    // A TransCAD mode here is NOT a Cube mode. Cube declares three transit
    // modes and prices transfers over TWENTY fare systems, and TransCAD's only
    // per-transfer fare mechanism is keyed by mode, so the fare split has to
    // happen in the mode dimension. Splitting on fare system alone would break
    // the submode columns, because fare system 1 carries Cube mode 1 AND Cube
    // mode 3 routes in both horizon years. So one TransCAD mode stands for one
    // (Cube mode, fare system) PAIR, and tnw1d_mode_table.py assigns the ids.
    //
    // The Cube mode stays on the layer as `Mode`, untouched, for traceability.
    // `UseModes` in tnw3_build points at TN_MODE, not at it.
    //
    // TN_FARE is the fare system's IBOARDFARE, bound by Fare({Type: "Flat"}) and
    // charged ONCE PER PATH. Cube charges a fare at every boarding, so every
    // LATER boarding is priced by mode_transfer.bin instead.
    rmt = CreateObject("Table", {FileName: rmodes, ReadOnly: true})
    n_rm = rmt.GetRecordCount()
    if n_rm <> n_routes
        then Throw(label + ": route_modes.bin has " + String(n_rm) +
                   " rows, the route layer has " + String(n_routes) +
                   ". Re-run tnw1d_mode_table.py.")
    m_rid = rmt.Route_ID

    rt.DropFields({FieldNames: {"TN_MODE", "TN_FARE"}, NotFoundError: false})
    rt.AddFields({Fields: {
        {FieldName: "TN_MODE", Type: "Integer",
         Description: "Mode_ID in mode_table.bin, standing for one (Cube mode, " +
                      "fare system) pair. This is what UseModes stamps on the "  +
                      "network. NOT the Cube mode -- that is in `Mode`."},
        {FieldName: "TN_FARE", Type: "Real", Width: 10, Decimals: 4,
         Description: "IBOARDFARE of this route's fare system, in dollars. "     +
                      "Fare({Type: 'Flat', RouteFareField: 'TN_FARE'}) charges " +
                      "it once per path; mode_transfer.bin prices every later "  +
                      "boarding."}
    }})

    dim k_mid[max_rid], k_frr[max_rid]
    a_mid = rmt.TN_MODE
    a_frr = rmt.TN_FARE
    for i = 1 to n_rm do
        k = r2i(m_rid[i])
        k_mid[k] = a_mid[i]
        k_frr[k] = a_frr[i]
    end
    dim o_mid[n_routes], o_frr[n_routes]
    for i = 1 to n_routes do
        k = r2i(v_rid[i])
        o_mid[i] = k_mid[k]
        o_frr[i] = k_frr[k]
    end
    rt.TN_MODE = a2v(o_mid)
    rt.TN_FARE = a2v(o_frr)
    rmt = null

    n_mode0 = rt.SelectByQuery({SetName: "nomode",
                                Query: "TN_MODE <= 0 or TN_MODE = null"})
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
           "  iwait cells " + String(n_iwait) +
           "  stops " + String(n_stops) + " untagged " + String(n_untagged) +
           "  links: speed override " + String(n_override) +
           ", 15mph floor " + String(n_floor) +
           ", walk-eligible " + String(n_walk) + " of " + String(n) +
           " (direction-split " + String(n_split) + ")" +
           "  walk mode " + String(walk_mode) +
           "  timefac fields " + String(n_tf) +
           "  husk files removed " + String(n_husk)
    if n_mode0 > 0 or n_untagged > 0 then line = line + "   *** CHECK ***"

    Return(line)

endMacro
