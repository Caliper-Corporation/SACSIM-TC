// ===========================================================================
// TransitSkimming.rsc -- NOT YET CONVERTED
//
// Transit background network prep and the four-class transit skim.
// Cube steps 10-12, deck lines 934-1174. Three blocks, five transit periods.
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

Macro "TransitSkimming" (Args, Result)
    Throw("TransitSkimming: not yet converted. Cube steps 10-12 (deck lines 934-1174) " +
          "have no GISDK implementation. Disable this step through " +
          "Args.[Disable Steps], or convert it. See ARGS_REGISTRY.md for its " +
          "declared inputs and outputs.")
endMacro
