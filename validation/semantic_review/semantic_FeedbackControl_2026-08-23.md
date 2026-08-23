# Semantic review -- FeedbackControl.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines 626-648 (loop header and
per-iteration parameter block), line 4225 (ENDLOOP)
Reviewed 2026-08-23. Register ids already covering this file: none cited in
the file's own header. U-15 is cited in `Utilities.rsc` and
`sacsim23.parameters` for the sampling-rate parameters that "Feedback
Iteration Params" also derives, and is checked below because that macro is
this decision node's closest collaborator.

## Verdict

Zero ERRORs, zero WARNINGs, three NOTEs. The file faithfully reproduces
Cube's `loop iteration=1,3` as a fixed three-pass count with no
convergence-based early exit, correctly avoids resetting `Args.Iteration`
itself, and its two outbound branches are wired in `sacsim23.model` in the
pattern this project's other working decision nodes use (a specific-value
condition for the exit branch, a `True` catch-all for the loop-back). The
companion macro "Feedback Iteration Params" in `Utilities.rsc`, which is
where the per-iteration Cube quantities this file's counter drives are
actually computed, reproduces all four of Cube's per-iteration parameters
(`iter.ssi`, `iter.pnrss`, `iter.relgap`, and the sampling constants) exactly,
including the branch Cube leaves un-overridden on iteration 1 (`iter.pnrss`
stays at its pre-if default of 1, which the GISDK reproduces as a special
case rather than folding into the general formula). This is also the
project's proof case for the loop wiring: the session handoff records all
three feedback iterations having run and converged.

## Block-by-block

### 626-648 -- loop header and per-iteration parameter block -> FeedbackControl.rsc + Utilities.rsc "Feedback Iteration Params"

**What Cube computes.** `loop iteration=1,3` runs the entire model body
(highway skims through highway assignment, Cube lines 692-4216) exactly three
times, unconditionally. There is no `break`, no gap test, and no exit
condition anywhere in the outer loop; the `break` that does exist in the deck
(line 4105) is inside the nested per-period toll-optimization loop within
highway assignment, and only stops that inner loop's toll passes for one
period, not the feedback loop itself. On each pass, `iter.i` is set to the
loop variable, then a block sets defaults (`iter.s=1`, `iter.m=1`,
`iter.ssi=2`, `iter.pnrss=1`, `iter.relgap=0.0002`) and an `if/elseif/elseif`
chain on `iter.i` overrides some of them:

- `iter.i=1`: `iter.ssi=1`, `iter.relgap=0.0006`. `iter.pnrss` is NOT
  touched in this branch, so it keeps its pre-if default of 1.
- `iter.i=2`: `iter.pnrss=2/(iter.i+1)` = 0.6667, `iter.relgap=0.0003`.
  `iter.ssi` is NOT touched, so it keeps its default of 2.
- `iter.i=3`: `iter.pnrss=2/(iter.i+1)` = 0.5, `iter.relgap=0.0002`.
  `iter.ssi` stays at its default of 2.

The trailing `else` (unreachable given the loop bound of 3) sets the same
formula as the `iter.i=2`/`iter.i=3` branches.

Net values actually produced: iteration 1 -> `ssi=1, pnrss=1, relgap=0.0006`;
iteration 2 -> `ssi=2, pnrss=0.6667, relgap=0.0003`; iteration 3 -> `ssi=2,
pnrss=0.5, relgap=0.0002`.

**What the macros do.** `FeedbackControl.rsc` (`src\FeedbackControl.rsc:48-68`)
holds only the loop-continuation decision:

```gisdk
Macro "FeedbackControl" (Args, Result)
    i = Args.Iteration
    n = Args.FeedbackIterations

    if i = null or n = null
        then Throw(...)

    if i >= n then do
        AppendToLogFile(...)
        Return(2)
    end

    Args.Iteration = i + 1
    AppendToLogFile(...)
    Return(1)
endMacro
```

`Args.FeedbackIterations` defaults to 3 (`sacsim23.parameters:39`), matching
Cube's `loop iteration=1,3` literal bound, and `Args.Iteration` defaults to 1
(`sacsim23.parameters:40`), matching Cube's loop start. Tracing three passes:
after the body runs at `Args.Iteration=1`, the node sees `i=1`, `1>=3` is
false, sets `Args.Iteration=2`, returns 1 (loop back). After the body runs at
`Args.Iteration=2`, `i=2`, `2>=3` false, sets `Args.Iteration=3`, returns 1.
After the body runs at `Args.Iteration=3`, `i=3`, `3>=3` true, returns 2
(leave the loop) without incrementing further. This drives the body at
`Args.Iteration` = 1, 2, 3 in turn -- three passes, matching Cube exactly,
with no gap test anywhere in the decision.

The per-pass parameter derivation lives in `Utilities.rsc:237-258`,
"Feedback Iteration Params":

```gisdk
fb.SampleRate = Args.DaySimSampleRate
fb.SampleStart = Args.DaySimSampleStart
fb.StepDenominator = if i = 1 then 1 else 2
fb.PNRStepSize = if i = 1 then 1 else 2.0 / (i + 1)
fb.RelativeGap = if i <= gaps.length then gaps[i] else gaps[gaps.length]
```

with `gaps = Args.AssignConvergence = {0.0006, 0.0003, 0.0002}`
(`sacsim23.parameters:42`). Evaluated at i=1,2,3:

| i | `fb.StepDenominator` | Cube `iter.ssi` | `fb.PNRStepSize` | Cube `iter.pnrss` | `fb.RelativeGap` | Cube `iter.relgap` |
|---|---|---|---|---|---|---|
| 1 | 1 | 1 | 1 | 1 | 0.0006 | 0.0006 |
| 2 | 2 | 2 | 0.6667 | 0.6667 | 0.0003 | 0.0003 |
| 3 | 2 | 2 | 0.5 | 0.5 | 0.0002 | 0.0002 |

All twelve values match. `fb.PNRStepSize`'s `i = 1 then 1` special case is
the correct reproduction of the fact that Cube's `iter.i=1` branch never
touches `iter.pnrss`, leaving it at its pre-if default of 1 rather than
evaluating `2/(1+1)=1` by the general formula (which happens to equal the
same number here, so the two reproductions are numerically indistinguishable
at i=1, but the GISDK's explicit special case is the more faithful
transcription of Cube's actual branch structure -- see Finding F1, a NOTE).
`fb.SampleRate`/`fb.SampleStart` reproduce Cube's `iter.s=1`/`iter.m=1` via
`Args.DaySimSampleRate`/`Args.DaySimSampleStart`, both defaulting to 1
(`sacsim23.parameters:44-45`), registered as U-15 for exactly this
substitution (hardcoded loop variables become defaulted Args so a sampled
pipeline test is possible without editing code). U-15's description was
checked against the code and matches: at the defaults nothing changes.

**Agree.** Both the loop bound and all three per-iteration parameter sets
match Cube exactly.

### 4225 -- ENDLOOP -> sacsim23.model flowchart topology

**What Cube computes.** The feedback loop's `ENDLOOP` is at line 4225, not
line 3966 as the deck's own inline comment at line 626 claims (`;endloop is
at the end of the script line 3966`). That comment is stale -- true `endloop`
statements exist earlier at line 3966 for an inner loop, but the outer
`loop iteration=1,3` closes 259 lines later. This is a documentation error in
the Cube source, not a code defect: no computation reads or depends on the
line-number comment, so it costs nothing and does not need to be reproduced.
It is noted here because the converted file's own header cites the correct
line (4224/4225), which is accurate and was verified independently rather
than copied from the misleading source comment.

**What the macro does.** `sacsim23.model:78,95,98-99,199-206` wires
`"Feedback Control"` as a `Shape: "Decision"` node with these links:

```gisdk
FlowChartLink(model, "Highway Assignment", "Feedback Control", True, , )
FlowChartLink(model, "Feedback Control", "Highway Skimming", True, , 1)
FlowChartLink(model, "Feedback Control", "Transit Demand", 2, , )
```

Per the project's own GISDK reference (`flowchart_binding.md`, matching the
shipped TRMG2 `Convergence` node pattern), a Decision node's outbound links
are matched by Condition value against the macro's return value, with a
`True` Condition acting as the catch-all/default for any return value not
matched by a specific-integer Condition elsewhere. Here, `Return(2)` (loop
complete) matches the specific `Condition=2` link to `"Transit Demand"`
(fall-through, correct: this is the CONDITION VALUE match, not the
`IsFeedbackLoop` flag, which is absent on this link as expected).
`Return(1)` (continue) does not match `2`, so it falls to the `True`
catch-all link to `"Highway Skimming"`, which also carries the trailing `1`
marking it `IsFeedbackLoop` (the loop-back edge) -- matching the reference
pattern's `FlowChartLink(model, "Convergence", "Skimming", True, , 1)`
exactly, argument for argument.

**Agree.** The topology reproduces Cube's loop-back-to-Highway-Skimming /
fall-through-to-Transit-Demand structure, and the loop head is correctly
placed at Highway Skimming rather than at Initialization, matching Cube's
loop opening after the pre-loop steps (Cube lines 100-620 run once, before
`loop iteration=1,3` at line 626).

## Findings

### F1 [NOTE] `fb.PNRStepSize`'s `i = 1` special case is a faithful transcription of an un-overridden Cube default, not a coincidence

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 629-636):
```
    iter.pnrss=1
    ...
    if (iter.i=1)
        iter.ssi = 1    ;always 1 for first iteration
        iter.relgap = 0.0006  ;wider gap for early feedback iterations
```
**GISDK** (`Utilities.rsc` line 254):
```gisdk
    fb.PNRStepSize = if i = 1 then 1 else 2.0 / (i + 1)
```
**What differs**: nothing in the result. Cube's `iter.i=1` branch never
assigns `iter.pnrss`, so it keeps its pre-if default of 1; the general
formula `2/(iter.i+1)` evaluated at `iter.i=1` also equals 1, so the two
reproductions of "the value at i=1" are numerically identical. The GISDK's
explicit `if i = 1 then 1` reads as encoding Cube's actual branch structure
(a value that is never overridden at i=1) rather than as an independent
derivation, which is the safer reading given how easily this class of thing
goes wrong elsewhere in this project (see the accumulator trap noted in the
review brief). Recorded as a NOTE because a future editor comparing this line
to the `2/(i+1)` formula alone, without the Cube reference, could mistake it
for a redundant special case and simplify it away, silently changing nothing
today but removing the documentation of WHY the value is 1 at i=1.
**What it costs**: nothing, unquantified.
**Registered?**: no (does not need to be; not a difference).
**Suggested fix**: none required. Optional: a one-line comment on
`Utilities.rsc:254` noting that Cube's `iter.i=1` branch never assigns
`iter.pnrss`, so the special case is transcribing an omission, not deriving
one, would forestall a future "simplification."

### F2 [NOTE] Cube's own inline comment on the loop's end line is wrong; the converted file's header states the correct line and was independently verified

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 626):
```
    loop iteration=1,3             ;endloop is at the end of the script line 3966
```
**GISDK** (`FeedbackControl.rsc` lines 7-10):
```gisdk
//     line  626   loop iteration=1,3
//     ...
//     line 4224   ENDLOOP
```
**What differs**: Cube's own comment misidentifies the loop's closing line
(3966 is an inner loop's `endloop`; the outer `loop iteration=1,3` actually
closes at 4225). This has zero effect on execution -- Cube resolves `loop`/
`endloop` structurally, not from the comment -- so it is not a reproducible
defect and nothing needed to be carried into the GISDK. Noted only because it
confirms the converted file's documentation was checked against the actual
structure rather than transcribed from the misleading source comment.
**What it costs**: nothing.
**Registered?**: no (not applicable; not a functional difference).
**Suggested fix**: none.

### F3 [NOTE] `AppendToLogFile` calls have no Cube analog and are a pure addition

**Cube**: no logging statement exists at the loop-control level; Cube's
per-iteration echo statements (e.g. line 649, `*echo Begin highway skims Iter
@iter.i@>...`) are scattered through the body, not at the loop decision
itself.
**GISDK** (`FeedbackControl.rsc` lines 58-59, 64-66):
```gisdk
        AppendToLogFile(0, "FeedbackControl: iteration " + String(i) + " of " +
                           String(n) + " complete, leaving the feedback loop.")
...
    AppendToLogFile(0, "FeedbackControl: iteration " + String(i) +
                       " complete, starting iteration " + String(i + 1) +
                       " of " + String(n) + ".")
```
**What differs**: an added diagnostic log write on both branches. It reads
`Args.Iteration`/`Args.FeedbackIterations` but writes nothing that any other
step reads, so it cannot change any modeled quantity.
**What it costs**: nothing; pure observability addition.
**Registered?**: no (not needed; this is the class of addition the register
does not track because it cannot alter a number -- see UPGRADES.md's
framing, though no U- id names this specific line).
**Suggested fix**: none required.

## Return value

Report: `C:\projects\SACOG\converted_model\validation\semantic_review\semantic_FeedbackControl_2026-08-23.md`
Counts: 0 ERRORs, 0 WARNINGs, 3 NOTEs.
Nothing blocked the review.
