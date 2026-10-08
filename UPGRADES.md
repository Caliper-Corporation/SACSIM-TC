# Upgrades -- deliberate conversion changes that do NOT alter numbers

The companion to `DEFECT_REGISTER.md`, and the line between them matters.

- **`DEFECT_REGISTER.md`** holds source behaviour that looks wrong and was
  reproduced anyway, plus the substitutions and inert mechanisms that come
  with reproducing it. Everything in it can change a number.
- **This file** holds changes made on purpose that cannot change a number:
  a file format, an intermediate collapsed away, a work array that has no
  analogue on the target platform.

Both exist so that a difference found during validation has exactly one place
to be explained from. A change recorded in neither is the expensive kind.

Entries are permanent and numbered `U-nn`.

---

## U-23 -- DaySim runs as a Release build of its own source, with speed changes

**Module**: dataprep\daysim1_stage_engine.py, daysim\software\ | **Cube**: the
`daysim` call, three per feedback loop plus five location runs

The delivered `DaySim.exe` is a **Debug** build. Its `DebuggableAttribute` is
`0x107` (DisableOptimizations), it is byte-identical in all three delivery
zips, and a Debug rebuild of RSGInc/DaySim commit `4928c04` (2022-09-30)
reproduces it method for method in IL. In that build the JIT optimizer is off,
and every random draw also updates a diagnostic lock counter shared by all 24
threads, the "Lock counts" block at the end of each DaySim run log.

The staged engine is now a Release build of the `sacog-optimize` branch of
`C:\projects\SACOG\DaySim` (GPLv3): `4928c04` plus changes that remove
per-call reflection, precompute the day-pattern model's term lists, index the
destination sampler's loops, interleave each OMX file's skims per cell, and
read OMX chunks directly with parallel inflate. `ENGINE_BUILD.txt` beside
`DaySim.exe` names the commit.

**No value changes.** Every change was gated on `base_2020`'s frozen DaySim
inputs, full population: all six output files hold the same rows, and all 30
checksums DaySim prints at the end of its log agree (`sacog\bench.py` in the
DaySim repository). Row order in the output files is not reproduced, and was
never stable: the writer emits households in thread order, so two runs of the
delivered binary differ the same way.

**Speed**, one DaySim invocation on `base_2020`, full population: trips run
2245 s -> 706 s (3.2x); work/school-location run 626 s -> about 250 s.

**A new runtime dependency**: `hdf5.dll` (HDF5 1.10.6) for the OMX chunk
index, which needs the Visual C++ 2015 or later x64 runtime. Without it DaySim
reads skims the original way, slower, and says so once in its run log.

---

## U-22 -- One matrix index convention, not two

**Module**: Initialization.rsc, HighwaySkimming.rsc, HighwayAssignment.rsc,
validation\omx_seam_probe.rsc | **Cube**: n/a

The model wrote matrices under two conventions. `Model New Matrix` in
`Utilities.rsc` names its indices `Origin` / `Destination`, and sixteen call
sites across five step files use it. Three explicit `CreateFromArrays` calls
named theirs `RowZoneIndex` / `ColumnZoneIndex`: `Init MSA Matrices` and two in
`HighwaySkimming.rsc`. The three are renamed to match the sixteen.

**No value changes.** An index name is a label on a dimension; the row and
column ID arrays, the cores and every number in them are untouched.

**Why it was worth doing rather than leaving.** Naming an index that does not
exist is not reported as a missing name. The currency fails to resolve and
TransCAD answers `MMA: Incorrect Definition for option Value 'OD Matrix
Currency'`, which names the currency and not which of its four parts is wrong.
`Init MSA Matrices` seeds the demand matrix that `HA Run Assignment` reads, so
the two conventions met at exactly the seam where the error is least legible.

**The assertion in `HA Run Assignment` stays**, and changes job: it was
reconciling two conventions and is now a regression guard on the one. It is
cheap and the failure it catches is silent.

**Timing was the constraint, and it is why this waited.** A rename cannot land
mid-loop: iteration 2 reads the matrices iteration 1 wrote, so renaming
between them breaks the feedback. It went in immediately after `mtp_2050`
finished, with no scenario mid-run.

**A matrix written before this carries the old names.** A bounded re-entry such
as `run_iteration.rsc` against a pre-2026-08-28 output tree will fire the
assertion. That is intended -- the alternative is an unresolvable currency --
and the fix is a full re-run of that scenario. The throw message says so.

## U-21 -- The estimated parameters leave the scenario folders

**Module**: sacsim23.parameters, Initialization.rsc, dataprep | **Cube**: n/a

Nine files moved from `scenarios\<name>\input\tables\` -- three copies each --
to `converted_model\parameters\`, one copy, reached through the new
`Args.ParametersFolder`:

    sacfftpp.txt   todfactors.txt   airportsurvey.dbf   airport_mc_coef.bin
    PTsystem.txt   PTfactor.txt     PTfactor.onlyloc.txt
    PTfactor.mustlrt.txt            PTfactor.mustcom.txt

All nine were byte-identical in all three scenarios before the move, verified
file by file, so no value changes and no step reads anything different. That
is what makes this an upgrade rather than a register entry.

**Why it is not a storage decision.** Every one of these is estimated: friction
factors fitted on a 2000 household survey, airport mode-choice coefficients,
observed time-of-day shares, the transit path weights, and the wait curves
whose header derives them from an out-of-vehicle-time coefficient of -0.06.
A scenario is not entitled to a different set. Two scenarios that disagree
about an estimated relationship are not comparable, and the model then
measures the analyst rather than the policy. Storing them once is the weak
half of preventing that; the path shape is the other half. `%ParametersFolder%`
resolves off `%Base Folder%` and contains no scenario token, so a scenario
overlay cannot repoint one without editing `.parameters` -- an edit that shows
up in a diff, where a folder full of quietly diverged copies does not.

**What did NOT move, and why the obvious test is the wrong one.** `PTfare.txt`,
`tolls.csv`, `RAD_UserFee.csv`, `transit_lanes.csv` and `TAZ21.dbf` are
byte-identical across the three delivered scenarios too, and all five stayed
per-scenario. Byte-identity is a fact about a sample of size three: it records
what SACOG happened not to vary, not what an agency may vary. A fare policy, a
toll schedule, a district user fee, a transit lane and a district boundary are
all policy levers, and testing one is as legitimate a scenario as testing a
rail line.

`todfactors.txt` is the one judgement call. Observed shares are not estimated
in the logit sense and a peak-spreading scenario is a real reason to vary
them. It is shared by decision, so that varying it is deliberate and visible.

**The two files that straddle the boundary are already split.** `PTfactor*.txt`
carries the estimated weights and then the `XWAITCURVE` pulse-node list, which
names timed-transfer stations by network node and is scenario infrastructure;
Cube forced the two together and the file's own comment says so. The pulse
nodes were extracted on import to `xferwait_@trper@.bin`, which stayed a
scenario input. `PTsystem.txt` is the same: estimated wait curves plus a
structural mode and operator registry, with the scenario-varying half reaching
the run through `mode_table.bin` and `mode_transfer.bin`. Neither PT source
file is opened by a model step; both are read by dataprep to BUILD the
scenario-tier tables. The tier is a property of a row, not of a file.

**`Init Stamp Parameters`** is new and runs second in `Initialization`, after
the folder check. It writes `_summaries\parameter_stamp.txt` naming each of
the nine files with its size in bytes and its modified time, so every run
records which set produced its numbers. A missing file throws rather than
warning. It is size and mtime and NOT a digest, and the limit is stated in the
code: an edit preserving both would pass. Nothing in GISDK computes a digest
and shelling out for one would break the rule that this model runs on GISDK
and DaySim alone. It catches the accidental case, which is the one that
happened -- D-40 was a stale file read silently for ten days.

`GetFileInfo` returns NINE positional items on TransCAD 10.0 build 40755,
measured 2026-08-26 against a published description that says eight: [6] is
the size as a double and [9] the modified time as a DateTime.

**Dataprep follows.** `tables1_stage_inputs.py` gained an `ESTIMATED` list
staged once into `parameters\`, and `airport1_coefficients.py` writes one file
there instead of one per scenario and no longer takes a scenario argument.
`scenarios.py` gained `PARAMS_DIR` so the folder has one definition on the
Python side, matching `Args.ParametersFolder` on the GISDK side.

**Not done here, deliberately.** The parcel file's geography is byte-identical
across all 830,280 rows of all three scenarios and belongs to a shared tier;
columns 25-102 are cached derivations, 77% of 465 MB, and belong in the run.
Both are held until `base_2020` is signed off against chapter 11, because
recomputing what DaySim consumes would add a residual to the middle of the two
the conversion is already chasing. That is an ordering decision, not a
disagreement.

## U-20 -- The light-rail station summary becomes a named table

**Module**: PostProcess.rsc | **Cube**: step 66, lines 5118-5122

Cube writes the station summary with `print file=`:

```
loop s=1, @matrix.maxnode@
    if (n_lrt[s] >= 1) print file=sta_summary.txt, form=(12),
        list=s(6), n_ons[s], n_offs[s], n_acc[s], n_egr[s],
             n_bd_busx[s], n_al_busx[s]
endloop
```

a fixed-width text file with one row per light-rail station node and no
header, addressed by column position by whatever reads it. Nothing in the
deck does.

It is written as a table with named fields instead -- `node`, `n_ons`,
`n_offs`, `n_acc`, `n_egr`, `n_bd_busx`, `n_al_busx` -- keeping Cube's own
names and Cube's own column order. Same rows, same values, same selection
(`n_lrt >= 1`, which is any node at either end of a mode-1 route segment).
`Args.StationSummary`.

This is U-04's case with the reader already absent, the same as U-07 and U-09.

Measured on `mtp_2035` iteration 3: 63 station nodes.

## U-19 -- The daily link report is written once, not twice

**Module**: PostProcess.rsc | **Cube**: `sacsim23 DayNet vmt_new.s`, lines
12-17

Cube writes its computed daily link fields TWICE from one block:

```
fileo neto=?day_ghg.net exclude=bike,tollda,tollse,tolls3,prevvol,...
      linko=?daynet_vmt.dbf format=dbf exclude=bike,tollda,tolls2,tolls3,...
```

The two exclusion lists are the same list bar one entry, which is a typo
(D-28), so the two files carry the same content in two formats. Only the
table is produced here.

**Why this is an upgrade and not a substitution**: the CONTENT is unchanged
and complete. What cannot be reproduced is the FORMAT of the second copy, and
that is registered separately as S-33, because a Cube `.net` and a TransCAD
`.net` are different objects and a reader that wanted the first is not served
by the second.

`Args.DailyNet` is retired.

## U-18 -- Cube's transit assignment report becomes a native summary table

**Module**: TransitAssignment.rsc | **Cube**: step 63, line 4732

Cube's `FILEO REPORTO = trans.load.<trper>.prn` is a formatted text report
governed by the `REPORT LINES=T, SORT=name, LINEVOLS=T, STOPSONLY=T, SKIP0=T,
USERCLASSES=4` statement below it: line volumes, sorted by name, stops only,
zero rows skipped, with an individual loadings report for USER CLASS 4 in
addition to the run total.

**CORRECTED 2026-08-23, same day this entry was written.** It first read
"broken out by the four user classes". `USERCLASSES` on a `REPORT LINES`
statement is the `LINEVOLS` subkeyword, and Bentley defines it as a "List of
user classes that require individual passenger loadings reports ... By
default, none are included, and the program produces a single report, summed
over all user classes". The value `4` is therefore a one-element list naming
class 4, not a count. **The deck codes no `PARAMETERS USERCLASSES` anywhere**;
the only `USERCLASSES` token in the whole script is this one.

So Cube's `.prn` carries one summed report plus one breakout for class 4,
where the converted table carries four per-class rows and no summed row. That
is the opposite arrangement, and the conclusion below is unaffected only
because neither is read by anything.

TransCAD's assignment object has `OutputSummary({FileName:, Description:})`,
which writes a per-run summary TABLE. It is used instead, at
`Args.TransitReport<TrPer>`, with `DeleteExisting` true on the first of the
period's four class runs and false on the other three -- so one file per
period carries all four classes, which is what Cube's single four-class run
produces.

The table carries more than Cube's report and less: it has no per-line volume
breakdown, and it has `AssignedDemand`, `NotAssignedDemand`,
`PersonDistancePT`, `PersonDistanceWalk`, `PersonTimePT`, `PersonTimeWalk` and
`MaxRidership` per class, which Cube's report does not.

**The per-line volumes are not lost.** They are `line_summary` in
`PostProcess`, at a finer grain than the report gave them, and the
`trans.link.<trper>.bin` the same step writes has one row per route segment.

**No value changes**: this is a report format. What it settles is the shape of
the file, and the numbers in it are read from the same run that writes the
flows.

Measured on `mtp_2035` iteration 3, `am4`: assigned demand 28,791 / 15,555 /
7,437 / 139.79 across the four classes against a demand of 28,791 / 15,557 /
7,439 / 140.16, so four trips in fifty-two thousand reached no path.


## U-17 -- The bike network's three intermediate files collapse into two calls

**Module**: BikeAndDailyVolume.rsc | **Cube**: steps 13, 14 and 14b,
lines 1239-1414

Cube writes three intermediate files to build one bike network, and all three
exist to work around limits the converted model does not have.

**`temp.net`.** Step 13 sums four periods' volumes into `dyv` and writes a
whole network to carry the running total; step 14 reads it back and adds the
other five. The split is there because one `RUN PGM=NETWORK` can only read so
many `NETI` files. U-01 leaves one working link database carrying all nine
periods as fields, so the sum is one expression over nine field pairs and
there is no intermediate to write. `Args.DailyVolumeNet` is retired.

**`bike07l.dbf` and `bike07n.dbf`.** Step 14 ends by deleting every link whose
`capclass mod 10` is 1, 6, 8 or 9 and dumping the survivors to a link table
and a node table; step 14b builds `bike07.net` from that pair. That is Cube's
way of getting a network with links removed. `Network.Create` takes a
`Filter`, so the exclusion is a query and the network is built in one call
from the link layer directly. `Args.BikeLinkTable` and `Args.BikeNodeTable`
are retired.

**No value changes.** The same links are excluded by the same test, the same
nine periods are summed, and the network the skim runs on carries the same
attributes. What changes is that three files stop existing.

Two things are deliberately NOT collapsed with them, because they are not
plumbing:

- The two-stage accumulation is a Cube file limit; the two-stage CLAMP inside
  the distance factor is not. `distfac = 0`, then a formula above 10,000
  vehicles, then a ceiling, then a floor: the floor is what a quiet link
  actually gets, and folding the three statements into one expression loses
  it. Transcribed as written.
- `comp tsva=100` writes a constant into the link table this upgrade removes.
  It is registered as inert (I-28) rather than quietly dropped with the file,
  because "the file went away" and "nothing read the field" are different
  facts and only the second one is a reason.

## U-16 -- One transit background network becomes five, one per period

**Module**: TransitSkimming.rsc | **Cube**: step 11, lines 957-1065

Cube builds ONE `transitbackground.net` carrying all five transit periods'
link times as five separate fields -- `am4time`, `md6time`, `pm3time`,
`ev2time`, `ni9time` -- and step 12 selects one of them per skim run with

    PARAMETERS TRANTIME = (li.@trper@time)

A TransCAD `.tnw` cannot do that. `Network.CreatePublic` bakes its link
attribute VALUES into the network file at build time, and the pathfinder's
`LinkImpedance` names one attribute, so the period has to be chosen before
the build rather than after it. There is one network per period:
`Args.TransitNet@TrPer@`, five files under `%NetworkFolder%`.

The `RouteFilter` follows the same split. Cube expresses "this route runs in
this period" as `HDWAYPERIOD = @hdp@`, reading one of the line's five coded
headways; here a route enters a period's network only if its `Headway<n>` is
above zero, which is the same test made at build time instead of at run time.

**No value changes.** The five networks carry exactly the five columns Cube's
one network carries, and each skim reads the same period's times either way.
What changes is when the selection happens.

Two consequences worth knowing, neither of them a number:

- **Five builds per feedback iteration instead of one.** Cube rebuilds its
  single network once per pass; this rebuilds five.
- **`Args.TransitBackgroundNet` and `Args.TempLinkTable` are retired.** The
  first is replaced by the family above. The second was Cube's device for
  making the network two-way -- step 10 dumps every base link to
  `templink.dbf` and step 11 reads it back with A and B swapped -- and
  `dataprep\geo2_build.rsc` reproduced that as `Dir = 0` on every link, which
  is the same topology without the intermediate table.

## U-15 -- The household sample rate and the shadow-price pass count become parameters

**Module**: Utilities.rsc, DaySim.rsc | **Cube**: lines 629-648, 1789-1839

Cube carries a household sampling rate as loop variables, `iter.s` (the rate
as 1-in-X) and `iter.m` (the start offset), and sets both to 1 on every
iteration. The deck's own comment records why: it was "change[d] to 3 loops
with 100% sample each". So the mechanism is the deck's and the value is 1.

The conversion had hard-coded both to 1 in `Feedback Iteration Params`, which
is faithful and also unusable: DaySim runs SIX times on feedback iteration 1
over 910,298 households, and a pipeline test that has to sit through all six
at full population is a test nobody runs.

They are now `Args.DaySimSampleRate` and `Args.DaySimSampleStart`, defaulting
to 1. `Args.ShadowPriceIters` was already a parameter and keeps its value of 4.

**At the defaults nothing changes, and that is the whole claim.** The appended
config lines carry 1 and 1, which is what the deck appends and what the
delivered `config.sacsim.wkscloc.properties` already contains at lines
350-351.

**One deviation is deliberate and only bites when sampling is switched on.**
Cube appends the sampling keys to the TRIPS config only; this appends them to
the work/school-location config as well. Five of the six runs on iteration 1
are wkscloc runs, so a sample reaching only the trips run would barely shorten
anything. At a rate of 1 the appended line is identical to the delivered one,
so the run is unchanged; at any other rate the wkscloc runs are sampled where
Cube's would not have been.

### A SAMPLED RUN IS NOT A VALIDATION RUN

This is the reason the entry exists rather than the code just being changed.
Sampling changes DaySim's own output, not merely its runtime:

- shadow prices converge against a fraction of the demand, so the work and
  school location choices differ;
- `DaySimOutputs` writes `trexpfac = SampleRate` to expand the sample back up,
  so trip TOTALS stay in range while the individual records are a sample;
- and `Args.ShadowPriceIters` below 4 stops the shadow prices converging at
  all, which is a larger effect than the sampling.

So a sampled or shortened run answers "does the pipeline execute end to end"
and nothing else. Phase 7 comparison against `DaySim Outs\` requires
`DaySimSampleRate = 1`, `DaySimSampleStart = 1` and `ShadowPriceIters = 4`,
which are the committed defaults. Anything else must be set deliberately, per
run, and said out loud in whatever the run is reported in.

## U-14 -- The run-start step MAKES the output tree instead of demanding it

**Module**: Initialization.rsc | **Cube**: n/a, this is conversion structure

`Init Check Folders` used to throw when `output\`, `networks\`, `skims\`,
`demand\` or `_summaries\` did not exist. It now creates any that are
missing, and throws only if the creation fails.

The reason is outside the model. The entire output tree is gitignored, as run
output holding large binaries should be, so a fresh clone of this repo has
none of those folders. A version that only checked would fail every first run
on every clone, with an error whose fix is `mkdir` -- which teaches whoever
hits it that the model's first error is noise, and that is a bad thing to
teach on a model with this many real ones ahead of it.

The house pattern agrees. In the standard three-tier model it is the
run-start step that builds the output subtree, in exactly this position.

**It cannot change a number.** The folders either exist or the run stops, and
the previous behaviour was to stop. The only difference is whether the stop
happens on a condition a single call can clear.

`CreateDirectory` is a Tier-2 call, and it is the only way to make a folder
from GISDK. It is named in `Initialization.rsc`'s own header list of that
file's five deliberate legacy calls, which is what keeps a NEW legacy call
distinguishable from an accepted one.

## U-01 -- Nine period networks become one layer with per-period fields

**Module**: Initialization.rsc | **Cube**: step 1, lines 170-345

Cube's step 1 loops the nine periods and writes nine networks,
`vo.h07.net` through `vo.n11.net`, from one input network. They differ only
in the attributes the loop recomputes: `USECLASS`, `LANES`, `BUSLANE` and
the twelve toll columns.

The converted model keeps ONE working geographic database and gives it
per-period FIELDS (`AB_h07_LANES`, `AB_md5_TOLLDA`, ...), then builds nine
compiled `.net` from it, one per period, each registering that period's
fields under period-independent names (`Lanes`, `TollDA`, ...). Every value
is the same value.

Why: TransCAD splits a Cube `.NET` into a `.dbd` (geography and attributes)
and a `.net` (the compiled routing graph), so nine copies of the geography
would be nine copies of the same 22,000 links differing in fifteen columns.
It also matters downstream: assignment writes nine periods of loaded volume,
and the daily VMT roll-up reads all nine together, which one layer supports
directly and nine do not.

The cost to know about, now MEASURED rather than estimated (first real run,
mtp_2035, 2026-08-18): the link layer goes from 61 fields to **767**, so the
collapse adds **706 columns**, and the working `Highway.bin` goes from 7.1 MB
to 121.9 MB. The earlier estimate in this entry was "about 280", which was low
by a factor of two and a half -- it counted the per-period volume, time and
V/C fields and missed that the per-CLASS volumes are 15 more per period per
direction, 270 fields on their own. The price is paid once, at initialization.

## U-02 -- The MSA seed matrices carry 15 named cores, not 24 unnamed ones

**Module**: Initialization.rsc | **Cube**: step 2, lines 348-396

Cube initialises `veh.avg.<per>.mat` with 24 unnamed work matrices
(`mo=1-24`), of which the toll-class text substitution leaves all 24 live at
three VOT classes.

Only the first 15 are ever read. Step 47 (line 3475) opens the file as
`mati[3]` and reads `mi.3.01` through `mi.3.15`, then writes 15 NAMED cores
straight back over it (line 3484: `da1, s21, s31, c21, c31, da2, ...`). Cores
16 through 24 are read by nothing, in any step, in any period.

The converted step therefore creates the 15 cores that are read, under the
names step 47 gives them, all zero. Nothing downstream has to address a core
by position, and the file is self-describing from the first iteration rather
than from the second.

Numerically identical: the nine dropped cores were zeros that nothing read.

## U-10 -- The worker production and attraction file becomes a named table

**Module**: ExternalModel.rsc | **Cube**: steps 17-19, lines 1491, 1503, 1546

Step 17 writes `workpa.txt` with `pao = workpa.txt, form=12.2, list = z(5)
p[1] a[1]`, fixed-width text. Steps 18 and 19 read it back by COLUMN
POSITION (`ZDATI[1] = workpa.txt, Z=#1, P1=2, A1=3`). Nothing else in the
deck or in either auxiliary script touches it.

Written as a table with named fields (`TAZ`, `P1`, `A1`) instead. Same
values, same one row per zone including the zones with nothing in them, and
the reader stops depending on column order. Exactly the U-04 case: both ends
of the file are ours.

## U-09 -- The park-and-ride load report is space separated, not fixed width

**Module**: DaySimOutputs.rsc | **Cube**: step 29, lines 2326-2327

Cube writes `pnr_tot_load.txt` with `print file=..., form=(8), list=...`,
which lays the five values out in fixed-width columns. It is written here
space separated, the same way `Initialization.rsc` writes its three step-3
text outputs.

Why it cannot matter: nothing reads the file. Not this deck, not
`sacsim23 DayNet vmt_new.s`, not `sacsim23 attach skims to trips_MTP_181.s`,
not `sacsim23_ixxi_cveh_taz.s`. It exists so a modeller can look at the load
on each lot, and the values, their order and the one-line-per-lot shape are
all unchanged.

## U-08 -- The period auto-trip tables carry a core-name column

**Module**: DaySimOutputs.rsc | **Cube**: steps 27 and 28, lines 1992-2000, 2156

Cube's `autotrips.<per>.dbf` carries five columns: `id`, `otaz`, `dtaz`,
`autoclass` and the period's trip value. Step 28 then reads the file as a
matrix with `pattern=ijm:v`, in which `autoclass` supplies M, the matrix
NUMBER.

TransCAD's equivalent, `Matrix.UpdateFromTable`, addresses a core by NAME
and takes the name from a string column of the table
(`CoreNameField`). So the converted step 27 writes a sixth column, `CORE`,
holding `DA_VOT1` through `S3_VOT3` plus the three temporary TNC names,
derived from `autoclass` and nothing else.

Why not do it in step 28 instead: the tables run to a few hundred thousand
rows each, and filling the column at write time is one scoped scalar write
per class on a table already open, against nine extra passes over nine files
if it were added later.

`autoclass` is kept alongside it, unchanged, so the file still says what Cube
said and the two columns are checkable against each other.

## U-07 -- Workers and students by zone becomes a named table

**Module**: DaySimOutputs.rsc | **Cube**: step 24, line 1883

Cube writes `workers and students by taz.<iter>.txt` with
`print file=..., list=k(5),workers[k](10),students[k](10)`, a fixed-width
text file with one row per zone and no header.

It is written as a table with named fields (`TAZ`, `WORKERS`, `STUDENTS`)
instead, keeping the per-iteration stamp in the file name. Same values, same
one row per zone including the zones with neither a worker nor a student, and
the file name loses its spaces.

Nothing reads it, in this deck or in either auxiliary script, so this is the
U-04 case with the reader already absent.

## U-06 -- Step 25's token network run converts to nothing

**Module**: DaySimOutputs.rsc | **Cube**: step 25, lines 1896-1900

    run pgm=network
        ; token run to get number of zones
        neti=?_base.net
        log var=_zones
    endrun

The whole block exists to set Cube's catalog variable `@network._zones@`,
which only a NETWORK block can set and which steps 26, 28 and 29 reference.
It computes nothing and writes no file.

The converted model has no equivalent need. `Model Zone IDs` in
`Utilities.rsc` reads the centroid nodes off the working network and returns
the zone IDS themselves -- which is what step 28 actually needs, not the count,
and the count is `ids.length` where anything wants it.

**This entry named an `Args.ZoneCount` until 2026-08-23, and there is no such
parameter.** It was never declared and nothing ever read it; the same wrong
name had been copied into `DaySimOutputs.rsc`'s header comment. Found by
`validation\audit_register.py`, which resolves every citation a register makes
and is the reason this entry now says something checkable.

Recorded rather than deleted silently, because a block that reads a network
and vanishes is exactly the kind of omission a validation pass should be able
to look up.

## U-05 -- The period time field is split from an immutable free-flow copy

**Module**: Initialization.rsc, HighwaySkimming.rsc | **Cube**: step 1, line 203

Cube has ONE time field per period network, `time_1`. Step 1 sets it to free
flow, the assignment overwrites it with congested time, and both step 8's skim
and step 11's transit background read whatever it currently holds.

The converted model keeps that field, per period, as `AB_<per>_TIME`, and adds
an immutable free-flow copy `AB_FFTIME` beside it. The network registers the
per-period field as `Time`. `AB_FFTIME` is a LAYER field only: it seeds each
period's starting `Time` and is deliberately not registered on the network.

Why: Cube can recompute free flow from `distance` and `speed` whenever it
wants one (step 11 does exactly that), so it never needs to store it. Storing
it costs one field pair and removes a whole class of question about whether a
given read wanted the congested or the uncongested value. Nothing reads
`AB_FFTIME` where Cube reads `time_1`, so no number moves.

**`AB_FFTIME` IS NOT THE DELAY FUNCTION'S FREE-FLOW TIME, and treating it as
one was D-37.** It carries step 1's sentinel: `time_1 = 9999` on a link whose
capacity class is 0, 7, 61 or 99, or whose speed is zero. Cube step 49
recomputes its own `t0` from distance and speed on every link and never
sentinels it, so Cube holds BOTH quantities at once on the same link. The
converted model stores the second one as `AB_T0`, registered on the network as
`T0`, and that is what `Args.HwyVDFFields` binds to slot 1.

## U-13 -- Four helpers were copied into six step files and are now written once

**Module**: src\Utilities.rsc | **Cube**: n/a, this is conversion structure

Six step files were written before there was anywhere shared to put a helper,
so each grew its own prefixed copy of the same four macros -- `EM Zone IDs`,
`AM Zone IDs`, `AD Zone IDs`, and so on. By the seventh file that was 19
definitions of four things across 74 call sites.

They are now one definition each in `Utilities.rsc`: `Model Period Suffix`,
`Model Zone IDs`, `Model Frame By Zone` and `Model New Matrix`, plus
`Feedback Iteration Params`, which moved out of `DaySim.rsc` when
`HighwayAssignment` became its second consumer -- exactly as that file's own
comment said to do.

**No value changes, and the copies were verified identical before the merge**
rather than assumed to be. Comparing the macro bodies with the prefixes
normalised away, four of the six `Zone IDs` copies hashed identically, as did
four of five `Frame By Zone` and all three `New Matrix`. Two differences
existed and both were latent drift, not behaviour:

- `Init Zone IDs` and `Hwy Zone IDs` passed
  `SortVector(ids, {Order: "Ascending"})`. **`SortVector` has no `Order`
  option** -- only `Omit Missing` and `Unique` -- so the argument was ignored.
  It happened to be right, because the function ascends anyway.
- `Init Frame By Zone` wrote `Vector(n, "Double", {Constant: 0})` where the
  others wrote `{{"Constant", 0}}`. Both work, because `Constant` takes a
  single value; the positional form is the one that stays correct if an option
  ever takes two, and one spelling across the model is worth more than the
  argument.

**ONE helper is deliberately NOT merged.** `* Require Fields` exists to raise
an error naming its MODULE, and folding it would replace six specific messages
with one generic one. Three lines duplicated six times is the cheaper half of
that trade.

**CORRECTED 2026-08-23.** This paragraph named a SECOND helper, `* Time Core`,
and said "the two search different core-name lists against different skims".
That claim is false and `Utilities.rsc`'s own header retracts it in terms: the
two searched the SAME list, `Time` / `CongTime` / `TravelTime`, and no skim
this model writes carries any of those names, so BOTH were dead code that
could only ever throw. They were merged into `Model Auto Time Core`, which
matches on the `dati` prefix instead. The Phase 6 semantic review re-confirmed
that `dati` is core 1 of the auto skim and matches exactly one of the twelve
cores in all 27 families.

The wrong sentence surviving here after the file that contradicts it was
written is the same failure this project has now seen four times: **a document
asserting that two things differ is a claim to CHECK, not a reason to skip the
check.** It is also why `Utilities.rsc`'s header keeps the story rather than
just the fix.

**The helper count in this entry is also out of date.** It names five; the file
now holds eleven, `Model Open Text Table` and `Model Read TOD Factors` having
moved there on 2026-08-23.

## U-12 -- Step 48's network rebuild becomes a field copy

**Module**: HighwayAssignment.rsc | **Cube**: step 48, lines 3659-3680

Cube's step 48 writes a whole second network file whose only purpose is to
carry two values forward and throw 110 columns away:

    prevvol  = v_1
    prevtime = time_1
    neto=vi.@per@.net, exclude=v_1,time_1,vc_1,cspd_1,vdt_1,vht_1,vt_1,
        v1_1,...,v50_1, v1t_1,...,v50t_1

The exclusion list is file hygiene on a format where every assignment appends
its own loaded-volume columns to the network it writes: without the drop, each
feedback iteration's network would carry the last one's volumes as well as its
own. The converted model keeps ONE geographic database with per-period fields
(U-01), so the assignment overwrites the same columns every pass and there is
nothing to drop.

What survives is the half that changes a number, and it is reproduced exactly:
this period's loaded volume and congested time are copied into `PREVVOL` and
`PREVTIME` before the next assignment overwrites them. Step 50 reads both
pairs, and so does the next pass of the toll loop.

Note the list also names `v50_1` and `v50t_1` while the model loads fifteen
classes. Cube's exclusion list is written to the format's maximum rather than
to this model's class count, which is why it is 110 entries and not 33.

## U-11 -- The airport mode-choice coefficients are parsed out of the deck

**Module**: dataprep\airport1_coefficients.py | **Cube**: step 37, lines 2802-2837

Cube step 37 codes its mode-choice coefficients as thirty quoted string
literals inside a `LOOKUP name=coef`, 30 rows by 4 market segments:

    r='    1        1        2        3        4 ',  ; segment
      '    2        0        0        0        0 ',  ; auto drop const
      '    3   0.5303   0.5303    0.106  -1.1104 ',  ; auto park const
      ...

That is 120 calibrated numbers, the largest single block of them in the
conversion, and the block is addressed by ROW NUMBER: `coef(seg, 19)` is row
19 of the segment's column.

`dataprep\airport1_coefficients.py` lifts them into `airport_mc_coef.bin` with
the row number as the key, one column per segment, and the deck's own trailing
comment as a LABEL column. `AirportModel.rsc` reads that table and addresses it
by row number, so the converted utility reads `c[19]` where the source reads
`coef(seg, 19)`.

**Why a script rather than an array in the macro.** Retyping the block is not
a defensible option: a digit changed by hand is indistinguishable from a
modelling decision and nothing downstream would flag it. This is the same rule
that governs every other calibrated block in the conversion, and it is the one
place where the volume makes it unarguable. `EM Trip Rates` holds its thirty
numbers inline because they are scattered across thirty separate assignment
statements with no block to parse; these are one block.

**Two checks the script performs and would not if the numbers were typed.**
It parses BOTH delivered decks and refuses to write anything if they disagree,
which is a live test of the claim that the 2035 and 2050 scripts differ by
exactly one line. And it asserts the row indexes form a dense 1..30 sequence,
because the addressing is positional. `AM Read Coefficients` re-checks the
second of those at run time.

No value changes. The numbers reaching the utilities are the deck's, read
rather than transcribed.

## U-04 -- The zonal summary intermediates become named tables

**Module**: Initialization.rsc | **Cube**: steps 6 and 7, lines 507-620

Step 6 writes `tazhhsums.txt` as fixed-width text (`form=12.2`), and step 7
reads it back by COLUMN POSITION (`zdati[1]=tazhhsums.txt, z=#1, tothh=2,
wkrs=3, pop=4`). Nothing else in the deck reads it. Step 7's own
`tazsumdata_15.txt` is read by nothing in the deck at all; its header
comment says it is "for use by other modules".

Both are written as tables with named fields instead. Same values, same one
row per zone including the zones with nothing in them, and the reader stops
depending on column order.

`tazsumdata_15.txt`'s field names drop the parcel file's `_p` suffix, which
means "per parcel" and is wrong on a zonal total: `stugrd_p` becomes
`STUGRD`.

## U-03 -- Two headerless Cube LOOKUP files become named tables

**Module**: dataprep\tables2_lookup_tables.py | **Cube**: step 1, lines 178-180

`tolls.csv` and `transit_lanes.csv` are Cube `LOOKUP` inputs: no header row,
addressed inside the deck by column NUMBER. TransCAD reads a table by field
NAME. Converting them to `.bin` with the names the deck's own comments give
each column is a data conversion, done once, in the data-prep track.

The MISS RULES do not travel with the table and are implemented in the step
that reads it, which is the part that is easy to lose: neither declaration
codes `FAIL=`, so Cube clamps to the extreme row at both ends of the key
range and returns 0 for an in-range miss. See `Initialization.rsc`.
