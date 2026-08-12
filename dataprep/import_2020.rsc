// SACSIM23 conversion -- import the 2020 base network and route system
//
// SIDE-EFFECTFUL: creates files under
//   converted_model\scenarios\base_2020\input\
//
// ImportTPPlus builds the geography AND the route system in one call when a
// .LIN is supplied. That is the preferred path: it owns node-pair-to-link
// resolution, route geometry, stop placement and mileposts, all of which are
// laborious and silently error-prone to reproduce by hand.
//
// ImportTPPlus is an internal/undocumented import function, absent from the
// gisdk data files by design. See the cube-to-transcad skill,
// references/cube_data_import.md.
//
// PROJECTION: EPSG:2226, NAD83 / California zone 2, US survey feet.
// Determined by evidence, not assumed: parcel coordinates round-trip into the
// six-county SACOG region, and the preflight bounding box
// {6467289, 1767978, 7122947, 2351426} matches the same coordinate space.
// ImportTPPlus assumes lon/lat unless told otherwise, and a wrong projection
// produces silently broken geometry.
//
// The 2020 deck is all ONEWAY=T (356 LINE records), so no reverse-direction
// expansion is needed here. The 2035 and 2050 decks carry 25 and 35 ONEWAY=F
// records and MUST be expanded before their imports.

Macro "SACSIM Import 2020"

    cube_net = "C:\\projects\\SACOG\\from_client\\SACSIM net\\inputs\\2020_base.net"
    line_file = "C:\\projects\\SACOG\\from_client\\SACSIM net\\inputs\\2020_tranline.lin"
    out_dir  = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input"

    db  = out_dir + "\\networks\\Highway.dbd"
    rts = out_dir + "\\transit\\Routes.rts"

    {drv, dir, nm, ext} = SplitPath(db)

    // Preflight again inside the run so the import never fires on a bad pair.
    info = GetTPPlusInfo(cube_net, line_file)
    if info = null then Throw("GetTPPlusInfo returned null for the 2020 pair")
    if info[1] <> "Transit Route Network"
        then Throw("2020 pair is not a Transit Route Network, got: " + info[1])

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

    options = null
    options.Label             = "SACSIM 2020 Highway"
    options.[Layer Name]      = "Highway"
    options.[Node Layer Name] = "Nodes"
    options.[Node Table]      = drv + dir + nm + "_.bin"
    options.[Median Split]    = "False"
    options.[Line File]       = line_file
    options.[RS Label]        = "SACSIM 2020 Routes"
    options.[RS Name]         = "Routes"
    options.[RS Path]         = rts
    options.Stops             = "Stops"
    options.[Time Period]     = 1
    options = options + {proj}

    ImportTPPlus(cube_net, db, drv + dir + nm + ".bin", options)

    // Verify what landed. Route count is the one hard external target we have:
    // the 2020 deck holds 356 ONEWAY=T LINE records, and SKIPBADLINES=Y means
    // Cube drops a failed line silently, so a shortfall shows up nowhere else.
    report = "PROBE SACSIM 2020 import"
    report = report + "\npreflight: " + info[1] +
             " | nodes " + String(info[2]) +
             " | links " + String(info[3]) +
             " | zones " + String(info[4])

    if GetFileInfo(db) = null then do
        ShowMessage(report + "\nFAILED: no .dbd at " + db,
                    , {Caption: "Debug: SACSIM 2020 import"})
        Return()
    end

    lnk = CreateObject("Table", {FileName: db, LayerType: "Line"})
    nde = CreateObject("Table", {FileName: db, LayerType: "Node"})
    report = report + "\nlinks: " + String(lnk.GetRecordCount())
    report = report + "\nnodes: " + String(nde.GetRecordCount())
    lnk = null
    nde = null

    if GetFileInfo(rts) = null
        then report = report + "\nROUTE SYSTEM MISSING at " + rts
    else do
        rt = CreateObject("Table", {FileName: rts, LayerType: "Route"})
        n = rt.GetRecordCount()
        rt = null
        report = report + "\nroutes: " + String(n) + "   (target 356)"
        if n <> 356
            then report = report + "\n  *** ROUTE COUNT MISMATCH ***"
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM 2020 import"})

endMacro
