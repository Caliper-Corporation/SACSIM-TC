// SACSIM23 conversion -- transit geography, stage 1 of 2: base topology
//
// SIDE-EFFECTFUL: creates TransitGeo.dbd (deleting any previous one) under
//   converted_model\scenarios\base_2020\input\networks\
// and writes base_topology.bin under
//   converted_model\scenarios\base_2020\input\transit\
//
// RUN ORDER
//   1. geo1_topology.rsc      <- this file
//   2. build_transit_nodes.py
//   3. geo2_build.rsc
//
// WHY THE TOPOLOGY COMES FIRST
// Cube step 11 merges the transit support files into the highway network with
// `merge record=true`, which collapses any record whose (A,B) key already
// exists rather than adding a second link. Deciding merge-versus-add therefore
// needs the base network's link endpoints BEFORE any link is added, and a
// TransCAD line layer does not store its endpoints as ordinary fields.
//
// CreateNodeField supplies them, but as a FORMULA field: computed on read and
// never written into the .bin, so an outside reader (ffb.py) cannot see it.
// The formula fields are therefore materialized into real integer fields,
// which persist and are useful for the rest of the conversion besides.
//
// Endpoint ORDER is the digitized order: GetEndpoints "returns the IDs of the
// two endpoints in their topological order", which is what gives the route
// system its "+" / "-" Direction value in stage 3 of the route system build.

Macro "SACSIM Geo 1 Topology"

    base_db = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\networks\\Highway.dbd"
    geo_db  = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\networks\\TransitGeo.dbd"
    out     = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\transit\\base_topology.bin"

    // Layer names are the ones import_2020.rsc set via [Layer Name] and
    // [Node Layer Name], so they are known rather than discovered.
    lnk_lyr = "Highway"
    nde_lyr = "Nodes"

    if GetFileInfo(base_db) = null then Throw("no base .dbd at " + base_db)

    if GetFileInfo(geo_db) <> null then DeleteDatabase(geo_db)
    CopyDatabase(base_db, geo_db)

    // Opening the .dbd brings BOTH its layers into the map; calling AddLayer
    // for the node layer raises "Duplicate layer".
    maps = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})

    // The node_field_spec is "<node layer>.<field>".
    from_fld = CreateNodeField(lnk_lyr, "FromNodeExpr", nde_lyr + ".ID", "From", )
    to_fld   = CreateNodeField(lnk_lyr, "ToNodeExpr",   nde_lyr + ".ID", "To", )

    tbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})

    tbl.AddFields({Fields: {
        {FieldName: "FromNode", Type: "Integer",
         Description: "Node ID at the link's FROM end, in digitized order. "  +
                      "Materialized from a CreateNodeField formula field so "  +
                      "it persists in the .bin and is readable outside "       +
                      "TransCAD. Used to decide which Cube step 11 support "   +
                      "links merge onto an existing link, and to resolve "     +
                      ".LIN node sequences to link IDs."},
        {FieldName: "ToNode", Type: "Integer",
         Description: "Node ID at the link's TO end, in digitized order. "     +
                      "See FromNode."}
    }})

    tbl.FromNode = tbl.(from_fld)
    tbl.ToNode   = tbl.(to_fld)

    // Length is the GEOMETRIC length TransCAD maintains from the geometry, in
    // miles. It is what the route system's Milepost must accumulate, and it is
    // NOT the coded distance: on this network the two diverge by up to 76% on
    // a base link. [AB DISTANCE] is Cube's coded value, which step 11 reads as
    // li.1.distance and which therefore drives impedance.
    //
    // Dir is the direction flag: 0 two-way, 1 A->B only, -1 B->A only. Stage 2
    // sets it to 0 everywhere; it is exported here so the change is measurable.
    ex = tbl.Export({FileName: out,
                     FieldNames: {"ID", "FromNode", "ToNode", "Length", "Dir",
                                  "AB DISTANCE"}})
    ex = null

    n     = tbl.GetRecordCount()
    n_one = tbl.SelectByQuery({SetName: "oneway", Query: "Dir <> 0"})
    tbl.ChangeSet()

    tbl  = null
    maps = null

    report = "PROBE SACSIM geo stage 1"
    report = report + "\nlinks: " + String(n)
    report = report + "\none-way links (Dir <> 0): " + String(n_one)
    report = report + "\nwrote " + out

    ShowMessage(report, , {Caption: "Debug: SACSIM geo stage 1"})

endMacro
