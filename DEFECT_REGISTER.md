# Defect register -- SACSIM23 conversion

Source behaviour that looks wrong and is reproduced anyway. **The
conversion's goal is to reproduce SACSIM23's results, defects included.**
A silently corrected defect is indistinguishable from a conversion error
once outputs differ, and it destroys the reference point the whole
validation rests on.

IDs are permanent. Never renumber; retire instead.

**Status**: `PENDING` (from source review, module not converted yet),
`REPRODUCED` (in converted code), `OPEN` (needs a decision before the
conversion can be called faithful), `RETIRED` (proved not a defect).

**Priority**: 1 changes regional totals, volumes or fares. 2 changes a
subset of zones, links or interchanges. 3 reports only, or dormant.

This is not the place for deliberate conversion changes that do not alter
numbers; those go in `UPGRADES.md`.

---

## D-45 -- Two gravity steps deleted their work matrix while the gravity object still held it open

**Status**: FIXED 2026-11-25 | **Priority**: 3 | **Module**: ExternalModel.rsc, AuxiliaryDemand.rsc

**A CONVERSION DEFECT INTRODUCED BY THIS PROJECT**, not a source defect.
**Dormant on the released TransCAD the model targets**, hence priority 3: it
stops the run only on a TransCAD development build (20.0.50000), so it is
fixed now so the model does not break on the next release.

### What failed

`EM Worker Distribution` builds `_work_workerimp.mtx` (impedance and friction
cores), hands it to a `Distribution.Gravity` object as both `ImpedanceMatrix`
and `FFMatrix`, runs the gravity model, and then deletes the work file. The
delete ran while the gravity object `obj` was still alive, and threw

    Cannot delete matrix file "...\demand\_work_workerimp.mtx", this matrix
    file is currently in use by the program.

### Where it appeared, and where it did not

On the deployment test of 2026-11-25: the release zip of `47adc35` unzipped to
a new folder on the development machine and run from an empty output tree. It
failed on the full run and again on every single-step re-run of External
Model.

**That test ran on a TransCAD DEVELOPMENT build, 20.0.50000, not the released
10.0.40755 the model targets.** The automation runner attaches to whichever
TransCAD is already running, and the one running was a dev build (Windows
Error Reporting names `tcw.exe` 20.0.50000 for that process). The model's
`Requires` clause refuses only OLDER builds, so nothing stopped it.

It never failed in the development tree, across every full run of all three
scenarios through 2026-10-08, on the same code under the released build.

**Confirmed 2026-11-26: the platform build is the cause.** The UNFIXED External
Model, in the same deployment folder, on `C:\Program Files\TransCAD 10.0\tcw.exe`
build 40755 (read with `GetProgram()`), returned 1. So on 10.0.40755
`Distribution.Gravity` releases its input matrices by the end of `Run()`, and
on 20.0.50000 it holds them until the object is destroyed. That is a platform
behaviour change worth reporting to the platform developers, whether or not it
is intended. It is not a handle leaking
between runs (TransCAD held no matrix open between the re-runs), and it is not
the dashboard's new `Model.OnModelReady` hook (disabling it changed nothing).

### The second site

`AD CV Distribution` in `AuxiliaryDemand.rsc` has the same shape: a
`Distribution.Gravity` reads `_work_cvimp.mtx` and the file is deleted with the
object alive. The relaunched deployment run passed External Model and stopped
there, with the same message. These are the only two `Distribution.Gravity`
objects in the model. Every other delete of a work file either holds no
object on it or releases the object first (`TD Trips By Period` sets `w = null`).

### The fix

`obj = null` before the delete, at both sites. With it External Model returns 1
in the deployment folder. It cannot change a number: each gravity result is
already written to its output matrix when the object is released.

Recorded with D-44 as the second defect that only a run from a fresh folder
could find.

---

## D-41 -- Express bus, commuter rail and ferry are unreachable from every parcel. The premium-bus question is SETTLED: the skims are consumed

**Status**: REPRODUCED | **Priority**: 2 | **Module**: source data, `?_raw_parcel.txt`

**Where**: the DaySim parcel file, columns 74-79. Six distances from each
parcel to the nearest service of a given kind, in miles.

### The measurement

All 830,280 parcels, all three scenarios, read column by column:

| column | distinct values | rows at `999.00` | rows differing 2035 vs 2050 |
|---|---|---|---|
| `dist_lbus` local bus | 2,664 | 15,630 (1.9%) | 25,614 |
| `dist_lrt` light rail | 3,073 | 72,029 (8.7%) | 7,527 |
| `dist_park` parking | 1,892 | 10,840 (1.3%) | 11,500 |
| **`dist_ebus`** express bus | **1** | **830,280 (100%)** | **0** |
| **`dist_crt`** commuter rail | **1** | **830,280 (100%)** | **0** |
| **`dist_fry`** ferry | **1** | **830,280 (100%)** | **0** |

### The cause, which the documentation states outright

Not a stale column and not an oversight in the file. Section 4.6.2 of the model
documentation, listing what the parcel buffering tool consumes:

> Transit stops: A list of transit stops, with stop ID, XY coordinates, and
> the type of transit serving the stop. **SACSIM23 currently uses local bus
> and LRT stops are used for parcel to parcel buffering.**

Express bus, commuter rail and ferry stops were never supplied to the tool, so
it reported nothing within range for any parcel. Section 4.7.6 confirms `999`
is that tool's own far-away placeholder: "The Circuity file produces 999
distance placeholders for far away distance". Three columns exist in the schema
and were never populated, by the documented design of the input preparation.
See S-38 for the tool itself.

### THE OPEN QUESTION IS CLOSED, and the answer is no

The entry previously asked whether DaySim gates `premium-bus` availability on
`dist_ebus`. If it did, no household could ever choose the path type and the
five `mustcomm` skims this conversion builds, exports to OMX and scores would
be dead weight. **It does not.** Read from the DaySim source on 2026-08-27,
`DaySim/PathTypeModels/PathTypeModel.cs`, lines 1589-1613:

```csharp
protected static double GetTransitWalkTime(IParcelWrapper parcel, int pathType, double boardings) {
  double walkDist = parcel.DistanceToLocalBus; // default is local bus (feeder), for any submode
  double altDist;
  if (pathType == Global.Settings.PathTypes.LightRail)        altDist = parcel.DistanceToLightRail;
  else if (pathType == Global.Settings.PathTypes.PremiumBus)  altDist = parcel.DistanceToExpressBus;
  else if (pathType == Global.Settings.PathTypes.CommuterRail) altDist = parcel.DistanceToCommuterRail;
  else if (pathType == Global.Settings.PathTypes.Ferry)       altDist = parcel.DistanceToFerry;
  else                                                        altDist = Constants.DEFAULT_VALUE;

  if ((altDist >= 0 && altDist < walkDist)
      || (boardings < Global.Configuration.PathImpedance_TransitSingleBoardingLimit
          && altDist >= 0
          && altDist < Global.Configuration.PathImpedance_TransitWalkAccessDirectLimit)) {
    walkDist = altDist;
  }

  return (walkDist >= 0 && walkDist < Global.Configuration.PathImpedance_TransitWalkAccessDistanceLimit)
    ? walkDist * Global.PathImpedance_WalkMinutesPerDistanceUnit
    : Constants.DEFAULT_VALUE; // -1 is "missing" value
}
```

**`walkDist` starts at the LOCAL BUS distance for every submode.** `altDist` is
a SHORTCUT, not a gate: it only replaces `walkDist` when the submode's own stop
is nearer than the local bus stop, or when a near-direct path is available.

Trace it with SACOG's own configured limits
(`PathImpedance_TransitWalkAccessDistanceLimit=2.0`,
`...DirectLimit=1.0`, `...SingleBoardingLimit=1.1`) and `altDist = 999.00`:

| clause | evaluates |
|---|---|
| `altDist >= 0 && altDist < walkDist` | `999 < dist_lbus` is never true; `dist_lbus` is at most 999 |
| `boardings < 1.1 && altDist >= 0 && altDist < 1.0` | `999 < 1.0` is never true |

So `walkDist` stays `dist_lbus` on every parcel, and the return gate tests
`dist_lbus < 2.0`. **`dist_ebus` never reaches a decision.** The availability
test that follows, at line 847, drops the path type on a `-1`:

```csharp
double originWalkTime      = useZones ? 5.0 : GetTransitWalkTime(_originParcel, pathType, transitPath.Boardings1);
double destinationWalkTime = useZones ? 5.0 : GetTransitWalkTime(_destinationParcel, pathType, transitPath.Boardings2);
if (originWalkTime < -1 * Constants.EPSILON || destinationWalkTime < -1 * Constants.EPSILON) {
  return;
}
```

and it is testing the local bus distance.

**The roster string binds to that branch**, confirmed rather than assumed:
`DaySim.Framework/Roster/ImpedanceRosterLoader.cs` lines 74-80 map
`"premium-bus"` to `Global.Settings.PathTypes.PremiumBus`, which is the case
label in `GetTransitWalkTime`.

### What the unpopulated column actually costs

**Premium-bus is available exactly where local bus is available**, and every
premium-bus path is charged the walk to the nearest LOCAL BUS stop. The
shortcut that `dist_ebus` exists to provide -- walk to a nearer express stop
instead -- never fires anywhere in the region.

So the effect is **one-directional and it makes premium-bus LESS attractive
than a populated file would**, by the walk-time difference on those parcels
where an express stop would have been the nearer one. The magnitude is not
quantifiable from the delivery, because computing it needs the express stop
locations that were never supplied.

Light rail is unaffected: `dist_lrt` is populated on 91.3% of parcels, so the
shortcut fires there normally. Commuter rail and ferry are switched off for all
nine modes in `daysim\sacog_roster.combinations.csv`, with their path constants
and time-additive weights at `0.0`, so their placeholders are inert.

### NOT a lead for the transit over-prediction

Ruled out by direction. The +25% walk-access over-prediction needs something
that makes transit MORE attractive than SACOG's run; this makes one path type
LESS attractive, in our run and in SACOG's equally, since both read the same
file. It affects neither differentially.

### This also confirms S-11 from source rather than by inference

`walkDist * Global.PathImpedance_WalkMinutesPerDistanceUnit` is DaySim
computing its own parcel-based walk time and adding it to whatever the skim
reports, exactly as S-11 describes. That was inferred from the roster naming
seven transit cores and none of them walk. It is now read.

### VERIFIED TWICE AGAINST OUR OWN RUN, not only against the source

`scenarios\base_2020\output\daysim_run\_trip.tsv`, 9,230,232 trips.

**1. Premium-bus is chosen, so the skims are consumed.** DaySim's path type
integers are `LocalBus = 3`, `LightRail = 4`, `PremiumBus = 5`
(`DaySim/Settings/DefaultSettings.cs` lines 262-266). Transit trips (`mode 6`,
125,401 of them) split by `pathtype`:

| pathtype | trips | share of transit |
|---|---|---|
| 3 LocalBus | 73,867 | 58.9% |
| 4 LightRail | 42,905 | 34.2% |
| **5 PremiumBus** | **8,613** | **6.9%** |
| 0 | 16 | 0.0% |

The five `mustcomm` skims are read and used on 8,613 trips. **The question this
entry was opened on is answered in the negative by direct measurement as well
as by the source.**

**2. The local-bus gate is real, and it is the gate.** 15,636 parcels carry
`dist_lbus = 999.00`. By the code above, `walkDist` at those parcels is 999 for
every submode unless a shortcut fires, and 999 exceeds the 2.0-mile limit, so
transit should be unavailable there entirely. Trips ORIGINATING at one of those
parcels, by mode:

| mode | trips |
|---|---|
| 3 | 9,882 |
| 4 | 4,681 |
| 5 | 4,075 |
| 1 | 2,309 |
| 2 | 363 |
| 8 | 55 |
| 9 | 32 |
| **6 (transit)** | **0** |

**Zero.** Every other mode appears; transit does not. That is the predicted
consequence of `walkDist` defaulting to `dist_lbus`, and it confirms that the
availability test is on the local bus distance rather than on the submode's
own.

### Why it is REPRODUCED rather than fixed

Populating `dist_ebus` would require running the parcel buffering tool with an
express-bus stop list, and that tool is not in the delivery (S-38). Inventing
the column would substitute a number of ours for a number of SACOG's on an
input that feeds every DaySim mode choice.

### What the register said before

Filed 2026-08-26 as "three of the six parcel transit distances are the
not-found sentinel", with the cause open and two readings offered: genuinely
unchanged service, or columns computed once and never refreshed. **Both were
wrong**, and reading chapter 4 of the model documentation settled the cause the
same day. The consequence stayed open one day longer, on the possibility that
five skims were being built for nothing; reading the DaySim source closed it.

Recorded because the wrong reading was reached by measuring the data without
reading the document that describes how the data is made, and then by reasoning
about an engine whose source was available the whole time.

---

## D-44 -- A fifteenth flowchart node stopped Initialization executing, and nothing caught it for three days

**Status**: FIXED 2026-08-31 | **Priority**: 1 | **Module**: sacsim23.model

**A CONVERSION DEFECT INTRODUCED BY THIS PROJECT**, not a source defect. It is
priority 1 because while it was live the model could not build its own output
tree, on any scenario.

### What was done

S-34's conversion (2026-08-28, `cdeb496` and `3687561`) wired
`CompanionReports.rsc` in as a fifteenth `FlowChartNode`, disabled by default
through `Args.[Disable Steps]`, with a link from `Post Process` and the
flowchart's terminal node moved from `Post Process` to `Companion Reports`.

### What it broke

**`Initialization` stopped executing.** The framework reported

    Step: "Initialization" - Error executing macro: "HighwaySkimming"

so the node was entered and the wrong macro ran. `Init Check Folders` never
made the output tree, and the first step to touch a file that was therefore
missing -- `Highway Skimming`, on `Highway.dbd` -- was the one that appeared to
fail. The error named the victim, not the cause.

### Why three days passed

Every scenario already had a populated `output/` from an earlier run, so a
model that silently skips Initialization still finds `Highway.dbd` and every
other file Initialization would have made. **Nothing failed until a run
started from an empty output tree**, and the first of those was the deployment
test on 2026-08-31.

`mtp_2050`'s full run on 2026-08-27 is the last confirmed-good Initialization,
and it predates the change.

### The isolation, which took five wrong answers first

Eliminated in order, each by measurement: a stale compiled database; an
unreliable auto-rebuild on model load; an artifact of the probe's temporary UI
database; and the flowchart's terminal-node change alone, reverted without
effect. The compiled databases in the original and deployed trees were then
found to be byte-identical in size, which proved the fault was in the model
rather than in the deployment.

The decisive test removed the node, its link, its stub and its compile-list
entry together, and Initialization ran. Restoring ONLY the compile-list entry
-- so `CompanionReports.rsc` is compiled but is not a node -- left
Initialization working. **The node was the fault; the code never was.**

### The fix, and why it is better than what it replaces

The node, its link and its stub are removed, the terminal node returns to
`Post Process`, and `Args.[Disable Steps]` returns to empty. `CompanionReports.rsc`
stays in the compile list unchanged and is reached as

    RunMacro("CompanionReports", Args, )

That is what these two scripts are. Neither is invoked by the master deck,
neither is among its 64 RUN PGM blocks, and both are post-processing a
modeller runs by hand. Wiring them as a permanently-disabled pipeline node was
mechanism that bought nothing and cost the model its first step. The macro's
own header now records this and says not to re-add a node.

### What it cost beyond the fix

Verifying the fix re-ran `Initialization` on `mtp_2035`, which copies the
input network over the working one, so that scenario's loaded volumes from its
completed run are gone and its output tree is now inconsistent. `base_2020`
and `mtp_2050` are untouched. `mtp_2035`'s headline figures are recorded in
the handoff and LOG, so nothing is lost that was not written down, but a
consistent `mtp_2035` tree needs a re-run.

### The lesson worth keeping

**Adding a node was tested by exercising the node that was added.** The
Companion Reports step was run directly and repeatedly, and it worked. What
was never re-run was the step at the other end of the model, which is what the
change actually broke. A structural edit to the flowchart needs a run that
starts at the flowchart's beginning, from an empty output tree, and no check in
this project did that until deployment testing forced it.

---

## D-42 -- The evening shared-ride external trips keep only the last of four purposes

**Status**: REPRODUCED | **Priority**: 2 | **Module**: CompanionReports.rsc

**Where**: `sacsim23_ixxi_cveh_taz.s`, lines 126-129, in both the 2035 and the
2050 delivery. The block builds shared-ride external vehicle trips for four
periods, and three of them accumulate:

```
x_sr_p3 = 0.110*(mi.1.xwk*0.035 + mw[28]*0.300)/2.34
x_sr_p3 = 0.460*(mi.1.xpb*0.112 + mw[23]*0.165)/2.55 + x_sr_p3
x_sr_p3 = 0.550*(mi.1.xsh*0.181 + mw[24]*0.178)/2.41 + x_sr_p3
x_sr_p3 = 0.710*(mi.1.xsr*0.147 + mw[25]*0.117)/2.85 + x_sr_p3
```

The evening block does not:

```
x_sr_ev = 0.110*(mi.1.xwk*0.069 + mw[28]*0.084)/2.34
x_sr_ev = 0.460*(mi.1.xpb*0.036 + mw[23]*0.072)/2.55     <- no "+ x_sr_ev"
x_sr_ev = 0.550*(mi.1.xsh*0.060 + mw[24]*0.078)/2.41     <- no "+ x_sr_ev"
x_sr_ev = 0.710*(mi.1.xsr*0.120 + mw[25]*0.205)/2.85     <- no "+ x_sr_ev"
```

Each line overwrites the last, so `x_sr_ev` carries **only the
social-recreation term**. The work, personal-business and shopping shares of
evening shared-ride external travel are computed and discarded.

### Why it is a defect and not a convention

The three sibling blocks in the same program, written in the same style with
the same comment headers, all accumulate. The evening block is the fourth
repetition of a four-line pattern with the `+ x_sr_ev` dropped from three of
its four lines. There is no reading under which evening shared-ride external
trips should consist of social-recreation travel alone, and the drive-alone
sibling `x_da_ev` immediately above it accumulates correctly across the same
four purposes.

**It is identical in the 2035 and 2050 deliveries**, so it is the source
rather than a transcription slip in one copy.

### What it costs

`x_sr_ev` feeds all four outputs of the block -- `mw[5]` trips, `mw[6]` VHT,
`mw[7]` VMT and `mw[8]` congested VMT -- which become the `ix_*` columns of
`ixxi_taz.dbf`. Every one of them understates evening shared-ride external
travel.

The size is bounded by the shares the discarded terms carry: work at 0.110
share on a 0.069/0.084 time split, personal business at 0.460 on 0.036/0.072,
shopping at 0.550 on 0.060/0.078, against the surviving social-recreation term
at 0.710 on 0.120/0.205. So the evening figure keeps roughly the largest single
contributor and drops three smaller ones.

**Nothing else in the model reads `ixxi_taz.dbf`.** It is a reporting output,
so this changes no assignment, no skim and no choice model. It changes a table
a client may publish.

### Same shape as D-34

D-34 was the external gravity size terms collapsing to their last rate because
a vector was tested against null. This is the same failure -- a repeated
accumulate where one repetition forgets to accumulate -- reached a different
way, and it is worth noting that both live in the external model's arithmetic.

---

## D-43 -- Off-peak shared-ride externals are priced on the drive-alone skim, mid-expression

**Status**: REPRODUCED | **Priority**: 3 | **Module**: CompanionReports.rsc

**Where**: `sacsim23_ixxi_cveh_taz.s`, lines 134-136. Three parallel
expressions build VHT, VMT and congested VMT, and each prices the four periods'
shared-ride trips inconsistently:

```
... x_sr_a3*(mi.2.s2_time+mi.2.s3_time)*0.5      <- a3: mean of s2 and s3
  + x_sr_md*mi.3.da_time                          <- md: DRIVE ALONE
  + x_sr_p3*(mi.4.s2_time+mi.4.s3_time)*0.5      <- p3: mean of s2 and s3
  + x_sr_ev*mi.5.da_time                          <- ev: DRIVE ALONE
```

The two peak periods use the shared-ride skims; the two off-peak periods use
the drive-alone skim for trips that are, by construction, shared ride. The same
split appears in all three expressions, so it is consistent within itself.

### Why this is registered as a defect but at priority 3

**There is a defensible reading**: off-peak shared-ride vehicles get no HOV-lane
benefit, so their travel time equals drive-alone, and using `da_time` off peak
is a shortcut to the same answer rather than an error.

**And there is a reason to doubt it.** The shortcut is not stated anywhere, the
pattern breaks in the middle of an expression rather than at a block boundary,
and it is not free even under its own logic: `EXCLUDEGRP` differs between the
three classes, so the drive-alone skim is built on a network that excludes the
HOV links a shared-ride vehicle may legally use. Off peak those links are
usually open to all traffic, which is what makes the shortcut approximately
right, but "approximately right by an unstated argument" is exactly what this
register exists to record rather than to silently adopt or silently correct.

**Reproduced as written.** Deciding it is a shortcut and rewriting it to use
the shared-ride skims would change a published number on an argument the source
never makes.

---

## D-01 -- RAD to county mapping has unassigned gaps

**Status**: REPRODUCED | **Priority**: 2 | **Module**: PostProcess.rsc

**Where**: `sacsim23 DayNet vmt_new.s`, lines 19-25. Six range tests plus one
single-value test map `rad` to a county name:

```
county='NA'
if (rad=1-29)  county='Sacramento'
if (rad=30-36) county='Sutter'
if (rad=40-47) county='Yuba'
if (rad=50-57) county='Yolo'
if (rad=70-82) county='Placer'
if (rad=85-96) county='El Dorado'
if (rad=97)    county='External'
```

leaving 0, 37-39, 48-49, 58-69, 83-84, and 98 or above at `'NA'`.

### UN-RETIRED 2026-08-23, and this is the substantive correction

**This entry read RETIRED from 2026-08-15 to 2026-08-23, and the retirement
was argued against the wrong file.** It enumerated `TAZ21RAD07.txt`, found
that the only value outside the six ranges was 97, and concluded the gap could
not fire.

**`sacsim23 DayNet vmt_new.s` does not read `TAZ21RAD07.txt`.** It does not
read any lookup file. `rad` in that script is a LINK ATTRIBUTE off the network
-- there is no `LOOKUP` statement anywhere in it -- and `TAZ21RAD07.txt` is
keyed by TAZ, not by link. Grepping all four delivered `.s` files for either
name returns exactly one hit, `TAZ21.dbf` at master-script line 2658, the
airport model's lookup. **`TAZ21RAD07.txt` is read by nothing at all.** See
the correction to D-06.

`ARGS_REGISTRY.md` had already recorded the right fact in the R5.2 audit --
"`sacsim23 DayNet vmt_new.s` reads `rad` as a LINK attribute, so the county
mapping needs the network and not a lookup file" -- and this entry was not
revisited against it. A retirement is a claim like any other and has to be
re-checked when its evidence moves.

### Measured on the data the step actually reads

`mtp_2035` iteration 3, the working link database, 39,882 link directions with
a coded distance:

| county | link directions |
|---|---|
| Sacramento | 21,886 |
| Placer | 5,600 |
| Yolo | 4,172 |
| El Dorado | 3,543 |
| Sutter | 2,327 |
| Yuba | 1,917 |
| External (`rad = 97`) | 38 |
| **`'NA'` -- `rad = 0`** | **395** |
| **`'NA'` -- `rad = 99`** | **4** |

**399 link directions carry 4,341,396 daily vehicle miles, 6.21 per cent of
the region's 69,912,127, and they appear in the county VMT report under
`'NA'`.**

The 395 are almost all `rad = 0`, an unset value rather than a district
outside the ranges, and they concentrate in capacity classes 61 (197
directions), 24 (84) and 63 (44) -- connectors and special-purpose links. The
deck's own `if (capclass=7,99) delete` is COMMENTED OUT, so those links are in
the report rather than filtered from it, and that comment is the other half of
the mechanism.

`rad = 99` is not 97 and is not in any range; four directions carry it.

**Reproduce as**: the seven tests exactly as written, no else branch, and
`'NA'` as the initial value. `PP Daily VMT Direction` transcribes them in
Cube's order and the county column comes out with the same seven values plus
`'NA'`.

**The exact fix, and it is a decision rather than an edit.** Three things
would each close it and they are not the same:

1. **Uncomment `if (capclass=7,99) delete`.** That is the deck's own
   suppressed line and it removes connectors and disabled links from the
   report entirely, which is what a county VMT summary usually wants. It also
   changes every county's total, not just `'NA'`.
2. **Code the missing `rad` values on the network.** 399 of 39,882 directions
   is a data fix in the network build, not a script change, and it is the only
   option that puts the 4.3 million vehicle miles in a real county.
3. **Add an explicit `'Unassigned'` label** so the report says the miles are
   unattributed rather than implying a place called NA. Cheapest, changes no
   number, and makes the gap visible to a reader instead of to whoever audits
   the file.

**What this does NOT change**: the zone-convention finding the old retirement
also carried is independent and still stands. TAZ 1-30 are the external
stations, the first internal zone is 31, and TAZs 10 and 14 are retired
external ids absent from `TAZ21RAD07.txt` and from DaySim's own
`sacog_taz_indexes.dat` while present in `TAZ21.dbf`. That was confirmed three
independent ways and none of them was the DayNet script.

---

## D-02 -- Four route output files write to one filename

**Status**: RETIRED | **Priority**: 3 | **Module**: TransitSkimming.rsc

**Where**: master script, lines 1117-1120 (transit skims). All four user
classes write `routeo[1..4]` to the same path, `tran@trper@.rte`, so at
most one route set survives.

**Retired: the output is inert.** `ROUTEI` appears **zero** times in the
model, so nothing ever reads an enumerated route set back. The files are
write-only and their contents cannot affect any result. Recorded under
inert mechanisms as I-05.

**Reproduce as**: omit route-set output entirely. There is no consumer to
satisfy.

---

## D-03 -- Documentation contradicts itself on transit period 1

**Status**: RETIRED | **Priority**: 3 | **Module**: n/a (documentation)

**Where**: `SACSIM Model Documentation.pdf`, sections 3.5.1 and 3.6.1.

3.5.1 says transit period 1 runs to 9:00am and period 2 from 9:00am.
3.6.1 says period 1 runs to 10:00AM and period 2 from 10:00AM.

**Retired because it is a documentation error, not a model defect.** The
source is unambiguous: the binning code at lines 4363-4380 uses a 9:00
boundary, and the period names encode their own durations (`am4` 4 hours,
`md6` 6, summing with the rest to 24). Section 3.6.1 is wrong.

Kept on the register so a future session does not re-derive it, and so it
can be flagged to SACOG as a documentation correction.

---

## D-04 -- Duplicate node pairs within `station_links.csv`

**Status**: OPEN | **Priority**: 3 | **Module**: transit geography

**Where**: `2035_station_links.csv`. Eight unordered node pairs appear on
more than one record; `3483-11489` appears three times.

**Why it matters**: a Cube link record is keyed by its (A,B) pair, and
Bentley states that "duplicate records from the same file may not occur in
the MERGE phase" -- so the behaviour is undefined rather than documented.
Seven of the eight duplicates carry the same distance and the choice is
immaterial. One does not.

**Reproduced as**: first record wins, matching sequential record
processing. Implemented in `build_transit_nodes.py` (`first_wins`).

**Why this stays OPEN**: one pair carries conflicting coded distances, so
the choice changes a real value.

| Pair | Kept (first) | Dropped | Effect |
|---|---|---|---|
| `8312-14526` | 0.05 | 0.02 | a walk connector 2.5x longer |

Settling it needs a Cube run, which the no-more-data decision rules out.
State it in the delivery.

**The fix, if it is ever settled**: change `first_wins` in
`build_transit_nodes.py` and re-run the three geography stages.

**Rewritten 2026-08-12. The previous entry was wrong in two ways** and is
kept here because the reasoning is the instructive part:

1. It claimed transit links take precedence over station links, from
   `linki[7]` preceding `linki[8]`. **LINKI number is read order, not
   evaluation order.** Step 11's COMP statements run in written order and
   the last assignment wins:

   ```
   if (li.7.distance>0) distance=li.7.distance    ; transit
   if (li.8.distance>0) distance=li.8.distance    ; station -- wins
   ```

   So station overrides transit. Pair `5700-8573` therefore takes 0.03,
   not 0.07, and it is not a duplicate at all: two different files
   describing one link is exactly what `merge record=true` is for.

2. It counted cross-file overlaps as duplicates. Under the merge they are
   not; only within-file repeats are.

---

## D-05 -- Station walk connectors coded at zero length

**Status**: RETIRED | **Priority**: 3 | **Module**: transit geography

**Where**: `2035_station_links.csv`. 13 records code a distance of `0.00`
and a further 27 leave the field blank.

**Retired: Cube never uses those zeros.** The step 11 override is guarded
on a positive value:

```
if (li.8.distance>0) distance=li.8.distance
```

A record coded `0.00` (or blank, which Cube reads as 0) therefore
overrides nothing. Distance falls through the rest of the chain and
reaches the final fallback, which computes a straight-line distance from
the endpoint coordinates:

```
if (distance=0)
    _dx=b.x-a.x
    _dy=b.y-a.y
    distance=sqrt(_dx*_dx + _dy*_dy)/5280
endif
```

So these connectors have real lengths in Cube. Carrying them at 0.00 was
a conversion error, not a reproduced defect: it gave 40 station
connectors free walk access the source model never granted.

**Reproduced as**: the full chain in `build_transit_nodes.py`, straight
line fallback included. The rebuilt geography has **zero** links with
`Length2 = 0`.

**Retired 2026-08-12.** The original entry read the `0.00` values without
reading the guard that consumes them.

---

## D-06 -- The delivery carries TWO different TAZ-to-RAD mappings

**Status**: REPRODUCED | **Priority**: 3 | **Module**: airport model (the only reader)

**Where**: `TAZ21.dbf` (read by step 34, the airport model's `rad` lookup)
against `TAZ21RAD07.txt`.

**CORRECTED 2026-08-23: `TAZ21RAD07.txt` IS READ BY NOTHING.** This entry
said the DayNet VMT post-process read it. It does not, and neither does any
other delivered script: `sacsim23 DayNet vmt_new.s` has no `LOOKUP` statement
and takes `rad` from the LINK layer, and grepping all four `.s` files for
either file name returns exactly one hit, `TAZ21.dbf` at master-script line
2658. See the correction to D-01, whose retirement rested on the same wrong
premise and has been withdrawn.

**What survives the correction, and what does not.** The two files really do
disagree, and the numbers below are unaffected -- they were measured off the
files themselves. What does not survive is the claim that two model steps
aggregate the region on two different district systems: only ONE of the two
files is read by anything, so `TAZ21RAD07.txt` is an unused vintage shipping
in the run folder rather than a live second mapping. The airport model reads
`TAZ21.dbf`; the VMT report reads a link attribute that is neither.

**Restated priority: 3, not 2.** No step reads the second file, so nothing
downstream can differ because of it. It stays registered because a reader
finding two RAD files in the run folder will assume both are inputs, and
because it was the audit that found the disagreement rather than either step
failing.

**The two mappings agree on 142 of 2,315 TAZs.** Both carry 73 distinct RAD
codes and both put the externals (TAZ 1-30) at RAD 97, so each is internally
sane -- they are two different vintages of the district system, not a corrupt
copy of one. Spot checks: TAZ 32 is RAD 85 in the dbf and 18 in the txt; TAZ
500 is 71 against 30; TAZ 1000 is 18 against 72.

**Why it matters**: the airport model spreads representative survey records
across "compatible" zones, and RAD is the compatibility grouping -- so which
mapping is read changes which zones the airport trips spread over. The VMT
report groups by the other mapping. The two steps therefore aggregate the
region differently, and a reader assuming one district system spans the model
is wrong.

**Reproduce as**: each step reading ITS OWN file, exactly as coded. Do not
unify them. Found by the LOOKUP coverage audit
(`validation/audit_lookups.py`), not by either step failing -- with
`FAIL=0,0,0` neither could fail.

Also settled by the same audit: `TAZ21.dbf` has NO gaps in 1..2315, so the
step-34 lookup cannot miss on any real TAZ. D-01's loose end about TAZs 10
and 14 is a property of the TXT file alone.

---

## D-07 -- A sub-minute or zero skim time gets the MAXIMUM friction factor

**Status**: PENDING | **Priority**: 2 | **Module**: external / airport / CV distribution

**Where**: steps 18 and 43, `LOOKUP FAIL=999999,0,0 ... INTERPOLATE=Y` over
`sacfftpp.txt`, whose keys run 1..200 minutes with no gaps.

A key BELOW 1 returns 999999 -- at or above the largest value anywhere in the
table (the cv2 column's key-1 entry is literally 999999, hbw's is 488,290).
Cube skims carry ZERO on the diagonal and for unconnected pairs, so any pair
the auto skim leaves at zero, and any intrazonal under a minute, enters these
gravity models with the most attractive friction in the system. A key ABOVE
200 returns 0, excluding the pair.

Whether a zero ever reaches the lookup depends on the h08 / md5 auto skims,
which are not in the delivery; the converted skims settle it when they exist.
Until then this is a boundary rule to REPRODUCE exactly: below-range maps to
999999, above-range to 0, and the converted friction lookup must implement
Cube's FAIL semantics rather than a join's null.

**Reproduce as**: explicit boundary handling in the converted distribution
steps, with a count of how many O-D pairs took each boundary branch logged
per run, so the silent case is silent no longer.

---

## D-08 -- The park-and-ride node file the deck writes has no header, and DaySim discards its first line

**Status**: REPRODUCED (corrected, deliberately) | **Priority**: 2 |
**Module**: Initialization.rsc, step 3

**Where**: master script line 444.

    print file=p_r_nodes.dat, form='12L',
          list=recno, ' ', di.2.zone, ' ', di.2.x, ' ', di.2.y, ' ',
               di.2.pnrcap, ' ', di.2.prkcost

Six space-separated values per lot, and **no header line**. DaySim reads that
file as `RawParkAndRideNodePath` with `RawParkAndRideNodeDelimiter=32` and
`ImportParkAndRideNodes=true`.

`RawConverter.ImportParkAndRideNodes` (DaySim source, read 2026-08-17) opens
it and calls `reader.ReadLine()` ONCE, unconditionally, before its read loop.
Every raw reader in `RawConverter` does the same, and the parcel, zone,
household and person readers go further -- they throw
`MissingHeaderException` when the first line is absent. **So the deck's
headerless file silently loses its first park-and-ride lot**, and the loss is
silent because the file is otherwise well formed.

**Reproduced by writing the header, which is the smaller change.** Cube's own
comment at line 413 says the file is "for DaySim use", so the intent is a file
DaySim reads correctly; a header line is what that takes. The content of the
line is DISCARDED without inspection, so it carries the delivered file's own
names (`NodeID ZoneID XCoord YCoord Capacity Cost`) rather than invented ones.

**What changes if it is "fixed" back**: one park-and-ride lot disappears from
DaySim's choice set. On the delivered PNR table that is the first usable
record, a 10-space lot in zone 59.

### Correction, same day: an earlier version of this entry was wrong

It said the file needed EIGHT columns named `id`, `zone_id`, `xcoord`,
`ycoord`, `capacity`, `cost`, `nearest_parcel_id`, `nearest_stoparea_id`, and
that the deck's six columns would fail every column lookup. That is true of
the wrong file. The eight-column form is the CONVERTED file
(`InputParkAndRideNodePath`), which **DaySim writes itself** in
`RawConverter.ConvertParkAndRideNodeFile`, computing `nearest_parcel_id` and
`nearest_stoparea_id` from the parcel and stop-area tables. Only that
converted file is read by name, through `Importer<ParkAndRideNode>`.

The RAW file is read POSITIONALLY -- `row[0]` through `row[5]` -- so the
deck's column ORDER is already correct, and its coordinates need no rounding
either (the raw reader parses with `double.Parse` and rounds afterwards).

The mistake was reading `Importer.cs` and the model's `ColumnName` attributes
and stopping there, without checking whether anything sat between the raw file
and the importer. `RawConverter` does, and `Engine.InitializeWorkingDirectory`
forces it to run whenever the working directory is absent. The lesson is the
one this project keeps relearning: a file's consumer is not always the first
reader you find.

### The other raw files, checked at the same time

Every raw file DaySim reads was checked against the same source, since they
all share the mechanism. **Only `p_r_Nodes.dat` has a problem, and it is the
only one the deck writes.**

| raw file | header | columns read | verdict |
|---|---|---|---|
| `p_r_Nodes.dat` | line 1 discarded | positional `row[0..5]` | **D-08**: the deck writes none |
| `?_raw_parcel_pnr.txt` | required, `MissingHeaderException` | positional: `row[0]` id, `row[1]` x, `row[2]` y, `row[4]` zone | header carried through from the input file. **S-16** covers the 2020 column shift |
| `?_raw_household.txt` | required | positional, `row[15]` is the parcel id | delivered file matches: 19 columns, index 15 is `hhparcel` |
| `?_raw_person.txt` | required | positional, `row[0]` household, `row[1]` person | delivered file matches: 23 columns, `hhno` then `pno` |
| `sacog_taz_indexes.dat` | required | positional `row[0]`, and `row[4]`/`row[5]` only when the row is wider than 5 | delivered file has 4 columns, so the coordinate branch is guarded off |
| `worker_ixxifractions.dat` | **only if `IxxiFirstLineIsHeader`** | positional `row[0..2]` | the config sets that FALSE and the file has no header. Consistent, no defect |

Two properties of those readers are worth carrying into any step that writes
one of these files:

- **They split with `StringSplitOptions.RemoveEmptyEntries`.** One empty field
  shifts every column after it LEFT by one. A writer must emit a value in
  every position, never a blank, and repeated delimiters are safe but
  meaningless.
- **The converted files are the ones read by NAME.** The raw side is
  positional throughout, so column ORDER is what a converted step has to get
  right, and a helpful rename would break it.

---

## D-09 -- 219 links per scenario take a DOUBLE user fee, because the RAD lookup clamps

**Status**: REPRODUCED | **Priority**: 2 | **Module**: HighwaySkimming.rsc

**Where**: master script lines 696-738, the step-8 user fee.

    LOOKUPI[1] = RAD_UserFee.csv
    lookup lookupi=1, name=RAD_UserFee,
    lookup[1]=1, result=2,   ;(RAD ID, Fee Factor default 1)
    ...
    FeeID = li.RAD
    FeeFactor = RAD_UserFee(1, FeeID)
    Link_UserFee = (UserFeePerMile * FeeFactor) + PeakAdj

No `FAIL` is coded, so Cube's default applies: a key below the lowest row
CLAMPS to that row rather than returning zero.

Measured 2026-08-17 across all three converted networks:

| | |
|---|---|
| `RAD_UserFee.csv` keys | 74 rows, 1..99, with 25 gaps inside the range |
| links whose RAD lands in a gap | **0** |
| links with `RAD = 0`, below the lowest key | **219**, in every scenario |
| what those links get | RAD 1's row: fee factor **2.0**, peak +0.004, off peak -0.004 |

The deck's own comment says the fee factor's default is 1, so a link with no
RAD assigned getting 2.0 -- the largest factor in the table -- is not what
the author described. It is what Cube does.

**Effect**: `Link_UserFee` feeds `AOCost = distance * (CostPerMile +
Link_UserFee)`, which enters both the skim impedance and the reported cost
cores, on those 219 links, in all nine periods and all three VOT classes.

**Reproduce as**: an explicit clamp. The converted step selects `RAD <= the
lowest key` for the lowest row and `RAD >= the highest key` for the highest,
so the 219 links get RAD 1's values exactly as Cube gives them. A join would
have returned null here, and null is not what Cube returns.

**The fix, if it is ever wanted**: code `FAIL=1,1,0` (or whatever factor the
author intended for an unassigned RAD) in the lookup, or add a RAD 0 row to
the CSV. Both are data changes, not code changes.

---

## D-10 -- A trip is admitted to VOT class 1 at 7.23 and then assigned at 7.25

**Status**: REPRODUCED | **Priority**: 2 | **Module**: DaySimOutputs.rsc

**Where**: master script line 1942, against lines 62-64.

Line 1942, inside step 26, sorts each DaySim trip into a value-of-time class:

    vot = max(1.00, vot)
    if (vot <= 7.23)       votclass = 1     ;first quintile
    elseif (vot <= 16.85)  votclass = 2     ;middle three quintiles
    else                   votclass = 3     ;last quintile

Lines 62-64, at the head of the deck, set what each of those classes is
WORTH when it reaches the skim and the assignment:

    tolls.ivot1 = 60/ 7.25   ;33rd percentile ; 0.1205 dollars per minute
    tolls.ivot2 = 60/16.85   ;66th percentile ; 0.2808 dollars per minute
    tolls.ivot3 = 60/38.80   ;90th percentile ; 0.646 dollars per minute

The class 2 boundary agrees exactly, 16.85 in both places. The class 1
boundary does not: 7.23 against 7.25. There is no reading on which the two
are meant to differ, and 7.23 appears nowhere else in the deck, in either
auxiliary script, or in any delivered input.

**Effect**: a trip whose value of time falls in the two-cent window between
7.23 and 7.25 dollars an hour is put in class 2 and then assigned as though
it valued time at 16.85 dollars an hour, which is a 2.3-fold overstatement.
The window is narrow, so the count is small, but the misvaluation on each
one is not small, and those trips carry a different toll response for the
whole run.

The comments disagree too. The classification calls the bands quintiles
(20 / 60 / 20) and the parameters call them the 33rd, 66th and 90th
percentiles. That one changes nothing and is noted so it is not mistaken for
a second defect.

**Reproduce as**: `Args.VOTClassBreak1`, defaulting to **7.23**, kept
separate from `Args.VOTBreak1` (7.25) in the registry so the two cannot be
silently unified. `max(1.00, vot)` is reproduced as well: the delivered trip
file's lowest `vot` is 0.126 dollars an hour, and every value below 1.00 is
lifted before the test.

**The fix, if it is ever wanted**: set `Args.VOTClassBreak1` to 7.25. One
parameter, no code change. Ask SACOG which of the two numbers is the
intended one before doing it -- 7.23 could in principle be the real quintile
boundary and 7.25 the rounded assignment value, in which case the defect is
the comment and not the number.

---

## D-11 -- Step 29 rotates the day by three hours, on data that is not offset

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

**Where**: master script lines 2263-2265, inside step 29.

    ; Convert time to SP convention
      deptime = (deptime + 1440 - 180) % 1440
      arrtime = (arrtime + 1440 - 180) % 1440

with the fields read a few lines above under the comment "minutes since
start (3am?)", question mark in the source.

Step 26 reads the SAME two columns of the same file and its comment says
"minutes since midnight 0...1440", with no shift applied.

**Measured 2026-08-17 on the delivered `_trip.tsv`** (9,467,559 rows): both
`deptm` and `arrtm` run 0 to 1439. DaySim writes them as minutes since
midnight. So step 26 is right, step 29's question mark was the correct
instinct, and the shift rotates the day by three hours against data that
carries no offset.

**Effect**: two things, and only one of them is cosmetic.

- The interval index in the park-and-ride load profile is displaced by 180
  minutes, so a peak that really occurs at 08:00 is recorded at 05:00.
- More than a relabelling: the shift changes WHICH tours look like they
  straddle the end of the day, because the wrap test is `loadstart <=
  loadend` on the shifted values. A tour that parks at 07:00 and leaves at
  18:00 does not wrap either way, but one that parks at 22:00 and leaves at
  02:00 changes branch. That is a different accumulation loop, not a
  different label on the same one.

It does NOT move `TotLoad`, `MaxLoad` or `TotTours`, which are sums and
maxima over the whole day.

**Nothing reads the output.** `pnrtrips.dbf` and `pnr_tot_load.txt` are
written by this block and read by no block in this deck and by neither
auxiliary script, which is why this is priority 3 rather than priority 1.

**Reproduce as**: `DSO Shift To SP`, one subtraction on a whole vector
rather than a modulo, because the measured input range wraps at most once.

**The fix, if it is ever wanted**: delete the two lines and pass `deptm` and
`arrtm` through. One-line change in `DSO Write PNR Trips` and one in
`DSO PNR Load Profile`.

---

## D-12 -- `pnrtrips.dbf` declares a VOT class column and never writes it

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

**Where**: master script line 2217 declares the column, and lines 2267-2273
are where it would have been filled:

    FILEO reco[1] = pnrtrips.dbf,
        fields=...,votclass(2.0),trexpfac(7.2)
    ...
      ; Select value-of-time class from specific value
      ; ***Also, place non toll-users to one special VOT, when defined ***
      ;if (vot <= 0)
          ;votclass=1
      ;else
          ;votclass=1   ;real values to be determined, just use one class for now
      ;endif

Every line of the assignment is commented out, and the commented version is
itself a stub: both branches set 1.

Cube's rule for an unassigned `RECO` field is explicit -- "For RECO fields
that are not assigned a value in the script or do not have a matching RI.
variable, they will be left empty in the output record" -- so this is not a
zero. Every row of `pnrtrips.dbf` carries a blank there.

**Effect**: none downstream, because nothing reads the file. It matters
because someone opening `pnrtrips.dbf` sees a column that looks like data
and is not, and because step 26 computes a real `votclass` for the same
trips a few hundred lines earlier.

**Reproduce as**: the column is declared in the output schema and never
assigned, so it exports null.

**The fix, if it is ever wanted**: join `votclass` from `alltrips` on the
trip `id`, or recompute it here the way step 26 does. Either is a few lines
in `DSO Write PNR Trips`.

---

## D-13 -- The park-and-ride pairing carries state across records, and the state is not per person

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

**Where**: master script lines 2284-2312, inside step 29.

    ; Summary accumulation of person-tours by P&R
      if (mode=3,4,5 && dpurp=10)
              loadindex = PNR(2,dpcl)
              TotTours[loadindex] = TotTours[loadindex] + trexpfac
      endif

    ; Zone-level P&R accumulations
    ;    *** presumes records are in chronological sequence, properly matched,
    ;        and that tours crossing the "midnight" time are in order from
    ;        leave home to arrive home ***
      if (mode=3,4,5 && dorp=1)
          if (dpurp=10)       ;drive to P&R
              loadstart = arrtime+1
              TotLoad[loadindex] = TotLoad[loadindex] + trexpfac
          elseif (opurp=10)   ;depart P&R
              loadend = deptime+1
              ...
              Load[loadindex][intv] = Load[loadindex][intv] + trexpfac

Cube variables persist from one input record to the next, and this block
depends on it. A depart-park-and-ride leg is charged to whatever lot
`loadindex` holds and whatever minute `loadstart` holds, both set by an
EARLIER record. Nothing ties them to the same person, the same tour or even
the same day. The deck's own comment states the presumption.

Two further points that are easy to miss, and both are reproduced:

- **The two carries are not the same carry.** `loadindex` updates on every
  mode 3, 4 or 5 record whose destination purpose is park-and-ride, driver
  or passenger. `loadstart` updates only on the ones that are also driving
  (`dorp=1`). So a passenger's drive-to leg moves the lot without moving the
  start minute, and the next depart leg pairs a new lot with an old minute.
- **A lookup miss reads array index zero.** The lookup is declared
  `fail=0,0,0`, so a parcel that is not a lot returns 0 and Cube then reads
  `TotTours[0]` and writes `Load[0][...]`. Cube's arrays tolerate a
  subscript of zero: the read returns 0 and the write is discarded. GISDK
  raises on it, so index 0 is guarded here, and the guard drops the
  contribution -- which is what Cube does with it.

**Effect**: the load profile per lot can be attributed to the wrong lot or
built from a wrong start minute wherever the file order breaks the
presumption. `TotTours` and `TotLoad` are unaffected, because both are keyed
on the record that sets `loadindex` rather than on a carried value.

Nothing reads the output, so this is priority 3. It would be priority 1 if
the lot loads ever fed a parking-constraint step.

**Reproduce as**: `DSO PNR Load Profile` keeps `loadindex` and `loadstart`
as ordinary variables across a sequential loop over the park-and-ride drive
legs IN FILE ORDER. That is the one per-record loop in `DaySimOutputs.rsc`
and it exists for exactly this reason. The subset is 8,408 records on the
delivered run, so the sequential pass is cheap; the filter to it is safe
because every record that sets or reads the carried state is inside it.

**The fix, if it is ever wanted**: pair the two legs on `hhno`, `pno` and
the tour, which DaySim writes and this block already reads. That is a real
behaviour change and must not be made silently.

---

## D-14 -- An unconnected zone pair looks maximally attractive to the commercial vehicle model

**Status**: REPRODUCED | **Priority**: 2 | **Module**: AuxiliaryDemand.rsc

**Where**: master script lines 3312-3333, step 43.

    LOOKUP  FAIL=999999,0,0  LIST=N, FILE=..\input\sacfftpp.txt, NAME=FF,
            LOOKUP[1]=1, RESULT=8,
            LOOKUP[2]=1, RESULT=9,
            INTERPOLATE=Y, SETUPPER=N
    ...
    mw[8] = mi.1.1 + 2
    gravity purpose=1, los=mw[8], ffactors=FF, losrange=1-200

This is **D-07's hazard reached by a different route**, and unlike step 18's
it is reachable, so it is registered separately rather than folded in.

D-07 is about the `FAIL[1]=999999` branch: an impedance below the table's
range returns the largest friction factor in it. That branch cannot fire
here, because the flat two-minute terminal time floors the impedance at 2.

The problem is what the value 2 gets instead. The highway skim returns **0**
for a pair with no path (Cube's `noaccess=0`, which the converted skim
reproduces). Two minutes is INSIDE `losrange=1-200`, so the cell is
distributed rather than excluded, and it lands on the top of the table:

| minutes | column 8 (2-axle) | column 9 (3-plus-axle) |
|---|---|---|
| 1 | 999999 | 970446 |
| 2 | 999999 | 941765 |
| 3 | 900746 | 913931 |
| 200 | 1.036 | 2478.7 |

So an unreachable pair receives the maximum friction factor the table
contains, against a value five to six orders of magnitude smaller at the far
end. In a doubly-constrained gravity run that pulls commercial vehicle trips
onto pairs the network cannot serve, and pulls them away from pairs it can.

**Effect**: bounded by how many zone pairs the midday skim leaves at zero,
which is not knowable until the converted skim has run. On a fully connected
network it is zero pairs and this entry is dormant. Any pair the exclusion
groups of S-15 cut off, or any centroid without a connector, makes it live.

**Reproduced as coded.** The impedance is the skim plus two minutes, with no
guard, exactly as the source computes it.

**Detect it rather than assume it.** The converted step should count the
cells whose midday skim is zero and log them, so a run where this is
material says so instead of hiding. That count is not written yet and is in
TODO.md.

**The fix, if it is ever wanted**: exclude unreachable pairs before the
gravity run, either by setting their impedance above 200 (which `losrange`
then removes, the same mechanism the 32767 through-trip barrier uses) or by
coding a `FAIL` that returns zero friction for them. Both are one line, and
both change results, so neither is taken here.

---

## D-15 -- The airport compatibility matrix segments trips on the wrong entity's income

**Status**: REPRODUCED | **Priority**: 1 | **Module**: AirportModel.rsc

**Where**: master script line 2762, inside Cube step 35's `jloop`.

Step 35 builds the matrix that says how much of each zone's home-based
airport demand each survey record is eligible to represent. The class is
chosen from two survey attributes, income and auto sufficiency:

    if (zi.2.hbnhb[j] = 1)                          ;HB
        IncLT50k=0
        if (zi.2.hhinc<4) IncLT50k = 1
        AuLTpers=0
        if (zi.2.hvehs[j]=0) AuLTpers = 1
        if (zi.2.hvehs[j]=1 && zi.2.hsize[j]>1) AuLTpers = 1
        mw[1]=hbtg[(2-IncLT50k)*10+(AuLTpers+1)]
    endif

**`zi.2.hhinc` carries no subscript and every other survey reference in the
block carries `[j]`.** `zdati[2]` is `airportsurvey.dbf` keyed `z=RNO`, so a
subscript on it selects a SURVEY RECORD. With no subscript Cube supplies I --
Bentley's Matrix variable reference: "ZI.n.name -- Value from the ZDATI[n].name
matrix; the zone index (not explicitly expressed) will be supplied as I."

So the income test reads the ORIGIN ZONE NUMBER as though it were a record
number. Two regimes follow, and the second is the larger:

- **Origin zone at or below 786**: it reads some unrelated survey record's
  income. Which record is decided by the origin's zone number and has no
  relation to record `j`.
- **Origin zone above 786**: no record exists at that number, Cube's zonal
  reader returns zero, zero is below 4, so `IncLT50k` is 1 and the income
  class is 1. That is 1,529 of the 2,315 zones, which is most of the region.

The effect is that the home-based airport trip classes 21 and 22 -- the
50,000-and-above income classes -- receive almost nothing outside the first
786 zones, and the class split inside those zones is scrambled rather than
merely shifted. The four classes carry different trip rates (0.0060 to 0.0269
per household) and feed different mode-choice segments downstream, so this
moves both the total and the mode split.

**The contradiction in Bentley's own page, resolved.** The same document says
at its FILEI narrative: "If there is no subscript specified, the current value
of J is used", covering MI and ZI together. That sentence and the per-construct
one above cannot both be right. The per-construct statement governs, and the
deck itself settles it independently: step 35's closing guard reads
`if (zi.1.p1 = 0)` unsubscripted and `if (zi.1.a1[j] = 0)` subscripted, under
the comment "Zero out row and columns with no trips". `P1` is the ROW target
and `A1` the COLUMN target, so the unsubscripted form is the row, which is I.

**Reproduce as**: read the survey income framed onto the ZONE vector -- record
`z`'s income at zone `z`, zero where the zone number exceeds the record range
-- and let the class vary by origin. `AM Compatibility Matrix` assembles each
survey record's column from the two candidate class vectors for exactly this
reason; a correct implementation would pick one class per record and write a
single vector.

**The fix, if it is ever wanted**: `zi.2.hhinc[j]`. One subscript. Step 37
already codes the same test correctly (`zi.1.hhinc[j] <4`), so the corrected
form is in the deck twenty lines away.

**What changes if fixed**: the home-based class split changes region-wide,
every downstream airport volume with it. Do not fix without a paired run.

---

## D-16 -- The airport park-and-ride skim labels the drive-alone toll `audist`

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AirportModel.rsc

**Where**: master script line 2452 against 2500, Cube step 31.

    fillmw mw[1] = mi.1.1
    fillmw mw[2] = mi.2.1, mw[3]=mi.2.2       ;auto skims
    ...
    mw[14][jj] = mw[14][jj] + share * mw[3][k]
    ...
    fileo mato[1]=skim.pnr.airport.mat, mo=7-16,
        name=ivtt,walk,iwait,xwait,fare,brds,autime,audist,comptime,parkzone

`mi.2` is `skim.auto.md5.1.mat`, whose cores are written at line 699 in the
order `dati, tollda, dadi, s2ti, tolls2, s2di, s3ti, tolls3, s3di, daac,
s2ac, s3ac`. So core 1 is the drive-alone TIME and core 2 the drive-alone
TOLL. Distance is core 3.

`mw[3]` therefore accumulates the toll, and `mo=7-16` names its output core
`audist`. Step 30, thirty lines above, reads the same two quantities BY NAME
(`mi.1.dati@perau@_1` and `mi.1.dadi@perau@_1`) and gets them right; step 31
switches to core numbers and slips.

**Nothing reads it.** Step 37 takes `autime`, `ivtt`, `iwait`, `xwait`,
`walk`, `fare` and `brds` out of this file and never `audist`, and no other
block opens it. The defect is a mislabelled output core, not a wrong number
anywhere downstream -- which is exactly why it has survived.

**Reproduce as**: read the auto skim's core 2 into the core named `audist`,
which is what `AM PNR Choice` does through `AM Auto Core(..., "tollda")`.

**The fix, if it is ever wanted**: `mw[3]=mi.2.3`, or rename the output core
`autoll`. Which of the two is right depends on whether anyone ever intended to
use an access distance, and nothing in the deck says.

**What changes if fixed**: nothing today. It becomes load-bearing the moment
something reads `audist`.

---

## D-17 -- The airport drive-access cost carries the origin's parking charge, not the lot's

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AirportModel.rsc

**Where**: master script line 2400, Cube step 30.

    AuCost = (AuDist*(@CostPerMile@ + @Link_UserFee@)+ zi.2.prkcost/2)*TDVehPerPers

    if (AuTime > 0 && zi.2.pnrcap[j]>0)
        mw[1] = exp(-0.07*(wtAutoTime*AuTime + wtWalkTime + wtCost*AuCost))

`mw[1]` is the exponentiated cost of driving from origin I to a candidate lot
J, and its guard is on `pnrcap[j]`, so J is the lot. The parking charge in the
cost should therefore be the LOT's. It is not: `zi.2.prkcost` carries no
subscript and Cube supplies I (see D-15 for the citation and for why the
contradicting sentence in the same document does not govern).

Note that the two capacity tests on the lines around it ARE subscripted,
`pnrcap[j]` and `pnrcap[i]`, deliberately and correctly. Only the cost term
was left bare.

**Bounded by the data.** `prkcost` is nonzero only on a zone that is itself a
coded park-and-ride lot: 91 lot records over 2,315 zones. So the term is zero
on the overwhelming majority of origins and wrong on the rest, where it adds
that origin's own parking charge to the cost of driving anywhere. It shifts the
lot shares for travellers whose home zone contains a lot.

Step 31 separately adds `zi.1.prkcost[k]` to the fare, correctly subscripted,
so the lot's parking cost DOES reach the composite skim. It just does not
reach the choice.

**Reproduce as**: multiply by the ORIGIN-oriented parking-cost vector.
`AM PNR Exp Utility` uses `v_prk` rather than `v_prk_o` for this and nothing
else, and says so at the line.

**The fix, if it is ever wanted**: `zi.2.prkcost[j]/2`.

**What changes if fixed**: the lot choice shifts for origins that are lot
zones, which changes the composite drive-access skim and the airport mode
split that reads it.

---

## D-18 -- The airport generalized cost adds a bare 2 where a walk time belongs

**Status**: REPRODUCED | **Priority**: 2 | **Module**: AirportModel.rsc

**Where**: master script line 2408, Cube step 30.

    mw[1] = exp(-0.07*(wtAutoTime*AuTime +
        wtWalkTime +                    ; *** terminal time***  *(zi.1.ptime)/100 +
        wtCost*AuCost))

`wtWalkTime` is a WEIGHT, set to 2 at line 2387 beside `wtAutoTime = 2`. Every
other weight in the block multiplies a quantity. This one is added on its own,
because the quantity it was meant to weight -- the origin's terminal time --
is commented out on the same line, and the zonal file that would have supplied
`ptime` is commented out fourteen lines above (`;zdati[1]=.\?zbas.dbf`).

So the drive-access generalized cost gains a flat 2 minutes on every
origin-lot pair rather than a weighted terminal time that would vary by
origin. A constant inside `exp()` is a constant FACTOR on every utility, so it
cancels out of the share calculation exactly -- but it does NOT cancel out of
the logsum, and `mw[15]`, the composite time step 37 uses, is
`ln(denom)/(-0.07)` less a cost term. Every airport composite time is therefore
2 minutes lower than the model intended, uniformly.

Related and recorded here rather than separately: `wtWaitTime` and
`wtXferTime` are set at lines 2388-2389 and never used at all -- the transit
utility at line 2416 uses the skim's own composite time and the component
terms below it are commented out. Those two are inert (I-26); this one changes
a number.

**Reproduce as**: `wt_walk_time` added as a bare term, which is what
`AM PNR Exp Utility` writes.

**The fix, if it is ever wanted**: there is no fix available without the
terminal-time data. `?zbas.dbf` is not in the delivery and nothing writes it.
The honest correction is to DROP the term, which lowers every composite time by
a further 2 minutes, not to restore it.

**What changes if fixed**: every airport composite time moves by 2 minutes and
the mode split moves with it. The lot shares do not move.

---

## D-19 -- The unusable-link guard leaves those links open to one assignment class

**Status**: REPRODUCED | **Priority**: 2 | **Module**: HighwayAssignment.rsc

**Where**: master script lines 3736-3755, Cube step 49's `PHASE=LINKREAD`.

    if (li.USECLASS == 0) ADDTOGROUP=1        ;GENERAL PURPOSE
    if (li.USECLASS == 2) ADDTOGROUP=2        ;HOV2+
    if (li.USECLASS == 3) ADDTOGROUP=3        ;HOV3+
    if (li.USECLASS == 4) ADDTOGROUP=4        ;HOV3+

    if (li.speed = 0)
        ADDTOGROUP=1  ADDTOGROUP=2  ADDTOGROUP=3  ADDTOGROUP=4
    endif
    if (li.capclass = 99)
        ADDTOGROUP=1  ADDTOGROUP=2  ADDTOGROUP=3  ADDTOGROUP=4
    endif

The second and third blocks are plainly a guard: a link with no speed, or in
capacity class 99, cannot carry traffic and is put into every group so that
every class excludes it.

**It does not work, because one class excludes nothing.** The four paths
declare:

    imped_da   EXCLUDEGRP=2,3
    imped_c3   EXCLUDEGRP=2,3,4
    imped_s2   EXCLUDEGRP=3
    imped_s3   (no EXCLUDEGRP at all)

A link is removed from a path when it is in a group that path excludes. The
shared-ride-3 path excludes no group, so putting a link into all four groups
does not hide it from that path. Zero-speed and capacity-class-99 links are
therefore available to the three shared-ride-3 classes and to nothing else.

Group 1 is decorative for the same reason: no path excludes it, so `USECLASS 0`
membership never removes anything.

**What it costs depends on the network and is not knowable until one runs.**
Capacity class 99 carries `SPDCAP CAPACITY[99]=0`, so these links have zero
capacity as well as zero speed. What Cube's delay function does at `V/C` with
`C = 0` is not documented, and the answer decides whether this is a routing
distortion or a numerical one. Two things are worth measuring on the first run:
how many links carry `speed = 0` or `capclass = 99`, and how much
shared-ride-3 volume lands on them.

**Reproduce as**: an `ExclusionFilter` per class built from the groups that
class excludes, and NO filter on the shared-ride-3 classes.
`HA Exclusion Filters` returns null for `S3` and says why at the line.

**The fix, if it is ever wanted**: add the guard's condition to the S3 filter
directly, since there is no `EXCLUDEGRP` to extend. One clause.

**What changes if fixed**: shared-ride-3 paths stop using zero-speed and
zero-capacity links. Direction of the change is clear, magnitude is not.

---

## D-20 -- The walk intrazonal distance is computed from the wrong core

**Status**: REPRODUCED | **Priority**: 2 | **Module**: BikeAndDailyVolume.rsc

Deck lines 1436-1443, at the end of the bike skim. Seven intrazonal values
are computed, one per output core, and the seventh reads the sixth's:

```
iz1=lowest(1,1,0.0005,10000)*0.5
iz2=lowest(2,1,0.0005,10000)*0.5
iz3=lowest(3,1,0.0005,10000)*0.5
iz4=lowest(4,1,0.0005,10000)*0.5
iz5=lowest(5,1,0.0005,10000)*0.5
iz6=lowest(6,1,0.0005,10000)*0.5
iz7=lowest(6,1,0.0005,10000)*0.5     <- SIX, where every sibling reads its own
```

Then `jloop j=i` writes `mw[7] = iz7`, so `WALKDIST`'s diagonal is set from
`dist04`.

**Why it is a defect and not a convention.** The pattern is six identical
lines and a seventh that breaks it, in a block whose whole shape says "each
core fills its own diagonal". `lowest(6,...)` and `lowest(7,...)` differ by
one character. There is no reading under which the intrazonal WALK distance
should come from the distance ridden on very high-volume roads.

**What Cube actually computes.** `mw[6]` is `dist04`: the distance travelled
along the chosen bike path on roads carrying more than 25,000 vehicles a day
with a bike lane, or more than 20,000 on a gauntlet facility. It is ZERO on
most pairs -- it only accumulates on the worst links. `lowest` takes the
lowest value at or above 0.0005, so it skips those zeros and finds the
smallest non-zero `dist04` in the row. On a zone whose row has NO non-zero
`dist04` at all, there is nothing to find and the intrazonal comes out zero.

So `WALKDIST`'s diagonal is one of two wrong things, depending on the zone:
half the shortest scrap of very-high-volume road exposure anywhere in its
row, or nothing at all.

**MEASURED ON BOTH FEEDBACK ITERATIONS 2026-08-22, and which of the two
dominates is the OPPOSITE of what the first iteration suggested.** The step
logs the count every run:

| scenario | pass | daily volume on | zones taking the zero |
|---|---|---|---|
| `mtp_2035` | iteration 1 | 0 of 22,147 links | **2,315 of 2,315** |
| `mtp_2035` | iteration 2 | 17,713 of 22,147 links, highest 156,192 | **0 of 2,315** |
| `base_2020` | iterations 1-3 unloaded | 0 of 22,137 links | 2,315 of 2,315 |
| `base_2020` | loaded, three passes | 17,168 / 17,133 / 17,131 of 22,137, highest 161,201 / 154,222 / 150,646 | **9 of 2,315** |

**`base_2020` CONFIRMS the conclusion and refines the number**, read from the
run log 2026-08-27. The zero branch does not vanish on a loaded network, it
collapses to a handful: nine zones, 0.4%, stable across all three loaded
passes. Those are zones whose entire row reaches no very-high-volume link at
all. So the defect's real shape is what the 2035 measurement said -- a
plausible non-zero walk distance from the wrong quantity -- on 99.6% of zones,
with the zero branch surviving on the rest rather than disappearing.

On iteration 1 no link carries a volume, so no link qualifies as
very-high-volume, so `dist04` is zero on every pair and every zone takes the
zero branch. That is an artifact of an unloaded network, not of this defect.

**On a loaded network the zero branch does not fire at all.** Every zone gets
the other wrong thing: half the shortest non-zero high-volume-road exposure in
its row. So the defect's real shape is a plausible non-zero walk distance
derived from the wrong quantity, which is strictly harder to notice than a
zero, and any description of it that leads with "comes out as zero" describes
the case that does not happen on a converged run.

This is a good example of why an unconverged iteration is not evidence about a
defect's magnitude. The count is logged every iteration precisely so the two
can be told apart.

**Who reads it.** DaySim, twice. Its roster maps
`skim.bike.omx/data/WALKDIST` to both `distance, walk` and `time, walk`, the
latter at a factor of 20, which is three miles an hour. Intrazonal walk
distance is what short-trip mode choice sees for a trip that begins and ends
in the same zone, and those are exactly the trips most likely to be walked.

**The exact fix**: change the core index from 6 to 7 -- in the conversion,
add `"WALKDIST"` to the `Core` list on the `CalculateIntrazonals` call in
`BK Skim` and delete the two lines that copy `dist04`'s diagonal across.
One-line change on either side.

**What changes if fixed**: every zone's intrazonal walk distance, to half its
nearest walkable neighbour. `BK Skim` logs how many zones currently take a
zero from the defect, which is the count that sizes it.

## D-21 -- Bike and walk paths may route through zone centroids

**Status**: REPRODUCED | **Priority**: 2 | **Module**: BikeAndDailyVolume.rsc

Both `PATHLOAD` statements in the bike skim carry `THRUNODE=31` (deck lines
1423 and 1431). Bentley defines it as

> Sets the minimum node number allowed to be included in the path building
> process. ... The default value is ZONES+1. The default value excludes
> centroids as intermediate points of a path.

SACSIM has 2,315 zones, so the default would be 2316 and would bar every
centroid. At 31 only nodes 1-30 are barred -- the external stations -- and
**all 2,285 internal zone centroids become legal through-nodes**. A bike or
walk path may therefore enter a zone on one centroid connector and leave on
another, using the pair as a shortcut between two parts of the network.

It is coded on the bike skim and NOWHERE ELSE in the deck. Every auto skim
and the assignment take the default.

**There are two readings and the register carries both.**

*It is a defect.* A centroid connector is an abstraction of the local streets
that provide access to a zone, not a road. Letting a path traverse two of
them invents connectivity that does not exist, and it shortens paths
systematically wherever the real network is sparse. This is the standard
reason every travel model designates centroids in the first place.

*It is deliberate.* The bike network has already deleted freeways, ramps and
their kin (`capclass mod 10` in 1, 6, 8, 9), and what is left is arterials
and locals. On a network thinned that far, barring centroids can disconnect
neighbourhoods that a cyclist can plainly ride between. Setting the bound at
31 rather than 1 -- keeping the external stations barred -- reads like a
considered choice rather than a slip, and 31 is the same internal-zone
boundary the transit access block uses.

**What would settle it**: skim the bike network twice, once with only zones
1-30 designated as centroids and once with all 2,315, and compare. If the
generalized distances barely move, the deck's setting is harmless and the
question is closed. If they collapse, it is doing real work and SACOG should
be asked whether it was intended. The run is minutes and the comparison is a
matrix diff.

**Reproduced as**: `Network.Settings.CentroidFilter` on the bike network
selects only `ID <= Args.ExternalZoneMax`, which is the exact inverse of what
every other network in this model does. `BK Build Network` says so at the
call site, because the next reader will otherwise "fix" it.

**The exact fix, if it is ever wanted**: designate all centroids, i.e. the
same filter every other network uses.

## D-22 -- Switched-off links carry a toll segment id, so the toll optimizer prices against a 9999-minute travel time

**Status**: REPRODUCED | **Priority**: 2 | **Module**: HighwayAssignment.rsc

The toll optimizer decides each segment's next toll by pricing the time its
tolled facility saves against the free alternative:

```
tseg_time_saved = tseg_gp_time - tseg_toll_time
tseg_vottoll    = tseg_time_saved / 60 * avg_vot
```

and it builds both sums in `PHASE=LINKMERGE` (deck lines 3918-3960) with no
filter at all beyond a nonzero id:

```
if (TOLLID > 0)
    tseg_toll_time[TOLLID] = tseg_toll_time[TOLLID] + TIME_1
```

**205 of the 598 tolled links are capacity class 99**, which is Cube's
switched-off class, and `LINKMERGE` adds every one of their travel times to
the segment's own. A link no path can use therefore sets the price of a
facility.

### THE MAGNITUDES IN THIS ENTRY WERE REWRITTEN AFTER D-37, and the conclusion did not move

**The original evidence read "the sums are exact multiples of 9999".** That was
the CONVERSION's number and not Cube's: the delay function was being fed the
dead-link sentinel (D-37), so the optimizer saw 9999-minute travel times that
Cube never sees. With the free-flow slot corrected, the assignment writes a
real congested time back to every link and the same sums fall by three orders
of magnitude.

**What did not change is the defect.** A switched-off link still contributes
its whole travel time to a segment it cannot carry traffic on, and the branch
outcome is the same on every affected segment. Both sets of numbers are shown
because the difference between them is the measurement of a different defect,
not of this one.

Measured on `mtp_2035`, period `h07`, off the built network and
`nexttoll_h07.bin`, after iteration 3:

| | before D-37 | after |
|---|---|---|
| toll segments | 79 | 79 |
| links with a nonzero `AB TOLLID` | 598 (393 capclass 8, **205 capclass 99**) | same |
| links with a nonzero `BA TOLLID` | 0 -- this network prices one direction only | same |
| segments containing at least one switched-off tolled link | 33 of 79 | 33 of 79 |
| segments whose implied toll comes out NEGATIVE | 33 to 34 of 79, by pass | **34 of 79** |
| most negative implied toll | -$77,120.90 | **-$219.08** |
| segments whose summed segment time still reaches 999+ | most of the 33 | **none** |

The negative count moves between 33 and 34 across the five toll passes and the
structural count -- segments containing a switched-off tolled link -- is 33.
The difference is not a defect: a segment can be legitimately slower than its
free alternative on a given pass, and one is.

**The escalation branch does NOT compound this, and that was worth checking
rather than assuming.** The optimizer doubles a toll when
`iniDA > vottoll and maxvoc > 0.8`, and a hugely negative `vottoll` makes the
first half of that test true by construction, so a poisoned segment that is
also congested would double its toll every pass. Measured on h07: 33 segments
negative, 10 segments above the 0.8 congestion threshold, and **zero in both
sets**. The damage is confined to the `else` branch -- tolls driven to their
floor -- on this scenario and period. It is a coincidence of the data rather
than a property of the algorithm, so it is worth re-reading on another period
or scenario before relying on it.

#### Most of it is harmless, and three segments are not

Of the 33, **thirty have no live tolled link at all** -- the priced facility
does not exist in this scenario, its links are switched off, and whatever toll
the optimizer computes is apportioned onto links no path can use. Wrong, and
free.

**Three segments carry both live and switched-off links**, and those are where
a real facility is mispriced:

| segment | live tolled links | switched-off | `tolltime` | `gptime` | implied toll |
|---|---|---|---|---|---|
| 6 | 8 | 1 | 45.67 | 4.86 | -$12.10 |
| 45 | 2 | 24 | 747.82 | 14.74 | -$217.48 |
| 46 | 2 | 26 | 754.13 | 15.65 | -$219.08 |

(Before D-37 the same three read 10,001.79 / 239,976.85 / 259,974.88 against
implied tolls of -$2,965.49, -$71,188.67 and -$77,120.90. Same segments, same
sign, same branch.)

Segment 6 is the clearest: eight live tolled links whose real travel time sums
to a few minutes, against a free alternative at 4.86. The honest time saving is
a couple of minutes, which at the optimizer's own $17.80/hour is a toll under a
dollar. One switched-off link sharing the id turns that into -$12.10, and the
branch below sends the toll to its FLOOR instead:

```
if (iniDA > vottoll and maxvoc > 0.8)  nextDA = min(iniDA*2.0, maxDA)
else                                   nextDA = max(min(vottoll, maxDA), minDA)
```

With `vottoll` negative the first test's left half is always true, so the
outcome turns on congestion alone. Segment 6 measured `maxvoc` 0.219 after
iteration 3 and 0.348 before, both well under the 0.8 threshold, so it takes
the `else` branch and lands on `minDA`.
A live, uncongested priced facility is therefore driven to its minimum toll
every pass, and because each pass moves halfway there
(`avgTollDA = (iniDA + nextDA)/2`) it decays toward the floor across the five
toll loops rather than arriving in one step.

#### Reproduced, and the evidence is a source read rather than an inference

`HA Optimize Tolls` accumulates exactly what `LINKMERGE` accumulates, over the
same links, with the same absence of a filter. This is not a conversion
artifact: the AB/BA question was checked and settled -- `BA TOLLID` is zero on
every link in the network, so the converted code's two-direction accumulation
adds nothing Cube does not have, and the `0 links repriced` the BA
apportionment reports is correct rather than a fault.

**What would fix it, if SACOG wants it fixed**: exclude a link from both sums
when it is one Cube step 1 already declared dead -- `spdcurv = 0`, equivalently
`AB_FFTIME >= 999`. (`spdcurv = 0` is the durable test. The free-flow time is
the same condition on this data, but only `AB_FFTIME` carries the sentinel now:
`AB_T0` never does, by D-37.) That is one condition in one place and it changes no
segment that has no switched-off links, which is 46 of 79.

**Not taken here.** It moves the toll on three live facilities and therefore
the assigned volumes around them, and this conversion reproduces source
behaviour rather than correcting it. It is worth putting to SACOG as a
question, because a toll segment id on a switched-off link is more likely an
oversight in network coding than a modelling intention, and their own runs
carry the same result.

## D-23 -- The pathtype remap in the transit binning step is dead code, so pathtype-0 trips are dropped

**Status**: REPRODUCED | **Priority**: 3 | **Module**: TransitDemand.rsc

**Where**: deck lines 4341-4345, Cube step 58.

```
pathtype = ri.pathtype
if (ri.pathtype=0)
    pathtype=1
endif
```

`pathtype` is also a declared `RECO` field on all six of that block's
outputs, so the three lines LOOK like they write the column. Bentley's
`RECOFIELDS` rule
(`cube_voyager/matrix_program/222_control_statements.md`) says the `RO.`
prefix may be dropped only when the name "has no matching RECI variable and
it is not referenced with the RO. prefix anywhere in the script". This block
reads `RI.pathtype`, so the input file HAS a field of that name, the first
condition fails, and the bare `pathtype` is an ordinary local. `RO.pathtype`
meanwhile already holds the input value, copied in when the record was read.

**So the override never reaches the file.** Step 60 then reads the column as
the matrix number M in `pattern=ijm:v`, a pathtype-0 row asks for matrix 0,
and the trip is dropped.

**What it costs.** Measured on the delivered 2020 `_trip.tsv`: of 100,323
transit trips, 21 carry pathtype 0. On `mtp_2035` iteration 3, 3 of 242,011.
Either way it is under a hundredth of a percent, and it is a DROP rather than
a misallocation -- those trips are assigned nowhere.

**Reproduce as**: `TD Trips By Period` passes `pathtype` through unchanged and
`TD Combine` maps only 1, 3, 4 and 5 onto a demand core, so a pathtype-0 row
lands in no core. The step logs the count it dropped.

**The exact fix, if it is ever wanted**: give the bare name its prefix,
`ro.pathtype = 1`, in the zero branch. Those trips then join `allpath`, the
general path class, which is the right home for a trip DaySim gave no path
type. Nothing else changes.

**What is NOT settled**: Cube's own behaviour on `m = 0` in a `pattern=ijm:v`
read. Bentley's MATI and PATTERN pages do not say whether the record is
skipped or the run fails, and no Cube run of this deck is available. Skipping
is the only reading consistent with the model running at all on data
containing pathtype 0, and it is what this conversion does.

---

## D-24 -- The airport transit proration puts trips in periods with no transit service, and inflates the daily total

**Status**: REPRODUCED | **Priority**: 3 | **Module**: TransitDemand.rsc

**Where**: deck lines 4413-4506, Cube step 59.

The block spreads one daily airport transit matrix across the five transit
periods in proportion to the auto time-of-day factors, renormalized onto the
periods that HAVE transit service for the pair:

```
if (mi.1.1 = 0.01-300)  patotav = pa_am4        else patotav = 0
if (mi.2.1 = 0.01-300)  patotav = patotav + pa_md6
...
pafac = mw[1] * patot / (patotav * grtot)
mw[4] = pa_am4 * pafac  + ap_am4 * apfac
mw[5] = pa_md6 * pafac  + ap_md6 * apfac
...
```

**The availability test only reaches the DENOMINATOR.** Nothing gates which
periods receive trips: `mw[4]` through `mw[8]` are written unconditionally.
So a pair served only in `am4` gets `patotav = pa_am4`, every period's share
is scaled up by `patot / pa_am4`, and all five periods including the four
with no service receive trips.

Two consequences, and they are the same arithmetic seen from two sides:

- Trips are placed in periods the block has just established have no transit
  path, where the assignment cannot serve them.
- The daily total does not conserve. Summing the five gives
  `PA * patot^2 / (patotav * grtot) + AP * aptot^2 / (aptotav * grtot)`, which
  exceeds the one-directional daily total whenever `patotav < patot`.

**What it costs.** Measured on `mtp_2035` iteration 3: 885.2 daily airport
transit trips one-directionally, 896.28 after the spread. **Plus 1.25 per
cent, about eleven trips**, against a regional transit demand of 242,011.
Tiny, and the mechanism is what matters rather than the magnitude.

**Reproduce as**: `TD Airport By Period` transcribes the arithmetic exactly,
including writing all five period cores unconditionally, and logs both totals
side by side so the gap is visible rather than inferred.

**The exact fix, if it is ever wanted**: gate each output on the same test its
denominator used --
`mw[4] = if (mi.1.1 = 0.01-300) then pa_am4*pafac + ap_am4*apfac else 0` --
and the five then sum to the daily total exactly. One condition per period.

---

## D-25 -- The line summary's last record loses its period boardings to five undeclared column names

**Status**: REPRODUCED | **Priority**: 2 | **Module**: PostProcess.rsc

**Where**: deck lines 5006-5008 against 5107-5111, Cube step 66.

The output is declared with five period columns:

```
reco[1] = line_summary.dbf, fields=name(c12), mode(4), operator(4),
    revenuhrs(8.2), board_day, board_am, board_md, board_pm, board_ev,
    board_ni, peakload, pkloadper(2), personmin, personmil
```

The mid-file flush, which runs on every route but the last, writes those five
names. The END-OF-FILE flush, which writes the last route, writes five
DIFFERENT names:

```
ro.board_am4   = _boardings[1]
ro.board_md6   = _boardings[2]
ro.board_pm3   = _boardings[3]
ro.board_ev2   = _boardings[4]
ro.board_ni9   = _boardings[5]
```

`board_am4` and its four siblings are not declared columns, so the five values
land nowhere and the last route's period columns keep the empty value the
record was created with. `board_day`, written on the line above from
`arraysum(_boardings)`, IS a declared column and is correct.

The other nine columns on that record are written with their declared names
and are correct, so the row is not obviously broken -- it has a name, a mode,
an operator, revenue hours, a daily boarding total, a peak load and both
person totals, and five blanks in the middle.

**What it costs.** One route out of 376, and only its five period columns. On
`mtp_2035` iteration 3 that is `ZF_S65MB`, a Yuba-Sutter commuter route with
34.2 daily boardings. Priority 2 rather than 3 because `line_summary` is a
client-facing report and a blank cell in it invites a wrong conclusion about
the route rather than about the file.

**Reproduce as**: `PP Line Summary` writes the five period columns as null on
the last emitted row and nowhere else, and logs which route that was.

**The exact fix**: change the five names in the end-of-file flush to the
declared ones. Nothing else moves.

---

## D-26 -- The night transit period is four hours long in the line summary and nine everywhere else

**Status**: REPRODUCED | **Priority**: 2 | **Module**: PostProcess.rsc

**Where**: deck lines 5017-5023, Cube step 66.

```
; duration of periods (hours)
array duration=5
duration[1] = 4
duration[2] = 6
duration[3] = 3
duration[4] = 2
duration[5] = 4 ;8pm-12am
```

The five period names encode their own durations -- `am4` is 4 hours, `md6`
is 6, `pm3` is 3, `ev2` is 2, `ni9` is 9 -- and the binning code at deck lines
4363-4380 assigns `ni9` everything from 20:00 to 24:00 AND everything from
00:00 to 05:00. So `ni9` is nine hours and this array says four. The five
entries sum to 19 hours rather than 24.

The deck's own comment, `;8pm-12am`, says what happened: the value describes
the evening half of the period and the after-midnight half was not added.

**What it costs.** `duration[per]` divides into two reported quantities:

| | formula | effect at `ni9` |
|---|---|---|
| `revenuhrs` | `TIME / HEADWAY * duration[per]` | understated by 5/9, so night revenue hours are **44 per cent of what they should be** |
| `peakload` | `VOL / duration[per] * HEADWAY / 60` | overstated by 9/4, so a night peak load reads **2.25 times** its correct value |

`peakload` is a MAXIMUM over the route's rows, so the inflated night value can
also displace a genuine peak-period maximum and take `pkloadper` with it.
Nothing downstream reads either column, which is why this is priority 2 and
not 1.

**Reproduce as**: `Args.TransitPeriodDuration`, `{4, 6, 3, 2, 4}`, with the
value and Cube's comment on it in the parameter's own description.

**The exact fix**: `duration[5] = 9`. Then the five sum to 24 and both
quantities are right at night. No other value changes.

---

## D-27 -- The line summary counts one direction of a two-way transit line

**Status**: REPRODUCED | **Priority**: 2 | **Module**: PostProcess.rsc

**Where**: deck lines 5029-5075, Cube step 66, reading
`trans.link.all.dbf`, whose columns come from
`FILEO LINKO = trans.link.<trper>.dbf, onoffs=Y` at deck line 4734.

Bentley documents that output's `REV_` columns
(`cube_voyager/public_transport/236_control_statements.md`, `LINKO` /
`ONOFFS`):

> REV_xx* -- Link values for volume, ons, and offs in the reverse direction
> of travel. These are only nonzero values for lines that have ONEWAY set to
> F. In the reverse direction of travel, travelers reach the B-node before
> the A-node.

So a `ONEWAY=F` line's two directions share ONE row per link, the forward
direction in `VOL` / `ONA` / `OFFA` / `ONB` / `OFFB` and the reverse in the
five `REV_` columns beside them.

**The line summary reads `ri.vol`, `ri.ona` and `ri.offb` and never touches a
`REV_` column.** Its accumulations are:

```
_boardings[per] = _boardings[per] + ri.ona
_personmin      = _personmin + ri.vol*ri.time
_personmil      = _personmil + ri.vol*ri.dist
_revenuhrs      = _revenuhrs + ri.time / ri.headway * duration[per]
currpeakload    = ri.vol / duration[per] * ri.headway/60
n_ons[ri.A]     = n_ons[ri.A]  + ri.ona
n_offs[ri.B]    = n_offs[ri.B] + ri.offb
```

Every one of them is forward-only. The reverse direction of a two-way line
contributes no boardings, no person minutes, no person miles and no peak load,
and its riders are absent from the station summary too.

**What it costs.** 25 of the 2035 deck's 376 lines carry `ONEWAY=F`.
Measured on `mtp_2035` iteration 3, the arithmetic closes exactly:

| | boardings |
|---|---|
| all routes, five periods, from the on-off tables | 309,570.4 |
| forward routes -- what the summary reports | **275,724.3** |
| reverse direction of the 25 two-way lines -- omitted | **33,846.1** |

**33,846 daily boardings, 10.9 per cent of the region's transit ridership, are
absent from the line and station summaries.** That is the largest single
number this register carries against a report.

**Reproduce as**: `dataprep\rts2_build_tables.py` expands a `ONEWAY=F` record
into a second route named with a `_R` suffix, so the reverse direction is a
route of its own here rather than five extra columns. `PP Line Summary`
EXCLUDES those routes, which reproduces Cube's forward-only summary exactly --
and the check that it does is that the converted summary has 376 rows against
the deck's 376 `LINE NAME=` records. The step logs how many rows it excluded.

The suffix is `Args.TransitReverseSuffix` rather than a literal, so the
producer and the consumer cannot drift apart. It is safe on both delivered
decks: no `LINE NAME=` ends in `_R`, and the count of `_R` routes equals the
count of `ONEWAY=F` records.

**The exact fix**: add the five `REV_` columns to each of the six
accumulations, e.g. `_boardings[per] + ri.ona + ri.rev_ona`. In the converted
model the equivalent is one line -- delete the suffix test in
`PP Line Summary` -- and the summary then carries 401 rows, one per route,
with the two directions of a two-way line reported separately rather than
combined. Combining them into one row under the base name is a THIRD
behaviour, matching neither, and should not be chosen by accident.

---

## D-28 -- A typo in the daily network's exclusion list leaves one column in one of two outputs

**Status**: REPRODUCED (INERT) | **Priority**: 3 | **Module**: PostProcess.rsc

**Where**: `sacsim23 DayNet vmt_new.s`, lines 12-17.

```
fileo neto=?day_ghg.net exclude=bike,tollda,tollse,tolls3,prevvol,prevvol,...
      linko=?daynet_vmt.dbf format=dbf exclude=bike,tollda,tolls2,tolls3,...
```

The two lists are meant to be the same. The network output excludes `tollse`
where the table output excludes `tolls2`; `tollse` is not a field of this
network, so the exclusion matches nothing and `tolls2`, the shared-ride-2
toll, survives into `?day_ghg.net` and not into `?daynet_vmt.dbf`.

`prevvol` appears twice in both lists, which is harmless and is the same kind
of hand-maintained-list error.

**INERT in this conversion**, because `?day_ghg.net` is not produced at all
(S-33). It is registered because it is a real difference between two outputs a
reader would assume identical, and because if the network output is ever
produced the difference comes back.

**The exact fix**: `tollse` becomes `tolls2`.

---

## D-29 -- The transit roll-up indexes a per-CLASS column by PERIOD, and asks the night file for a class that has no factor file

**Status**: OPEN | **Priority**: 2 | **Module**: PostProcess.rsc

**Where**: deck lines 4859, 4888, 4917, 4946 and 4976, Cube step 65. Found by
the semantic review of `TransitAssignment.rsc`, 2026-08-23.

The roll-up reads one headway column per period file:

```
4859:   ro.HEADWAY = di.1.HEADWAY_1      ; dbi[1] = trans.link.am4.dbf
4888:   ro.HEADWAY = di.2.HEADWAY_2      ; dbi[2] = trans.link.md6.dbf
4917:   ro.HEADWAY = di.3.HEADWAY_3      ; dbi[3] = trans.link.pm3.dbf
4946:   ro.HEADWAY = di.4.HEADWAY_4      ; dbi[4] = trans.link.ev2.dbf
4976:   ro.HEADWAY = di.5.HEADWAY_5      ; dbi[5] = trans.link.ni9.dbf
```

which reads as "period k's headway from period k's file" and is not what the
suffix means. Those files are written by
`FILEO LINKO = trans.link.<trper>.dbf, onoffs=Y, BYCLASS=Y` at deck line 4724,
and Bentley defines that suffix as the USER CLASS
(`cube_voyager/public_transport/236_control_statements.md`, `LINKO` /
`BYCLASS`):

> Y -- Program writes the run totals, summed by user class, and the attributes
> used in the run for each user class. User class-specific fields have names
> with suffixes, like _1 and _2.

Each period file is written by its OWN run and already carries only that
period's headways, so the period is in the FILE and the suffix is the class.
`di.5.HEADWAY_5` therefore asks the night file for **user class 5's** headway.

**This deck has four user classes.** `FACTORI[1..4]` are the only ones defined,
and Bentley's `FACTORI` entry says "Each user class that the program references
must have FACTORI keywords defined".

### Why this is OPEN rather than REPRODUCED

Whether `HEADWAY_5` exists cannot be settled from the deck, and the two
readings differ in consequence:

- **If Cube emits column sets for all ten classes** -- Bentley's
  `PARAMETERS USERCLASSES` says "By default, all ten user classes are available
  in the Public Transport network", and this deck codes no
  `PARAMETERS USERCLASSES` at all -- then `HEADWAY_5` exists, holds class 5's
  headway, and is IDENTICAL to every other class's, because headway is a LINE
  attribute and does not vary by user class. The read is then harmless and this
  is a naming confusion with no numeric consequence.
- **If Cube emits only the four defined classes**, `HEADWAY_5` does not exist,
  `di.5.HEADWAY_5` returns empty, and every `ni9` row of `trans.link.all.dbf`
  carries a blank headway. That divides into
  `_revenuhrs = ri.time / ri.headway * duration[per]` and multiplies into
  `currpeakload = ri.vol / duration[per] * ri.headway/60`, so `ni9` contributes
  nothing to either quantity for every line that runs at night.

Only a Cube run of this deck settles it. Nothing in the delivery contains a
`trans.link.*.dbf`.

**TWO ARGUMENTS ADDED 2026-08-23 by the PostProcess semantic review, both
favouring the FOUR-class reading** -- which is the reading under which this
conversion has silently corrected a Cube defect, so they raise the stakes
rather than closing the entry:

1. Bentley's `FACTORI` entry says "Each user class that the program references
   must have FACTORI keywords defined". If all ten classes were emitted they
   would be referenced, and the requirement would fire on classes 5 to 10,
   which have no `FACTORI`.
2. `BYCLASS=Y` suffixes every replicated attribute. At ten classes the roll-up's
   own output would need `REV_OFFA_10` and `REV_OFFB_10`, which are eleven and
   eleven characters against the DBF field-name limit of ten. They would
   truncate into `REV_OFFA_1` and `REV_OFFB_1`, colliding with class 1's names.

Neither is conclusive -- the second constrains the ROLL-UP's output rather than
the assignment's, and Cube may simply not emit what it cannot name. **The entry
stays OPEN and the code must not change on this.**

### What the conversion does, and the risk that carries

`TA Link Flows` writes ONE unsuffixed `HEADWAY` column, taken from the route
layer's `Headway<p>` for the period being assigned, and `PP Line Summary` reads
it. Measured on `mtp_2035` iteration 3: correct on all 33,025 rows, `ni9`
included.

**So if the second reading is the true one, this conversion has silently
CORRECTED a Cube defect**, which is the one outcome this project's governing
rule forbids. It is recorded here rather than reproduced because reproducing it
would mean deliberately blanking a column on a guess about Cube behaviour that
no available evidence settles, and a wrong guess in that direction destroys
`ni9`'s revenue hours and peak load for nothing.

**The exact fix, once the reading is known.** If Cube emits ten class sets,
correct the register and leave the code alone -- there is no defect. If it
emits four, reproduce it: in `PP Line Summary`, treat `HEADWAY` as null on
`ni9` rows, which zeroes `ni9`'s contribution to `revenuhrs` and `peakload`
exactly as the blank column would. Either way the source's own intent is
`HEADWAY_1` in every file, since the period is already the file.

**Related**: D-26 is the other defect in the same two quantities, and the two
interact. If both hold, `ni9` revenue hours are computed from a four-hour
duration on a nine-hour period AND from a blank headway.

---

## D-30 -- The skim convergence report dropped every intrazonal cell from its numerators and kept intrazonal trips in its denominator

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 3 | **Module**: HighwaySkimming.rsc

**This is a CONVERSION defect, not a Cube one**, and it is registered here
because the register is where a difference between the two platforms has to be
explainable from. Found by the Phase 6 semantic review, 2026-08-23, and fixed
the same day.

**Where**: Cube step 9, deck lines 834-871, against `Hwy Skim Deltas`.

Cube's accumulation is a bare `jloop`, so it runs over every `j` INCLUDING
`j = i`:

```
jloop
mw[1]=mi.1.da@votcl@ + mw[4]
...
TotTrips = TotTrips + mw[1]+mw[2]+mw[3]
SSq     = SSq + mw[7]*mw[7]*mw[1] + mw[8]*mw[8]*mw[2] + mw[9]*mw[9]*mw[3]
AbsDiff = AbsDiff + abs(mw[7])*mw[1] + abs(mw[8])*mw[2] + abs(mw[9])*mw[3]
VxT     = VxT + mw[1]*mw[14] + mw[2]*mw[15] + mw[3]*mw[16]
endjloop
```

Cube's matrices are zero-initialised and every `PATHLOAD` codes `noaccess=0`,
so the diagonal of the cost and toll cores holds a ZERO. The diagonal therefore
contributes to all four accumulators.

**What went wrong here.** The converted intrazonal fill covers six of the
twelve cores -- time and distance, which is what Cube fills -- so the three
cost and three toll cores carried NULL on the diagonal rather than zero. S-18's
third finding had already measured exactly that: "`skim.auto.h07.1.omx`, 6 of
12 cores, 600 cells each: the DIAGONAL of the three cost and three toll cores.
The intrazonal fill runs on time and distance and does not reach them."

`Hwy Skim Deltas` reads that matrix upstream of the OMX export's zeroing, and
GISDK null propagates through the whole `:=` chain, so `ImpDA`, `DelDA`,
`AbsDA`, `WAbs`, `WSq` and `VxT` were all null on the diagonal and the row-sum
marginals skipped them. `TripDA`, `TripS2` and `TripS3` come from the vehicle
matrix and are NOT null, so the trips stayed in the denominator.

    Cube:        (off-diagonal + diagonal) / (off-diagonal + diagonal)
    as written:  (off-diagonal)            / (off-diagonal + diagonal)

**What it cost**: `ATL`, `AvgAbs` and `RMS` in `skimdeltas.txt` were biased
LOW, by roughly the intrazonal share of vehicle trips for `ATL` and close to it
for the other two, since intrazonal impedance changes are small. `MaxAbs` is
unaffected in practice. The magnitude was not measured, because it needs
`veh.<per>.mtx` and a TransCAD session.

**Nothing in the model reads `skimdeltas.txt`.** Feedback convergence is driven
by the assignment relative gap, not by this report, so no model result moved.
What moved is a DELIVERED report, whose three headline numbers were not the
ones Cube would print.

**The fix, applied**: `RunMacro("Model Zero Nulls", out)` at the end of
`Hwy Skim Period Class`, after the intrazonal loop. That restores Cube's own
zeros at the point Cube has them, which has three consequences and all three
are wanted:

1. `Hwy Skim Deltas` sees what Cube sees.
2. The external, airport and auxiliary steps, which read
   `Args.HwySkimMd5V1`, read a zero on those diagonals where Cube reads a zero.
3. `Hwy Skim Export OMX`'s own `Model Zero Nulls` call becomes a no-op. It is
   left in place, because it is also the guard for any core added later.

**Re-run required for the fix to appear in results.** `skimdeltas.txt` on
`mtp_2035` was written by the pre-fix code.

**Why priority 3 and not 2**: the affected file is written and read by nobody,
in this deck or in either auxiliary script. It is a diagnostic a modeller
reads.

---

## D-31 -- The bike skim's no-access mask was consumed by its own first pass, so five of six cores were never zeroed

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 1 | **Module**: BikeAndDailyVolume.rsc

**A CONVERSION defect, not a Cube one.** Found by the Phase 6 semantic review,
2026-08-23, verified independently against the delivered OMX, and fixed the
same day. **Priority 1 because four of the five wrong cores are named in
DaySim's roster**, so wrong values reached a choice model.

**Where**: Cube step 15, deck lines 1423-1429, against `BK Skim`.

```
PATHLOAD PATH=li.BikeDist, thrunode=31,
   MW[1]=pathcost,NOACCESS=0,
   MW[2]=PATHTRACE(LI.DISTANCE),NOACCESS=0,
   MW[3]=PATHTRACE(LI.dist01),NOACCESS=0,
   MW[4]=PATHTRACE(LI.dist02),NOACCESS=0,
   MW[5]=PATHTRACE(LI.dist03),NOACCESS=0,
   MW[6]=PATHTRACE(LI.dist04),NOACCESS=0
```

Every work matrix carries its own `NOACCESS=0`, so a pair with no path gets
zero on all six.

### What was written, and why it reads as correct

```gisdk
for c in {"BIKEDIST", "DISTANCE", "dist01", "dist02", "dist03", "dist04"} do
    m.(c) := if m.("BIKEDIST") >= 100000 then 0 else m.(c)
end
```

`"BIKEDIST"` is the FIRST element, so the first pass zeroes it wherever it was
at or above 100000. Every later pass then evaluates `m.("BIKEDIST") >= 100000`
against the core it has just zeroed, the condition is false everywhere, and
each core copies onto itself unchanged.

The comment above it stated the requirement correctly. The loop then broke it.
This is the mask-consumed-by-its-own-first-write shape, and it survives review
because the list reads like an unordered set of cores rather than a sequence
with a dependency in it.

`WALKDIST` was never affected: it is tested against itself in its own statement
after the loop. `BIKEDIST` itself was correct, being the first pass. That
asymmetry is what makes the defect visible in the data.

### Measured, on `scenarios\mtp_2035\output\skims\skim.bike.omx`

2,315 x 2,315. Verified twice, once by the reviewer and once independently
with `h5py`, with identical results:

| | |
|---|---|
| unreachable interzonal pairs (`BIKEDIST` = 0 off-diagonal) | **59,976** of 5,356,910 (1.120%) |
| off-diagonal zeros on `WALKDIST`, which masks correctly | 59,976 |
| off-diagonal zeros on `DISTANCE` | **0** |
| of the 59,976, cells carrying a non-zero `DISTANCE` | **59,976** (mean 94.02 mi, max 184.89) |
| non-zero `dist01` / `dist02` / `dist03` / `dist04` | 57,337 / 57,014 / 58,468 / 50,024 |
| zones affected | all 2,315, as origin and as destination |

**`DISTANCE` having exactly zero off-diagonal zeros while `BIKEDIST` has 59,976
is the direct signature**: no cell on any core after the first was touched.

### What it cost

**Off the diagonal.** `dist01` through `dist04` are in DaySim's roster as
attributes of the bike route. On 1.12 per cent of pairs DaySim was handed a set
of exposure distances describing a route that does not exist, alongside a
`BIKEDIST` of zero for the same pair. `DISTANCE` is the one wrong core the
roster does not name, so its 59,976 wrong cells are inert.

**On the diagonal.** `CalculateIntrazonals` takes the lowest value in the row
at or above 0.0005, so a contaminated cell can become a zone's own intrazonal.
Recomputed against a mask that excludes the unreachable pairs:

| core | zones whose intrazonal came from an unreachable pair | largest change |
|---|---|---|
| `dist01` | 22 of 2,315 | 1.142 mi |
| `dist02` | 15 of 2,315 | 0.299 mi |
| `dist03` | 11 of 2,315 | 0.900 mi |
| `dist04` | **12 of 2,315** | 0.899 mi |
| `DISTANCE` | 6 of 2,315 | 6.209 mi |

The `dist04` row carries furthest: **D-20 copies `dist04`'s diagonal into
`WALKDIST`'s**, and DaySim reads `WALKDIST` as both the intrazonal walk
distance and the intrazonal walk time. So twelve zones' intrazonal walk
distance was derived from a path that does not exist, on top of being derived
from the wrong core.

### The fix, applied

The mask goes into a scratch core, which is then dropped:

```gisdk
m.AddCores({"_bk_noaccess"})
m.("_bk_noaccess") := if m.("BIKEDIST") >= 100000 then 1 else 0
for c in {"BIKEDIST", "DISTANCE", "dist01", "dist02", "dist03", "dist04"} do
    m.(c) := if m.("_bk_noaccess") = 1 then 0 else m.(c)
end
m.DropCores({"_bk_noaccess"})
```

**Moving `"BIKEDIST"` to the end of the list also works and is a one-line
change. It was deliberately NOT chosen**, because it leaves the result
depending on list order for a reason nothing in the list states, which is
exactly how this survived review the first time.

### Re-run required

`skim.bike.omx` on EVERY scenario currently carries the wrong values, and the
step runs inside the feedback loop, so every iteration's bike and walk skims
are affected. DaySim consumed them on both the 2020 and the 2035 runs.

**This is the first defect found in this conversion that changed an input to a
choice model.** Everything the register held before it either moved a report or
was reproduced on purpose.

### What the register said before

**Nothing.** S-15 registers the 999999 prohibitive-impedance substitution and
states that the step "zeroes every cell at or above 100000 -- which is Cube's
own `noaccess=0` for those pairs". That is what the code intended and not what
it did, so the register asserted the defect away. Corrected there as well.

---

## D-32 -- The airport park-and-ride vehicle trips were built from the wrong two mode probabilities on every party size above one

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 1 | **Module**: AirportModel.rsc

**A CONVERSION defect, not a Cube one.** Found by the Phase 6 semantic review,
2026-08-23, verified line by line against the Cube source, and fixed the same
day. Priority 1: it changes airport park-and-ride vehicle trips, which reach
the highway assignment as demand.

**Where**: Cube step 37, deck lines 3042-3063, against `AirportModel.rsc`
lines 1585-1620.

Cube builds six vehicle-trip matrices per record from the seven mode
probabilities. Matrices 11 to 13 are the airport end (drive alone, shared 2,
shared 3+); **matrices 14 to 16 are the park-and-ride LOT end**. The seven
probabilities in order are `mw[1]` auto drop, `mw[2]` auto park, `mw[3]` taxi,
`mw[4]` van, `mw[5]` transit walk, `mw[6]` transit drive, `mw[7]` transit drop.

The lot-end expressions read `mw[6]` and `mw[7]` -- transit DRIVE and transit
DROP, the two drive-access transit modes, which is what puts a vehicle at a
lot. The conversion wrote `p5` and `p6` in two of the three branches, so it
read **transit WALK and transit DRIVE** instead. Every term shifted down one
slot.

| Cube, `party = 2` | was written | now |
|---|---|---|
| `mw[14] = (mw[7]*0.8)/2` | `(p6 * 0.8) / 2` | `(p7 * 0.8) / 2` |
| `mw[15] = (mw[6] + mw[7]*0.2)/2` | `(p5 + p6 * 0.2) / 2` | `(p6 + p7 * 0.2) / 2` |
| `mw[16] = (mw[7])/2` | `(p6) / 2` | `(p7) / 2` |

| Cube, `party >= 3` | was written | now |
|---|---|---|
| `mw[14] = (mw[7]*0.9)/div` | `(p6 * 0.9) / div` | `(p7 * 0.9) / div` |
| `mw[15] = (mw[7]*0.1)/div` | `(p6 * 0.1) / div` | `(p7 * 0.1) / div` |
| `mw[16] = (mw[6] + mw[7])/div` | `(p5 + p6) / div` | `(p6 + p7) / div` |

**The `party <= 1` branch was CORRECT**, and that is what made this survive
review. It reads `p6` and `p7` exactly as Cube does, so the block looks right
until the three branches are read against each other rather than each against
the Cube text.

The airport-end matrices `mw[11]` to `mw[13]` were correct in all three
branches. Only the six lot-end expressions moved.

### What it cost

Party size drives which branch fires, and only party 1 was right. A
single-traveller airport party is a minority of records, so **most airport
park-and-ride vehicle trips were built from the wrong probabilities**:

- `mw[14]`, the drive-alone lot trips, took transit-drive probability where it
  should take transit-drop.
- `mw[16]`, the shared-3+ lot trips, took transit-walk plus transit-drive where
  it should take transit-drive plus transit-drop. Transit WALK access puts no
  vehicle at a lot at all, so that term is not merely the wrong number, it is a
  category error: walk-access trips were being converted into vehicles.

Not quantified. Quantifying it needs a re-run, because the delivered airport
matrices were produced by the defective code and there is nothing to difference
against. The magnitude is bounded by the size of the airport model, which is
small against regional totals, but it enters the assignment as demand rather
than as a report.

**Re-run required.** Every airport output on every scenario carries the
defective values.

### Verification after the fix

All eighteen expressions -- six matrices times three branches -- were re-read
against Cube lines 3042-3063 term by term. All eighteen now agree.

### What the register said before

**Nothing.** Four defects are registered against this step's mode choice
(D-15, D-16, D-17, D-18) and all four are Cube's own, reproduced deliberately.
The same review confirmed all four are still reproduced and not corrected, and
that the 120 calibrated coefficients in `airport_mc_coef.bin` are byte-exact
against both delivered decks. The defect was in the arithmetic BELOW the
choice model, which no entry covered.

---

## D-33 -- The transit composite cost was delivered in dollars where Cube's is in minutes, a tenth of its value

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 1 | **Module**: TransitSkimming.rsc

**A CONVERSION defect, not a Cube one.** Found by the Phase 6 semantic review,
2026-08-23, confirmed independently by regression on the delivered skim, and
fixed the same day. Priority 1: it is an input to the airport mode choice.

**Where**: Cube step 12, `mw11 = compcost(0)`, against `TS Cube Cores`, which
mapped it onto TransCAD's `"Generalized Cost"` skim variable.

### The two quantities are not the same quantity

**Cube's `COMPCOST` is PERCEIVED MINUTES.** Bentley gives the identity
(`cube_voyager/public_transport/234_processes.md`):

```
ValOfChoice(0) = ((IWAITP(0) + XWAITP(0) + TIMEP(0, ALLMODES) +
                   BRDPEN(0, ALLMODES) + XFERPENP(0, ALLMODES)) - COMPCOST(0)
```

Every term on the left is a perceived TIME, so the term on the right is one
too.

**TransCAD's "Generalized Cost" is MONEY.** Measured by least squares on the
delivered `scenarios\mtp_2035\output\skims\skim.tran.am4.onlyloc.omx`, over the
3,926,564 pairs with in-vehicle time above zero:

| regressor | fitted coefficient | coefficient / (VOT/60) |
|---|---|---|
| `ivtt` | 0.10217 | 1 |
| `iwait` | 0.20433 | 2 |
| `xwait` | 0.20433 | 2 |
| `walk` | 0.20433 | 2 |
| `brds` | 0.71517 | 7 |
| `fare` | 1.00000 | 9.788 |

**R2 = 1.00000000.** `VOT/60` is 6.13/60 = 0.10217, `Args.TransitVOT` being
6.13 dollars per hour. The implied weights 1, 2, 2, 2, 7 are the pathfinder's
own, and the fare enters at 1.0 because it is already money.

So the core carried `(VOT/60) * weighted_minutes + fare_dollars`, which is
**0.10217 of Cube's value** on the time terms and a different unit on the fare
term.

### The fix, applied, and it is exact rather than approximate

```gisdk
m.("Generalized Cost") := m.("Generalized Cost") * 60 / Args.TransitVOT
```

because

```
GC * 60/VOT = weighted_minutes + fare / (VOT/60) = Cube's COMPCOST
```

and `fare / (VOT/60)` is how Cube itself converts a fare into perceived time.
The two expressions agree term for term, so this is a unit conversion and not
a calibration.

### What it reached, and what it did not

**It did NOT reach DaySim.** The roster names seven of these eleven cores --
`ivtt`, `railt`, `commt`, `iwait`, `xwait`, `fare`, `brds` -- and `compti` is
not among them. The OMX seam is unaffected.

**It reached the airport mode choice.** `AM PNR Exp Utility` in `AirportModel.rsc`
reads `compti` and applies Cube's own coefficient from deck line 2416:

```
mw[2] = exp(-0.07*(mi.2.compti@pertr@ + wtCost*TWFare))
```

`-0.07` is per MINUTE. Feeding it a value a tenth of the right size makes the
exponent a tenth as negative, so `exp()` is far too large and the transit
alternative is far too attractive in the airport nest. Not quantified: the
delivered airport matrices were produced with the defective core and there is
nothing to difference against without a re-run.

**Re-run required.** Every transit skim on every scenario carries the wrong
`compti`, and the airport model consumed it.

### What the register said before

**Nothing.** `TransitSkimming.rsc`'s header documents the eleven-core mapping
in full and lists `mw11 compcost(0)` against `Generalized Cost` without
questioning the units. S-13 covers the boarding reconstruction and S-11 the
route-set averaging; neither touches this.

**The general lesson**: the eleven-core mapping table in that header was
checked for COMPLETENESS -- every Cube core has a TransCAD source -- and never
for DIMENSIONAL AGREEMENT. Ten of the eleven happen to agree because they are
times, distances or counts on both sides. The one that does not is the one
where the two platforms chose different units for a composite, and a
completeness check cannot see it.

---

## D-34 -- The external gravity size terms collapsed to their last rate, because a vector was tested against null

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 1 | **Module**: ExternalModel.rsc

Found by the Phase 6 semantic review, 2026-08-23, and fixed the same day.

**Where**: Cube step 19, deck lines 1619-1650, against `EM Weighted Sum`
(`ExternalModel.rsc`, previously line 958).

Cube sums one term per named rate into each external attraction size term:

```
sr.EMPEDU = 0.213 ... sr.EMPFOO = 0.351 ... sr.STUHGH = 0.173     (12 terms)
```

The converted helper accumulated with

```gisdk
out = null
for i = 1 to rates.length do
    term = coef * z.(name)
    if out = null then out = term else out = out + term      // WRONG
end
```

`out` holds a zonal VECTOR after the first pass. **`if out = null` on a vector
is not a null test**: it is an ELEMENTWISE comparison yielding a vector of
flags, which `if` reads as TRUE. So it REPLACED on every pass and each size
term came out as its LAST rate alone:

| size term | terms Cube sums | what survived |
|---|---|---|
| `xipb` | 11 | `0.113 * STUHGH` |
| `xish` | 4 | `0.088 * EMPSVC` |
| `xisr` | 12 | `0.173 * STUHGH` |

**What it cost**: the size terms are the attraction side of the external
gravity distribution, so the XI trip DISTRIBUTION was wrong. Trip TOTALS were
not, the gravity model being balanced. Not quantified; quantifying it needs a
re-run, since the delivered matrices were produced by the defective code.

**Fixed** with a scalar first-time flag plus a throw on an empty rate list.

**Third instance of this trap in this conversion**, after `PostProcess`'s daily
VMT (D-30's neighbourhood) and one earlier case that skipped 786 records while
reporting success. It is in the gisdk skill's syntax primer and the
semantic-review brief now tells every reviewer to grep for it.

---

## D-35 -- The station summary counted direct transfers that Cube's mode-12 rows cannot contain

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 2 | **Module**: PostProcess.rsc

Found by the Phase 6 semantic review, 2026-08-23, and fixed the same day.

**Where**: Cube step 66's `elseif (ri.mode=12)` branch, deck lines 5100-5102,
against `PP Station Summary`.

Cube accumulates bus-transfer boardings and alightings from rows of
`trans.link.all` carrying mode 12, the XFER nontransit mode. **A Cube DIRECT
transfer -- the rider stays at the stop and boards another route -- is a
NOTIONAL zero-length nontransit leg carrying mode -1.** It traverses no link,
so `LINKO` writes no row for it, and it can never appear under mode 12.

TransCAD's on-off table splits a boarding four ways and the conversion added
both transfer kinds:

```gisdk
n_bdx[k] = n_bdx[k] + v_d1[i] + v_w1[i]     // DirectTransferOn + WalkTransferOn
n_alx[k] = n_alx[k] + v_d2[i] + v_w2[i]
```

**Measured** over the 63 reported light-rail nodes, before the fix:

| | conversion | Cube's equivalent | error |
|---|---|---|---|
| `n_bd_busx` | 15,660.7 | 13,365.8 | **+17.2%** |
| `n_al_busx` | 17,981.3 | 15,686.5 | **+14.6%** |

**Fixed** by dropping the two `Direct` terms.

**What it cost**: `sta_summary` only, which nothing reads. Priority 2 rather
than 3 because it is a delivered report and the error is large enough to change
a conclusion drawn from it.

---

## D-36 -- The line summary reported peak period 0, which is not one of the five

**Status**: FIXED (conversion defect, not a source defect) | **Priority**: 3 | **Module**: PostProcess.rsc

Found by the Phase 6 semantic review, 2026-08-23, and fixed the same day.

**Where**: Cube step 66, deck line 5081, against `PP Line Summary`.

Cube seeds the peak period UNCONDITIONALLY when a route's group begins:

```
_peakload   = ri.vol / duration[per] * ri.headway/60
_pkloadper  = per
```

The conversion seeded `pkp = 0` and set it only under the strict `if cpk > pkl`
that follows, so a route whose peak load is zero on EVERY row kept the seed and
reported period 0.

**Measured**: 5 of 376 rows, where Cube writes 1, 1, 4, 1 and 3.

**Fixed** by seeding `pkp = p` at the group start, as Cube does.

---

## D-37 -- THE DELAY FUNCTION IS FED THE DEAD-LINK SENTINEL WHERE CUBE RECOMPUTES THE FREE-FLOW TIME

**Status**: FIXED 2026-08-23 | **Priority**: 1 | **Module**: HighwayAssignment.rsc, Initialization.rsc

**A CONVERSION DEFECT, found and verified by the Phase 6 semantic review on
2026-08-23 and fixed the same day.** The measurements below are what the
defect cost; the fix is at "The fix, as made". **Every assignment result on
disk before the fix was computed with it, and the numbers in D-22 are among
them.**

### What Cube does

Step 49, `PHASE=LINKREAD`, deck line 3721:

```
t0 = li.distance * 60 / CmpNumRetNum(li.speed,'=',0,1,li.speed)
```

`t0` is recomputed FRESH on every link from distance and coded speed, with a
divide-by-zero guard substituting 1 mph. **It is never a sentinel.**

### What the conversion does

The delay function's free-flow slot is bound to `AB_FFTIME` / `BA_FFTIME`
(`Initialization.rsc:842`, `o.AddLinkField({Name: "FFTime", ...})`), and that
field is written at `Initialization.rsc:404`:

```gisdk
lyr.(d + "_FFTIME") = if dead then 9999 else 60 * dist / safe_spd
```

So every link the assignment considers dead enters the delay function with a
free-flow time of 9999 minutes.

### Measured, on the built `mtp_2035` network

| | |
|---|---|
| link directions with a coded distance | 39,882 |
| of those, `FFTIME >= 999` | **6,480** |
| by capacity class | 7: **3,837**; 99: 2,444; 61: 197; 62: 2 |
| what Cube's `t0` would be on those | median **8.72 min**, min 0.03, max 1933.49 |

**Capclass 7 is the one that matters.** Those 3,837 link-directions carry
`USECLASS 1` and are in NO Cube exclusion group, so Cube's assignment routes on
them with a real free-flow time of about nine minutes. In the conversion they
enter the delay function at 9999 and are effectively removed from the network
for all fifteen classes.

### Why `AB_FFTIME` carries the sentinel, and why that is correct where it is

`Initialization.rsc:627` seeds each period's congested time from it
(`AB_<per>_TIME = AB_FFTIME`), and a 9999 there IS Cube-faithful: Cube's step 1
sets `time_1 = 9999` on a disabled link and the SKIM is meant to see it. That
behaviour is registered under S-25 and D-19 and must not change.

**The two quantities are different and the conversion conflated them.** Cube
has a 9999 `time_1` AND a recomputed `t0`, at the same time, on the same link.

### The fix, as made

`AB_FFTIME` is untouched and still carries the sentinel, because line 660 and
the skim depend on it. A second field carries Cube step 49's own quantity:

```gisdk
// Initialization.rsc, "Init Derive Direction", beside the FFTIME write
lyr.(d + "_T0") = 60 * nz(dist) / safe_spd        // no dead-link branch
```

`safe_spd` was checked and it is Cube's guard exactly -- `if nz(spd) = 0 then 1
else spd` against `CmpNumRetNum(li.speed,'=',0,1,li.speed)`. `nz(dist)` because
an uncoded Cube `li.distance` reads 0, so Cube's `t0` is 0 there and not null.

**THERE IS ONLY ONE HIGHWAY NETWORK BUILD, not a separate one for the
assignment**: `Init Highway Networks` builds all nine period networks and both
the skim and the assignment refresh them with `Network.Update`. So the binding
moved there rather than being added in a second place. The network field is
named `T0`, not `FFTime`, and `AB_FFTIME` is NO LONGER REGISTERED ON THE
NETWORK AT ALL -- nothing read the old `FFTime` slot except the delay function,
and leaving it registered would leave the sentinel one `Fields` typo away from
an impedance again.

Three fields moved with it, in one commit as the contract requires:

| where | what |
|---|---|
| `Initialization.rsc` | declares `AB_T0` / `BA_T0`, writes them, registers `T0` |
| `Args.HwyVDFFields` | slot 1 is `"T0"` (`dataprep\gen_parameters.py`, regenerated) |
| `HighwayAssignment.rsc`, `vdf\README.md`, S-23, `ARGS_REGISTRY.md`, U-05 | the slot contract |

`validation\vdf_engine_check.py` READ `AB_FFTIME` as the oracle's free-flow
input and now reads `AB_T0`. It would have started FAILING on the fixed model
-- on exactly the links the fix restores -- which is the check behaving
correctly against a stale field name, not a defect.

### WHAT IT ACTUALLY COST, measured on iteration 1 after the fix

**The fix is right and its consequence on this network is near zero.** That is
not the same statement twice and the entry has to carry both.

| | |
|---|---|
| link-directions restored | 6,480 |
| of those, carrying flow in ANY of the nine periods | **51** |
| daily VMT on the restored set | **2,836 of 73,522,376, or 0.0039%** |
| by capclass | 7: 1,488; 99: 1,348 |

**Why so little.** Cube's own step-1 comment names these classes: `;walk, bike
only, switched-off, transit only`. A bike-only link is slow -- the median `t0`
on the restored set is 8.72 minutes for ONE link -- so it is rarely on a
competitive auto path even at infinite capacity. The measurement in the section
above establishes what Cube's `t0` WOULD be on those links. It does not
establish that Cube's assignment puts traffic on them, and this entry read as
though it did.

**A prediction was recorded here and it was WRONG, so it is kept.** Those links
carry S-25's infinite capacity and never congest, so the reasoning was that
their share must RISE as the network loads and 0.0039% was a floor. Measured at
iteration 3 it FELL:

| | iteration 1 | iteration 3 |
|---|---|---|
| restored directions carrying any flow | 51 | **41** |
| daily VMT on the restored set | 2,836 | **2,538** |
| share of daily VMT | 0.0039% | **0.0036%** |

Congestion on the ordinary network does not make a bike-only link averaging
nine minutes end to end competitive. It never becomes a path.

**Daily VMT moved from 73,853,818 to 73,522,376 at iteration 1, and from
69,915,684 to 69,590,693 at iteration 3, -0.45% and -0.47%**, and that is the
combined effect of EIGHT fixes (D-30 through D-38) plus their consequences
inside DaySim -- not this one. Attributing it to D-37 would be wrong by two
orders of magnitude against the direct measurement above.

`vdf_engine_check.py` PASSES on the rebuilt network, worst residual 1.154e-07
relative, which is float32 epsilon and structural.

### What must be re-checked after the fix

- **D-22's evidence is a CONSEQUENCE of this defect, not Cube's numbers.** Its
  "sums are exact multiples of 9999" reading comes from the toll optimizer
  seeing 9999-minute travel times that Cube never sees. Recomputed with Cube's
  `t0`, segment 45 is 747.82 against the conversion's 239,976.85. The branch
  OUTCOME is unchanged, so D-22's conclusion stands, but its stated magnitudes
  do not and the entry must be rewritten once this is fixed.
- **S-23's slot contract asserts the wrong field** and needs correcting.
- `validation\vdf_engine_check.py` verifies the ENGINE drives the plugin, not
  which field feeds the slot, so it passed throughout and will keep passing.
  It is not a check on this.

**Re-run: `mtp_2035` has run end to end with the fix in -- three feedback
iterations and the post-loop chain, converging to 1.19e-4 to 1.98e-4 against a
2e-4 target. `2020` and `mtp_2050` are still stale.**

---

## D-38 -- The auto operating cost is one field for nine periods, so six periods assign on the wrong money term

**Status**: FIXED 2026-08-23 | **Priority**: 1 | **Module**: HighwayAssignment.rsc, HighwaySkimming.rsc

**A CONVERSION DEFECT, found and verified by the Phase 6 semantic review on
2026-08-23 and fixed the same day.**

**Where**: `HighwaySkimming.rsc:256` writes

```gisdk
lyr.(d + "_AOCOST") = dist * (cost_per_mile + fee)
```

under a name with **no period suffix**, inside the per-period skim loop. Every
period overwrites the last, so the field ends the skim holding whichever period
ran last.

`HighwayAssignment.rsc` then reads it at lines 506 and 1159-1162 to build the
four cost fields the assignment classes minimise on:

```gisdk
lyr.(d + "_COSTDA") = nz(lyr.(d + "_AOCOST")) + o_da
```

**What it costs**: the six peak periods run **$0.008 per mile short** on the
money term -- in `COSTCV` from toll pass 1, and in all four `COST*` fields from
pass 2 onward. $0.008 is `Args.UserFeePerMile`.

**The fix, as made**: the field is period-suffixed, `AB_<per>_AOCOST`, written
by the skim and read by the assignment, exactly as `AB_<per>_TOLLDA` and its
siblings already are.

| file | what changed |
|---|---|
| `Initialization.rsc` | `AOCOST` leaves the unsuffixed working-field set and joins the per-period schema. The NETWORK field keeps the bare name `AOCOST`, because the network is itself per period; it now binds `AB_<per>_AOCOST` |
| `HighwaySkimming.rsc` | writes `AB_<per>_AOCOST`; `Hwy Skim Impedance Fields` reads it; the per-class `Network.Update` binds the suffixed field to the bare network name |
| `HighwayAssignment.rsc` | `HA Prepare Network` and `HA Apportion Tolls` read `AB_<per>_AOCOST` |

**The check that was asked for, answered: the RAD user fee is the
period-varying half, not `Args.AutoCostPerMile`.** `Args.AutoCostPerMile` is
one scalar for the whole run -- it is the single line that differs between the
2035 and the 2050 master scripts. What varies is `Link_UserFee`, which takes
the RAD table's off-peak adjustment on periods 4, 8 and 9 and its peak
adjustment on the other six (Cube lines 3752-3756, and the same test at line
740 in the skim).

**The skim's own impedance did NOT have this problem** and that is now
verified rather than assumed: `HighwaySkimming` recomputes the cost fields at
the top of each period (`Hwy Skim Cost Fields`, called from the period loop
before the VOT-class loop) and pushes them into that period's own network
before skimming it. Only the ASSIGNMENT read the field one step later, after
all nine periods had overwritten it.

**CONFIRMED FIXED on iteration 1**, by reading the per-mile rate back off the
built network as `AB_<per>_AOCOST / AB_DISTANCE`, averaged over the 22,147 link
directions with a coded distance:

| period | $/mile |
|---|---|
| h07, h08, h09, h15, h16, h17 | **0.200188** |
| md5, ev2, n11 | 0.192188 |

The gap is 0.008000 exactly, the six peak periods carry the higher rate, and
the three off-peak periods carry the lower one -- which is Cube's own test at
line 3752, `if ((p=4) | (p=8) | (p=9))`. Before the fix all nine read
0.192188, because `n11` is period 9 and ran last.

**`mtp_2035` has since run end to end with the fix in. `2020` and `mtp_2050`
are still stale.**

---

## D-39 -- Seven text-table views are opened and never closed, and a leaked view holds the FILE

**Status**: FIXED 2026-08-24 | **Priority**: 1 | **Module**: Utilities.rsc,
Initialization.rsc, AirportModel.rsc, DaySimOutputs.rsc, TransitDemand.rsc

**A CONVERSION DEFECT, found by running `base_2020` end to end for the first
time.** It stopped the run at the DaySim step, 20 minutes in.

### What happened

```
Unhandled Exception: System.IO.IOException: The process cannot access the file
'...\scenarios\base_2020\input\daysim\raw_household.txt' because it is
being used by another process.
   at DaySim.Framework.Core.Extensions.ToMD5Checksum(FileInfo file)
   at DaySim.RawConverter.ConvertHouseholdFile(...)
```

`Model Open Text Table` wraps a view opened with the legacy `OpenTable` in a
`Table` object. **The object does not own that view and does not close it**, so
the view outlives the macro, outlives the step, and holds an operating-system
handle on the file for as long as the TransCAD process lives. Seven call sites
do this: three in `Initialization.rsc` (`rawhh`, `rawparcel`, `rawparcel2`),
one in `AirportModel.rsc`, two in `DaySimOutputs.rsc`, one in
`TransitDemand.rsc`.

DaySim's `RawConverter` MD5s its raw inputs and opens them with a share mode
that denies any other handle, so `Initialization`'s leaked `rawhh` view stops
DaySim before any choice model runs.

### Why it took until 2026-08-24 to surface, on the fifteenth run of the model

**`Initialization` and `DaySim` had never been in the same process.** Every
span until now was driven by its own `RunModel` invocation -- `run_step.rsc`
for Initialization, then `run_iteration.rsc` from `Highway Skimming` onward --
and the process ended between them, so Windows released the handles. The leak
was real the whole time and cost nothing.

`validation
un_full.rsc`, written the day before to run a whole scenario
unattended, is the first driver that puts all four passes in ONE process. It
hit the leak on its first use. **A defect that is invisible under one driver
and fatal under another is a property of the harness, not of the model**, and
it is the reason the full-run driver was worth writing even though a scenario
had already run end to end.

### The fix

`Model Close Text Table(name)` in `Utilities.rsc`, called at all seven sites,
plus the opener now closes a stale view of the same name BEFORE opening.
The second half is not belt-and-braces: `OpenTable` given a name already in use
RENAMES the view it returns, so a caller closing by name afterwards would close
the wrong view. Clearing first is what makes closing by name sound.

### PROVED, not assumed, and the check nearly did not work

`validation\probe_view_close.rsc`. The installed help describes
`GetViewNames()` as returning "an array of OPTIONS with the name of the views".
If that were so, the membership test guarding the close would never match and
**the entire fix would be a silent no-op that compiles and runs**. Probed on
the live session:

```
views before open : 3          <- rawhh, rawparcel, rawparcel2, still open
views after open  : 4             from the run that failed four hours earlier
element 1 TypeOf  : string     <- the help's wording is misleading
'probehh' found by string compare : 1
views after close : 3
'probehh' still open : 0
PASS
```

The three views the probe found already open are the leak itself, persisting
in the TransCAD process hours after the run that created them had died.

**Re-run required.** `base_2020` relaunched 2026-08-24. `mtp_2035`'s completed
results are NOT affected: the leak wastes handles, it does not change a number,
and every step in that run read what it was supposed to read.

---

## D-40 -- The transit skim scorer read a build from August, and no report said which file it read

**Status**: FIXED 2026-08-25 | **Priority**: 1 | **Module**: validation\score2_extract.rsc

**A VALIDATION defect, not a model defect.** It changed no number the model
produces. It made two days of transit diagnosis measure the wrong build, and it
would have gone on doing so indefinitely.

### How it surfaced

**Three score reports in a row came back byte-identical** -- 2026-08-15, then
twice on 2026-08-25 across a walk-weight change that had just moved the mode
share by 35,000 trips. Every percentile in twelve strata, on 75,829 rows. On
2026-08-24 that was recorded as an anomaly with two possible readings and no
way to choose. The mode-choice result is what made it decidable: the skims
demonstrably changed, so an unchanged score could only be a stale read.

### The two producers

| | writes | last written |
|---|---|---|
| dataprep, `tnw5_skim.rsc` | `<scen>\output\transit\skims\skim_<per>_<class>.mtx` | 2026-08-15 |
| the model, `TransitSkimming.rsc` | `<scen>\output\skims\skim.tran.<per>.<class>.mtx` | every run |

Both exist, both open, both hold plausible transit skims. The scorer read the
first. Nothing rebuilds it, and no line of the report named the file.

**The class names differ between the two as well** -- dataprep writes `mustlrt`
and `mustcom`, the model writes `mustrail` and `mustcomm`, Cube's own
inconsistency carried by both. A wrong spelling would have thrown. The right
spelling against the wrong folder succeeds.

### Reading the model's own skims is NOT the fix

Tried, and it throws: `the matrix has no core named In-Vehicle Time`. **The
model step drops the cores the diagnosis needs.** It folds access, egress and
transfer walk into one `walk` core, folds the transfer count into `brds`, and
renames the rest to Cube's names for the OMX seam, because DaySim reads seven
cores and none of the discarded ones. The dataprep chain keeps all eleven,
including the access/egress walk split and the in-vehicle distance -- which are
exactly what separates "a short ride" from "a fast one" and are the whole basis
of S-11's and S-37's evidence.

**So the proxy is correct and its STALENESS was the defect.** Both producers
call `Model Transit Pathfinder`, so the proxy is faithful while the two
configurations agree and the proxy has been rebuilt.

### The fix

- **Re-run `tnw5_skim.rsc` before scoring**, whenever the pathfinder
  configuration has moved. Stated at the top of `score2_extract.rsc`.
- **Every cell line now prints the source file's name, date and time.** A
  report that cannot say which build it read is a report that can silently be
  a year old.

**The stamp had a bug of its own on the first attempt**, kept here because it
is the same class: `GetFileInfo(mtx)[2]` is the file TYPE and not the size, so
`String()` on it threw "Parameter 1 has wrong type to function String". The
version that shipped walks the directory entry and prints every STRING field
rather than indexing by position.

### What it invalidates

Every transit skim score before 2026-08-25 measured the 2026-08-15 dataprep
build. **S-11's and S-37's evidence stands**: both rest on relationships WITHIN
one extraction -- ratio against excess walk, ratio against weight -- and a
consistent build is all such a relationship needs. What could not be trusted
was any BEFORE-and-AFTER comparison drawn from this chain, and there were two.
Both have been re-taken against rebuilt skims.

---

## Conversion substitutions

Not source defects. Places where the delivery forced a choice, recorded
so the delivery can state them and a future session does not mistake them
for errors.

### S-01 -- 2020 station links borrowed from 2035, filtered

**Status**: RESOLVED 2026-09-15 -- SACOG delivered 2020's own
`station_links.csv`. | **Priority**: 2 | **Module**: transit geography

`base_2020` has no `station_links.csv`; none exists anywhere in the
delivery, and no further data is being requested. Without it the 2020
transit geography would have no walk access to any light rail station.

**Substitution**: keep only station-link records whose BOTH endpoints
exist in the finished geography. That is **480 of 532** records, in every
scenario. For 2020 the file itself is also borrowed, because `base_2020`
has no `station_links.csv` anywhere in the delivery; 2035 and 2050 use
their own, which are byte-identical to each other.

**What stays dropped, and why it cannot be converted**: 52 records
reference 36 nodes that exist in NO scenario network and in no transit
alignment -- 7011, 7012, 7013, 7314, 7521, 7523, 7525, 7527 and 28 more.
Cube carries them as coordinate-free topological nodes, which its merge
tolerates. TransCAD is a GIS and cannot, and unlike the S-02 nodes there
is no coded-distance chain to place them along: they are referenced only
by station links, which give no alignment to interpolate on. So 52 walk
connectors present in Cube are absent here. This is the substitution's
real cost and it should be stated in the delivery.

**The count has been corrected TWICE, and the second one lost real
access.** Both errors were in the conversion, not the source:

| Reading | Kept | What was wrong |
|---|---|---|
| original | 384 of 493 | reader treated Cube's `;` comments and blank numerics as parse failures |
| 2026-08-12 first fix | 415 of 532 | filter tested endpoints against the BASE network only |
| 2026-08-12 second fix | **480 of 532** | correct: base network PLUS the placed S-02 nodes |

The second error is the instructive one. The filter ran BEFORE node
placement, so any station link whose station node was one of the 73 nodes
created from `transit_links.csv` failed the test and was dropped. Those
are precisely the light rail stations, so the conversion was removing
walk access at the stations where transit path building is most
sensitive, while reporting a plausible-looking 78% retention. 65 records
per scenario. The fix moves the filter after placement and tests against
`placed`.

**Evidence it is sound**: `2020_transit_links.csv` and
`2035_transit_links.csv` are byte-identical, so the light rail alignment
is unchanged between the two years. The dropped 109 records reference
stations that do not exist in 2020, so keeping them would inject 2035
infrastructure into a 2020 network.

**What it costs**: 53 station nodes present in the 2035 file get no walk
access in 2020. Those are 2035-only stations, so their absence is correct
rather than a loss.

**Applies to the 2020 scenario only.** 2035 and 2050 use their own files.

#### RESOLVED 2026-09-15: SACOG delivered 2020's own file

`from_client\SACSIM23.00.01.beta.02_2020.zip`, received 2026-09-08, ships
`run_folder\2020_station_links.csv` (538 lines against 2035's 533).
Confirmed by byte comparison that it differs from the 2035 file it replaces.
`scenarios.py`'s `station_links` entry for 2020 now points at this file
instead of borrowing 2035's.

**The 480-of-532 retained count above is for the OLD, borrowed input and no
longer applies.** The endpoint filter in `build_transit_nodes.py` is
unchanged and still needed -- it drops records that reference
coordinate-free topological nodes, a Cube modelling artifact that can recur
on any year's file, not a fact about 2020 specifically -- but it now needs
to run again against 2020's own 538-line file to produce the real retained
and dropped counts. **Not yet done**, pending the next full build/re-run of
`base_2020`.

### S-03 -- The route system build, and a misdiagnosis worth recording

**Status**: RESOLVED | **Priority**: 3 | **Module**: transit route system

`CreateRouteSystemFromTables` works. The 2020 route system builds and
verifies on **both TransCAD 10.0 and Dev 20.0**: 356 routes, 22,716
route-link hops, 7,801 stops, 2,042 physical stops, zero `.err` files,
and `rts4_verify.rsc` confirms all 356 routes match the input link for
link with directions correct.

This entry survives because most of a session was spent concluding the
opposite, and the way that happened is the reusable part.

**What actually broke it.** A "repair" step added between the build and
the load, overwriting `TransitRoutesL.bin` with the build's own input
table. That CORRUPTS THE ROUTE SYSTEM. `AddRSLayers` then returns null
layer names, and after the copy every route fails to resolve ("Cannot
find route 1"). It corrupts even when done in a fresh process with
nothing open, so it is not a file-locking problem: **the support files
are bound to that companion exactly as the build wrote it.**

**Why it looked like a TransCAD defect for so long.** The corrupted
build writes `<base>l.err` and TransCAD KEEPS THE HANDLE OPEN. Nothing
can delete it, TransCAD included, until the process exits. So the next
run's wipe silently failed on that one file and every later inspection
read a STALE `.err` as fresh evidence. That is why the reported link and
route IDs were byte-identical across runs, across route counts, and
across two TransCAD versions: it was literally the same file every time.
Reading it as a fresh uninitialized-memory read was the error, and it
survived nine "ruled out" experiments because every one of them ended by
consulting the same stale artifact.

**The lesson, stated plainly**: an error file that cannot be deleted is
not evidence about the run that just finished. Verify the freshness of a
diagnostic before reasoning from its contents -- a timestamp check would
have ended this in one step.

**What IS real and reproducible, on both versions:**

- The build writes `TransitRoutesL.bin` with a `Route_ID` column
  spanning the full int32 range across 22,380 distinct values instead of
  1 to 356, while the sibling `TransitRoutesR.bin`, written by the same
  call from the same kind of input, comes out perfect. **Leave it
  alone.** Do not aggregate it as a check and do not repair it. The
  route system is correct regardless; treat the file as opaque.
- **The DBF path does not work.** With `RouteLinks.dbf` and
  `RoutesIn.dbf`, the call returns a plausible `{"Routes", "<path>.rts"}`
  and creates NO FILES AT ALL -- no `.rts`, no companions, no `.err`.
  Silent and total.
- **`Table.Export` cannot write DBF.** It rejects `.dbf` with "Export:
  Not supported file type. 'FileName' must be either FFB (.bin), CSV
  (.csv) or Excel (.xls, .xlsx)". `route_system_build.md` is wrong on
  this. The legacy `ExportView(vw + "|", "dBASE", path, null, null)` is
  the only DBF writer, and it uppercases field names.

**Standing operational rule**: build in a freshly launched TransCAD, and
if a build ever does fail, restart the process before the next attempt so
the `.err` lock clears and the next diagnosis is not reading history.

### S-04 -- The transit link times start cold on feedback iteration 1

**Status**: NARROWED 2026-08-19; ACCEPTANCE TEST FAILED 2026-08-22 | **Priority**: 1 |
**Module**: transit network

This entry originally carried two limits, and one of them is now closed.

**1. The congested term is WIRED IN, and the residual is the warm start.**

Cube step 11 derives each period's transit time from the congested times in
five assignment output networks -- `vo.h07.net`, `vo.md5.net`, `vo.h15.net`,
`vo.ev2.net`, `vo.n11.net`. None is in the delivery, and the entry used to
read that as "the congested term has no source". That was true of the offline
data build and is no longer true of the model: U-01 and U-12 collapse those
five files into per-period fields on the one working link database, and
`HA Write Back` fills them from every assignment. `TransitSkimming.rsc` reads
`AB_<per>_TIME` and `BA_<per>_TIME` through `Args.transitPeriodNet`, rebuilds
the transit link times and the five `.tnw` networks on every feedback pass,
and reproduces the whole of step 11's chain -- the John Gibb blend, the
bus-lane weighting, the reverse-direction factors, the 15 mph floor and the
`transit_links.csv` speed override.

**What is left is the FIRST iteration, and it cannot be closed from the
delivery.** The deck's own comment says the `vo.*.net` files "are result of
an assignment-only model run following main model run", so Cube enters
iteration 1 with a previous run's LOADED network already on disk. The
converted model enters it with `Init Network Fields`' free-flow seed. So:

| feedback iteration | Cube | here |
|---|---|---|
| 1 | congested, from a prior run | free flow |
| 2 | congested, from iteration 1 | congested, from iteration 1 |
| 3 | congested, from iteration 2 | congested, from iteration 2 |

On iteration 1 the chain is exact rather than approximate at its own inputs,
because `max(fftime, 0.35*fftime + 0.65*congested)` returns `fftime` when
congested equals fftime. It is the INPUT that differs, not the arithmetic.

**Closing it is a RUN PROCEDURE, not a delivery gap.** A warm start is an
ordinary pattern for a feedback model, and the file that supplies it is one
the converted model produces itself: run the model through the feedback loop
-- with extra passes, past the three the deck codes -- and stash the converged
loaded network. Subsequent runs then start from it exactly as Cube's do.

So this does not need anything from SACOG, which matters because the standing
decision is that no further data will be requested. It needs the model to run
end to end first, which is what the rest of Phase 6 is for. The fields are
already read; nothing in the code changes.

**What it costs UNTIL then**: transit level of service is optimistic on
iteration 1 only, and DaySim's iteration-1 mode choice sees it. Whether that
survives to the converged answer is a question about the feedback loop's own
convergence rather than about this step, and it is measurable once three
passes have run -- which is the same run that produces the warm start.

**2. The networks are built AND configured.** CLOSED. `TransitSkimming.rsc`
builds each `.tnw` and immediately applies `Model Transit Pathfinder`, which
is the single owner of the calibrated pathfinder settings and is shared with
`dataprep\tnw4_pathfinder.rsc`. Walk links are on with Cube's own
`EXCLUDELINK` rule transcribed into `WalkOK`, at Cube's coded 4 mph. Drive
links stay off, which is faithful and not unfinished: `PTsystem.txt` declares
mode 15 (park-and-ride) and no `GENERATE` block in the delivered script emits
legs for it, so Cube builds no drive access either. See I-03.

**A note on the two implementations of the link time, which are NOT a
duplication.** `dataprep\tnw2_prepare.rsc` writes a non-directional
`TransitTime` at free flow, so the supply chain can be built and validated
standing alone. `TransitSkimming.rsc` writes an `AB_TransitTime` /
`BA_TransitTime` PAIR from the loaded highway and builds its own networks on
those. The pair is required and the single field is not merely a
simplification: Cube gives the reverse direction of a ONE-WAY link the forward
free-flow time scaled by 1.2 / 1.1 / 1.2 / 1.05 / 1.0 by period, and one
non-directional field cannot say that. Do not read tnw2's field as the model's
input, and do not "unify" them by making the model step read it.

### S-09 -- Cube's LINE `TIMEFAC` is not applied to in-vehicle time

**Status**: FIXED 2026-08-15, ratio 0.644 -> 0.851 | **Priority**: 1 | **Module**: transit skim

**The fix, as built.** `TIMEFAC` is per LINE and a link time is per LINK, so
the MODE dimension carries it: the mode key is the triple (Cube mode, fare
system, TIMEFAC), and the TIMEFAC component is the WHOLE PER-PERIOD VECTOR
rather than one period's value. That second point is not a refinement -- 16
routes in 2035 and 18 in 2050 carry `[2.01, 2.01, 2.01, 2.01, 1.62]`, and an
earlier attempt keyed on period 1 with an ASSERTION of period-invariance, which
fired on 2035 and is the only reason this is right. Modes go 20/25/26 to
35/46/49, at most 53 ids with the non-transit rows.

`tnw1d` emits `timefac_fields.bin` and per-period `IMP_FLD1..5`; `tnw2` builds
one `TT_<n>` link field per distinct factor as `TransitTime x n/100`; `tnw3`
registers them; `tnw4` binds `ModeTable({TimeByMode: "IMP_FLD" + period})`;
`tnw5` requests per-mode cores qualified by each mode's own field, since
`"<mode>.TransitTime"` would return the UNFACTORED time and reintroduce this
defect where it would look correct.

**Result**, over 75,829 trip rows: median ratio 0.644 -> **0.851**, with the
transferring strata now essentially exact (1 transfer 0.911, 2 transfers 0.982,
3+ 0.990). Unserved reference pairs 1,076 -> 669.

**The residual is initial wait, and it is a different open item.** The
0-transfer stratum sits at 0.789 while the transferring ones are near 1.0, and
a no-transfer trip's compared sum is `ivtt + iwait` with no `xwait` -- so
initial wait is a far larger share of it. The mechanism is known: the hyperpath
combination factor is 1.0 and `InitialWaitOverride` does not pin the reported
value, so the two must be swept together against the reference. See `TODO.md`.

---

**Original entry, for the reasoning that found it:**

Found 2026-08-14 by the first external check: scoring the skims against the
DaySim trip reference. Our `ivtt + iwait + xwait` is a **median 0.644** of
Cube's over 75,425 trip rows.

**The period breakdown is what identifies it.** Medians run 0.635 / 0.658 /
0.636 / 0.645 / 0.637 across am4 / md6 / pm3 / ev2 / ni9 -- flat to within
0.02. The free-flow link times of S-04 would show as a peak-period gap and
almost nothing at night, so S-04 is not the cause.

Bentley defines `TIMEFAC` as the "time factor applied to the travel time of
all links the line traverses", i.e. it scales the RUN TIME, so Cube's
`timea()` includes it. SACSIM codes it on nearly every route -- period 1:
1.00 x 11, 1.18 x 16, 1.62 x 41, **2.01 x 194**, 2.20 x 6, weighted mean
**1.86**. `1 / 1.86 = 0.54`, and the measured 0.644 sits between that and 1.0
because the wait terms in the sum are unfactored on both sides.

The value was extracted, attached to the route layer and registered on the
network from the beginning. Nothing ever read it.

**`RouteWeights({Time:})` is NOT the fix**, measured rather than assumed:
binding it moved 2020 am4 onlyloc's in-vehicle total from 72,722,860 to
67,210,190, DOWN and in the wrong direction. It is a perception weight that
re-chooses paths and never scales the reported core -- the same actual-versus
perceived split as `RUNFACTOR` against `TIMEFAC` on the Cube side.

**The fix.** `TIMEFAC` is per ROUTE and a link time is per LINK, so the mode
dimension is the only place the distinction can live. It does not fit the
current keying -- TIMEFAC varies within a mode on 10 of the 20 -- but two
measured facts make the split work:

- TIMEFAC never varies by period for a route (0 of 356), so the split is
  period-invariant and one mode table still serves all five networks
- splitting on the TRIPLE (Cube mode, fare system, TIMEFAC) gives 35 transit
  modes against 20 today, 39 ids with the non-transit rows, which stays inside
  the keep-ids-small rule

Then five link fields, each `TransitTime` scaled by one distinct TIMEFAC
value, `IMP_FLD` naming the right one per mode, and
`ModeTable({TimeByMode: "IMP_FLD"})` finally reading the column that was built
for this and has so far been documentation.

**Until it is fixed, every transit skim understates in-vehicle time by roughly
a factor of 1.86 on the routes that carry a 2.01**, and any mode choice
calibrated on these skims would absorb the error into its constants.


#### MEASURED 2026-08-22 on mtp_2035, and the acceptance test FAILED

This entry's own standing test was written down in the session handoff:

> The prediction is on record: person minutes (-9.60%) and the transit count
> (+58%) both move toward zero as the skims congest. If they do not, the cause
> is not S-04 and the diagnosis starts over.

Feedback iteration 2 on `mtp_2035` is the first controlled run of that test.
Same model, same scenario, same seed; the only thing that changed between the
two passes is that iteration 1 fed DaySim free-flow skims and iteration 2 fed
it the assignment's congested ones.

| mode | free flow | congested | change | share pt |
|---|---|---|---|---|
| SOV | 4,393,132 | 4,367,677 | -0.58% | -0.116 |
| HOV2 | 2,382,428 | 2,366,337 | -0.68% | -0.084 |
| HOV3+ | 2,211,355 | 2,202,988 | -0.38% | -0.016 |
| **auto** | **8,986,915** | **8,937,002** | **-0.56%** | **-0.216** |
| walk | 938,949 | 981,108 | +4.49% | +0.429 |
| **transit** | **239,031** | **241,621** | **+1.08%** | **+0.032** |
| bike | 285,441 | 257,245 | -9.88% | -0.261 |
| TNC / other | 34,468 | 35,730 | +3.66% | +0.013 |
| total | 10,513,110 | 10,481,169 | -0.30% | |

**The auto response is textbook and confirms the mechanism works.** Congesting
the network costs auto 0.216 share points and non-auto gains exactly that.

**The transit response is the WRONG SIGN for the prediction.** Congesting the
skims moved transit UP by 1.08%. The 2020 scoring found our free-flow run
carrying 58% MORE transit than SACOG's converged run, and the theory was that
congestion would bring it down. It pushes it further up, and by about one
percent against a fifty-eight percent gap -- two orders of magnitude short
even if the sign had been right.

**So the 2020 transit discrepancy is very unlikely to be S-04, and by this
entry's own rule the diagnosis restarts.**

The bike figure is not congestion and should not be read as part of this. The
bike skim itself changed materially this iteration because daily volumes
appeared on 17,713 links for the first time, which is the same event that
inverted D-20. Bike and walk move in opposite directions here for that reason.

**What this measurement is NOT.** It is 2035, not the 2020 reference year. It
is an internal iteration-to-iteration comparison, not a comparison against
SACOG's own run -- the only external reference this project has is the 2020
DaySim output set. And it is iteration 2 of 3, though the deltas are shrinking
rather than growing, so iteration 3 is unlikely to reverse a sign.

**What would settle it** is the same thing S-21 has blocked all along: the
2020 gateway table, which would let the base year reach an assignment and be
re-scored against SACOG directly. Until then this is the strongest evidence
available and it points away from S-04.

**A measurement that was missed and should not be next time.** The prediction
also names person MINUTES (-9.60%), and that could not be computed here: the
comparison needs both iterations' `_trip.tsv`, and iteration 2 overwrote
iteration 1's before anyone thought to keep it. The trip logs survive only
because they APPEND per iteration. Snapshot `_trip.tsv`, or add a
person-minutes line to the per-iteration log, before running iteration 3.

### S-05 -- The walk-link exclusion cannot be directional

**Status**: DECIDED | **Priority**: 2 | **Module**: transit network

Cube's two `GENERATE` blocks in step 12 both exclude the same links:

```
EXCLUDELINK = ((li.capclass-(10.0*int(li.capclass*0.1))) = 1,6,8,9)
```

which is `capclass mod 10` in {1,6,8,9}. Our link table splits `CAPCLASS`
into `AB CAPCLASS` and `BA CAPCLASS`, because that is how `ImportTPPlus`
reads the Cube network, and TransCAD's `WalkLinkFilter` is a link-level
selection set that cannot express a per-direction exclusion.

**Substitution**: take `AB CAPCLASS` where it is coded and fall back to
`BA CAPCLASS`. Measured on 2020, 22,650 links:

| | links |
|---|---|
| the two directions agree | 18,130 |
| one direction only is coded, so the fallback resolves it exactly | 4,412 |
| both coded and DIFFERENT, same exclusion verdict either way | 12 |
| both coded and different, **verdict differs** | **96** |

So the substitution is exact on 22,554 links and picks the AB value on 96,
which is 0.4%. The count is printed by `tnw2_prepare.rsc` on every run, so
a scenario where it grows is visible as a number rather than as a skim
difference.

A link with no `capclass` at all stays IN the walk network, which is
Cube's own answer rather than a choice: a blank numeric is zero and zero
mod 10 is not in the excluded set. In 2020 that is the 513 added transit
links, 162 miles of guideway and station connectors that Cube likewise
lets a pedestrian walk along.

### S-06 -- A TransCAD mode is a (Cube mode, fare system) pair

**Status**: DECIDED, and the transfer-fare question CLOSED 2026-08-15 |
**Priority**: 3 | **Module**: transit network

Cube declares three transit modes -- Guideway, Commuter, Local -- and
prices transfers with `FAREFROMFS`, a 20x20 matrix over FARE SYSTEMS.
TransCAD's only per-transfer fare mechanism is the mode-transfer table,
which is keyed by MODE. Three modes cannot carry twenty fare systems, so
the fare split has to happen in the mode dimension.

Splitting on fare system alone does not work either, and the delivery says
so outright: fare system 1 (RT light rail) carries Cube mode 1 routes AND
Cube mode 3 routes in both horizon years, and fare system 2 (RT bus)
carries Cube modes 2 and 3 in all three. A `MODEUSED_LRT` column keyed on
fare system could not then say "Guideway only", which is that column's
whole job.

**Substitution**: one TransCAD mode per distinct (Cube mode, fare system)
pair present in the scenario's own deck -- 20 in 2020, 25 in 2035, 26 in
2050, plus the four non-transit rows. `CUBE_MODE` and `FARESYS` are both
columns in the mode table, so every row still traces back to a line in the
deck with no reinterpretation, and both dimensions survive.

Ids are assigned per scenario and therefore differ between them.
**`Mode_Name` is the stable key**, derived from the pair as
`<G|C|L>_<fare system name>`, so per-mode skim cores line up across
scenarios even where the numbering does not.

**What this still does not reproduce**: TransCAD charges a mode-transfer
fare at MODE CHANGES only. A route-to-route transfer within one
(Cube mode, fare system) pair -- RT bus to RT bus, which Cube charges at
0.25 -- is the same TransCAD mode at both ends. The diagonal rows are
written anyway, because Caliper's own shipped
`Tutorial\ModeTransferTable.bin` carries a `1 -> 1` row with a penalty on
it, so whether they fire is a measurable question rather than a settled
one. The uniform-fare test answers it. Update this entry with the result.

**MEASURED AGAINST THE REFERENCE, 2026-08-15, and the answer splits.** The
fare block of the score is now interpretable, and it took TWO passes to get
right -- the first is recorded here because the correction is the lesson.

**First pass, and it was wrong.** Rows were classified by whether the
reference cost matched the scenario's own coded fare set. That gave a
1,844-row undiscounted tier at a median 1.010, with 1 transfer at 1.424 and 2
transfers at 2.177. The classification was contaminated: SACSIM codes fares
that are exactly half of other coded fares (0.70/1.40, 1.75/3.50), so
discounted riders leaked into the "undiscounted" tier and inflated the
transfer ratios.

**Second pass, on a better oracle.** `_person.tsv` -- delivered alongside
`_trip.bin` and never opened until now -- carries `pptyp`, the DaySim person
type. Joining it (2.5M rows, about seven seconds) partitions the fare
comparison exactly, and the tiers were DERIVED from the ratios rather than
assumed:

| person type | median ours/travcost | tier |
|---|---|---|
| 1 full-time worker | 1.000 | full |
| 2 part-time worker | 1.004 | full |
| 4 non-working adult | 1.000 | full |
| 3 retired | 2.000 | half |
| 5 university student | 2.000 | half |
| 6 high school student | 2.000 | half |
| 7 child 5-15 | 2.000 | half |
| 8 child under 5 | **5.000** | one fifth |

**SACSIM runs THREE fare tiers, not two.** The one-fifth fare for children
under five is what nothing in the earlier reading predicted, and it is why
"the value pairs are exactly bimodal at 1.0 and 0.5" was wrong.

On FULL-FARE riders, by our own transfer count:

| our transfers | n | p25 | median | p75 | median overcharge |
|---|---|---|---|---|---|
| 0 | 12,337 | 1.000 | **1.000** | 1.007 | $0.00 |
| 1 | 3,015 | 1.000 | 1.050 | 1.143 | $0.11 |
| 2 | 565 | 1.039 | 1.125 | 1.276 | $0.28 |
| 3+ | 38 | 1.000 | 1.111 | 1.222 | $0.25 |

**A direct full-fare trip matches EXACTLY.** The residual is entirely in
transfers and it is upward, in the direction this entry did not predict --
but it is SMALL, about eleven cents at the median of one transfer, and p25 is
1.000, so most transferring trips are also exact. The first pass overstated
it by a factor of roughly eight.

The transfer table itself checks out against the source, so that is not the
cause. `farefromfs[1]` inside `faresystem number=1` reads
`0.25,0.25,1.75,...`, i.e. **the diagonal is 0.25 and not zero** -- SACSIM
really does charge a quarter for an RT-to-RT reboarding -- and
`mode_transfer.bin` carries 0.24 on those pairs, which is 0.25 with S-07's
one-cent enabler subtracted. The larger values (1.74, 2.26) are full fares
from unrelated systems, also correct.

**THE FREE-PAIR TEST IS RUN AND THE TABLE IS EXONERATED (2026-08-15).**
`validation/audit_transfer_fares.py` prices every row of `mode_transfer.bin`
against Cube's own `FAREFROMFS`, resolving each row's endpoints to their fare
systems through the mode table, and comparing our full charge
(`MODEXFARE[to] + pair Fare`) to Cube's cell:

| | |
|---|---|
| rows priced EXACTLY as Cube | **1,149 of 1,225** |
| rows differing | 76 |
| rows unresolvable | 0 |
| every difference is | **exactly +$0.01** |

And all 76 are precisely the pairs Cube prices FREE -- so the differences are
S-07's enabler cent and nothing else. **The largest error this table can
contribute to a one-transfer trip is one cent, against a measured median
overcharge of $0.11.** The table is not the cause, and the S-09 `TIMEFAC`
hypothesis is refuted with it: of the 73 rows whose endpoints share a (Cube
mode, fare system) -- the pairs that exist ONLY because of the split -- 55
carry Cube's diagonal exactly and the other 18 are free pairs at the same
cent.

**What the residual actually is.** The per-trip difference on full-fare
riders has two shapes, and both are S-11 rather than a fare defect:

| transfers | exact or the S-07 cent | commonest nonzero difference |
|---|---|---|
| 0 | **69.7%** | +0.88, +0.12 (between coded values) |
| 1 | 34.9% | **+0.25 on 16.8%** (a whole coded transfer fare) |
| 2 | 11.0% | +0.25, +0.50, +0.58 (whole coded fares) |

- **Steps at whole coded transfer fares** are transfers WE make that the path
  Cube priced did not. Our path differs from Cube's.
- **Values between coded fares** (+0.12, +0.14, +0.17, +0.88) cannot be paid
  by any single path. They can only come from an AVERAGE -- Cube's `FARE`
  core is a probability-weighted mean over its enumerated route set, exactly
  as its time cores are.

The corroboration is the gradient: agreement runs 69.7% at zero transfers,
34.9% at one, 11.0% at two. It decays exactly as the number of routes Cube
could have averaged over grows.

**Disposition: S-06 closes as a table question. The fare residual folds into
S-11**, S-07 remains the only fare defect of our own, and the transfer table
is NOT to be tuned.

**The lesson, and it is bigger than the fare.** The first pass built its
classifier out of our OWN data -- the coded fare set -- and got an answer that
was wrong by a factor of eight, in a direction that made the conversion look
worse than it is. The delivered ABM outputs held the right partition the whole
time, in a file nobody had opened. Before building a classifier from what the
conversion knows, check what the source system already recorded.

### S-07 -- The transfer-fare enabler costs one cent on a zero fare

**Status**: DECIDED | **Priority**: 3 | **Module**: transit network

TransCAD's transfer-fare stage runs only when all three of these hold: a
mode-table transfer-fare column that is nonzero SOMEWHERE, a `FareMethod`
on `ModeTransfers`, and a pair-fare column with no negative anywhere. A
column of zeros is read as the option being absent, and a single negative
silently disables the whole stage. There is no way to say "enabled,
charging nothing".

The charge is `MODEXFARE[to] + pair_fare[from][to]`, so `MODEXFARE` is set
to 0.01 on every transit row and `tnw1e_mode_transfer.py` subtracts it back
out of every pair cell, clamped at zero.

**Substitution**: where Cube codes a transfer fare of exactly 0.00, the
conversion charges 0.01, because the pair cell cannot go negative without
disabling the stage. 18 of 400 cells in 2020, 20 of 625 in 2035, 21 of 676
in 2050. Not worth fighting; recorded so it is never mistaken for a
rounding error.

### S-08 -- Cube's enumeration wait clamps are deliberately not bound

**Status**: DECIDED | **Priority**: 3 | **Module**: transit network

`PTfactor.txt` codes `REWAITMIN = 5` and `REWAITMAX = 30`, and the obvious
mapping is `TimeGlobals({MinInitialWait, MaxInitialWait, MinTransferWait,
MaxTransferWait})`. That mapping is wrong twice over and is not made.

Cube applies these during route ENUMERATION, and enumeration does not use
the wait curves at all -- it uses `(60/frequency)/2`. Route EVALUATION,
which is what produces the skim, reads the curves unclamped. TransCAD's
`Min`/`Max` wait globals clamp the evaluated wait that lands in the skim.

Binding 5 and 30 there would clip `IWAITCURVE 1` at both ends (it runs 2.33
minutes at a 5-minute headway to 45 minutes at 240) and would override the
`InterArrival: 0.5` that reproduces `XWAITCURVE 2` exactly. In other words
it would corrupt the two wait mechanisms this conversion went to some
trouble to get right, in order to transcribe a numeral.

**CORRECTED 2026-08-14, after reading the configuration back off a built
network. NOT BINDING AN OPTION IS NOT THE SAME AS THE BEHAVIOUR BEING
ABSENT.** This entry originally concluded that the cost of leaving the
clamps out was a less bounded search. That was wrong. The platform has its
own defaults, and the first `tnw4` run baked them:

```
MINIW = 2    MAXIW = 60      initial wait clamped to [2, 60]
MINXW = 2    MAXXW = 60      transfer wait clamped to [2, 60]
```

So the "unclamped" behaviour was never in place. Curve 1 was floored at 2
minutes below roughly a four-minute headway, and transfer wait was capped
at 60 above a two-hour one. Getting Cube's actual behaviour required
SAYING SO: `MinInitialWait: 0, MaxInitialWait: 999, MinTransferWait: 0,
MaxTransferWait: 999`, now explicit in `tnw4_pathfinder.rsc` and verified
on the rebuilt networks.

**The general lesson is worth more than the entry.** A decision to "leave
an option at its default" is only meaningful once the default is READ. Four
other platform defaults with no SACSIM counterpart were found in the same
pass and are now zeroed explicitly: a 3-minute global transfer penalty
(`XPENT`, against an uncoded `XFERPEN`), a 5-minute layover, 0.25-minute
dwell on and off, and a 0.40 global transfer fare. A 240-minute cap on
total modal impedance (`MAXTT`) was widened to 9,999, since Cube's
equivalent `RECOSTMAX` is uncoded and defaults to effectively nothing.

**What is still given up**: a less bounded path search than Cube's, since
Cube does clamp during enumeration and we clamp nowhere. That is a SPEED
risk, not a correctness one. If a skim will not finish, these are the first
numbers to try, with the cost to the wait cores measured and recorded here.

### S-02 -- 73 transit nodes are given synthesized coordinates

**Status**: DECIDED | **Priority**: 2 | **Module**: transit geography

`2020_transit_links.csv` references 73 nodes that `base.net` does not
contain. Cube tolerates this: step 11 merges with `merge record=true` and
a Cube network holds topological nodes with no coordinates. TransCAD is a
GIS and requires geometry.

Confirmed a property of the source, not of our import: two independent
imports of `base.net` both yield exactly 13,757 nodes.

**Substitution**: create the 73 nodes, placing each by chaining along the
alignment from an existing anchor node using the coded link distances.
All 73 are reachable this way (17 directly adjacent, the rest out to 14
hops); none is isolated.

**Why it should not change results**: `transit_links.csv` carries an
explicit `DIST` and `SPEED` per link, and the model uses those coded
values rather than geometric length. The converted link `Length` is
populated from coded `DIST`.

**The risk to verify**: if any TransCAD pathfinder or route-system
operation falls back on geometric length, synthesized coordinates would
leak into results. Check explicitly after the build and record the
outcome here.

**VERIFIED 2026-08-16, and the risk does not materialize. Two findings.**

**1. The distance core IS geometric today, and that is a CHOICE, not a
constraint.** `Network.CreatePublic` adds `Length` automatically as the
first link attribute, and that particular field cannot be redefined --
naming `Length` in `AddLinkField` is silently skipped. So the built-in
`In-Vehicle Distance` core is geometric.

**But coded distance is one line away.** `Length2` can be added as its own
link field and skimmed as its own core, exactly the way `TransitTime` and
the per-TIMEFAC `TT_<n>` fields already are in `tnw3_build.rsc`:

```
o.AddLinkField({Name: "Length2",
                TransitFields: "Length2", NonTransitFields: "Length2"})
```

and then request the qualified core in `tnw5_skim.rsc`. Nothing about the
platform forces geometric distance; only the built-in `Length` attribute is
fixed. **If a converted step ever needs distance, add that field and point
the step at the `Length2` core rather than at `In-Vehicle Distance`.**

**2. It does not matter, for two independent reasons.**

*Cube skims no transit distance at all.* Step 12 skims `mw01`-`mw11`
(times, waits, fare, boardings, generalized cost) and not one of them is a
distance. `In-Vehicle Distance` is a core WE request that the source model
does not produce, so no reproduced quantity depends on it. **This is not a
conversion defect; there is nothing to be unfaithful to.**

*And on the links transit actually rides, the two lengths agree.* Measured
over all 22,716 route-link hops in 2020:

| | geometric `Length` | coded `Length2` | coded / geometric |
|---|---|---|---|
| all 22,650 links | 9,712.2 mi | 9,579.1 mi | 0.9863 |
| **the 22,716 route hops** | **6,216.5 mi** | **6,232.5 mi** | **1.0026** |

Per hop the median ratio is exactly 1.000, and only 112 hops of 22,716
(0.5%) differ by more than 10%. The large per-link divergences the geometry
build warns about (this sample ranges 0.439 to 3.468) are real but sit
overwhelmingly on links no route traverses.

**Consequence for our own validation, stated because it is the only place
this reaches**: the coverage check that compared our ride miles against
DaySim's `travdist` used the geometric core. At a 0.26% aggregate
difference over route hops, the 1.176 median coverage figure is unaffected
at any precision that argument relied on.

**Still open for the HIGHWAY side.** These networks are transit. When
`Initialization.rsc` builds the highway routing networks, anything that
minimises on distance must be pointed at `Length2` explicitly -- Cube's
coded distances are modelling assumptions and differ from geometry by up
to a factor of three on individual links. Re-check there; this entry
covers transit only.

**The standing rule this leaves behind**: a model step that consumes a
distance must name the core it means. `In-Vehicle Distance` is geometric;
a `Length2` core is the coded value. Neither is wrong, and picking by
accident is. No step converted so far consumes a transit distance at all --
mode choice on this model does not -- so nothing is currently exposed.

### I-07 -- A timed-transfer pulse node that exists in no network

**Status**: REPRODUCED | **Priority**: 3 | **Module**: tnw1c_xfer_wait_table.py

`PTfactor.txt` sets a 5-minute pulse wait curve at node 6325, annotated
`;glenn`:

```
XWAITCURVE=105,NODES=6104,3551,6325       ;glenn
```

Node 6325 is absent from the 2020, 2035 AND 2050 networks. The other two
nodes on that line are present, so the line is not wholly dead.

Inert rather than wrong: Cube applies a wait-curve override by node, and
an override at a node no path can reach simply never fires. 109 of the
110 pulse nodes resolve.

Carry it through as coded. Do not drop it from the converted table and do
not attempt to repair it: if a later network adds node 6325, the source
model would start applying the override there, and so should the
conversion.

**Extended 2026-08-13, and the count is larger than "1 of 110".** The
original check asked whether the node exists in the NETWORK. The question
that decides whether the override ever fires is whether any route STOPS
there, and that is a stricter test:

| scenario | pulse nodes coded | with a route stopping there | dead |
|---|---|---|---|
| 2020 | 110 | 91 | **19** |
| 2035 | 110 | 105 | 5 |
| 2050 | 110 | 105 | 5 |

2020's 19 dead overrides are mostly a service-coverage artifact rather
than a coding error: the pulse node list is shared across scenarios (the
PT support files are byte-identical, S-01), and 2020 runs fewer routes,
so stations that later scenarios serve are simply not served yet. Node
6325 is dead in all three and remains the one genuine orphan.

Same disposition: carry every coded override through to the transfer wait
table and let the ones with no route generate no rows. Do not prune the
source list, and log the resolved count per scenario per run so a future
network change is visible as a change in coverage.

### S-10 -- The access catchment is wider than Cube's, and the score cannot see it

**Status**: REPRODUCED | **Priority**: 2 | **Module**: tnw4_pathfinder.rsc

Cube caps a generated access leg at forty minutes of walking
(`COST=li.distance*15` is four miles an hour, `MAXCOST[1]=10*40`), and we
set `TimeGlobals({MaxAccessWalk: 40, MaxEgressWalk: 40})` to match. The
cap therefore converts exactly. What does NOT convert is the second half
of Cube's rule: `MAXNTLEGS=10*5` generates only the five NEAREST access
legs to each of ten target modes, so in any area with more than a handful
of stops within walking distance, Cube's effective catchment is a small
fraction of forty minutes. TransCAD has no per-stop access-leg count, so
the forty-minute cap is the only thing bounding the catchment, and it
binds far less often.

**Why it matters more than it looks.** The transit level-of-service
comparison is against `ivtt + iwait + xwait`, and that sum contains NO
walk term -- the DaySim reference substitutes its own walk for Cube's, so
walking is invisible on both sides. A path that walks a long way to a
faster ride is therefore scored as a SHORT trip rather than as a long one,
and the wider catchment shows up not as excess walk but as a shortfall in
in-vehicle time.

Measured 2026-08-15 on 2020 md6 `onlyloc`, the largest reference cell
(13,254 O-D pairs, 20,547 joined trips), varying `MaxAccessWalk` and
`MaxEgressWalk` alone:

| cap | joined | median ratio | med in-vehicle | med walk | p90 walk |
|---|---|---|---|---|---|
| 40 (Cube's coded value) | 20,547 | 0.828 | 7.22 | 14.20 | 28.13 |
| 20 | 20,247 | 0.893 | 8.40 | 13.46 | 23.38 |
| 10 | 14,967 | 0.936 | 9.70 | 9.25 | 13.70 |
| 5 | 9,521 | 0.983 | 11.16 | 6.35 | 8.35 |

Tightening the cap does exactly what the mechanism predicts: it forces
paths off the long walk and onto the ride, and in-vehicle time rises by
more than half between 40 and 5. **It is not a fix.** The gain is bought
with coverage -- at a ten-minute cap more than a quarter of the reference
trips can no longer be served at all, and those are trips DaySim really
made. A ratio that improves while the denominator shrinks is selection,
not accuracy.

**Disposition: keep 40, which is what Cube codes, and register the gap.**
Tightening below the source's own coded value would be inventing a
parameter to fit a reference, which is the failure this project is built
to avoid. The number to watch is in-vehicle time, not the cap.

This is the fourth of the five structural gaps under D4 and the first one
shown to carry a measurable cost. See also I-10, which rules out the walk
WEIGHT as an explanation, and ROADMAP 4.8.

### S-12 -- `?_taz.dbf` is absent and nothing in the delivery writes it

**Status**: PENDING | **Priority**: 3 | **Module**: airport model (step 35)

Step 35 (the airport compatibility matrix) reads `?_taz.dbf` for its
taz-to-RAD lookup. No file matching `*_taz.dbf` exists anywhere in the
delivery, and no delivered script writes one -- every `.s` was searched for a
producing FILEO / RECO / print target and only the consumer exists. Same
class as the missing `vo.*.net` assignment networks (S-04).

**Substitution**: read `TAZ21.dbf` in step 35, as step 34 already does. Its
intended content is almost certainly a per-scenario copy of the same
taz-to-RAD mapping, and using the one delivered mapping makes steps 34 and 35
consistent with each other. Note the risk explicitly: if the real
`?_taz.dbf` carried the OTHER mapping (the `TAZ21RAD07.txt` vintage, D-06),
the substitution changes which zones the airport model treats as compatible,
and nothing in the delivery can settle which was intended.

Found by the LOOKUP coverage audit (`validation/audit_lookups.py`).

### S-13 -- Boardings by mode are reconstructed, and 21% of cells cannot be

**Status**: REPRODUCED | **Priority**: 2 | **Module**: transit skim
(`dataprep/tnw7_boardings.rsc`)

Cube reports three boarding cores -- `brds` (total), `rabrds` (rail) and
`cobrds` (commuter). TransCAD's pathfinder has NO boarding-count skim
variable at all, so none of the three can be skimmed and all three are
reconstructed after the fact.

**`brds` is EXACT and is not a substitution.** A path with n transfers boarded
n+1 times, which is Cube's own identity rather than an approximation. Verified
on the delivered skims: `brds - (Number of Transfers + 1) x served` sums to
exactly 0. The one trap is that it holds only where a path EXISTS -- on an
unconnected or masked pair the transfer count is 0 and `0 + 1` would assert a
boarding on a pair with no service. Connectivity is tested as In-Vehicle
Time > 0, which is exact here because `PermitWalkOnly` is false on every
class, so any path must ride something.

**`rabrds` / `cobrds` are the substitution.** We have per-mode in-vehicle TIME
(tnw6's `railt` / `commt`) and no per-mode boarding count, so a cell is
certain in three cases and not in the fourth:

| case | value | certain? |
|---|---|---|
| no path at all | 0 | yes |
| the group rides nothing on this pair | 0 | yes |
| the group rides ALL the in-vehicle time | `brds` | yes |
| the path mixes this group with another | -- | **NO** |

Mixed cells are left **NULL**. They are NOT filled by splitting `brds` in
proportion to time: that would produce a full, plausible, fractional core
indistinguishable from a measured one, and a null says "not known" where a
number would say "this many".

**Measured coverage, all 60 cells (`validation/boarding_cores_2026-08-15.txt`):
`rabrds` known on 78.6% of cells, `cobrds` on 86.7%.** By class, and the
pattern is a check on the method rather than a surprise:

| class | rabrds | cobrds | why |
|---|---|---|---|
| `onlyloc` | 100% | 100% | `delmode=1-2` removes both groups, so both ride nothing everywhere |
| `mustlrt` | 54.7% | 100% | commuter is deleted in this class; rail is required and therefore mixes |
| `mustcom` | 84.2% | 62.7% | the mirror case |
| `walk` | 75.6% | 84.0% | unrestricted, so the most mixing |

**The fix, if it is ever wanted**: nothing in the skim can supply it. It would
take a path-level enumeration that reports boardings per mode, which is a
different query than a skim.

Coverage is re-logged to a dated report on every run, so a partly-filled core
can never be read as complete.

### S-13's nulls do not survive the OMX export, 2026-08-19

This entry's whole point is that a mixed-mode pair's boardings-by-mode is
UNKNOWN and must stay null rather than be allocated in proportion. That
still holds inside the model, and the rule that produced it is unchanged.

It does NOT survive to the exported file, and the reason is a format limit
rather than a decision about the model. OMX has no null; TransCAD writes one
as `-DBL_MAX`; DaySim would read that as a number. So `Model Zero Nulls`
flattens every null to 0 on the way out, and the `.mtx` is flattened with it
rather than copied. See S-18's third finding.

**The distinction is recoverable and that is what makes the flattening
acceptable.** An unknown cell is exactly one where `0 < railt < ivtt` -- the
rule is a property of the data, not of the null -- so any consumer that
cares can reconstruct the unknown set from the matrix itself. Neither core
is read by DaySim: its roster names `brds` and not `rabrds` or `cobrds`.

**A zero here does mean "zero boardings" where the honest answer is "not
known", and that is a real loss.** The alternative was a second 450 MB copy
of every transit skim so the `.mtx` could keep its nulls while the OMX lost
them, on 20 matrices per feedback iteration. If the unknown set is ever
needed as data rather than as a rule, write it out as a count or a flag
core, not by restoring the nulls.

### S-11 -- Cube's skims are route-set AVERAGES; a pathfinder skim is not

**Status**: REPRODUCED | **Priority**: 1 | **Module**: tnw5_skim.rsc (D7: register, not approximate)

This is the largest single structural difference in the transit conversion,
and it is not a parameter.

**Cube.** `TIMEA`, `IWAITA` and `XWAITA` are AVERAGE SKIMS. Bentley's PT
theory states the rule outright: "Because multiple routes might connect zone
pairs, average skims weighting each route according to its probability of
use." The route set being averaged is everything the enumeration admitted
inside the spread band, `max(SPREADFACT x GCost, GCost + SPREADCONST)`, which
SACSIM codes as `max(1.10 x GCost, GCost + 10)` with `BESTPATHONLY` left at
its default of false. Cube's own alternative, `BESTTRIPSKIMS`, computes "the
actual time for the best route" and SACSIM does not use it.

Bentley's own traced example makes the size of the effect concrete. Two
routes from 1129 to 757, in-vehicle 45.85 and 37.70 minutes at probabilities
0.5248 and 0.4752, give a reported skim of 41.98 against a best route of
37.70 -- 11.3% above the minimum, on two routes.

**TransCAD.** `Network.PublicTransportSkims` offers exactly two methods, `PF`
and `SP`, and we use `PF`. A pathfinder skim reports the HYPERPATH: at each
stop the traveller boards whichever attractive line comes first, so it does
average, but over the attractive line set at a node rather than over a set of
complete enumerated routes inside a cost band. `Combination({CombinationFactor:})`
widens that attractive set and is already at its maximum of 1.0; measured, in
-vehicle time moves only from 6.85 to 7.22 minutes across factors 0.1, 0.5 and
1.0, so the control exists and cannot reach far enough. There is no option to
average over a route set.

**Why it shows up as a walk problem and an in-vehicle problem at once.**
Generalized cost weights walk at Cube's `RUNFACTOR` of 2.0, so inside a
ten-percent band a route that walks thirty-five minutes and rides ten can be
just as attractive as one that walks nine and rides thirty-five. Cube
averages the two and reports an in-vehicle time between them. We report one
strategy's, and it is the short-ride end. That is the same observation as
S-10 seen from the other side: our walk is high and our in-vehicle time is
low because those are the two halves of one substitution, and the compared
sum can see only the second.

**The evidence that it is this and not the supply.** Stratified by path type
WITHIN a trip-length band, so length is controlled for:

| reference band | onlyloc | mustlrt | mustcom |
|---|---|---|---|
| 15 - 20 | 0.786 | 0.950 | 0.756 |
| 30 - 40 | 0.745 | 0.712 | 0.966 |
| 40 - 50 | 0.661 | 0.652 | 0.969 |
| 50 - 70 | 0.629 | 0.486 | 0.932 |
| 70 - 100 | 0.516 | 0.497 | 0.862 |
| 100 + | 0.251 | -- | 0.722 |

`mustcom` restricts to a sparse commuter deck that is close to
point-to-point, so an O-D pair has few substitutable routes and little to
average. It holds between 0.86 and 0.97 on every long band. `onlyloc` admits
every local route and collapses to 0.25 on the same trips. `mustlrt` behaves
like `onlyloc` on long trips because requiring light rail at some point in
the trip leaves the feeder legs unrestricted.

**So where alternatives are few we essentially match Cube.** That is the
strongest statement the validation supports about the rest of the
conversion: the network, the link times, the fares, the wait curves and the
transfer machinery are all good enough to reproduce Cube to within a few
percent whenever the path choice is not the free variable.

### WHY THIS BECOMES A MODE-SHARE ERROR, measured 2026-08-25

This entry explained the SKIM difference. It did not explain how a skim
difference becomes a **+59.88% over-prediction of walk-access transit trips**,
and the mechanism is a property of the DaySim seam that is worth stating
separately.

**DaySim's skim roster names seven transit cores** -- `ivtt`, `railt`, `commt`,
`iwait`, `xwait`, `fare`, `brds` -- **and there is no walk core.** DaySim
computes access and egress walk itself from parcel-to-stop distances and adds
it to whatever the skim reports. So the walk our path spent to reach a faster
route is **never charged to anyone**: we hand DaySim a short ride time, and
DaySim bills the traveller its own much shorter parcel-based walk.

Measured on 75,829 reference trips from the completed 2020 run
(`validation\diag_walk_trade.py`, report `walk_trade_2026-08-25.txt`):

| | median | p75 | p90 |
|---|---|---|---|
| our walk, both ends | 15.86 min | 24.60 | 32.44 |
| the walk DaySim actually charges | 9.60 min | 13.60 | 18.20 |
| EXCESS, ours minus DaySim's | **5.87 min** | 11.71 | 19.25 |

**54.4% of reference transit trips have our path walking five or more minutes
further than DaySim charges.** And the shortfall tracks that excess almost
perfectly, on no-transfer trips where no transfer machinery is involved:

| excess walk over DaySim's | n | median ratio |
|---|---|---|
| we walk LESS | 9,266 | **0.925** |
| 0 to 5 min | 12,996 | 0.883 |
| 5 to 10 min | 11,217 | 0.816 |
| 10 to 20 min | 10,971 | 0.642 |
| 20 min or more | 4,181 | **0.502** |

Our own reported time barely moves across those bands (13 to 16 minutes) while
the reference climbs from 18 to 34. **We hold the ride down by walking, and the
seam throws the walk away.**

**It is most of the shortfall and not all of it.** On the 8,601 no-transfer
trips where our walk is within two minutes of DaySim's, the median ratio is
still **0.909**. Roughly half the gap survives matching the walk and is NOT
explained by this mechanism.

**The cap is not the fault.** `Args.TransitMaxAccessWalk` is 40 minutes because
Cube codes `MAXCOST[1]=10*40`. Both models permit the same walk; only ours
spends it. Lowering it would be a NEW substitution rather than a correction and
would have to be registered as one -- but it is now the most promising lever on
the largest validation gap the conversion has.

**S-04 is not the cause and that is now settled by measurement.** The prediction
on record was that congesting the skims would move the transit over-prediction
toward zero. Three feedback iterations later it went from +58.18% to +59.88%.
Highway congestion barely reaches transit in-vehicle time in this model:
comparing our own am4 against md6 on 290 common `onlyloc` pairs, the median
difference is 0.000 minutes and the 90th percentile is 0.97.

**The FARE core is an average too, and it decays the same way.** The
mode-transfer table was audited exhaustively against Cube's own `FAREFROMFS`
(S-06) and prices 1,149 of 1,225 pairs exactly, the other 76 being S-07's
enabler cent on Cube-free pairs -- so the table can contribute at most one
cent to a trip. Yet on full-fare riders the share of trips priced exactly
runs **69.7% at zero transfers, 34.9% at one, 11.0% at two**, and the
differences are of two kinds: whole coded transfer fares (transfers we make
that Cube's priced path did not) and values BETWEEN coded fares (+0.12,
+0.14, +0.88) that no single path can pay. A value between the discrete
fares is only producible by an average. So Cube's `FARE` core averages over
the route set exactly as its time cores do, and agreement decays as the
number of routes available to average over grows. Same mechanism, third
core.

**The independent check: our paths DO physically cover the trip.** Everything
above is measured on time, and all of it comes from our own skim, so it
cannot by itself distinguish "we ride a different route" from "we never get
there". `travdist` on a DaySim trip record settles that. It is the HOV2 AUTO
skim, a road distance for the same O-D pair owing nothing to our transit
skim, which makes it useless as a comparison and exactly right as a
DENOMINATOR. Coverage below is our in-vehicle miles plus our walk miles, the
latter at Cube's own four miles an hour, over that auto distance:

| reference band | auto miles | our in-vehicle | our walk | coverage |
|---|---|---|---|---|
| 0 - 10 | 0.95 | 0.48 | 0.64 | 1.246 |
| 15 - 20 | 1.94 | 1.32 | 0.89 | 1.177 |
| 30 - 40 | 3.97 | 4.04 | 1.13 | 1.198 |
| 50 - 70 | 6.65 | 6.99 | 1.46 | 1.204 |
| 100 + | 11.52 | 13.21 | 2.35 | 1.226 |

Median coverage is 1.176 over all 56,642 no-transfer trips, p10 is 0.987, and
only 738 trips (1.3%) cover less than 80% of the road distance. **Our paths
span the O-D pair, at every trip length, by a consistent margin of about
eighteen percent** -- which is what transit plus walk should look like against
a car.

The shape is the point. **Coverage is FLAT across the bands while the time
ratio collapses from 0.901 to 0.467.** If we were short because our paths did
not reach, coverage would fall with trip length alongside the ratio. It does
not move. So the missing minutes are not missing miles: Cube is spending more
time over a comparable distance, which is what averaging slower and more
circuitous routes into the reported value does. S-11 is confirmed from a
direction that uses none of our own timing.

**Disposition: register, do not tune.** No pathfinder parameter reproduces a
probability-weighted mean over an enumerated route set, and every parameter
that moves the reported number in the right direction does so by inflating a
component that is not the one that is wrong -- the combination factor by
raising wait, the access cap by discarding pairs. Both were measured and both
were rejected on those grounds. See S-10 and the sweep table in `LOG.md`.

**What would close it**, and it is a scope decision rather than a fix: skim
the four path types, then form the reported cores as a probability-weighted
blend across a set of restricted skims chosen to span the same substitution
Cube averages over. That is building a route-set average out of pathfinder
runs, it has no basis in anything SACOG delivered, and it should not be
started without a decision to do so.

This is the fifth structural gap under D4 and it subsumes the cost-band half
of it.

### S-14 -- RETIRED. The intrazonal floor had an option all along

**Status**: RETIRED 2026-08-19 -- not a substitution, a bug in our code |
**Priority**: 3 | **Module**: Initialization.rsc

Cube's distance skim fills its own diagonal at line 489:

    iz1 = lowest(1,1,0.005,10000)*0.5

`lowest` takes the single lowest value in the row that is **at least 0.005
and at most 10000**, and halves it. The 0.005 floor exists so a
near-zero interzonal distance -- a pair of centroids a few feet apart, or a
zero left by a link the exclusion group removed -- cannot become the zone's
own intrazonal distance.


### THIRD FILE FOUND UNFIXED, 2026-08-23

The retraction below says the British-spelling bug and the dropped floor were
corrected. They were corrected in `Initialization.rsc` and
`BikeAndDailyVolume.rsc`. **`HighwaySkimming.rsc` was missed**, and it runs the
same call 162 times per feedback iteration -- six cores times three value-of-
time classes times nine periods. Found by the Phase 6 semantic review.

It carried all three of the original problems: `Neighbours`, so the neighbour
count sat on an undocumented class default; no `MinimumValue`; no
`MaximumValue`. Corrected in place, and `grep -n "Neighbours" src\*.rsc` now
returns only the two comments that describe the bug.

No number moves on `mtp_2035`. Measured across four period-class skims and all
six filled cores: smallest off-diagonal candidate 0.51335 min and 0.17112 mi
against a floor of 0.005, largest value anywhere 210.24 min against a ceiling
of 10000, zero off-diagonal zeros. Neither bound binds, and the diagonal is
exactly half the nearest neighbour, which is what Cube returns. The 2020 and
2050 networks remain unmeasured, which is what this entry already warns about.

**The general lesson, and it is now in the semantic-review brief**: a RETIRED
or RETRACTED entry records that a fix was MADE, not that it was made
everywhere. When an entry is resolved, grep the whole `src\` tree for the
pattern before closing it.
### RETRACTED 2026-08-19: BOTH PREMISES WERE WRONG, AND SO WAS THE CODE

This entry claimed that `Distribution.Intrazonal` "has **no minimum-value
option**" and that `Matrix.CalculateIntrazonals` "is absent from the API
reference entirely". Neither holds. Read off the INSTALLED help on this
build, `<install>\Help\GISDK\api\distributionintrazonal.htm`:

| Cube's `lowest(1, 1, 0.005, 10000) * 0.5` | the option |
|---|---|
| the single lowest value | `Neighbors: 1` |
| halved | `Factor: 0.5` |
| at least 0.005 | `MinimumValue: 0.005` |
| at most 10000 | `MaximumValue: 10000` |

All four map. There was never a substitution to register.

**The code carried a second fault, and MEASURING it is what says how much it
cost.** `Init Distance Skim` wrote `iz.Neighbours = 1` -- BRITISH SPELLING.
The property is `Neighbors`, so the assignment named nothing and was silently
ignored: an unknown property assignment on a GISDK class object is a NO-OP,
not an error, so a misspelling reads as a setting that took.

**It changed NOTHING, and that is measured rather than argued.** The skim was
rebuilt with all four options correct and the diagonal is identical to the
digit:

| | before the fix | after |
|---|---|---|
| min | 0.085558 | 0.085558 |
| max | 10.192652 | 10.192652 |
| mean | 0.589888 | 0.589888 |
| below 0.005 | 0 | 0 |

(`validation\distance_skim_probe_before_neighbors_fix.txt` against
`validation\distance_skim_probe.txt`, mtp_2035, 2,315 zones.)

So `Distribution.Intrazonal`'s own default for `Neighbors` is 1 on this
build, and the ignored assignment happened to name the value the class was
going to use anyway. `MinimumValue` likewise moves nothing here, because the
count of intrazonals under the floor was already zero.

**Say the impact, not the diagnosis.** An earlier draft of this paragraph
asserted the default was "a mean over several neighbours" and that the
misspelling had therefore corrupted the diagonal. That was written from the
sibling class's documented default of 3 and was never checked; the
measurement above says otherwise. The bug was real, the fix is right, and
the cost on this model is zero -- and only the third of those could be
settled by running it.

**What it would have cost on a different model** is the whole point of
fixing it: a class default is not a contract, and the next build or the next
class could default to 3. The correction removes the dependency.

**Both are corrected**, in the same commit as `BikeAndDailyVolume.rsc`, which
needed the identical call and would otherwise have inherited both mistakes.

**The original substitution text, for the record:**

> `Distribution.Intrazonal` takes `Neighbours` and `Factor`, which reproduce
> the "lowest one, halved" part exactly, and it has no minimum-value option.
> Substitution: the nearest neighbour halved, with no floor. The exposure is
> bounded and small: it can only differ on a zone whose nearest neighbour
> sits under 0.005 miles (26 feet).

**MEASURED 2026-08-18 on the first real run, and the exposure is ZERO on
this scenario.** `validation/probe_distance_skim.rsc` reads the built
diagonal off `skim.auto.distance.mtx` after the intrazonal fill:

| | mtp_2035 |
|---|---|
| zones | 2,315 |
| intrazonals below Cube's 0.005 floor | **0** |
| smallest intrazonal | 0.0856 miles |
| zero or null intrazonals | 0 |

The smallest intrazonal is seventeen times the floor, so `lowest`'s
`0.005` argument never binds and the floorless substitution returns exactly
what Cube's expression would have returned. There is nothing to close.

**The measurement is per scenario, not general.** It rests on the 2035
network's centroid spacing, and a network with two centroids closer than 26
feet would put the floor back in play. Re-read the diagonal on 2020 and
2050 when those are run; the probe takes seconds and prints the count
directly. Until then this entry is measured for 2035 and unmeasured for the
other two.

**If it ever does need closing**: read the skimmed row minima first, count
the rows under 0.005, and fill those rows from the second-lowest value.
That is a five-line pass over the matrix and it needs no new API.

### S-15 -- Cube's skim exclusion is directional; a TransCAD link disable is not

**Status**: REPRODUCED | **Priority**: 2 | **Module**: Initialization.rsc

Cube step 4 excludes links from the distance skim by group:

    PHASE=LINKREAD
    if (li.capclass=0,7,99,61 || li.speed=0 || li.distance=0)  ADDTOGROUP=1
    PHASE=ILOOP
    PATHLOAD PATH=li.distance, EXCLUDEGRP=1, MW[1]=pathcost, noaccess=0

A Cube network stores one record per direction of travel, so `ADDTOGROUP`
acts on ONE DIRECTION. `Network.Update.DisableLinks` acts on the whole link,
and the import merged the two directional records into one AB/BA link, so a
disable would remove a direction Cube kept.

**It is not a hypothetical.** Measured 2026-08-16 over the three converted
networks, links that qualify for exclusion in one direction only:

| scenario | links | qualify (AB) | two-way | qualify in ONE direction only |
|---|---|---|---|---|
| 2020 | 22,137 | 4,072 | 17,725 | **99** |
| 2035 | 22,147 | 3,601 | 17,735 | **57** |
| 2050 | 22,147 | 3,431 | 17,735 | **46** |

**Reproduced exactly, by impedance rather than by exclusion.** The skim
minimizes `SkimDist`, a per-direction field carrying the coded distance, or
999999 in a direction Cube would have excluded. A path that has no
alternative to an excluded link therefore comes back at an absurd value
rather than at a plausible one, and the step zeroes every cell at or above
100000 -- which is Cube's own `noaccess=0` for those pairs. The threshold
sits far above the longest real path in a region running Yuba City to
Placerville and far below one prohibitive link.

**The threshold was confirmed against a built skim on 2026-08-18**, which
until then rested on reasoning about the region's size rather than on a
number. `validation/probe_distance_skim.rsc` reads the whole-matrix extremes
off the row marginals of `skim.auto.distance.mtx`:

| | mtp_2035 |
|---|---|
| longest surviving path | 162.5 miles |
| shortest value in the matrix | 0.0856 miles (an intrazonal) |
| centroids with no path at all (row sum zero) | 0 |

162.5 miles is a plausible corner-to-corner path for a region running Yuba
City to Placerville, and it is three orders of magnitude below the 100000
cut, so no prohibitive path survived the filter and no real path was caught
by it. The shortest value in the whole matrix being an intrazonal is the
second thing worth seeing: an intrazonal shorter than every interzonal is
what the fill is supposed to produce.

This is registered as a substitution rather than an equivalence because the
MECHANISM differs and a future step could reuse the same network with a
different minimand and not inherit the exclusion. Any later step that must
honour Cube's exclusion group has to minimize `SkimDist`, not `Distance`.


### THE `noaccess` CLAIM IN THIS ENTRY WAS WRONG UNTIL 2026-08-23

This entry stated that the step "zeroes every cell at or above 100000 -- which
is Cube's own `noaccess=0` for those pairs". That is what the code INTENDED.
What it did was zero one core of six, because the loop applying the mask
consumed the mask on its own first pass. **The register therefore asserted the
defect away**, and the Phase 6 semantic review found it by reading the code
rather than the entry.

Full evidence, measurement and fix: **D-31**, priority 1, the first defect in
this conversion that changed an input to a choice model.

The 999999 prohibitive-impedance substitution this entry is actually about is
unaffected and stands as written.
### S-15's SECOND REASON, found on the bike network 2026-08-19

S-15 records that Cube's skim exclusions are per DIRECTION and a TransCAD
link disable is not, so the auto skims carry their class exclusions as a
prohibitive impedance rather than by removing links. The bike network needed
the same substitution for an unrelated reason, and it is worth stating
because the obvious mapping exists and fails.

Cube's bike step 14 ends with

```
comp _func = capclass - (10.0 * int(capclass * 0.1))
if (_func = 1,6,8,9) delete
```

which removes the link outright, and `Network.Create` has a `Filter` property
that does exactly that. Building the bike network that way **orphans nodes**:
the external stations reach the network through ramps, and ramps are in the
excluded set, so their centroids end up on no link at all. `Network.Skims`
then refuses the entire run with

    Procedure did not run 'SPMAT'
    Some of the nodes were not found in the network.
    See Selection Set 'Nodes Not Found'.

where Cube reports no path for those pairs and writes a zero.

So the same 999999 sentinel is used: an excluded link stays in the network
and is priced out of every path. Both minimized fields carry it -- the bike
generalized distance and the plain distance the walk path minimizes -- and
the four exposure measures go to zero on those links, because a path that
cannot use a link cannot accumulate miles on it.

**The failure is loud, which is the only good thing about it.** A skim that
silently dropped the orphaned zones would have produced a 2,285-row matrix
against a 2,315-zone system, and S-18's OMX contract is positional.

### S-16 -- The 2020 and 2035 parcel files do not share a schema

**Status**: REPRODUCED | **Priority**: 1 | **Module**: Initialization.rsc

Step 3 reads the parcel file by POSITION and writes its synthetic
park-and-ride parcels by position:

    pno = max(pno, dbi.1.nfield[1])          ; field 1 is the parcel id
    print file=.\?_raw_parcel_pnr.txt, form=(12SL),
       list=pno(12L),',', di.2.x,',', di.2.y,',', (20*di.2.pnrcap), ',',
            di.2.zone,',', ' 1, 0 ,0 ,0, ... '

Counted 2026-08-16: five explicit values plus a **97-value literal** is 102
columns, which is exactly the 2035 and 2050 parcel schema, and every
non-zero constant lands on a field that makes sense for a parking lot --
`lutype_p` 1, the six `dist_*` fields 0.01 miles, all 24 `Circ_*` circuity
fields 1.

**The delivered 2020 parcel file has 104 columns**: a leading `ID` and a
trailing `Geocoding Precision`. Field 1 is therefore not the parcel id, and
the 97-value literal would start one column early and end two short.

**`ID` IS NOT A ROW NUMBER, and this entry said it was until 2026-08-25.**
Measured over all 910,298 rows: `ID` holds the constant **1** and takes no
other value. `Geocoding Precision` is constant 0 on the same rows. So 2020's
two extra columns are both CONSTANTS, which is a smaller difference than a
row number would be -- and it changes nothing about the substitution below,
because the damage is positional either way. The correction is recorded rather
than quietly edited: the entry's conclusion was right and one of its stated
facts was not, which is the class `audit_register.py` cannot catch because
both columns exist.

This is a live risk rather than a theoretical one, because **2020 is the
reference scenario** (ROADMAP Phase 7). Running the source as coded against
the 2020 file would number the synthetic lot parcels above the row count
(910,298-ish) instead of above the real maximum parcel id (230,400,300), and
DaySim would receive lot parcels whose ids collide with real parcels.

**And DaySim reads the same file positionally too**, which makes this worse
than a Cube-side problem (established 2026-08-17 from DaySim's source).
`RawConverter.ConvertParcelFile` takes `row[0]` as the parcel id, `row[1]` and
`row[2]` as the coordinates and `row[4]` as the zone, and
`WriteParcelHeader` renames the columns of the converted file BY POSITION,
inspecting names only to detect the circuity block. A leading `ID` column
therefore shifts every one of those, in DaySim as well as in Cube. So the
2020 file cannot simply be passed through.

**Substitution, in two parts**:

- **The appended lot rows are built BY FIELD NAME.** `parcelid`, `xcoord_p`,
  `ycoord_p`, `sqft_p`, `taz_p` and `lutype_p` are set by name; anything
  matching `dist_*` gets 0.01 and anything matching `Circ_*` gets 1 (six and
  24 fields respectively on both delivered schemas, verified); everything else
  is 0. Every position gets a value, because DaySim's reader drops empty
  fields and shifts the rest left.
- **BOTH extra columns are DROPPED from the output.** On 2035 and 2050 there
  are none and the parcel block is copied byte for byte; on 2020 the file is
  re-emitted without the leading `ID` and without the trailing
  `Geocoding Precision`, so the output is positionally the 102-column schema
  both Cube and DaySim expect.

  **The trailing column was added to the drop list on 2026-08-19, on the first
  2020 run.** The original entry named it and dropped only the leading one, on
  the reasoning that a trailing column shifts nothing before it. That is true
  of the READERS and false of the WRITER: this step appends synthetic
  park-and-ride parcels built by field name, so a 103-column output would have
  carried 103-column lot rows into a file DaySim renames by position. It also
  broke the export outright -- `Geocoding Precision` has a SPACE in its name,
  and a field name with a space in an `Export` FieldNames list fails with
  "ExportView returned an error" followed by "SetView returned an error".

  **The real fix is the assertion, not the second name.** `Init Park And Ride
  Data` now throws unless the output resolves to exactly 102 columns, naming
  both counts. A positional file whose column count nothing checks is the
  whole shape of this defect, and the next delivery with a new column will now
  stop rather than shift.

On 2035 and 2050 this produces the source's values exactly, column for
column. On 2020 it produces the only arrangement either reader can consume.
It is a substitution and not a defect reproduction because there is no
delivered 2020 output to check it against.

### S-17 -- Both delivered step-3 outputs are earlier vintages, and one is staged as an input

**Status**: REPRODUCED | **Priority**: 2 | **Module**: Initialization.rsc, DaySim seam

**The header question this entry opened is CLOSED, and it turned out to be a
source defect rather than a conversion choice. See D-08.** What remains here
is the staging observation: `p_r_Nodes.dat` is an OUTPUT of step 3, staged as
an input in all three scenarios from the 2035 delivery, and it is an earlier
vintage of one.

The 2035 delivery ships two files that step 3 produces. Neither matches what
the delivered script would now write, and both were checked 2026-08-16:

| file | delivered | what step 3 writes now |
|---|---|---|
| `daysim\raw_parcel_pnr.dat` | 78 columns, 49,283 rows, column 6 is a 14-digit census block id | 102 columns, 830,281 + 76 rows, column 6 is `lutype_p` |
| `daysim\p_r_Nodes.dat` | 46 lots, a header row, keyed by NETWORK NODE id | 76 lots, no header, keyed by RECORD NUMBER |

The parcel one is unambiguous: `config.sacsim.trips.properties` names
`.\2035_raw_parcel_pnr.txt`, not that `.dat`, so the file is not even read
by the delivered configuration. It is a leftover from an older model
generation whose parcel schema ended at `dist_park`.

**The node one is staged as an INPUT, in all three scenarios, from the 2035
delivery** (`tables1_stage_inputs.py`). That is the "a file in the inputs
folder is not necessarily an input" trap: it is an OUTPUT of step 3. It is
kept for now because DaySim cannot run without it until Initialization has
run once, but the converted model must overwrite it, and a run that reads
the staged copy is reading 46 lots where the PNR table codes 76.

The bootstrap copy is labelled as one in `tables1_stage_inputs.py` and is
overwritten by `Init Park And Ride Data`. Delete that staging line once the
converted model has produced the file in a run.

### S-18 -- DaySim ignores the OMX zone lookup, so the export must be positionally exact

**Status**: REPRODUCED | **Priority**: 1 | **Module**: HighwaySkimming.rsc

An OMX file carries a `lookup` group naming the zone id of every row, and
DaySim's OMX reader will use it -- but only under a condition TransCAD's
writer cannot satisfy:

    H5GroupId luGroup = H5G.open(dataFile, "lookup");
    if (H5G.getNumObjects(luGroup) == 1L) { ... read the lookup map ... }
    ...
    int mappingKey = (lookupMap == null) ? (row + 1) : lookupMap[row];

**TransCAD writes TWO datasets into `lookup`**, one per dimension
(`RowZoneIndex` and `ColumnZoneIndex` -- verified live 2026-08-17 by
exporting a probe matrix and reading the HDF5 structure). So
`getNumObjects` is 2, the lookup map is never read, and DaySim falls back to
treating **row N as zone N**.

**Consequences, and they are the whole of the seam's zone risk:**

- The exported matrix must hold the FULL zone set in ASCENDING order, so that
  row N really is zone N. All 2,315 centroids qualify; a subset would not.
  DaySim then discards the rows whose key is not in its own zone index, which
  is what it does with the two retired zones (10 and 14) anyway.
- Exporting only the 2,313 DaySim zones would be silently WRONG: row 10 would
  hold zone 11, and every later row would be off by one and then two.
- A future TransCAD that writes one lookup dataset, or a DaySim that relaxes
  the count test, would make the export order-independent. Until then the
  order IS the contract.

**Also required, from the same reader**: the datasets must be DOUBLE. DaySim
reads each one into a `double[,]` buffer while passing the FILE's own
datatype as the memory type, and its own comment says "OMX is a square matrix
of doubles". A float32 dataset would be misread rather than converted, so the
skim matrices are created `DataType: "Double"`.

### CHECKED 2026-08-17, and every claim above holds

`validation\omx_seam_probe.rsc` writes two OMX files whose every cell states
its own zone pair (`row_zone * 1000 + column_zone`), and
`validation\audit_omx_seam.py` reads them back through DaySim's own rules.
Report: `validation\omx_seam_2026-08-17.txt`.

| what was checked | result |
|---|---|
| `lookup` dataset count | **2** (`ColumnZoneIndex`, `RowZoneIndex`), so DaySim's `== 1` test fails and the map is ignored |
| do those datasets hold the right ids? | yes -- the information is present, DaySim just will not read it |
| dataset type with `DataType: "Double"` + `{"Type", "Double"}` | **float64**, which is what the reader assumes |
| dataset names | one per CORE name (`datih07_2`, `dadih07_2`), so the roster's addresses resolve |
| `OMX_VERSION` | 0.2, with a `SHAPE` attribute |
| contiguous ids 1,2,3,4 read positionally | every row correct |
| gapped ids 1,2,3,5 read positionally | rows 1-3 correct, **row 4 holds zone 5 where DaySim reads zone 4** |

The gapped case is the finding: the values are all present and plausible, they
are simply in the wrong rows from the gap onward. That is what a subset export
would produce, and it is why the converted export writes the full contiguous
zone set ascending.

### THE TRANSIT SKIMS TAKE THE OTHER CODE PATH, 2026-08-19

Measured on the first `Transit Skimming` run. The auto skims and the transit
skims write DIFFERENT lookup groups, and it is the transit ones that exercise
the branch this entry is about:

| export | `lookup` datasets | what DaySim does |
|---|---|---|
| `skim.auto.h07.1.omx` | 2 -- `RowZoneIndex`, `ColumnZoneIndex` | IGNORES them, falls back to `zone = row + 1` |
| `skim.tran.am4.onlyloc.omx` | 1 -- `RCIndex` | READS the map |

The cause is how each matrix was created. The auto skims are built through
`Matrix.CreateFromArrays` with a separate `RowIndexName` and `ColIndexName`,
so TransCAD writes one lookup per dimension. A pathfinder skim built with
`SkimByNodes` carries ONE index used for both, so it writes one.

**Both give the same answer here, and that is checked rather than assumed.**
`RCIndex` reads 1, 2, 3 ... 2313, 2314, 2315 -- ascending, complete, 2,315
entries -- so the map it supplies is exactly the `row + 1` the fallback would
have used. The datasets are `float64` and each is named for its core, so the
roster's addresses (`skim.tran.am4.onlyloc.omx/data/ivttam4lo`) resolve
unchanged.

What this changes is the RISK PROFILE, in opposite directions for the two
families. The transit exports are now the safer half: a gap or a reordering in
their zone set would be carried by the lookup and handled, where the same
fault in an auto export would be read positionally and be silently wrong. The
auto skims still depend on S-18's row-order contract; the transit skims no
longer do.

Do not "fix" this by making the two consistent. Neither behaviour is a defect,
and forcing the transit skims through `CreateFromArrays` to match the auto
ones would give up the lookup for nothing.

### CONFIRMED ON A PRODUCTION SKIM, 2026-08-18

The 2026-08-17 check proved the MECHANISM on purpose-built probe matrices of
four zones. This is the same audit pointed at a real export from the first
`Highway Skimming` run: `skim.auto.h07.2.omx`, one of the 27.
Report: `validation\omx_seam_2026-08-18.txt`.

| what was checked | result |
|---|---|
| shape | `[2315, 2315]`, the full zone set |
| `lookup` dataset count | 2, as predicted, so the map is ignored and row N is zone N |
| `RowZoneIndex` / `ColumnZoneIndex` | both **1..2315 ascending and complete**, which is what makes the fallback safe |
| data datasets | 12, one per core, correctly named (`datih07_2`, `tolldah07_2`, ...) |
| dataset type | **float64** on all twelve |
| `OMX_VERSION` | 0.2 with a `SHAPE` attribute |
| pair (31, 2315) read DaySim's way vs the file's own lookup | **38.2228 both ways -- they AGREE** |

So the export the model actually produces satisfies the contract, and not
merely a probe designed to. The remaining exposure is unchanged and is stated
above: this holds only while the export writes every zone ascending.

**A related mechanism, measured at the same time and reassuring:** copying a
core between two matrices with DISJOINT zone ids does NOT silently align by
position -- it raises `Matrices not compatible`. So
`HighwaySkimming`'s core copy (`out.(core) := src.(core)`) either matches the
skimmer's zone set or fails loudly. It cannot scramble quietly.

**Still to do on a real skim**: the same audit takes `--omx <file> --pair <o>
<d>`, and reports what DaySim would read for that pair against what the file's
own lookup says. Run it once the model has produced a skim. A wrong order
still looks plausible in a total, so compare a SPECIFIC pair.

### S-18's THIRD FINDING: OMX has no null, and TransCAD writes one as -DBL_MAX

**Found 2026-08-19, on the first export of all three skim families.**

The first two findings under S-18 are about the zone LOOKUP -- that DaySim
ignores it when the group holds more than one dataset, so the row order is
the contract. This one is about the VALUES, and it is worse, because it
reaches DaySim as a plausible number rather than as a misalignment.

TransCAD represents a missing matrix cell as a null. The OMX format has no
null. TransCAD's OMX writer emits one as the raw double
**-1.7976931348623157e+308**, which is `-DBL_MAX`. DaySim reads each dataset
into a `double[,]` with no missing-value handling, so it takes that as a
travel time, a distance, a toll or a fare.

Measured over a 600 x 600 zone block of the first exports:

| export | cores affected | cells | what they are |
|---|---|---|---|
| `skim.auto.h07.1.omx` | 6 of 12 | 600 each | the DIAGONAL of the three cost and three toll cores. The intrazonal fill runs on time and distance and does not reach them |
| `skim.tran.am4.onlyloc.omx` | 8 of 11 | 164,276 | every pair the pathfinder could not serve |
| `skim.tran.am4.mustrail.omx` | 2 of 11 | 309,149 / 50,850 | `railt` on masked pairs, and `rabrds` on the S-13 unknowns |
| `skim.bike.omx` | 3 of 7 | 2,315 each | the whole diagonal of any core that is entirely zero |

Nothing errors, and none of it is visible in the `.mtx`, where a null
displays as blank and reads as missing exactly as intended. It appears only
after the format conversion, in a file nobody opens by hand.

**Zero is the fix, and it is Cube's own answer rather than a convenient
one.** `NOACCESS=0` on every PATHLOAD writes 0 for an unreachable pair;
Cube's matrices are zero-initialised, so a `lowest()` that finds nothing
leaves 0; and the transit convention downstream is that a zero in-vehicle
time zeroes the whole vector. The conversion is restoring the source's own
no-value, not choosing one.

**Reproduced as** `Model Zero Nulls` in `Utilities.rsc`, called by all three
export macros immediately before `CopyMatrix`. The test is `>= 0` rather
than a null test, because a null fails every comparison and so does
-DBL_MAX, so one expression covers both without ever comparing a matrix
currency to null.

**What it costs**: S-13's deliberate nulls on `rabrds` and `cobrds`, which
say "not known" rather than allocating a number. They flatten to 0 in the
`.mtx` as well as the OMX, because the alternative is a second 450 MB copy
of every transit skim. The distinction is recoverable from the data -- an
unknown cell is exactly one where `0 < railt < ivtt` -- and DaySim does not
read either core. Recorded in S-13.

**How it was found**, because the route matters more than the finding: not
by review, and not by any check that was looking for it. The bike skim's
diagonal came back as `-inf` in a routine numpy read of the exported OMX,
which was only being done to confirm the core names. Reading the same block
of the auto and transit exports then showed the same value in both. **Every
one of those files had already been reported as correct**, and the earlier
OMX audit passed, because it checked structure -- group names, dataset
names, dtype, row order -- and never looked at a value.

### S-19 -- Cube's per-record matrix read is reproduced as an ADD, on inference

**Status**: REPRODUCED, unmeasured | **Priority**: 1 | **Module**: DaySimOutputs.rsc

Step 28 reads `autotrips.<per>.dbf` as a matrix:

    mati[1]=autotrips.@per@.dbf, fields=otaz,dtaz,autoclass,@per@, pattern=ijm:v

`pattern=ijm:v` means I is the origin, J the destination, M the starting
matrix number and V the single value on the record. That file holds **one row
per trip**, so thousands of records land on the same (origin, destination,
class) cell.

**Bentley documents the field-to-letter alignment in full and says nothing
about what happens when a cell is written twice.** The MATI and PATTERN
sections were read end to end, and so was "More on MATI PATTERN"; the
duplicate case is simply not addressed, in either direction.

It has to ADD, on three pieces of evidence from the deck itself:

- The file carries a per-trip `id` column, and the matrix read's own `FIELDS`
  list deliberately leaves it out. A file meant to hold one row per cell
  would not carry a trip id at all.
- The `vehtripslog.txt` block immediately below sums the resulting rows and
  reports them as regional vehicle trips. Under a REPLACE those totals would
  be the count of occupied cells, not a trip total.
- A REPLACE would reduce the region's auto demand to one trip per
  origin-destination-class cell, which is a defect no model generation would
  survive unnoticed.

**Substitution**: `UpdateFromTable({Method: "Add"})`, which is TransCAD's own
per-record matrix update with the adding method rather than the replacing one.

**What would settle it**: one Cube run of step 28 on any period, comparing
the matrix total against the sum of the period column in the input `.dbf`.
Equal means ADD. That is a five-minute check for anyone with Cube and the
deck, and it is recorded here because this conversion has neither.

**Recorded as a substitution rather than a defect** because nothing about the
source looks wrong; what is missing is documentation, and the reading is an
inference rather than a measurement.

---

### S-20 -- The gravity model's stopping rule does not convert

**Status**: REPRODUCED | **Priority**: 3 | **Module**: ExternalModel.rsc,
AuxiliaryDemand.rsc

Cube step 18, line 1514:

    MAXITERS=25 MAXRMSE=10

Two criteria, and only one of them converts. Bentley's own introduction to
the DISTRIBUTION program defines the second precisely: the program "computes
the root mean square error of the differences in Estimated vs. Desired
attractions (sqrt (Sum(diff^2) / (n-1))". If that RMSE falls below `MAXRMSE`
the run stops. `MAXRMSE=10` is Cube's DEFAULT, so this deck raises the
iteration cap from the default 3 to 25 and leaves the error criterion alone.

`Distribution.Gravity` takes `Iterations` and `Convergence`. The iteration
cap carries across exactly. `Convergence` is not an RMSE in trips against
the desired attractions, and the class exposes no option that is.

**Substitution**: `Iterations: 25`, matching Cube, and `Convergence: 0.001`,
tight enough that the iteration cap is what normally stops the run.

**What it costs, and the direction it errs in.** Cube stops as soon as its
RMSE drops below 10 trips; the converted run keeps balancing to 25
iterations or to its own tighter criterion. So the converted matrix is at
least as well balanced as Cube's and usually better. The two will differ in
the last fraction of a percent on the attraction marginal, and there is no
arrangement of the available options that reproduces Cube's exact stopping
point.

An RMSE of 10 trips over roughly 2,300 attraction zones is already tight
against a total of about a million workers, which is why this is priority 3
rather than 2.

**If it needs closing**: compute the RMSE against `A1` after each run and
report it, so the two models can be compared on Cube's own measure even
though neither stops on it.

---

### S-21 IS A HARD BLOCKER ON DaySim, NOT ONLY ON EXTERNAL DEMAND -- 2026-08-19

**Measured, on the first attempt to run DaySim on 2020.** This entry read as
a demand-side gap: three tables missing, external trips and thru trips and
tolls unavailable, the reference year unable to run *complete*. The toll half
behaves exactly that way -- nine log lines, unpriced, carry on.

The ixxi half does not. It stops the reference scenario before any choice
model runs:

```
Unhandled Exception: System.IO.FileNotFoundException: Could not find file
'...\daysim_run\worker_ixxifractions.dat'.
   at DaySim.RawConverter.ImportIxxi() ... RawConverter.cs:line 183
   at DaySim.RawConverter.Run() ... line 69
   at DaySim.Engine.BeginRunRawConversion() ... line 690
```

The chain is one-way and every link is required:

    ?_ixxi.dbf  ->  EM Worker PA  ->  EM Worker Distribution
                ->  EM IXXI Fractions  ->  worker_ixxifractions.dat
                ->  DaySim RawConverter.ImportIxxi

`EM Check Inputs` throws without `?_ixxi.dbf`, and `ImportIxxi` is called
unconditionally from `RawConverter.Run` -- there is no config key that skips
it. So **2020 cannot run DaySim at all**, which is a different statement from
"2020 cannot run complete".

**Searched and confirmed absent**: no `2020_ixxi.dbf` and no 2020
`worker_ixxifractions.dat` anywhere in the delivery. Both exist for 2035 and
2050.

**This changes what the decision costs, not what the options are.** Borrowing
2035's gateway table is still DECLINED on the record, and it is still demand
data. What has changed is that declining it now means the VALIDATION
REFERENCE cannot be run, where before it meant the reference could not be run
complete. That is worth putting back to SACOG as a specific, bounded request
-- one file -- rather than leaving as a standing limitation.

**AN ORACLE THAT WAS CLAIMED HERE AND DOES NOT EXIST. Corrected 2026-08-24.**

This entry said: "The delivery ships `worker_ixxifractions.dat` for BOTH 2035
and 2050, as SACOG's own step 19 output. So `EM IXXI Fractions` can be
validated against the source model's answer directly, on two scenarios, without
running Cube."

**There is ONE file, not two, and it is 2020's.** The copy in the 2035 zip and
the copy in the 2050 zip are byte-identical -- one MD5, `d1c23da5...` -- and
identical to the copy S-27 staged for 2020. `new_worker_ixxifractions.dat`
carries the same values on the 2,274 zones it shares with it. S-27 is what
settles whose it is: the fractions match the `ix` value stamped on every
household in SACOG's own 2020 production run, on 2,105 of 2,105 zones.

So `EM IXXI Fractions` has **no external check on any scenario**, and the check
this entry promised cannot be taken. A converted step believed to be validated
and not validated is worse than one known to be unchecked, which is why the
correction is recorded rather than the sentence quietly deleted.

**What a comparison against it does show**, our `mtp_2035` computation against
that 2020 file, 2,285 zones each:

| | SACOG's file (2020) | ours (2035) |
|---|---|---|
| median | 0.0140 | 0.0170 |
| mean | 0.0395 | 0.0426 |
| maximum | **0.900**, the cap | **0.820** |
| zones at the 0.9 cap | 13 | **0** |
| zones at zero | 236 | 149 |
| sum over all zones | 90.31 | 97.36 (+7.8%) |

Different years, so a level difference is expected and this is **not evidence
of a defect**. It is also not evidence of correctness. The one feature worth
re-reading if a genuine reference ever appears is the cap: thirteen of SACOG's
zones reach `Args.IXXIFractionCap` and none of ours does, which is a difference
in the tail rather than in the level.

**The first five zones by absolute difference are all cap zones** (707, 1808,
1806, 1811, 1713 -- 0.900 against 0.004 to 0.015), which reads as a catastrophic
disagreement until the distribution above is read beside it. Sorting by
absolute difference finds the clamp, not the error.

### S-21 -- The 2020 scenario is missing three hand-maintained input tables, so the reference year cannot run complete

**Status**: RESOLVED 2026-09-15 -- SACOG delivered all three real 2020
tables. | **Priority**: 1 | **Module**: ExternalModel.rsc,
AuxiliaryDemand.rsc, Initialization.rsc, HighwayAssignment.rsc, DaySim.rsc

Every one of the six blocks in `ExternalModel.rsc` reads `?_ixxi.dbf`
directly or reads something built from it. The delivery ships
`2035_ixxi.dbf` and `2050_ixxi.dbf` and **no 2020 equivalent**, anywhere:
not in either scenario zip, not in `from_client`. `tables1_stage_inputs.py`
stages it for 2035 and 2050 only, and records the gap.

**2020 is the validation reference scenario** (ROADMAP Phase 7), so this is
not a horizon-year inconvenience. Without that file the 2020 run has no
external trip table, no `worker_ixxifractions.dat`, and therefore no input
to two DaySim configuration keys that both delivered `.properties` files
name.

The file is small and entirely hand-maintained: 30 rows, 16 columns, coded
gateway by gateway (terminal time, home-based-work IX and XI, six non-work
production and attraction totals, four commercial vehicle totals, and a
population field). Nothing in the model derives it, so it cannot be
regenerated from anything delivered.

**Reproduced as**: `EM Check Inputs` throws, naming the file and this entry,
rather than letting the step produce a plausible all-zero external demand.
An all-zero external table would pass every internal consistency check and
would quietly remove every trip crossing the region boundary.

**What would close it**: the 2020 gateway table. It is the one item where
the standing "no further data will be requested from SACOG" decision has a
clear cost on the reference scenario, and it is worth naming in the delivery
for that reason.

#### DECIDED 2026-08-24: BORROW. The argument against it is kept below, because it is still true

**The owner's decision: 2020 uses 2035's `ixxi.dbf` and `thru.dbf`.**
`tables1_stage_inputs.py` stages both into `base_2020` and says why at the
call site. Staged copies are byte-identical to the 2035 source.

**The argument that was made against it, unchanged:** 2035's table could be
borrowed the way 2020's station links are (S-01), but the gateway table is not
infrastructure, it is DEMAND. 2035 external volumes applied to a 2020 network
are wrong in a way no filter can correct, and the error lands squarely on the
scenario the validation rests on. That reasoning is why this needed a decision
rather than a default.

**What changed is what the alternative costs.** Chapter 11 of the model
documentation publishes SACSIM's OWN 2020 outputs -- regional daily VMT of
60,509 thousand (Table 11-17), the link validation statistics (Table 11-19),
and weekday boardings by service type (Table 11-24). Those are the only
published figures a converted model can be checked against, all three need the
2020 assignment, and the assignment needs this table. Declining the borrow
kept the conversion at zero external comparisons. Taking it buys three, at a
bias that can be measured and stated.

**THE BIAS, MEASURED rather than asserted.** The delivery contains two years,
so the growth rate is observable. Totals across all thirty gateways:

| | 2035 | 2050 | 15-year ratio |
|---|---|---|---|
| person IX/XI trips | 542,251 | 566,920 | **1.046** |
| through auto, `AUXX` | 44,391 | 53,185 | **1.198** |
| through 3+ axle, `C3XX` | 17,328 | 21,927 | **1.265** |
| commercial IX/XI, `C2`+`C3` | 65,524 | 69,170 | 1.056 |

2020 is the same fifteen-year span before 2035. Extrapolated back at the same
rates, **2035's table overstates a 2020 one by about 4.6% on person IX/XI
trips, 20% on through auto and 26% on through trucks.**

**Where that bias lands: on VMT, and roughly 1 to 2 per cent of it.** These are
long trips. An order-of-magnitude estimate, and it is an estimate and not a
measurement: 44,391 through auto trips at roughly 75 in-region miles is about
3.3 million VMT, of which 16% is 0.5 million; 542,000 IX/XI person trips at
roughly 20 in-region miles is about 10.8 million VMT, of which 4.4% is 0.5
million. Against a regional 60.5 million that is about 1.7%, in a comparison
where SACSIM itself sits 2.7% below HPMS. **Tolerable, and it must be stated
beside any 2020 VMT number this conversion produces.**

**The bias is also directly visible.** Table 11-21 validates the gateways
themselves at 100% within the Caltrans deviation, so comparing our gateway
volumes against counts measures the borrow rather than the port. Read that
table first when the 2020 assignment runs.

**Scaling the tables back to 2020 was considered and NOT done.** It would
replace a borrowed number with an invented one, and a borrowed number is at
least traceable to a delivered file. If the owner later wants it, the growth
rates above are the arithmetic and it is a one-line change in
`tables1_stage_inputs.py`.

#### The borrow silently threatened S-27, and that is now handled

**This is the part that would have gone unnoticed.** `worker_ixxifractions.dat`
is an input DaySim will not start without, and there were two ways for 2020 to
get one: computed by `ExternalModel.rsc` step 19, or staged from the input tree.
The staged copy is 2020's OWN recovered step-19 output, verified against
SACOG's production run on 2,105 of 2,105 zones (S-27). **The computed file used
to win.**

Giving 2020 a borrowed `ixxi.dbf` lets step 19 compute a fractions file for it
-- derived from 2035's gateway volumes -- which would have overwritten proven
2020 data with an approximation. The log would have read "COMPUTED", which is
the correct and unremarkable message on 2035 and 2050.

**The precedence is reversed: the staged file now wins**, and the log says
whether it replaced a computed one. The rule that holds in both directions is
that a staged file is only ever present when it has been PROVED to be that
scenario's own -- `daysim2_recover_ixxi.py` refuses to stage anything that
fails the check -- so it is always the better of the two. Nothing is staged for
2035 or 2050, so nothing changes there.

#### The through-trip table is the same gap

`?_thru.dbf` is absent for 2020 on exactly the same terms: 60 rows of
gateway-to-gateway demand, hand-maintained, shipped for 2035 and 2050 only,
and derivable from nothing. `AD Thru Trips` reads it. **It is borrowed on the
same decision, and it carries the LARGEST bias of the three tables**: through
auto grows 19.8% and through trucks 26.5% over the fifteen years measured, so
2035's through table is roughly a fifth too big for 2020. It is also the
easiest to see, because through trips are pure long-distance VMT.

#### And so is the toll table (found 2026-08-18, R5.1)

`tolls.csv` is absent for 2020 as well, and this one is easy to mistake for
a modelling fact rather than a gap. The obvious reading -- that 2020 predates
the priced facilities and therefore needs no toll table -- is WRONG, and the
delivered network says so:

| scenario | links | links with a nonzero `AB TOLLID` | distinct toll segments |
|---|---|---|---|
| `base_2020` | 22,137 | 598 | 79 |
| `mtp_2035`  | 22,147 | 598 | 79 |
| `mtp_2050`  | 22,147 | 598 | 79 |

All three networks code the SAME 79 toll segments on the SAME 598 links
(measured directly off the imported link tables). The 2020 network is fully
tolled infrastructure with no toll RATES to go with it, which is the S-21
shape exactly. `Init Apply Tolls` reads `Args.TollTable`, and
`HA Optimize Tolls` reads it again per toll-loop pass.

**This one differs from the other two in a way that matters, and it may be
closable without new data.** The gateway and through tables are demand. A
toll table is a PRICE on infrastructure that is present and identical across
all three years, so borrowing 2035's rates is the same class of act as
borrowing 2020's station links (S-01), not the same class as borrowing its
external volumes. It is still a change that moves numbers, so it is not
taken silently: the toll optimizer starts from the delivered rates and moves
them, so a wrong starting toll propagates into assigned volumes on 598 links.

**DECIDED 2026-08-24: BORROW, on the same call as the other two.**
`tables1_stage_inputs.py` stages 2035's `tolls.csv` into `base_2020` and
`tables2_lookup_tables.py` converts it: **711 rows and 23 columns, matching
2035 exactly.** The 2020 assignment is priced.

**This is the weakest of the three borrows and the only one with no growth
bias.** It prices infrastructure that is PRESENT and IDENTICAL across all three
delivered networks -- the same 79 segments on the same 598 links -- which makes
it the S-01 class of substitution rather than the demand class. What it cannot
be is free: the toll optimizer starts from the delivered rates and moves them
over five passes, so a wrong starting toll propagates into assigned volumes on
598 links, and 2035 rates on a 2020 network are wrong to the extent that rates
were raised over fifteen years. **Unlike the gateway tables, there is no second
year to measure that against** -- `tolls.csv` differs between 2035 and 2050, so
a growth rate could be computed, but a 2020-to-2035 rate change is a policy
decision rather than a trend and extrapolating one backwards would be
invention. Stated, not quantified.

#### RESOLVED 2026-09-15: SACOG delivered all three real 2020 tables

`from_client\SACSIM23.00.01.beta.02_2020.zip`, received 2026-09-08, ships
`run_folder\2020_ixxi.dbf`, `2020_thru.dbf` and `tolls.csv`. Confirmed by
byte comparison that all three differ from the 2035 files staged in their
place -- this is real 2020 data, not a re-send of what the borrow already
used.

`tables1_stage_inputs.py`'s `PER_SCEN["2020"]["tables"]` now points at the
new `WORK20` tree instead of `WORK35`. The borrow, its measured bias (4.6%
on person IX/XI trips, 19.8% on through auto, 26.5% on through trucks,
landing at roughly 1 to 2% of regional VMT) and the toll table's separate
reasoning above are kept as the record of what was substituted and why,
since the delivery still needs to state that the earlier `base_2020` runs
(63,146k VMT, scored against SACSIM's own 60,509k) carried that bias.

**Also closes the threat to S-27.** With a real `ixxi.dbf` staged,
`ExternalModel.rsc` step 19 computes `worker_ixxifractions.dat` for 2020 the
normal way, the same as 2035 and 2050. The bootstrap copy `daysim2_recover_
ixxi.py` staged has been deleted from `scenarios\base_2020\input\daysim\`,
matching the plan S-27 recorded for exactly this event ("if SACOG ever sends
`2020_ixxi.dbf`, delete the staged file").

**Not yet done: a full re-run of `base_2020`.** The 63,146k VMT figure in
the handoff and everywhere else in the validation record is the OLD,
borrowed-table run. Every number downstream of the external, airport and
auxiliary-demand models needs re-scoring once the model runs again on the
real tables.

### S-22 -- The airport Fratar's stopping rule does not convert

**Status**: REPRODUCED | **Priority**: 2 | **Module**: AirportModel.rsc

Cube step 36 (lines 2774-2785) is a `PGM=FRATAR` that codes NEITHER
`MAXITERS` NOR `MAXRMSE`, so Cube's own defaults apply:

    MAXITERS = 9        (documented default; maximum 99)
    MAXRMSE  = 10       (documented default; minimum 0)

`MAXRMSE` is an ABSOLUTE criterion in TRIPS. Bentley: "After each iteration,
the program computes an RMS error value based upon the integer differences
between the computed and target row or column totals. After odd iterations,
column total differences are checked, and after even iterations, row
differences are checked. If the RMSE value is less than the MAXRMSE parameter
value, the solution is achieved."

`Distribution.IPF` offers `Iterations` and `Convergence`, and `Convergence` is
a RELATIVE tolerance. There is no absolute trips-RMSE criterion on the class.
This is the same gap **S-20** records against `Distribution.Gravity`, and the
two should be closed together if either is.

**What converts**: the iteration cap, as `Args.AirportIPFIterations = 9`.

**What does not**: the stopping rule. `Args.AirportIPFConvergence` stands in
for it and is not the same test.

**How much it matters here, and it is less than S-20's.** Nine iterations is a
LOW cap -- Cube's own default, not a tuned value -- and the block's marginals
are pre-balanced by step 34's `phase=adjust`, so the process starts close.
Whichever criterion fires first, it is likely to be the iteration cap on both
platforms, which does convert. The exposure is a run where the IPF converges
slowly and the two platforms stop at different places.

**The check that would settle it**: run the converted IPF with
`Iterations: 9` and report the achieved trips-RMSE against the P and A
marginals. If it is comfortably under 10 the criterion never bound and the
substitution costs nothing on this data.

### S-23 -- The volume-delay function has no TransCAD equivalent, so it is a plugin we built

**Status**: REPRODUCED | **Priority**: 1 | **Module**: HighwayAssignment.rsc

**RESOLVED 2026-08-17. The plugin is written, built and verified in two
layers.** `converted_model/vdf/` holds the source, the build, both test
layers and a README; the numbers are at the bottom of this entry. The rest of
this entry is the argument for why a plugin was the right answer, kept because
the decision is the part worth re-reading.

**Where**: master script lines 3805-3812, Cube step 49's `PHASE=ADJUST`.

Three curves, selected by `LINKCLASS = li.spdcurv`, each a conical function
with its own v/c multiplier and its own CEILING, plus an additive
ramp-metering delay with a second conical form and a second ceiling:

    TC[1] = T0 * min( 9/10 - 6.0*(1-0.88*(V/C))
                      + sqrt(36.0*(1-0.88*(V/C))^2 + 121/100),
                      9.1 + 0.5*(V/C) )
            + lw.ramp * min( -0.029 + sqrt(324.0*(1-1.8*(v/c))^2 + 1.06)
                             - 18.0*(1-1.8*(v/c)),
                             12 + (v/c) )
    TC[2]   alpha 5.0, factor 0.86, ceiling 7.2 + 0.5*(V/C)
    TC[3]   alpha 4.0, factor 0.83, ceiling 5.3 + 0.5*(V/C)

The deck's own comment dates and attributes it: "Revised (suggested DKS
3/7/2019 for gradual arterial delay, non-negative delay, softer ceilings for
v/c>2)". So the ceilings and the 0.88 / 0.86 / 0.83 multipliers are the point
of the curve, not incidental to it.

**No shipped TransCAD function fits, and this is checked rather than assumed.**
TransCAD 10 ships eight `.vdf` plugins. Their parameter slots were read
directly out of the compiled binaries (the slot names are static strings in
the DLL), which needs no running product:

| plugin | slots |
|---|---|
| `bpr.vdf`, `gc_vdf.vdf` | Time, Capacity, Alpha, Beta, Preload |
| `emme2.vdf` | Time, Capacity, **Alpha**, Preload -- labelled "Conical Congestion Function" |
| `bpremme2.vdf` | Time, Capacity, Alpha, Beta, VDF Type, Preload |
| `akcelik.vdf`, `bpr2.vdf`, `IITPR.vdf`, `Sig_VDF.vdf` | intersection / signal forms |

`emme2.vdf` is the right FAMILY and takes a single alpha. It carries no
per-curve v/c multiplier, no ceiling, and no additive term. Nothing else is
close.

**Refitting to BPR is declined.** It would change every congested time on
every link in the model, and a validation difference could then no longer be
attributed to anything. The conversion's whole premise is that a difference
against the source has exactly one explanation.

**The fix, and it is a real piece of work rather than a decision.** TransCAD
ships the C SDK for authoring a delay function at
`<install>\GISDK\VDF\` (`VDFDLL.H`, `VDF_Include.c`, and a complete worked
`bpr.c`). A plugin is thirteen exported symbols, five of them free from the
include file. This is the documented, verified answer for exactly this case.

The slot contract `HighwayAssignment.rsc` is already written against, so the
plugin and the `Fields` list cannot drift:

    1  Time       free-flow time, minutes            AB_T0 / BA_T0
    2  Capacity   period capacity, vehicles          AB_<per>_ASGNCAP
    3  CurveID    1, 2 or 3, from SPDCURV            AB_SPDCURV
    4  RampMeter  1 if the link is metered, else 0   AB_<per>_RAMPMTR
    5  Preload    unused here, always 0              "None"

Slots 1 and 2 must be free-flow time and capacity in that order:
`VDF_GetFunctionBounds` force-sets both as required and the ordering is not
rearrangeable. `Fields` is positional against the plugin's own parameter
order.

**Slot 1 said `AB_FFTIME` until 2026-08-23 and the code matched it. That was
D-37**, and the register entry is the reason it survived a review: anyone
checking the binding against this contract would have confirmed it as correct.
The delay function reads Cube step 49's recomputed `t0`, which is never a
sentinel, and NOT step 1's `time_1`.

**HOW IT WAS VERIFIED, AND WHAT IS STILL NOT PROVEN**

Two layers, because each is blind to what the other tests.

**Layer 1 -- the DLL against the deck, no TransCAD.** The GISDK `VDF` class
cannot evaluate a compiled plugin (`Delay()` throws `Array not initialized`
inside it), so a C harness `LoadLibrary`s it and calls the exports directly.
The oracle it is checked against does NOT know the curve constants: it parses
the three `TC[n]=` lines out of the master script and evaluates Cube's own text
with four substitutions. A wrong digit in the C shows up as a disagreement,
which a harness carrying the same literals could never catch.

832 grid rows, four curve ids, both ramp states, two preload splits, flows
from zero to forty times capacity:

| check | worst difference |
|---|---|
| `VDFValue` against the deck | **0.000e+00**, exact |
| `VDFValues` against `VDFValue` | 3.052e-06, which is float storage |
| `VDF_Derivative` against a central difference | 1.810e-10 |
| `VDF_Integral` against refined Simpson | 1.003e-02, about 4e-7 relative |

Plus four curve properties (every curve exactly 1.0 at zero flow; the ramp
term +0.00042 rather than 0, which is the deck's rounding of `-0.029` showing
through; linear at slope 0.5 past the ceiling; monotone) and preload
equivalence on 272 totals present under both splits.

**The harness earned its keep on the first run.** `VDF_Integral` split the
quadrature at the main curve's ceiling kink and not at the ramp term's, which
is a separate kink at a different flow. That was worth 1e-4 relative on every
metered link and is exactly the kind of error no amount of reading finds.

**Layer 2 -- the plugin in a live TransCAD**, build 40755, with `bpr.vdf` and
`emme2.vdf` probed alongside as CONTROLS. Five slots, in the order
`Args.HwyVDFFields` is written against. The label comes back as a string built
at runtime from the curve constants, so it could only have come from the
compiled plugin loaded inside the TransCAD process. The `<null>` on the first
two defaults is `flt_miss` meaning "read it from the link", and both controls
show the same thing -- which is the single most useful thing a control tells
you.

That run also confirmed live what this entry had established from a string
scan of the compiled binaries: `emme2.vdf` reports four slots, `Time /
Capacity / Alpha / Preload`.

**WHAT IS STILL NOT PROVEN.** Neither layer shows that the ENGINE drives the
plugin the way we think. A slot that never arrives simply reads as its
default, so a run converges and reports a healthy gap while modelling
something else. The check that settles it needs a completed assignment, which
the model has not run:

    t/t0 from the run  =  AB_Time / AB_T0
    t/t0 expected      =  the deck's TC expression at (flow+preload)/capacity

computed independently from the flow table and the link fields. Agreement
across every link at once confirms the engine calls the plugin, that each slot
binds from the field it was mapped to, and that the curve reproduces its
source. `vdf/oracle.py` already carries the parser that check needs, and it is
the first thing to do after the first assignment. **`Preload` needs its own
evidence** whenever it is used: it is zero for a first assignment, so nothing
about a clean run says it works.

### S-24 -- Bucket rounding is replaced by per-cell rounding in the MSA average

**Status**: REPRODUCED | **Priority**: 3 | **Module**: HighwayAssignment.rsc

**Where**: master script lines 3552-3574, Cube step 47.

    mw[41] = (mi.3.01*ofac + mw[01]*nfac)*10000    ;Scale...
    m41 = rowfix(41)                                ;...bucket-round...
    m41 = rowfac(41,0.0001)                         ;...and rescale for output.

`ROWFIX(mw)` is Cube's bucket rounding: "Integerize mw (start at column
intrazonal + 1, with rounding factor = 0)". It integerizes a row while
carrying the fractional remainder forward from cell to cell, so the ROW TOTAL
is preserved exactly, and it begins one column past the intrazonal, leaving
the diagonal untouched. Scaled by 10,000 either side, the whole construct is a
4-decimal quantization that conserves each row's sum.

`Matrix` has no bucket-rounding method and no row-wise remainder carry. The
conversion rounds each cell independently, `Round(v, 4)`.

**Bounded, and small.** The per-cell error is at most 5e-5 trips. Row errors
are a sum of independent roundings and grow as the square root of the cell
count, so on a 2,315-cell row the row total moves by roughly 0.0024 trips in
expectation and at most about 0.06 in the worst case, against rows carrying
thousands. The intrazonal exclusion adds at most one further 5e-5.

**The fix, if it is ever wanted**: a per-row remainder carry in GISDK, over 15
cores by 9 periods by 2,315 rows. It is expressible and it is slow, and
nothing in the model is sensitive at 1e-4 trips.

### S-25 -- A link whose capacity computes to zero is carried as INFINITE capacity, because that is what Cube does with it

**Status**: REPRODUCED | **Priority**: 1 | **Module**: HighwayAssignment.rsc

**THIS ENTRY WAS WRONG UNTIL 2026-08-21 AND SO WAS THE CODE IT DESCRIBED.**
What it recorded -- that a zero capacity is floored to one vehicle, and that
this is harmless because the links concerned are unreachable -- was wrong on
both halves. The first run of `Highway Assignment` is what exposed it, and the
entry is rewritten below rather than amended, because nothing in the old
reasoning survives. The old text is preserved at the end for anyone reading a
commit that predates this.

#### What Cube does

Bentley, HIGHWAY program, "Phases":

> Note: The program treats a link capacity of 0 (zero) as infinite capacity.

So a link with `SPDCAP CAPACITY=0` never congests in Cube. Its v/c is zero at
every volume, the speed-flow curve returns exactly 1.0, and its time stays at
free flow for the whole assignment.

#### Which links those are, and why it matters

`SPDCAP CAPACITY=0` covers capacity classes 7, 62, 63 and 99, and any link
with no coded lanes in the period computes to zero as well. **Two of those
classes are live links**: 62 is the park-and-ride dummy link and **63 is the
centroid connector**.

The old entry claimed all of them carry a free-flow time of 9999 minutes and
so cannot be reached by a path. That is Cube step 1's dead-link guard, and it
names a DIFFERENT set:

```
if ((capclass=0,7,99,61) || speed=0)    ;walk, bike only, switched-off, transit only
    spdcurv=0
    time_1 = 9999
else
    time_1 = 60*distance/li.1.speed
endif
```

Classes 62 and 63 are not in it. They fall through the `else`, take a real
free-flow time from their own speed, and take `spdcurv=3` from the preceding
block's own `else`. They are ordinary links carrying an ordinary speed-flow
curve, and **every trip in the model uses two centroid connectors**.

Measured on `mtp_2035`, period h07, by `validation\probe_capacity_floor.rsc`:

| | AB | BA |
|---|---|---|
| links reaching the guard | 9,471 | 13,148 |
| of those, dead (`spdcurv` 0 and 9999 minutes) | 3,601 | 7,291 |
| **of those, LIVE** | **5,870** | **5,857** |
| live, capclass 63 -- centroid connectors | 5,744 | 5,736 |
| live, capclass 62 -- park-and-ride dummies | 125 | 121 |
| live, other (one class-26 ramp with no lanes) | 1 | 0 |

#### What flooring to 1 would have done

Curve 3's ceiling term is `T0 * (5.3 + 0.5*(v/c))`, which grows without bound.
At a capacity of 1, v/c is the volume:

| volume on the connector | time returned |
|---|---|
| 1,000 vehicles | **505 x free flow** |
| 50,000 vehicles | **25,005 x free flow** |

Every trip would have paid that twice. The assignment would still have
converged and still have reported a healthy relative gap -- the gap measures
consistency between paths and costs, and these costs are perfectly consistent,
merely wrong -- so there is no symptom anywhere in our own output. It would
have surfaced only as an unexplainable validation difference.

**It never produced a number.** The first assignment run died earlier, on an
unrelated array-bounds bug in `HA Assignment Classes`, and the capacity count
this entry's own acceptance test asked for was read off that aborted run.

#### Reproduced as

`HA Prepare Network` replaces a computed capacity of zero with
`Args.HwyInfiniteCapacity`, default 1e9, rather than with 1. The plugin
declares a capacity lower bound of 1 and TransCAD enforces a plugin's declared
bounds during network preprocessing, so a literal zero cannot be passed
through; a capacity large enough that v/c is negligible is the same thing
arithmetically.

**The substitution is bounded and measured.** On curve 3, the steepest of the
three at low v/c, a link carrying 50,000 vehicles at a capacity of 1e9 returns
1.0000066 times its free-flow time. That is seven parts per million, against a
volume no centroid connector approaches. Cube's exact answer is 1.0000000.

A fractional capacity -- greater than zero and less than one -- is still
floored to 1 and counted separately. It cannot arise on this data, since every
per-lane capacity is a whole number of at least 500 and every period factor is
at least 1, but the plugin's lower bound is real and preprocessing would
reject the network rather than round.

Both counts are logged every period and every direction:

```
HA Prepare Network h07 AB: 9471 links at zero capacity carried as INFINITE
(S-25), 0 fractional capacities floored to 1
```

#### What to watch, restated so it can actually fail

The old acceptance test asked whether the count was large or included links
with an ordinary free-flow time. It was both, and the entry still read as
passing, because the reasoning it was checked against was itself wrong. The
test that would have caught this is a different one:

**Count the LIVE links reaching the guard, not the total.** Live means
`spdcurv` in 1..3 and a free-flow time under 9999 -- what Cube step 1 actually
means by a usable link -- not "not in a list of capacity classes I believe are
unusable". `probe_capacity_floor.rsc` classifies it that way and prints the
breakdown by capacity class, which is what named classes 62 and 63.

If a future run shows live links at zero capacity in a class OTHER than 62 or
63, that is a capacity build fault rather than this substitution, and the
class breakdown is the evidence.

#### D-19 is adjacent and unaffected

D-19 records that Cube's own unusable-link guard (`speed = 0` or
`capclass = 99`) excludes those links from three assignment classes and not
from the fourth. That guard is about EXCLUSION from a path set; this entry is
about the capacity a link is assigned once it is in one. Neither changes the
other, and both are reproduced.

#### The superseded text, for anyone reading an older commit

> The delay function declares a capacity LOWER BOUND of 1 ... `HA Prepare
> Network` floors the computed capacity at 1 vehicle and LOGS the count per
> period and direction. **It cannot reach a path.** Cube step 1 gives every one
> of those links a free-flow time of 9999 minutes, so no route uses them at any
> capacity. The substitution is recorded because it is a number the conversion
> changes, not because it is expected to matter.

The error in it is the sentence beginning "Cube step 1 gives every one of those
links": it generalised the dead-link guard from the classes it names to a
different set of classes that happen to share a zero capacity, and the
conclusion that followed was load-bearing for the whole entry.

### S-26 -- The 2020 scenario runs on 2035's auto cost per mile, because no 2020 value was delivered

**Status**: RESOLVED 2026-09-15 -- SACOG delivered the 2020 master script;
its own value, 0.160, replaces the 0.1810 substitution. | **Priority**: 3 |
**Module**: sacsim23.scenarios

R0.1 established that the delivered 2035 and 2050 master scripts differ by
exactly one line:

    auto_cost_per_mile = 0.1810      ; 2035
    auto_cost_per_mile = 0.1856      ; 2050

There is no delivered 2020 master script -- the 2020 package is inputs,
network and a DaySim output set, with no run script of its own. So the one
constant that distinguishes a scenario has no 2020 value anywhere in the
delivery, and the reference scenario needs one.

**Substituted as**: 0.1810, the 2035 value, in
`Scenario "base_2020"`. It is a substitution and not a finding, because
nothing was measured -- the number was chosen because it is the only
delivered value that could plausibly apply.

**What it costs.** `auto_cost_per_mile` enters the auto operating cost that
the highway skim turns into the money term of the generalized cost, so it
reaches every VOT class of every one of the 27 skims, and from there DaySim's
mode and destination choice. It is not a reporting constant. The effect of
being wrong is a uniform proportional shift in the money term, which is the
shape a sweep would resolve cheaply if a reference number ever appears.

**Direction of the likely error.** 2020 is EARLIER than 2035, and this is a
cost in cents per mile. If the series is nominal, the true 2020 value is
below 0.1810 and the substitution overstates the cost of driving in the
reference year, which would understate auto use. If the series is real
(constant dollars), the three years might legitimately share a value. Which
of the two it is cannot be settled from the delivery: two points do not
separate an inflation trend from a real-terms constant, and 0.1810 to 0.1856
over fifteen years is far too flat to be nominal inflation, which weakly
favours the real-terms reading and therefore favours the substitution.

### DECIDED 2026-08-28: the substitution stands, and this is closed

**The owner's call: keep 0.1810 and stop carrying this as an open question.**
The expected difference is small, and the reasoning above supports that
rather than merely hoping it.

The two readings the delivery cannot separate are a nominal series, under
which the true 2020 value sits below 0.1810, and a real-terms series, under
which all three years legitimately share a value. **The delivered numbers
favour the second**: 0.1810 to 0.1856 is a 2.5 percent rise across fifteen
years, far too flat to be nominal inflation. If the series is real, the
substitution is not an approximation at all, it is correct.

Priority drops from 2 to 3. It is not dormant -- the constant genuinely
reaches every VOT class of all 27 skims and from there DaySim's mode and
destination choice -- but the expected error is small and one-directional, and
no further work is planned against it.

**What would still close it outright**: the 2020 run script, or a single
confirmed value. It remains the cheapest of the 2020 data questions, one
number against S-21's three hand-maintained tables, so if a data request to
SACOG is ever reopened for another reason this belongs in the same message.

**If the +4.4% VMT gap is ever narrowed further, sweep this first.** The
effect is a uniform proportional shift in the money term, so two or three runs
at candidate values would bound how much of that gap this could account for
without needing the true number. That is a cheaper experiment than anything
left on the transit side, and it is recorded here so the option is not lost
with the decision.

#### RESOLVED 2026-09-15: SACOG delivered the 2020 master script

`from_client\SACSIM23.00.01.beta.02_2020.zip`, received 2026-09-08, ships
`run_folder\RUN_sacsim23_2020_AO16_pricing.s`. Line 20 reads
`auto_cost_per_mile = 0.160`, used consistently everywhere the constant
appears in the script (checked at lines 724, 2354 and 3709) -- the same
single-value-throughout shape R0.1 found in the 2035 and 2050 scripts. This
is a REAL number, not an estimate: the "nominal vs. real-terms" question the
DECIDED section above reasoned through no longer needs answering. 0.1810 to
0.160 is a fall of 11.6% from 2020 to 2035, moving auto operating cost the
same direction the "nominal series" reading anticipated.

`sacsim23.scenarios`'s `base_2020` block now carries `AutoCostPerMile =
0.160`. This changes the money term of every auto skim the 2020 comparison
rests on, so the +4.4% VMT gap against SACSIM's own 60,509k figure needs
re-measuring after the next full `base_2020` run -- it does not carry over
from the 0.1810 run.

---

### S-27 -- 2020's ixxi worker fractions are RECOVERED from the delivery, and proved

**Status**: SUPERSEDED 2026-09-15 -- S-21 closed, so this recovery is no
longer needed; kept as the record of what unblocked 2020 before the real
table arrived. | **Priority**: 2 | **Module**: DaySim.rsc,
dataprep/daysim2_recover_ixxi.py

S-21 leaves 2020 without `?_ixxi.dbf`, so `ExternalModel.rsc` cannot run,
so step 19 cannot compute `worker_ixxifractions.dat`, so DaySim's
`RawConverter.ImportIxxi()` -- called unconditionally, with no config key to
skip it -- throws before any choice model runs. The VALIDATION REFERENCE
could not be run at all.

**The file did not have to be computed. The delivery already contains it.**

#### The proof

`from_client\DaySim Outs\` is SACOG's own 2020 production run: 910,298
households, matching `2020_raw_household.txt` line for line. Its
`_household.tsv` carries a column named **`fraction_with_jobs_outside`** --
the `ix` fraction DaySim was HANDED, stamped on every household record.

| check | result |
|---|---|
| zones carrying two different values | **0** of 2,105 |
| zones in both the run output and the delivered file | 2,105 |
| `ix` identical to the digit | **2,105 (100.0%)** |

Three decimals across 2,105 zones is not coincidence. The delivered
`worker_ixxifractions.dat` is the file SACOG's 2020 run consumed.

#### Why it is 2020's and not a horizon year's

The 2035 and 2050 packages ship **byte-identical** copies of it, md5
`d1c23da5ce6715294fea4ced224f8d0e`. A per-scenario computation cannot produce
the same file for two different years, so it is neither horizon year's
output. It is DaySim engine-folder boilerplate: step 19 wrote it during a
2020 run, it was left in `daysim\`, and that folder was packaged unchanged
into both horizon-year deliveries.

#### What this is NOT

**It is not the borrow that was declined on the record.** Borrowing
`2035_ixxi.dbf` would put 2035 travel demand into the 2020 reference. This
uses 2020's OWN fractions, identified by matching 2020's OWN run output.

**It does not close S-21.** `?_ixxi.dbf` and `?_thru.dbf` are still absent and
still needed by the External, Airport and Auxiliary Demand steps, which
produce DEMAND rather than fractions. What this unblocks is Initialization
through DaySim and DaySim Outputs -- which is exactly the half
`DaySim Outs\` can validate.

#### The limit, stated rather than smoothed over

**Only `ix` is proved.** The household record stamps the ix fraction and
nothing in the DaySim outputs carries `xi`, so the `xi` column rides across
on the file being one unit whose other half matches perfectly. That is strong
evidence and it is not the same evidence, and both the script and this entry
say so.

#### How it is carried

- `dataprep\daysim2_recover_ixxi.py` re-runs the whole proof on every
  invocation and **refuses to stage anything** if any of its three checks
  fails: the delivered copies must be byte-identical, no zone may carry two
  fractions, and every shared zone must match to the digit. `--write` stages
  it to `scenarios\base_2020\input\daysim\`.
- `DaySim Stage IXXI` in `DaySim.rsc` copies it into the run folder ONLY when
  the External Model step has not already written one, and **logs which of
  the two happened, every run**. A computed file and a staged file are the
  same eleven characters on disk and mean entirely different things; a run
  whose provenance is not in the log cannot be attributed afterwards.
- The computed file always wins, so staging a file into a scenario that can
  compute its own does nothing rather than silently overriding it.

**Verified end to end 2026-08-21**: DaySim on `base_2020` logged
`ixxi fractions STAGED ... (S-21)` and cleared `ImportIxxi` and the raw
conversion.

#### If SACOG ever sends `2020_ixxi.dbf`

Delete the staged file. `ExternalModel.rsc` then runs on 2020, step 19
computes the fractions into the run folder, `DaySim Stage IXXI` logs
`COMPUTED`, and nothing else changes. The comparison is then worth making:
our computed 2020 fractions against this recovered file is a genuine external
check on step 19, which the conversion currently has no way to run.

#### DONE 2026-09-15

SACOG sent it (S-21). The staged file at `scenarios\base_2020\input\daysim\
worker_ixxifractions.dat` has been deleted per the plan above. The
comparison this section anticipated -- step 19's computed 2020 fractions
against this entry's recovered file -- is now possible and is unclaimed
work: worth doing on the next `base_2020` run as a genuine external check,
since nothing else in the conversion can independently verify step 19.

### S-28 -- 17 zones ask the airport Fratar for trips no survey record can carry, and the two engines disagree about what that means

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AirportModel.rsc

Cube step 36 balances the zone-to-survey-record compatibility matrix to a
production marginal by zone and an attraction marginal by survey record. On
`mtp_2035`, **17 of the 2,156 zones carrying a home-based airport production
have a compatibility ROW that is entirely zero**, so there is no record their
demand can be allocated to. Measured, not inferred: the row sums come off the
compatibility matrix itself and the productions off `tripends.airport.bin`.
The non-home-based purpose is clean at 0 on both margins.

No balancing method can scale a zero row up to a positive target, so both
engines are stuck. They behave differently about it:

| | |
|---|---|
| Cube | Issues a warning and continues. Bentley: "If a target value is specified for a zone that initially had no total, a warning message is issued." Those zones' trips are never allocated. |
| TransCAD | Refuses the whole procedure: `Error running procedure 'Growth Factor' (Matrices could not be balanced.)` |

**Reproduced as**: `AM Fratar Marginals` zeroes the unreachable targets on a
WORK COPY of the trip-end table and hands the engine what remains, which
reaches the same OUTCOME Cube reaches -- those zones contribute nothing --
without the run dying. The count and the trips lost are logged every run:

```
AM Allocate Weights HB: 17 zones and 0 survey records carry a target the
compatibility matrix cannot reach; 20.3223 productions and 0 attractions
dropped (S-28)
```

**It costs 20.3223 trips of 22,325.9941, which is 0.09%.** The delivered
`tripends.airport.bin` is never modified; three later steps read it and must
see the unmasked marginal.

**Where it differs from Cube, precisely.** Cube scales the attraction array
against the FULL production total and then carries the unreachable residual
into a balance that cannot close, ending at its iteration cap with the
difference spread across the surviving zones by whatever the last pass did.
The conversion removes the residual FIRST and scales the attractions against
what is left, so the two marginals it hands the engine agree. Both leave the
17 zones at zero; they differ in where the 20.3223 trips' worth of attraction
lands. At 0.09% of the purpose this is below the noise of every downstream
comparison, and the alternative -- reproducing an unconvergeable balance --
is not available, because TransCAD refuses to start one.

**The cause is upstream and is already registered.** D-15 reads the survey's
income unsubscripted, which pins the income class to 1 for most zones. A zone
whose home-based demand sits entirely in the other income class then has no
compatible record at all. Correcting D-15 would close S-28 as a side effect,
which is a reason to keep the two entries linked and not to treat this one as
independently fixable.

#### The same block carries two TransCAD platform traps, and both were silent

Neither changes a number now, and both are recorded because each produced a
complete, plausible, wrong result before it was found.

**`Distribution.IPF.Method` cannot be set on TransCAD 10.0 build 40755.** The
class reference and the installed help at
`<install>\Help\GISDK\api\distributionipf.htm` both give it as
`Method string -- Either 'Doubly', 'Production' or 'Attraction'`, and
`obj.Method = "Production"` answers `Invalid balancing method` at the
ASSIGNMENT. The class ships compiled in `gis_ui.4` and its setter reads
`CheckValueInList(arr.Method, {"Doubly","Production","Attraction"}, ...)`
where the setters either side of it read their assigned value directly, so it
dereferences `.Method` off something that is not the value. Measured on this
build: the bare string, `{Method: "Production"}` and
`{{"Method", "Production"}}` are rejected outright, and passing it as a
`CreateObject` option is accepted and then IGNORED -- a run configured that
way reproduces BOTH margins, which is the doubly-constrained fingerprint.
Anything other than `Doubly` needs the legacy `"Growth Factor"` procedure and
its `Opts.Global.[Constraint Type]`.

It costs this conversion nothing, because `Doubly` is what the block needs --
see below.

**`Distribution.IPF.OutputMatrix` REPLACES the file it names.** It does not
write a core into an existing matrix. Running the class once per purpose
against the same output path therefore discards every earlier purpose:
`airportallocweight.mtx` came out with the single core `NHB`, `AM Mode Choice`
read an all-zero allocation weight, and 0 of 786 survey records carried
weight -- while both per-purpose balance checks had already reported healthy
margins on their own runs. Both purposes now go through ONE `Run()`, which is
also the shape the source has: Cube step 36 is one `FRATAR` block whose single
`setpa` names both purposes. `AM Check Balance` asserts the core list before
it looks at the margins, so the shape cannot come back silently.

#### And the mapping of `control=p` was wrong, which this run corrected

Recorded here rather than as its own entry because it was a conversion error
found and fixed in the same session, not a property of the source.

Step 36 is `RUN PGM=FRATAR`, and a Fratar is ALWAYS doubly constrained: rows
are factored to the P targets, then columns to the A targets, repeatedly.
`CONTROL` does not select a constraint type. It selects which grand total wins
when the two disagree. Bentley, "Controlling target totals":

> There are several options for adjustment; they are specified by the use of
> the CONTROL keywords on the SETPA statement. ... The valid values for
> CONTROL are: P, A, PA, PL, AL, and PAL.
>
> P - The P totals control; all values in the A array will be factored so that
> the A totals will match the P totals.

So `control=p` converts to: scale the attraction array by `sum(P) / sum(A)`,
then balance doubly. It had been converted as `Method = "Production"`, which
would have held the productions and left the attraction marginal entirely
unenforced -- a different model, and one whose output would have been wrong in
a way no check on the production side could see. The scale factor is applied
and logged every run; on this data step 34 has already balanced the totals, so
it comes out at 0.99909 for HB (after the S-28 masking above) and exactly 1
for NHB.

### S-29 -- The transit loading table is per SEGMENT, and four Cube columns do not carry

**Status**: ACCEPTED | **Priority**: 3 | **Module**: TransitAssignment.rsc

Cube's `FILEO LINKO = trans.link.<trper>.dbf, onoffs=Y, BYCLASS=Y` (deck line
4734) writes ONE ROW PER LINE PER LINK. TransCAD's pathfinder assignment
writes one row per route per STOP-TO-STOP SEGMENT, plus a separate
boarding-and-alighting table keyed by stop, plus two link-keyed tables for the
walk legs. The converted `trans.link.<trper>.bin` is built from the first two.

**The route-level aggregates are IDENTICAL either way**, which is what
`PostProcess` computes from the file:

- `sum(VOL * TIME)` and `sum(VOL * DIST)` are the same whether the route is
  cut at every link or at every stop, because volume is constant between
  stops and the times and distances partition the route the same way.
- `sum(ONA)` is the same because a link carrying no stop contributes zero.
- `max(VOL)` is the same number for the same reason.

**What does NOT carry:**

| column | why |
|---|---|
| `LONGNAME` | The Cube LINE deck codes it (376 records, differing from `NAME` on 79 of them by an `RTN_` prefix) and the converted route system carries only `Route_Name`. Nothing reads it |
| `SHORTNAME`, `LINECODE` | Declared by Cube's own roll-up and written EMPTY by Cube itself -- see I-32 |
| `REV_VOL`, `REV_ONA`, `REV_OFFA`, `REV_ONB`, `REV_OFFB` | A `ONEWAY=F` line's reverse direction. `dataprep\rts2_build_tables.py` expanded it into a route of its own with a `_R` suffix, so the data is present as extra ROWS instead of extra columns. The five are written as 0 |

**Added beyond Cube**: a `DIR`-free `period` column (Cube's roll-up adds it
one block later), and four `VOL_<class>` columns for Cube's `BYCLASS=Y`.

**CORRECTED 2026-08-23, same day this entry was written.** It first said the
per-class names were chosen "because Cube's are not documented". They are:
Bentley's `LINKO ... BYCLASS` reads "Program writes the run totals, summed by
user class, and the attributes used in the run for each user class. User
class-specific fields have names with suffixes, like _1 and _2." So Cube's
names are `VOL_1` to `VOL_4` and this conversion uses `VOL_<classname>`
instead, which is a naming choice and not a gap.

**And `BYCLASS=Y` replicates the ATTRIBUTES used in the run per class, not
only the volume.** Cube's table therefore carries `ONA_k`, `OFFA_k`, `ONB_k`,
`OFFB_k` and `HEADWAY_k` as well; the converted table carries one unsuffixed
set summed over the four classes, and the on-off table is summed the same way,
so the per-class boarding split exists nowhere here. Nothing reads it, in this
deck or downstream, which is why this stays a substitution rather than
becoming a defect.

**One consequence reaches a delivered number and is NOT settled**: Cube's
roll-up reads `di.<k>.HEADWAY_<k>`, indexing a per-CLASS column by PERIOD, so
the `ni9` file is asked for `HEADWAY_5` when only classes 1 to 4 carry
`FACTORI` keywords. Whether Cube emits five class column sets cannot be
settled from the deck. If it does not, `ni9`'s `HEADWAY` is blank in
`trans.link.all` and divides into `revenuhrs` and multiplies into `peakload`
in the line summary. The converted chain writes one unsuffixed `HEADWAY` and
sidesteps the question, so if Cube's `HEADWAY_5` does not exist this
conversion has silently CORRECTED a Cube defect. See D-29.

**Also not carried, and separately**: Cube's `NTLEGS` defaults to Y, so its
`linko` includes the nontransit legs as rows with mode 12 or 13. Those are in
`Args.TransitWalkFlow<TrPer>`, per LINK and per DIRECTION, and in
`Args.TransitOnOff<TrPer>` as a boarding split. `PostProcess` reads the
second, not the first: a TransCAD walk flow is per LINK where a Cube
nontransit leg is per LEG, so a walk path crossing three links would credit
two intermediate nodes with an access boarding that never happened.

**The exact fix for `LONGNAME`, if a consumer ever needs it**: add it to
`dataprep\rts2_build_tables.py`'s route-attributes table and to
`TA Link Flows`'s column list. It is a route-system REBUILD, which reassigns
route ids and invalidates the whole transit supply chain, so it is worth doing
only alongside another rebuild.

---

### S-30 -- Three Cube PT outputs have no TransCAD counterpart in their own form

**Status**: ACCEPTED | **Priority**: 3 | **Module**: TransitAssignment.rsc

Cube's step 63 writes four files this conversion cannot reproduce as such:

| Cube | here |
|---|---|
| `FILEO NETO = trans.load.<trper>.net` | `Args.TransitLoaded<TrPer>`, the AGGREGATE LINK FLOW table. TransCAD's PT assignment has no loaded-network output; the aggregate table is the same information |
| `FILEO REPORTO = trans.load.<trper>.prn` | `Args.TransitReport<TrPer>`, a native summary table. U-18 |
| `fileo lineo = lineload.<trper>.txt` | NOT PRODUCED. It is a line-level load report and its content is exactly what `line_summary` produces in `PostProcess` |
| `FILEO routeo[1..4] = tran<trper>.rte` | NOT PRODUCED. All four name one file (D-02) and nothing reads any of them (I-05) |

The aggregate link-flow table is kept from the LAST class only, because the
four classes' tables are not summable without a second key pass and the same
information in summed form is the `VOL` column of
`Args.TransitLinkFlow<TrPer>`.

---

### S-31 -- A transit segment's distance is a geometric milepost difference, not Cube's coded link distance

**Status**: ACCEPTED | **Priority**: 3 | **Module**: TransitAssignment.rsc

Cube's `DIST` column on `trans.link.<trper>.dbf` is the link's coded
`DISTANCE`. The converted segment table computes `To_MP - From_MP` off the
route system's mileposts, and a TransCAD milepost accumulates the route's
GEOMETRIC length.

The two differ wherever a link's coded distance differs from its drawn
length. `dataprep\geo2_build.rsc` already met this on the highway side and
resolved it into `Length2`, Cube's coded distance, precisely because `Length`
is a TransCAD system field computed from the geometry and cannot carry a coded
value: **the two differ by up to 76 per cent on a base link**.

**What it reaches**: `personmil` in `line_summary`, and nothing else. `TIME`
is unaffected -- it comes from `BaseIVTT`, which the network computes from the
`TransitTime` link attribute, which `TS Link Times` builds from `Length2`.
So person-MINUTES are Cube's quantity and person-MILES are not.

**The exact fix**: accumulate `Length2` over the links each segment spans,
through the route system's link membership, instead of differencing
mileposts. That is a per-segment walk of the route-link table and is real
work; it is worth doing if `personmil` ever acquires a consumer.

---

### S-32 -- One four-class Cube PT run becomes four TransCAD pathfinder runs, summed

**Status**: ACCEPTED | **Priority**: 3 | **Module**: TransitAssignment.rsc

Cube runs ONE `PGM=PUBLIC TRANSPORT` per period carrying four user classes at
once (`FACTORI[1..4]` against `tripsij[1..4]`). **TransCAD's `PF` method
accepts exactly one demand matrix per run**; a second `AddDemandMatrix`
answers "Only one demand matrix allowed". So one Cube run becomes four PF
runs whose segment flows and boardings are summed -- twenty in all across the
five periods.

**`PFE` was rejected, and not on effort.** The equilibrium pathfinder does
accept several demand matrices, and it is a different algorithm:
capacity-constrained, with an Alpha/Beta discomfort function and an
iteration-to-convergence loop. Cube's run codes no capacity restraint at all,
so PFE would converge on a different answer and the difference would be a
modelling change made silently to save four `Run()` calls. Summing four
independent pathfinder loads is what Cube does: each class finds its own best
path over an uncongested network and the flows add.

**What the split does NOT change**: each class's paths. A pathfinder load
depends on the network and the class's own restrictions, neither of which the
other classes' demand touches under PF. What it DOES change is nothing
measurable here, which is why this is a substitution rather than a defect.

**Measured, `mtp_2035` iteration 3**: the four runs take about 2 to 3 seconds
each, so the whole twenty-assignment step runs in 98 seconds including five
network rebuilds. Assigned demand 51,923 of 51,927 in `am4`, the four unmatched
being pairs the pathfinder could not serve.

---

### S-33 -- Cube's daily greenhouse-gas network is not produced

**Status**: ACCEPTED | **Priority**: 3 | **Module**: PostProcess.rsc

`sacsim23 DayNet vmt_new.s` writes its computed link fields TWICE, as
`?day_ghg.net` and as `?daynet_vmt.dbf`, under the same exclusion list bar the
`tollse` typo (D-28). Only the table is produced here.

**A Cube `.net` and a TransCAD `.net` are not the same object.** Cube's is a
data file carrying link attributes that a GIS or a post-processor reads;
TransCAD's is a compiled ROUTING network with no readable link attributes at
all. Building one would give a reader nothing, and the table carries the whole
of the content.

`Args.DailyNet` was RETIRED from the registry and the parameters rather than
left declared and unwritten, because a declared-and-never-written parameter is
indistinguishable from a broken data flow.

**If SACOG's off-model greenhouse-gas tooling reads `?day_ghg.net` directly**,
that tooling needs a Cube network and this conversion cannot produce one. The
table has the same columns; adapting the reader is the fix, and it is a
decision for the owner rather than a code change here.

---

### S-34 -- Two of the three companion scripts are not converted

**Status**: OPEN | **Priority**: 3 | **Module**: PostProcess.rsc

`ARGS_REGISTRY.md` folded three standalone `.S` scripts into `PostProcess`.
**None of the three is invoked by the master deck** -- there is no shell
escape naming any of them, and none is among the deck's 64 `RUN PGM` blocks.
They are post-processing a modeller runs by hand.

`sacsim23 DayNet vmt_new.s` IS converted, as `PP Daily VMT`. The other two are
not, and the reason is scope rather than difficulty:

**`sacsim23 attach skims to trips_MTP_181.s`** re-skims all nine highway
periods into a NINE-CORE skim this model does not otherwise produce
-- drive-alone, shared-2 and shared-3 time, distance and CONGESTED distance,
the last being link distance on links at a volume-capacity ratio of 1.0 or
more -- on its own hard-coded cost per mile of 0.181 in the peaks and 0.16
off peak, which is neither `Args.AutoCostPerMile` nor anything else the model
carries. It then attaches a period-weighted average of those skims to every
one of the 9.5 million trip records and writes them out as a CSV.
`Args.TripsWithSkims` is declared and unwritten.

**`sacsim23_ixxi_cveh_taz.s`** reads that skim plus the external and
commercial matrices and writes two zonal indicator tables, `ixxi_taz.dbf` and
`cveh_taz.dbf`. It has no Args at all. It cannot run before the first script
does.

**What it costs**: the two zonal indicator tables and the skim-attached trip
file. Nothing in the model reads any of the three outputs, and no number that
reaches an assignment or a choice model depends on them. What is lost is a
reporting capability the client may use outside the model.

**The exact fix**: convert `attach skims to trips` as a
`Network.Skim`-per-period pass writing the nine cores, then the per-trip
attach as a vectorised join over the trip table; then `ixxi_cveh_taz` as three
matrix blocks. The first is the bulk of the work and is the same shape as
`HighwaySkimming`, whose congested-distance core would have to be added.

---

### S-35 -- Frank-Wolfe becomes conjugate Frank-Wolfe in the highway assignment

**Status**: REPRODUCED | **Priority**: 2 | **Module**: HighwayAssignment.rsc

**Where**: master script line 3693, Cube step 49.

```
COMBINE=EQUI,MAXITERS=300,RELATIVEGAP=@iter.relgap@,gap=0,raad=0,aad=0;rmse=0.01
```

`COMBINE=EQUI` with no `ENHANCE` sub-keyword is plain Frank-Wolfe.

**Substitution**: `o.Method = "CUE"` with `o.Conjugates = 3`, TransCAD's
conjugate variant. It solves the SAME user-equilibrium problem and stops on the
same relative gap, which tightens across the feedback iterations exactly as
Cube's does: 0.0006, 0.0003, 0.0002.

**Why**: `Network.Assignment.Method` takes `CUE` (the default, conjugate user
equilibrium), `UE`, `PUE`, `SUE`, `SO`, `AON`, `STOCH` and `INCR`, read from
the installed class reference. **`UE` is the literal match** -- TransCAD's
plain user equilibrium is Frank-Wolfe -- and it is available, so this is a
deliberate choice and not a platform limit. The two solve the same problem and
stop on the same gap, and CUE reaches that gap in far fewer iterations on a
network this size. The gap, not the path to it, defines the answer.

**If a Cube comparison ever needs the literal method**, `o.Method = "UE"` is a
one-line change and `o.Conjugates` becomes inert. Nothing else in the file
depends on the choice.

**What it costs, and why it cannot be quantified to zero**: link COSTS at
equilibrium agree to within the relative gap. Link FLOWS do not have to:
equilibrium flows are NOT unique where equal-cost parallel paths exist, so a
link-for-link comparison against a Cube run carries a residual by construction
and it is not evidence of a conversion error. **Compare the conserved
quantities** -- VMT, VHT, total flow, and the screenline and corridor totals --
not individual link volumes. That is the standing instruction for anyone
validating this model against a Cube run.

This entry exists because the choice cannot be shown not to move a number, so
it does not belong in `UPGRADES.md`. Opened 2026-08-23 from the Phase 6
semantic review's F3, which found the reasoning written into
`HighwayAssignment.rsc`'s header and nowhere in the register.

---

### S-36 -- The assignment's class exclusions select RECORDS, so a link excluded in one direction is excluded in both

**Status**: REPRODUCED | **Priority**: 3 | **Module**: HighwayAssignment.rsc

**Where**: master script lines 3736-3752, Cube step 49's `PHASE=LINKREAD`.

A Cube network stores one record per direction of travel, so
`if (li.USECLASS == 2) ADDTOGROUP=2` and the two guard blocks that add a link
to every group act on ONE DIRECTION.

**Substitution**: `ExclusionFilter` selects RECORDS, and the network import
merged the two directional records into one AB/BA link, so the filter has to
name both directions:

```gisdk
bad = "([AB_SPEED] = 0 or [BA_SPEED] = 0 or " +
      "[AB_CAPCLASS] = 99 or [BA_CAPCLASS] = 99)"
g2  = "([AB_<per>_USECLASS] = 2 or [BA_<per>_USECLASS] = 2)"
```

A link whose two directions disagree is therefore excluded in both. Over-
restriction is the defensible direction of the error: the alternative is to
admit a class to a direction Cube forbids it.

**This is the same mechanism S-15 registers for the step 4 distance skim**, and
it needs its own entry because S-15 is scoped to `Initialization.rsc`. The skim
carries it as a prohibitive impedance instead; the assignment cannot, because
`ExclusionFilter` is the platform's own per-class mechanism and it is
record-scoped.

**What it costs**, measured on `mtp_2035`, as two-way links whose two
directions disagree on the condition:

| condition | h07 | md5 |
|---|---|---|
| `USECLASS = 2` in one direction only | 1 | 0 |
| `USECLASS = 3` in one direction only | 0 | 0 |
| `USECLASS = 4` in one direction only | 0 | 1 |
| `speed = 0 or capclass = 99` in one direction only | 58 | 58 |

Fifty-nine link-records against 17,735 two-way links.

**The 58 in the guard set stopped being inert on 2026-08-23.** While D-37
stood, their surviving direction already entered the delay function at 9999
minutes, so excluding it changed nothing. With the free-flow slot corrected
those directions carry a real time, and the over-restriction is now live.

Opened 2026-08-23 from the Phase 6 semantic review's F5.

---

---

### S-37 -- The walk weight and the access-walk cap are CALIBRATED, not transcribed

**Status**: DECIDED (owner, 2026-08-25) | **Priority**: 1 | **Module**:
dataprep\tnw1d_mode_table.py, dataprep\tnw4_pathfinder.rsc, Args

**This is the one deliberately calibrated parameter in the transit
conversion.** Everywhere else the rule is transcribe and register. Here the
rule is stated and broken on purpose, with the owner's decision and the
reasoning below.

| | Cube codes | we use |
|---|---|---|
| walk weight, `RUNFACTOR` on Cube modes 12-15 | 2.0 | **4.0** |
| access / egress walk cap | 40 min (`MAXCOST[1]=10*40`) | **30 min** |

### Why the same setting cannot give the same answer

**Cube's PT and TransCAD's pathfinder are different algorithms under the
hood.** Cube AVERAGES an enumerated route set inside a cost band; we report a
single best hyperpath (S-11). Feeding both the same walk weight therefore does
NOT produce the same skim, and the difference has a direction: an average is
dominated by ordinary paths, while a best path is extreme, and the dimension it
goes to the extreme in is walking.

**So the parameters are dialled to reproduce Cube's skim VALUES rather than to
copy Cube's skim SETTINGS.** That is the correct target: the value is what
DaySim consumes and what the validation compares.

### The mechanism it corrects, and why it reached the mode share

Our paths bought a short ride with a long walk, and **the walk was free**.
DaySim's skim roster names seven transit cores and none of them is walk; DaySim
computes access and egress walk itself from parcel data and adds it to whatever
the skim reports. So the walk our path spent was charged to nobody, transit
looked faster than it was, and walk-access transit came out **+59.88%** against
SACOG's own 2020 run. Full diagnosis in S-11 and
`validation\walk_trade_2026-08-25.txt`.

### How 4.0 was chosen -- two cells, 26,000 reference pairs

Median ours / Cube on `ivtt + iwait + xwait`, from
`validation\sweep_pf.rsc` round 3:

| weight | md6 / onlyloc | am4 / mustlrt |
|---|---|---|
| 2 (Cube's) | 0.828 | 0.941 |
| 3 | 0.920 | -- |
| **4** | **0.949** | **0.985** |
| 6 | 0.967 | **1.034** overshoots |

**Six is better on local bus and wrong on rail.** A weight fitted on one cell
and applied to all sixty is a guess; the second cell is what stopped this one
being the wrong guess.

### The cap, and why 30 is a statement rather than a preference

DaySim's `WALK_ACCESS_DISTANCE_LIMIT` is **2.0 miles**: beyond it DaySim marks
the transit path UNAVAILABLE. Our walk costs 15 minutes a mile (4 mph, Cube's
`COST = li.distance*15`), so 2.0 miles is 30 of our minutes. Cube's own 40
reaches 2.67 miles, so **Cube builds paths on access walks its own demand model
would refuse** -- an inconsistency inside SACSIM that we decline to reproduce.

Measured, the cap is nearly inert once the weight is right: `cap 30 + weight 4`
equals `weight 4` alone to three decimals. Its case is the TAIL, p90 walk 28.13
to 26.41, not the median.

### What it costs, stated rather than buried

- **Coverage.** The weight loses no pairs on `onlyloc` and 1.3% on `mustlrt`;
  the cap costs a further 1.2% on rail. **A pair we cannot serve makes no
  transit trip at all, which flatters the mode share for the wrong reason**, so
  coverage is reported beside every ratio in the sweep and must stay that way.
- **The walk distribution still does not match.** DaySim walks 0.48 miles at
  the median and 0.93 at p90, both ends; at weight 4 we walk 0.75 and 1.52.
  Pushing the weight until the distribution matches drives the time ratio past
  1.0. **The two targets conflict and only one of them is consumed** -- DaySim
  reads the times and computes its own walk.
- **A units trap that will bite the next reader.** DaySim walks at 20 minutes a
  mile and we walk at 15. The same walk is a third shorter in our minutes.
  Compare walks in MILES.

### What is stale because of it

Every transit skim on every scenario, and everything downstream of one. The
`mtp_2035` results of 2026-08-24 and the `base_2020` results of the same day
were produced at weight 2 and cap 40. **The 2020 mode-choice re-run of
2026-08-25 is the first output at the calibrated values, and it re-ran
`Transit Skimming` through `DaySim` ONLY** -- the auto skims are held at their
converged iteration-3 values on purpose, so the mode-share change is
attributable to the transit level of service and nothing else.

### MEASURED, and it does what it was fitted to do

| against SACOG's own 2020 run | weight 2, cap 40 | weight 4, cap 30 |
|---|---|---|
| transit walk-access trips | +59.88% | **+25.00%** |
| transit share error | +0.68 pt | **+0.30 pt** |
| median skim ratio, all rows | 0.851 | **0.951** |
| p25 / p75 of that ratio | 0.618 / 0.963 | **0.851 / 1.002** |
| `onlyloc` / `mustlrt` / `mustcom` median | 0.799 / 0.937 / 0.923 | **0.930 / 0.987 / 0.996** |
| our walk, both ends, median | 15.86 min | **12.22** |
| excess over the walk DaySim charges | 5.87 min | **2.98** |
| unserved reference trips | 669 | **1,267** |

**Every path type improved and none overshot.** Person minutes, person miles
and every non-transit mode are unchanged to two decimals, which is what
holding the auto skims constant was for.

**The transfer mix moved and that is the mechanism showing itself.**
No-transfer rows fell from 56,642 to 45,637 while one-transfer rows rose from
16,112 to 23,994: pricing walk properly stops a path walking half a mile to a
one-seat ride and lets it take the transfer instead. That is what Cube was
doing all along, and it is why Cube's boardings per trip (1.43) exceeded ours
(1.29).

**The cost is coverage and it nearly doubled**, 669 unserved reference trips to
1,267, 0.9% to 1.7%. Predicted, and the reason coverage is printed beside every
ratio.

**These numbers could not have been taken before 2026-08-25**, because the
scorer was reading a build from August 15 and returning identical results
whatever the model did. See D-40.

---

### S-40 -- RESOLVED. The companion skim read its cores one place out of step

**Status**: FIXED 2026-08-28 | **Priority**: 2 | **Module**: CompanionReports.rsc

**A conversion defect, found and closed the same day it was opened.** It is
kept rather than deleted because of HOW it hid, which is the reusable part.

### The symptom

The companion skim paths appeared 53% longer than the model's own, on the
same links, same period, and identical 5,359,225-cell coverage:

| skim | mean distance | mean time |
|---|---|---|
| the model's `skim.auto.h08.2` | 29.54 mi | 46.06 min |
| the companion, as first written | 45.16 mi | 63.13 min |

### The cause

**`Network.Skims` emits the MINIMISED FIELD as core 1**, then the
`AddSkimField` cores after it, each suffixed `" (Skim)"`. A skim that
minimises `CR_ImpedDA` and skims `CR_Time`, `CR_Dist` and `CR_VC10` produces

    1 CR_ImpedDA   2 CR_Time (Skim)   3 CR_Dist (Skim)   4 CR_VC10 (Skim)

`CR Assemble Skim` took `cores[1..3]`, so every quantity landed one place out
of step: `da_time` received the generalized cost, `da_dist` received MINUTES,
`da_cdist` received distance, and the congested distance was dropped
entirely.

### Why it survived three rounds of checking

**The implied-speed test could not discriminate.** The shifted cores read
63 / 45 / 29.5, which gives 45 mi over 63 min, or 43 mph -- plausible. The
correct cores read 45 / 29.6 / congested, which gives 29.6 mi over 45 min, or
39 mph -- also plausible. A check that passes under both the right and the
wrong hypothesis proves nothing, and it was used to DISMISS the core-shift
hypothesis on the first pass.

**The strongest evidence was mistaken for a coincidence.** At trip level our
`distau` came out at 11.13 where DaySim's own `travtime` was 11.23. That is
the shift announcing itself -- our "distance" was a time -- and it was noticed,
called suspicious, and then set aside in favour of a value-of-time theory the
data later refuted.

**Four other hypotheses were eliminated by measurement first**: the value of
time (distance moved 1.4% across a threefold change), the missing centroid
designation (a real bug, fixed, no effect), skim coverage (identical cell
counts), and the trip join arithmetic (period fractions sum to exactly 1.0000
on 200,000 real trips). Each was a sound test; none of them was aimed at the
actual fault.

### The fix

Address the source cores BY NAME, and throw if a name is absent:

```
src_names = {"CR_Time (Skim)", "CR_Dist (Skim)", "CR_VC10 (Skim)"}
```

Index-based addressing was the defect, not merely the symptom: a renamed or
added skim core would shift everything again, silently.

### Verified

| | mean distance | mean time |
|---|---|---|
| the model's `skim.auto.h08.2` | 29.54 mi | 46.06 min |
| the companion, corrected | **29.63 mi** | **45.31 min** |

0.3% on distance and 1.6% on time. What remains is the genuine impedance
difference S-34 documents, and it behaves correctly: distance now barely moves
between VOT 17.80 and 6.13 (29.63 against 29.08), where before the shift it
was reporting a time that moved 54%.

---

### S-38 -- The tool that produces 77% of the parcel file is not in the delivery, and neither is the memo describing its method

**Status**: OPEN | **Priority**: 2 | **Module**: source data, `?_raw_parcel.txt`

**What is missing**: `DaySimParcelBufferingV3.exe`, its control file
`sacogbuffering_.ctl`, the four input files it consumes, and **Appendix F,
"Circuity Surface Data Preparation Memo"**, which the model documentation
cites twice as where the method actually lives. The delivery contains
Appendix A only.

### How it was found

By being challenged on an assumption rather than by a search. Columns 25-102
of the parcel file are buffered land use, distance to transit by mode, and
circuity factors -- values that plainly depend on geography. The question was
where that geography is, and the answer turned out to be that the computation
happens outside both converted programs:

- **No Cube block computes a buffer.** The deck touches the parcel file three
  times, all in step 3: it reads `?_raw_parcel.txt` as a `dbi`, appends the
  park-and-ride pseudo-parcels, and writes `?_raw_parcel_pnr.txt`.
- **DaySim does not compute them either, and its binaries prove it.** Every
  buffered variable appears in `DaySim.Framework.dll` and `DaySim.exe` as
  `<HouseholdsBuffer1>k__BackingField`, `<EmploymentRetailBuffer2>k__BackingField`,
  `<NodesFourLinksBuffer1>k__BackingField` and so on -- C# auto-property
  storage with matching `get_` / `set_` pairs. There is no `CalculateBuffer`,
  no `ComputeBuffer`, and no spatial index type (`KDTree`, `QuadTree`,
  `RTree`, nearest-neighbour) anywhere in either binary. DaySim reads these
  columns and stores them.

### What the third program is

Model documentation section 4.7.4, with screenshots:

```
cd Q:\SACSIM19\Buffering\Circuity\circuity_buffer_2016
DaySimParcelBufferingV3.exe sacogbuffering_.ctl
```

It runs during SCENARIO DATA DEVELOPMENT, before the model, alongside a
second RSG executable that allocates the synthetic population back onto
parcels. Buffer bands are 0.125 and 0.25 miles, logistic decay limited at
3 miles, offsets 0.5 miles.

### The method, as far as the documentation states it

Section 4.6.1. A "circuity surface": 24 fictitious points per parcel, at 8
directions (E, NE, N, NW, W, SW, S, SE) and 3 distance bands (0.5, 1.0 and
1.5 miles), each snapped to its nearest node on a walkable street network.
A circuity factor is the ratio of shortest-path to straight-line distance
across those 24 points, and parcel-to-parcel distance is interpolated from the
factors surrounding the destination parcel. Columns 79-102 are those 24
factors.

Section 4.6.2 lists the four inputs: a walkable street network; an
intersections file with node ID, XY and valence, split 1-link / 3-link /
4+-link and excluding freeways and anything closed to pedestrians; a transit
stops file with stop ID, XY and service type; and an open space file with ID
and square footage. Greenfield areas have no street centrelines, so section
4.6.3.1.2 substitutes synthetic node densities per acre by place type
(Table 4-3, 21 rows).

**That is a summary, not a specification.** It does not state the buffer
weighting function, the tie-breaking on nearest-node snapping, the treatment
of parcels whose 24 points fall outside the network, or the units and rounding
of any output column. Appendix F would, and Appendix F is not here.

### Why the buffered columns are carried rather than computed

Reimplementing an undelivered executable from a four-page chapter summary
produces a NEW method that resembles the old one. It would not reproduce
SACOG's values, and once DaySim's outputs moved there would be no way to tell
a buffering difference from a conversion error -- which is the reference point
the whole validation rests on. So columns 25-102 are carried as delivered
data with no reproducible provenance, the same class as the borrowed 2020
gateway tables in S-21.

**The cost, stated rather than hidden**: this conversion cannot build a new
scenario's parcel file. A new land use scenario needs columns 6-24 edited and
then re-buffered, and the re-buffering step is SACOG's, not ours. Every
scenario this model can run is one whose parcel file SACOG has already
produced.

### The geography does exist, and one delivered folder was misjudged

`from_client\SacramentoHere\` is HERE street data, 319 MB, and it is the only
all-streets network in the delivery. `analysis\DATA_INVENTORY.md` had it as
"no reference anywhere in the Cube model. Not a model input. Probably supplied
for map background or a geocoding exercise. Ignore unless a display need
appears." That reading was reached honestly -- it IS unreferenced by the model
-- and it was wrong for a reason worth naming: **it is not an input to the
model, it is an input to the tool that builds the model's inputs.** Corrected
in DATA_INVENTORY on 2026-08-26.

Whether it is the same network SACOG buffered against is not established, and
it is not worth establishing while the tool is missing.

### What would settle it

The tool, the control file and Appendix F. Per the standing decision, no
further data is being requested from SACOG, so this is registered and stated
in the delivery rather than closed.

---

### S-39 -- The long-trip local-bus gap is structural: Cube averages over a spread band, TransCAD returns a hyperpath

**Status**: OPEN | **Priority**: 2 | **Module**: TransitSkimming.rsc

Our transit skim is short against the Cube reference, and after S-37 the
shortfall is neither uniform nor closable by any pathfinder parameter that
exists on this build. What remains is a difference in what the two platforms
compute.

### What Cube computes

`PTfactor.txt` codes `SPREADFUNC = 1`, `SPREADFACT = 1.10`, `SPREADCONST = 10.0`
with `MAXFERS = 3`. Cube ENUMERATES every route within a spread band around the
best path and reports a PROBABILITY-WEIGHTED AVERAGE over them. The wider the
band and the more routes inside it, the further the reported value sits above
the best single route.

### What TransCAD computes

One hyperpath per O-D pair. `Combination({CombinationFactor:})` combines
overlapping boarding opportunities into a common wait, which is a different
mechanism: it merges routes at a stop, it does not average over route
alternatives across the whole path.

### The measured signature, and why it cannot be a parameter

Median ratio by reference trip length, 0-transfer stratum, from
`diag_decompose_2026-08-27_w4cap30.txt`:

| band (min) | onlyloc | mustlrt | mustcom |
|---|---|---|---|
| 20-25 | 0.938 | 0.965 | 0.968 |
| 25-30 | 0.937 | 0.968 | 0.965 |
| 30-40 | 0.895 | 0.973 | 1.033 |
| 40-50 | **0.827** | 0.961 | 1.047 |
| 50-70 | **0.754** | 0.926 | 0.980 |
| 70-100 | **0.602** | -- | 0.923 |

**The class that admits every local route degrades with length. The classes
that admit a handful do not** -- `mustcomm` rises above 1.0. That is the
alternatives mechanism and nothing else produces that pattern: a global weight
or wait parameter would move all three classes together, and an in-vehicle
speed error would show up in the speed check, which is sane at 15.70 mph
median across every band.

### Both candidate knobs are exhausted, and that is measured rather than assumed

- **`CombinationFactor`** is documented as "between 0 and 1" and is already at
  **1.0**. Confirmed on the built network, not from the Args: `pf_readback`
  reports `THRSH = 1` on all four classes. No headroom.
- **`LogitScale`** produces byte-identical skims across a fifty-fold range.
  I-33.
- **Initial wait** is refuted three ways: the skim carries 409 distinct values
  from 1.73 to 45.00, `IWAIT = TN_IWAIT1` binds on all four classes, and
  doubling initial wait overshoots the median to 1.269.

### The size of what is left

About 4,800 rows, 10.5% of the 0-transfer stratum, in bands above 40 minutes.
Two thirds of trips sit at 0.94-0.95 and are effectively right. Regionally the
conversion carries **+25.00%** transit walk-access trips against SACOG's own
2020 run, down from +59.88% before S-37.

### What would settle it, and what is not worth trying

Settling it needs **Cube's full skim**, not the trip-file reference: the
reference contains only trips that happened, so it can show where our value is
low and cannot show the distribution Cube averaged over. That is the same
limit the coverage-asymmetry item runs into.

**Reproducing Cube's spread average in TransCAD is not available.** It would
mean enumerating the band per O-D and weighting it, which is not what the
pathfinder does and not something a converted model should be reimplementing
around its own platform. This is registered as a substitution with its measured
size rather than pursued.

### The honest reading for the delivery

The transit skim is right at the median and short on long local-bus trips, by
a mechanism that is a genuine platform difference rather than a conversion
error. The remaining regional over-prediction of transit is consistent with
that, and no parameter on this build closes it.

---

## Inert mechanisms

Working features whose delivered inputs make them do nothing. **Not
defects, and not to be deleted as dead code.** Convert them or omit them
deliberately, but record the choice.

### I-01 -- `CalculateIXXIFractions.exe` is retired but still shipped

**Status**: REPRODUCED | **Priority**: 3 | **Module**: step 19 / PostProcess

The program, its Delphi source, its control file and a prior print file
all ship in `daysim\`. Nothing invokes it. Step 19 (lines 1542-1574)
computes `worker_ixxifractions.dat` inline instead, as
`min(0.9, ixworkers / P1)`. The control file still references
`c:\temp\sacog\` paths with 2008 vintage filenames.

Convert step 19. Ignore the binary.

### I-02 -- `DaySimController.exe` is never called

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySim shell-out

Ships in `daysim\software\`. The model shells out to `daysim` directly,
three times. Nothing else.

### I-03 -- Transit modes 14 and 15 are declared but carry no legs

**Status**: REPRODUCED | **Priority**: 3 | **Module**: tnw1d_mode_table.py

`PTsystem.txt` defines mode 14 `WEGR` (zonal walk egress) and mode 15
`PNRS` (PNR zone to stop access). The documentation states both are "not
used", reserved for a future split of egress and park-and-ride access.
The `GENERATE` statements stamp only modes 12 and 13.

Declaring them in the converted mode table is harmless and keeps the
correspondence with the source. Do not build legs for them.

**Two consequences settled 2026-08-14.** Mode 15 carrying no legs is why
`tnw3_build.rsc` leaves `IncludeDriveLinks` off: there is no park-and-ride
access in the source to reproduce, so turning it on would ADD supply
rather than convert it.

And mode 12 (`XFER`) joins 14 and 15 as inert, for a different reason.
Cube's two `GENERATE` blocks stamp mode 13 on access legs and mode 12 on
transfer legs, but they admit exactly the same links, and TransCAD's walk
network takes its mode from a LINK field -- one value per link, with no
way to vary it by the role the leg is playing. Both modes carry the same
`RUNFACTOR` of 2.0 and their only real difference is the cost cap, which
lives in `TimeGlobals` as `MaxAccessWalk` versus `MaxTransferWalk` and is
reproduced exactly. So `TN_LINKMODE` is a constant naming the `WACC` row,
and the `XFER` row is present, correct, and reached by nothing.

### I-05 -- Enumerated route sets are written and never read

**Status**: REPRODUCED | **Priority**: 3 | **Module**: transit skims (see D-02)

`routeo[1..4]` in both PT blocks write route sets that nothing consumes:
`ROUTEI` appears zero times in the model. Cube persists route enumeration
so a later run can skip it, but this model always re-enumerates.

Omit the route output. See D-02.

### I-06 -- A transit link is disabled by blanking its A node

**Status**: REPRODUCED | **Priority**: 3 | **Module**: transit geography

`2020_transit_links.csv` line 32 reads:

```
,6054,0.22,37,2,1,,Only for No Horn Alt
```

The A node is empty, so Cube reads it as node 0 and the record cannot
form a link. The note says what it is for: the link belongs to an
alternative that this scenario does not run, and blanking the A node is
how it was switched off. The neighbouring records (`8007-8773` Butterfield
to Horn, `8773-6054` Horn to Mather Mills) carry the alignment that IS
active, and they route around the same pair of nodes.

Dropping the record is the faithful behaviour, and `read_csv_links` does
so because A will not parse as a node number. **Do not "repair" it** by
inferring the missing node from the surrounding records: that would add a
link to the 2020 network which the source model does not have.

The other 235 records are unaffected.

### I-04 -- The sixth transit loop pass is a cluster artifact

**Status**: REPRODUCED | **Priority**: 3 | **Module**: master loop

`loop p=1,6` in the transit chain runs five real periods. `p=6` sets only
`pid=3` with the comment "dummy thread to carry wait4files". It exists
for Cube Cluster synchronization and has no modelling content.

Converts to nothing. The converted loop runs five periods.

### I-08 -- Five agency customization DLLs ship and none is selected

**Status**: REPRODUCED | **Priority**: 3 | **Module**: daysim\ payload

`daysim\software\` carries `PSRC.dll`, `BKR.dll`, `DVRPC.dll`,
`Fresno.dll`, `SFCTA.dll`, `JAX.dll`, `Nashville.dll` and
`Copenhagen.dll` with their `.config` and `.pdb` companions.
`config.sacsim.trips.properties` and `config.sacsim.wkscloc.properties`
set no `CustomizationDll` key, so DaySim runs its DEFAULT
`PathTypeModel` and every one of these is inert.

Worth stating rather than deleting, for two reasons. Their presence
invites the assumption that a region-specific path model is in play,
which changes how `travtime` must be read. And the default
`PathTypeModel` already carries SACOG-specific handling -- the comment
`// for sacog, use pathtype-specific time skims and weights` sits above
the `lrttime` / `comtime` block -- so SACOG's requirements were
upstreamed into the default rather than isolated into a DLL.

Status: INERT. Verified 2026-08-13 by grep of both properties files and
by reading `DaySim/PathTypeModels/PathTypeModel.cs`.

### I-09 -- DaySim and Cube walk at different speeds, and never compare

**Status**: REPRODUCED | **Priority**: 3 | **Module**: validation (ref_walk_term.py)

Cube's PT `GENERATE` blocks cost walk legs at `COST = li.distance*15`,
which is 4 mph. DaySim's `GetTransitWalkTime` uses
`PathImpedance_WalkMinutesPerMile = 20.0`, which is 3 mph.

This is not a defect and not a conversion substitution, because the two
numbers never meet. Cube's speed builds the walk legs inside the PT
network and feeds the `walk` skim core. DaySim's speed converts a
PARCEL-to-stop distance into an access time, and DaySim never reads
Cube's `walk` core at all -- `sacsim_roster_mat.csv` declares no walk
variable for transit.

Recorded because the discrepancy looks alarming when first noticed, and
because it constrains the level-of-service reference: the walk component
of a DaySim `travtime` is not comparable to our skim's walk core, and
must be reconstructed and subtracted before the remainder is compared.
See ROADMAP 4.8.1.

### I-10 -- `GlobalWeights({WalkTimeFactor:})` does not bind on this model

**Status**: REPRODUCED | **Priority**: 3 | **Module**: tnw4_pathfinder.rsc

`tnw4_pathfinder.rsc` sets `GlobalWeights({WalkTimeFactor: 1.0})`, with a
comment saying it removes a platform default of 3 that has no Cube
counterpart, and warning that the default might COMPOUND with the walk
weight the mode table carries. Reading the built network back confirmed
the value was stored (`WKLTW = 1`), which is what made the concern look
live.

**It is stored and it does nothing.** Measured 2026-08-15 on 2020 md6
`onlyloc`: skims at `WalkTimeFactor` 1.0, 2.0 and 3.0 are identical --
identical median ratio to three decimals, identical median walk, identical
median in-vehicle time, and matrix sizes within six bytes of each other on
145 MB files. Tripling a weight that binds cannot leave a path set
unchanged.

The companion measurement says where the walk weighting really comes from.
Dropping `ModeWeights({Time: "RUNFACTOR"})` in the same sweep moved
median walk from 14.20 to 20.30 minutes, median in-vehicle time from 7.22
to 3.86, and the median ratio from 0.828 to 0.532. So the MODE-table
weight binds, does substantial work, and is the whole of the walk
perception weighting. Since `RUNFACTOR` is 1.0 on every transit row and
2.0 only on the walk rows, that probe can change nothing except walk,
which is what makes it decisive.

Two consequences:

- **The effective walk weight is 2.0, and it is CORRECT.** Cube codes
  `runfactor[12]=4*2.0` on modes 12-15, the non-transit leg modes. The
  conversion carries it, once, through the mode table. The doubling
  concern is closed: nothing compounds, because only one of the two ever
  applied.
- **The platform default of 3 was never applied either.** The setting
  that was believed to cancel it does not reach the walk links, so
  removing the line would change nothing. It stays, because a stated
  intention is worth more than a line whose absence happens to be
  harmless, but the comment claiming it cancels a default is now wrong and
  has been corrected.

Recorded as inert rather than as a defect: the option exists, is accepted,
and is reported back by the network -- it simply has no effect on a
pathfinder skim in build 10.0.40755. Do not spend the walk-weight question
again. If a future build makes it bind, the mode weight would then double
and the tell is a walk core roughly twice what the walk distance implies
at four miles an hour.

### I-11 -- `AllLaneToll` is hard-coded off, and its branch never fires

**Status**: REPRODUCED | **Priority**: 3 | **Module**: Initialization.rsc

Line 99 of the master script, immediately above step 0:

    AllLaneToll = 0 ;1 True, 0 False. Turn true if all lane toll facilities exist.

It gates two things. In step 0 it replaces a toll segment's own length with
its general-purpose twin's, which also forces the quarter-mile consistency
check to pass by construction. In step 1 it widens the toll branch from
`TOLLID > 0 && GPID = 0` to every link with a `TOLLID`, so a link that is
both a toll segment and a general-purpose twin would be priced.

Both are dead on the delivered decks: the constant is 0 in the 2035 and the
2050 script, and the value is a script constant rather than an input, so no
data file can turn it on.

**Converted as**: `Args.AllLaneToll`, defaulting to 0, with both branches
written. Carrying it as a parameter rather than dropping the branches keeps
the switch discoverable, and it is what a future all-lane-tolling scenario
would set.

### I-12 -- The reversible-lane columns are zero on every row

**Status**: REPRODUCED | **Priority**: 3 | **Module**: Initialization.rsc

Step 1 adjusts a link's lane count from six columns of `tolls.csv`: two
reversible (`R_AM`, `R_PM`, added to the toll segment when positive and
subtracted from the general-purpose twin when negative), two more that are
added to the toll segment unconditionally (`S_AM`, `S_PM`), and two
auxiliary (`A_AM`, `A_PM`).

Measured 2026-08-16 across all 711 rows of both delivered scenarios:

| columns | 2035 | 2050 |
|---|---|---|
| `R_AM`, `R_PM`, `S_AM`, `S_PM` (cols 18-21) | all zero | all zero |
| `A_AM`, `A_PM` (cols 22-23) | 0 or 1, **30 rows carry 1** | 0 or 1, coded |

So the reversible-lane machinery is inert on the delivered data and the
auxiliary-lane machinery is live. The whole of it is converted anyway,
because the difference is in the DATA and a later toll scenario is exactly
the thing that would code it.

Worth noting for whoever writes the toll optimization step: the two sides
are NOT symmetric in the source. `S_AM` and `S_PM` are added to the toll
segment and never subtracted from the twin, and `A_AM` / `A_PM` are
subtracted from the twin only when positive while being added to the toll
segment whatever their sign. That asymmetry is reproduced as coded, and it
is currently unobservable because of the zeros above.

### I-13 -- HOV3 is never charged on a priced segment

**Status**: REPRODUCED | **Priority**: 3 | **Module**: Initialization.rsc

`TOLL_S3`, `MINTOLL_S3` and `MAXTOLL_S3` (columns 8, 12 and 16 of
`tolls.csv`) are **zero on all 711 rows of both delivered scenarios**,
while the drive-alone, shared-ride-2 and commercial columns are coded. Every
priced facility in SACSIM is therefore free to three-plus carpools, in every
period.

The fields are still created, apportioned and carried onto the network, so a
scenario that prices HOV3 needs no code change.

The consequence to remember downstream: an assignment class reading
`TOLLS3` gets a column of zeros, which is correct and is not evidence that
the apportionment failed.

### I-14 -- DaySim ships a TransCAD matrix reader, and it is not used

**Status**: REPRODUCED (declined) | **Priority**: 3 | **Module**: HighwaySkimming.rsc

This is the record of decision **D1** (ROADMAP R3.1), settled 2026-08-17 from
DaySim's source rather than from the default assumption.

DaySim registers seven skim file types (`Engine.cs`): `text_ij`, `visum-bin`,
`bin`, `emme`, `hdf5`, `cube`, `transcad`, `omx`. The `transcad` reader is
real, is backed by `CaliperMTX` -- the `CaliperMtxS.dll` and
`CaliperMTXNet64.dll` that ship in `daysim\software\` -- and the literal
`"transcad"` is present in the delivered `DaySim.exe`. So reading our `.mtx`
files directly, with no OMX step at all, is an option the platform offers.

**It is declined, on two pieces of evidence from the reader itself**
(`DaySim.Framework/Roster/TranscadSkimFileReader.cs`):

1. **It addresses a core by NUMBER, not name.** `m.SetCore((short)(field - 1))`
   takes the roster's `field` column as a core INDEX, where the OMX reader
   takes the `name` column as an HDF5 path. Switching would mean rewriting all
   1,164 roster rows, and the roster is a delivered input.
2. **Its zone mapping is commented out.** The code writes
   `_matrix[row][col]` by raw position, with the original mapped form left in
   place as a comment and the note "mapping doesn't seem to be needed for
   TransCAD matrices?". That assumption holds only where the matrix's row
   order equals DaySim's zone index with no gaps. SACOG's zone system HAS
   gaps: 2,315 network centroids against DaySim's 2,313 zones. A 2,315-row
   `.mtx` read that way would be off by one from zone 11 and by two from zone
   15 -- silently, with plausible values throughout.

The OMX path has neither problem: the roster already declares `filetype=omx`
on every row, the dataset names come from our core names (so Cube's naming is
reproducible exactly), and the reader's positional fallback is satisfied by
exporting the full ascending zone set (S-18).

**What would reopen it**: a DaySim release whose TransCAD reader restores the
zone mapping and addresses cores by name. At that point the OMX step could be
dropped, which would save 27 file conversions per feedback iteration.

### I-15 -- The shadow-price restore after the trips run never fires

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySim.rsc

Cube lines 1834-1836, straight after the full demand run:

    if (iter.s >= 2)
        *copy .\working\shadow_prices_save.txt .\working\shadow_prices.txt
    endif

`iter.s` is the household sampling rate, 1-in-X. It is set to **1** at the top
of the feedback loop (line 629) and is never overridden by any of the
iteration-specific branches, so the condition is false on all three
iterations. The comment above the loop explains why: "change to 3 loops with
100% sample each".

The mechanism is real and the branch is correct for a scenario that sampled
below 100%: the work and school locations are converged on the FULL
population, and a partial-sample demand run would otherwise leave its own
partial shadow prices behind for the next iteration. Carried as coded, with a
log line when it does fire.

`iter.m` (the sampling start offset) is 1 on every iteration for the same
reason.

### I-16 -- The shadow-price seed file is referenced and not delivered

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySim.rsc

Cube lines 1789-1793:

    if (FilesExist('shadow_prices_start.txt')>=1)
        *copy shadow_prices_start.txt .\working\shadow_prices.txt
    else
        *del .\working\shadow_prices.txt
    endif

Searched the whole delivery 2026-08-17: **there is no `shadow_prices_start.txt`
anywhere**, in either scenario zip or in `from_client`. So the ELSE branch is
the live one, and the delete is what actually happens: DaySim's work and school
location shadow prices start cold on every run.

That is almost certainly intended -- a warm start would make a run depend on
the previous one -- but it makes the seed branch dead code on the delivered
data, and it means the five work/school runs of iteration 1 are doing the whole
job of converging the shadow prices from nothing.

**Both branches are carried.** The delete is not housekeeping and must not be
dropped: a stale `shadow_prices.txt` left by an earlier run would silently seed
the next one, which is exactly what the else branch exists to prevent.

---

### I-17 -- Step 27's toll class is set once and never read

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

Master script lines 2009-2017:

    tollclass = 1       ; toll default

        ;if (@tolls.ntc@ > 0)
           ;if (ri.pathtype = 2)
              ; tollclass = 0
          ; else
          ;     tollclass = 1
         ;  endif
       ; endif

`tollclass` is assigned and then referenced nowhere in the block. The branch
that would have derived it from the path type is commented out, and so is the
comment block above it explaining the intent: with tolling active, path type 2
is the non-tolled path and path type 1 the tolled one.

It is not a defect. Tolling IS carried, through the value-of-time classes and
the toll fields on the network, and the assignment step reads those. This
variable is a disabled alternative route to the same segmentation.

Lines 2070-2075 in the same block are a second disabled branch, a
drivers-only filter (`if (ri.dorp = 1) trips = ri.trexpfac else trips = 0`).
It would change every occupancy factor if it were live, and it is not.

**Carried as comments in `DaySimOutputs.rsc` and as no code**, because that
is what they are. Deleting them would lose the record that SACSIM has a
switched-off way to segment tolled from non-tolled demand.

---

### I-18 -- Step 26 discards DaySim's own trip expansion factor

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

Master script line 1938:

    trexpfac = @iter.s@  ; ***or:*** val(reci.cfield[f_trexpfac])

The block locates the `trexpfac` column in the header, parses nothing from
it, and substitutes the feedback loop's household sampling rate instead. Step
29 reads the same column normally (line 2261), so the two blocks disagree
about the same field in the same file.

**Inert on this delivery, twice over.** `iter.s` is set to 1 at line 629 and
never changed on any of the three feedback iterations, and `trexpfac` is 1 on
every one of the 9,467,559 rows of the delivered `_trip.tsv` (measured
2026-08-17). Both readings give 1.

It stops being inert the moment a scenario samples households below 100 per
cent, which is what `iter.s` exists for. Then step 26 expands every trip by
the sampling rate while step 29 expands by whatever DaySim wrote, and only
one of the two can be right.

**Reproduced as coded**: `DSO All Trips` writes `fb.SampleRate` into
`trexpfac`, and `DSO Park And Ride Trips` reads the file's column.

**The fix, if it is ever wanted**: read the column in step 26 as the
commented alternative on that very line already suggests. Before doing it,
confirm what DaySim writes into `trexpfac` under sampling -- if it already
carries the expansion, the current code and the fix agree and the choice does
not matter.

---

### I-19 -- Step 24 searches for a person column that does not exist

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

Master script line 1862:

    if (reci.cfield[f]='pptype')   f_pptype   = f

The delivered `_person.tsv` calls that column **`pptyp`**, not `pptype`. The
search never matches, `f_pptype` stays unset, and the parse two lines later
reads field 0, which Cube returns as zero.

Harmless, because the value is dead: step 24 parses `id`, `hhno`, `pno` and
`pptype` and uses none of them. Only `pwtaz`, `pstaz` and `psexpfac` reach
the two accumulators.

Worth recording anyway, because the same misspelling in a block that USED the
value would produce a silent column of zeros rather than an error, and
because `pptyp` is the column the transfer-fare tier work depends on
elsewhere in this conversion.

**Reproduced by not reading it.** `DSO Workers And Students` reads the three
columns that matter and checks that all three exist.

---

### I-20 -- The autonomous-vehicle TNC branches never fire on the delivered run

**Status**: REPRODUCED | **Priority**: 3 | **Module**: DaySimOutputs.rsc

Step 27 splits TNC trips (mode 9) by a code packed into `dorp`, the
driver-or-passenger column:

| `dorp` | vehicle | factor | class | what it is |
|---|---|---|---|---|
| 11 | HOV2 | 1.00 | 11 | non-autonomous, 1 passenger |
| 21 | SOV | 1.00 | 10 | **autonomous**, 1 passenger |
| 12 | HOV3+ | 0.50 | 12 | non-autonomous, 2 passengers |
| 22 | HOV2 | 0.50 | 11 | **autonomous**, 2 passengers |
| 13 | HOV3+ | 0.25 | 12 | non-autonomous, 3 or more |
| 23 | HOV3+ | 0.25 | 12 | **autonomous**, 3 or more |

Enumerated on the delivered 2020 `_trip.tsv` (measured 2026-08-17): mode 9
carries `dorp` values **11, 12 and 13 only**. The three autonomous rows are
unreachable on this run, and with them class 10 -- so the `mw[07] = mi.1.07 +
mi.1.10` fold at line 2171 adds a zero core.

Not a defect: the branches are there for horizon-year scenarios that code an
autonomous fleet, and 2020 has none. All six are carried, and the fold is
carried whole, because a scenario that populates `dorp = 21` needs it.

The `dorp` overload itself is worth knowing about when reading this block:
everywhere else in DaySim and in this deck, `dorp` is 1 for a driver and 2
for a passenger. Only mode 9 uses the two-digit form.

---

### I-21 -- Six accumulators are zeroed in a block that zeroes them anyway

**Status**: REPRODUCED | **Priority**: 3 | **Module**: ExternalModel.rsc

Cube step 19 (lines 1551-1552) sets `ixworkers = 0` and `xiworkers = 0`
before its accumulation loop, and step 20 (lines 1672-1677) sets `fac1`
through `fac6` to zero before computing them.

Bentley's SET statement documentation says the initialisation is already
done: "All variables are set to zero at the beginning of the I-loop, and are
then changed only by the user." Both blocks run a real I-loop, so all eight
statements are redundant.

They are correct, harmless, and good practice. Recorded because the SAME
rule is what makes D-13 a defect rather than a non-issue, and the two look
alike at a glance. The distinction is in the next paragraph of the same
reference: "If a RECI statement is present, the program enters a record
processing loop INSTEAD OF the traditional I-loop." Step 29 is RECI driven,
so it has no I-loop and nothing is zeroed between its records, which is
exactly why its carried state persists.

**Reproduced as**: nothing. A vectorized sum has no accumulator to clear.

---

### I-22 -- The IX/XI text matrix is written for DaySim and read by nothing

**Status**: REPRODUCED | **Priority**: 3 | **Module**: ExternalModel.rsc

Step 22's own comment (line 1737) reads "Output IX, XI workers and trips to
text matrix file for DaySim". Searched 2026-08-17: no block in this deck
reads `ixximat.txt`, neither auxiliary script reads it, and neither
delivered `.properties` file names it. DaySim's only external-model input is
`IxxiPath`, which points at `worker_ixxifractions.dat` from step 19.

So the file is a diagnostic. It is reproduced because it is the only place
the model states the IX and XI split by purpose and by zone pair, which is
worth having in front of a modeller, and because leaving a declared output
unwritten is the kind of gap that reads as a conversion miss later.

**The column-alignment guard inside it is the part worth recording** (lines
1764-1769):

    mw[11] = mw[1]+mw[2]+...+mw[10]
    if (mw[11]>0)
        mw[1]  = max(mw[1],  0.00001)
        mw[10] = max(mw[10], 0.00001)
    endif

Cube's text matrix writer compresses runs of zeros: on hitting one it stops
the record and starts a new one at the next non-zero cell, which shifts every
later field left. The FAQ for the MATRIX program describes the behaviour and
gives two ways round it. Forcing the FIRST and LAST of the ten values to be
non-zero keeps all ten on the record for any pair that carries data at all.

The converted writer emits all twelve fields unconditionally and has no such
compression, so the guard protects nothing here. **It is reproduced anyway,
because it changes two VALUES**: a genuine zero becomes 0.00001 on the
workers-IX and students-XI columns of every populated pair. Dropping it
would make the converted file differ from the source's on those cells, which
is a difference in data rather than in formatting.

---

### I-23 -- The terminal-time rescale in the gravity impedance never fires

**Status**: REPRODUCED | **Priority**: 3 | **Module**: ExternalModel.rsc

Cube step 18, lines 1520-1525:

    tti = max(1, zi.2.termtime[i])   ;now in external data file
    if (tti > 100) tti = tti*0.01    ;should be whole minutes, but rescale
                                     ;if likely in hundredths

The author was unsure whether the gateway table codes terminal time in
minutes or in hundredths of a minute, and guarded both. Enumerated on the
delivered 2035 table: all 30 coded values fall between **5 and 30**, so the
rescale branch is unreachable and the values are plainly whole minutes.

Carried, because the next scenario's table is hand-maintained and could code
hundredths, and because the guard is the source's own.

Worth noting alongside it, since it is NOT inert: the `max(1, ...)` floor
applies to every zone, and an internal zone has no record in the gateway
table and therefore reads zero. So every internal-to-internal cell of the
step 18 impedance carries two minutes of terminal time that no coded value
supplied. That is what the source computes, it is reproduced, and it is also
the reason D-07's sub-minute branch cannot fire in this step.

---

### I-24 -- A second token network run that even Cube did not need

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AuxiliaryDemand.rsc

Steps 41 (lines 3253-3257) and 44 (lines 3348-3352) are the same block:

    RUN PGM=NETWORK  MSG='step 41'
        ; token run to get number of zones
        neti=?_base.net
        log var=_zones
    endrun

Ninety lines apart, with steps 42 and 43 between them, and neither of those
disturbs `@network._zones@` -- a GENERATION block and a DISTRIBUTION block
cannot set it, only a NETWORK block can. So the second run recomputes a value
that is already correct.

That makes four token network runs in the converted scope so far: line 1465
ahead of the external model, step 25 ahead of the trip tables, and these two.
All four exist because Cube's catalog variable is only set by a NETWORK block,
and all four convert to nothing (U-06).

Recorded rather than passed over because a reader diffing block counts will
find two blocks in the source with no counterpart here, and the reason should
be one lookup away.

### I-29 -- The per-run DaySim log copy never fires, because the engine already timestamps

**Status**: INERT | **Priority**: 3 | **Module**: DaySim.rsc

Cube line 1807 copies DaySim's `last-run.log` to a per-run name, because the
engine overwrites that file on every invocation and Cube wants one log per
run.

**The delivered engine does not write `last-run.log` at all.** It writes
`run_<yyyy-mm-dd>_<HH>h<MM>m.log` into the RUN FOLDER, already timestamped
per invocation. Observed on every run so far, 2020 and 2035:

    run_2026-08-21_09h05m.log
    run_2026-08-21_09h11m.log
    run_2026-08-21_09h22m.log

So Cube's archival intent is satisfied natively and the copy has nothing to
copy. `Args.DaySimLog` names a file this build never produces.

Carried rather than deleted, because the branch is correct for an engine that
does write `last-run.log` and the conversion should not quietly assume this
one never will. What changed is the MESSAGE: it fired on all six invocations
of a healthy run reading like a warning, and a warning that always fires
teaches a reader to stop reading the log. It now says the absence is expected
and cites this entry.

**If it ever needs closing**: repoint `Args.DaySimLog` at the run folder's
timestamped name, or delete the branch. Neither changes a number.

### I-28 -- A constant is written into the bike link table and read by nothing

**Status**: INERT | **Priority**: 3 | **Module**: BikeAndDailyVolume.rsc

Deck line 1268, inside step 14:

```
comp tsva=100
```

`tsva` is set to the same value on every link, written out with the rest of
the link record to `bike07l.dbf`, and carried into `bike07.net` when the
network is rebuilt from that table. Nothing reads it: not the skim, which
minimizes `BikeDist` and traces five other fields; not any later block; not
DaySim, whose roster names six cores of the bike skim and no link attribute.

It is the only assignment in the block with no consumer, and a constant at
that, so nothing about the model changes without it. Not converted.

### I-27 -- The shared-ride cost divisors are 1.00, and the deck says why

**Status**: REPRODUCED | **Priority**: 3 | **Module**: HighwayAssignment.rsc

Cube step 49 divides the money term of the shared-ride impedances by a
per-occupancy divisor, lines 3829-3830 and their two repeats:

    lw.imped1_s2 = li.prevtime + (li.tolls2 + lw.AOcost)*ivot1 / HOV2Divisor
    lw.imped1_s3 = li.prevtime + (li.tolls3 + lw.AOcost)*ivot1 / HOV3Divisor

Both are set to 1.00 at lines 3705-3706, with the reason on the same line:

    HOV2Divisor = 1.00   ;cost divisors no longer needed since shared-ride
    HOV3Divisor = 1.00   ; trips put into higher VOT bins

The mechanism is cost sharing: a two-person carpool splits the toll and the
operating cost, so its perceived money cost is half. It was retired when the
model moved to segmenting shared-ride trips by value of time instead, which
does the same work through `VOI`.

**Reproduce as**: a multiplier on the class's `VOI`, carried at 1.0.
`HA Assignment Classes` keeps the divisor array rather than dropping the term,
because reinstating cost sharing is then a value change rather than a code
change -- and because a reader diffing against the deck should find the term.

### I-25 -- The park-and-ride capacity constraint is switched off in both places

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AirportModel.rsc

Steps 31 and 39 both weight each lot's utility by `pnrfac[k]`, and both set it
to a flat 1.0 with the expression that would vary it commented out. Step 31,
lines 2470-2481:

    loop p=1,npnr
        k = pnrzone[p]
    ;        if (zi.2.pnrcum[k] > 0)
    ;            if (@perr@=1)   ;peak
    ;                pnrfac[k] = zi.2.pnrfac[k]
    ;            else            ;offpeak gets remainder, deter if nearly full
    ;                pnrfac[k] = max(0.13, min(1, zi.2.pnrfac[k],
    ;                                (1 - zi.2.pnrcum[k]/zi.1.pnrcap[k])/0.25))
    ;            endif
    ;        else
                pnrfac[k] = 1
    ;        endif
    endloop

Step 39, line 3178, is the same thing on one line with the same expression in
its trailing comment.

The mechanism is a capacity constraint: a lot whose accumulated load is
approaching its coded capacity gets its utility discounted, down to a floor of
0.13. It needs `pnrloads.txt`, which the block's own comment attributes to a
different model ("***Sacmet had*** zdati[2]=pnrloads.txt"). That file is not in
the delivery and nothing in the deck writes it, so the constraint could not run
even if the lines were live.

So the choice this model actually makes is UNCONSTRAINED: capacity decides
which zones are lots and nothing else. `?_pnr.dbf`'s `PNRCAP` column is used
only as the `>= 1` membership test.

**Reproduce as**: a factor of 1.0 per lot, carried as a factor rather than
dropped. `AM Lot List` sets it and `AM Lot Shares` multiplies by it, so
restoring the constraint is a change to one macro rather than a rewrite.

### I-26 -- Six computed quantities in the airport model are never read

**Status**: REPRODUCED | **Priority**: 3 | **Module**: AirportModel.rsc

Collected in one entry because each is the same shape -- a value computed and
then not used -- and none changes a number.

1. **`CostPerMin`**, step 30 line 2384. Computed from the per-mile cost and
   never referenced. The cost that IS used is `AuCost`, built independently
   eighteen lines below.
2. **`wtWaitTime` and `wtXferTime`**, step 30 lines 2388-2389. Set to 1.5 and
   2 and never referenced: the transit utility at line 2416 uses the skim's own
   composite time, and the component terms that would have used these weights
   are commented out at lines 2417-2419. Their sibling `wtWalkTime` is NOT
   inert -- it is added as a bare constant, which is D-18.
3. **`mw[17]`**, step 31 line 2510. The best-only generalized cost,
   `ln(besteu)/(-0.07)`. The output declares `mo=7-16`, so it is computed for
   every origin and discarded. `bestk` beside it IS written, as `parkzone`.
4. **`trips`**, step 37 line 3068. `trips=mi.1.1+mi.1.2`, the same expression
   assigned to `mw[8]` on the line above, and never read.
5. **The van cost sentinel**, step 37 line 2892. `vancost = 999999` above 40
   miles, and the availability test at line 3002 zeroes the van alternative over
   the same bound, so the sentinel never reaches a utility that survives into
   the denominator. Carried because the two tests are written independently and
   an edit to either separates them.
6. **Four of the five cores of `transittrips.airport.mat`**, step 40 lines
   3240-3243. `mw[2]` through `mw[5]` are explicitly set to zero and nothing
   writes them afterwards. They are carried rather than dropped because the
   transit assignment reads this file by core position.

**Reproduce as**: items 1, 2 and 4 are simply absent from the converted code --
there is nothing for an unread scalar to become. Items 3, 5 and 6 ARE carried,
because each could become live from a one-line edit and their absence would
read as a conversion omission.

---

### I-30 -- Pathtype 2 is never read out of the transit trip table

**Status**: INERT | **Priority**: 3 | **Module**: TransitDemand.rsc

Cube step 60 (deck lines 4526-4536) reads the period trip table as a matrix
with `pattern=ijm:v`, in which `pathtype` supplies M, and addresses four
matrix numbers:

```
mw[01] = mi.1.1 + mi.2.@per@     ; pathtype 1 -> allpath
mw[02] = mi.1.3                  ; pathtype 3 -> loc
mw[03] = mi.1.4                  ; pathtype 4 -> lrt
mw[04] = mi.1.5                  ; pathtype 5 -> prem
```

`mi.1.2` is never referenced, so a transit trip carrying pathtype 2 is
silently dropped.

**INERT on the delivered data.** Enumerated on the delivered 2020
`_trip.tsv`: the 100,323 mode-6 trips carry pathtype 3 (55,157), 4 (40,943),
5 (4,202) and 0 (21), and nothing else. No pathtype-2 transit trip exists, so
the missing branch never fires.

Carried rather than treated as a defect because it is a bound, not an error:
DaySim's path-type enumeration has values this deck does not model, and a deck
that reads four of them is making a modelling statement. It becomes a defect
the day a DaySim configuration produces a pathtype-2 transit trip, and the
converted step logs the count it dropped on every run so that would be
visible.

**Where it lives here**: `TD Path Class Cores` in `TransitDemand.rsc` lists
the four (pathtype, core) pairs and nothing else, so a pathtype outside them
lands in no core.

---

### I-31 -- The transit trip tables declare an `id` column the trip file cannot fill

**Status**: INERT | **Priority**: 3 | **Module**: TransitDemand.rsc

Cube step 58, deck lines 4335-4339:

```
fileo reco[1] = transittrips.am4.dbf, fields=id(8.0),otaz(5.0),dtaz(5.0),
                                             pathtype(3.0),am4(7.2)
```

and its four siblings. `id` is assigned nowhere in the block, with or without
the `RO.` prefix, and the input `?_trip.dbf` has no field of that name -- its
own `FILEO RECO` at deck line 4236 begins at `tour_id`, and the `id` column of
`_trip.tsv` is the one column that RECO does not declare. So Cube writes the
column EMPTY on every row of all five files.

The sixth output, `transittrips.all.dbf`, declares `tour_id` instead, which
DOES exist in the input and is copied in by the same-name pass-through. That
column is populated.

Same shape as D-12, `pnrtrips.dbf`'s unassigned `votclass`, and reproduced the
same way: the field is created and never written, so the converted table
carries it as null rather than as a plausible zero.

Nothing reads either column.

---

### I-32 -- The transit roll-up declares two name columns that neither it nor its input can fill

**Status**: INERT | **Priority**: 3 | **Module**: PostProcess.rsc

Cube step 65, deck lines 5028-5030:

```
fileo reco[1] = trans.link.all.dbf, fields=
period,A(6),B(6),MODE(2),OPERATOR,NAME,LONGNAME,SHORTNAME(c4),LINECODE(4),
DIST,TIME,LINKSEQ(6),HEADWAY,STOPA(2),STOPB(2), VOL,ONA,OFFA,ONB,OFFB,
REV_VOL,REV_ONA,REV_OFFA,REV_ONB,REV_OFFB
```

The five per-period copy loops beneath it assign twenty-two of those
twenty-four columns and never `SHORTNAME` or `LINECODE`. Neither name is in
the input either: Bentley's field list for a `LINKO` under `ONOFFS=Y`
(`cube_voyager/public_transport/236_control_statements.md`) is `MODE`,
`OPERATOR`, `NAME`, `LONGNAME`, `DIST`, `TIME`, `LINKSEQ`, `HEADWAY`,
`STOPA`, `STOPB`, `VOL`, `ONA`, `OFFA`, `ONB`, `OFFB` and the five `REV_`
columns -- two names, not four.

So Cube writes both columns EMPTY on all 33,025 rows, and the converted
table's not carrying them costs nothing. Recorded because "the converted file
is missing two of Cube's columns" is otherwise a finding a validation pass
would raise, and the answer is that Cube's two are blank.

`LONGNAME` is the opposite case and is a real omission: it is in the input,
Cube copies it, and the converted route system does not carry it. S-29.

---

### I-33 -- `LogitScale` is inert on this build, measured across a fifty-fold range

**Status**: MEASURED 2026-08-27 | **Priority**: 3 | **Module**: transit pathfinder

`Network.SetPublicPathFinder`'s `Parameters()` accepts `LogitScale`, default
0.1. Nothing in this conversion set it until it was surfaced by
`pf_readback.rsc` as `THETA = 0.1` on all four classes.

It was worth testing because the long-trip `onlyloc` residual is
dispersion-shaped, and a logit scale is a dispersion parameter. The class
documentation disagreed with that reading -- it calls the option "used to
determine which offsets between stops and end-nodes", which is access-link
selection -- so the two readings predicted different things and a sweep could
tell them apart:

| reading | prediction |
|---|---|
| access | the walk terms move, the ride terms do not |
| dispersion | `iwait` and `ivtt` move, and more on long pairs |

### Neither happened

Four cases on `md6` / `onlyloc`, 13,254 reference pairs, every case carrying
the calibrated production configuration (S-37 walk weight 4, access cap 30) so
that `LogitScale` was the only thing varying:

| case | LogitScale | median ratio | p25 | p75 | med ivtt | med iwait | med walk | p90 walk |
|---|---|---|---|---|---|---|---|---|
| ls_base | 0.1 (default) | 0.949 | 0.852 | 0.989 | 9.91 | 7.00 | 11.17 | 22.77 |
| ls002 | 0.02 | 0.949 | 0.852 | 0.989 | 9.91 | 7.00 | 11.17 | 22.77 |
| ls05 | 0.5 | 0.949 | 0.852 | 0.989 | 9.91 | 7.00 | 11.17 | 22.77 |
| ls10 | 1.0 | 0.949 | 0.852 | 0.989 | 9.91 | 7.00 | 11.17 | 22.77 |

**The four extracted skims are BYTE-IDENTICAL**, MD5 `bf1ba617dc50...` on all
four. Not "agree to three decimals" -- the same file. A fifty-fold change in
the parameter produced no change in any cell.

The built `.mtx` sizes differed by 86 bytes between cases, which is what made
the byte-comparison of the EXTRACT worth doing rather than trusting the file
size. Container metadata moved; no value did.

### Why this is recorded rather than dropped

Same class as I-10, and the same trap. A parameter that is accepted, validated
and silently ignored looks exactly like a parameter that is working, and the
next person to meet the long-trip residual will find `LogitScale` in the
readback and reach for it for the same good reason. This entry is what stops
that costing a second afternoon.

The option is now passed EXPLICITLY at its own default in
`src\Utilities.rsc`, so a read-back and the source agree, and so the next
build cannot inherit a different platform default without it showing up.

---

