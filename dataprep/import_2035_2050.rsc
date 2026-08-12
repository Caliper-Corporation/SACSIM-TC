// SACSIM23 conversion -- import the 2035 and 2050 highway networks (R2.1)
//
// SIDE-EFFECTFUL: creates Highway.dbd (and its node table) under
//   converted_model\scenarios\mtp_2035\input\networks\
//   converted_model\scenarios\mtp_2050\input\networks\
//
// DOES NOT TOUCH 2020. `base_2020` was imported by import_2020.rsc, and the
// whole transit chain -- TransitGeo.dbd and TransitRoutes.rts -- is built on
// that .dbd. Re-importing it would invalidate every link ID the route system
// stores. If 2020 ever has to be re-imported, the geography and route-system
// pipelines must both be re-run afterwards.
//
// NO LINE FILE HERE, DELIBERATELY. ImportTPPlus builds a route system too when
// handed a .LIN, and that is the preferred path in general. It does not work
// for this model: Cube never runs PT on base.net, so a route system imported
// against the base network resolves ZERO routes. The route systems are built
// separately from tables, against the transit background geography, by the
// geo* and rts* pipelines. Passing the .LIN here would produce an empty .rts
// that looks like a real one.
//
// ImportTPPlus is an internal/undocumented import function, absent from the
// gisdk data files by design. See the cube-to-transcad skill,
// references/cube_data_import.md.
//
// PROJECTION: EPSG:2226, NAD83 / California zone 2, US survey feet. Determined
// by evidence rather than assumed; see import_2020.rsc and DATA_PREP_PLAN.
// ImportTPPlus assumes lon/lat unless told otherwise, and a wrong projection
// produces silently broken geometry.
//
// EXPECTED COUNTS. GetTPPlusInfo reports Cube's DIRECTED link records; the
// .dbd stores one undirected link carrying AB/BA attributes, so the imported
// link count is lower. 2020 reconciled as 39,862 directed -> 22,137 links
// (17,725 two-way + 4,412 one-way). 2035 preflighted at 39,882 directed.

Macro "SACSIM Import 2035 2050"

    src = "C:\\projects\\SACOG\\working\\"
    out = "C:\\projects\\SACOG\\converted_model\\scenarios\\"

    // {label, source .net, scenario folder}
    jobs = {
        {"2035", src + "SACSIM23.00.01.beta.02_2035\\run_folder\\2035_base.net",
                 out + "mtp_2035"},
        {"2050", src + "SACSIM23.00.01.beta.02_2050\\run_folder\\2050_base.net",
                 out + "mtp_2050"}
    }

    proj = {"Projection", "lcc", {
        "proj=lcc",
        "lat_0=37.6666666666667",
        "lon_0=-122",
        "lat_1=39.8333333333333",
        "lat_2=38.3333333333333",
        "x_0=2000000.0001016",
        "y_0=500000.0001016",
        "datum=NAD83",
        "units=us-ft",
        "ellps=GRS80"
    }}

    report = "PROBE SACSIM import 2035 2050"

    for j in jobs do
        label   = j[1]
        cube_net = j[2]
        scen_dir = j[3]

        if GetFileInfo(cube_net) = null then Throw("no .net at " + cube_net)

        db = scen_dir + "\\input\\networks\\Highway.dbd"
        {drv, dir, nm, ext} = SplitPath(db)

        // Preflight inside the run so the import never fires on a bad file.
        // Called with the .net ALONE, so the reported type is "Network"
        // rather than "Transit Route Network".
        info = GetTPPlusInfo(cube_net, )
        if info = null then Throw("GetTPPlusInfo returned null for " + cube_net)

        if GetFileInfo(db) <> null then DeleteDatabase(db)

        options = null
        options.Label             = "SACSIM " + label + " Highway"
        options.[Layer Name]      = "Highway"
        options.[Node Layer Name] = "Nodes"
        options.[Node Table]      = drv + dir + nm + "_.bin"
        options.[Median Split]    = "False"
        options = options + {proj}

        ImportTPPlus(cube_net, db, drv + dir + nm + ".bin", options)

        if GetFileInfo(db) = null then Throw("no .dbd produced at " + db)

        lnk = CreateObject("Table", {FileName: db, LayerType: "Line"})
        nde = CreateObject("Table", {FileName: db, LayerType: "Node"})
        n_lnk = lnk.GetRecordCount()
        n_nde = nde.GetRecordCount()

        // Reconcile against Cube's directed count the same way 2020 did:
        // t + o = links, 2t + o = directed  ->  t = directed - links.
        n_dir = info[3]
        n_two = n_dir - n_lnk
        n_one = n_lnk - n_two

        n_ow = lnk.SelectByQuery({SetName: "ow", Query: "[BA DISTANCE] = null"})
        lnk.ChangeSet()

        lnk = null
        nde = null

        report = report + "\n" + label + ": " + info[1] +
                 "  directed " + String(n_dir) +
                 "  zones " + String(info[4])
        report = report + "\n   links " + String(n_lnk) + "  nodes " + String(n_nde)
        report = report + "\n   implied two-way " + String(n_two) +
                 " + one-way " + String(n_one) +
                 "   measured one-way " + String(n_ow)
        if n_one <> n_ow
            then report = report + "\n   *** one-way count does not reconcile ***"
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM import 2035 2050"})

endMacro
