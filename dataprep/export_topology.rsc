// SACSIM23 conversion -- materialize link topology on TransitGeo.dbd
//
// SIDE-EFFECTFUL: adds two stored fields to
//   scenarios\base_2020\input\networks\TransitGeo.dbd
//
// WHY
// Building the route system with CreateRouteSystemFromTables needs each route's
// ordered LINK IDs, but the Cube .LIN deck gives node sequences. Resolving a
// node pair to a link ID needs the link layer's endpoints, and a TransCAD line
// layer does not store them as ordinary fields.
//
// CreateNodeField supplies them, but as a FORMULA field: computed on read and
// not written into the .bin, so an outside reader (ffb.py) cannot see it. So
// the formula fields are materialized into real integer fields, which persist
// and are useful for the rest of the conversion besides.
//
// Endpoint ORDER is the digitized order: GetEndpoints "returns the IDs of the
// two endpoints in their topological order", which is what gives the route
// system its "+"/"-" Direction value.

Macro "SACSIM Export Topology"

    geo_db  = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input\\networks\\TransitGeo.dbd"
    lnk_lyr = "Highway"
    nde_lyr = "Nodes"

    if GetFileInfo(geo_db) = null then Throw("no TransitGeo.dbd at " + geo_db)

    maps = CreateObject("Map", {FileName: geo_db, LayerType: "Line"})

    // Formula fields first. The node_field_spec is "<node layer>.<field>".
    from_fld = CreateNodeField(lnk_lyr, "FromNodeExpr", nde_lyr + ".ID", "From", )
    to_fld   = CreateNodeField(lnk_lyr, "ToNodeExpr",   nde_lyr + ".ID", "To", )

    tbl = CreateObject("Table", {FileName: geo_db, LayerType: "Line"})
    tbl.AddFields({Fields: {
        {FieldName: "FromNode", Type: "Integer",
         Description: "Node ID at the link's FROM end, in digitized order. "  +
                      "Materialized from a CreateNodeField formula field so "  +
                      "it persists in the .bin and is readable outside "       +
                      "TransCAD. Used to resolve Cube .LIN node sequences to " +
                      "link IDs when building the route system."},
        {FieldName: "ToNode", Type: "Integer",
         Description: "Node ID at the link's TO end, in digitized order. "     +
                      "See FromNode."}
    }})

    tbl.FromNode = tbl.(from_fld)
    tbl.ToNode   = tbl.(to_fld)

    n = tbl.GetRecordCount()
    fn = tbl.FromNode
    nulls = VectorStatistic(fn, "Count", )

    report = "PROBE SACSIM topology export"
    report = report + "\nlinks: " + String(n)
    report = report + "\nFromNode populated: " + String(nulls)
    report = report + "\nfrom field: " + from_fld + "   to field: " + to_fld

    tbl = null
    maps = null

    ShowMessage(report, , {Caption: "Debug: SACSIM topology"})

endMacro
