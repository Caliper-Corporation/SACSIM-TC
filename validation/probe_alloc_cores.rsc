// ===========================================================================
// probe_alloc_cores.rsc -- what does `airportallocweight.mtx` actually hold
// after both IPF passes?
//
// `AM Allocate Weights` pre-creates the file with two cores and then points
// each `Distribution.IPF` run's `OutputMatrix` at one of them. If the class
// CREATES the output file rather than writing into the existing one, the
// second pass replaces the first and the file ends with a single core -- which
// is exactly the shape that made `AM Mode Choice` read an all-zero allocation
// weight while both balance checks reported healthy margins.
//
// TEMPORARY.
// ===========================================================================

Macro "ProbeAllocCores"
    f = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
        "\\output\\demand\\airportallocweight.mtx"
    rep = "C:\\projects\\SACOG\\converted_model\\validation" +
          "\\alloc_cores_probe.txt"

    m = CreateObject("Matrix", f)
    names = m.GetCoreNames()
    lines = {"airportallocweight.mtx",
             "======================", "",
             "file  : " + f,
             "cores : " + String(names.length), ""}
    for i = 1 to names.length do
        v = m.GetVector({Core: names[i], Marginal: "Row Sum"})
        lines = lines + {"  " + names[i] + "   total " +
                         String(VectorStatistic(v, "Sum", ))}
    end
    m = null

    fh = OpenFile(rep, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
