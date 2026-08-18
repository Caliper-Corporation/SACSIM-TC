// ===========================================================================
// probe_model_open.rsc -- does sacsim23 actually OPEN?
//
// A `.model` that compiles is not a model that loads. Opening it is what
// exercises the parts the compile gate cannot see: `ModelConfig.json`
// resolving to the parameters / styles / plugin, the `Requires` build gate,
// `Model.Attributes` surviving its literal-only evaluator, the whole
// `%Token%` cascade resolving to absolute paths, and `OnModelLoad` compiling
// the fifteen-file `.lst` into the CodeUI `.dbd`.
//
// It reports what it found rather than asserting, because the useful output
// is the COUNTS: 394 parameters and 3 scenarios say the schema resolved, and
// a smaller number says something silently did not.
//
// `CloseModel` BEFORE `SetModel`, not only after. A `Model.Runtime` attaches
// to an already-open model and `SetModel` then serves that model's cached,
// resolved parameter snapshot -- so an edit to `.parameters` appears not to
// have taken, at a path you already fixed. Closing first forces the re-read.
//
// Run:  python <skill-gisdk>/scripts/gisdk_native.py run-file
//           "C:\projects\SACOG\converted_model\validation\probe_model_open.rsc"
//
// AFTERWARDS, CHECK THE `.dbd`. A wedged `tcw` makes `CompileGISDKCode`
// silently no-op, and the session then runs stale bytecode while every
// symptom points elsewhere. `src\sacsim23.dbd` must exist and be NEWER than
// the run. If it is absent or unchanged, the load did not compile and
// nothing this probe reports can be trusted.
// ===========================================================================

Macro "ProbeModelOpen"
    model_path = "C:\\projects\\SACOG\\converted_model\\sacsim23.model"
    report = "C:\\projects\\SACOG\\converted_model\\validation\\model_open_probe.txt"

    mr = CreateObject("Model.Runtime")
    mr.SetRunSilent(1)
    if mr.GetModel() <> null then mr.CloseModel()

    lines = {"sacsim23 model-open probe", "=========================", ""}

    mr.SetModel({Model: model_path, Scenario: "base_2020", Silent: true})

    opened = mr.GetModel()
    lines = lines + {"model opened      : " + if opened <> null then "yes" else "NO"}

    if opened <> null then do
        pnames = mr.GetParameterNames()
        snames = mr.GetScenarioNames()
        lines = lines + {"parameters        : " + String(pnames.length)}
        lines = lines + {"scenarios         : " + String(snames.length)}

        s = ""
        for n in snames do
            s = s + n + " "
        end
        lines = lines + {"scenario names    : " + s}

        // The token cascade is the thing most likely to be silently wrong, so
        // read back four resolved values rather than trusting that it ran.
        // Bare concatenation for the PATHS below and String() for the
        // NUMBERS further down, because neither form is safe for both:
        // String() throws on a string, and "" + <number> returns the EMPTY
        // string rather than the digits (measured -- `"" + 42` has length 0).
        // Only `if TypeOf(v) = "string" then v else String(v)` is general.
        vals = mr.GetValues()
        lines = lines + {"", "resolved paths (the %Token% cascade):"}
        for k in {"OutputFolder", "Links", "HwySkimH07V1", "DaySimExe"} do
            lines = lines + {"  " + k + " = " + vals.(k)}
        end
        lines = lines + {"", "iteration control:"}
        for k in {"Iteration", "FeedbackIterations", "AutoCostPerMile"} do
            lines = lines + {"  " + k + " = " + String(vals.(k))}
        end
    end

    mr.CloseModel()
    mr = null

    fh = OpenFile(report, "w")
    for l in lines do
        WriteLine(fh, l)
    end
    CloseFile(fh)

    Return(1)
endMacro
