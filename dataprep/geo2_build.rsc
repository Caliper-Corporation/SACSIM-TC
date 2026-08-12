// SACSIM23 conversion -- transit geography, stage 2 of 2: add, merge, set Dir
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: mutates
// <scen>\input\networks\TransitGeo.dbd.
//
// RUN ORDER
//   0. scenarios.py
//   1. geo1_topology.rsc       creates TransitGeo.dbd + base_topology.bin
//   2. build_transit_nodes.py  splits step 11 into links_add / links_merge
//   3. geo2_build.rsc          <- this file
//
// NOT RE-RUNNABLE ON ITS OWN. It adds nodes and links, so running it twice
// would add them twice. Stage 1 recreates TransitGeo.dbd from Highway.dbd, so
// the whole sequence is re-runnable and this file guards per scenario on the
// marker field stage 1 does not create.
//
// WHAT THIS REPRODUCES
// Cube step 11 assembles transitbackground.net from the base network plus four
// support inputs, merged with `merge record=true`. Three parts of that, in the
// order this macro performs them:
//
//   ADD    links whose (A,B) pair is not already in the network.
//   MERGE  links whose pair IS already there. Cube collapses these onto the
//          existing record rather than creating a second link; TransCAD would
//          otherwise carry parallel links the source model never had.
//   DIR    step 10 dumps EVERY base link to templink.dbf and step 11 reads it
//          back with A and B swapped, so the transit background network is
//          two-way throughout. In TransCAD that is Dir = 0 on every link, not
//          thousands of extra link records.
//
// LENGTH2, NOT LENGTH
// `Length` is a TransCAD system field, auto-populated from the geometry and
// unable to carry a coded value. SACSIM's coded distances are modelling
// assumptions rather than measurements, so the coded value goes in `Length2`
// and every routing network must minimise on `Length2`.
//
// For links inherited from the base network Length2 comes from Cube's coded
// [AB DISTANCE], which is what step 11 reads as li.1.distance -- NOT from the
// geometric Length. The two differ by up to 76% on a base link.
//
// See DEFECT_REGISTER S-01, S-02, D-04, D-05, I-06.

Macro "SACSIM Geo 2 Build"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    report = "PROBE SACSIM geo stage 2"
    for i = 1 to n_scen do
        report = report + "\n" + RunMacro("SACSIM Geo 2 One", v_name[i], v_dir[i])
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM geo stage 2"})

endMacro


Macro "SACSIM Geo 2 One" (label, scen)

    geo_db   = scen + "\\input\\networks\\TransitGeo.dbd"
    node_bin = scen + "\\input\\transit\\new_nodes.bin"
    add_bin  = scen + "\\input\\transit\\links_add.bin"
    mrg_bin  = scen + "\\input\\transit\\links_merge.bin"

    lnk_lyr = "Highway"
    nde_lyr = "Nodes"

    if GetFileInfo(geo_db) = null
        then Throw(label + ": run geo1_topology.rsc first: " + geo_db)
    for f in {node_bin, add_bin, mrg_bin} do
        if GetFileInfo(f) = null
            then Throw(label + ": run build_transit_nodes.py first, missing " + f)
    end

    // Opening the .dbd brings BOTH its layers into the map; calling AddLayer
    // for the node layer raises "Duplicate layer".
    maps = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})

    tbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})

    // Re-run guard. Stage 1 leaves FromNode/ToNode but never Length2, so a
    // Length2 already present means this macro has run against this .dbd.
    if ArrayPosition(tbl.GetFieldNames(), {"Length2"}, ) > 0
        then Throw(label + ": TransitGeo.dbd already has Length2 -- re-run " +
                   "geo1_topology.rsc to rebuild it from Highway.dbd first")

    // ---- add the nodes the base network does not have (S-02) -------------
    // Coord() takes MILLIONTHS OF A DEGREE as integers, not projected units,
    // so build_transit_nodes.py emits LON_UD / LAT_UD alongside the projected
    // X / Y it used for the placement arithmetic.
    nt = CreateObject("Table", {FileName: node_bin})
    n_nodes = nt.GetRecordCount()
    nid = nt.ID
    nx  = nt.LON_UD
    ny  = nt.LAT_UD

    // SetLayer is Tier-2, used deliberately: AddNode and AddLink act on "the
    // current layer" and there is no Tier-1 equivalent for that concept.
    SetLayer(nde_lyr)
    for i = 1 to n_nodes do
        AddNode(Coord(nx[i], ny[i]), nid[i])
    end
    nt = null

    // ---- add the links with no existing (A,B) pair -----------------------
    // `lt` is a reserved GISDK operator word (eq/ne/gt/lt/ge/le/...), so the
    // table handle is a_tbl.
    a_tbl = CreateObject("Table", {FileName: add_bin})
    n_add = a_tbl.GetRecordCount()
    aa   = a_tbl.A
    ab   = a_tbl.B
    aax  = a_tbl.ALON
    aay  = a_tbl.ALAT
    abx  = a_tbl.BLON
    aby  = a_tbl.BLAT
    adst = a_tbl.DIST
    aspd = a_tbl.SPEED
    amod = a_tbl.MODES
    asrc = a_tbl.SOURCE

    SetLayer(lnk_lyr)
    dim add_id[n_add]
    n_added = 0
    for i = 1 to n_add do
        crds = {Coord(aax[i], aay[i]), Coord(abx[i], aby[i])}
        // "Node IDs" is documented as taking "Two Integers", and a multi-value
        // GISDK option is a FLAT three-element entry, not a nested array --
        // the same shape ImportTPPlus needs for {"Projection", name, params}.
        // Passing {{"Node IDs", {a, b}}} fails with "Option Node IDs has an
        // invalid value".
        //
        // AddLink returns a THREE-element array whose first element is the new
        // link ID. That ID is how the coded attributes below are matched back
        // on without a join, and it is why the return value is captured rather
        // than merely tested for null.
        ret = AddLink(crds, null, {{"Node IDs", aa[i], ab[i]}})
        if ret <> null then do
            add_id[i] = ret[1]
            n_added = n_added + 1
        end
    end

    // ---- the coded fields ------------------------------------------------
    tbl.AddFields({Fields: {
        {FieldName: "Length2", Type: "Real", Width: 12, Decimals: 5,
         Description: "Coded link length in miles, after Cube step 11's "      +
                      "distance chain. REQUIRED because the TransCAD system "  +
                      "field Length is auto-populated from geometry and "      +
                      "cannot hold a coded value. Build every routing network " +
                      "to minimise on Length2, never on Length. For inherited " +
                      "links this is Cube's coded [AB DISTANCE], which step "  +
                      "11 reads as li.1.distance."},
        {FieldName: "TransitSpeed", Type: "Real", Width: 8, Decimals: 2,
         Description: "Coded speed (mph) from transit_links.csv, which step "  +
                      "11 uses to override the travel time outright. 0 on "    +
                      "walk and inherited links."},
        {FieldName: "TransitMode", Type: "Integer", Width: 4,
         Description: "Coded mode from transit_links.csv; 0 elsewhere."},
        {FieldName: "LinkSource", Type: "String", Width: 20,
         Description: "Which Cube step 11 input(s) contributed this link's "   +
                      "coded values: BASE, TRANSIT, STATION, PNR, or a "       +
                      "'+' combination where a support record merged onto an " +
                      "existing link."}
    }})

    // Per-link-ID lookup arrays. joined_views.md's guidance for a small, dense
    // key space: read the right table's keys and values, index an array by the
    // key, and write the left table's column as ONE vector. Node and link ids
    // in a regional network top out in the tens of thousands, so this is both
    // simpler and faster than a join, and it sidesteps the joined-view write
    // semantics entirely.
    v_id  = tbl.ID
    n_lnk = v_id.length

    // A column read hands back REALS even when every value is whole, and both
    // `dim` sizes and array subscripts must be INTEGER. Hence r2i() at every
    // subscript below; without it the failure is a runtime "Array size must be
    // integer" / "Array index must be integer" that the compile gate cannot
    // see. See language/syntax_values.md, "Array subscripts must be INTEGER".
    max_id = r2i(ArrayMax(v2a(v_id)))

    dim k_l2[max_id], k_sp[max_id], k_md[max_id], k_src[max_id]
    dim k_fn[max_id], k_tn[max_id]

    m_tbl = CreateObject("Table", {FileName: mrg_bin})
    n_mrg = m_tbl.GetRecordCount()
    mid  = m_tbl.LINKID
    mdst = m_tbl.DIST
    mspd = m_tbl.SPEED
    mmod = m_tbl.MODES
    msrc = m_tbl.SOURCE
    for i = 1 to n_mrg do
        k = r2i(mid[i])
        k_l2[k]  = mdst[i]
        k_sp[k]  = mspd[i]
        k_md[k]  = mmod[i]
        k_src[k] = msrc[i]
    end
    m_tbl = null

    for i = 1 to n_add do
        if add_id[i] = null then continue
        k = r2i(add_id[i])
        k_l2[k]  = adst[i]
        k_sp[k]  = aspd[i]
        k_md[k]  = amod[i]
        k_src[k] = asrc[i]
        // AddLink built the geometry from coordinate A to coordinate B with
        // "Node IDs" a,b, so the digitized order is exactly A then B. That
        // order is what gives the route system its "+" / "-" traverse value.
        k_fn[k]  = aa[i]
        k_tn[k]  = ab[i]
    end
    a_tbl = null

    // ---- write the columns ----------------------------------------------
    v_base = tbl.[AB DISTANCE]
    v_fn   = tbl.FromNode
    v_tn   = tbl.ToNode

    dim o_l2[n_lnk], o_sp[n_lnk], o_md[n_lnk], o_src[n_lnk]
    dim o_fn[n_lnk], o_tn[n_lnk]

    n_coded = 0
    for i = 1 to n_lnk do
        k = r2i(v_id[i])
        if k_src[k] <> null then do
            o_l2[i]  = k_l2[k]
            o_sp[i]  = k_sp[k]
            o_md[i]  = k_md[k]
            o_src[i] = k_src[k]
            n_coded = n_coded + 1
        end
        else do
            o_l2[i]  = nz(v_base[i])
            o_sp[i]  = 0
            o_md[i]  = 0
            o_src[i] = "BASE"
        end
        // FromNode / ToNode survive from stage 1 on inherited links; only the
        // links added above have none.
        if k_fn[k] <> null then do
            o_fn[i] = k_fn[k]
            o_tn[i] = k_tn[k]
        end
        else do
            o_fn[i] = v_fn[i]
            o_tn[i] = v_tn[i]
        end
    end

    tbl.Length2      = a2v(o_l2)
    tbl.TransitSpeed = a2v(o_sp)
    tbl.TransitMode  = a2v(o_md)
    tbl.LinkSource   = a2v(o_src)
    tbl.FromNode     = a2v(o_fn)
    tbl.ToNode       = a2v(o_tn)

    // ---- every link two-way (templink.dbf, step 10 into step 11) ---------
    n_oneway = tbl.SelectByQuery({SetName: "oneway", Query: "Dir <> 0"})
    tbl.ChangeSet()
    tbl.Dir = 0

    n_still = tbl.SelectByQuery({SetName: "chk", Query: "Dir <> 0"})
    tbl.ChangeSet()

    tbl  = null
    maps = null

    line = label + ": nodes +" + String(n_nodes) + "  links +" +
           String(n_added) + " of " + String(n_add) +
           "  merged " + String(n_mrg) + "  total " + String(n_lnk) +
           "  coded " + String(n_coded) +
           "  one-way " + String(n_oneway) + " -> " + String(n_still)
    if n_added <> n_add or n_still <> 0
        then line = line + "   *** MISMATCH ***"

    Return(line)

endMacro
