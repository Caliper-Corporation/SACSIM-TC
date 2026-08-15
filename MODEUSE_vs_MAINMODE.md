# `MODEUSED` priority + mask, or `MainModeField`? Settled, with the reasoning

**Decision, 2026-08-13: SACSIM converts `MUSTUSEMODE` as a PRIORITY of `2` in
the submode's `MODEUSED_*` column PLUS a post-skim zero-IVT mask.
`MainModeField` stays UNSET.**

This file exists because the decision is counter-intuitive, the evidence for it
is spread across a session's worth of work, and **a later session read one
paragraph of Bentley's PT reference and reversed it.** If you have just done
that, read section 3 before changing anything: the paragraph that appears to
settle it the other way is the second half of a two-part description, and the
first half says the opposite of what the second half implies on its own.

---

## 1. The two mechanisms, in one line each

| mechanism | what it does | when the required mode cannot serve a pair |
|---|---|---|
| **priority `2`-`9`** in `MODEUSED_<x>` | per-node filter on the path pool: a path's priority is the MAX over the modes it uses, and only the highest-priority downstream paths stay in the pool | silently returns an ordinary path, unlabelled |
| **`MainModeField`** | hard constraint during path CONSTRUCTION: every path must use one of the marked modes in its MAIN section | returns nothing |
| **post-skim zero-IVT mask** | blank the whole skim vector where the required mode's own IVT core is zero | blanks the pair |

Priority and the mask are used TOGETHER here. They are not alternatives.

---

## 2. What Cube actually does, quoted in full

`references/data/bentley/cube_voyager/public_transport/238_theory.md`,
"Enumerating routes with a must-use mode specified", lines 786-792. **All four
sentences matter and they are usually quoted two at a time.**

> When enumerating routes required to use a particular transit mode, the
> route-enumeration process uses a similar procedure. If you specify two or
> more must-use modes, the process enumerates any route that uses at least one
> of the modes.
>
> **When establishing the minimum-cost route, the process considers all
> possible routes, regardless of whether they use the specified transit
> modes.**
>
> **For a particular origin-destination pair, the process calculates a cost
> limit using spread factors** as described in Finding minimum-cost routes. If
> this value exceeds the total of the cost (along the minimum-cost path) plus
> `MUMEXTRACOST`, then the process reduces the cutoff value to this total. The
> limit on transfers is based on the number of transfers on the **minimum cost
> route**, `EXTRAXFERS1` and `EXTRAXFERS2`.
>
> The route-enumeration process only outputs routes that use a specified
> must-use mode at some point in the trip. The process enumerates routes if at
> least one line in the bundle uses the specified mode. The route-evaluation
> process eliminates routes that do not use the specified transit mode.

And from line 828:

> If routes have a must-use mode, the route-evaluation process checks to ensure
> that all routes satisfy the condition. (The route-enumeration process only
> ensures that at least one line in a transit-leg bundle satisfies the
> condition.)

So Cube runs FOUR steps, in this order:

1. find the minimum-cost route **over all modes, ignoring the must-use rule**
2. set a cost cutoff as a SPREAD around that unconstrained minimum, and a
   transfer cap from that unconstrained minimum's transfer count
3. enumerate only routes inside that cutoff that use the mode (bundle-level)
4. evaluate, eliminating any route that does not actually use the mode
   (route-level)

---

## 3. Why the last sentence does NOT mean "hard constraint"

The sentence that reverses people is:

> The route-evaluation process eliminates routes that do not use the specified
> transit mode.

Read alone, that sounds like `MainModeField`: every surviving path uses the
mode, so surely a construction-time constraint is the faithful mapping.

**It is not, because of step 2.** The set being filtered was built inside a
cost band anchored to the UNCONSTRAINED optimum. That anchor is the entire
difference:

- **Cube** cannot return a wildly circuitous rail path, because such a path
  falls outside the spread around the all-modes minimum and is never enumerated
  in the first place. There is nothing for evaluation to eliminate and nothing
  to report.
- **`MainModeField`** has no such anchor. It optimises the CONSTRAINED problem,
  so the best rail path IS the answer no matter how bad it is. There is no
  reference to the unconstrained optimum anywhere in it.

Cube's filter is the second half of "search freely, then discard". A
construction-time constraint is a different algorithm that happens to share the
filter's post-condition. **Identical post-conditions, different route sets.**

The bundle-level / route-level distinction in the line-828 quote is about
Cube's own two stages disagreeing with each other, not about construction
versus filtering. It is not evidence for `MainModeField` either.

---

## 4. The mapping, stage for stage

Once Cube is read as four steps, the conversion is a two-mechanism map onto a
two-stage source:

| Cube stage | what it contributes | our mechanism |
|---|---|---|
| enumeration: output routes using the mode, inside the spread | REACHING for the mode without abandoning cost sense | **priority `2`** -- biases the pool toward paths containing the mode, still inside ordinary path search |
| evaluation: eliminate routes not using the mode | the guarantee that what survives really uses it | **post-skim zero-IVT mask** |

Each half fails alone, and they fail in opposite directions:

- **priority alone** leaves Cube's own fallback in place. Where the mode cannot
  serve a pair, an ordinary path is returned and written into a matrix named
  for the submode.
- **the mask alone** blanks pairs the source model serves, because the
  pathfinder returned a non-rail path that then had to be discarded.

`MainModeField` collapses both stages into one construction-time constraint and
matches neither.

---

## 5. The measured evidence

MWCOG Gen3, four submodes, against Cube's own packaged reference skims. This is
the only direct comparison anyone has run.

| measure | `MainModeField` | priority + mask |
|---|---|---|
| commuter rail, connected pairs vs Cube | **+209.9%** | **+5.8%** |
| commuter rail, in-vehicle time vs Cube | 1.105 | **1.004** |
| commuter rail, demand loaded | 95.3% | **99.7%** |
| zones Cube reaches that we did not (bus+rail submode) | **369** | 12 |

Both failure directions are exactly what section 3 predicts:

- **over-return**: a 253-minute commuter-rail path returned against a
  147-minute alternative, on O-D pairs Cube never enumerates. Cube's spread
  excluded it; `MainModeField` had no spread to consult.
- **under-return**: 369 zones unreachable that Cube reaches perfectly well.

A note on reading the pair counts: **expect OTHER submodes' counts to RISE when
moving to priority + mask, and do not read that as a regression.** Removing a
constraint that was wrongly deleting pairs unmasks the structural route-set
difference every submode already carries. On the same model one submode went
+2.4% -> +15.5% connected while its total travel time went 1.138 -> **1.011**
and its walk access 1.359 -> **1.034**. The pair count got worse and the model
got better. Judge on level-of-service cores.

---

## 6. Why `MainModeField` is still the right default for a model you BUILD

This is not a claim that `MainModeField` is a bad option, and the two positions
are both true at once because they answer different questions.

**Building a model:** mode choice needs certainty that a rail skim is a rail
skim. If the engine quietly returns a bus path in a rail matrix, mode choice
reads attractive level of service, assigns trips to rail, and assignment cannot
then load them onto a rail path that does not exist. An empty cell is the
truthful answer, and only `MainModeField` produces one. Circuitous forced paths
are CORRECT output: mode choice is what decides 253 minutes is unattractive.

**Converting Cube:** the source has the fallback behaviour, and the conversion
reproduces the source. Priority + mask matches Cube's route set; `MainModeField`
does not.

So Cube's own design is, by the standards of a model being built, defective --
it can hand mode choice a bus path labelled rail. SACSIM inherits that
deliberately. **Register it as a reproduced defect, with `MainModeField` named
as the fix if SACOG ever wants it corrected.**

---

## 7. What would actually change this decision

Not prose. The decision rests on a measured route-set comparison, so overturning
it takes a measurement:

- a run showing `MainModeField` reproducing Cube's connected-pair count and
  level-of-service cores BETTER than priority + mask, on a real reference;
- or evidence that TransCAD's `MainModeField` consults an unconstrained
  optimum when constraining -- which would remove the mechanism difference in
  section 3 and is not something the documentation claims;
- or a decision by SACOG that they want the model CORRECTED rather than
  reproduced, which is a scope change, not a technical finding.

Reading a single Bentley paragraph is none of these. That paragraph is quoted
in full in section 2 and is consistent with the decision.

---

## 8. What SACSIM actually codes

Four PT user classes, differing in two lines:

    onlyloc   delmode=1-2                  modes 1 and 2 disabled
    mustlrt   mustusemode=1, delmode=2     mode 2 disabled, mode 1 required
    mustcom   mustusemode=2                mode 2 required
    (general) neither                      everything enabled

Which produces `converted_model\scenarios\<scen>\input\transit\mode_table.bin`:

    Mode_Name   ID T   LOC   LRT   COM   ALL
    Guideway     1 T     .     2     1     1
    Commuter     2 T     .     .     2     1
    Local        3 T     1     1     1     1
    XFER        12 H     1     1     1     1
    WACC        13 H     1     1     1     1
    WEGR        14 H     1     1     1     1
    PNRS        15 H     1     1     1     1

`.` = 0/blank, disabled. No `MAINMODE_*` column exists, deliberately.

**Both `MUSTUSEMODE` lists name a single mode**, so the disjunctive question
does not arise here. It would elsewhere: priority values are DISJUNCTIVE
because a path's priority is the MAX over its modes, so `mustusemode=3,5`
transcribes directly as `2` on both, with no mechanism switch.

**The mask is still owed.** It goes on `railt` (`mw[02]=timea(0,1)`) for
`mustlrt` and `commt` (`mw[03]=timea(0,2)`) for `mustcomm`, using the per-mode
skim variable `"<MODE_NAME>.<field>"` -- NOT the `SkimModes` property, which is
a different and frequently broken mechanism. Until the mask exists, the two
must-use classes are only half converted, and their skims will contain paths
that never touch the required mode.

---

## See also

- `skill-gisdk\references\modeling\transit_mode_table.md`, "Requiring a mode"
  -- the three mechanisms in general, and the TransCAD-side semantics
- `skill-cube\references\conversion_patterns.md`, "Cube's submode split"
- `DEFECT_REGISTER.md` -- where the inherited fallback is registered
- `..\ROADMAP.md` section 4.4 -- the structural gaps this sits among
