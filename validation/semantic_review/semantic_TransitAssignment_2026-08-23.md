# Semantic review -- TransitAssignment.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 4547-4779 (steps 61, 62, 63)
Reviewed 2026-08-23. Register ids already covering this file: D-02, I-04, I-05,
S-11, S-29, S-30, S-31, S-32, U-16, U-18.

## Verdict

**0 ERRORs, 5 WARNINGs, 4 NOTEs.** The file faithfully reproduces its three
Cube blocks. Both of the load-bearing claims the review was asked to test hold
and both are now confirmed twice over, once by reading and once against the
on-disk outputs of the `mtp_2035` run:

- **Claim 1 holds.** Cube steps 61 and 62 differ from steps 10 and 11 by their
  `MSG=` string and by nothing else. A whitespace-normalised diff of the two
  `RUN PGM` regions returns exactly one changed line per pair. Delegating to
  `TS Link Times` and `TS Build Network` is therefore correct, not merely
  convenient.
- **Claim 2 holds. There is no off-by-one.** The class-to-core pairing matches
  `tripsij[1..4]` against `FACTORI[1..4]` exactly, and the produced summary
  table carries the pairing as data: `onlyloc`<-`loc`, `mustlrt`<-`lrt`,
  `mustcom`<-`prem`, `walk`<-`allpath`.

The per-period headway selection is exact on all five periods, verified against
the route system: every route with `Headway<p> > 0` appears in period `p`'s
table, no route appears that should not, and the `HEADWAY` column matches
`Headway<p>` on all 33,025 rows across the five periods with zero mismatches.

The two GENERATE blocks reach the pathfinder in full: the walk cost, both cost
caps, the access-leg count cap and the `EXCLUDELINK` test are all transcribed,
in `dataprep\tnw2_prepare.rsc` for the link-level halves and in
`Model Transit Pathfinder`'s `TimeGlobals` and `AccessControl` for the caps.
One GENERATE keyword does not carry and is not registered (F6).

The `trans.link` table matches Bentley's documented `LINKO ... ONOFFS=Y` field
list column for column on everything that can carry. What is only partly
reproduced is `BYCLASS=Y` (F1), and the register's justification for that is
contradicted by Bentley's own text.

Nothing in the file drops a term, swaps a sign, mistranslates a membership
test, or silently corrects a Cube defect. The five warnings are a partial
output reproduction, a substitution whose magnitude the register does not
state, a misreading of one Cube keyword that reached both the register and the
file header, and two internal inconsistencies between the file's comments and
its own code.

## Block-by-block

### 4547-4562 -- `MSG='Final transit background network prep step 1'` (step 61) -> folded away

**What the Cube block computes.** One `RUN PGM=NETWORK` over `?_base.net` that
writes `templink.dbf` with `a, b, distance, fftime_r, capclass`. `fftime_r` is
`distance * 20` (3 mph) unless the coded speed is positive, in which case it is
`distance * 60 / speed`. The table exists only so step 62 can read it back with
A and B renamed to each other, giving every base link a reverse-direction
free-flow time.

**What the macro does.** Nothing, deliberately. `TransitAssignment` line 143
calls `TS TimeFac Fields` and goes straight to `TS Link Times`.

**Agree.** `dataprep\geo2_build.rsc` made every transit link two-way as
`Dir = 0`, so there is no reverse-direction table to construct; the reverse
free-flow time is computed in place inside `TS Link Times` (lines 476-485),
using `Args.TransitReverseSpeed = 3.0` for Cube's `distance*20`. U-16 records
the retirement of `Args.TempLinkTable` for exactly this reason. The 3 mph
constant, the 15 mph floor, the 999 dead-link threshold and the five reverse
factors are all present as parameters (lines 79-84 of `sacsim23.parameters`).

### 4570-4677 -- `MSG='Final transit background network prep step 2'` (step 62) -> `TS Link Times` + `TS Build Network`

**Diff against step 11 (lines 957-1065), performed in full.** Raw diff of the
two regions returns: the `MSG=` line; an indentation change on the John Gibb
comment block and the ten lines under it (tabs plus two spaces against tabs
plus four); and, outside the `ENDRUN`, one commented-out
`;*cluster sacsimsub 1,2,3,4 starthide exit`. Whitespace-normalised and
blank-stripped, the only difference inside the `RUN PGM` is the `MSG=` string.

Every substantive element is identical: `neti[1..5]` in the same order,
`linki[6..10]` with the same `rename` and `rev` clauses, `merge record=true`,
the same `fftime` derivation, the same 0.35/0.65 and 0.85/0.15 John Gibb
weights, the same five reverse factors 1.2/1.1/1.2/1.05/1.0, the same distance
chain including the 0.10-mile park-and-ride cap and the 5280 straight-line
fallback, the same `distance*4` floor guarded on `time_1 >= 999`, the same
`transit_links.csv` speed override placed last, and the same fifteen-name
`neto ... exclude=` list.

**Agree.** The claim in the file header is correct, and the call-through is the
right expression of it.

**Why the rebuild is not redundant.** Cube rebuilds `transitbackground.net`
here because `neti[1..5]` now hold the post-loop assignment's congested times;
`TS Link Times` reads `Args.Links`'s `AB_<hper>_TIME` / `BA_<hper>_TIME`, which
after the feedback loop are those same final times. `Args.transitPeriodNet`
maps am4->h07, md6->md5, pm3->h15, ev2->ev2, ni9->n11, which is Cube's
`li.1..li.5` order exactly.

### 4682-4779 -- `loop p=1,6` and `run pgm=public transport msg='transit assignment'` (step 63) -> `TA Assign Class` + `TA Link Flows` + `TA On Offs` + `TA Walk Flows`

**What the Cube block computes.** For each of five periods it runs one
`PGM=PUBLIC TRANSPORT` carrying four user classes. The network is
`transitbackground.net`; the impedance is `TRANTIME = (li.@trper@time)`, one of
the five per-period time fields; `HDWAYPERIOD = @p@` selects which of the
line's coded headways is in force; `FARE=T` turns fares on. Four `FACTORI`
files supply the four classes' path restrictions and four `tripsij` entries
name their demand cores. `PHASE=DATAPREP` codes two `GENERATE` blocks that
build the walk legs. Five files come out: a `.prn` report, a loaded `.net`, a
line-load text file, four route-set files that all name one path, and
`trans.link.<trper>.dbf` under `onoffs=Y, BYCLASS=Y`.

The loop runs `p=1,6` with `IF (p = 1-5)` guarding the real work; `p=6` sets
only `pid=3` and carries a `Wait4Files`.

**The period ordering, which differs from the skim block and does not matter.**
Step 12's loop runs am4, md6, **ev2, pm3**, ni9 and compensates with a separate
`hdp` variable (`hdp=4` on the ev2 pass, `hdp=3` on the pm3 pass). Step 63's
loop runs am4, md6, **pm3, ev2**, ni9 and uses `HDWAYPERIOD = @p@` directly.
Both resolve to the same pairing: am4->1, md6->2, pm3->3, ev2->4, ni9->5. That
is the mapping `Args.transitPeriods` encodes and the one the code uses.

**What the macros do.** `TransitAssignment` loops the five periods, rebuilds
that period's `.tnw`, then runs `TA Assign Class` once per path class and
`TA Link Flows` once per period.

`TA Assign Class` re-runs `Model Transit Pathfinder` with `Period: p` and
`Class: cls.PFName`, then creates a `Network.PublicTransportAssignment` with
`Method = "PF"`, names all four output tables explicitly, adds the one demand
matrix its class owns, appends a row to the period's summary table, and runs.

`TA Link Flows` reads the four classes' segment flow tables, keys them on
`Route * (maxseq + 1) + StopSequence`, sums the volumes, joins the route
attributes and stop-to-node tags, and writes Cube's `linko` columns.

**Agree, with the differences all registered.** Specifically:

| Cube | here | agree? |
|---|---|---|
| `TRANTIME = (li.@trper@time)` | one `.tnw` per period, `LinkImpedance = "TransitTime"` | yes, U-16 |
| `HDWAYPERIOD = @p@` | `Headway<p>` at build time and at report time | yes, verified on all 33,025 rows |
| `FARE=T` | `Fare({Type: "Flat", ...})` | yes |
| `FACTORI[1..4]` | `Model Transit Class` order, `ModesUsedField` | yes |
| `tripsij[1..4]` | `TA Class Core` via `TD Path Class Cores` | yes, verified below |
| one run, four classes | four PF runs, summed | yes, S-32 |
| access `GENERATE` | `WalkTime`, `WalkOK`, `MaxAccessWalk`, `MaxEgressWalk`, `MaxWalkAccessPaths` | yes |
| transfer `GENERATE` | `WalkTime`, `WalkOK`, `MaxTransferWalk` | yes except `MAXNTLEGS` -- F6 |
| `NTLEGMODE=13` / `12` | `TN_LINKMODE`, one value | yes, I-03 |
| `EXCLUDELINK = (... = 1,6,8,9)` | `WalkOK = 1`, `capclass mod 10` | yes, catalogued at INCLUSIVE_RANGES lines 24 and 101-102 |
| `fromnode=31-2999` | `CentroidFilter "ID >= 31 and ID <= 2999"` | yes |
| `loop p=1,6`, `IF (p = 1-5)` | five periods | yes, I-04 |
| `routeo[1..4]` -> one path | not produced | yes, D-02 / I-05 |
| `REPORTO` | `OutputSummary` table | yes, U-18, but see F3 |
| `NETO` | `TransitLoaded<Per>` | partly, S-30, see F2 |
| `lineo` | not produced | yes, S-30 |
| `linko ... onoffs=Y` | `TransitLinkFlow<Per>` | yes, S-29 / S-31 |
| `linko ... BYCLASS=Y` | `VOL_<class>` only | partly, see F1 |
| `NOROUTEERRS/MSGS=10000` | nothing | see F7 |

**Claim 2, tested three ways.** Cube pairs, at lines 4710-4713 and 4735-4741:

    FACTORI[1] = PTfactor.onlyloc.txt    tripsij[1] = mi.1.loc
    FACTORI[2] = PTfactor.mustlrt.txt    tripsij[2] = mi.1.lrt
    FACTORI[3] = PTfactor.mustcom.txt    tripsij[3] = mi.1.prem
    FACTORI[4] = PTfactor.txt            tripsij[4] = mi.1.allpath

`Model Transit Class` returns, in order, `onlyloc`, `mustlrt`, `mustcom`,
`walk`; `TD Path Class Cores` maps `OnlyLoc`->`loc`, `MustRail`->`lrt`,
`MustComm`->`prem`, `All`->`allpath`; `TA Class Core` joins the two on
`ArgsSuffix` rather than on position, so a reordering of either list cannot
misalign them. The mapping is correct. It is also witnessed on disk: the
`Segment` column of `_summaries\trans.load.am4.bin` records the core each class
actually loaded, and it reads `loc`, `lrt`, `prem`, `allpath` against
`onlyloc`, `mustlrt`, `mustcom`, `walk`. Assigned demand 28,791 / 15,555 /
7,437 / 139.79.

Cube's own matrix, written at deck line 4530, is
`mo=1-4, name=allpath,loc,lrt,prem`, so `mi.1.loc` is core 2 and `mi.1.allpath`
is core 1. `TD Path Class Cores` names the cores rather than indexing them, so
the ordering difference cannot bite.

**The `trans.link` table against Bentley's `ONOFFS=Y` field list.** Bentley
documents, for `LINKO` under `ONOFFS=Y`: MODE, OPERATOR, NAME, LONGNAME, DIST,
TIME, LINKSEQ, HEADWAY, STOPA, STOPB, VOL, ONA, OFFA, ONB, OFFB, REV_xx. The
produced table carries every one of them except LONGNAME, plus A and B (which
the ONOFFS list omits but which the roll-up at deck line 4835 reads, so they
have to be there), plus the `period` column the roll-up would otherwise stamp.
`STOPA = STOPB = 1` is correct: Bentley defines them as "1 if the line stops at
the A-node" and a stop-to-stop segment has a stop at both ends. `SKIP0` is not
coded on the `LINKO` and its default is N, so Cube writes zero-load rows; the
converted table does too -- 166 of am4's 7,139 rows carry `VOL = 0`, and all
322 routes with `Headway1 > 0` are present, including those carrying nobody.

**Two aggregate cross-checks, unprompted and both exact.** Over am4's 7,139
segment rows, `sum(VOL x TIME) = 819,633.7` person-minutes and
`sum(VOL x DIST) = 251,911.6` person-miles. The four class rows of the summary
table give `PersonTimePT` summing to 819,634 and `PersonDistancePT` summing to
251,912. `sum(ONA)` over segments is 66,429.62 and `sum(On)` over the on-off
table is 66,429.62; `sum(OFFB)` and `sum(Off)` likewise. `sum(OFFA)` is 56,586
and `sum(ONB)` is 56,055, both lower, which is the expected signature of a
route's last stop never being an A-node and its first stop never being a
B-node. The per-class `VOL_<class>` columns sum to `VOL` to the last cent.
This is direct evidence for S-29's central claim that the route-level
aggregates survive the per-link to per-segment change.

## Findings

### F1 [WARNING] `BYCLASS=Y` is only partly reproduced, and S-29's stated reason is contradicted by Bentley's own LINKO documentation

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 4724):

```
			fileo linko = trans.link.@trper@.dbf, onoffs=Y,BYCLASS=Y
```

**Bentley** (`references\data\bentley\cube_voyager\public_transport\236_control_statements.md`, `### BYCLASS`):

```
LINKO - BYCLASS - |?| - Optional . Flag indicating whether outputs are summed
by user class in the links file. Possible values:

Y -- Program writes the run totals, summed by user class, and the attributes
used in the run for each user class. User class-specific fields have names
with suffixes, like _1 and _2.
```

**GISDK** (`TransitAssignment.rsc` lines 516-522):

```gisdk
    for c = 1 to n_cls do
        cls = RunMacro("Model Transit Class", c)
        fields = fields + {{FieldName: "VOL_" + cls.PFName, Type: "Real",
                            Decimals: 4,
                            Description: "Cube's BYCLASS=Y: riders of the " +
                                         cls.PFName + " path class"}}
    end
```

**What differs**: two things.

First, `BYCLASS=Y` replicates *the attributes used in the run* per class, not
only the volume. The converted table carries a per-class `VOL_<class>` and
nothing else per class -- no `ONA_k`, `OFFA_k`, `ONB_k`, `OFFB_k`, `HEADWAY_k`.
The on-off table is likewise summed over the four classes, so the per-class
boarding split exists nowhere.

Second, S-29 justifies the invented column names with "which is what Cube's
`BYCLASS=Y` produces under names this conversion chose because **Cube's are not
documented**". Bentley documents the convention in the paragraph quoted above:
the suffix form is `_1`, `_2`. That is a wrong sentence in the register, and by
the brief's rule a wrong register entry is worse than no entry.

There is a consequence one block downstream. Cube's roll-up reads a per-class
suffixed column, indexed by the **period** rather than by a class:

```
4859:			ro.HEADWAY = di.1.HEADWAY_1
4888:			ro.HEADWAY = di.2.HEADWAY_2
4917:			ro.HEADWAY = di.3.HEADWAY_3
4946:			ro.HEADWAY = di.4.HEADWAY_4
4976:			ro.HEADWAY = di.5.HEADWAY_5
```

Whether `HEADWAY_5` exists at all cannot be settled from the deck. The run
codes no `PARAMETERS USERCLASSES` anywhere (verified: the only `USERCLASSES`
token in the whole script is the one on line 4746, and that one is the
`LINEVOLS` subkeyword -- see F3). Bentley's `PARAMETERS USERCLASSES` entry says
"By default, all ten user classes are available in the Public Transport
network", while the `FACTORI` entry says "Each user class that the program
references must have FACTORI keywords defined", and only 1-4 have them. If
Cube emits ten class column sets the read is harmless, because headway is a
line attribute and is identical across classes; if it emits four, `ni9` gets a
missing column and its `HEADWAY` in `trans.link.all` is blank, which would
divide into `revenuhrs = TIME / HEADWAY * duration` in `PP Line Summary`.

The converted chain sidesteps the question entirely: `TA Link Flows` writes one
unsuffixed `HEADWAY` and `PP Line Summary` reads it. Measured, the value is
correct on all 33,025 rows. If Cube's `HEADWAY_5` does not exist, that is a
Cube defect this conversion has silently corrected.

**What it costs**: the per-class ON/OFF columns are unquantified and read by
nothing. The `HEADWAY_5` question is worth one Cube run to settle and is the
only part that can move a delivered number, in `revenuhrs` and `peakload` for
`ni9`.

**Registered?**: partly. S-29 covers the shape of the table and names the four
columns that do not carry, but its reason for the invented names is wrong, and
neither it nor any other entry mentions the per-class attribute replication or
the `HEADWAY_k` read.

**Suggested fix**: correct S-29's sentence to say Cube's names are `_1` to `_4`
(or `_10`) and that this conversion uses `_<classname>` instead. Add a register
entry, or extend S-29, for the per-class attributes that do not carry. Raise
the `HEADWAY_k` read with whoever reviews `PostProcess.rsc`; it belongs to
Cube's step 65 but only this file could produce the column it wants.

### F2 [WARNING] `Args.TransitLoaded<Per>` carries the smallest of the four classes, 0.27 per cent of the period's demand

**Cube** (line 4722):

```
			FILEO NETO = trans.load.@trper@.net 
```

Cube's loaded network holds the whole run: all four user classes, all 51,923
am4 trips.

**GISDK** (`TransitAssignment.rsc` lines 597-608):

```gisdk
    // The aggregate link flows, from the LAST class run. A diagnostic: the
    // per-class tables are not summable here without a second key pass, and
    // the same information in summed form is the VOL column above.
    lastf = RunMacro("TA Class Files", Args, tper,
                     RunMacro("Model Transit Class", n_cls))
    agg_target = Args.("TransitLoaded" + suffix)
```

**What differs**: `Model Transit Class(4)` is `walk`, the `allpath` class, and
on am4 it carries **139.79 trips of 51,923**. The delivered
`output\trans.load.am4.bin` therefore holds `AB_TransitFlow` totalling 6,446
and `BA_TransitFlow` 2,236, against a period whose four classes move 452,801
person-segments; its non-transit flows total 814 against the summed walk
table's 410,995. The file is named `trans.load.am4.bin`, its Args description
reads "the loaded transit network", and it holds 0.27 per cent of the load.

The choice of "the last class" reads as arbitrary-but-equivalent. It is not
equivalent: the last class is by a factor of two hundred the smallest.

**What it costs**: nothing computed. Nothing in the converted model reads
`Args.TransitLoaded<Per>`, and `PP Transit Roll Up` reads
`Args.TransitLinkFlow<Per>` instead, whose `VOL` is the correct four-class sum.
The cost is that a delivered file misrepresents itself by a factor of about
370, and a client reading it as Cube's loaded network would draw wrong
conclusions from it.

**Registered?**: S-30, accurately as far as it goes -- "kept from the LAST
class only, because the four classes' tables are not summable without a second
key pass". It states no magnitude. The row counts do differ by class (am4's
last-class table has 6,938 rows against the walk table's 17,186), so the stated
reason is sound and a positional sum would indeed be wrong.

**Suggested fix**: add the measured share to S-30 so the entry says what the
file actually contains, and change the Args description from "the loaded
transit network" to name the class. If a consumer ever appears, the fix is a
keyed sum on `ID1` across the four tables, which is real work and should not be
done speculatively.

### F3 [WARNING] `REPORT ... USERCLASSES=4` names ONE user class, not four; U-18 and the file header both read it as four

**Cube** (line 4746):

```
			REPORT LINES=T, SORT=name, LINEVOLS=T, STOPSONLY=T, SKIP0=T,USERCLASSES=4
```

**Bentley** (`236_control_statements.md`, `### LINEVOLSUSERCLASSES`):

```
LINE - USERCLASSES - |IV10| - Optional . List of user classes that require
individual passenger loadings reports.
...
Valid values range from 1 to 10. You may specify up to ten user classes. By
default, none are included, and the program produces a single report, summed
over all user classes.
```

`USERCLASSES` on a `REPORT LINES` statement is the `LINEVOLS` subkeyword. The
value `4` is a one-element list naming user class 4, which in this deck is the
`allpath` class. It requests a per-line loadings report for that class in
addition to the default summed report. It is not `PARAMETERS USERCLASSES`, and
the deck codes no `PARAMETERS USERCLASSES` at all.

**GISDK** (`UPGRADES.md`, U-18):

```
Cube's `FILEO REPORTO = trans.load.<trper>.prn` is a formatted text report
governed by the `REPORT LINES=T, SORT=name, LINEVOLS=T, STOPSONLY=T, SKIP0=T,
USERCLASSES=4` statement below it: line volumes, sorted by name, stops only,
zero rows skipped, broken out by the four user classes.
```

and (`TransitAssignment.rsc` lines 307-312):

```gisdk
    // Cube's REPORTO, as a table. The first class of the period replaces the
    // file and the other three append, so one report per period covers all
    // four user classes, which is what Cube's single run produces. U-18.
```

**What differs**: Cube's `.prn` carries one summed line-loadings report plus
one breakout for class 4. The converted `OutputSummary` writes four rows, one
per class, and no summed row. That is more per-class detail than Cube's report
gives and no summed total, which is the opposite arrangement. The mistake is in
the reading of the keyword, and it propagated from the register into the file's
own comment.

**What it costs**: no computed number. U-18's own conclusion ("No value
changes: this is a report format") survives. What is damaged is the register's
credibility on the one Cube keyword it explains in this entry, and the same
missing `PARAMETERS USERCLASSES` is the fact F1's open question turns on.

**Registered?**: U-18, with the wrong reading.

**Suggested fix**: correct U-18's last clause to "with an individual loadings
report for user class 4 in addition to the run total", note that the deck codes
no `PARAMETERS USERCLASSES`, and correct the comment at lines 307-312 to match.

### F4 [WARNING] The pre-run scratch delete drops the `.bin` and leaves the `.DCB`, against the rule the same file states and implements

**GISDK** (`TransitAssignment.rsc` lines 281-284):

```gisdk
    f = RunMacro("TA Class Files", Args, tper, cls)
    for k in {f.Flow, f.Walk, f.OnOff, f.Agg} do
        if GetFileInfo(k) <> null then DeleteFile(k)
    end
```

**GISDK** (`TransitAssignment.rsc` lines 610-619 and 857-869, the same file's
own rule):

```gisdk
    // The per-class scratch, gone. `.DCB` as well as `.bin`: a dictionary
    // left beside a deleted table is read on the next open and supplies a
    // schema that no longer matches.
    ...
            RunMacro("TA Drop Table", k)
```

```gisdk
// Delete a `.bin` and the `.DCB` beside it. A dictionary outliving its data
// file is read on the next open of the same name and supplies a schema the
// new data does not have.
Macro "TA Drop Table" (path)
```

**What differs**: the pre-run cleanup at line 283 is a bare `DeleteFile`. Every
other delete of the same four paths in this file goes through `TA Drop Table`.
A `.DCB` surviving a `.bin` is exactly the failure the file documents, and the
window is real: any run that dies between `TA Assign Class` and `TA Link
Flows` leaves four `.DCB` files behind, and the next run's pre-run delete
removes the `.bin` and keeps them.

**What it costs**: unquantified, and zero on a clean run. On a resumed run
after a crash it is a wrong schema read on a scratch table, which would surface
as a missing-field throw in `TA Link Flows` rather than as a wrong number.

**Registered?**: no.

**Suggested fix**: replace lines 282-284 with the same
`RunMacro("TA Drop Table", k)` loop used at lines 616-618.

### F5 [WARNING] `TA Walk Flows`'s comment claims an `ID1` agreement check the code does not perform, and the sums omit `nz()`

**GISDK** (`TransitAssignment.rsc` lines 784-787, the comment):

```gisdk
// Summed positionally on `ID1`, the link id, after checking that the four
// tables agree on it. They are four runs over the same network, so a
// disagreement means the network changed under them and a positional add
// would be wrong rather than merely misaligned.
```

**GISDK** (`TransitAssignment.rsc` lines 824-833, the code):

```gisdk
        else do
            if m <> n
                then Throw("TA Walk Flows: " + tper + " class " + String(c) +
                           " wrote " + String(m) + " walk rows where class " +
                           "1 wrote " + String(n) + ". The four runs are on " +
                           "the same network and must agree.")
            for nm in cols do
                sums.(nm) = sums.(nm) + d.(nm)
            end
        end
```

**What differs**: the check is on the record COUNT, not on `ID1`. Two tables
with the same row count and a different row order would pass it and be summed
into the wrong links. The comment asserts the stronger check.

Separately, the eight flow columns are summed without `nz()`, alone among the
accumulators in this file -- `TA Link Flows` wraps all eight of its flow-table
reads and `TA On Offs` wraps all ten of its on-off reads. GISDK vector
arithmetic propagates a null, so one null in one class's column nulls that
link in the output. Measured on the delivered `output\trans.walk.am4.bin`: no
nulls in any of the nine columns, and the decomposition checks out
(`AB_NonTransitFlow` 203,910.61 against Access + Xfer + Egress
123,683.09 + 4,866.80 + 75,360.72 = 203,910.61). So the exposure is latent, not
active.

**What it costs**: zero today. `PostProcess` reads the on-off table rather than
the walk flows, for the reason both files state, so nothing in the model
consumes this output at all.

**Registered?**: no.

**Suggested fix**: either make the comment match the code, or make the code
match the comment by comparing the `ID1` vectors (`if VectorStatistic(v_id -
d.ID1, "Sum", ) <> 0` or an explicit elementwise walk). Wrap the eight columns
in `nz()` either way.

### F6 [NOTE] The transfer GENERATE's `MAXNTLEGS=10*3` has no counterpart and no register entry

**Cube** (lines 4766-4773):

```
				GENERATE,
				fromnode=3000-20000, tonode=3000-20000,
				COST=li.distance*15,   ;*60 / 4mph
				MAXCOST[1]=10*10.,   ;(minutes)
				NTLEGMODE=12,   ;temporary; may create another mode
				ONEWAY=F,
				DIRECTION=3,
				MAXNTLEGS=10*3,
				EXCLUDELINK = ((li.capclass-(10.0*int(li.capclass*0.1))) = 1,6,8,9)
```

**GISDK** (`sacsim23.parameters` line 89, where the fact is recorded):

```
    Args.TransitMaxWalkAccessPaths = { "Type": "int", "Value": 5, "Description": "AccessControl({MaxWalkAccessPaths:}). Cube's access GENERATE codes MAXNTLEGS=10*5. The transfer block's MAXNTLEGS=10*3 has no TransCAD analogue at all" }
```

**What differs**: `AccessControl({MaxWalkAccessPaths: 5})` reproduces the access
block's `10*5`. The transfer block's cap of three legs per target mode has no
setter and is simply absent, so a transfer walk is bounded only by
`MaxTransferWalk = 10` minutes.

**What it costs**: unquantified, and in the same direction as S-10's measured
effect on the access side -- more candidate legs than Cube generated, hence a
wider transfer catchment. S-10 measured the access half at 0.828 to 0.983 on
the ratio as the cap tightened from 40 to 5 minutes; the transfer half sits
inside a 10-minute cap already, so the effect is much smaller, but it is not
zero and it has never been measured.

**Registered?**: no. S-10 is explicitly about the access block's `10*5` and
does not mention the transfer block. The only record is the Args description
above, which the client-facing `errors_left_unfixed.md` does not regenerate
from.

**Suggested fix**: extend S-10 with a sentence covering the transfer block, so
the fact survives outside a parameter description.

### F7 [NOTE] `NOROUTEERRS` and `NOROUTEMSGS` appear in neither the code nor the parameters

**Cube** (line 4744):

```
				parameters NOROUTEERRS=10000, NOROUTEMSGS=10000  ;****TEMP high tolerance until P&R zone fixed in Daysim***
```

**GISDK**: nothing. The value 10000 does not appear in `TransitAssignment.rsc`,
in `Utilities.rsc`'s pathfinder, or in `sacsim23.parameters`.

**What differs**: Cube's own comment says the tolerance is raised because
DaySim produces trips from park-and-ride zones the network cannot serve, and
that at the delivered default of 1000 the run would abort. TransCAD's `PF`
assignment has no equivalent abort: unserved demand lands in
`NotAssignedDemand` and the run reports success. Measured on am4:
`NotAssignedDemand` is 0 / 2 / 2 / 0.37 across the four classes against 51,923
trips, so the behaviour is the same in practice.

This is R6.1's constants cross-check finding it: a hardcoded number in the Cube
range that appears nowhere. Every other constant in 4547-4779 does appear --
the 0.35 / 0.65 / 0.85 / 0.15 blend weights, the five reverse factors, 3 mph,
15 mph, 999, 0.10, 5280, 15 min/mile, 40, 10, 5, the `1,6,8,9` list, 31, 2999,
3000, 20000, 12 and 13.

**What it costs**: nothing computed. It is an abort threshold, and the
converted step has no abort to threshold.

**Registered?**: no.

**Suggested fix**: one line in the register under inert mechanisms, recording
that Cube's no-route tolerance has no TransCAD counterpart and that
`NotAssignedDemand` in the summary table is where the same information lands.

### F8 [NOTE] D-02's "Where" names only the skim block's four `routeo` files

**Cube** (lines 4726-4729, the assignment block):

```
				FILEO routeo[1] = tran@trper@.rte, REPORTI=691 REPORTJ=807
				FILEO routeo[2] = tran@trper@.rte, REPORTI=691 REPORTJ=807
				FILEO routeo[3] = tran@trper@.rte, REPORTI=691 REPORTJ=807
				FILEO routeo[4] = tran@trper@.rte, REPORTI=691 REPORTJ=807
```

**GISDK** (`DEFECT_REGISTER.md`, D-02):

```
**Where**: master script, lines 1117-1120 (transit skims). All four user
classes write `routeo[1..4]` to the same path, `tran@trper@.rte`, so at
most one route set survives.
...
**Status**: RETIRED | **Priority**: 3 | **Module**: TransitSkimming.rsc
```

**What differs**: D-02's location and module name both point only at the skim
block. The assignment block has the identical four lines, and this file's
header cites D-02 for them. I-05 does say "`routeo[1..4]` in both PT blocks",
so the fact is recorded; D-02 alone would send a reader to the wrong block.

**What it costs**: nothing. Both entries are retired or inert and the output is
not produced on either side.

**Registered?**: yes, across D-02 and I-05 together.

**Suggested fix**: add "and 4726-4729 (transit assignment)" to D-02's Where
line and name both modules.

### F9 [NOTE] The four-run split is what makes the on-off table single-class, and that is load-bearing for `TA On Offs`

**Bentley/Caliper** (`references\data\concepts\planning\Results_of_Transit_Assignment.md`, Boarding and Alighting Counts):

```
In Pathfinder, if multiple user classes are used, then the above 9 On and Off
volumes will be reported for each of the classes.
```

**GISDK** (`TransitAssignment.rsc` lines 662-664):

```gisdk
    cols = {"On", "Off", "WalkAccessOn", "DirectTransferOn",
            "WalkTransferOn", "DirectTransferOff", "WalkTransferOff",
            "EgressOff"}
```

**What differs**: nothing, and that is the point. `TA On Offs` reads the eight
column names unsuffixed. That is correct only because S-32's split gives each
run exactly one demand matrix and therefore one class, so no suffixing occurs.
Had `PFE` been used with four matrices in one run, these reads would have
silently found nothing or found class 1 only. The dependency is not stated in
S-32, which argues the split on algorithm grounds alone.

Confirmed on disk: `output\trans.onoff.am4.bin` carries `STOP`, `ROUTE`,
`NODE` and the eight columns with no suffixes, 7,461 rows, `sum(On)` and
`sum(Off)` both 66,429.62.

**What it costs**: nothing. It is a constraint that would matter if S-32 were
ever revisited.

**Registered?**: S-32 registers the split, not this consequence of it.

**Suggested fix**: add a sentence to S-32 recording that the single-class run
is also what keeps the on-off and walk-flow column names unsuffixed, so a
future move to `PFE` would have to re-key three readers, not only re-argue the
algorithm.
