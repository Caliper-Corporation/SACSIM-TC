// SACSIM23 conversion -- build the transit background geography
//
// SIDE-EFFECTFUL: creates TransitGeo.dbd under
//   converted_model\scenarios\base_2020\input\networks\
//
// WHY THIS EXISTS
// Cube never runs PT on the base highway network. Step 11 assembles
// transitbackground.net by merging the base network with the exclusive transit
// links, the station walk links, the reversed one-ways and the PNR connectors,
// using `merge record=true`. A Cube network tolerates topological nodes with no
// coordinates, so the light rail alignment can live entirely in
// transit_links.csv. TransCAD is a GIS and requires geometry, which is why
// build_transit_nodes.py places the 73 missing nodes first.
//
// See DEFECT_REGISTER S-01 (station link substitution) and S-02 (synthesized
// node coordinates).
//
// LENGTH2, NOT LENGTH
// `Length` is a TransCAD system field: it is auto-populated from the link
// geometry and cannot carry a coded value. SACSIM's coded distances are
// modelling values, not measured ones -- measured against real coordinates the
// station walk links diverge from straight-line geometry by a median of 245%,
// because a walk connector's coded distance encodes an access assumption rather
// than a distance. So the coded value goes in `Length2`, and the routing
// network must be built to minimise on `Length2`.

Macro "SACSIM Build Transit Geo"

    base_db = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\networks\\Highway.dbd"
    geo_db  = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\networks\\TransitGeo.dbd"
    node_csv = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\transit\\new_nodes.bin"
    link_csv = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\transit\\transit_geo_links.bin"

    if GetFileInfo(base_db) = null then Throw("no base .dbd at " + base_db)
    if GetFileInfo(node_csv) = null then Throw("run build_transit_nodes.py first: " + node_csv)
    if GetFileInfo(link_csv) = null then Throw("run build_transit_nodes.py first: " + link_csv)

    if GetFileInfo(geo_db) <> null then DeleteDatabase(geo_db)
    CopyDatabase(base_db, geo_db)

    // Layer names are the ones import_2020.rsc set via [Layer Name] and
    // [Node Layer Name], so they are known rather than discovered.
    lnk_lyr = "Highway"
    nde_lyr = "Nodes"

    // Opening the .dbd brings BOTH its layers into the map; calling AddLayer
    // for the node layer raises "Duplicate layer".
    maps = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})

    // ---- add the missing nodes ------------------------------------------
    // Coord() takes MILLIONTHS OF A DEGREE as integers, not projected units,
    // so build_transit_nodes.py emits LON_UD / LAT_UD alongside the raw
    // projected X / Y it used for the placement arithmetic.
    nt = CreateObject("Table", {FileName: node_csv})
    nrows = nt.GetRecordCount()
    nid = nt.ID
    nx  = nt.LON_UD
    ny  = nt.LAT_UD

    // SetLayer is Tier-2, used deliberately: AddNode and AddLink act on "the
    // current layer" and there is no Tier-1 equivalent for that concept.
    SetLayer(nde_lyr)
    n_added = 0
    for i = 1 to nrows do
        AddNode(Coord(nx[i], ny[i]), nid[i])
        n_added = n_added + 1
    end
    nt = null

    // ---- add the transit and station links -------------------------------
    // `lt` is a reserved GISDK operator word (eq/ne/gt/lt/ge/le/...), so the
    // table handle is l_tbl.
    l_tbl = CreateObject("Table", {FileName: link_csv})
    lrows = l_tbl.GetRecordCount()
    la = l_tbl.A
    lb = l_tbl.B
    lax = l_tbl.ALON
    lay = l_tbl.ALAT
    lbx = l_tbl.BLON
    lby = l_tbl.BLAT

    // Record the highest existing link ID first. AddLink appends with new
    // auto-numbered IDs and leaves existing IDs untouched, so every link above
    // this mark is one we added, in the source table's order. That is how the
    // coded attributes get matched back on without a join.
    pre = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})
    max_base_id = VectorStatistic(pre.ID, "Max", )
    pre = null

    SetLayer(lnk_lyr)
    l_added = 0
    for i = 1 to lrows do
        crds = {Coord(lax[i], lay[i]), Coord(lbx[i], lby[i])}
        // "Node IDs" is documented as taking "Two Integers", and a multi-value
        // GISDK option is a THREE-element entry, not a nested array -- the same
        // shape ImportTPPlus needs for {"Projection", name, params}. Passing
        // {{"Node IDs", {a, b}}} fails with "Option Node IDs has an invalid
        // value".
        res = AddLink(crds, null, {{"Node IDs", la[i], lb[i]}})
        if res <> null then l_added = l_added + 1
    end
    l_tbl = null

    // ---- Length2 and the coded transit attributes ------------------------
    tbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})
    tbl.AddFields({Fields: {
        {FieldName: "Length2", Type: "Real", Width: 12, Decimals: 5,
         Description: "Coded link length in miles. REQUIRED because the "     +
                      "TransCAD system field Length is auto-populated from "  +
                      "geometry and cannot hold a coded value. SACSIM's "     +
                      "coded distances are modelling assumptions, not "       +
                      "measured ones: on station walk links they diverge "    +
                      "from straight-line geometry by a median of 245%. "     +
                      "Build the routing network to minimise on Length2, "    +
                      "never on Length. For links inherited from the base "   +
                      "highway network this is copied from Length; for the "  +
                      "added transit and station links it is the coded DIST " +
                      "from transit_links.csv / station_links.csv."},
        {FieldName: "TransitSpeed", Type: "Real", Width: 8, Decimals: 2,
         Description: "Coded speed (mph) on exclusive transit links; 0 on "   +
                      "walk and inherited links."},
        {FieldName: "TransitMode", Type: "Integer", Width: 4,
         Description: "Coded mode from transit_links.csv; 0 elsewhere."},
        {FieldName: "LinkSource", Type: "String", Width: 14,
         Description: "BASE, TRANSIT_LINK or STATION_LINK. Records where "    +
                      "each link came from, since the added links carry no "  +
                      "highway attributes."}
    }})

    // Default: everything is inherited base network, where the coded length
    // and the geometric length are the same thing.
    tbl.Length2 = tbl.Length
    tbl.TransitSpeed = 0
    tbl.TransitMode = 0
    tbl.LinkSource = "BASE"

    // Now overwrite the added links with their CODED values. Selecting on
    // ID > max_base_id isolates exactly the links AddLink appended.
    added = tbl.SelectByQuery({
        SetName: "added",
        Query: "ID > " + String(max_base_id)
    })

    src = CreateObject("Table", {FileName: link_csv})
    tbl.ChangeSet("added")
    tbl.Length2      = src.DIST
    tbl.TransitSpeed = src.SPEED
    tbl.TransitMode  = src.MODES
    tbl.LinkSource   = src.SOURCE
    src = null

    // GetRecordCount() reports the WHOLE table even with a set current, so the
    // selection count comes from SelectByQuery's return instead. The set does
    // restrict the assignments above correctly -- verified by the LinkSource
    // split coming out at exactly 22137 / 235 / 384.
    n_coded = added

    report = "PROBE SACSIM transit geography"
    report = report + "\nnodes added: " + String(n_added) + "  (target 73)"
    report = report + "\nlinks added: " + String(l_added) + "  (target 619)"
    report = report + "\nmax base link ID: " + String(max_base_id)
    report = report + "\nlinks given coded Length2: " + String(n_coded)

    tbl = null
    maps = null

    ShowMessage(report, , {Caption: "Debug: SACSIM transit geo"})

endMacro
