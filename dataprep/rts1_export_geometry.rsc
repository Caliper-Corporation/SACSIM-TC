// SACSIM23 conversion -- route system, stage 1 of 3: export the geometry
//
// SIDE-EFFECTFUL: adds two fields to the NODE layer of TransitGeo.dbd and
// writes two tables under
//   converted_model\scenarios\base_2020\input\transit\
//
// RUN ORDER
//   1. rts1_export_geometry.rsc  <- this file
//   2. rts2_build_tables.py      builds the four CreateRouteSystemFromTables inputs
//   3. rts3_build.rsc            runs the build and verifies it
//
// WHY THIS EXISTS
// The route-system tables need two things TransCAD holds in the geographic
// file rather than in the layer's .bin, so an outside reader (ffb.py) cannot
// see either:
//
//   Length     the GEOMETRIC length of each link. Milepost must accumulate
//              this, NOT the coded Length2. A geography built from link and
//              node tables has straight-segment links, so a coded attribute
//              runs well past the geometric length and mileposts computed
//              from it overshoot their own links. On this network Length2 is
//              a median of 157% away from the geometry on the added links.
//
//   node lon / lat  the stops tables' Longitude and Latitude are DEGREES by
//              contract, whatever the database's projection. Feed them
//              projected units and TransCAD reads back the 32-bit null
//              sentinel, "Invalid coordinate (-2147483648,-2147483648)".
//
// GetPoint returns the node's real geometry rather than a reconstruction from
// the X / Y columns, which matters because the 73 nodes added for S-02 were
// created from coordinates and carry no X / Y. Its Coord components are
// MICRODEGREES and cannot be String()-ed; read c.Lon and c.Lat.

Macro "SACSIM RTS 1 Export Geometry"

    scen   = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input"
    geo_db = scen + "\\networks\\TransitGeo.dbd"
    out_l  = scen + "\\transit\\rts_links.bin"
    out_n  = scen + "\\transit\\rts_nodes.bin"

    lnk_lyr = "Highway"
    nde_lyr = "Nodes"

    if GetFileInfo(geo_db) = null then Throw("no TransitGeo.dbd at " + geo_db)

    maps = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})

    // ---- links ------------------------------------------------------------
    ltbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})
    n_lnk = ltbl.GetRecordCount()

    ex = ltbl.Export({FileName: out_l,
                      FieldNames: {"ID", "FromNode", "ToNode", "Length",
                                   "Length2", "LinkSource"}})
    ex = null
    ltbl = null

    // ---- nodes ------------------------------------------------------------
    ntbl = CreateObject("Table", {FileName: geo_db, LayerType: "Node"})

    // Re-runnable: drop the derived pair first so a corrected declaration can
    // land. AddFields only CREATES -- it leaves an existing field exactly as
    // it is, with no error, so a re-run would otherwise keep the first run's
    // types forever. No case-variant of either name exists on this layer, so
    // the drop cannot take a real column with it.
    ntbl.DropFields({FieldNames: {"NodeLon", "NodeLat"}, NotFoundError: false})
    ntbl.AddFields({Fields: {
        {FieldName: "NodeLon", Type: "Real", Width: 14, Decimals: 8,
         Description: "Node longitude in DEGREES, read from the geometry with "  +
                      "GetPoint. The route system's stops tables take degrees "  +
                      "whatever the database projection, and the 73 nodes "      +
                      "added for S-02 carry no X / Y to reproject."},
        {FieldName: "NodeLat", Type: "Real", Width: 14, Decimals: 8,
         Description: "Node latitude in DEGREES. See NodeLon."}
    }})

    v_nid = ntbl.ID
    n_nde = v_nid.length

    // SetLayer is Tier-2, used deliberately: GetPoint acts on "the current
    // layer" and there is no Tier-1 equivalent for that concept.
    SetLayer(nde_lyr)

    // A column read hands back REALS even when every value is whole, and
    // GetPoint wants an integer node id -- hence r2i(). See
    // language/syntax_values.md, "Array subscripts must be INTEGER".
    dim lon[n_nde], lat[n_nde]
    n_null = 0
    for i = 1 to n_nde do
        c = GetPoint(r2i(v_nid[i]))
        if c = null then do
            n_null = n_null + 1
        end
        else do
            lon[i] = c.Lon / 1000000.0
            lat[i] = c.Lat / 1000000.0
        end
    end

    ntbl.NodeLon = a2v(lon)
    ntbl.NodeLat = a2v(lat)

    ex = ntbl.Export({FileName: out_n,
                      FieldNames: {"ID", "NodeLon", "NodeLat"}})
    ex = null

    // Sanity: every node must land inside the SACOG region. A node that fell
    // back to the 32-bit null sentinel, or that never got a coordinate, shows
    // up here rather than three steps later as a milepost error.
    n_bad = ntbl.SelectByQuery({SetName: "bad",
        Query: "NodeLon > -125 and NodeLon < -119 and NodeLat > 37 and NodeLat < 41"})
    ntbl.ChangeSet()

    ntbl = null
    maps = null

    report = "PROBE SACSIM rts stage 1"
    report = report + "\nlinks exported: " + String(n_lnk)
    report = report + "\nnodes exported: " + String(n_nde)
    report = report + "\nnodes with no point: " + String(n_null)
    report = report + "\nnodes inside the SACOG lon/lat box: " + String(n_bad)
    report = report + "\nwrote " + out_l
    report = report + "\nwrote " + out_n

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 1"})

endMacro
