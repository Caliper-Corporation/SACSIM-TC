// ===========================================================================
// probe_parcel_header.rsc -- what does the parcel file's header actually
// resolve to?
//
// `Init Park And Ride Data` drops 2020's two extra columns by NAME and then
// asserts the result is 102 columns. It has now failed that assertion twice
// at 103, so one of the two names does not match what the delimited-text open
// returns -- and guessing which spelling TransCAD chose has cost two runs.
//
// This prints the names verbatim with their LENGTHS, because the likely
// causes are invisible otherwise: a trailing carriage return from a CRLF
// header, a truncation, or a substitution TransCAD made on its own.
//
// Reads only. Writes one text file.
// ===========================================================================

Macro "ProbeParcelHeader"
    files = {{"base_2020",
              "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020" +
              "\\input\\daysim\\raw_parcel.csv"},
             {"mtp_2035",
              "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
              "\\input\\daysim\\raw_parcel.txt"}}
    report = "C:\\projects\\SACOG\\converted_model\\validation\\" +
             "parcel_header_probe.txt"

    lines = {"parcel header probe", "==================="}

    for f in files do
        label = f[1]
        path = f[2]
        lines = lines + {"", label + "  " + path}
        if GetFileInfo(path) = null then do
            lines = lines + {"  MISSING"}
            continue
        end

        vw = OpenTable("p_" + label, "CSV", {path, null},
                       {{"Delimiter", ","}, {"Read Only", "True"}})
        tbl = CreateObject("Table", {View: vw})
        names = tbl.GetFieldNames()
        lines = lines + {"  columns: " + String(names.length)}

        // The first three carry the positional contract DaySim depends on,
        // and the last five are where an extra column shows up.
        lines = lines + {"  first three:"}
        for i = 1 to 3 do
            if i <= names.length
                then lines = lines + {"    [" + String(i) + "] '" + names[i] +
                                      "'  len " + String(StringLength(names[i]))}
        end
        lines = lines + {"  last five:"}
        for i = names.length - 4 to names.length do
            if i >= 1
                then lines = lines + {"    [" + String(i) + "] '" + names[i] +
                                      "'  len " + String(StringLength(names[i]))}
        end
        tbl = null
        CloseView(vw)
    end

    // OpenFile / WriteLine / CloseFile are the only way to write plain text
    // from GISDK; the Table class writes tables, not prose.
    fh = OpenFile(report, "w")
    for L in lines do
        WriteLine(fh, L)
    end
    CloseFile(fh)

    Return(1)
endMacro
