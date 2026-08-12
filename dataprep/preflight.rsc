// SACSIM23 conversion -- Phase 2 preflight
//
// READ-ONLY. Calls GetTPPlusInfo on each Cube network plus its transit line
// deck to confirm the pair reads as a transit route network before any import
// is attempted, and to capture link, node and zone counts for cross-checking.
//
// GetTPPlusInfo is an internal/undocumented import function. It is absent from
// the gisdk data files by design, so the tier check will not recognise it.
// See the cube-to-transcad skill, references/cube_data_import.md.
//
// Returns info as: [1] type, [2] node-number extent, [3] links + route hops,
// [4] zones, [5] id.

Macro "SACSIM Preflight"

    scenarios = {
        {"2020",
         "C:\\projects\\SACOG\\from_client\\SACSIM net\\inputs\\2020_base.net",
         "C:\\projects\\SACOG\\from_client\\SACSIM net\\inputs\\2020_tranline.lin"},
        {"2035",
         "C:\\projects\\SACOG\\working\\SACSIM23.00.01.beta.02_2035\\run_folder\\2035_base.net",
         "C:\\projects\\SACOG\\working\\SACSIM23.00.01.beta.02_2035\\run_folder\\2035_tranline.lin"},
        {"2050",
         "C:\\projects\\SACOG\\working\\SACSIM23.00.01.beta.02_2050\\run_folder\\2050_base.net",
         "C:\\projects\\SACOG\\working\\SACSIM23.00.01.beta.02_2050\\run_folder\\2050_tranline.lin"}
    }

    report = "PROBE SACSIM preflight"

    for s in scenarios do
        year = s[1]
        net  = s[2]
        lin  = s[3]

        report = report + "\n\n== " + year + " =="

        if GetFileInfo(net) = null then do
            report = report + "\n  NET MISSING: " + net
            continue
        end
        if GetFileInfo(lin) = null then do
            report = report + "\n  LIN MISSING: " + lin
            continue
        end

        // highway-only read first
        hinfo = GetTPPlusInfo(net, null)
        report = report + "\n  net alone : " + RunMacro("SACSIM Fmt Info", hinfo)

        // the pair, which is what the transit import needs
        tinfo = GetTPPlusInfo(net, lin)
        report = report + "\n  net + lin : " + RunMacro("SACSIM Fmt Info", tinfo)
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM preflight"})

endMacro


// Flattens a GetTPPlusInfo result into one readable line, tolerating both
// scalar and array elements since the shape is undocumented.
Macro "SACSIM Fmt Info" (info)

    if info = null then Return("null")

    out = ""
    for i = 1 to info.length do
        v = info[i]
        t = TypeOf(v)
        if t = "array" then do
            piece = "{"
            for j = 1 to v.length do
                if j > 1 then piece = piece + ","
                piece = piece + RunMacro("SACSIM Fmt Value", v[j])
            end
            piece = piece + "}"
        end
        else piece = RunMacro("SACSIM Fmt Value", v)

        if i > 1 then out = out + " | "
        out = out + "[" + String(i) + "] " + piece
    end

    Return(out)

endMacro


// String() rejects a value that is already a string ("Expected Real, found
// String"), so branch on TypeOf before converting. GetTPPlusInfo returns a
// mix of strings and numbers.
Macro "SACSIM Fmt Value" (v)

    t = TypeOf(v)
    if v = null then Return("null")
    if t = "string" then Return(v)
    Return(String(v))

endMacro
