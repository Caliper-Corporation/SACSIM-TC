# Semantic review -- Utilities.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` -- no block of its own. The
helpers stand in for constructs at lines 626-648 (the feedback loop's
per-iteration parameters), 1094-1174 and 4704-4779 (the two
`PGM=PUBLIC TRANSPORT` blocks), 693-706 (the auto skim's core names), 3382-3396
and 4419-4426 (the two `zdati` readers of `todfactors.txt`), and Cube's `ZDATI`
zonal-data semantics generally.

Reviewed 2026-08-23. Register ids already covering this file: U-13, S-08, S-09,
S-11, I-10, and by reference S-06, S-07, S-13, S-18, S-32, U-06, U-15, I-03.

## Verdict

**0 ERRORs, 2 WARNINGs, 7 NOTEs.** Every helper in this file reproduces the
Cube construct it stands in for. The two arithmetic helpers that carry real
numbers -- `Feedback Iteration Params` and `Model Read TOD Factors` -- were
checked term by term against the Cube text and both are exact, including the
counter-intuitive `iter.ssi` behaviour the header calls out. The pathfinder
macro's twenty-odd options were traced one at a time to a Cube keyword, a PT
factor file, or an explicitly-read platform default, and every one of them
lands. `Model Auto Time Core`'s prefix match was checked against the core list
`HighwaySkimming.rsc` writes and cannot hit more than one core in any of the 27
auto skim families. No `= null` accumulator trap exists in this file; the two
places that look like the shape accumulate plain arrays, which is the safe
case.

Both WARNINGs are documentation defects rather than code defects, and both are
in files this project treats as canonical: `UPGRADES.md`'s U-13 still asserts
the exact claim the code retracted when it merged `* Time Core`, and
`ARGS_REGISTRY.md` names three `Args` for this file where it now reads six.
Neither can move a number, but the brief's own rule elevates a wrong register
entry, and U-13's wrong sentence is the one the file's header identifies as the
reason a live bug survived a previous file-by-file review.

## Block-by-block

### Naming only -- `Model Period Suffix`

There is no Cube construct here. Cube spells a period `h07` / `md5` / `am4` and
the Args registry spells the same period `H07` / `Md5` / `Am4`, so the macro
uppercases the first character and keeps the rest: `Upper(Left(per, 1)) +
Right(per, 2)`.

Correct for every period code in the model, because all fourteen are exactly
three characters: `h07 h08 h09 md5 h15 h16 h17 ev2 n11` and `am4 md6 pm3 ev2
ni9`. `Right(per, 2)` returns characters 2 and 3, so nothing is dropped. The
generated keys were checked against the declared ones -- `TranSkimAm4OnlyLoc`,
`TransitNetPm3`, `TransitXferWaitNi9`, `HwySkimMd5V1` -- and every combination
the callers build exists in `sacsim23.parameters`. Agree.

### Cube `log var=_zones`, and every token `RUN PGM=NETWORK` (U-06) -- `Model Zone IDs`

Cube carries the zone count as `@network._zones@` and loops `1, zones` over it;
U-06 records that the token network runs whose only purpose was to fetch it
convert to nothing, because the centroid set is readable off the working
network directly.

The macro opens the node layer of `Args.Links`, selects
`[Zone Centroid] = 'Y'`, sorts ascending and returns a Vector. `SelectByQuery`
makes the set active (confirmed in `classes.tier1.md`), so `nodes.ID` returns
only the selected rows, and `ChangeSet()` with no argument clears it
afterwards. `SortVector` takes only `Omit Missing` and `Unique` and ascends by
default, so the dropped `{Order: "Ascending"}` the header describes was
genuinely inert.

Read off the staged 2035 node table with `ffb.py`: **2,315 centroids, ids 1 to
2,315, contiguous, 30 of them at or below `ExternalZoneMax`.** So the returned
set is exactly Cube's `_zones`, the external/internal split at 30 holds, and
positional indexing and id indexing coincide on this data. Agree.

### Cube `ZDATI` -- `Model Frame By Zone`

Cube reads a zonal table into an array dimensioned by zone. Bentley's
`ZDATIDEFAULT` (mirrored at
`cube_voyager/highway_program/203_control_statements.md:638`, and identically
in the MATRIX program at `222_control_statements.md:1479`) states the
mechanism: "Value with which to initialize the array for the named variable.
Then, if there are no records for a zone, or the field is blank on a record,
this value will be used." The deck codes no `DEFAULT=` on any `zdati`, so every
zone with no record reads the initialization value.

The macro builds a zone-id-to-record-index slot array, then one full-length
zero-filled vector per requested column, filling only the zones that have a
record and leaving the rest at 0. `nz(src[i])` turns a blank field into 0,
which is the second half of the same Bentley sentence.

Three details check out:

- `dim slot[max_zone]` is NULL-filled in GISDK, and the read tests
  `if i <> null`, so the Cube-array-versus-GISDK-dim difference the brief warns
  about is handled rather than tripped over.
- `Vector(n_zone, "Double", {{"Constant", 0}})` uses the positional option
  form, which is the spelling U-13 standardised on.
- `out = out + {v}` accumulates a plain ARRAY from `out = null`. This is the
  safe case of the pattern the brief flags, not the vector-replacement bug:
  there is no `if out = null then` test anywhere in the file, and the result is
  proved by the callers, which index `framed[1]` and `framed[2]` off a
  two-column call.

The behaviour that makes a 30-record gateway table usable as a filter over
2,315 zones is exactly reproduced. Agree; see F3 and F4 for two things about it
worth recording.

### Cube auto skim core naming, lines 693-706 -- `Model Auto Time Core`

Cube's step 8 writes `MO=1-12` with
`name=dati@per@_@votcl@, tollda@per@_@votcl@, dadi@per@_@votcl@, s2ti..., tolls2..., s2di..., s3ti..., tolls3..., s3di..., daac..., s2ac..., s3ac...`,
and every downstream reader of a drive-alone time addresses it as `mi.1.1`
(lines 1530, 1548, 1659-1661, 1747-1748) -- core 1, which is `dati`.

`HighwaySkimming.rsc:296-299` writes the same twelve names in the same order.
**Exactly one of the twelve begins with `dati`**, and the same list is used for
all 27 families (nine periods x three VOT classes), so the prefix match cannot
hit more than one core anywhere in the model. The three live call sites
(`ExternalModel.rsc:307` and `:663`, `AuxiliaryDemand.rsc:274`) all open an
auto skim -- `HwySkimH08V1` or `HwySkimMd5V1` -- against Cube's own
`MATI[1]="skim.auto.h08.1.mat"` (line 1476) and `mati[1]="skim.auto.md5.1.mat"`
(line 1583). Agree.

The header's account of the bug this replaced is confirmed: no skim in this
model carries a core called `Time`, `CongTime` or `TravelTime`, so the two
per-file copies could only ever have thrown. `AirportModel.rsc`'s `AM Auto
Core` is NOT a fourth copy of this helper -- it takes an arbitrary core prefix
and rebuilds the exact name, which is a different function.

### Matrix construction -- `Model New Matrix`, `Model Zero Nulls`

`Model New Matrix` builds over `V2A(zone_ids)` on both dimensions, row major,
Double, and zeroes every core before returning the object live. Cube's
matrices are zero-initialised, so a core that is written only where a condition
holds carries 0 elsewhere in both engines. All five `RowIDs:` call sites in
`src\` and `dataprep\` wrap in `V2A`, so the failure mode the header describes
is closed.

`Model Zero Nulls` writes `m.(c) := if m.(c) >= 0 then m.(c) else 0` over every
core. The `>= 0` form catches a TransCAD null (which fails every comparison)
and the `-DBL_MAX` an OMX export writes for one, in a single expression that
never compares a matrix currency to null. It also flattens any genuine negative
-- which costs nothing here, because no core in any of the three skim families
it is called on is a signed quantity: the auto cores are time, toll, distance
and operating cost; the transit cores are `ivtt railt commt walk iwait xwait
fare brds rabrds cobrds compti`; the bike core is distance. Zero is Cube's own
answer for an unreachable pair (`NOACCESS=0`), so this restores the source's
fill value rather than choosing one. S-13 and S-18 both cover what it costs.
Agree.

### Cube lines 626-648 -- the feedback loop's per-iteration parameters -> `Feedback Iteration Params`

Cube, verbatim:

```
    loop iteration=1,3
        iter.i = iteration
        ;Default iteration parameters
        iter.s=1
        iter.m=1
        iter.ssi=2  ;Feedback step size = 0.5 normally
        iter.pnrss=1
        iter.relgap = 0.0002
        ;Iteration-specific parameters
        if (iter.i=1)
            iter.ssi = 1    ;always 1 for first iteration
            iter.relgap = 0.0006
        *if exist working\park_and_ride_shadow_prices.txt del ...
        elseif(iter.i = 2)
            iter.pnrss=2/(iter.i+1)
            iter.relgap = 0.0003
        elseif(iter.i = 3)
            iter.pnrss=2/(iter.i+1)
            iter.relgap = 0.0002
        else
            iter.pnrss=2/(iter.i+1)
            iter.relgap = 0.0002
        endif
```

Reading the fall-through one variable at a time:

| variable | i=1 | i=2 | i=3 | i>3 |
|---|---|---|---|---|
| `iter.s` | 1 | 1 | 1 | 1 |
| `iter.m` | 1 | 1 | 1 | 1 |
| `iter.ssi` | **1** | **2** | **2** | **2** |
| `iter.pnrss` | 1 | 2/3 | 0.5 | 2/(i+1) |
| `iter.relgap` | 6e-4 | 3e-4 | 2e-4 | 2e-4 |

**The header's claim about `iter.ssi` is exactly right and I checked it
specifically because `HighwayAssignment` depends on it.** The default is 2 and
only the `i=1` branch touches it; the `i=2` and `i=3` branches set `pnrss` and
`relgap` and nothing else. So the MSA denominator is 1, 2, 2 -- not 1, 2, 3 --
and line 3489's `nfac = 1/@iter.ssi@` makes the weight on the new matrix 1.0,
0.5, 0.5. A fixed half-step after the first pass, not the classic 1/n the name
suggests.

The GISDK is term for term:

```gisdk
fb.SampleRate     = Args.DaySimSampleRate     // default 1  == iter.s
fb.SampleStart    = Args.DaySimSampleStart    // default 1  == iter.m
fb.StepDenominator = if i = 1 then 1 else 2   // == iter.ssi
fb.PNRStepSize     = if i = 1 then 1 else 2.0 / (i + 1)   // == iter.pnrss
fb.RelativeGap     = if i <= gaps.length then gaps[i] else gaps[gaps.length]
```

`Args.AssignConvergence` is `{0.0006, 0.0003, 0.0002}`, so `gaps[1..3]`
reproduces the three branches and the clamp to `gaps[3]` reproduces Cube's
`else`. `Args.DaySimSampleRate` and `...SampleStart` both default to 1, so at
the delivered settings the appended config lines are byte-identical to Cube's
(U-15).

Cube's one side effect inside this range -- the iteration-1
`del working\park_and_ride_shadow_prices.txt` -- is not in this macro and does
not belong in it, and it IS reproduced, at `DaySim.rsc:224`. Agree, no
difference found.

### Cube `FACTORI[1..4]` and `mato[1..4]`, lines 1101-1122 -- `Model Transit Class`

Cube pairs each factor file with the matrix it writes:

```
FACTORI[1] = ..\input\PTfactor.onlyloc.txt   mato[1]=skim.tran.@trper@.onlyloc.mat   cores ivtt@trper@lo ...
FACTORI[2] = ..\input\PTfactor.mustlrt.txt   mato[2]=skim.tran.@trper@.mustrail.mat  cores ivtt@trper@ra ...
FACTORI[3] = ..\input\PTfactor.mustcom.txt   mato[3]=skim.tran.@trper@.mustcomm.mat  cores ivtt@trper@co ...
FACTORI[4] = ..\input\PTfactor.txt           mato[4]=skim.tran.@trper@.mat           cores ivtt@trper@
```

The macro's four rows reproduce that mapping exactly, including Cube's own
inconsistency (`mustlrt` / `mustcom` in the factor filenames against
`mustrail` / `mustcomm` in the skim filenames), and including the empty
`FileToken` and `CoreSuffix` on class 4. `ModeUsed` is `LOC` / `LRT` / `COM` /
`ALL`, which matches the four `MODEUSED_*` columns actually present in
`mode_table.bin` (confirmed with `ffb.py info`).

The order claim holds. The only per-class array the pathfinder builds is
`ModesUsedField`, and it is built by the same `for i = 1 to 4` loop that fills
`UserClasses`, so the two are positionally locked to each other by
construction. Every other consumer keys by name: `TA Class Core` matches
`row[3] = cls.ArgsSuffix` and throws if the tables disagree. Agree.

### Cube lines 1094-1174 and 4704-4779, `PGM=PUBLIC TRANSPORT` -> `Model Transit Pathfinder`

Every option in the macro traced to its source. `ok` means found in Cube (deck,
`PTsystem.txt`, or a `PTfactor*.txt`); "default" means the option exists only
to overwrite a platform default that has no SACSIM counterpart, and each of
those was read back off a built `.tnw` on 2026-08-14 rather than reasoned
about.

| GISDK | Cube | verdict |
|---|---|---|
| `UserClasses` = the four `PFName`s | `FACTORI[1..4]`, lines 1101-1104 | ok |
| `CurrentClass` | one pass per `FACTORI` | ok |
| `CentroidFilter = "ID >= 31 and ID <= 2999"` | `fromnode=31-2999` on the access `GENERATE`, line 1136 | ok, membership translated correctly |
| `LinkImpedance = "TransitTime"` | `PARAMETERS TRANTIME = (li.@trper@time)`, line 1125 | ok (see F8) |
| `TransferWaitTable` | `XWAITCURVE=105/107/110, NODES=...` in each factor file | ok |
| `Parameters({MaxTransfers: 3})` | `MAXFERS=3` | ok, not equivalent -- Cube's real cap is adaptive; stated in the parameter description |
| `Parameters({VOTPerHour: 6.13})` | `valueoftime=3*6.13`; Bentley: "value of time, in monetary units per hour" | ok, same units |
| `Parameters({InterArrival: 0.5})` | reproduces `XWAITCURVE 2` (`1-0.5, 10-5, 300-150`), which is exactly half the headway at every point | ok |
| `AccessControl({PermitWalkOnly: false})` | Cube PT enumerates transit routes only; a walk-only path is not producible | ok, default is true so it must be stated |
| `AccessControl({MaxWalkAccessPaths: 5})` | `MAXNTLEGS=10*5`, line 1143 | ok; the transfer block's `MAXNTLEGS=10*3` has no analogue |
| `TimeGlobals({MaxAccessWalk: 40, MaxEgressWalk: 40})` | `MAXCOST[1]=10*40.` on the `DIRECTION=3` block, line 1138 | ok, one block covers both directions |
| `TimeGlobals({MaxTransferWalk: 10})` | `MAXCOST[1]=10*10.`, line 1150 | ok |
| `TimeGlobals({TransferPenalty: 0})` | `XFERPEN` uncoded; platform baked `XPENT = 3` | default (see F5) |
| `TimeGlobals({Min/MaxInitialWait, Min/MaxTransferWait})` | `REWAITMIN/REWAITMAX` deliberately not bound; platform baked `[2, 60]` | default, S-08 |
| `TimeGlobals({Layover: 0, DwellOn: 0, DwellOff: 0})` | not coded; platform baked 5 / 0.25 / 0.25 | default |
| `TimeGlobals({MaxModalTotal: 9999})` | `RECOSTMAX` uncoded; platform baked `MAXTT = 240` | default (see F6) |
| `RouteTimeFields({Headway: "Headway"})` | `HDWAYPERIOD=@hdp@`, line 1126, one `.tnw` per period | ok |
| `RouteTimeFields({InitialWaitOverride: "TN_IWAIT<p>"})` | `iwaitcurve=1, nodes=3000-20000` -- a real curve, 7 min at a 15-min headway against 7.5 | ok |
| `ModeTable({TimeByMode: "IMP_FLD<p>"})` | per-LINE `TIMEFAC` reaching a per-LINK network | ok, S-09 |
| `ModeTable({ModesUsedField: MODEUSED_*})` | `delmode` and `mustusemode` | ok, see below |
| `ModeTable({OnlyCombineSameMode: "false"})` | a TransCAD mode here is a (Cube mode, fare system, TIMEFAC) triple, far narrower than Cube's mode | ok, S-06 / S-09 |
| `ModeTimeFields({InitialPenalty: "BRDPEN"})` | `brdpen=4.0,4.0,7.0` | ok, first boarding; later boardings priced in `ModeTransfers.Time` |
| `ModeWeights({Time: "RUNFACTOR"})` | `runfactor[12]=4*2.0` -- modes 12-15 at 2.0, transit modes at the 1.0 default | ok, I-10 |
| `GlobalWeights({InitialWait: 2.0, TransferWait: 2.0})` | `waitfactor=2.0, nodes=3000-20000` | ok |
| `GlobalWeights({WalkTimeFactor: 1.0})` | none | inert on this build, I-10 |
| `Combination({CombinationFactor: 1.0})` | none; platform default 0.10 | substitution, S-11 |
| `Fare({Type: "Flat", RouteFareField: "TN_FARE"})` | `FARE=T` plus `IBOARDFARE`; all twenty fare systems are `STRUCTURE=flat` | ok |
| `Fare({ModeXFareField: "MODEXFARE", FareValue: 0, TransferFareValue: 0})` | an enabler plus two platform defaults (one baked at 0.4) | S-07 / default |
| `ModeTransfers({... FareMethod: "Add"})` | `FAREFROMFS` plus per-boarding `BRDPEN` | ok, S-06 |

**The `MUSTUSEMODE` handling is correct and I checked the built table rather
than the prose.** `MODEUSE_vs_MAINMODE.md` was read first. Dumping
`scenarios\mtp_2035\input\transit\mode_table.bin` with `ffb.py`, all 50 rows:

| Cube mode | `MODEUSED_LOC` | `_LRT` | `_COM` | `_ALL` |
|---|---|---|---|---|
| 1 Guideway | null | **2** | 1 | 1 |
| 2 Commuter | null | null | **2** | 1 |
| 3 Local | 1 | 1 | 1 | 1 |
| 12-15 non-transit | 1 | 1 | 1 | 1 |

Against Cube: `onlyloc` codes `delmode=1-2`, so modes 1 and 2 are disabled --
and the range is membership `{1, 2}`, not `1 - 2 = -1`, which is what the two
nulls in the LOC column say. `mustlrt` codes `mustusemode=1, delmode=2`, so
mode 1 gets the priority 2 and mode 2 is disabled. `mustcom` codes
`mustusemode=2` with no `delmode`, so mode 2 gets the priority and nothing is
disabled. The general class enables everything. No `MAINMODE_*` column exists.
That is exactly the priority-plus-mask mapping the decision file argues for,
and the mask itself lives in `tnw6_mask.rsc`, outside this file.

Two supporting facts confirmed off the same dump: `RUNFACTOR` is 1.0 on all 46
transit rows and 2.0 on all four non-transit rows, matching
`runfactor[12]=4*2.0` with modes 1-3 left at the default; `BRDPEN` is 4.0 on
Cube modes 1 and 2 and 7.0 on Cube mode 3, matching `brdpen=4.0,4.0,7.0` (and
the `brdpen=3*4.0` line that precedes it in two of the four files and is
overridden or commented out in all four).

The period argument was checked end to end: `Args.transitPeriods` is
`{am4, md6, pm3, ev2, ni9}`, so `p` runs 1-5 in the same order Cube's
`HDWAYPERIOD` uses in both blocks (step 12 remaps `hdp` to 1,2,4,3,5 against a
different `trper` order, and step 63 uses the loop index directly against
`am4, md6, pm3, ev2, ni9`; both give the same period number per named period).
`tnw3_build.rsc` registers `Headway` as an alias for `Headway<p>` and
`TN_IWAIT<p>` under its own name, and `IMP_FLD<p>` exists on every row of the
mode table, so all three period-suffixed references resolve.

The three call sites -- `TransitSkimming.rsc:658`, `TransitAssignment.rsc:259`,
`dataprep\tnw4_pathfinder.rsc:198` -- pass the same seventeen keys, and
`tnw4`'s hard-coded second copy of the numbers (`v_walk = 40`, `VOT: 6.13`,
`MaxTransfers: 3`, `InterArrival: 0.5`, `MaxWalkAccessPaths: 5`,
`MaxTransferWalk: 10`, `CombinationFactor: 1.0`, both wait weights 2.0,
`WalkTimeFactor: 1.0`, `MinZone: 31`, `MaxZone: 2999`) agrees value for value
with the declared `Args.Transit*` parameters. Agree.

### Delimited text open -- `Model Open Text Table`

No Cube counterpart: Cube's `zdati` and `RECI` read text directly. The
substitution is the legacy `OpenTable(..., "CSV", ...)` with an explicit
`Delimiter`, wrapped immediately into a Tier 1 `Table`. The stale-`.DCC`
delete is real housekeeping and is required rather than tidy: DaySim rewrites
`_trip.tsv` under the same name every feedback iteration, and a dictionary
left from the previous iteration supplies field names and types that win over
the file's own header.

Six callers, all reading a delimited DaySim or raw population file. Agree.

### Cube `zdati[1]=..\input\todfactors.txt`, lines 3382-3396 and 4419-4426 -- `Model Read TOD Factors`

Two Cube blocks read the same file with two different declarations. Step 46:

```
zdati[1]=..\input\todfactors.txt,z=#1,
pb_pa=3, sh_pa=4, sr_pa=5, wk_pa=6,
pb_ap=7, sh_ap=8, sr_ap=9, wk_ap=10,
cv2=11, cv3=12, xxcv=13, xxau=14,
ap_pa=15, ap_ap=16
```

Step 59, on the same file:

```
zdati[1]=..\input\todfactors.txt,z=#1,
ap_pa=15,
ap_ap=16
```

Both are delimited-format (`z=#1` triggers it), both put the zone key in field
1, and the two agree on every offset they share. Column 2, the period's short
name (`a1 a2 a3 md p1 p2 p3 ev ni`), is named by neither.

The macro's `names` array is the 14 columns in declaration order and
`n_col = names.length + 2 = 16`, so `names[k]` reads `parts[k + 2]`:
`pb_pa` from field 3 through `ap_ap` from field 16. **Offsets verified against
both declarations and against the staged file itself**, which has 16
tab-separated fields on each of nine data rows, two leading `;` lines and a
trailing blank line. Both comment lines survive the `parts.length >= 16` test
(the first has 18 whitespace-separated tokens) and are then rejected by
`Left(parts[1], 1) <> ";"`, because the first token is `;` on one and `;Z` on
the other. The trailing blank line fails the length test. `count <> n_periods`
throws, so a partial parse cannot pass silently.

The row key is `p = r2i(s2r(parts[1]))` bounded to `1 .. n_periods`, and the
nine rows are keyed 1-9 in `Args.periods` order
(`h07 h08 h09 md5 h15 h16 h17 ev2 n11`). `AuxiliaryDemand` reads the twelve
auto and commercial columns and `TransitDemand` reads `ap_pa` and `ap_ap`; the
macro reads all fourteen for both, which is a harmless superset of each
caller's Cube declaration. Agree.

## Findings

### F1 [WARNING] U-13 still asserts the `* Time Core` claim the code retracted, and now lists five helpers where the file holds eleven

**UPGRADES.md** (lines 461-464):

```
**Two helpers were deliberately NOT merged.** `* Require Fields` exists to
raise an error naming its MODULE, and folding it would replace six specific
messages with one generic one. `* Time Core` looks alike across two files and
is not: the two search different core-name lists against different skims.
```

**GISDK** (`Utilities.rsc` lines 36-46):

```
// (`* Time Core` USED to be listed here as deliberately per-file, on the
// grounds that `ExternalModel`'s and `AuxiliaryDemand`'s versions "search
// different core-name lists against different skims". That was simply untrue
// -- they searched the SAME list, `Time` / `CongTime` / `TravelTime`, and no
// skim this model writes carries any of those names, so BOTH were dead code
// that could only ever throw. They are now one `Model Auto Time Core` below.
//
// Worth keeping the story: the wrong note is part of why the bug survived a
// file-by-file review. It asserted a difference that justified not looking at
// the two together, and the difference did not exist.
```

**What differs**: the code merged the two copies into `Model Auto Time Core`
(`Utilities.rsc:153`) and says in writing that U-13's stated reason for not
merging them was false. U-13 was never updated and still gives the false
reason as fact. Separately, U-13's opening now understates the file: it counts
"19 definitions of four things across 74 call sites" where the file header says
25 definitions, and it names five helpers (`Model Period Suffix`,
`Model Zone IDs`, `Model Frame By Zone`, `Model New Matrix`,
`Feedback Iteration Params`) where the file now holds eleven --
`Model Auto Time Core`, `Model Transit Class`, `Model Transit Pathfinder`,
`Model Zero Nulls`, `Model Open Text Table` and `Model Read TOD Factors` are
all absent from the entry, and the last two were moved in on 2026-08-23.

**What it costs**: no number. The cost is the one the file header describes and
that the brief's own precedent (D-01, wrong for eight days) generalises: a
register entry asserting that two things differ is a reason a reviewer skips
comparing them, and this particular sentence already did that once, on this
exact pair of macros. It is currently the only place in the project that still
says the two `* Time Core` copies were different.

**Registered?**: yes, U-13, and the entry itself is the finding.

**Suggested fix**: rewrite U-13's closing paragraph to say `* Require Fields`
alone stays per file, record the `* Time Core` merge with the reason the
original note was wrong, refresh the count, and list all eleven helpers.
`errors_left_unfixed.md` is generated from the register and should be
regenerated after.

### F2 [WARNING] ARGS_REGISTRY.md's Utilities.rsc section names three Args and the file reads six

**ARGS_REGISTRY.md** (lines 775-781):

```
## Utilities.rsc

No Args of its own. `Model Zone IDs` reads `Args.Links`;
`Feedback Iteration Params` reads `Args.Iteration` and
`Args.AssignConvergence`. Everything else takes its inputs as arguments.
```

**GISDK** (`Utilities.rsc` lines 251-252 and 674):

```gisdk
    fb.SampleRate = Args.DaySimSampleRate
    fb.SampleStart = Args.DaySimSampleStart
...
    fh = OpenFile(Args.TODFactors, "r")
```

**What differs**: three `Args` names the file reads are absent from its
registry section -- `Args.DaySimSampleRate` and `Args.DaySimSampleStart`, which
`Feedback Iteration Params` has read since U-15 made the sampling rate a
parameter, and `Args.TODFactors`, which arrived with `Model Read TOD Factors`
on 2026-08-23. The sentence "everything else takes its inputs as arguments" is
now false for two of the eleven macros.

**What it costs**: no number today. All three names are correctly declared in
`sacsim23.parameters` (lines 44, 45, 113) and `audit_parameters.py` passes,
because that audit compares the code against the `.parameters` file and not
against this document -- so nothing automated is watching this section.
CLAUDE.md calls `ARGS_REGISTRY.md` the canonical Args names and requires Phase 2
code to use them exactly, which makes an incomplete section a live hazard for
the next author of a step file that wants the sampling rate or the TOD factors.

**Registered?**: no.

**Suggested fix**: add the three names to the Utilities.rsc section and drop
the "everything else takes its inputs as arguments" sentence, or qualify it to
the nine macros for which it is still true. Consider having
`audit_args_registry.py` cover this direction as well.

### F3 [NOTE] `Model Frame By Zone` implements Cube's LAST aggregation only, and does not say so

**Cube** (four `zdati` statements code an aggregation keyword):

```
1477:  zdati[2] = .\?_ixxi.dbf, sum=hbwix,hbwxi
1504:  zdati[2] = .\?_ixxi.dbf, avex0=termtime
2374:  zdati[2] = ?_pnr.dbf, avex0=prkcost, sum=pnrcap
2549:  zdati[1] = .\?_ixxi.dbf, sum=smfpop
```

**GISDK** (`Utilities.rsc` lines 109-114):

```gisdk
    for i = 1 to keys.length do
        k = keys[i]
        if k = null then continue
        k = r2i(k)
        if k >= 1 and k <= max_zone then slot[k] = i
    end
```

**What differs**: `slot[k] = i` overwrites, so the LAST record for a zone wins.
That is exactly Cube's default -- Bentley's `ZDATI` footnote says "any
variables that are not in any list will be set to LAST" -- but it is not what
`sum=` or `avex0=` do, and the macro neither implements them nor warns that it
does not.

**What it costs**: nothing on the delivered data, checked rather than assumed.
`ixxi.dbf` has **30 records over 30 distinct zones**, so `SUM`, `AVEX0` and
`LAST` all return the single record's value (and `AVEX0` over a lone zero row
falls back to the same 0 the initialization gives). The one table where the
keywords genuinely differ is `?_pnr.dbf`, which can carry several lots in one
zone -- and that one never reaches this helper: `AirportModel.rsc:241`
computes the sum and the nonzero-average explicitly through
`AM Lot Capacity By Zone`. Every other caller reads a table that is one row per
zone by construction (`tazsumdata`, `workpa.txt`, `airporthbtg.txt`,
`tripends.airport.dbf`, `airportmc.txt`, `TAZ21.dbf`) against a Cube `zdati`
with no keyword.

**Registered?**: no.

**Suggested fix**: none to the code. Add two sentences to the macro's header
saying it reproduces Cube's default LAST and that a caller whose Cube
counterpart codes `sum=` or `avex0=` must aggregate before calling, as
`AM Lot Capacity By Zone` does.

### F4 [NOTE] The zero-default claim is right, but Bentley states the mechanism and not the number

**GISDK** (`Utilities.rsc` lines 94-98):

```gisdk
// A zonal table covers only the zones it has records for. Cube's zonal data
// reader returns ZERO for a zone with no record, which is what makes a
// 30-record gateway table usable as a filter over 2,315 zones.
```

**Bentley** (`cube_voyager/highway_program/203_control_statements.md:638`, and
identically `matrix_program/222_control_statements.md:1479`):

```
DEFAULT - |R| - Value with which to initialize the array for the named
variable. Then, if there are no records for a zone, or the field is blank on
a record, this value will be used.
```

**What differs**: the mirrored help confirms that an unmatched zone reads the
initialization value and that a blank field does too, which is the whole of the
macro's behaviour. It does not state that `DEFAULT`'s own default is 0. The
deck codes no `DEFAULT=` on any of its `zdati` statements, so the value in play
is the implicit one.

**What it costs**: nothing. Cube's arrays are zero-filled, and the deck's own
use of the gateway table proves it: `zi.2.smfpop[j]` and `zi.2.hbwix[j]` are
read over all 2,315 zones from a 30-record file and the internal zones have to
come back as 0 for the arithmetic downstream to mean anything. The claim is
sound; only its provenance is thinner than the comment implies.

**Registered?**: no.

**Suggested fix**: none to the code. Change "Cube's zonal data reader returns
ZERO" to say the reader returns `ZDATIDEFAULT`, which the deck never codes, and
that Cube initialises to 0 -- so the reader who checks the citation finds what
the comment claims.

### F5 [NOTE] `XFERFACTOR = 2.0` is a factor-file keyword the option trace does not mention, and it is inert

**Cube** (`PTfactor.txt` and all three submode files, one line each):

```
xferfactor=2.0, from=1-18, to=1-18  ;transfer time weight
```

**GISDK** (`Utilities.rsc` lines 418-436):

```gisdk
    //   read back before this block existed        Cube's value
    //   XPENT = 3     global transfer penalty      XFERPEN is not coded: 0
    ...
    o.TimeGlobals({... TransferPenalty: 0, ...})
```

**What differs**: nothing in the result. The header's read-back table accounts
for `XFERPEN` and correctly sets `TransferPenalty: 0`, but `XFERFACTOR` -- the
only other transfer-penalty keyword the factor files code, and the one carrying
a nonzero number -- appears nowhere in the macro, its header, or the register.
A reader auditing the trace for completeness finds a coded `2.0` with no
disposition.

Bentley settles it
(`cube_voyager/public_transport/236_control_statements.md:1408`): "Transit-mode
-to-transit-mode weighting factor for transfer penalties specified by
`XFERPEN`", default 1.0. SACSIM codes no `XFERPEN`, so the factor multiplies
zero and contributes nothing. Its comment in the factor file, "transfer time
weight", is misleading -- it is not a weight on transfer walk or wait time.
(`from=1-18, to=1-18` is a membership range over mode pairs, catalogued at
`INCLUSIVE_RANGES.md:110`.)

**What it costs**: nothing. `TransferPenalty: 0` is the faithful conversion of
`XFERPEN` uncoded times `XFERFACTOR` 2.0.

**Registered?**: no, and it does not need an id.

**Suggested fix**: add one row to the header's read-back table -- `XFERFACTOR =
2.0` weights `XFERPEN`, which is uncoded, so the product is 0 -- so the trace
covers every keyword in the factor files.

### F6 [NOTE] The header gives two different Cube values for `RECOSTMAX`, and the bound is 9,999 against either

**GISDK** (`Utilities.rsc` line 427 and line 440):

```gisdk
    //   MAXTT = 240   max modal total impedance    RECOSTMAX defaults 999999
...
                   Layover: 0, DwellOn: 0, DwellOff: 0,
                   MaxModalTotal: 9999})
```

**DEFECT_REGISTER.md** (S-08):

```
A 240-minute cap on total modal impedance (`MAXTT`) was widened to 9,999,
since Cube's equivalent `RECOSTMAX` is uncoded and defaults to effectively
nothing.
```

**What differs**: the header states Cube's value as 999999 and binds 9,999,
which is two orders of magnitude below the number in the line above it; S-08
describes the same value as "effectively nothing" without a figure. Both
descriptions cannot be the header's own standard for reading a default before
deciding about it.

**What it costs**: nothing measurable, and this is the reason it is a NOTE
rather than a WARNING. 9,999 minutes is 166 hours of weighted impedance on a
network capped at 40 minutes of access walk, 10 of transfer walk and 3
transfers; nothing on it can approach the bound. The same applies to
`MaxInitialWait: 999` and `MaxTransferWait: 999` standing in for a Cube
evaluation that does not clamp at all. What the 240 would have done is real and
S-08 records it properly.

**Registered?**: yes, S-08.

**Suggested fix**: make the header's table and S-08 agree on one statement of
`RECOSTMAX`'s default, and add a sentence saying why 9,999 is unreachable on
this network so the gap between it and 999999 does not read as an oversight.

### F7 [NOTE] `Model Auto Time Core`'s diagnostic indexes `names[1]` without checking the array is non-empty

**GISDK** (`Utilities.rsc` lines 180-185):

```gisdk
    if n_hit <> 1
        then Throw("Model Auto Time Core: expected exactly one 'dati' core " +
                   "and found " + String(n_hit) + ". The skim carries " +
                   String(names.length) + " cores, the first being '" +
                   names[1] + "'. HighwaySkimming.rsc names them " +
                   "dati<per>_<votclass>; if that changed, change this too.")
```

**What differs**: on a matrix with zero cores, `n_hit` is 0, the branch fires,
and `names[1]` raises an index error before the message is built -- replacing a
precise diagnosis with an unrelated one, on the error path the macro's own
header says matters most. The two-form `String(v)` / bare-concat rule the
header documents is otherwise applied correctly: `n_hit` and `names.length` go
through `String()` because they are numbers, `names[1]` is concatenated bare
because it is a string.

`AirportModel.rsc:2124`'s `AM Auto Core` carries the same shape.

**What it costs**: nothing on any input TransCAD can produce -- a `.mtx` always
has at least one core. It matters only for a caller that hands the macro
something that is not a matrix.

**Registered?**: no.

**Suggested fix**: `names.length` is already in the message; guard the name
with `(if names.length > 0 then names[1] else "(none)")`, or drop the name and
keep the count.

### F8 [NOTE] `LinkImpedance` names the unfactored time while every mode's `TimeByMode` names a TIMEFAC-scaled field

**GISDK** (`Utilities.rsc` line 385 and lines 475-478):

```gisdk
    o.LinkImpedance = "TransitTime"
...
    o.ModeTable({TableName: spec.ModeTable,
                 TimeByMode: "IMP_FLD" + String(spec.Period),
                 ModesUsedField: used,
                 OnlyCombineSameMode: "false"})
```

**Cube** (line 1125):

```
        PARAMETERS TRANTIME = (li.@trper@time)
```

**What differs**: Cube has one in-vehicle time, `li.<per>time`, and `TIMEFAC`
scales the run time of every link a line traverses -- so in Cube the factored
time is what path choice and the reported skim both see. In the conversion the
two are separate fields: `LinkImpedance` is `TransitTime`, unfactored, and each
mode's `IMP_FLD<p>` names a `TT_<n>` field holding `TransitTime x n/100`.
Dumping the mode table confirms every one of the 50 rows carries an `IMP_FLD`,
including the four non-transit rows at `TT_100`, and `tnw3_build.rsc:157-160`
registers every `TT_<n>` with `NonTransitFields: "WalkTime"` so a walk leg is
never scaled.

Which of the two the pathfinder costs a path on has not been established on
build 10.0.40755. S-09 measured that the reported cores moved (median ratio
0.644 to 0.851, transferring strata to 0.91-0.99), which proves `TimeByMode`
reaches the skim but does not distinguish it reaching path choice too. If path
cost runs on the global field, `TIMEFAC` reaches the reported time but not the
route selection, and Cube's does both.

**What it costs**: unquantified, and plausibly zero. The S-09 result is what it
is either way; the question is whether a further residual hides here.

**Registered?**: S-09 covers the mechanism but not this question.

**Suggested fix**: none on this evidence. If it is worth settling, one
`sweep_pf.rsc` cell with `LinkImpedance` pointed at a `TT_<n>` field instead of
`TransitTime` answers it in about forty seconds: an unchanged skim says path
cost never read the global field.

### F9 [NOTE] The class order is declared twice, in `Model Transit Class` and in `Args.transitClasses`

**GISDK** (`Utilities.rsc` lines 274-276 and `sacsim23.parameters:52`):

```gisdk
// The ORDER IS CUBE'S FACTORI[1..4] and it is load-bearing: the pathfinder's
// per-class arrays are positional against UserClasses, and a per-class array
// in the wrong order misaligns the classes silently rather than erroring.
```

```
Args.transitClasses = { "Type": "hidden",
    "Value": {"OnlyLoc", "MustRail", "MustComm", "All"}, ... }
```

**What differs**: the header states that this macro is the single home of the
order, and there is a second list of the same four tokens in the same order in
the parameters file. `TransitSkimming.rsc:244` loops
`c = 1 to Args.transitClasses.length` and then calls `Model Transit Class` with
`c`, so the loop bound comes from one list and the content from the other.

**What it costs**: nothing, and the misalignment the header warns about cannot
happen through this route. The only per-class array the pathfinder builds is
`ModesUsedField`, and it is filled by the same `for i = 1 to 4` loop that fills
`UserClasses`, so those two are locked together inside the macro regardless of
what the parameter says. `TA Class Core` keys by `ArgsSuffix` and throws rather
than silently mismatching. A reordered `Args.transitClasses` would change which
skim files get written under which name, which is a loud failure, not a quiet
one.

**Registered?**: no.

**Suggested fix**: none required. If the header's "single home" claim is to
stay literally true, `Args.transitClasses` could be reduced to a count, or the
header could name it as the loop bound and say why the two cannot drift into
each other.
