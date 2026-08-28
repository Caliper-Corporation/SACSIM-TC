// ===========================================================================
// run_full.rsc -- one scenario, start to finish, unattended
//
// `Initialization`, then the three feedback iterations the deck codes, then
// the post-loop chain. Four `RunModel` calls with the right `Args.Iteration`
// on each, which is the whole reason this file exists.
//
// IT IS NOT A REPLACEMENT FOR `run_iteration.rsc` and neither replaces the
// other. That file runs ONE span so a failure can be read, re-run and
// diagnosed in minutes; this one runs about ten hours and is for a scenario
// that is expected to work. Edit SCENARIO and launch.
//
// WHY THE ITERATION NUMBER IS PASSED ON EVERY PASS
// -------------------------------------------------
// The framework re-seeds `Args.Iteration` from its `.parameters` default at
// the start of every `RunModel`, so a bounded re-entry that does not override
// it runs at ITERATION 1 SEMANTICS however far through the loop the model
// actually is -- wrong MSA denominator, wrong relative-gap target, and
// `Hwy Skim Deltas` returning early so the skim convergence report is never
// written. `run_iteration.rsc`'s header carries the full argument and the two
// override spellings that were tested and do NOT work.
//
// The seeded value is printed beside the override on every pass, because a
// run that silently used the default is the failure this file is guarding
// against and the two numbers side by side are what show it did not happen.
//
// THE REPORT IS REWRITTEN AFTER EVERY PASS
// ------------------------------------------
// Not once at the end. A ten-hour run that dies on pass 3 must still leave the
// evidence that passes 1 and 2 completed, and a report that only appears on
// success cannot be told apart from a run that never started.
//
// Measured on `mtp_2035`, 2026-08-23: Initialization 4 minutes, each feedback
// iteration about 3h30m (DaySim is 1h45m of it), the post-loop chain 4
// minutes. Budget ten to eleven hours.
//
// ONE SCENARIO AT ONE ITERATION WRITES ABOUT 14 GB OF SKIMS and they are not
// deleted between passes, deliberately: a value that cannot be traced through
// the iterations cannot be validated. Check the disk before starting.
// ===========================================================================

Macro "RunFullScenario"
    model_path = "C:\\projects\\SACOG\\converted_model\\sacsim23.model"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\run_full_result.txt"

    SCENARIO = "base_2020"

    // {iteration, start step, end step}. `Args.Iteration` does not drive
    // anything in the post-loop chain, but it is set to the last iteration so
    // the log header says which pass those three steps read.
    passes = {{1, "Initialization",   "Highway Assignment"},
              {2, "Highway Skimming", "Highway Assignment"},
              {3, "Highway Skimming", "Highway Assignment"},
              {3, "Transit Demand",   "Post Process"}}

    if GetFileInfo(report) <> null then DeleteFile(report)

    lines = {"run_full: " + SCENARIO,
             "==================================================", ""}

    for p = 1 to passes.length do
        spec = passes[p]
        iter = spec[1]
        start = spec[2]
        stop = spec[3]

        // CloseModel before SetModel on EVERY pass, not just the first. A
        // Model.Runtime attaches to an already-open model and then serves its
        // cached, resolved parameter snapshot, and every pass here depends on
        // the override being read afresh.
        mr = CreateObject("Model.Runtime")
        mr.SetRunSilent(1)
        if mr.GetModel() <> null then mr.CloseModel()
        mr.SetModel({Model: model_path, Scenario: SCENARIO, Silent: true})

        if mr.GetModel() = null then do
            lines = lines + {"pass " + String(p) + ": MODEL DID NOT OPEN."}
            RunMacro("RunFullWrite", report, lines)
            Return(0)
        end

        vals = mr.GetValues()
        mr.SetLogFileName(vals.SummaryFolder + "\\run")

        lines = lines + {"pass " + String(p) + ": '" + start + "' through '" +
                         stop + "'",
                         "  Args.Iteration seeded as : " + String(vals.Iteration),
                         "  overriding to            : " + String(iter)}

        ok = mr.RunModel({Arguments: {Iteration: iter,
                                      [Start Step]: start,
                                      [End Step]: stop}})

        lines = lines + {"  RunModel returned        : " + String(ok)}

        // ONLY on failure. GISDK leaves STALE error state in GetLastError(),
        // so it returns non-null after a perfectly clean pass -- every one of
        // mtp_2050's four passes reported "Array not initialized." beside a
        // RunModel that returned 1. Logging it unconditionally makes a clean
        // run read as a failed one, which cost a false alarm on 2026-08-27.
        if !ok then do
            err = GetLastError()
            if err <> null then lines = lines + {"  GetLastError: " + err}
        end
        lines = lines + {""}
        RunMacro("RunFullWrite", report, lines)

        if !ok then do
            lines = lines + {"STOPPING: pass " + String(p) + " did not return 1.",
                             "The execution record is " + vals.SummaryFolder +
                             "\\run Errors.txt"}
            RunMacro("RunFullWrite", report, lines)
            Return(0)
        end
    end

    lines = lines + {"all passes returned 1.",
                     "the execution record is the summary folder's " +
                     "'run Errors.txt'"}
    RunMacro("RunFullWrite", report, lines)
    Return(1)
endMacro


Macro "RunFullWrite" (report, lines)
    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
