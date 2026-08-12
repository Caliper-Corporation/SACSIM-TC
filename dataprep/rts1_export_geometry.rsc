// SACSIM23 conversion -- route system, stage 1 of 3: export the geometry
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO IN dataprep\scenarios.bin: adds two
// fields to the NODE layer of TransitGeo.dbd and writes rts_links.bin and
// rts_nodes.bin under <scen>\input\transit\.
//
// RUN ORDER
//   1. rts1_export_geometry.rsc  <- this file
//   2. rts2_build_tables.py      the four CreateRouteSystemFromTables inputs
//   3. rts3_build.rsc            build and verify
//   4. rts4_verify.rsc           topology, link for link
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
//              from it overshoot their own links.
//
//   node lon / lat  the stops tables' Longitude and Latitude are DEGREES by
//              contract, whatever the database's projection. Feed them
//              projected units and TransCAD reads back the 32-bit null
//              sentinel, "Invalid coordinate (-2147483648,-2147483648)".
//
// GetPoint returns the node's real geometry rather than a reconstruction from
// the X / Y columns, which matters because the nodes added for S-02 were
// created from coordinates and carry no X / Y. Its Coord components are
// MICRODEGREES and cannot be String()-ed; read c.Lon and c.Lat.

Macro "SACSIM RTS 1 Export Geometry"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    report = "PROBE SACSIM rts stage 1"
    for i = 1 to n_scen do
        report = report + "\n" + RunMacro("SACSIM RTS 1 One", v_name[i], v_dir[i])
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 1"})

endMacro


Macro "SACSIM RTS 1 One" (label, scen)

    geo_db = scen + "\\input\\networks\\TransitGeo.dbd"
    out_l  = scen + "\\input\\transit\\rts_links.bin"
    out_n  = scen + "\\input\\transit\\rts_nodes.bin"

    nde_lyr = "Nodes"

    if GetFileInfo(geo_db) = null
        then Throw(label + ": no TransitGeo.dbd at " + geo_db)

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
         Description: "Node longitude in DEGREES, read from the geometry with " +
                      "GetPoint. The route system's stops tables take degrees " +
                      "whatever the database projection, and the nodes added "  +
                      "for S-02 carry no X / Y to reproject."},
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
        if c = null then n_null = n_null + 1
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
    n_in = ntbl.SelectByQuery({SetName: "inbox",
        Query: "NodeLon > -125 and NodeLon < -119 and NodeLat > 37 and NodeLat < 41"})
    ntbl.ChangeSet()

    ntbl = null
    maps = null

    line = label + ": links " + String(n_lnk) + "  nodes " + String(n_nde) +
           "  in SACOG box " + String(n_in) + "  no point " + String(n_null)
    if n_in <> n_nde or n_null > 0 then line = line + "   *** MISMATCH ***"

    Return(line)

endMacro
