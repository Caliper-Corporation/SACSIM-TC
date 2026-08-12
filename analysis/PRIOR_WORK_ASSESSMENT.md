# Prior TransCAD work -- R0.5 assessment

`from_client\SACSIM net\SkimmingAndAssignment\process_sacog.rsc`, 304
lines, one macro `"sacognet"`, Tier-1 GISDK throughout. Built against the
**2020** network at `E:\projects\sacog net\`.

**Verdict: reference-grade, not reusable as-is. Re-author, mine for
proven API sequences.**

It is a working prototype of the auto side end to end: link field
derivation, network build, 9 skims, 9-period assignment. That makes it
genuinely valuable as evidence that the approach works and as a source of
verified Tier-1 call sequences. It is not a starting point for the
converted model, because its constants are stale, its structure is a
single monolithic macro with no `Args`, and the checks below found four
substantive errors against the Cube source.

## What it does, in order

| Lines | Work |
|---|---|
| 1-105 | Add AB/BA fields to `sacsim_2020.dbd`: speed curve, link class, use class, costs, impedances, freeflow time, per-period capacities, per-period flow and V/C |
| 106-116 | TAZ field on nodes from the centroid flag; `SPDCURV` and `LINKCLASS` from `CAPCLASS` |
| 117-122 | `ALPHA` by link class (6.0 / 5.0 / 4.0); `FreeflowTime` with a 9999 sentinel |
| 125-156 | Operating cost, toll costs, and impedance for 3 modes x 3 VOT classes |
| 158-174 | Capacity by period, joined from `capclass.bin`, scaled by a 9-value period factor |
| 176-206 | `Network.Create` with filter and link fields, then `Network.Settings` centroids |
| 208-262 | `Network.Skims`: 3 VOT x 3 modes, with `DisableLinks` exclusions and intrazonal fill |
| 263-302 | `Network.Assignment`: 9 periods x 9 classes, flow tables joined back to links |

## What is directly reusable

- **The `CAPCLASS` classification lists.** Lines 109-114 reproduce the
  Cube source's line 190-195 lists exactly (`1,6,8,9,16,18,26,36,40,46,51,56`
  to curve 1; `2,22,24` to curve 2; else 3). Verified against source.
- **The freeflow-time sentinel.** `CAPCLASS` in `0,7,99,61` or `SPEED = 0`
  gives 9999. Matches Cube lines 199 and 474.
- **The impedance formula.** `FreeflowTime + (toll * ivot + AOCost * ivot)`
  is algebraically `time + (toll + AOCost) * ivot`, which is exactly what
  the Cube `FUNCTION` block computes at line 3826. Correct.
- **The API sequences.** `Network.Create` field binding,
  `Network.Skims` with `DisableLinks` / `EnableLinks` around a class,
  `Distribution.Intrazonal` for intrazonal fill, `Network.Assignment`
  with `AddClass`, and joining a flow table back to the link layer. These
  are proven working calls and save lookup time. Verify signatures
  against the gisdk data files anyway before reuse.
- **The 9-period list and capacity factors.**
  `{h07, h08, h09, md5, h15, h16, h17, ev2, n11}` with factors
  `{1, 1, 1, 5, 1, 1, 1, 2, 5.3}`. Cross-check the factors against the
  Cube `CAPFAC` per period before trusting them.

## Errors found against the Cube source -- do not inherit

### 1. Wrong volume-delay function (blocking)

The prototype uses `DelayFunction = {Function: "emme2.vdf", ...}` with
`ALPHA`. **SACSIM does not use a BPR-family function.** Cube lines
3813-3826 define a customized **conical** function, three variants by
link class, each with a ceiling term and an additive ramp delay:

    TC[1] = T0*min(9/10 - 6.0*(1-0.88*(V/C)) + sqrt(36.0*(1-0.88*(V/C))^2 + 121/100),
                   9.1 + 0.5*(V/C))
            + lw.ramp*min(-0.029 + sqrt(324.0*(1-1.8*(v/c))^2 + 1.06) - 18.0*(1-1.8*(v/c)),
                          12 + (v/c))

TC[2] and TC[3] are the same shape with alpha 5.0 / 4.0 and scaling
0.86 / 0.83, ceilings 7.2 and 5.3. The source comment credits DKS,
3/7/2019, for gradual arterial delay, non-negative delay, and softer
ceilings above v/c of 2.

The prototype's `ALPHA` values of 6.0 / 5.0 / 4.0 DO match the conical
alphas, so the author read the source and mapped the parameter, then fed
it to the wrong functional form. Reproducing SACSIM assignment needs this
conical function, the ceiling, and the ramp term.

### 2. Assignment omits the commercial vehicle streams (blocking)

The prototype declares 9 classes: 3 modes (DA, S2, S3) x 3 VOT. It has no
commercial vehicles at all.

The Cube assignment carries **15 demand streams grouped into 12
classes**. Five vehicle types (`DA, C2, C3, S2, S3`) x 3 VOT gives 15
streams; SOV and 2-axle commercial share a class within each VOT because
they share the `tollda` impedance, which collapses 15 to 12. Confirmed
three ways: the `V=` accumulator at Cube line 3827, the `FUNCTION COST`
block at 3853 (`(time + (li.tollda + lw.AOcost)*ivot1) * (v1 + v2*C2PCE)`
groups v1 and v2 under one impedance), and the model documentation
section 3.5.3, which lists all 12 classes explicitly.

C2 and C3 do NOT share a toll field: C2 is charged `tollda`, C3 is
charged `tollcv`. C2 and C3 carry `C2PCE` and `C3PCE` passenger-car
equivalents.

### 3. `CostDA` multiplies where the source adds

    LN.AB_CostDA = LN.AOCost * nz(LN.[AB toll_da])       // prototype
    (li.tollda + lw.AOcost)                              // Cube, line 3826

A multiply is wrong, and it silently zeroes the cost wherever the toll is
zero, which is most links. The prototype's own impedance fields use the
correct additive form, so this appears to be an isolated slip rather than
a misreading.

### 4. Exclusion filters test AB only

    sovexclude = "[AB USECLASS] = 2 or [AB USECLASS] = 3"

One Cube link attribute becomes an AB/BA pair in TransCAD, so every
exclusion doubles. This filter leaves the BA direction of an excluded
link available to SOV. The conversion skill flags this exact pattern.

Related inconsistency: `hov2exclude` is set to `null` for skimming (line
210) but to a real filter for assignment (line 264), and then never
passed to any `AddClass`. The HOV2 restriction is defined twice and
applied nowhere.

## Stale constants

| Constant | Prototype | 2035 source | 2050 source |
|---|---|---|---|
| `auto_cost_per_mile` | 0.160 | 0.1810 | 0.1856 |
| `userfee_per_mile` | 0.00 | 0.008 | 0.008 |

VOT breakpoints (7.25 / 16.85 / 38.80) and `HOV2Divisor` /
`HOV3Divisor` of 1.0 DO match the current source. The Cube comment
confirms the divisor change: "was 1.66 - No need to divide by occupancy
since DaySim places shared ride trips in higher VOT class."

## Structural gaps

Expected in a prototype; listed so nobody assumes coverage.

- No `Args`. Every path and constant is inlined, and the folder is
  hard-coded to `E:\projects\sacog net\`.
- Single monolithic macro, not model-step shaped
  (`Macro "X" (Args, Result)`).
- No feedback loop, no MSA averaging of demand.
- No toll optimization sub-loop.
- No transit, external, airport, or commercial vehicle demand.
- Convergence set to 100 iterations at 1e-4. Cube uses
  `MAXITERS=300` with a relative gap that TIGHTENS across feedback
  iterations: 0.0006 early, then 0.0003, then 0.0002.

## What else is in `SACSIM net\`

To be inventoried properly in R1.4. First read: `sacsim_2020.dbd` plus
its tables is the imported 2020 network and is genuine converted input.
The `sacog_*.mtx` skim matrices and the `sacog_flow_*` tables are
**outputs of this prototype**, not model inputs, and should not be
converted or carried forward.
