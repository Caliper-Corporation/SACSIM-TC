// SACSIM23 conversion -- route system, stage 2b: the links table as DBF
//
// SIDE-EFFECTFUL: converts two input tables in place under
//   converted_model\scenarios\base_2020\input\transit\rts\
// and DELETES the FFB originals it converted.
//
// RUN ORDER
//   1. rts1_export_geometry.rsc
//   2. rts2_build_tables.py      writes all four inputs as FFB
//   2b. rts2b_links_to_dbf.rsc   <- this file
//   3. rts3_build.rsc
//
// WHY
// CreateRouteSystemFromTables misreads the FFB links table: it rejects 22,692
// of 22,716 hops with link and route IDs that appear in no file on disk and
// repeat identically across runs, which is a buffer it never filled. The input
// is provably good -- a byte decode gives record 1 as (1, 18996, "+") and the
// Table class reads Route_ID 1 to 356, Link_ID 5765 to 39803. Seven candidate
// causes are ruled out in DEFECT_REGISTER S-03.
//
// route_system_build.md keeps a DBF path as supported, and it goes through a
// DIFFERENT READER, so it is the remaining thing to try.
//
// ONLY THE LINKS AND ROUTES TABLES CONVERT. The stops and physical-stops
// tables are passed ALREADY NAMED <base>S and <base>C and become the route
// system's own companions, which are FFB, so they stay FFB. That also dodges
// the DBF name-length trap: DBF caps field names at 10 characters, and only
// the stops table has a longer one (Physical_Stop_ID -> Physical_S). Neither
// table converted here has a name over 10.
//
// The FFB originals are DELETED after conversion. The build folder must hold
// nothing but the input tables, and leaving RouteLinks.bin beside
// RouteLinks.dbf gives the rename step two candidates for one base name.

Macro "SACSIM RTS 2b Links To DBF"

    rs_dir = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020" +
             "\\input\\transit\\rts\\"

    // {base name, expected record count}
    jobs = {{"RouteLinks", 22716}, {"RoutesIn", 356}}

    report = "PROBE SACSIM rts stage 2b"

    for j in jobs do
        base = j[1]
        want = j[2]
        src  = rs_dir + base + ".bin"
        dst  = rs_dir + base + ".dbf"

        if GetFileInfo(src) = null
            then Throw("run rts2_build_tables.py first, missing " + src)
        if GetFileInfo(dst) <> null then DeleteFile(dst)

        // ExportView is Tier-2 and is a DOCUMENTED ESCAPE HATCH here: there is
        // no Tier-1 DBF writer. Table.Export handles only FFB, CSV and Excel
        // and rejects a .dbf outright ("Export: Not supported file type.
        // 'FileName' must be either FFB (.bin), CSV (.csv) or Excel").
        // ExportView's class argument is spelled "dBASE".
        tbl = CreateObject("Table", {FileName: src, ReadOnly: true})
        n_src = tbl.GetRecordCount()
        vw = tbl.GetView()
        ExportView(vw + "|", "dBASE", dst, null, null)
        tbl = null

        if GetFileInfo(dst) = null then Throw("Export produced no " + dst)

        // Verify by REOPENING from disk. Querying the returned handle checks
        // the in-memory table, not the file.
        chk = CreateObject("Table", {FileName: dst, ReadOnly: true})
        n_dst = chk.GetRecordCount()
        names = chk.GetFieldNames()
        t1 = chk.GetFieldType(names[1])
        chk = null

        if n_dst <> want
            then Throw(base + ".dbf holds " + String(n_dst) + " records, expected " +
                       String(want))

        // Drop the FFB original and its companions, so one base name means one
        // table in this folder.
        for ext in {".bin", ".DCB", ".BXU"} do
            f = rs_dir + base + ext
            if GetFileInfo(f) <> null then DeleteFile(f)
        end

        report = report + "\n" + base + ": " + String(n_src) + " -> " +
                 String(n_dst) + " records, field 1 " + names[1] + " " + t1
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM rts stage 2b"})

endMacro
