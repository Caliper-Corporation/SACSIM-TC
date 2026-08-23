# Semantic review -- HighwayAssignment.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 3470-4216 (six `RUN PGM`
blocks: steps 47, 48, 49, the two toll-loop blocks, and step 50).
Reviewed 2026-08-23. Register ids already covering this file: D-19, D-22, S-23,
S-24, S-25, I-11, I-12, I-13, I-27, U-01, U-12.

## Verdict

**2 ERRORs, 3 WARNINGs, 6 NOTEs.**

The arithmetic of this file is, with two exceptions, a faithful reproduction of
its six Cube blocks. The delay-function plugin matches the deck's three `TC[n]=`
expressions term for term and constant for constant, including the deck's
rounded `-0.029` literal rather than its derived value. The fifteen demand
streams, the auxiliary-demand value-of-time splits, the MSA weights, the class
list, the PCE weighting, the exclusion sets (D-19 included), the toll
optimizer's five branches and its escalation test, the apportionment by length
share, and the step 50 convergence statistics all agree line for line with the
source. Every hard-coded number in the Cube range resolves either in the macro,
in `sacsim.c`, or in `sacsim23.parameters`; R6.1's constants cross-check is
clean for this range.

The two errors are both in what reaches the delay function and the class
impedances rather than in the expressions themselves.

**F1 is the serious one.** Cube's step 49 `PHASE=LINKREAD` recomputes `T0` from
the link's coded speed on every link, with a zero-speed guard, and never
consults step 1's 9999-minute dead-link sentinel. The conversion feeds the
plugin `AB_FFTIME`, which IS that sentinel. **6,480 link-directions carry 9999
minutes of free-flow time in the conversion where Cube's assignment carries a
median of 8.72 minutes**, and 3,837 of them are open to all fifteen classes in
both models. This is a Cube behaviour that the conversion has silently
neutralised, which the governing rule makes a finding rather than a fix.

**F2**: `AB_AOCOST` is a single non-period field that only `HighwaySkimming`
writes. `HighwayAssignment` reads whatever value the LAST skimmed period left
behind, so the six peak periods run on `n11`'s off-peak user fee.

The three warnings are register gaps rather than code faults: the
Frank-Wolfe-to-CUE substitution is in no register; D-22's stated magnitudes are
an artefact of F1 rather than Cube's own numbers; and the two-direction
exclusion filter is discussed in the file header but appears in no register
entry.

## Block-by-block

### 3470-3574 -- `PGM=MATRIX` step 47 create vehicle trips matrices -> `HA Vehicle Trips`

**Cube.** Reads `autotrips.<per>.mat` (nine cores, DA/S2/S3 by three VOT bands),
`veh.aux.<per>.mat` (five cores DA/S2/S3/C2/C3) and last iteration's
`veh.avg.<per>.previous.mat`. Builds fifteen work matrices: for each VOT band,
the band's own DaySim demand plus a fixed share of the auxiliary demand
(0.1 / 0.3 / 0.6 for the three person-car streams, lines 3496-3508), and the two
commercial streams split 0.08/0.31/0.61 and 0.07/0.29/0.64 (lines 3513-3520)
under `if (@tolls.ntc@ = 3)`. Then the successive average:
`mw[41] = (mi.3.01*ofac + mw[01]*nfac)*10000`, `rowfix`, `rowfac(...,0.0001)`,
with `nfac = 1/@iter.ssi@`.

**Macro.** Same fifteen cores in the same `mato` order (`da1 s21 s31 c21 c31 da2
...`), same shares in `HA Auxiliary Shares`, same `nfac`/`ofac` from
`Feedback Iteration Params`, and `Round(prev*ofac + veh*nfac, 4)` standing in for
scale/integerize/rescale. The `tolls.ntc = 3` gate becomes a `Throw` rather than
a silent zeroing of both truck streams, which is a strictly safer reproduction of
a branch that cannot be false on this delivery.

**Agree.** Index arithmetic checked cell by cell: `cores[(v-1)*5+k]` against
`auto_cores[(v-1)*3+k]` reproduces `mw[1..3] / mw[6..8] / mw[11..13]` exactly,
and `cores[(v-1)*5+4]` / `+5` reproduce `mw[4,9,14]` / `mw[5,10,15]`. The
`iter.ssi` mapping is verified against Cube lines 626-648: default 2, forced to 1
on iteration 1, which is what `StepDenominator = if i = 1 then 1 else 2` gives.
See F6 for a documentation error about what `ROWFIX` actually does.

### 3659-3680 -- `PGM=NETWORK` step 48 set prevvol and prevtime -> `HA Prepare Network`

**Cube.** Two assignments, `prevvol = v_1` and `prevtime = time_1`, then a
`NETO` that drops 110 loaded-volume columns so the next assignment's appended
variables are numbered `_1` again.

**Macro.** Copies `AB/BA_<per>_VOL` into `_PREVVOL` and `_TIME` into `_PREVTIME`,
then builds the three assignment-only field families (`ASGNCAP`, `RAMPMTR`,
`COSTCV`) and refreshes the compiled network.

**Agree on the part that changes a number.** U-12 correctly disposes of the
column drop. The `ASGNCAP` derivation matches Bentley's rule
(`202_phases.md` line 108: `C = CAPACITYFOR(LI.LANES, LI.CAPCLASS) * CAPFAC`),
and `SPDCAP CAPACITY[n]=` with no preceding `LANES` keyword presets lanes 1-9, so
a per-capclass table is the right shape (`203_control_statements.md` line 3291).
Zero capacity carried as `1e9` is S-25 and matches Bentley's "treats a link
capacity of 0 as infinite capacity". The ramp-meter membership test is handled as
list membership, correctly (see F7 for a sweep omission). One documentation error
about unlisted capacity classes is F8.

### 3684-3873 -- `PGM=HIGHWAY` step 49 vehicle trip assignment -> `HA Run Assignment`, `HA Assignment Classes`, `HA Exclusion Filters`, `HA Write Back`

**Cube.** `COMBINE=EQUI, MAXITERS=300, RELATIVEGAP=@iter.relgap@, gap=0, raad=0,
aad=0`. `LINKREAD` sets `LINKCLASS = li.spdcurv`, `SPEED = li.speed`,
`t0 = li.distance*60/CmpNumRetNum(li.speed,'=',0,1,li.speed)`, `t1 = li.prevtime`,
the RAD user fee, `lw.AOCost = li.distance * (CostPerMile + Link_UserFee)`, the
four `ADDTOGROUP` blocks, and `lw.RAMP`. `ILOOP` loads fifteen volumes down
twelve paths. `ADJUST` defines the three `TC[n]` curves, the PCE-weighted `V`
function, the twelve impedances and the `FUNCTION COST`.

**Macro.** Fifteen `AddClass` calls in Cube's `PATHLOAD` order, each with the
band's `VOI = VOTBreak/60 * divisor`, the stream's PCE, its cost field and its
exclusion filter; a compiled `.vdf` plugin for the delay function; a flow table
joined back onto the link layer.

**Agree on the expressions, differ on one input.**

- **The plugin matches the deck term for term.** Curve 1: `c0 = 9/10`,
  `alpha = 6`, `beta2 = 121/100`, `factor = 0.88`, ceiling `9.1 + 0.5*vc`;
  curve 2: `7/8`, `5`, `81/64`, `0.86`, `7.2 + 0.5*vc`; curve 3: `5/6`, `4`,
  `49/36`, `0.83`, `5.3 + 0.5*vc`; ramp: `-0.029`, `18`, `1.06`, `1.8`, ceiling
  `12 + vc`, added rather than multiplied by `T0`, exactly as `lw.ramp*min(...)`
  is. `curve_index` maps 0 to 1, which is Bentley's own rule
  (`202_phases.md` line 88, "If LINKCLASS < 1, set LINKCLASS = 1"), so
  `spdcurv = 0` takes `TC[1]` in both models. **Nothing is dropped, added,
  reordered or re-derived.**
- **`VOI` is the right transform.** Cube is `time + cost * ivot` with
  `ivot = 60/VOT`; TransCAD is `time + cost / VOI`. `VOI = VOT/60 = 1/ivot`, so
  `cost/VOI = cost*ivot`. The shared-ride divisor divides Cube's money term, so it
  multiplies `VOI`; the code does that, and `div = {1,1,1,HOV2,HOV3}` is aligned
  with `streams` order da, c2, c3, s2, s3. I-27 holds: both divisors are 1.00.
- **`AB_Flow_PCE` is the right column for `_VOL`.** Bentley: "V _ = Total volume
  calculated applying the V function", and the deck's V function is PCE-weighted.
  Verified numerically on `flow_h07.bin`: the PCE-weighted sum of the fifteen
  per-class columns matches `AB_Flow_PCE` to 9.1e-13, while `AB_Flow` is the
  unweighted total (4,368 against 4,719 on the worst row). The fifteen per-class
  columns are unweighted, matching Bentley's `Vn _ = Volume for class n`, and are
  written to `_V1.._V15` in `PATHLOAD` order.
- **`AB_VOC` is `V/C`.** Verified: `AB_Flow_PCE / AB_<per>_ASGNCAP` matches
  `AB_VOC` on 3,000 sampled rows with zero mismatches.
- **D-19 is reproduced.** Group 1 is decorative (nothing excludes it), the S3
  filter is null, and the unusable-link guard therefore leaves those links open to
  the three shared-ride-3 classes. Note that capclass-7 links carry `USECLASS = 1`
  on all 3,837 directions, which puts them in **no group at all** in Cube, so they
  are open to every class -- correctly reproduced, since no converted filter
  matches them either.
- **Differ: the free-flow time slot.** F1.
- **Differ: the operating cost the classes read.** F2.

### 3881-4096 -- `PGM=NETWORK` step xx optimize tolls -> `HA Optimize Tolls`

**Cube.** `PHASE=LINKMERGE` walks every link and, for `TOLLID > 0`, accumulates
`TIME_1` into `tseg_toll_time`, the four coded tolls into `tseg_last*`, and takes
the running maximum of `VC_1` into `tseg_maxvoc`; for `GPID > 0` it accumulates
`TIME_1` into `tseg_gp_time`. `PHASE=SUMMARY` loops segments, and for
`adjust == 1` computes `time_saved = gp_time - toll_time`,
`vottoll = time_saved/60 * 17.80`, then per toll type
`if (ini > vottoll && maxvoc > 0.8) nxt = min(ini*2.0, max) else nxt =
max(min(vottoll,max),min)` gated on `max > 0`, `avg = (ini + nxt)/2`, and
`_maxTollChange = max(_maxTollChange, abs(ini - avg))`. The commercial toll is
`min(avgTollDA * 1.5, maxCV)` and is not optimised on its own.

**Macro.** Same accumulation per direction (the layer holds both), same
`nseg` bound, same five branches, same `avg[k] = (ini + nxt)/2`, same
`Max(max_change, Abs(ini - avg))`, same commercial rule
`Min(avg[1]*TollDAtoCV, hi_cv)` and the same unconditional inclusion of the
commercial term in the change maximum.

**Agree.** Column indices checked against the `LOOKUP` result numbers:
`tolls(3,·)` is column 5 `adjust`, `tolls(8,·)`/`tolls(12,·)` are `mintoll_da` /
`maxtoll_da`, and the macro reads `ADJUST`, `MINTOLL_DA`, `MAXTOLL_DA`. The
`SelectByQuery` scoping is correct (a Table read is scoped by the active set),
which is what keeps period 1's `ADJUST` from being overwritten by period 9's.
`nseg` from the toll table is 79 and the network's maximum `AB TOLLID` and
`GPID` are both 79, so the bound cannot truncate. `_maxTollChange` is a
program-local Voyager variable, fresh at 0 on each `run pgm` and therefore per
pass, which is what the macro's per-call `max_change = 0` reproduces; the
script-level `_maxTollChange = 0` at line 3647 is vestigial, since the break at
line 4104 reads `network._maxTollChange` from the `LOG VAR`.

The break placement is reproduced exactly, including that the converging pass
computes a toll and does not apply it. D-22 is reproduced as a mechanism; see F4
for its magnitudes. See F9 for the non-adjusted-segment edge case.

### 4115-4154 -- `PGM=NETWORK` step xx apportion new tolls -> `HA Apportion Tolls`

**Cube.** `TOLLDA = nextToll(2,TOLLID) * DISTANCE / tollseg_length(2,TOLLID)`,
and the same for S2, S3, CV, wrapped in a `loop _segment=1,_numseg` that never
uses `_segment`.

**Macro.** Runs the body once, correctly, and additionally rebuilds the four
`COST*` fields so the impedance moves with the toll. `nextToll(2,·)` is column 7
of the CSV, which is `avgTollDA`, and the macro reads `TOLLDA` from its own named
table which holds `avg[1]`. Correct.

**Agree.** Two edge cases the macro guards were measured and are inert on this
delivery: no toll segment has `TOLL_LEN <= 0` (0 of 79), and no link with
`TOLLID = 0` carries a nonzero coded toll (0 of 44,294 link-directions), so the
macro's blanket write of zeros where Cube leaves the field alone changes nothing.
See F11.

### 4190-4216 -- `PGM=NETWORK` step 50 summary convergence monitoring -> `HA Convergence Stats`

**Cube.** Per link: `_VXTold += v_1*prevtime`, `_VXTnew += v_1*time_1`,
`_delv = abs(v_1 - prevvol)`, `_maxdelv = max(...)`, `_maxdelt = max(...)` gated
on `v_1 + prevvol >= 1`, `_SSq += _delv*_delv`. One appended line per period per
feedback iteration.

**Macro.** Identical, over both directions, with `nz()` making a one-way link's
absent direction contribute zero and fail the `>= 1` guard. The written line
carries iteration, step denominator, period, both VXT sums, both maxima and the
sum of squares, in Cube's order.

**Agree.** No difference found.

## Findings

### F1 [ERROR] The delay function is fed the 9999-minute dead-link sentinel where Cube's assignment recomputes free-flow time from coded speed

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 3720-3721, step 49
`PHASE=LINKREAD`):

```
		  SPEED = li.speed
		  t0 = li.distance * 60 / CmpNumRetNum(li.speed,'=',0,1,li.speed)
```

Bentley, HIGHWAY program, "Phases" (`202_phases.md` line 118): "T0 (free flow
time): If set by LINKREAD stack, use that value." So Cube's `T0` on **every**
link is `60 * distance / speed`, with a zero speed guarded to a divisor of 1. It
never reads step 1's `time_1`. Step 1's `time_1 = 9999` (line 201) reaches the
assignment only as `t1 = li.prevtime`, the starting time for the first path
build, and the `ADJUST` phase overwrites it on the first pass:
"Major Link loop: Linkno = 1, NumLinks ... Apply the appropriate TC and Cost
Functions (based on LinkClass) to compute revised Time and Cost"
(`202_phases.md` line 522). At `C = 0`, which Bentley treats as infinite, `V/C`
is 0 and `TC[1]` returns exactly `T0`.

**GISDK** (`sacsim23.parameters` line 175, and `Initialization.rsc` line 404):

```gisdk
Args.HwyVDFFields = { "Type": "array", "Value": {"FFTime", "ASGNCAP", "SpdCurv", "RAMPMTR", "None"}, ... }
```

```gisdk
    dead = (cc = 0 or cc = 7 or cc = 99 or cc = 61 or nz(spd) = 0)
    ...
    lyr.(d + "_FFTIME") = if dead then 9999 else 60 * dist / safe_spd
```

`HighwayAssignment.rsc` lines 68 and 586-588 bind slot 1 of the plugin to
`AB_FFTIME` / `BA_FFTIME`.

**What differs**: on the links Cube's step 1 marks dead, the conversion's
`T0` is 9999 minutes and Cube's is `60 * distance / max(speed, 1)`. The
conversion's own `S-23` slot contract calls slot 1 "free-flow time", and
`AB_FFTIME` is not the assignment's free-flow time -- it is step 1's `time_1`
seed, which is the right field for `AB_<per>_TIME` and the wrong one for `T0`.
On every other link `AB_FFTIME` equals Cube's `T0` exactly, so the divergence is
confined to the dead set.

**What it costs**: measured on `mtp_2035`, `scenarios\mtp_2035\output\networks\Highway.bin`:

| | |
|---|---|
| link-directions with `FFTIME = 9999` | **6,480** (capclass 7: 3,837; 99: 2,444; 61: 197; 62: 2) |
| Cube's `T0` on those, median | **8.72 minutes** |
| ... quartiles | 3.55 / 8.72 / 21.29 |
| ... under 1 minute | 458 |
| ... under 5 minutes | 2,197 |

Confirmed in the conversion's own output: `flow_h07.bin` carries `AB_Time > 9000`
on **3,601** AB directions, which is exactly the AB dead count
`probe_capacity_floor.rsc` reported for S-25.

The exposure splits two ways:

- **3,837 capclass-7 directions carry `USECLASS = 1` and `SPEED = 3`.** `USECLASS
  1` matches none of Cube's four `ADDTOGROUP` tests and neither does capclass 7 or
  a nonzero speed, so these links are in **no exclusion group** and are open to
  all fifteen classes. Their capacity is zero (`SPDCAP CAPACITY[1]=...,0,...` for
  class 7), hence infinite, so Cube prices them at a flat `20 * distance` minutes
  forever. The conversion prices them at 9999. Cube's step 4 distance skim DOES
  exclude capclass 7 (line 474); the assignment does not. That asymmetry is the
  source's, and it is the part the conversion has removed.
- **2,643 zero-speed and capclass-99 directions are the D-19 exposure.** Cube
  offers them to the three shared-ride-3 classes at a median 21.3 minutes; the
  conversion offers them at 9999. D-19's acceptance test asks "how much
  shared-ride-3 volume lands on them" -- with F1 in place that measurement is
  structurally zero and cannot answer the question.

**Registered?**: **No.** S-23 defines the slot as "free-flow time,
minutes -- AB_FFTIME / BA_FFTIME" and never states that Cube's step 49 derives
its own `T0`. S-25 is adjacent and correct on capacity; it does not touch `T0`.
`vdf_engine_check.py` verifies that the engine drives the plugin, and the
`vdf\` harness verifies the plugin against the deck's `TC[n]=` text, so neither
tool can see this: the expression is right and the argument is wrong.

**Suggested fix**: add a per-direction assignment free-flow field, computed with
no capclass condition and Cube's own zero-speed guard --
`AB_ASGNT0 = 60 * AB_DISTANCE / (if nz(AB_SPEED) = 0 then 1 else AB_SPEED)` --
register it on the period networks, and point `Args.HwyVDFFields[1]` at it.
`AB_FFTIME` must keep the 9999 rule: `Initialization.rsc` line 627 seeds
`AB_<per>_TIME` from it, which correctly reproduces step 1's `time_1`, and
nothing else in `src\` reads it.

---

### F2 [ERROR] The auto operating cost is a single non-period field, so six of nine assignment periods run on `n11`'s off-peak user fee

**Cube** (lines 3728-3732 and 3761, step 49 `PHASE=LINKREAD`, evaluated inside
each period's own `RUN PGM`):

```
		  if ((@p@=4) | (@p@=8) | (@p@=9))
			Link_UserFee = (UserFeePerMile * FeeFactor) + OffPeakAdj
		  else
		    Link_UserFee = (UserFeePerMile * FeeFactor) + PeakAdj
		  endif
...
		  lw.AOCost = li.distance * (CostPerMile + Link_UserFee)
```

**GISDK** (`HighwaySkimming.rsc` lines 237-256 -- the only writer of `AOCOST` in
the whole of `src\`):

```gisdk
    off_peak = (p = 4 or p = 8 or p = 9)
    ...
        fee = if off_peak then nz(lyr.(d + "_FEEOP")) else nz(lyr.(d + "_FEEPK"))
        lyr.(d + "_AOCOST") = dist * (cost_per_mile + fee)
```

and `HighwayAssignment.rsc` lines 506-507 and 1159-1162, which only ever READ it:

```gisdk
        lyr.(d + "_COSTCV") = nz(lyr.(d + "_AOCOST")) +
                              nz(lyr.(d + "_" + per + "_TOLLCV"))
...
        lyr.(d + "_COSTDA") = nz(lyr.(d + "_AOCOST")) + o_da
        lyr.(d + "_COSTS2") = nz(lyr.(d + "_AOCOST")) + o_s2
        lyr.(d + "_COSTS3") = nz(lyr.(d + "_AOCOST")) + o_s3
        lyr.(d + "_COSTCV") = nz(lyr.(d + "_AOCOST")) + o_cv
```

**What differs**: `AB_AOCOST` / `BA_AOCOST` are **not** period-qualified fields.
`HighwaySkimming` overwrites them nine times, once per period, and the value that
survives into `HighwayAssignment` is the last one written. `Args.periods` ends
with `n11`, which is `p = 9` and therefore off-peak, so every read in
`HighwayAssignment` gets `dist * (AutoCostPerMile + FEEOP)`. Cube recomputes
`lw.AOCost` inside each period's own `HIGHWAY` run and always has the right one.

Two paths are affected:

- `HA Prepare Network` rebuilds `COSTCV` from the stale value on **every** toll
  pass of **every** period, so the three-axle commercial class carries the wrong
  money term from pass 1 onward.
- `HA Apportion Tolls` rebuilds `COSTDA`, `COSTS2`, `COSTS3` and `COSTCV` from the
  stale value and pushes them into the network, so from toll pass 2 onward all
  fifteen classes do.

Pass 1's `COSTDA` / `COSTS2` / `COSTS3` are correct, because the skim pushed
per-period values into each period's own `.net`.

**What it costs**: measured on `scenarios\mtp_2035\output\networks\Highway.bin`,
`FEEPK` and `FEEOP` differ by exactly **$0.008 per mile on every link** (0.020
against 0.012 on 19,900 links, 0.012 against 0.004 on 2,247). Against
`AutoCostPerMile = 0.181` that is a 4.1% understatement of the money term. In
impedance minutes the understatement is `0.008 * ivot` per mile:

| class | `ivot` (min/$) | minutes understated per mile |
|---|---|---|
| VOT1 (7.25 $/hr) | 8.276 | 0.066 |
| VOT2 (16.85 $/hr) | 3.561 | 0.028 |
| VOT3 (38.80 $/hr) | 1.546 | 0.012 |

On a 15-mile VOT1 path that is about **1.0 minute** of impedance, roughly 5% of a
20-minute trip. It applies to `h07`, `h08`, `h09`, `h15`, `h16` and `h17` -- and
those are exactly the six periods whose toll table carries `ADJUST = 1` and which
therefore run more than one toll pass. `md5`, `ev2` and `n11` carry `ADJUST = 0`
on all 79 segments, break at pass 1, and are off-peak anyway, so they are
correct by coincidence.

**Registered?**: **No.**

**Suggested fix**: either make `AOCOST` period-qualified (`AB_<per>_AOCOST`), or
have `HA Prepare Network` recompute it per period from `AB_FEEPK` / `AB_FEEOP`
with the same `p = 4 or p = 8 or p = 9` test the skim uses. The second is the
smaller change and keeps the field transient, which is what its own DCB
description already calls it.

---

### F3 [WARNING] The Frank-Wolfe to CUE substitution is in no register

**Cube** (line 3693):

```
		COMBINE=EQUI,MAXITERS=300,RELATIVEGAP=@iter.relgap@,gap=0,raad=0,aad=0;rmse=0.01
```

`COMBINE=EQUI` with no `ENHANCE` sub-keyword is plain Frank-Wolfe
(`203_control_statements.md`: "0 -- Normal Frank-Wolfe algorithm (default)").

**GISDK** (`HighwayAssignment.rsc` lines 582-583):

```gisdk
    o.Method = "CUE"
    o.Conjugates = 3
```

**What differs**: a conjugate Frank-Wolfe with three retained directions replaces
plain Frank-Wolfe. Both solve the same user-equilibrium problem and both stop on
the same relative gap, so the equilibrium link COSTS agree to within the
tolerance; link FLOWS are not unique at UE where equal-cost parallel paths exist,
so a link-for-link comparison against a Cube run carries a residual by
construction.

**What it costs**: unquantified, and bounded by the relative gap (6e-4 down to
2e-4). The conserved quantities -- VMT, VHT, total flow -- should agree.

**Registered?**: **No.** `HighwayAssignment.rsc` lines 532-546 explain the choice
well; `DEFECT_REGISTER.md` and `UPGRADES.md` contain no `CUE`, `COMBINE`,
`Frank-Wolfe`, `conjugate` or `RELATIVEGAP` entry. This is the class of change
the register exists for: it cannot be shown not to move a number, so it belongs
in `DEFECT_REGISTER.md` as an `S-` entry, not in `UPGRADES.md`.

**Suggested fix**: open an `S-` entry carrying the header's own reasoning, the
gap targets, and the statement that link flows are non-unique at UE. It is a
documentation change; the code is defensible as written.

---

### F4 [WARNING] D-22's magnitudes are the conversion's, not Cube's -- they are a consequence of F1

**Cube** (lines 3944-3946, `PHASE=LINKMERGE`):

```
			if (TOLLID > 0)
				tseg_toll_time[TOLLID] = tseg_toll_time[TOLLID] + TIME_1
```

`TIME_1` is Bentley's `TIME _ = Congested travel time`
(`203_control_statements.md` line 856), which the `ADJUST` phase writes on every
link every pass. On a switched-off tolled link it is `T0 * 1.0` = `60*distance`,
not 9999.

**Register** (`DEFECT_REGISTER.md`, D-22):

> Step 1 gives every one of them `time_1 = 9999`, and `LINKMERGE` adds all of it
> to the segment's travel time. The sums are exact multiples of 9999 and can be
> read straight off the optimizer's own output.

**What differs**: the 9999 contributions exist because of F1 and are an artefact
of the conversion. Cube's own contributions are the links' real free-flow times.
Recomputed off the staged 2035 network for `h07`:

| segment | tolled links | switched off | conversion `tolltime` | Cube-equivalent `tolltime` | `gptime` |
|---|---|---|---|---|---|
| 6 | 9 | 1 | 10,001.79 | **45.67** | 5.77 |
| 45 | 26 | 24 | 239,976.85 | **747.82** | 15.05 |
| 46 | 28 | 26 | 259,974.87 | **754.13** | 16.78 |

D-22's structural counts are right (33 of 79 segments contain a switched-off
tolled link; 205 of 598 tolled links are capclass 99). Its OUTCOME is also right,
and this was checked rather than assumed: at segment 6 the implied toll is
-$2,965 in the conversion and -$11.84 in Cube, both far below `minDA`, so both
take the `else` branch and both land on the floor. Segments 45 and 46 are
negative in both. The escalation branch's `maxvoc > 0.8` half is unaffected by
the magnitude.

**What it costs**: **no model result moves** on this scenario and period. What is
wrong is the register's account: it attributes to Cube a quantity two orders of
magnitude larger than Cube's, and presents it as reproduced source behaviour. A
reader checking whether the conversion is faithful here would be misled, and the
"three live segments are mispriced" table's arithmetic reads as Cube's when it is
ours.

**Registered?**: D-22 exists; its description is wrong on this point.

**Suggested fix**: after F1 is settled, re-measure D-22 and rewrite the numbers.
State that the outcome (tolls floored on 33 segments, three of them live) is
unchanged, because that is the load-bearing part and it survives.

---

### F5 [WARNING] The exclusion filters test both directions of a per-direction Cube condition, and no register entry covers it

**Cube** (lines 3736-3752): a Cube network stores one record per direction of
travel, so `if (li.USECLASS == 2) ADDTOGROUP=2` and the two guard blocks act on
**one direction**.

**GISDK** (`HighwayAssignment.rsc` lines 778-785):

```gisdk
    bad = "([AB_SPEED] = 0 or [BA_SPEED] = 0 or " +
          "[AB_CAPCLASS] = 99 or [BA_CAPCLASS] = 99)"
    u = "[AB_" + per + "_USECLASS]"
    v = "[BA_" + per + "_USECLASS]"

    g2 = "(" + u + " = 2 or " + v + " = 2)"
```

**What differs**: `ExclusionFilter` selects RECORDS, and the import merged the
two directional records into one AB/BA link, so a link excluded in one direction
is removed in both. The file header at lines 669-674 states this and argues that
over-restriction is the defensible error, which is right. It is the same
mechanism S-15 registers for the step 4 distance skim, and it has no register
entry for the assignment.

**What it costs**: measured on `mtp_2035`, two-way links whose two directions
disagree on the condition:

| condition | h07 | md5 |
|---|---|---|
| `USECLASS = 2` in one direction only | 1 | 0 |
| `USECLASS = 3` in one direction only | 0 | 0 |
| `USECLASS = 4` in one direction only | 0 | 1 |
| `speed = 0 or capclass = 99` in one direction only | 58 | 58 |

Fifty-nine link-records out of 17,735 two-way links, and the 58 in the guard set
are additionally inert while F1 stands, because their surviving direction already
prices at 9999. Small, but it is a divergence the delivery's own inventory does
not list, and it will stop being inert if F1 is fixed.

**Registered?**: **No.** S-15 is scoped to `Initialization.rsc` and the distance
skim.

**Suggested fix**: extend S-15 or open a sibling entry naming
`HA Exclusion Filters`, carrying the counts above.

---

### F6 [NOTE] `ROWFIX` truncates with carry and does process the intrazonal; S-24 and the file header say otherwise

**Cube** (line 3538): `m41 = rowfix(41)` -- two arguments omitted, so the
starting column and the rounding factor both take their defaults.

Bentley, `203_control_statements.md` lines 305-313:

> ROWFIX(mw) - Convert mw to integer values (start at column intrazonal + 1, with
> rounding factor = 0).
>
> ... With a rounding factor of 0 each cell is truncated and its fractional
> remainder is carried to the next cell. With a rounding factor of 0.5, each cell
> is rounded to the nearest integer ...
>
> ... the default condition is to start at the cell after the intrazonal cell and
> **wrap around until the intrazonal cell is the last cell processed**.

**Register** (`HighwayAssignment.rsc` lines 229-235, and S-24):

> `rowfix` is Cube's BUCKET rounding: it integerizes a row while preserving the
> row total, and it starts one column PAST the intrazonal, so the diagonal is
> left alone. ... The per-cell error is at most 5e-5 ...

**What differs**: two statements. Cube's default is bucket **truncation**, not
bucket rounding, so the per-cell difference against independent round-to-nearest
is up to one full quantum, 1e-4 trips, not 5e-5. And the intrazonal is not left
alone: the wrap-around processes it last. `Round(x, 4)` also processes the
diagonal, so the code is right and the comment is wrong about its own defence.

**What it costs**: nothing measurable. One ten-thousandth of a trip per cell, on
rows carrying thousands. Row totals are preserved by Cube's carry and are within
about 0.06 trips per 2,315-cell row under independent rounding, which the header
already states.

**Registered?**: S-24 exists; two sentences in it are wrong.

**Suggested fix**: correct S-24 and the header block to say "truncation with
carry", quote Bentley's default rounding factor of 0, drop the claim that the
diagonal is untouched, and restate the per-cell bound as 1e-4.

---

### F7 [NOTE] `INCLUSIVE_RANGES.md` omits the ramp-meter membership test, which is inside this file's range

**Cube** (line 3754):

```
        IF (li.DELCURV=@rampmeter@)
            lw.RAMP=1
```

with `rampmeter` set at lines 3611-3620 to `'1,3,4,5'`, `'4,5'`, `'2,3,4,5'`,
`'5'` or the sentinel `'999'`. This is list membership, and it is in the exact
class the sweep exists to catalogue.

**GISDK** (`HighwayAssignment.rsc` lines 447-449) handles it correctly:

```gisdk
            if ArrayPosition(pp.RampCurves, {r2i(v_delc[i])}, ) > 0
                then v_ramp[i] = 1
```

**What differs**: nothing in the code. `analysis\INCLUSIVE_RANGES.md` claims to
be "the complete catalogue" at 30 instances and this one is not in it; its own
`.rsc` even cites the file at the line. The sweep already gained five entries on
2026-08-23 when `TransitDemand.rsc` was converted, so this is the second known
omission.

**What it costs**: nothing here. The risk is to the file's standing as a
complete inventory.

**Registered?**: not applicable; this is an analysis-document gap.

**Suggested fix**: add line 3754 (`li.DELCURV = @rampmeter@`, list, "Highway
assignment ramp-meter flag") to the catalogue and re-sweep the assignment range,
which the original pass appears to have skipped.

---

### F8 [NOTE] An unlisted capacity class does not get zero capacity in Cube; it gets 20 times its index

**GISDK** (`HighwayAssignment.rsc` lines 1335-1337):

> A class with capacity 0 -- 7, 62, 63, 99 and every unlisted one -- gets no
> capacity at all

**Cube** (Bentley, `203_control_statements.md` line 3281):

> The capacity array is initialized to 20 times the index number, for all lane
> stratification (CAPACITY [1]=20, CAPACITY [2]=40...).

**What differs**: the deck's six `SPDCAP` statements revise a table that is not
zero-filled. A capacity class the deck does not name keeps `20 * class`
vehicles per lane per hour in Cube, and gets 0 -- hence infinite -- in the
conversion. `HA Capacity Per Lane` zero-fills `per_lane` before overriding.

**What it costs**: **nothing on this data, and that was checked.** Enumerating
`AB_CAPCLASS` / `BA_CAPCLASS` over `Highway.bin`, the only class present that the
`SPDCAP` statements do not name is **61** (197 directions), and all 197 carry
`LANES = 0`, which fails Bentley's own validity test ("valid LI.LANES and
LI.CAPCLASS values (1-9 and 1-99)") and sends Cube to `C = 0` as well. Every
other present class -- 1-9, 12, 16, 22, 24, 26, 51, 56, 62, 63, 99 -- is named.

**Registered?**: no, and it does not need an entry. The comment needs a
correction.

**Suggested fix**: change the comment to say that an unlisted class takes Cube's
default of `20 * class` and that class 61 is the only one present, with zero
lanes, so the zero-fill cannot bite on this network. Re-check on 2020 and 2050,
which the same probe answers in seconds.

---

### F9 [NOTE] A non-adjusted toll segment inherits the previous segment's toll in Cube and gets zero here; inert on this delivery

**Cube** (lines 3985-4085): `avgTollDA`, `avgTollS2`, `avgTollS3` and
`avgTollCV` are assigned only inside `if(adjust==1)`, but the `PRINT CSV=T` at
line 4085 is **outside** that block. Voyager scalars persist across passes of
`loop _segment`, so a segment with `adjust <> 1` is printed with the last
adjusted segment's values -- and the apportionment block applies
`nextToll(2,TOLLID)` to every link with `TOLLID > 0`, with no `adjust` test.

**GISDK** (`HighwayAssignment.rsc` line 993):

```gisdk
        if nz(tolls.Adjust[seg]) <> 1 then continue
```

leaving `out_da[seg]` null, which `HA Array To Vector` writes as 0.

**What differs**: Cube carries a neighbour's toll onto a non-adjusted segment;
the conversion zeroes it.

**What it costs**: **nothing on this delivery.** `ADJUST` is uniform within every
period in `tolls.bin`: 1 on all 79 segments for periods 1, 2, 3, 5, 6 and 7, and
0 on all 79 for periods 4, 8 and 9. Where it is 0 everywhere, Cube's scalars are
never assigned at all and print as 0, `_maxTollChange` stays 0, the loop breaks
at pass 1, and the apportionment never runs -- exactly what the conversion does.
The divergence needs a period with mixed `ADJUST`, which no delivered scenario
has.

**Registered?**: no.

**Suggested fix**: none to the code. Worth one line in D-22 or a new low-priority
entry, so a future toll table with mixed `ADJUST` does not walk into it silently.

---

### F10 [NOTE] `MSAFeedback` and the unstated Cube convergence parameters

Two things that look like divergences and are not.

`o.MSAFeedback({Flow: per + "MSAFlow", Time: per + "MSATime", Iteration:
Args.Iteration})` at line 632 makes the engine keep a running average of flows
and times across feedback iterations in separate network fields. Cube has no such
averaging: its MSA is on the demand matrices in step 47 and nowhere else.
`HA Write Back` reads `AB_Flow_PCE` and `AB_Time`, **not** `AB_MSA_Flow` /
`AB_MSA_Time`, so the averaged values reach nothing. The call is a statistics
channel (`results.data.[MSA PERCENT RMSE]`) and is inert with respect to every
number the model carries forward. Worth stating, because the field names invite
the opposite reading.

Cube's line 3693 sets `gap=0, raad=0, aad=0` and leaves `RMSE` and `PDIFF` at
their defaults, which Bentley warns can stop an assignment early. Checked: the
`RMSE` default is 0.1 (`203_control_statements.md` line 2174) and the `PDIFF`
default pairs 1.00 with `PDIFFVALUE = 0.0`, which "will result in null PDIFF
outputs since no links will satisfy the condition" (line 2156). An RMSE of 0.1
vehicles across 22,000 links is far tighter than the relative gap targets, so the
relative gap binds in Cube as well as in TransCAD. The conversion's
`o.Convergence = fb.RelativeGap` is the correct single criterion.

---

### F11 [NOTE] Two apportionment guards the conversion adds are inert, and that was measured

`HA Apportion Tolls` line 1143 skips a link whose toll segment has no coded
length, where Cube would divide by zero; and lines 1151-1154 write the computed
toll (zero, for a link outside every segment) onto **every** link, where Cube's
`if (TOLLID>0)` leaves the field alone.

Both were checked against `mtp_2035`:

- `tollseg_length.bin`: **0 of 79** segments have `TOLL_LEN <= 0`.
- `Highway.bin`, period h07: **0** link-directions carry `TOLLID = 0` together
  with a nonzero `TOLLDA`, `TOLLS2`, `TOLLS3` or `TOLLCV`.

So neither guard changes a number on this delivery. The first is a genuine
improvement over an unguarded division and cannot alter a result while no segment
has zero length; it belongs in `UPGRADES.md` rather than nowhere, which is where
it currently is.
