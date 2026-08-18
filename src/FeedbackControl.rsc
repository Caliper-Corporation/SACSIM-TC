// ===========================================================================
// FeedbackControl.rsc -- the decision node that closes the feedback loop
//
// This is the ONE step macro with no Cube block behind it, because Cube's
// loop is a control statement rather than a `RUN PGM` block:
//
//     line  626   loop iteration=1,3
//     line  627       iter.i = iteration
//     ...
//     line 4224   ENDLOOP
//
// A TransCAD flowchart has no loop statement, so the loop becomes topology:
// a Decision node whose branch number tells the engine whether to take the
// back-edge. This macro is what supplies that number, and it is also what
// keeps `Args.Iteration` in step with Cube's `iter.i`.
//
// IT IS A FIXED COUNT, NOT A CONVERGENCE TEST
// -------------------------------------------
// Cube runs the body three times unconditionally. There is no gap test and
// no early exit anywhere in the deck, so there is none here. What DOES vary
// per pass is read out of `Args.Iteration` by "Feedback Iteration Params" in
// `Utilities.rsc`: the MSA step size (1, then a fixed half) and the
// assignment's relative-gap target (0.0006, 0.0003, 0.0002).
//
// Reproducing that faithfully means resisting the obvious improvement. A
// convergence test here would end most runs in two passes and would change
// every number the third pass would have moved, which is exactly the class
// of silent correction this conversion exists not to make. If a gap test is
// ever wanted it belongs in a later scenario, registered, not smuggled in as
// a modernization.
//
// THE COUNTER IS THE FRAMEWORK'S RESERVED NAME
// --------------------------------------------
// `Args.Iteration` is a reserved parameter the flowchart framework declares
// for exactly this purpose, and Caliper's own MSA Feedback model drives it
// the same way. A private name (`Args.FeedbackIteration`) would work and
// would silently forfeit the framework's per-step `RunInIterations`
// scheduling, which keys off the reserved name. This model does not use that
// attribute -- every node inside the loop runs on every pass, so the
// topology already carries the schedule -- but forfeiting a mechanism by
// accident is a bad trade for nothing.
//
// The macro RETURNS the branch number and does not fall through: 1 takes the
// back-edge to Highway Skimming, 2 leaves the loop for Transit Demand. Those
// two numbers are wired in `sacsim23.model`.
// ===========================================================================

Macro "FeedbackControl" (Args, Result)
    i = Args.Iteration
    n = Args.FeedbackIterations

    if i = null or n = null
        then Throw("FeedbackControl: Args.Iteration or Args.FeedbackIterations " +
                   "is not set. Both are declared in sacsim23.parameters; a " +
                   "null here means the model was driven outside the flowchart.")

    if i >= n then do
        AppendToLogFile(0, "FeedbackControl: iteration " + String(i) + " of " +
                           String(n) + " complete, leaving the feedback loop.")
        Return(2)
    end

    Args.Iteration = i + 1
    AppendToLogFile(0, "FeedbackControl: iteration " + String(i) +
                       " complete, starting iteration " + String(i + 1) +
                       " of " + String(n) + ".")
    Return(1)
endMacro
