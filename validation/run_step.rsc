// ===========================================================================
// run_step.rsc -- run ONE model step and report what happened
//
// The edit-run-diagnose driver for the first runs. It is deliberately a
// SINGLE STEP and not `RunModel`: on a step throw `RunModel` halts and
// returns 0 with the failing step simply ABSENT from `GetCompletedSteps()`,
// and in a headless run the watcher dismisses the debugger modal too fast to
// capture its body -- so you learn WHERE it stopped and not WHY. `RunStep`
// re-throws at the same statement and populates `GetLastError()`, which is
// the part worth reading.
//
// `[Start Step]` / `[End Step]` would NOT do this: `[Start Step] = [End Step]
// = "X"` is run-TO semantics (start through X), not one node. `RunStep(name)`
// is the genuine single step.
//
// `CloseModel` BEFORE `SetModel`: a Model.Runtime attaches to an already-open
// model and then serves its cached, resolved parameter snapshot, so an edit
// to `.parameters` appears not to have taken. Closing first forces a re-read
// and means the edit loop needs no `tcw` kill.
//
// Edit STEP and SCENARIO below and re-run. The report is overwritten on
// purpose -- this is a working driver, not a kept report, and the kept
// evidence is the output tree it writes plus the model's own log.
// ===========================================================================

Macro "RunOneStep"
    model_path = "C:\\projects\\SACOG\\converted_model\\sacsim23.model"
    report = "C:\\projects\\SACOG\\converted_model\\validation\\run_step_result.txt"

    STEP = "Bike And Daily Volume"
    SCENARIO = "mtp_2035"

    // DELETE THE REPORT FIRST. The macro writes it at the END, so a run that
    // throws leaves the PREVIOUS run's report on disk -- and a report naming
    // the step you ran last, saying it returned 1, is the most misleading
    // thing that can be sitting there after a failure. Deleting up front
    // means "no report" reads as "it threw", which is true.
    if GetFileInfo(report) <> null then DeleteFile(report)

    mr = CreateObject("Model.Runtime")
    mr.SetRunSilent(1)
    if mr.GetModel() <> null then mr.CloseModel()
    mr.SetModel({Model: model_path, Scenario: SCENARIO, Silent: true})

    lines = {"run_step: " + STEP + " on " + SCENARIO,
             "==================================================", ""}

    if mr.GetModel() = null then do
        lines = lines + {"MODEL DID NOT OPEN -- nothing was run."}
    end else do
        // Per-step lifecycle and errors land beside the step outputs. The
        // plain-text "<prefix> Errors.txt" is the readable one; the Log and
        // Report are TransCAD .db files.
        vals = mr.GetValues()
        mr.SetLogFileName(vals.SummaryFolder + "\\run")

        ok = mr.RunStep(STEP)
        lines = lines + {"RunStep returned : " + String(ok)}

        err = GetLastError()
        if err <> null and err <> ""
            then lines = lines + {"", "GetLastError:", "  " + ("" + err)}
            else lines = lines + {"", "GetLastError: (none)"}

        done = mr.GetCompletedSteps()
        s = ""
        if done <> null then do
            for d in done do
                s = s + d + " | "
            end
        end
        lines = lines + {"", "completed steps  : " + s}
        lines = lines + {"log prefix       : " + vals.SummaryFolder + "\\run"}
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
