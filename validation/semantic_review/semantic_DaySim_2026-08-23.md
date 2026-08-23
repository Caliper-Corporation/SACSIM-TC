# Semantic review -- DaySim.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines 1777-1844, plus the
feedback-loop parameter block at lines 626-648 that supplies the three values
this step appends to its config.
Reviewed 2026-08-23. Register ids already covering this file: I-02, I-15,
I-16, I-29, U-15, S-18, S-21, S-27.

## Verdict

**0 ERRORs, 2 WARNINGs, 9 NOTEs.** The file faithfully reproduces its Cube
region. Every launch, every file shuffle, every config override and the
ordering between them matches the deck one for one, and the run-folder
evidence on `scenarios\mtp_2035\output\daysim_run\` confirms it executed that
way: six DaySim invocations on feedback iteration 1 (`wkscloc0` through
`wkscloc4` plus `trips`), one on each of iterations 2 and 3,
`shadow_prices_0.txt` through `shadow_prices_4.txt` in `working\`, and
`park_and_ride_shadow_prices1.txt` through `3.txt` in the run folder. The two
WARNINGs are a safeguard that can never pass and a six-decimal rendering of a
value Cube renders to five. Neither has an ERROR-class consequence, and the
second is the only one that can reach a number at all.

The brief's mandatory checks came back clean. `grep -n "= null then"` on this
file returns 22 hits and **none of them is a Vector**: every one tests
`GetFileInfo` or `GetDirectoryInfo` (which return an options array or null) or
a plain string pulled off `Args`. There are no `AddFields` calls, no inclusive
ranges, no `RECO` bare names, no matrix indexing and no period or direction
loops in this Cube region, because there is no `RUN PGM` block in it. The
constants cross-check (R6.1) is below and every number in the range is
accounted for.

## Block-by-block

### 1777-1785 -- the step preamble -> `Macro "DaySim"`, `"DaySim Stage Layout"`, `"DaySim Check Layout"`, `"DaySim Stage Roster"`

**What Cube does.** Line 1782 writes a one-line timing marker
`timelog.begindaysim.iter<N>.txt`. Line 1785 does `*copy
..\daysim\sacsim_roster_mat.csv`, which is DOS `copy` with no destination, so
it drops the roster into the run folder because `config.sacsim.*.properties`
line 10 names it as `RosterPath=.\sacsim_roster_mat.csv`. Both are outside the
`if (iter.i <= 1)` guard, so both happen on every feedback iteration.

**What the macro does.** `Macro "DaySim"` calls Stage Layout, Check Layout,
Stage Roster and Stage IXXI, then branches on `Args.Iteration = 1` for the
shadow-price runs and always runs the trips step. Stage Layout builds
`Args.DaySimRunFolder` and its `working\` subfolder and mirrors the model's
`daysim\` home into `Args.DaySimSupportFolder` with `xcopy /E /I /Y /Q /D`.
Check Layout asserts the three folders and eight input files exist. Stage
Roster copies the roster into the run folder rewriting the `name` column to
absolute paths under `Args.SkimFolder`.

**Agree**, with three additions Cube does not have and one omission.

- The folder staging has no Cube counterpart because Cube's run folder and its
  sibling `daysim\` are the delivered directory itself. Reproducing the SHAPE
  rather than rewriting the relative paths in the delivered configs is the
  right call and it is what makes the eleven `.\` and `..\daysim\` keys in
  those configs resolve unchanged. The configs are byte-identical to the
  delivery: `config.sacsim.wkscloc.properties` md5
  `3d6d4f19409087b172ade6b615c43d18`, `config.sacsim.trips.properties` md5
  `e92d82718db72624b64bd488fbd9d7e4`, both matching
  `working\SACSIM23.00.01.beta.02_2035\run_folder\`.
- The roster rewrite is required by S-18's seam and cannot be avoided: the
  roster's `name` column is resolved by DaySim against the run folder, and the
  converted model keeps skims in `Args.SkimFolder`. Checked against the file:
  646 lines, every one exactly 15 comma-separated fields, zero `,,`
  occurrences, no leading or trailing comma, so `ParseString`'s default
  collapsing of adjacent delimiters cannot shift the column index. 582 of the
  645 data rows carry `.omx/` in column 9 and get repointed; the other 63 hold
  the literal string `null`, which is the blend-entry case the comment
  describes. The delivered roster and the staged input copy are byte-identical
  (md5 `86d1748bb3616ab9383de234a356bd02`), and the run folder's rewritten copy
  shows the absolute path, so the mechanism is proven end to end.
- `DaySim Stage IXXI` has no Cube counterpart and is S-21/S-27. Its
  precedence (a computed file always wins over a staged one) and its logging
  of which of the two happened both match what S-27 says it does.
- The timing marker is not written. See NOTE N5.

### 1788-1793 -- the shadow-price seed -> `Macro "DaySim Shadow Prices"` lines 218-224

**What Cube does.** On iteration 1 only: if `shadow_prices_start.txt` exists in
the run folder, copy it over `working\shadow_prices.txt`; otherwise DELETE
`working\shadow_prices.txt` so DaySim starts cold. Separately, line 638 at the
top of the feedback loop deletes `working\park_and_ride_shadow_prices.txt`,
also on iteration 1 only.

**What the macro does.** Identical structure, guarded on `GetFileInfo(...) <>
null` instead of Cube's `FilesExist(...) >= 1`, with the park-and-ride delete
moved from Cube's line 638 down to here.

**Agree.** `iter.i <= 1` and `Args.Iteration = 1` are the same test because
`loop iteration=1,3`. The park-and-ride delete moving from line 638 to line
224 is not observable: nothing between those two points reads or writes
`working\park_and_ride_shadow_prices.txt`, since DaySim is its only producer
and has not run yet on iteration 1. If anything the later position is more
robust under a partial re-run. I-16 is accurate: the seed file is absent from
the delivery, so the delete is the live branch, and both branches are carried.
The seed's LOCATION moved, see NOTE N4.

### 1794-1799 -- run 1, the raw conversion -> lines 235-244

**What Cube does.** Copy `config.sacsim.wkscloc.properties` to
`config.run1.properties`, append `ShouldRunRawConversion=true`, launch
`..\daysim\software\daysim -c config.run1.properties`, then copy
`working\shadow_prices.txt` to `shadow_prices_0.txt`. Line 1798, which would
have archived `last-run.log` for this run, is commented out. This is the run
that reads the raw population files and converts them into `working\*.bin`.

**What the macro does.** Same order. `DaySim Write Config` writes
`ShouldRunRawConversion=true` plus the three raw-path overrides plus the two
sampling keys; `DaySim Launch` runs it with the tag `wkscloc0`; `CopyFile(sp,
Args.ShadowPricesIter0)` archives the shadow prices.

**Agree** on the launch, the order and the archive. Two additions to the
config, both accounted for below: the sampling keys are U-15 and are a no-op at
the default (verified: the delivered wkscloc config already carries
`HouseholdSamplingRateOneInX=1` and `HouseholdSamplingStartWithY=1` at lines
350-351, exactly as U-15 states, and the generated `config.run1.properties`
carries the same two values at the same two line numbers); the raw-path
overrides are NOTE N1.

The file's claim that appending is unsafe checks out on the delivered data.
`config.sacsim.wkscloc.properties` does NOT contain `ShouldRunRawConversion`
anywhere, so Cube's append of it creates no duplicate; it DOES contain both
sampling keys, which is why the converted code has to replace rather than
append. `config.sacsim.trips.properties` carries `ShouldRunRawConversion=false`
at line 55 and none of the three keys Cube appends to it. Every claim in the
header comment about which key is in which file is correct.

### 1801-1809 -- runs 2 to 5 -> lines 247-252

**What Cube does.** Rewrite `config.run1.properties` from the delivered config
with `ShouldRunRawConversion=false`, then `loop spiter=1,4`: launch, copy
`..\daysim\last-run.log` to `last-run.wkscloc<spiter>.<iter>.log`, copy
`working\shadow_prices.txt` to `shadow_prices_<spiter>.txt`.

**What the macro does.** Same: config written once outside the loop, then `for
spiter = 1 to Args.ShadowPriceIters` with Launch then CopyFile. The log copy
lives inside `DaySim Launch`.

**Agree.** `Args.ShadowPriceIters` defaults to 4 (`sacsim23.parameters` line
43), which is Cube's loop bound. Four passes plus the raw-conversion pass gives
five work/school runs, and the run folder holds `daysim.wkscloc0.1` through
`daysim.wkscloc4.1` output and error logs, which is the observable proof. The
log copy is I-29 and never fires; no `last-run.*.log` exists in the run folder,
confirming it. Its placement differs slightly from Cube's, see NOTE N3.

### 1811-1813 -- the saves -> lines 254-255

**What Cube does.** Copy `working\shadow_prices.txt` to
`shadow_prices_save.txt` and `working\park_and_ride_shadow_prices.txt` to
`park_and_ride_shadow_prices_save.txt`, in that order, then close the
iteration-1 branch.

**What the macro does.** The same two copies in the same order.

**Agree.** Both `_save` files are present in
`scenarios\mtp_2035\output\daysim_run\working\`. Only the first of the two is
ever read back (Cube line 1835); see NOTE N6.

### 1823-1830 -- the trips run -> `Macro "DaySim Trips"` lines 272-282

**What Cube does.** Copy `config.sacsim.trips.properties` to
`config.run2.properties`, append three lines from the feedback-loop variables
(`HouseholdSamplingRateOneInX=@iter.s@`, `HouseholdSamplingStartWithY=@iter.m@`,
`ParkAndRideShadowPriceStepSize=@iter.pnrss@`), and launch DaySim once. This
runs on every feedback iteration. The three values come from lines 629-648:
`iter.s = 1` and `iter.m = 1` unconditionally, `iter.pnrss = 1` on iteration 1
(the `iter.i=1` branch does not touch the default set at line 632) and
`2/(iter.i+1)` on 2 and 3.

**What the macro does.** `RunMacro("Feedback Iteration Params", Args)` supplies
`fb.SampleRate = Args.DaySimSampleRate` (default 1), `fb.SampleStart =
Args.DaySimSampleStart` (default 1) and `fb.PNRStepSize = if i = 1 then 1 else
2.0 / (i + 1)` (Utilities.rsc line 254). Those three plus the raw-path
overrides go into `config.run2.properties` and DaySim launches with the tag
`trips`.

**Agree on the arithmetic.** The step-size branch is Cube's exactly, including
the detail that iteration 1 keeps the default of 1 rather than evaluating
`2/(i+1)` to 1 by coincidence. The RENDERING of `2/3` differs; see WARNING W2.
Verified against the generated file: `config.run2.properties` currently holds
iteration 3's `ParkAndRideShadowPriceStepSize=0.5`, and DaySim's own run logs
in the run folder echo the whole sequence `1`, `0.666667`, `0.5` for the trips
runs and `0` for the wkscloc runs, the last of which is right because neither
Cube nor the conversion appends the key to the work/school config and DaySim
defaults it to zero.

### 1834-1836 -- the restore -> lines 287-291

**What Cube does.** If `iter.s >= 2`, copy `shadow_prices_save.txt` back over
`working\shadow_prices.txt`. `iter.s` is 1 on all three iterations, so this
never fires.

**What the macro does.** `if fb.SampleRate >= 2 then` the same copy, plus a log
line saying it fired.

**Agree.** I-15 is accurate on every point: the condition, the reason it is
false, the deck's own comment about "3 loops with 100% sample each", and the
decision to carry the branch. The log line is an addition and is the right one,
because a branch that fires only under a non-default parameter should say so.

### 1839 -- the per-iteration park-and-ride archive -> lines 293-295

**What Cube does.** Copy `working\park_and_ride_shadow_prices.txt` to
`park_and_ride_shadow_prices<iter.i>.txt` in the run folder, every iteration.

**What the macro does.** The same copy, with `String(Args.Iteration)`.

**Agree.** All three files exist in the run folder.

### 1842 -- the trip archive

Commented out in Cube. Not reproduced. **Correct.**

## Constants cross-check (R6.1) for this range

| Cube constant | where | where it lands |
|---|---|---|
| `1` in `if (iter.i <= 1)` (1788) | iteration guard | `Args.Iteration = 1`, DaySim.rsc:115 |
| `1` in `FilesExist(...)>=1` (1789) | existence test | `GetFileInfo(...) <> null`, DaySim.rsc:218 |
| `true` / `false` (1795, 1802) | `ShouldRunRawConversion` | DaySim.rsc:242, 248 |
| `1,4` in `loop spiter=1,4` (1805) | pass count | `Args.ShadowPriceIters = 4`, parameters:43 |
| `2` in `if (iter.s >= 2)` (1834) | restore guard | `fb.SampleRate >= 2`, DaySim.rsc:287 |
| `iter.s = 1` (629) | sampling rate | `Args.DaySimSampleRate = 1`, parameters:44 |
| `iter.m = 1` (630) | sampling start | `Args.DaySimSampleStart = 1`, parameters:45 |
| `iter.pnrss = 1` (632) | step size, iter 1 | `if i = 1 then 1`, Utilities.rsc:254 |
| `2/(iter.i+1)` (641, 644, 647) | step size, iter 2-3 | `2.0 / (i + 1)`, Utilities.rsc:254 |

Nothing dropped. Every Args name used by this file resolves in
`sacsim23.parameters`: `DaySimFolder`, `DaySimSupportFolder`,
`DaySimRunFolder`, `DaySimExe`, `DaySimConfigWksLoc`, `DaySimConfigTrips`,
`SkimRoster`, `RosterCombinations`, `TAZIndexes`, `RawParcelPNR`, `PNRNodes`,
`RawHouseholds`, `RawPersons`, `DaySimLog`, `WorkerIXXIFractions`,
`InputWorkerIXXIFractions`, `ShadowPricesStart`, `ShadowPrices`,
`ShadowPricesSave`, `ShadowPricesIter0` through `ShadowPricesIter4`,
`PNRShadowPrices`, `PNRShadowPricesSave`, `ShadowPriceIters`,
`DaySimSampleRate`, `DaySimSampleStart`, `SkimFolder`, `Iteration`.

GISDK API use checked against the reference: `RunProgram`'s `Display`,
`Output` and `Error` options are all valid and it waits for completion and
returns the exit code; `ParseString`'s default is to collapse adjacent
delimiters, which is safe on this roster; `ArrayPosition(array, sub_array,
options)` returns 0 for no match, which is what `hit > 0` relies on;
`Args.("Name" + String(n))` dynamic member access is in the grammar.

## Findings

### F1 [WARNING] The sibling-folder check compares an unnormalised path, so it can never pass and warned 14 times on a correct layout

**Cube**: no counterpart. This is a converted-model safeguard.

**GISDK** (`DaySim.rsc` lines 185-192):

```gisdk
    // The sibling must really be a sibling: the configs say `..\daysim\`.
    expected = Args.DaySimRunFolder + "\\..\\daysim"
    // Compared loosely on purpose -- a resolved path can differ in case.
    if Lower(sup_dir) <> Lower(expected)
        then AppendToLogFile(0, "DaySim: the support folder is " + sup_dir +
                                " where the configs will look in " + expected +
                                ". Every `..\\daysim\\` path in the delivered " +
                                "configs depends on that being the same place.")
```

**What differs**: `expected` is built by string concatenation and keeps the
literal `\..\` segment. `sup_dir` comes from `Args.DaySimSupportFolder`, which
the parameter system expands to `%OutputFolder%\daysim` with no `..` in it. The
two strings therefore differ for every possible correct configuration. The
comment says the comparison is "loose" because it lowercases, but lowercasing
is not what this comparison needs -- it needs path normalisation, and
`Lower()` does not provide it.

Measured on the completed 2035 run:
`scenarios\mtp_2035\output\sacsim23-TransCAD-Log.xml` contains the message
**14 times**, always reading

```
DaySim: the support folder is c:\...\mtp_2035\output\daysim where the configs
will look in c:\...\mtp_2035\output\daysim_run\..\daysim.
```

Those two paths ARE the same directory. The layout was right on every one of
the fourteen occasions and the check said it was wrong every time.

**What it costs**: no number. It costs the safeguard entirely: a genuinely
misplaced support folder produces the identical message to a correct one, so
the warning carries no information. It is also exactly the noise problem the
same file's I-29 comment identifies and fixes for the log-copy branch -- "a
warning that always fires teaches a reader to stop reading the log" -- applied
inconsistently within one file.

**Registered?**: no.

**Suggested fix**: compare resolved paths rather than strings. The available
route with no new dependency is to compare the directories' identity through
`GetDirectoryInfo` on both, or to strip the `daysim_run\..` pair before
comparing:

```gisdk
    expected = ParseString(Args.DaySimRunFolder, "\\")
    // drop the last element, append "daysim"
```

Whatever form is chosen, it must be re-tested against a deliberately wrong
`Args.DaySimSupportFolder` to prove it can both pass and fail.

### F2 [WARNING] `ParkAndRideShadowPriceStepSize` is written to six decimals where Cube's Pilot writes five

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 1826, with the value set at
line 641):

```
   *echo ParkAndRideShadowPriceStepSize=@iter.pnrss@ >> config.run2.properties
```

```
			elseif(iter.i = 2)
			iter.pnrss=2/(iter.i+1)
```

**GISDK** (`DaySim.rsc` lines 277-281, value at `Utilities.rsc` line 254):

```gisdk
    RunMacro("DaySim Write Config", Args, Args.DaySimConfigTrips, config,
             RunMacro("DaySim Raw Paths", Args) +
             {"HouseholdSamplingRateOneInX=" + String(fb.SampleRate),
              "HouseholdSamplingStartWithY=" + String(fb.SampleStart),
              "ParkAndRideShadowPriceStepSize=" + String(fb.PNRStepSize)})
```

```gisdk
    fb.PNRStepSize = if i = 1 then 1 else 2.0 / (i + 1)
```

**What differs**: the arithmetic is identical; the rendering is not.
GISDK's `String()` is documented as equivalent to `Format(value, "*.######")`,
six decimal places, so on iteration 2 it emits `0.666667`. This is confirmed on
disk: DaySim's own run logs in
`scenarios\mtp_2035\output\daysim_run\run_*.log` echo
`ParkAndRideShadowPriceStepSize> 0.666667`.

Cube substitutes `@iter.pnrss@` through Pilot, whose decimal precision for
`@...@` tokens is governed by `VARDECIMAL`. Bentley's Pilot control-statement
reference gives its **default as 5**, minimum 0 and maximum 15, and the deck
never sets it -- `grep -in VARDECIMAL` over all four `.S` files returns
nothing. On that reading Cube writes `0.66667` and the conversion writes
`0.666667`.

`@iter.pnrss@` is the only fractional `@...@` token in the whole deck outside a
`RUN PGM` block: a token inventory of the master script gives 48 distinct
tokens, of which this one appears exactly once and every other Pilot-level
token expands to an integer or a string. So the exposure is one value, on one
feedback iteration.

**What it costs**: 6.67e-7 absolute, about 1.0e-6 relative, on the damping
factor applied to park-and-ride shadow price updates during feedback iteration
2 only. It cannot move an aggregate. It can perturb individual records:
DaySim is a seeded microsimulation, so a shadow price differing in the seventh
digit can flip a marginal discrete choice for a small number of park-and-ride
tours, which makes a record-level comparison against a Cube run non-identical
where it could otherwise have been exact.

**Two honest limits on this finding.** First, `VARDECIMAL`'s documented scope
is "numeric variables passed between Pilot and individual program modules,
using the LOG statement and `@...@` tokens", and the `*echo` here is a Pilot
statement rather than a program module, so applying the default to this
substitution is inference rather than a quoted rule. Second, it could not be
confirmed against data: the delivery contains no Cube-generated
`config.run2.properties` in either scenario zip or in `from_client`, so there
is no observed Cube rendering to compare with. What is certain is that the
conversion truncates at six decimals and that six is not Pilot's documented
default.

**Registered?**: no.

**Suggested fix**: render it the way Cube does rather than the way GISDK
defaults to, `Format(fb.PNRStepSize, "*.#####")`, and register the residual
as a substitution with the VARDECIMAL evidence attached. If the five-decimal
reading is judged too uncertain to act on, the alternative is to register it
as an open question with the measured magnitude, which is what the project's
own conventions call for when a difference cannot be settled from the
delivery.

### F3 [NOTE] The three raw population path overrides are a GISDK-only addition with no register entry

**Cube**: appends nothing of the kind. The delivered configs name the raw files
with the catalog-year prefix and expect them beside the run folder:

```
RawParcelPath=.\2035_raw_parcel_pnr.txt
RawHouseholdPath=.\2035_raw_household.txt
RawPersonPath=.\2035_raw_person.txt
```

**GISDK** (`DaySim.rsc` lines 415-425):

```gisdk
Macro "DaySim Raw Paths" (Args)
    ...
    Return({"RawParcelPath=" + Args.RawParcelPNR,
            "RawHouseholdPath=" + Args.RawHouseholds,
            "RawPersonPath=" + Args.RawPersons})
endMacro
```

**What differs**: the converted model drops Cube's `?` year prefix and
addresses every file through `Args`, so it overrides the three keys instead of
renaming the files. Confirmed in the generated configs: both
`config.run1.properties` and `config.run2.properties` carry absolute paths at
lines 27, 33 and 38, replaced in place rather than appended.

**What it costs**: nothing, and this is provable rather than asserted. The two
files that come from the input tree are byte-identical to the delivery's:
`raw_household.txt` md5 `309cc0f293d4e53af527f8d620b47040` matches
`2035_raw_household.txt`, and `raw_person.txt` md5
`b7c0504b416135d5887ddba4f8287138` matches `2035_raw_person.txt`. The third,
`raw_parcel_pnr.txt`, is written into the run folder by Initialization step 3,
which is where Cube's step 3 writes its own.

**Registered?**: no. The file's own comment block at lines 332-352 explains it
thoroughly, but it carries no id, so it does not appear in `UPGRADES.md` and
therefore does not reach `errors_left_unfixed.md`. Since it is proven unable to
alter a number it belongs in `UPGRADES.md` as a `U-` entry, not in the defect
register.

**Suggested fix**: open `U-18` (the next free id per the handoff) covering the
raw-path override, citing the two md5 matches as the evidence that it is
content-neutral.

### F4 [NOTE] The file header contradicts itself on the launch count

**GISDK** (`DaySim.rsc` lines 9-11):

```
// what it does is: build two config files by APPENDING lines to the delivered
// ones, launch `daysim -c <config>` five times on the first feedback
// iteration and once on the others, and shuffle shadow-price files between
```

**What differs**: five is the work/school count. The total on iteration 1 is
six, because the trips run is a sixth launch. The same file says so twice
elsewhere -- line 234, "five of the six DaySim runs on iteration 1 are wkscloc
runs", and the parameter description at `sacsim23.parameters` line 43, "six
DaySim invocations with the trips run" -- and the run folder confirms six
output/error log pairs for iteration 1. The header also says the configs are
built "by APPENDING lines", which its own section at lines 33-54 spends twenty
lines correcting.

**What it costs**: nothing numeric. It is the first thing a reader of this file
sees and it disagrees with the rest of the file.

**Registered?**: n/a.

**Suggested fix**: "launch `daysim -c <config>` six times on the first feedback
iteration and once on the others", and "build two config files by OVERRIDING
keys in the delivered ones".

### F5 [NOTE] `DaySim Launch` archives `last-run.log` for all six invocations where Cube archives it for four

**Cube**: three copy sites, only one of them live.

```
1798       ;*copy ..\daysim\last-run.log last-run.wkscloc0.@iter.i@.log
1807           *copy ..\daysim\last-run.log last-run.wkscloc@spiter@.@iter.i@.log
1831   ;*copy ..\daysim\last-run.log last-run.trips.@iter.i@.log
```

**GISDK** (`DaySim.rsc` lines 520-524), inside `DaySim Launch`, which every
invocation goes through:

```gisdk
    if GetFileInfo(Args.DaySimLog) <> null
        then CopyFile(Args.DaySimLog, run_dir + "\\last-run." + stamp + ".log")
```

**What differs**: Cube archives the log for `spiter` 1 through 4 only; the
copies for the raw-conversion run and the trips run are commented out. Putting
the copy inside `DaySim Launch` applies it to all six.

**What it costs**: nothing today. I-29 establishes that the delivered engine
never writes `last-run.log`, and the run folder confirms it -- there is no
`last-run.*.log` there, only the engine's own `run_<date>_<time>.log` files. If
`Args.DaySimLog` is ever repointed at a real file, as I-29's own closing note
suggests, this would immediately produce two archives Cube does not.

**Registered?**: partially. I-29 cites line 1807 correctly but does not record
that the other two sites are commented out, nor that the converted placement
covers all six.

**Suggested fix**: add a sentence to I-29 recording the three-site / one-live
split and that the conversion covers all six, so that repointing
`Args.DaySimLog` later does not silently introduce a divergence.

### F6 [NOTE] The shadow-price seed file moved from the run folder to the input tree

**Cube** (line 1789): `FilesExist('shadow_prices_start.txt')` resolves against
the run folder, which is Cube's current directory.

**GISDK**: `Args.ShadowPricesStart` is
`%InputFolder%\daysim\shadow_prices_start.txt` (`sacsim23.parameters` line
323).

**What differs**: the location the seed would be read from. In the converted
model the run folder is an OUTPUT folder that the model creates, so a
hand-supplied seed cannot live there and the input tree is the correct home for
it.

**What it costs**: nothing. I-16 establishes the file does not exist anywhere
in the delivery, so the else branch is the live one in both.

**Registered?**: I-16 covers the mechanism but does not record the move.

**Suggested fix**: one sentence in I-16 noting the new location, so that anyone
who later wants to use the seed knows where to put it.

### F7 [NOTE] `timelog.begindaysim.iter<N>.txt` is not written, and this is systemic across the conversion

**Cube** (line 1782):

```
   *echo Begin Daysim Iter @iter.i@>timelog.begindaysim.iter@iter.i@.txt
```

**GISDK**: no counterpart.

**What differs**: the deck writes 14 such markers plus a `*dir timelog*.txt /od
> alltimelogs.txt` roll-up at line 5131, which is how the modeller reads
per-step wall-clock timing off the file timestamps. `grep -rn timelog` over
`converted_model\src\*.rsc`, `DEFECT_REGISTER.md` and `UPGRADES.md` returns
nothing, so none of the 15 sites is reproduced and none is registered.

**What it costs**: no number. Nothing reads the markers except the roll-up,
and TransCAD's own log timestamps every step, so the information is available
by another route.

**Registered?**: no.

**Suggested fix**: this is not a DaySim.rsc decision and should not be fixed
here. It wants one register entry covering all 15 sites at once -- an `I-`
entry, since the mechanism is a timing instrument that produces no model
output. Raising it here because the review of this file is where it surfaced.

### F8 [NOTE] `park_and_ride_shadow_prices_save.txt` is written and read by nothing

**Cube** (line 1812): writes it. `grep -in shadow_prices_save` over all four
`.S` files shows `shadow_prices_save.txt` read back at line 1835 and
`park_and_ride_shadow_prices_save.txt` read nowhere. Neither delivered config
references it.

**GISDK** (`DaySim.rsc` line 255): `CopyFile(pnr_sp,
Args.PNRShadowPricesSave)`, reproduced faithfully, and `DaySim Trips` restores
only the non-PNR save, which is also what Cube does.

**What it costs**: nothing. The conversion is correct; the source mechanism is
inert.

**Registered?**: no. I-15 covers the restore that never fires but not the save
that is never read.

**Suggested fix**: fold a sentence into I-15 rather than opening a new id.

### F9 [NOTE] Two `CopyFile` calls are unguarded where Cube's `*copy` fails softly

**Cube** (lines 1812 and 1839): `*copy` of a missing source prints a DOS error
and Pilot continues.

**GISDK** (`DaySim.rsc` lines 255 and 294):

```gisdk
    CopyFile(pnr_sp, Args.PNRShadowPricesSave)
```

```gisdk
    CopyFile(Args.PNRShadowPrices,
             run_dir + "\\park_and_ride_shadow_prices" + String(Args.Iteration) + ".txt")
```

**What differs**: `CopyFile` is documented to raise `NotFound` when the source
does not exist, so where Cube would continue the conversion would abort the
model.

**What it costs**: nothing observed. `working\park_and_ride_shadow_prices.txt`
exists after the completed 2035 run and all three per-iteration archives were
written, so the file is produced even though the work/school config has every
tour-mode model switched off. The exposure is a hypothetical engine or config
in which no park-and-ride shadow prices are produced.

**Registered?**: no.

**Suggested fix**: none required. If it is touched at all, match the guarded
form already used at line 218, since neither destination is read by anything
downstream and aborting the model over them is disproportionate.

### F10 [NOTE] `Args.ShadowPriceIters` above 4 resolves to a null destination

**GISDK** (`DaySim.rsc` lines 249-252):

```gisdk
    for spiter = 1 to Args.ShadowPriceIters do
        RunMacro("DaySim Launch", Args, config, "wkscloc" + String(spiter))
        CopyFile(sp, Args.("ShadowPricesIter" + String(spiter)))
    end
```

**What differs**: `sacsim23.parameters` declares `ShadowPricesIter0` through
`ShadowPricesIter4` only. At the default of 4 this is exact. Raising
`Args.ShadowPriceIters` to 5 makes `Args.("ShadowPricesIter5")` null and
`CopyFile` is handed a null destination on the fifth pass, after that pass has
already cost a full DaySim run.

**What it costs**: nothing at the default, which is Cube's value. U-15 only
warns against lowering the parameter, not raising it.

**Registered?**: U-15 covers the parameter but not this bound.

**Suggested fix**: either throw at the top of `DaySim Shadow Prices` when
`Args.ShadowPriceIters > 4`, naming the missing parameter, or add a sentence to
U-15 recording that 4 is the upper bound as well as the intended value.

### F11 [NOTE] `DaySim Check Layout` does not check the two raw files it now points DaySim at

**GISDK** (`DaySim.rsc` lines 194-199):

```gisdk
    for f in {Args.DaySimExe, Args.DaySimConfigWksLoc, Args.DaySimConfigTrips,
              Args.SkimRoster, Args.RosterCombinations, Args.TAZIndexes,
              Args.RawParcelPNR, Args.PNRNodes} do
        if GetFileInfo(f) = null
            then Throw("DaySim: required input not found: " + f)
    end
```

**What differs**: `Args.RawHouseholds` and `Args.RawPersons` are not in the
list, although F3's override is what points DaySim at them. `DaySim Raw Paths`
checks only that the Args entries are non-null, not that the files exist.

**What it costs**: nothing to a number. It costs the diagnostic the macro
exists to provide: the file's own comment says the check is there "because
DaySim's own failure for a missing input is a .NET exception in a console
window that TransCAD does not surface", and these two inputs are outside it.

**Registered?**: no.

**Suggested fix**: add both to the loop.

### F12 [NOTE] Two comment blocks are detached from the macros they document

**GISDK**: the block at lines 301-331 documents `DaySim Write Config`, which is
at line 428. The block at lines 332-352 documents `DaySim Raw Paths`, which is
at line 415. Between them sits the block at lines 353-375 documenting `DaySim
Stage Roster` at line 376, which is correctly placed. So three consecutive
comment blocks are followed by one macro, and the other two macros appear
seventy lines later with nothing above them.

**What it costs**: nothing. Reported because this file's comments carry the
measured evidence for the duplicate-key behaviour and the seam contract, which
makes them load-bearing documentation rather than decoration, and a reader
arriving at `Macro "DaySim Write Config"` at line 428 sees no explanation
above it.

**Registered?**: n/a.

**Suggested fix**: move lines 301-331 and 332-352 down to sit directly above
their macros.

## What was checked and found clean

- **`= null` accumulator trap**: 22 null tests, none on a Vector. No
  accumulator in this file.
- **`AddFields`**: none.
- **Inclusive ranges**: none in 1777-1844. The region has no `RUN PGM` block
  and no membership test.
- **`RECO` bare names**: not applicable, no `FILEO`.
- **Loop structure**: `loop spiter=1,4` is the only loop and its bound and body
  order match.
- **Retired or retracted entries**: none of I-02, I-15, I-16, I-29, U-15, S-18,
  S-21 or S-27 is retired, retracted or narrowed. All are REPRODUCED or INERT
  and all describe the code accurately.
- **Register accuracy**: every claim checked held. I-15's `iter.s = 1` on all
  three iterations, I-16's absence of the seed file, I-29's absent
  `last-run.log` (no `last-run.*.log` in the run folder), U-15's
  `HouseholdSamplingRateOneInX=1` and `HouseholdSamplingStartWithY=1` at
  wkscloc config lines 350-351, and S-27's staged-versus-computed precedence
  and logging. I-02's "three times" counts the three textual `*daysim`
  invocations in the deck rather than the six runs one iteration performs,
  which matches the phrasing used in `CLAUDE.md` and is not an error.
