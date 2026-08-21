// ===========================================================================
// probe_ipf_method.rsc -- how is `Distribution.IPF.Method` actually assigned?
//
// `AM Allocate Weights` set `obj.Method = "Production"`, which is the form
// BOTH the shipped class reference and the INSTALLED help specify:
//
//     Method  string  Optional. Either 'Doubly', 'Production' or
//                     'Attraction'. The default value is 'Doubly'
//
// TransCAD 10.0 build 40755 answers `Invalid balancing method` -- and it
// answers it at the ASSIGNMENT, not at `Run()`, which is what says the
// setter is rejecting the value rather than the procedure rejecting the
// configuration.
//
// The class is implemented in GISDK and ships compiled in `gis_ui.4`. Its
// setter chain reads, in order:
//
//     Data.Iterations  = GetIntegerValue(val, "Invalid number of iterations")
//     Data.Convergence = GetNumericValue(val, "Invalid convergence value")
//     Data.Method      = CheckValueInList(arr.Method,
//                            {"Doubly", "Production", "Attraction"},
//                            "Invalid balancing method")
//
// Iterations and Convergence read the assigned value; Method reads
// `arr.Method` OFF it. So the accepted vocabulary is exactly the documented
// one, and it is the CONTAINER that differs: `Method` takes an option array
// carrying a `Method` key, not the bare string the help shows.
//
// This probe settles that by trying both forms against the real airport
// compatibility matrix, one form per entry point, so a rejection in the first
// does not hide the answer in the second. `on error` does NOT catch this
// class of failure -- it surfaces as a hard run error -- so the report is
// written BEFORE each attempt as well as after it.
//
// TEMPORARY. Delete once the finding is recorded in the step file and raised
// against the gisdk skill.
// ===========================================================================

Macro "ProbeIPFOptArray"
    Return(RunMacro("ProbeIPFRun", "option array {Method: 'Production'}", 1))
endMacro


Macro "ProbeIPFBareString"
    Return(RunMacro("ProbeIPFRun", "bare string 'Production'", 2))
endMacro


Macro "ProbeIPFCtorOpts"
    Return(RunMacro("ProbeIPFRun",
                    "CreateObject opts {Method: 'Production'}", 3))
endMacro


Macro "ProbeIPFLegacyPair"
    Return(RunMacro("ProbeIPFRun",
                    "legacy pair array {{'Method', 'Production'}}", 4))
endMacro


// ---------------------------------------------------------------------------
// DID the constructor option actually take? A run that succeeds proves only
// that SOME method ran.
//
// The NHB core is the clean case: every zone with a production has a seed row,
// every record with an attraction has a seed column, and the two totals match
// to the digit. So it balances under either method and the SUCCESS says
// nothing -- but the two methods leave different fingerprints:
//
//   production-constrained : row sums reproduce P2 exactly, column sums do NOT
//                            reproduce A2
//   doubly-constrained     : both margins are reproduced
//
// This runs it once with the constructor option and reports both errors, which
// names the method that actually ran.
// ---------------------------------------------------------------------------
Macro "ProbeIPFWhichMethod"
    dem = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
          "\\output\\demand\\"
    compat = dem + "airportalloccompatibility.mtx"
    ends = dem + "tripends.airport.bin"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\ipf_which_method_probe.txt"

    seed = dem + "_work_ipfprobe.mtx"
    outm = dem + "_work_ipfprobe_out.mtx"
    if GetFileInfo(seed) <> null then DeleteFile(seed)
    if GetFileInfo(outm) <> null then DeleteFile(outm)

    src = CreateObject("Matrix", compat)
    s = src.CopyStructure({Cores: {"NHB"}, OutputFile: seed,
                           Label: "IPF probe seed"})
    s.NHB := src.NHB
    src = null
    s = null

    obj = CreateObject("Distribution.IPF", {Method: "Production"})
    obj.DataSource = {TableName: ends}
    obj.BaseMatrix = {MatrixFile: seed}
    obj.Iterations = 9
    obj.Convergence = 0.001
    obj.AddPurpose({Name: "NHB", Production: "P2", Attraction: "A2"})
    obj.OutputMatrix({MatrixFile: outm, Matrix: "NHB"})
    ok = obj.Run()
    obj = null

    m = CreateObject("Matrix", outm)
    v_row = m.GetVector({Core: "NHB", Marginal: "Row Sum"})
    v_col = m.GetVector({Core: "NHB", Marginal: "Column Sum"})
    ids = m.GetVector({Core: "NHB", Index: "Row"})
    m = null

    t = CreateObject("Table", ends)
    framed = RunMacro("ProbeFrame", ids, t.Z, {t.P2, t.A2})
    t = null
    v_p = framed[1]
    v_a = framed[2]

    worst_p = 0
    worst_a = 0
    tot = 0
    for i = 1 to ids.length do
        tot = tot + nz(v_p[i])
        dp = Abs(nz(v_row[i]) - nz(v_p[i]))
        da = Abs(nz(v_col[i]) - nz(v_a[i]))
        if dp > worst_p then worst_p = dp
        if da > worst_a then worst_a = da
    end

    verdict = "PRODUCTION-constrained -- the constructor option TOOK."
    if worst_a <= worst_p then verdict =
        "DOUBLY-constrained -- the constructor option did NOT take."

    RunMacro("ProbeIPFWrite", report,
             {"Distribution.IPF -- which method actually ran?",
              "=============================================", "",
              "core           : NHB",
              "Run() returned : " + String(ok),
              "marginal total : " + String(tot),
              "",
              "worst row-sum error against P2 : " + String(worst_p),
              "worst col-sum error against A2 : " + String(worst_a),
              "",
              verdict})

    if GetFileInfo(seed) <> null then DeleteFile(seed)
    if GetFileInfo(outm) <> null then DeleteFile(outm)
    Return(1)
endMacro


Macro "ProbeFrame" (ids, keys, values)
    n = ids.length
    max_zone = r2i(ids[n])
    dim slot[max_zone]
    for i = 1 to keys.length do
        k = keys[i]
        if k = null then continue
        k = r2i(k)
        if k >= 1 and k <= max_zone then slot[k] = i
    end
    out = null
    for c = 1 to values.length do
        v = Vector(n, "Double", {{"Constant", 0}})
        srcv = values[c]
        for z = 1 to n do
            i = slot[r2i(ids[z])]
            if i <> null then v[z] = nz(srcv[i])
        end
        out = out + {v}
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Does `ResetPurposes()` throw away a Method that the CONSTRUCTOR set?
//
// The shipped example calls `ResetPurposes()` immediately after
// `CreateObject`, and the help says it "Reset all properties and values". If
// it restores the `Doubly` default then a Method passed as a constructor
// option is silently lost, the balance runs doubly-constrained, and the
// result is wrong in a way nothing reports. This reads the property back at
// each point instead of assuming.
// ---------------------------------------------------------------------------
Macro "ProbeIPFReadback"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\ipf_readback_probe.txt"

    a = CreateObject("Distribution.IPF")
    m_default = a.Method
    a = null

    b = CreateObject("Distribution.IPF", {Method: "Production"})
    m_ctor = b.Method
    b.ResetPurposes()
    m_after = b.Method
    b = null

    RunMacro("ProbeIPFWrite", report,
             {"Distribution.IPF -- Method readback",
              "===================================", "",
              "no options, fresh object    : " + String(m_default),
              "constructor {Method: 'Production'} : " + String(m_ctor),
              "same object after ResetPurposes()  : " + String(m_after),
              "",
              "If the third line is not 'Production', ResetPurposes() must " +
              "not be called after the constructor sets Method."})
    Return(1)
endMacro


Macro "ProbeIPFMarginals"
    dem = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
          "\\output\\demand\\"
    compat = dem + "airportalloccompatibility.mtx"
    ends = dem + "tripends.airport.bin"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\ipf_marginals_probe.txt"

    m = CreateObject("Matrix", compat)
    ids = m.GetVector({Core: "HB", Index: "Row"})
    lines = {"Airport IPF marginals -- can the compatibility matrix be balanced?",
             "=================================================================",
             "",
             "compat : " + compat,
             "ends   : " + ends,
             "zones  : " + String(ids.length), ""}

    t = CreateObject("Table", ends)
    v_z = t.Z
    for spec in {{"HB", "P1", "A1"}, {"NHB", "P2", "A2"}} do
        core = spec[1]
        v_row = m.GetVector({Core: core, Marginal: "Row Sum"})
        v_col = m.GetVector({Core: core, Marginal: "Column Sum"})
        v_p = t.(spec[2])
        v_a = t.(spec[3])

        n = ids.length
        np = 0
        na = 0
        bad_p = 0
        bad_a = 0
        zero_rows = 0
        zero_cols = 0
        for i = 1 to n do
            r = nz(v_row[i])
            c = nz(v_col[i])
            p = nz(v_p[i])
            a = nz(v_a[i])
            if r = 0 then zero_rows = zero_rows + 1
            if c = 0 then zero_cols = zero_cols + 1
            if p > 0 then np = np + 1
            if a > 0 then na = na + 1
            if p > 0 and r = 0 then bad_p = bad_p + 1
            if a > 0 and c = 0 then bad_a = bad_a + 1
        end

        lines = lines + {
            "core " + core + " / " + spec[2] + " / " + spec[3],
            "  seed total          : " + String(VectorStatistic(v_row, "Sum", )),
            "  production total    : " + String(VectorStatistic(v_p, "Sum", )),
            "  attraction total    : " + String(VectorStatistic(v_a, "Sum", )),
            "  rows with a seed    : " + String(n - zero_rows) + " of " + String(n),
            "  cols with a seed    : " + String(n - zero_cols) + " of " + String(n),
            "  zones with P > 0    : " + String(np),
            "  records with A > 0  : " + String(na),
            "  P > 0 on a ZERO ROW : " + String(bad_p) + "   <- unbalanceable",
            "  A > 0 on a ZERO COL : " + String(bad_a) + "   <- unbalanceable",
            ""}
    end
    t = null
    m = null

    RunMacro("ProbeIPFWrite", report, lines)
    Return(1)
endMacro


Macro "ProbeIPFRun" (label, form)
    dem = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
          "\\output\\demand\\"
    compat = dem + "airportalloccompatibility.mtx"
    ends = dem + "tripends.airport.bin"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\ipf_method_probe.txt"

    if GetFileInfo(compat) = null or GetFileInfo(ends) = null then do
        RunMacro("ProbeIPFWrite", report,
                 {"INPUTS MISSING -- the airport compatibility matrix has " +
                  "not been written yet."})
        Return(0)
    end

    seed = dem + "_work_ipfprobe.mtx"
    outm = dem + "_work_ipfprobe_out.mtx"
    if GetFileInfo(seed) <> null then DeleteFile(seed)
    if GetFileInfo(outm) <> null then DeleteFile(outm)

    src = CreateObject("Matrix", compat)
    s = src.CopyStructure({Cores: {"HB"}, OutputFile: seed,
                           Label: "IPF probe seed"})
    s.HB := src.HB
    src = null
    s = null

    // Written BEFORE the attempt: the assignment is not survivable, so the
    // report has to name what was being tried at the moment it died.
    RunMacro("ProbeIPFWrite", report,
             {"Distribution.IPF -- how is `Method` assigned?",
              "============================================", "",
              "trying  : " + label,
              "compat  : " + compat,
              "",
              "If this file still ends here, the form above was REJECTED."})

    if form = 3 then do
        obj = CreateObject("Distribution.IPF", {Method: "Production"})
    end
    else do
        obj = CreateObject("Distribution.IPF")
    end
    obj.ResetPurposes()
    obj.DataSource = {TableName: ends}
    obj.BaseMatrix = {MatrixFile: seed}
    if form = 1 then obj.Method = {Method: "Production"}
    if form = 2 then obj.Method = "Production"
    if form = 4 then obj.Method = {{"Method", "Production"}}
    obj.Iterations = 9
    obj.Convergence = 0.001
    obj.AddPurpose({Name: "HB", Production: "P1", Attraction: "A1"})
    obj.OutputMatrix({MatrixFile: outm, Matrix: "HB"})
    ok = obj.Run()
    obj = null

    lines = {"Distribution.IPF -- how is `Method` assigned?",
             "============================================", "",
             "trying  : " + label,
             "compat  : " + compat,
             "",
             "ASSIGNMENT ACCEPTED.",
             "Run() returned : " + String(ok)}

    if GetFileInfo(outm) <> null then do
        m = CreateObject("Matrix", outm)
        cores = m.GetCoreNames()
        v = m.GetVector({Core: cores[1], Marginal: "Row Sum"})
        tot = VectorStatistic(v, "Sum", )
        m = null
        lines = lines + {"output cores   : " + String(cores.length),
                         "output total   : " + String(tot)}
    end
    else lines = lines + {"NO OUTPUT MATRIX WAS WRITTEN."}

    RunMacro("ProbeIPFWrite", report, lines)

    if GetFileInfo(seed) <> null then DeleteFile(seed)
    if GetFileInfo(outm) <> null then DeleteFile(outm)
    Return(1)
endMacro


Macro "ProbeIPFWrite" (report, lines)
    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
