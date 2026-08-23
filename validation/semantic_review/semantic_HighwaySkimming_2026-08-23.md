# Semantic review -- HighwaySkimming.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 692-883, plus the 27
`CONVERTMAT` calls at 897-928.
Reviewed 2026-08-23. Register ids already covering this file: D-09, S-14
(RETIRED), S-15, S-18 (and its third finding), U-01, U-03, U-05, I-14, I-27.

## Verdict

**0 ERRORs, 3 WARNINGs, 5 NOTEs.** The arithmetic of step 8 is reproduced
exactly: the three impedances, the three cost fields, the auto operating cost,
the user-fee lookup with Cube's clamping `FAIL` behaviour, the per-class link
exclusion in both directions, the twelve output cores in Cube's own order and
under Cube's own names, and all 27 period-by-class families with their OMX
exports. Step 9's statistics reproduce Cube's accumulators term for term,
including a source defect in the impedance rebuild that the conversion carries
faithfully. I found no wrong formula, no dropped coefficient in the impedance,
no mistranslated membership test, and no silently corrected Cube defect.

The three warnings are all things the conversion does not carry rather than
things it gets wrong. One is a stale copy of a code pattern that the S-14
retirement corrected in `Initialization.rsc` but never here. One is a set of
matrix cells that fall out of step 9's numerators but stay in its denominator.
One is a Cube output-precision keyword, `dec=9*2`, that is not reproduced and
is not registered anywhere; it is the only one of the three that changes a
number DaySim reads.

Every constant in the Cube range resolves except two, `lowest`'s `0.005` floor
and `10000` ceiling, and those two exist as parameters (`Args.IntrazonalFloor`,
`Args.IntrazonalCeiling`) that this file simply does not use. That is F1.

## Block-by-block

### 692-796 `PGM=HIGHWAY` step 8 Highway skims -> `Hwy Skim Period Class`

**What the Cube block computes.** For one period `per` and one VOT class
`votcl`, it reads the period network `vo.<per>.net` and the user-fee lookup
`RAD_UserFee.csv`, then in `PHASE=LINKREAD` builds, per link record:

    CostPerMile   = 0.1810                    (line 724, the master's own token)
    UserFeePerMile= 0.008                     (line 728)
    FeeFactor     = RAD_UserFee(1, li.RAD)    (lines 729-732)
    Link_UserFee  = UserFeePerMile*FeeFactor + (OffPeakAdj if p in {4,8,9}
                                                else PeakAdj)     (735-737)
    lw.AOCost     = li.distance * (CostPerMile + Link_UserFee)     (745)
    lw.cost_da    = lw.AOCost + li.tollda      (746, and s2 / s3 at 747-748)
    lw.imped_da   = li.time_1 + (li.tollda*ivot + lw.AOCost*ivot)  (752)
    lw.imped_s2   = li.time_1 + (li.tolls2*ivot + lw.AOCost*ivot)/HOV2Divisor
    lw.imped_s3   = li.time_1 + (li.tolls3*ivot + lw.AOCost*ivot)/HOV3Divisor

and assigns link groups from `USECLASS`: 0 -> group 1, 2 -> group 2, 3 ->
group 3, 4 -> group 4 (lines 740-743). `USECLASS 1` lands in no group.

`PHASE=ILOOP` then runs three `PATHLOAD` passes: drive alone on `imped_da`
with `EXCLUDEGRP=2,3`, shared ride 2 on `imped_s2` with `EXCLUDEGRP=3`, and
shared ride 3+ on `imped_s3` with no exclusion. Each traces four link values
into four work matrices with `noaccess=0`: the period time, the class's own
cost field, distance, and `AOCost`. The twelve work matrices go to
`MO=1-12` under the names `dati<per>_<v>`, `tollda<per>_<v>`, `dadi<per>_<v>`,
then the s2 triple, the s3 triple, then `daac`, `s2ac`, `s3ac` (line 699-700).
Note the naming: the core Cube calls `tollda` holds `pathtrace(lw.cost_da)`,
which is the toll PLUS the operating cost, and `daac` holds the operating cost
alone.

Finally the intrazonals, lines 780-793: six `lowest(core, 1, 0.005, 10000)*0.5`
calls on cores 1, 3, 4, 6, 7 and 9 -- time and distance for each of the three
classes -- written into `mw[core]` at `j = i`. The three cost cores and the
three operating-cost cores are deliberately left alone, so their diagonal stays
whatever `PATHLOAD` put there.

**What the macro does.** `Hwy Skim Fee Fields` (line 160) builds `AB_FEEPK`,
`AB_FEEOP`, `BA_FEEPK`, `BA_FEEOP` from the converted lookup table, with the
`FAIL` clamp made explicit. `Hwy Skim Cost Fields` (236) builds `_AOCOST` and
the three `_COST*` fields once per period, choosing the peak or off-peak fee
column on `p = 4 or p = 8 or p = 9`. `Hwy Skim Impedance Fields` (407) builds
the three `_IMP*` fields per class and writes `999999` into `IMPDA` where
`USECLASS` is 2 or 3 and into `IMPS2` where it is 3. `Hwy Skim Period Class`
(272) pushes the seven working fields plus the period `Time` into the compiled
network with one `Network.Update`, runs three `Network.Skims`, writes the
twelve cores under Cube's names, zeroes any pair whose minimized impedance came
back at or above 100000 (Cube's `noaccess=0`), and fills the six diagonals.

**Agree.** Term for term. Checks I made, and what settled each:

| what | result |
|---|---|
| Impedance parenthesisation | `time + (money)/divisor`, money only. `HighwaySkimming.rsc:430-432` matches 752-754 |
| `ivot` direction | `ivot = 60.0 / vot[v]`, minutes per dollar, matching `tolls.ivot1 = 60/7.25` at master line 62. `Args.VOTBreak1/2/3` = 7.25 / 16.85 / 38.80 |
| Cost-core pairing | DA->`COSTDA`, S2->`COSTS2`, S3->`COSTS3`; core indices `{1,2,3,10}`, `{4,5,6,11}`, `{7,8,9,12}`. Matches `mw[]` numbering at 762-777 |
| Off-peak fee periods | `p = 4 or 8 or 9` = md5, ev2, n11, matching line 734 |
| Class exclusion, BOTH directions | Both `AB_<per>_USECLASS` and `BA_<per>_USECLASS` are tested (line 426). Measured on `mtp_2035`: h07 carries 442 AB and 3 BA links at `USECLASS 2`; md5 carries 594 AB and 3 BA at `USECLASS 4` |
| `USECLASS` is period-specific, and must be | Master line 209-215 rewrites `USECLASS` to 4 on off-peak periods. The step-8 comment "this logic has been removed" refers only to step 8; step 1 still does it. The converted `AB_<per>_USECLASS` is therefore right, and a single `AB_USECLASS` would have been wrong |
| Exclusion is exact, not approximate | 999999 on any excluded direction, and any path touching one lands at or above 100000 and is zeroed. Legitimate path impedances top out at 210 minutes (measured off `skim.auto.h07.1.omx`), so the threshold cannot misfire |
| The exclusion actually binds | `datih07_1` and `s3tih07_1` differ on 3,611,543 of 5,359,225 cells; `dati` and `s2ti` on 3,069,154 |
| `USECLASS 1` never excluded | 1,918 AB and 1,919 BA link-directions carry it. In no `ADDTOGROUP`, so in no `EXCLUDEGRP`. Reproduced -- see N4 |
| `USECLASS 4` never excluded | Group 4 appears in no `EXCLUDEGRP` in step 8. Reproduced |
| The RAD clamp | Verified against Bentley's `LOOKUP` `FAIL` text: below the lowest row returns the lowest row's result, above the highest returns the highest's, inside a gap returns `FAIL[3]` = 0. All three cases are implemented (lines 205-207, plus `nz()` on the missing case giving 0) |
| Fee values on the built network | `AB_FEEPK` is 0.020 on 19,900 links and 0.012 on 2,247; `AB_FEEOP` 0.012 / 0.004. Exactly `0.008*{2,1} +/- 0.004`. `BA_*` populated on the 17,735 two-way links and null on the 4,412 one-way ones |
| `noaccess=0` exposure | Zero. No off-diagonal zero in any core of `skim.auto.h07.1.omx`, `md5.2`, `n11.3` or `h17.1`. No pair is unreachable for any class |
| All 27 families, right names | `skim.auto.h07.1.omx` holds exactly 12 float64 datasets named `datih07_1 ... s3ach07_1`. `Args.HwySkim*` / `*Old` / `HwySkimOMX*` are 27 each, 81 declarations, all present in `sacsim23.parameters` |
| Membership tests | `INCLUSIVE_RANGES.md` lists none in 692-883, and my own sweep of the block agrees. The block's only list/range constructs are the keyword forms `MO=1-12`, `EXCLUDEGRP=2,3` and `ProcessList=1-3`, all handled |
| `Distance` on the network | `AB_DISTANCE` / `BA_DISTANCE`, Cube's coded `li.distance`, not the geometric length and not `SKIMDIST` (`Initialization.rsc:843`) |
| 9999-minute dead links | 3,601 links carry `AB_h07_TIME = 9999` (Cube's step-1 mark for capclass 0/7/99/61 or speed 0). None reaches a shortest path: max skimmed time is 210.24 minutes |
| The two GISDK traps | No `if v = null` on anything that can be a vector; every `= null` test in the file is on a `GetFileInfo` result or a scalar. One `AddFields` per table (line 190), preceded by `DropFields` |
| `obj.Run()` | Present on all three runnable objects: `u.Run()` 290, `sk.Run()` 339, `iz.Run()` 380 |

Differences: F1 (the intrazonal call) and F3 (the `dec=9*2` output precision).

### 808-883 `PGM=MATRIX` step 9 report iteration progress statistics -> `Hwy Skim Deltas`

**What the Cube block computes.** Guarded by `iter.i > 1` at line 795. It reads
the period's vehicle trip table as `mati[1]`, the PREVIOUS iteration's skim as
`mati[5]` and the new one as `mati[9]`. Five accumulators are zeroed on `i = 1`
(818-826) and carried across every cell of every row.

Per cell: commercial vehicle trips are counted as drive-alone toll payers
(`mw[4] = mi.1.c2<v> + mi.1.c3<v>`, line 831); `mw[1..3]` are the DA, S2 and S3
trips; `TotTrips` accumulates all three. It then REBUILDS the impedance from
the reported cores for the old skim (854-856) and the new one (857-859),
differences them (860-862), and accumulates a trip-weighted sum of squares, a
trip-weighted sum of absolute values, a running maximum absolute, and a
trip-weighted sum of the new impedance (866-869). At `i = _zones` and with
`TotTrips > 0`, it prints one line to `skimdeltas.txt`: iteration, period, VOT
class, `TotTrips`, `ATL = VxT/TotTrips`, `AvgAbs = AbsDiff/TotTrips`,
`RMS = sqrt(SSq/TotTrips)`, `MaxAbs`.

**What the macro does.** `Hwy Skim Deltas` (496) returns early on iteration 1,
returns early and logs if either input file is missing, then builds a
fifteen-core work matrix and does the same arithmetic vectorized: `TripDA/S2/S3`
from the veh matrix, `ImpDA/S2/S3` from the new skim, `DelDA/S2/S3` as new minus
old, then `AbsDA/S2/S3`, `WAbs`, `WSq` and `VxT`. Totals come off row-sum
marginals and the maximum off row-maximum marginals. `Hwy Skim Keep Previous`
(467) reproduces the `*copy ... *.old.mat` at Cube lines 677-679, under the same
`iter.i > 1` guard and in the same position, before the rebuild.

**Agree on the arithmetic, including a source defect.** The impedance rebuild
at Cube 854-859 is NOT the impedance step 8 minimized. `mi.5.2` is core 2, which
Cube named `tollda` but which holds `pathtrace(lw.cost_da) = AOCost + toll`;
`mi.5.10` is `daac`, the operating cost alone. So the rebuilt impedance is
`time + toll*ivot + 2*AOCost*ivot`. The operating cost is counted twice.
`HighwaySkimming.rsc:552-557` reproduces that exactly, multiplying the `tollda`
core and adding `daac` separately. That is the project working as designed, and
it is not a finding -- but it is undocumented and the file's own comment
describes it as the opposite. See N2.

Verified alongside: the veh core names `da<v>`, `s2<v>`, `s3<v>`, `c2<v>`,
`c3<v>` match `HighwayAssignment.rsc:246`; the divisors are applied to the money
term only, as in Cube; `tollivot` and `ivot` are the same value in both, since
Cube's no-toll branch at 846-848 is commented out; `VxT` uses the NEW impedance
in both; `MaxAbs` is unweighted in both; the print is guarded on `TotTrips > 0`
in both. `skimdeltas.txt` on `mtp_2035` holds the expected 27 rows for iteration
3.

Differences: F2 (the intrazonal cells fall out of the numerators) and F3's
second effect (Cube differences two quantized skims, the conversion two exact
ones).

### 897-928 the 27 `CONVERTMAT` calls -> `Hwy Skim Export OMX`

Cube converts each of the 27 `.mat` files to `.omx` with `FORMAT=OMX
COMPRESSION=7`, outside the period loop and inside the iteration loop. The
macro loops the same 9 x 3, zeroes nulls first (S-18's third finding), and
copies with `CopyMatrix({{"OMX","True"},{"Type","Double"}})`. Position in the
run, file names and dataset names all agree; see N3 on `COMPRESSION`.

## Findings

### F1 [WARNING] The intrazonal fill still carries the pre-retirement S-14 code, so `lowest`'s floor and ceiling are dropped and `Neighbors` is misspelled

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 780-785):

```
              iz1=lowest(1,1,0.005,10000)*0.5
              iz3=lowest(3,1,0.005,10000)*0.5
              iz4=lowest(4,1,0.005,10000)*0.5
              iz6=lowest(6,1,0.005,10000)*0.5
			  iz7=lowest(7,1,0.005,10000)*0.5
              iz9=lowest(9,1,0.005,10000)*0.5
```

**GISDK** (`HighwaySkimming.rsc` lines 368-384):

```gisdk
    // Cube lines 780-793: intrazonals on the TIME and DISTANCE cores only,
    // as the nearest neighbour halved. The cost and operating-cost cores
    // (2, 5, 8, 10, 11, 12) are deliberately left at zero on the diagonal,
    // which is what Cube does. S-14 applies here too: `lowest`'s 0.005 floor
    // has no equivalent option.
    for i in {1, 3, 4, 6, 7, 9} do
        iz = CreateObject("Distribution.Intrazonal")
        iz.SetMatrix({MatrixFile: out_file, Matrix: cores[i]})
        iz.OperationType = "Replace"
        iz.TreatMissingAsZero = false
        iz.Neighbours = 1
        iz.Factor = 0.5
        ok = iz.Run()
```

against the corrected form that already exists in the same repository
(`Initialization.rsc` lines 1004-1011):

```gisdk
    iz = CreateObject("Distribution.Intrazonal")
    iz.SetMatrix({MatrixFile: Args.DistanceSkim, Matrix: "SkimDist"})
    iz.OperationType = "Replace"
    iz.TreatMissingAsZero = false
    iz.Neighbors = 1
    iz.Factor = 0.5
    iz.MinimumValue = Args.IntrazonalFloor
    iz.MaximumValue = Args.IntrazonalCeiling
```

**What differs**: three things, and the third is the reason to report the first
two.

1. `iz.Neighbours` is the British spelling. The property is `Neighbors`
   (`gisdk/references/data/classes.tier1.md`, `Distribution.Intrazonal`
   Properties). An unknown property assignment on a GISDK class object is a
   silent no-op, so the neighbour count is whatever the class defaults to.
2. `MinimumValue` and `MaximumValue` are not set, so Cube's `0.005` floor and
   `10000` ceiling are dropped. Both options exist on this class and both are
   already parameterised: `Args.IntrazonalFloor` = 0.005 and
   `Args.IntrazonalCeiling` = 10000.0 in `sacsim23.parameters` lines 72-73.
3. The comment cites S-14 as if it were live. **S-14 is RETIRED** (2026-08-19,
   `DEFECT_REGISTER.md:2510`) and its retraction says in terms: "This entry
   claimed that `Distribution.Intrazonal` has **no minimum-value option** ...
   Neither holds." It also names the British-spelling bug and says both were
   corrected. They were corrected in `Initialization.rsc` and
   `BikeAndDailyVolume.rsc`. `HighwaySkimming.rsc` runs the same call 162 times
   per feedback iteration and was not touched.

**What it costs**: **zero on `mtp_2035`, measured.** Read off the exported OMX
for h07 class 1, md5 class 2, n11 class 3 and h17 class 1, on all six filled
cores:

| | time cores | distance cores |
|---|---|---|
| smallest off-diagonal value above zero | 0.51335 min | 0.17112 mi |
| Cube's floor | 0.005 | 0.005 |
| off-diagonal zeros (candidates the floor would exclude) | 0 | 0 |
| largest value anywhere (against the 10000 ceiling) | 210.24 min | 165.47 mi |
| resulting diagonal, min | 0.25667 | 0.085558 |

The smallest candidate is a hundred times the floor and the largest is fifty
times under the ceiling, so neither argument binds, and the diagonal is exactly
half the nearest neighbour, which is what Cube returns. The distance figure
(0.085558) is the same value S-14 measured on the distance skim, so it is the
same zone pair setting the floor in both.

The residual cost is a dependency, not a number: the neighbour count rests on
an undocumented class default that S-14 measured as 1 on this build and
explicitly warns is "not a contract". The 2020 and 2050 networks are unmeasured
for the floor, exactly as S-14 says.

**Registered?** The mechanism is, under S-14, but as RETIRED and corrected. The
register therefore asserts something about this file that is not true of it.
Per the brief, a register entry whose description does not match the code is
itself a finding.

**Suggested fix**: copy the corrected call from `Initialization.rsc:1004-1011`
-- `Neighbors`, plus `MinimumValue = Args.IntrazonalFloor` and
`MaximumValue = Args.IntrazonalCeiling` -- and delete the S-14 sentence from the
comment. No number on `mtp_2035` moves.

### F2 [WARNING] Step 9 drops every intrazonal cell from its three numerators and keeps intrazonal trips in the denominator

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 834-871): the accumulation
is a bare `jloop`, so it runs over every `j` including `j = i`.

```
        jloop
        mw[1]=mi.1.da@votcl@ + mw[4]
        ...
        TotTrips = TotTrips + mw[1]+mw[2]+mw[3]
        ...
		SSq = SSq + mw[7]*mw[7]*mw[1] + mw[8]*mw[8]*mw[2] + mw[9]*mw[9]*mw[3]
		AbsDiff = AbsDiff + abs(mw[7])*mw[1] + abs(mw[8])*mw[2] + abs(mw[9])*mw[3]
		MaxAbs = max(MaxAbs, abs(mw[7]), abs(mw[8]), abs(mw[9]))
		VxT = VxT + mw[1]*mw[14] + mw[2]*mw[15] + mw[3]*mw[16]
		endjloop
```

Cube's matrices are zero-initialised and `PATHLOAD` writes `noaccess=0`, so the
intrazonal cell of `mi.9.2` and `mi.9.10` is 0, not missing. `mw[14]` on the
diagonal is therefore the intrazonal time, and the diagonal contributes to
`VxT`, `AbsDiff`, `SSq` and `TotTrips` alike.

**GISDK** (`HighwaySkimming.rsc` lines 539-581):

```gisdk
    st.TripDA := trips.("da" + vc) + trips.("c2" + vc) + trips.("c3" + vc)
    ...
    st.ImpDA := newer.("dati" + tag) +
                (newer.("tollda" + tag) * ivot + newer.("daac" + tag) * ivot)
    ...
    st.VxT := st.ImpDA * st.TripDA + st.ImpS2 * st.TripS2 +
              st.ImpS3 * st.TripS3

    tot_trips = RunMacro("Hwy Core Total", st, "TripDA") +
                RunMacro("Hwy Core Total", st, "TripS2") +
                RunMacro("Hwy Core Total", st, "TripS3")
```

**What differs**: `newer` is the skim as `Hwy Skim Period Class` just wrote it,
and its cost and operating-cost cores carry **null** on the diagonal, because
the intrazonal loop at line 373 covers only cores 1, 3, 4, 6, 7 and 9. That is
not inference; it is measured, and it is the whole reason `Model Zero Nulls`
exists. S-18's third finding (`DEFECT_REGISTER.md:2941`) records it as
"`skim.auto.h07.1.omx`, 6 of 12 cores, 600 cells each: the DIAGONAL of the three
cost and three toll cores. The intrazonal fill runs on time and distance and
does not reach them."

Null propagates through the `:=` chain, so `ImpDA`, `DelDA`, `AbsDA`, `WAbs`,
`WSq` and `VxT` are all null on the diagonal, and the row-sum marginals skip
them. `TripDA/S2/S3` come from the veh matrix and are not null, so `tot_trips`
keeps the intrazonal trips. `older` is unaffected, because it is a copy of a
file that `Hwy Skim Export OMX` already zeroed at the end of the previous
iteration -- so the asymmetry is between the two inputs as well.

Net: Cube divides (off-diagonal + diagonal) by (off-diagonal + diagonal); the
conversion divides (off-diagonal) by (off-diagonal + diagonal).

**What it costs**: `ATL`, `AvgAbs` and `RMS` in `skimdeltas.txt` are all biased
LOW, by approximately the intrazonal share of vehicle trips for `ATL`, and by
close to that share for `AvgAbs` and `RMS` since intrazonal impedance changes
are small. `MaxAbs` is unaffected in practice. I cannot put a number on the bias
without reading `veh.<per>.mtx`, which needs TransCAD. Nothing in the model
reads `skimdeltas.txt` -- feedback convergence is driven by the assignment gap,
not by this file -- so no model result moves. The report is a delivered output
and its numbers are not the ones Cube would print.

**Registered?** No. S-18's third finding records the nulls and their effect on
the OMX export; it does not note that step 9 reads the same matrix upstream of
the zeroing.

**Suggested fix**: call `RunMacro("Model Zero Nulls", out)` at the end of
`Hwy Skim Period Class`, immediately after the intrazonal loop and before
`out = null` (line 386). That restores Cube's own zeros at the point Cube has
them, makes `Hwy Skim Deltas` see what Cube sees, and leaves
`Hwy Skim Export OMX` doing no work it was not already doing.

### F3 [WARNING] Cube stores every auto skim core at two decimal places; the conversion writes full doubles, and it is registered nowhere

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 698-700):

```
          MATO="skim.auto.@per@.@votcl@.mat", MO=1-12,dec=9*2,    ; output skim matrices
              name=dati@per@_@votcl@,  tollda@per@_@votcl@, dadi@per@_@votcl@, s2ti@per@_@votcl@, tolls2@per@_@votcl@, s2di@per@_@votcl@,
                  s3ti@per@_@votcl@,  tolls3@per@_@votcl@, s3di@per@_@votcl@, daac@per@_@votcl@, s2ac@per@_@votcl@, s3ac@per@_@votcl@
```

**GISDK** (`HighwaySkimming.rsc` lines 313-315):

```gisdk
        // Double, because DaySim's OMX reader reads every dataset into a
        // double buffer. See the header block.
        NewMatrixInfo: {FileName: out_file, MatrixLabel: "auto skim " + tag,
                        DataType: "Double", Compressed: 1, ColumnMajor: 0}})
```

**What differs**: `dec=9*2` is nine repetitions of the value 2, applied to
`MO` 1-9. Bentley, `cube_voyager/highway_program/203_control_statements.md`,
`MATO - DEC`: "A number value (0-9) indicates the output matrix cells are to be
integerized with that many decimal places preserved", and "If no DEC value is
defined for a matrix, the default value will be integer with 2 implied decimal
places." So cores 1-9 are quantized to 0.01 by the keyword and cores 10-12 by
the default: **all twelve, quantized to 0.01.** This is deliberate, not
incidental -- the same deck writes the distance skim with `dec=4` at line 466.

The conversion writes float64 throughout. Nothing rounds.

**What it costs**: two separate effects, of very different size.

At the DaySim seam it is negligible: the OMX DaySim reads is quantized to 0.01
minutes, 0.01 miles and one cent under Cube, exact under the conversion. The
error bound is 0.005 of a unit on a mean auto time near 15 minutes.

**In step 9 it is not negligible, and it is concentrated in VOT class 1.** Cube
rebuilds the impedance from the reported cores and multiplies two of the three
by `ivot`, which for class 1 is `60/7.25 = 8.276` minutes per dollar. Three
quantized inputs, differenced across two skims:

| | class 1 (`ivot` 8.276) | class 3 (`ivot` 1.546) |
|---|---|---|
| sd of the quantization error in one rebuilt impedance | 0.0340 min | 0.0069 min |
| sd in the new-minus-old difference | 0.0481 min | 0.0098 min |
| resulting mean absolute error | **0.0384 min** | 0.0078 min |
| the conversion's reported `AvgAbs`, n11 | 0.0389 | 0.0595 |

So for the well-converged periods in class 1, Cube's `AvgAbs` is roughly as
large as the quantity it is reporting, purely from its own output precision --
about 0.06 where the conversion reports 0.0389 -- and its `RMS` would read about
0.113 where the conversion reports 0.1022. The two reports are not comparable at
the low end, and the conversion's numbers are the more honest of the two. That
is precisely the kind of difference the project exists to register rather than
absorb.

(Whether Cube's integerization rounds or truncates is not stated in the help. If
it truncates, add a systematic -0.005 to every core on top of the spread above.)

**Registered?** No. Grepping both registers for `dec=`, `decimal`, `integeriz`
returns only S-24's `ROWFIX` bucket rounding, which is a different mechanism in
a different step.

**Suggested fix**: register it as a substitution rather than change the code.
Rounding the exported cores to 0.01 would reproduce Cube exactly but would
deliberately degrade a value DaySim reads, and the conversion's own step-9
numbers are the better measurement. State in the entry that `skimdeltas.txt`
cannot be compared row for row against a Cube run at the low end, and why.

### F4 [NOTE] D-09's affected-link count is the AB direction only

**Register** (`DEFECT_REGISTER.md:413`, D-09):

```
| links with `RAD = 0`, below the lowest key | **219**, in every scenario |
| what those links get | RAD 1's row: fee factor **2.0**, peak +0.004, off peak -0.004 |
```

**Measured** on `scenarios/mtp_2035/output/networks/Highway.bin`, 22,147 records
of which 17,735 are two-way:

| | |
|---|---|
| `AB_RAD = 0` | 219 |
| `BA_RAD = 0`, on two-way links | **176** |
| two-way links where `AB_RAD <> BA_RAD` | 23 |
| either direction landing in a key gap | 0 |
| either direction above the highest key | 0 |

A Cube highway network link record is one DIRECTION, so the reverse of a
two-way link is its own record with its own `RAD` and clamps on its own. The
affected set is **395 link-directions**, not 219.

**What it costs**: nothing in the code. `Hwy Skim Fee Fields` tests `AB_RAD` and
`BA_RAD` separately (line 196-207) and the built network shows both handled --
`BA_FEEPK` is 0.020 on 15,825 directions, 0.012 on 1,910, and null on the 4,412
one-way links. The 23 links with differing AB and BA `RAD` would have been priced
wrongly by an AB-only implementation, and are not.

**Registered?** Yes, D-09, with a partial number.

**Suggested fix**: change the register's row to read 219 AB plus 176 BA
directions, note the 23 links whose two directions differ, and note that the
converted code handles both. One table edit.

Two smaller wording points in the same file, both harmless in themselves: the
`.rsc` comment at line 192-195 says "where `BA RAD` is null the AB value stands
in", which is not what the code does -- `nz([BA_RAD])` gives 0 and 0 clamps to
the lowest row. On this network `BA_RAD` is never null on a two-way link, so
nothing depends on it. And D-09's "Where" cites master lines 696-738; the fee
statements are at 728-737.

### F5 [NOTE] Step 9's impedance rebuild double-counts the auto operating cost, and the file's comment says the opposite

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 854-859, against 752-754):

```
			mw[11] = mi.5.1 + (mi.5.2*tollivot + mi.5.10*@ivot@)
			mw[12] = mi.5.4 + (mi.5.5*tollivot + mi.5.11*@ivot@) / HOV2Divisor
			mw[13] = mi.5.7 + (mi.5.8*tollivot + mi.5.12*@ivot@) / HOV3Divisor
```

`mi.5.2` is core 2 of the skim, which Cube named `tollda<per>_<v>` but filled
with `pathtrace(lw.cost_da)` at line 763, and `lw.cost_da = lw.AOCost +
li.tollda` (746). `mi.5.10` is `daac`, which is `pathtrace(lw.AOCost)` (765). So
the rebuilt impedance is

    time + toll*ivot + 2*AOCost*ivot

where step 8 minimized `time + toll*ivot + AOCost*ivot`. The operating cost
enters twice.

**GISDK** (`HighwaySkimming.rsc` lines 543-557):

```gisdk
    // The impedance each skim implies, new minus old. Cube rebuilds it from
    // the reported cores rather than saving it, so the same arithmetic that
    // produced the skim's minimand is repeated here.
    ...
    st.ImpDA := newer.("dati" + tag) +
                (newer.("tollda" + tag) * ivot + newer.("daac" + tag) * ivot)
```

**What differs**: nothing. The code is correct and faithful -- it multiplies the
`tollda` core, which is the cost core, and adds `daac` on top, exactly as Cube
does. **The comment is wrong.** It is not the same arithmetic that produced the
minimand, and a maintainer who trusts that sentence would read the double count
as a conversion bug and "fix" it. The brief's rule is that a silently corrected
Cube defect is worse than the defect; a comment that invites the correction is
the next thing along.

The header at lines 450-452 compounds it by repeating the source's own mistaken
note: "Cube's own comment at line 863 notes that the toll cores are zero on this
deck." Cube line 863 reads `;sgao: mi.5.2, mi.5.5, mi.5.8=0`, and those cores
are NOT zero -- measured on `skim.auto.h07.1.omx`, `tolldah07_1` is nonzero
everywhere off the diagonal and reaches 32.58 dollars, identical cell for cell
to `daach07_1`. The author of that comment meant the toll component; the cores
named after it are the toll plus the operating cost.

**What it costs**: no number. The behaviour is reproduced.

**Registered?** No.

**Suggested fix**: give it a `D-` id -- the impedance step 9 measures is not the
impedance step 8 minimized, and `ATL` in `skimdeltas.txt` is therefore not a
generalized cost anyone would recognise -- and rewrite the two comments to say
what the code does. This is the same class of thing as I-17 and I-21: a source
quantity that is computed one way and read another.

### F6 [NOTE] `COMPRESSION=7` is not carried to the OMX export

**Cube** (lines 897-928, 27 times):

```
    CONVERTMAT FROM="skim.auto.h07.1.mat" TO="skim.auto.h07.1.omx" FORMAT=OMX COMPRESSION=7
```

**GISDK** (`HighwaySkimming.rsc` lines 646-649):

```gisdk
            newm = CopyMatrix(mc, {{"File Name", omx_file},
                                   {"Label", "auto skim " + per + "_" + String(v)},
                                   {"OMX", "True"},
                                   {"Type", "Double"}})
```

**What differs**: the HDF5 gzip level. `Compressed: 1` is set on the `.mtx` at
line 315 but nothing sets a level on the OMX copy.

**What it costs**: no number. Disk only, and the exported files are 271 MB each
against 271 MB for the `.mtx`, so the export is evidently not compressing much
either way. 27 files per iteration.

**Registered?** No.

**Suggested fix**: none needed. Worth one line in `UPGRADES.md` so the next
person to compare file sizes against a Cube run does not go looking.

### F7 [NOTE] `USECLASS 1` is in no link group and is therefore excluded from nothing, on 3,837 link-directions

**Cube** (lines 740-743): `USECLASS` 0, 2, 3 and 4 are assigned to groups 1-4.
`USECLASS 1` is assigned to none, so no `EXCLUDEGRP` can remove it. Drive alone
uses those links as freely as shared ride 3+ does.

**GISDK** (`HighwaySkimming.rsc` lines 434-436): `uc = 2 or uc = 3` for `IMPDA`,
`uc = 3` for `IMPS2`, nothing for `IMPS3`. `USECLASS 1` is never excluded.
Faithful, and the header comment at 400-402 says so explicitly.

**Measured** on `mtp_2035`: 1,918 AB and 1,919 BA link-directions carry
`USECLASS = 1`, in every one of the nine periods. `USECLASS = 3` never occurs at
all, so `EXCLUDEGRP=3` on the shared-ride-2 path is inert on this network and
the shared-ride-2 and shared-ride-3 skims differ only through `tolls2` against
`tolls3`.

**Registered?** Partly. D-19 records the same structural point for the
ASSIGNMENT (step 49) and says "Group 1 is decorative for the same reason". It
does not mention step 8, and it does not give the `USECLASS 1` count.

**Suggested fix**: add a sentence to D-19 saying the skim's group table at lines
740-743 has the same shape and the same consequence, and record that
`USECLASS = 3` is absent from all three delivered networks so the shared-ride-2
exclusion never binds. No code change.

### F8 [NOTE] Three keyword ranges in this block are absent from the inclusive-range catalogue

`INCLUSIVE_RANGES.md` lists no entry between lines 692 and 883, and my own sweep
of the block agrees: there is no `IF (x = a-b)` or `IF (x = a,b,c)` in it. The
period test at line 734 is written out as `((@p@=4) | (@p@=8) | (@p@=9))` and
the group tests at 740-743 use `==`.

The block does contain three list-or-range constructs in KEYWORD position --
`MO=1-12` (698), `EXCLUDEGRP=2,3` and `EXCLUDEGRP=3` (761, 767), and
`ProcessList=1-3` (708) -- and the catalogue's "Ranges in keywords, not
conditionals" table does not carry them. All three are handled correctly in the
conversion (twelve cores, the right two exclusion sets, and the cluster list
being parallelism with no modelling content). No code change; the note is so
that the catalogue's silence on this line range reads as swept rather than
skipped.
