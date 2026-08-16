# Data conversion plan -- Phase 2 proposal

**Nothing in this plan has been executed.** Imports create files and are
side-effectful, so the file list and output locations need confirmation
before anything runs.

---

## Folder layout (D2: independent scenario folders)

Settled 2026-08-12. SACSIM ships self-contained scenario folders and R0.1
proved the scenarios differ only in data plus one constant, so there is
no regionwide master tier to extract from. The standard three-tier scheme
collapses to input and output.

```
converted_model\
  src\                        step macros (.rsc)
  dataprep\                   conversion macros + this plan
  analysis\                   Phase 0 and 1 findings
  scenarios\
    base_2020\                the DaySim seam reference (Phase 3 and 7)
      input\
        networks\             Highway.dbd + companions
        transit\              Routes.rts, PT system files
        tables\               DBFs, CSVs, ASCII inputs
        daysim\               roster, TAZ index, configs, coefficients
      output\                 the run writes only here
    mtp_2035\                 same shape
    mtp_2050\                 same shape
```

A run copies `input` to `output` at the start and mutates only `output`,
so a scenario can be re-run without re-extraction.

## Projection: EPSG:2226

**NAD83 / California zone 2, US survey feet.**

`ImportTPPlus` assumes longitude and latitude unless told otherwise, and
a wrong projection produces silently broken geometry. This one was
determined by evidence rather than assumed: sampled parcel coordinates
round-tripped through EPSG:2226 land across 38.38 to 39.31 N and -120.18
to -121.42 W, which is exactly the six-county SACOG region. A sample:

| TAZ | x | y | Round-trips to |
|---|---|---|---|
| 31 | 6,816,932 | 2,019,507 | 38.7041 N, -121.1055 W (Roseville area) |
| 374 | 7,076,577 | 2,245,427 | 39.3137 N, -120.1799 W (east Placer) |
| 621 | 6,728,010 | 1,901,552 | 38.3822 N, -121.4197 W (south Sacramento) |

Passed to `ImportTPPlus` as a three-element `Projection` entry.

**Worth checking against the prototype.** `sacsim_2020.dbd` stores
geography in internal lon/lat, so its header does not reveal what
projection the import declared. If the prototype imported without one,
its geometry is wrong while its skims may still look plausible, because
skims use link attributes rather than geometry. Not our problem to fix,
but do not use the prototype `.dbd` as evidence of anything.

## Transit deck: the `ONEWAY` trap applies to 2035 and 2050, NOT to 2020

The reference calls the `ONEWAY=N/F` expansion the single highest-value
check after a transit import: Cube expands such a line into both
directions internally, `ImportTPPlus` creates ONE route per `LINE` record
and does not expand it, and the result verifies clean while silently
running half its service.

**The three decks are not coded the same way.** Checking only the 2020
deck would have missed this.

| Deck | `LINE` records | `ONEWAY=T` | `ONEWAY=F` | Routes expected after import |
|---|---|---|---|---|
| `2020_tranline.lin` | 356 | 356 | 0 | **356** |
| `2035_tranline.lin` | 376 | 351 | **25** | **401** (351 + 25 x 2) |
| `2050_tranline.lin` | 399 | 364 | **35** | **434** (364 + 35 x 2) |

So 2020 needs no expansion, while 2035 loses 25 reverse directions and
2050 loses 35 unless the reverses are added after import. Fix it by
rewriting the concatenated `.LIN` before feeding `ImportTPPlus`, per the
reference, rather than patching the route system afterwards.

These counts are hard targets, which matters because
`PARAMETERS SKIPBADLINES=Y` means Cube drops a failed line silently: a
line that fails to build shows up nowhere except a count. This is
substitute 1 from ROADMAP 4.7, and it is the only external supply target
we have.

### Headway slots map to the five transit periods

| Slot | Period | Lines coded |
|---|---|---|
| `HEADWAY=` (unindexed, slot 1) | `am4` | -- |
| `HEADWAY[2]` | `md6` | 199 |
| `HEADWAY[3]` | `pm3` | 258 |
| `HEADWAY[4]` | `ev2` | 165 |
| `HEADWAY[5]` | `ni9` | 101 |

A line with no headway in a slot does not run in that period. `AMTRCC_A`
codes only slots 3 and 4, so it runs in `pm3` and `ev2` only. Preserve
that, do not fill blanks.

`TIMEFAC` is likewise coded per slot: the per-line run-time factor the
documentation describes, covering dwell, acceleration and bus-only lanes.

**Open implementation question for R2.2**: `ImportTPPlus`'s
`[Time Period]` option selects which slot becomes the route system's
primary headway field. Confirm whether the other four slots survive as
route attributes in one import, or whether five imports are needed. Check
after the first import rather than assuming.

---

## Proposed conversions

### Cube `LOOKUP` files -- `tables2_lookup_tables.py` (DONE 2026-08-16)

| Source | Target | Notes |
|---|---|---|
| `<scen>\input\tables\tolls.csv` | `tolls.bin` | 711 rows, 23 named columns, key `TOLLSEG*100 + period` |
| `<scen>\input\tables\transit_lanes.csv` | `transit_lanes.bin` | 27 rows, 5 named columns, key `BUSLANE*100 + period` |

Both are headerless CSV addressed by column NUMBER inside the deck, so the
column names come from the deck's own comments beside each `lookup[n]=1,
result=c` line. 2020 has no `tolls.csv` in the delivery and is skipped, which
the script reports rather than passes over. U-03.

The MISS RULES stay with the reading step, not the table: neither declaration
codes `FAIL=`, so Cube clamps to the extreme row at both ends and returns 0
for an in-range miss.

### Networks -- `ImportTPPlus`

| Source | Target | Notes |
|---|---|---|
| `SACSIM net\inputs\2020_base.net` | `base_2020\input\networks\Highway.dbd` | + `Highway.bin`, `Highway_.bin` |
| `working\...2035\run_folder\2035_base.net` | `mtp_2035\input\networks\Highway.dbd` | |
| `working\...2050\run_folder\2050_base.net` | `mtp_2050\input\networks\Highway.dbd` | |

Preflight each with `GetTPPlusInfo` first: read-only, and its link count
cross-checks our own parse.

### Transit -- REVISED after the 2020 attempt failed

**The original plan here was wrong and has been corrected.** Importing the
route system against `<Y>_base.net` produces a route system with the
correct schema and **zero routes**. Verified 2026-08-12, twice: once with
`[Time Period] = 1` and once with the key omitted entirely, so the option
is not the cause.

Evidence gathered:

- All **4,324** distinct nodes referenced by `2020_tranline.lin` ARE
  present in the imported network. So this is not the documented
  "highway-only `.NET` trap", where the nodes themselves are missing.
- The highway import itself is sound: 22,137 links, 13,757 nodes, 2,315
  zone centroids.
- `Routes.rts` is created with a full attribute schema
  (`RoutesR.DCB` is 1,979 bytes) but all three `.bin` files are 0 bytes.

The nodes exist; the **links between them** do not. Cube never runs PT on
`base.net`. Step 11 assembles `transitbackground.net` first, merging five
sources:

| `linki` | Source |
|---|---|
| 6 | `?_base.net` |
| 7 | `?_transit_links.csv` -- exclusive transit links (light rail track) |
| 8 | `?_station_links.csv` -- walk access to stations on exclusive ROW |
| 9 | `templink.dbf` -- REVERSED direction of every one-way link |
| 10 | `?_pnr.dbf` -- zone to park-and-ride short links |

Light rail runs on track that only exists in `transit_links.csv`, so a
route traversing it has no link to follow in the base geography.

**Corrected sequence**, which also matches what the model actually does:

1. Import the highway network (done).
2. Build the transit background **geography**: copy the highway `.dbd`,
   then add the links from `transit_links.csv`, `station_links.csv`, the
   PNR connectors, and the reversed one-ways. Preserve existing link IDs.
3. Build the route system against THAT geography.

This is not a workaround. The route system belongs on the geography the
transit chain runs on, and building it on `base.net` would have been
wrong even if it had produced routes.

### Building the transit background geography -- what it costs

Measured 2026-08-12 against the imported 2020 network.

**Node creation is unavoidable, and it is not an artifact of D6.**
`2020_transit_links.csv` alone references **73 nodes that `base.net` does
not contain**. This is inherent to the model's design: Cube's step 11
uses `merge record=true`, and a Cube network tolerates topological nodes
with no coordinates. TransCAD is a GIS, so those nodes need geometry.

Both imports of `base.net` agree on the node count, so this is a property
of the source and not of our import: the prototype's node table is
398,953 bytes at 29 bytes per record and ours is 385,196 at 28, and both
divide to exactly **13,757** nodes.

**D6 resolves better than expected.** `2020_transit_links.csv` and
`2035_transit_links.csv` are **byte-identical** (md5
`d723543bc85e1754...`), so the light rail alignment does not change
between the two years. That is strong support for borrowing the 2035
station links.

**Refined D6 rule**: keep only the station links whose BOTH endpoints
already exist in the 2020 network, and drop the rest. That keeps **384 of
493** records (78%), serving 238 of 291 station nodes, and it introduces
**zero** 2035-only stations into a 2020 network. Cleanly defensible: we
keep walk access for stations that exist in 2020 and invent nothing.

Under that rule the node arithmetic is entirely tractable:

| | |
|---|---|
| New nodes required | **73**, all from 2020's own transit links |
| Directly adjacent to an existing node | 17 |
| Placeable by chaining along coded link distances | **73 of 73** |
| Fully isolated (unplaceable) | **0** |

The chains run out to 14 hops, which is the shape of a linear rail
alignment extending from an anchor point.

**The geometry is representational, and that needs care.**
`transit_links.csv` carries an explicit `DIST` and `SPEED` per link, and
Cube uses those coded values rather than geometric length. So synthesized
coordinates do not change model behaviour PROVIDED the converted link
`Length` is populated from the coded `DIST` and never recomputed from
geometry. If TransCAD's pathfinder or route system falls back on
geometric length anywhere, synthesized coordinates would leak into
results. **Verify that explicitly after the build, and register the
synthesis either way.**

### Corrected build sequence

1. Copy `Highway.dbd` to `TransitGeo.dbd`.
2. Create the 73 nodes, placed by chaining along the alignment from
   existing anchors using coded link distances.
3. Add the link sets: 235 transit links, 384 station links (the D6
   subset), the PNR connectors, and the reversed one-ways.
4. Populate `Length` from coded `DIST`, not from geometry.
5. Build the route system against `TransitGeo.dbd`. Target 356 routes.

Use the full `tranline.lin`, **not** `tranlinesmall.lin`. The Cube script
reads `?_tranline.lin`.

**For 2035 and 2050, expand the `ONEWAY=F` records before importing.**
Write the expanded deck into `input\transit\` as a derived file so the
import consumes a deck whose `LINE` count already equals the target route
count. 2020 needs no expansion.

The PT system files (`PTsystem.txt`, the four `PTfactor.*.txt`,
`PTfare.txt`) are copied as-is into `input\transit\`. They are Cube
control files with no TransCAD equivalent; the transit steps parse them.

### Tables -- copy or import to `.bin`

Straight copies into `input\tables\`: `tolls.csv`, `RAD_UserFee.csv`,
`transit_lanes.csv`, `TAZ21RAD07.txt`, `todfactors*.txt`, `sacfftpp.txt`,
`airportmc.txt`, `airporthbtg.txt`, `workpa.txt`, `tazsumdata_15.txt`,
`tazhhsums.txt`, `<Y>_transit_links.csv`, `<Y>_station_links.csv`.

Read directly, no conversion needed: `TAZ21.dbf`, `<Y>_PNR.dbf`,
`<Y>_ixxi.dbf`, `<Y>_thru.dbf`, `airportsurvey.dbf`. TransCAD reads
`.dbf`. Convert to `.bin` later only if profiling shows it matters.

DaySim inputs copied into `input\daysim\`: `sacsim_roster_mat.csv`,
`sacog_roster.combinations.csv`, `sacog_taz_indexes.dat`,
`p_r_Nodes.dat`, `config.sacsim.*.properties`, the 24 `.F12` coefficient
files, `<Y>_raw_parcel`, `<Y>_raw_household.txt`, `<Y>_raw_person.txt`.

### Matrices -- NONE

R1.4 established that every delivered matrix is prototype output, not
model input. `ConvertTPPlusMatrix` is not called anywhere in this plan.
If that turns out to be wrong, the evidence is in
`analysis\DATA_INVENTORY.md` and the grep counts are reproducible.

### The D6 substitution

`base_2020` has no `station_links.csv`, `ixxi.dbf`, `thru.dbf` or
scenario `tolls.csv`. Per D6:

1. Import the 2020 network first.
2. Check what fraction of the nodes named in `2035_station_links.csv`
   exist in it.
3. If coverage is high, copy the 2035 file into `base_2020\input\tables\`
   and register the substitution in `DEFECT_REGISTER.md`.
4. Leave `ixxi` and `thru` absent. The 2020 scenario runs the DaySim seam
   proof, not the full model. The full run happens on 2035.

---

## Order of operations

1. `GetTPPlusInfo` preflight on all three networks and their line decks.
   Read-only, no side effects. Confirms each pair is a transit route
   network and gives link and node counts to check against.
2. Import the 2020 highway network plus route system. No deck expansion
   needed for 2020.
3. Verify: **356 routes**, node and link counts against the preflight,
   TAZ centroids present, and the TAZ-10 and TAZ-14 absences from D-01.
4. Run the D6 station-node coverage check.
5. Expand the `ONEWAY=F` records in the 2035 and 2050 decks, then import
   both on the same pattern. Verify **401** and **434** routes.
6. Copy the table and DaySim inputs.
7. Verify field names against `ARGS_REGISTRY.md` and zone numbering
   against `sacog_taz_indexes.dat`.

Steps 2 onward create files. Step 1 does not.
