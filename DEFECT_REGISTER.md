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

### I-04 -- The sixth transit loop pass is a cluster artifact

`loop p=1,6` in the transit chain runs five real periods. `p=6` sets only
`pid=3` with the comment "dummy thread to carry wait4files". It exists
for Cube Cluster synchronization and has no modelling content.

Converts to nothing. The converted loop runs five periods.
