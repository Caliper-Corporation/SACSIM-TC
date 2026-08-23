// ===========================================================================
// run_iteration.rsc -- run ONE feedback iteration's loop body, at the right
// iteration number
//
// `RunStep` cannot do this. The loop body is nine nodes and the thing that
// makes a pass an ITERATION-2 pass is `Args.Iteration`, which drives three
// behaviours that are otherwise silently wrong:
//
//   Feedback Iteration Params   the MSA step denominator (1, then a fixed 2)
//                               and the assignment's relative-gap target
//                               (0.0006, 0.0003, 0.0002)
//   Hwy Skim Deltas             returns early on `Args.Iteration <= 1`, so on
//                               a mislabelled pass the skim convergence report
//                               is never produced at all
//   DSO Stamp Iteration         the per-iteration diagnostic file names
//
// The framework seeds `Args.Iteration` from its `.parameters` default on every
// run, so a plain "run from here" re-enters at ITERATION 1 SEMANTICS however
// far through the loop the model actually is. That is the trap this file
// exists to avoid, and it is one the gisdk skill records explicitly
// (`modeling/model_runtime.md`, "run from here ... resumes at ITERATION 1
// semantics").
//
// THE OVERRIDE SHAPE IS VERIFIED, NOT GUESSED
// --------------------------------------------
// `references/modeling/flowchart_api.md` section 1 records two plausible
// spellings that were tested live and do NOT work: a NESTED
// `args.Arguments = {...}` is silently ignored, and overriding an UNDECLARED
// Arg throws `flowchartrun:796` from Caliper's own error handler, naming
// nothing about the parameter. The working shape is a FLAT map in which the
// parameter override and the step bounds are siblings:
//
//     RunModel({Arguments: {Iteration: 2,
//                           [Start Step]: "Highway Skimming",
//                           [End Step]:   "Highway Assignment"}})
//
// `Args.Iteration` is a declared `.parameters` key, which is what makes the
// override legal.
//
// BOTH BOUNDS ARE INCLUSIVE, and `[Start Step]` does NOT re-fire anything
// upstream of it -- notably not `Initialization`, which would rebuild the
// network and throw away the loaded volumes this pass depends on.
//
// A KNOWN RISK, RECORDED RATHER THAN ASSUMED AWAY: the skill notes one
// occasion where a bounded run on a feedback model stalled, undiagnosed, and
// says to retest on the real model before trusting it. If this hangs, that is
// the first thing to suspect, and the fallback is a node-by-node driver.
//
// TWO SPANS ARE WORTH KNOWING, and the defaults below are the second:
//
//   "Highway Skimming" -> "Highway Assignment"   ONE feedback iteration.
//        This is what the file was written for and what ITERATION means.
//   "Transit Demand"   -> "Post Process"         the POST-LOOP chain.
//        Runs after the last iteration and reads its outputs. `Args.Iteration`
//        does not drive anything in these three steps, but set it to the last
//        iteration anyway so the log header says which pass they read.
//        Measured on mtp_2035: about four minutes for all three.
//
// Edit ITERATION / START / END below. The report is overwritten on purpose;
// the kept evidence is the output tree and the model's own log.
// ===========================================================================

Macro "RunOneIteration"
    model_path = "C:\\projects\\SACOG\\converted_model\\sacsim23.model"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\run_iteration_result.txt"

    SCENARIO = "mtp_2035"
    ITERATION = 3
    START = "Transit Demand"
    END = "Post Process"

    if GetFileInfo(report) <> null then DeleteFile(report)

    mr = CreateObject("Model.Runtime")
    mr.SetRunSilent(1)
    if mr.GetModel() <> null then mr.CloseModel()
    mr.SetModel({Model: model_path, Scenario: SCENARIO, Silent: true})

    lines = {"run_iteration: " + SCENARIO + " iteration " + String(ITERATION),
             "  from '" + START + "' through '" + END + "'",
             "==================================================", ""}

    if mr.GetModel() = null then do
        lines = lines + {"MODEL DID NOT OPEN -- nothing was run."}
        RunMacro("RunIterWrite", report, lines)
        Return(0)
    end

    vals = mr.GetValues()
    mr.SetLogFileName(vals.SummaryFolder + "\\run")

    // Read the seeded value back before overriding, so the report says what
    // the default WAS. A run that silently used the default is the failure
    // this driver is guarding against, and the two numbers side by side are
    // what shows it did not happen.
    lines = lines + {"Args.Iteration seeded from .parameters as : " +
                     String(vals.Iteration),
                     "overriding to                             : " +
                     String(ITERATION), ""}

    ok = mr.RunModel({Arguments: {Iteration: ITERATION,
                                  [Start Step]: START,
                                  [End Step]: END}})
    lines = lines + {"RunModel returned : " + String(ok)}

    err = GetLastError()
    if err <> null then lines = lines + {"", "GetLastError:", "  " + err}

    done = mr.GetCompletedSteps()
    s = ""
    for i = 1 to done.length do
        s = s + done[i] + " | "
    end
    // GetCompletedSteps LISTS steps the run did not execute, so it is a
    // structural inventory and NOT an execution log. The model's own
    // per-step lifecycle file is the execution record.
    lines = lines + {"",
                     "steps listed (NOT an execution log): " + s,
                     "",
                     "the execution record is " + vals.SummaryFolder +
                     "\\run Errors.txt"}

    RunMacro("RunIterWrite", report, lines)
    Return(ok)
endMacro


Macro "RunIterWrite" (report, lines)
    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
