// ===========================================================================
// PostProcess.rsc -- NOT YET CONVERTED
//
// Daily VMT by county, line summaries, and skims attached to the DaySim trip file.
// Cube steps post-loop, deck lines 4817-5127. Plus the three companion .S scripts.
//
// This file exists so the flowchart is STRUCTURALLY complete: the node, the
// link, the parameters and the data flow are all in place and checkable, and
// the only thing missing is the step's own logic. `ARGS_REGISTRY.md` already
// carries its inputs and outputs, and `validation/audit_parameters.py` counts
// its parameters under "waiting on an unwritten step file".
//
// IT THROWS RATHER THAN RETURNING 1, DELIBERATELY.
// A scaffold stub that returns 1 reports SUCCESS for work it did not do. The
// run continues, the next step reads an output that was never written, and
// the failure surfaces somewhere else as missing data. That is strictly
// worse than stopping here with the reason.
//
// To run the model without this step, disable it rather than stubbing it:
// `Args.[Disable Steps]` names steps by node name and is the framework's own
// switch for exactly this. The base scenario ships with the five unwritten
// steps disabled.
// ===========================================================================

Macro "PostProcess" (Args, Result)
    Throw("PostProcess: not yet converted. Cube steps post-loop (deck lines 4817-5127) " +
          "have no GISDK implementation. Disable this step through " +
          "Args.[Disable Steps], or convert it. See ARGS_REGISTRY.md for its " +
          "declared inputs and outputs.")
endMacro
