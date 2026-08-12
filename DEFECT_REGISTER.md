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

## D-01 -- RAD to county mapping has unassigned gaps

**Status**: RETIRED | **Priority**: 3 | **Module**: PostProcess.rsc

**Where**: `sacsim23 DayNet vmt_new.s`, lines 19-24. Six range tests map
RAD to county, leaving 37-39, 48-49, 58-69, 83-84 and 97 or above unset.

**Retired: the gap is correct behaviour.** Enumerated the actual RAD
values in `TAZ21RAD07.txt` (2,313 TAZs, 73 distinct RADs). Exactly one
unmapped value occurs: **RAD 97, carrying 28 TAZs**. Those TAZs are
1 through 30 (10 and 14 are absent from the file), and the lowest TAZ
outside RAD 97 is 31.

RAD 97 is therefore the **external station** RAD, and the first internal
zone is 31. Excluding external gateways from county-level VMT summaries
is intentional, not an oversight: a gateway sits on the model boundary
and belongs to no county.

This independently confirms the zone convention found twice elsewhere:
step 19 sums `jloop j=1,30` then writes only `if (i>30)`, and the transit
walk `GENERATE` takes `fromnode=31-2999` as the centroid range.

**Reproduce as**: the six range tests exactly as written, with no else
branch. Adding an `'Unassigned'` catch-all would put external gateways
into the county report, which is worse than the current behaviour.

Minor loose end, not a defect: TAZs 10 and 14 are absent from
`TAZ21RAD07.txt` entirely. Likely retired external stations. Confirm the
network agrees when the file is converted.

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

## Conversion substitutions

Not source defects. Places where the delivery forced a choice, recorded
so the delivery can state them and a future session does not mistake them
for errors.

### S-01 -- 2020 station links borrowed from 2035, filtered

**Status**: DECIDED (D6) | **Module**: transit geography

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

### S-03 -- The route system build, and a misdiagnosis worth recording

**Status**: RESOLVED | **Module**: transit route system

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

### S-04 -- Transit link times stand at free flow, and the networks are unconfigured

**Status**: OPEN | **Module**: transit network

Two limits carried by every `.tnw` this conversion currently builds. Both
are missing INPUTS, not modelling choices, and both close on their own
once the named files exist.

**1. The congested term has no source.** Cube step 11 derives each
period's transit time from the congested times in five assignment output
networks: `vo.h07.net`, `vo.md5.net`, `vo.h15.net`, `vo.ev2.net`,
`vo.n11.net`. **None is in the delivery** -- only the base networks are.
The script itself says they "are result of an assignment-only model run
following main model run", so they are intermediates rather than inputs.

Reproduced as: the whole of step 11's chain, with the congested time
standing at free flow. That is exact rather than approximate under no
congestion, because the chain is

```
am4time = max(fftime, 0.35*fftime + 0.65*li.1.time_1)
```

and substituting `li.1.time_1 = fftime` returns `fftime`. The
`transit_links.csv` speed override and the 15 mph floor for disabled
links are reproduced as coded. Measured on 2020: 235 links take the speed
override and 3,217 take the floor.

**The fix**: when the converted assignment produces the equivalent of
`vo.*.net`, swap the congested term into `tnw2_prepare.rsc`. Nothing else
in the chain changes. Until then transit times are uncongested and every
transit skim built on them is optimistic.

**2. The networks are built but NOT configured, and are transit-only.**
`Network.CreatePublic` and `Network.SetPublicPathFinder` are one
operation split by history. A built network that has not had the
pathfinder run over it sits on platform defaults, and for travel-demand
work all of them are wrong: walk-only trips permitted, **zero centroids
designated** so the path builder routes straight through zones, max cost
999, max transfers 5. Nothing errors, and a skim over such a network
returns numbers.

`IncludeWalkLinks` and `IncludeDriveLinks` are both off for the same
reason. Cube generates its nontransit legs with `GENERATE` statements
governed by `PTsystem.txt` and the `PTfactor` variants, and the fares and
weights the pathfinder needs live in `PTfare.txt`. **None of those is
converted yet** (R2.2's remainder), so any walk or drive filter or
pathfinder setting written today would be invented policy rather than a
conversion.

**Treat the current `.tnw` files as a structural result only.** They
prove the route systems compile into networks with the right routes per
period; they are not a usable supply model and must not be skimmed for
anything anyone will read. The walk speed of 3 mph on `WalkTime` is a
placeholder for the same reason.

**The fix**: convert the PT support files, then add the nontransit legs
and run `Network.SetPublicPathFinder`. Re-apply the pathfinder after
EVERY rebuild -- the settings live in the network file and
`CreatePublic` silently reverts them.

### S-02 -- 73 transit nodes are given synthesized coordinates

**Status**: DECIDED | **Module**: transit geography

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

### I-07 -- A timed-transfer pulse node that exists in no network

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

## Inert mechanisms

Working features whose delivered inputs make them do nothing. **Not
defects, and not to be deleted as dead code.** Convert them or omit them
deliberately, but record the choice.

### I-01 -- `CalculateIXXIFractions.exe` is retired but still shipped

The program, its Delphi source, its control file and a prior print file
all ship in `daysim\`. Nothing invokes it. Step 19 (lines 1542-1574)
computes `worker_ixxifractions.dat` inline instead, as
`min(0.9, ixworkers / P1)`. The control file still references
`c:\temp\sacog\` paths with 2008 vintage filenames.

Convert step 19. Ignore the binary.

### I-02 -- `DaySimController.exe` is never called

Ships in `daysim\software\`. The model shells out to `daysim` directly,
three times. Nothing else.

### I-03 -- Transit modes 14 and 15 are declared but carry no legs

`PTsystem.txt` defines mode 14 `WEGR` (zonal walk egress) and mode 15
`PNRS` (PNR zone to stop access). The documentation states both are "not
used", reserved for a future split of egress and park-and-ride access.
The `GENERATE` statements stamp only modes 12 and 13.

Declaring them in the converted mode table is harmless and keeps the
correspondence with the source. Do not build legs for them.

### I-05 -- Enumerated route sets are written and never read

`routeo[1..4]` in both PT blocks write route sets that nothing consumes:
`ROUTEI` appears zero times in the model. Cube persists route enumeration
so a later run can skip it, but this model always re-enumerates.

Omit the route output. See D-02.

### I-06 -- A transit link is disabled by blanking its A node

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

`loop p=1,6` in the transit chain runs five real periods. `p=6` sets only
`pid=3` with the comment "dummy thread to carry wait4files". It exists
for Cube Cluster synchronization and has no modelling content.

Converts to nothing. The converted loop runs five periods.
