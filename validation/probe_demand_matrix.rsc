// ===========================================================================
// probe_demand_matrix.rsc -- what does the assignment's demand matrix actually
// carry?
//
// `HA Run Assignment` attaches `veh.avg.<per>.mtx` with
// `{MatrixFile: ..., RowIndex: "Origin", ColumnIndex: "Destination"}` and then
// names fifteen cores across fifteen `AddClass` calls. TransCAD answers
//
//     MMA: Incorrect Definition for option Value 'OD Matrix Currency'
//
// which names the currency and not the part of it that is wrong. A currency is
// {file, core, row index, column index}, so exactly three things can be at
// fault: a core the matrix does not have, an index name it does not have, or a
// dimension mismatch against the network's centroid set.
//
// This prints all three off the file itself rather than off what the code
// believes it wrote.
// ===========================================================================

Macro "ProbeDemandMatrix"
    SCENARIO = "mtp_2035"
    PERIOD = "h07"

    f = "C:\\projects\\SACOG\\converted_model\\scenarios\\" + SCENARIO +
        "\\output\\demand\\veh.avg." + PERIOD + ".mtx"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\demand_matrix_probe.txt"

    want = {"da1", "s21", "s31", "c21", "c31",
            "da2", "s22", "s32", "c22", "c32",
            "da3", "s23", "s33", "c23", "c33"}

    if GetFileInfo(f) = null then Throw("ProbeDemandMatrix: no file at " + f)

    m = CreateObject("Matrix", f)
    names = m.GetCoreNames()
    idx = m.GetIndexNames()

    lines = {"The assignment's demand matrix",
             "==============================", "",
             "file  : " + f,
             "cores : " + String(names.length), ""}
    for i = 1 to names.length do
        lines = lines + {"    " + names[i]}
    end

    lines = lines + {"", "index names, as GetIndexNames returns them:"}
    for i = 1 to idx.length do
        row = idx[i]
        // The return is NESTED: one array per dimension.
        if TypeOf(row) = "array" then do
            s = ""
            for j = 1 to row.length do
                s = s + (if j = 1 then "" else ", ") + row[j]
            end
            lines = lines + {"    [" + String(i) + "]  " + s}
        end
        else lines = lines + {"    [" + String(i) + "]  " + row}
    end

    // The dimension the assignment has to match: the network's centroid count.
    v = m.GetVector({Core: names[1], Index: "Row"})
    lines = lines + {"",
                     "rows on the base index : " + String(v.length),
                     "first id / last id     : " + String(v[1]) + " / " +
                     String(v[v.length])}

    missing = null
    for c in want do
        if ArrayPosition(names, {c}, ) = 0 then missing = missing + {c}
    end
    if missing = null
        then lines = lines + {"", "all fifteen expected cores are present."}
    else do
        lines = lines + {"", "MISSING CORES: " + String(missing.length)}
        for c in missing do
            lines = lines + {"    " + c}
        end
    end

    m = null
    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
