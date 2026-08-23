# Semantic review -- Initialization.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 100-620 (steps 0 through 7)
Reviewed 2026-08-23. Register ids already covering this file: D-08, I-11, I-12,
I-13, S-14 (retired), S-15, S-16, S-21, U-01, U-02, U-03, U-04, U-05, U-06,
U-12, U-14.

## Verdict

**0 ERRORs, 2 WARNINGs, 7 NOTEs.** The file reproduces its eight Cube blocks
faithfully. Every formula, coefficient, membership test, conditional and
accumulator in lines 100-620 was walked against the macro that carries it, and
nothing drops a term, swaps a sign, reorders an accumulation where order
matters, or corrects a source defect in the logic.

Four things were checked hardest, because they are where this step could fail
silently, and all four hold:

- **The two `LOOKUP` miss rules are not merely documented, they are
  unreachable.** Neither `tolls.csv` nor `transit_lanes.csv` codes `FAIL=`, so
  Cube clamps to the extreme row below the lowest key and above the highest,
  and returns 0 for an in-range miss. Measured over all three delivered
  networks: `AB TOLLID` and `AB GPID` take 79 distinct values in 1..79 and
  nothing outside; `BA TOLLID` and `BA GPID` are empty on all 22,137 / 22,147 /
  22,147 links; `BUSLANE` takes only 1 and 3 (2020 codes none at all). Every
  key the network can generate is present in the table, in both directions, so
  neither the clamp nor the in-range-zero path can fire. The macros' loops run
  over the rows that EXIST and select links by segment, which reproduces the
  in-range-zero case exactly by construction: a link whose key has no row is
  never touched, its tolls stay at the blanket zero and its lane count stays
  unadjusted, which is what `0 * DISTANCE / len` and `LANES + 0` give.
- **The four membership tests in range are correct.** Lines 190, 192, 199 and
  474 are the four entries `INCLUSIVE_RANGES.md` lists for this span, and all
  four are explicit `or` chains in the macro. A re-sweep of lines 100-620 found
  no fifth.
- **Step 3's 97-value positional literal was decoded field by field and the
  name-based rewrite matches it exactly.** 5 explicit values + 97 literal = 102
  columns; literal item 1 lands on `lutype_p`; the six `0.01` items land on
  exactly the six `dist_*` columns (73-78); the 24 trailing `1` items land on
  exactly the 24 `Circ_*` columns (79-102). The macro's rule -- `lutype_p` 1,
  `dist_*` 0.01, `Circ_*` 1, everything else 0 -- is the same row.
- **The tolled-lane arithmetic reproduces the source's asymmetry.** `R_AM` and
  `R_PM` are floored at zero on the toll side and ceilinged at zero on the
  general-purpose side; `S_AM` and `S_PM` are added to the toll side raw and
  never removed from the twin; `A_AM` and `A_PM` are added to the toll side raw
  and removed from the twin only when positive. All four rules survive.

The two warnings are both about an intermediate file's PRECISION rather than
about its logic. Cube writes `tollseg_length.csv` with the `PRINT` default
format, which is `10.2`, and then divides every apportioned toll by the
two-decimal value it reads back; the conversion carries the full-precision
number end to end. And `I-11`'s "both branches written" is not true of the
code: only the step-0 branch is carried.

The seven notes are documentation and dead-code observations, plus three
precision routes that are exact on the delivered data and would not be on other
data.

## Block-by-block

### 100-150 -- `PGM=HWYNET`, `MSG='step 0 Calculate toll segment length'` -> `Init Toll Segment Length`

**What the Cube block computes.** Two 200-slot zero-filled arrays. In
`PHASE=LINKMERGE`, for every link record, an inner loop over segment 1..200
adds `li.1.distance` into `tseg_length[s]` when `s` equals the link's `TOLLID`
and into `nseg_length[s]` when `s` equals its `GPID`, and tracks the highest
`TOLLID` seen in `_numseg`. A Cube network stores one record per direction of
travel, so a two-way link that codes a `TOLLID` on both of its records
contributes its distance twice. In `PHASE=SUMMARY`, a second loop over 1..200
skips any segment with zero tolled length, computes `absDiffLen` against the
general-purpose twin, replaces the tolled length with the twin's when
`AllLaneToll > 0` (which forces `absDiffLen` to zero), `exit`s the program when
`absDiffLen > 0.25`, and otherwise prints `_segment, tseg_length, nseg_length`
as one CSV row. `_numseg` is logged under the `network` prefix and read by
nothing (line 152 is the only reference and it is commented out).

**What the macro does.** Lines 432-519. Zero-fills two 200-slot `dim` arrays
explicitly, because a GISDK `dim` is null-filled where Cube's `ARRAY` is
zero-filled and the sums add into it. Aggregates `AB_DISTANCE` by `AB_TOLLID`,
`BA_DISTANCE` by `BA_TOLLID`, and the same pair by `GPID`, and adds the four
group sums into the arrays, skipping null keys and keys outside 1..200. Then
the same summary loop, the same `AllLaneToll` replacement, the same 0.25 gap
test as a `Throw`, and a three-column table export.

**Agree.** The AB/BA pair is the correct expansion of Cube's per-direction
record, and the loop bound is reproduced: Cube's `_numseg` update sits inside
`loop _segment=1,200`, so a `TOLLID` above 200 never reaches it, and the macro
skips the same ids. The `AllLaneToll` ordering matches -- Cube computes
`absDiffLen`, then replaces and recomputes; the macro replaces and then
computes, which is the same zero.

Measured against the 2035 output: 79 segments, `TOLL_LEN` 1.289 to 13.413
miles, and the largest toll-versus-twin gap is 0.116 miles, so the 0.25 test
never fires on any delivered network. See F1 for the two-decimal write and F5
for `exit` versus `Throw`.

### 170-345 -- `PGM=NETWORK`, `MSG='step 1 Initialize network'` -> `Init Base Fields`, `Init Network Fields`, `Init Highway Networks`

**What the Cube block computes**, once per period `p` = 1..9:

1. `v_1 = 0` and `vt_1 = 0`, two bare-name assignments that create output link
   fields the assignment program later loads into.
2. `spdcurv` = 1 for `capclass` in {1,6,8,9,16,18,26,36,40,46,51,56}, 2 for
   {2,22,24}, otherwise 3; then overridden to 0, with `time_1 = 9999`, when
   `capclass` is in {0,7,99,61} or `speed` is 0. Otherwise
   `time_1 = 60 * distance / li.1.speed`.
3. On `p` in {4,8,9} -- `md5`, `ev2`, `n11` -- `USECLASS` 2 or 3, and any
   `capclass` 8 link carrying a `TOLLID`, become `USECLASS` 4.
4. With `_fac_index = TOLLID*100+p`: when `TOLLID > 0 && GPID = 0` (or
   `AllLaneToll > 0 && TOLLID > 0`), the four segment tolls are apportioned by
   length share, `TOLLDA = tolls(4,idx) * DISTANCE / tollseg_length(2,TOLLID)`
   and likewise for `S2`, `S3`, `CV`; the four minimum and four maximum tolls
   are copied unchanged; and `LANES` gains `max(0,R_AM) + max(0,R_PM) + S_AM +
   S_PM + A_AM + A_PM`.
5. With `_fac_index = GPID*100+p`: when `GPID > 0`, `LANES` gains
   `min(0,R_AM) + min(0,R_PM) - max(0,A_AM) - max(0,A_PM)`.
6. When `BUSLANE > 0`, `LANES` loses `transit_lanes(4, BUSLANE*100+p)` --
   column 5, `gp_lanes_taken` -- and `BUSLANE` is cleared to 0 when
   `transit_lanes(3, ...)` -- column 4, `trn_lane_cnt` -- is zero.
7. `log var=_zones`.

**What the macros do.** The period-invariant half is `Init Base Fields`
(299-368) plus `Init Derive Direction` (379-412): space-free twins of ten
imported columns, then `SPDCURV`, `FFTIME` and `SKIMDIST` per direction.
`Init Network Fields` (544-648) declares the whole per-period schema in ONE
`AddFields` and then, per period and direction, copies `USECLASS`, `LANES`,
`BUSLANE`, sets `TIME` to `FFTIME`, applies the off-peak `USECLASS` rule,
zeroes the twelve toll fields, and hands off to `Init Apply Tolls` (681-763)
and `Init Apply Bus Lanes` (771-810). `Init Highway Networks` (826-899) builds
the nine `.net` from the one layer, which is U-01.

**Agree, on every one of the seven.** The `capclass` lists are transcribed
member for member. The `dead` test is `capclass in {0,7,99,61} or nz(speed)=0`,
which is Cube line 199 exactly and correctly does NOT include the
`distance = 0` term that belongs to step 4's exclusion. The division guard on
line 403 substitutes speed 1 only on rows the conditional then discards, so it
changes no result. `p = 4 or p = 8 or p = 9` indexes `Args.periods` =
`{h07,h08,h09,md5,h15,h16,h17,ev2,n11}`, so the off-peak trio is right.

Three details worth recording as verified rather than assumed:

- **Blanket-zeroing the twelve toll fields is faithful, not a change.** Cube
  assigns `TOLLDA` and its eleven siblings only inside the branch, and the base
  network carries no such columns (checked field for field against
  `Highway.bin`: `AB TOLLID`, `AB GPID`, `AB USECLASS`, `AB LANES`,
  `AB BUSLANE` are all there, and no toll AMOUNT column is). A bare-name
  assignment inside the branch therefore creates a NEW output field that
  defaults to zero on every link the branch skipped, which is what line 637
  writes.
- **The toll table's column mapping is right.** Cube's `lookup[n]=1, result=m`
  chain makes `tolls(4,)` column 6 and `tolls(21,)` column 23; the script's own
  header comment at line 178 disagrees with its own `LOOKUP` statements and is
  stale. `tolls.bin` follows the `LOOKUP`, verified against row 1 of
  `tolls.csv` value by value. `transit_lanes(3,)` is `TRN_LANES` and
  `transit_lanes(4,)` is `GP_TAKEN`, which is what lines 786-787 read.
- **Reading a field after `SelectByQuery` returns the SELECTION.** Both toll
  macros depend on it: they select `PERIOD = p`, then read `TOLLSEG` and the
  toll columns as 79-row vectors aligned to each other. Confirmed against the
  Table class reference ("Active sets are used when getting/setting data
  vectors"). If it returned the whole table instead, every segment would be
  written nine times with period 9's values last, so this was worth settling.

Not carried: `v_1` and `vt_1`. The header's justification holds -- every read
of `AB_<per>_VOL` and `AB_<per>_PREVVOL` in `HighwayAssignment.rsc` goes
through `nz()` (lines 425-426, 873-880), so a null accumulator IS the zero seed
Cube writes here.

See F2 for `I-11`, F4 for the unused `excluded` argument, and N3 for the
`Init Base Fields` / `Init Network Fields` presence-filter difference.

### 348-396 -- `PGM=MATRIX`, `MSG='step 2 Initialize successive-average vehicle trips matrices'` -> `Init MSA Matrices`

**What the Cube block computes.** `zones = @network._zones@`, one output file
per period with `mo=1-24`, and 24 statements setting `mw[01]` through `mw[24]`
to zero. Each is prefixed by a `@tolls.code<n>@` substitution token; with
`tolls.ntc = 3` at line 59, `code1` through `code3` expand to a space and
`code4`/`code5` to a semicolon, so `mw[25]` through `mw[40]` are commented out
and exactly 24 live zero cores are written.

**What the macro does.** Lines 913-951. Fifteen named cores -- `da1, s21, s31,
c21, c31, da2, ...` -- all zero, one file per period, dimensioned on the
centroid ids.

**Agree, by U-02.** Cores 16 through 24 are read by nothing; step 47 reads
`mi.3.01` through `mi.3.15` and writes those fifteen names straight back. The
dropped nine were zeros. The zone dimension matches: centroids are 1..2315
contiguous in all three scenarios (measured off the node table), so
`Model Zone IDs` and Cube's `_zones` are the same 2,315 rows in the same order.

One thing for whoever reviews step 47 rather than this block: the `MATO` here
codes no `DEC=`, and Bentley's documented default is "integer with 2 implied
decimal places". Step 2 writes zeros, so this block is exact either way, but
the same file is rewritten with real vehicle trips at line 3484.

### 404-450 -- `PGM=MATRIX`, `MSG='step 3 Prepare park-and-ride data from raw file'` -> `Init Park And Ride Data`

**What the Cube block computes.** Every raw parcel record is printed verbatim
to `?_raw_parcel_pnr.txt` (the header row included -- `fields=1` selects which
field becomes `NFIELD[1]`, it does not declare a header, so record 1 is copied
like any other and contributes `val('parcelid') = 0` to the running maximum).
`pno` ends at the highest parcel id. Then, for each PNR record with
`pnr_node > 0 && zone > 0 && pnrcap > 0`: one synthetic parcel row of
`pno+1, x, y, 20*pnrcap, zone` followed by a 97-value literal; one
`p_r_nodes.dat` row of `recno, zone, x, y, pnrcap, prkcost`; and one
`p_r_lookup.dat` row of `recno, zone, pnrcap, pno, sta_node`. The lot's id is
its RECORD NUMBER among the usable lots, not its network node.

**What the macro does.** Lines 1048-1285. Same filter, same numbering, same
three files, with the appended parcel row built BY FIELD NAME (S-16) and a hard
assertion that the schema resolves to 102 columns.

**Agree.** The literal was decoded and matched position for position (see the
verdict). The format questions were settled against Bentley's numeric print
format page rather than by eye: "the program sets `d` to 0 if the format begins
with `w` and you do not specify `d`", so `form=(12SL)`, `form='12L'` and
`form='12'` all print ZERO decimals. The macro's `r2i(Round(x,0))` on the
coordinates and on `20*pnrcap` is therefore faithful, not a repair, and the
unrounded `p_r_lookup.dat` values are equally faithful because all five of its
columns come from `N(10,0)` DBF fields and are already integers.

D-08's added header line on `p_r_nodes.dat` is the one deliberate correction,
fully registered with its magnitude (one lot, the first usable record).

### 462-494 -- `PGM=HIGHWAY`, `MSG='step 4 Highway distance skim'` -> `Init Distance Skim`

**What the Cube block computes.** `EXCLUDEGRP=1` over links with `capclass` in
{0,7,99,61}, or `speed = 0`, or `distance = 0`; a `PATHLOAD` on `li.distance`
with `noaccess=0`; then per origin `iz1 = lowest(1,1,0.005,10000) * 0.5` written
onto the diagonal. The output matrix carries `dec=4`.

**What the macro does.** Lines 967-1016. Minimizes `SkimDist`, which is the
coded distance or 999999 in the direction Cube would have excluded (S-15),
zeroes every cell at or above 100000, then `Distribution.Intrazonal` with
`Neighbors 1`, `Factor 0.5`, `MinimumValue 0.005`, `MaximumValue 10000`,
`OperationType Replace`.

**Agree, and the intrazonal is exact rather than substituted.** The class
reference is explicit that `MinimumValue` means "only consider values above the
minimum" and `MaximumValue` "only consider values below the maximum", so
`Neighbors 1` + the two bounds + `Factor 0.5` IS `lowest(1,1,0.005,10000)*0.5`.
S-14, which registered a substitution here, is already RETIRED on that finding.
The ORDER matches too: Cube's `noaccess=0` has already put zeros in the row
when `lowest` runs, and the macro zeroes before the fill. The zeros are below
the 0.005 floor in both, so neither can become a zone's own intrazonal.

`Args.IntrazonalFloor` = 0.005 and `Args.IntrazonalCeiling` = 10000 in
`sacsim23.parameters`, so Cube's two constants reach the code intact. See N4
for `dec=4`.

### 500-503 -- `PGM=NETWORK`, `MSG='step 5 get zones from network'` -> folded into `Model Zone IDs`

A token run whose only content is `log var=_zones`. U-06. `Model Zone IDs`
returns the sorted centroid ids, which is the same quantity; measured at 2,315,
contiguous from 1, in all three scenarios.

### 507-540 -- `PGM=MATRIX`, `MSG='step 6 Compile zonal housing and employment'` -> `Init Zonal Households`

**What the Cube block computes.** Header-row field-position discovery for
`hhtaz`, `hhsize`, `hhwkrs`, `hhexpfac`, then three accumulators keyed on
`hhtaz`: `zhhs += hhexpfac`, `zwkrs += hhexpfac*hhwkrs`, `zpop +=
hhexpfac*hhsize`. At end of file it prints one row for EVERY zone 1.._zones,
`form=12.2`, so a zone with no households gets zeros rather than no row.

**What the macro does.** Lines 1303-1346. The same three weighted columns
computed on an exported working table, aggregated by `hhtaz`, then framed onto
the full centroid list by `Model Frame By Zone` so that empty zones come back
as zeros.

**Agree.** All three weights match term for term. The full-zone frame is the
right reading of Cube's `loop hhtaz=1,@network._zones@`, and it is exact here
because the centroids are contiguous 1..2315. No household in the delivered
file falls outside 31..2315, so the two ends of the frame behave identically.
U-04 turns the fixed-width intermediate into a named table; see N1 for what
that does and does not cost.

### 544-620 -- `PGM=MATRIX`, `MSG='step 7 Compile zonal employment'` -> `Init Zonal Employment`

**What the Cube block computes.** Thirteen accumulators keyed on `taz_p`, plus
a `ZDATI` pass-through of step 6's `tothh`, `wkrs`, `pop` read by COLUMN
POSITION. The output is 17 columns in the order zone, `tothh`, `wkrs`, the
thirteen parcel sums, and `pop` LAST.

**What the macro does.** Lines 1353-1406. One `Aggregate` over the thirteen
fields, the same frame-by-zone treatment, and the column order set out
explicitly with `POP` written after the loop.

**Agree, including the order.** `Init Sum Field Name` strips the `_p` suffix,
which is U-04's documented rename. All 830,280 parcel rows carry a `taz_p` in
31..2315, so nothing falls outside the frame.

## Findings

### F1 [WARNING] Cube's toll apportionment divides by a TWO-DECIMAL segment length; the conversion divides by the full-precision one

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 139, and line 258 which reads it back):

```
	   PRINT CSV=T LIST=_segment, tseg_length[_segment] , nseg_length[_segment] PRINTO=1
```

```
			TOLLDA = tolls(4, _fac_index)*DISTANCE/tollseg_length(2,TOLLID)
```

**GISDK** (`Initialization.rsc` lines 506-514, and 662, and 735):

```gisdk
        {FieldName: "TOLL_LEN", Type: "Real", Decimals: 5, Description: "Total length of the tolled links, miles"},
```

```gisdk
        seg_len[r2i(v_seg[i])] = v_len[i]
```

```gisdk
                    lyr.(d + "_" + per + "_" + toll_names[c]) = v_toll[c][i] * dist / length_here
```

**What differs**: the `PRINT` at line 139 codes no `FORM`. Bentley's
`FORM` entry is explicit -- "Default value is 10.2" -- and `CSV=T` is
documented as doing nothing but inserting commas between the LIST items, so the
segment length written to `tollseg_length.csv` carries TWO decimal places. The
documentation's own CSV example gives every item an explicit format
(`MW[1](8.4L)`) precisely because the default would otherwise apply. Step 1
then divides by that two-decimal value on every priced link, in every period.

The conversion writes `TOLL_LEN` as a full-precision double, reads it back at
full precision, and divides by it. Nothing rounds.

**What it costs**: measured on `mtp_2035`'s own `tollseg_length.bin`, 79
segments. The relative difference between the exact length and its two-decimal
form is a median of 5.48e-4, a mean of 6.96e-4, a 90th percentile of 1.40e-3
and a maximum of 2.63e-3, and 21 of the 79 segments are above 1e-3. The worst
is segment 55, 1.57585 miles written as 1.58.

That factor multiplies `TOLLDA`, `TOLLS2`, `TOLLS3` and `TOLLCV` on every one
of the 598 tolled links, in all nine periods, in all three scenarios, and it is
one-directional per segment rather than noise. It also changes a property of
the source that is otherwise easy to assume: in Cube the apportioned tolls do
NOT sum to the segment toll, because the numerator sums to the exact length
while the denominator is the rounded one. In the conversion they do sum. The
tolls are also the starting point the toll optimizer moves from, so the
difference propagates rather than staying local.

**Registered?**: no. `ARGS_REGISTRY.md` calls `TollSegLength` "U-03 class", but
U-03 covers `tolls.csv` and `transit_lanes.csv`, which are dataprep inputs, and
says nothing about the format of the file step 0 WRITES. No `D-*`, `S-*` or
`U-*` entry mentions the `PRINT` default format.

**Suggested fix**: round `TOLL_LEN` to two decimals where it is written
(`Init Toll Segment Length` line 512 is the one place), so both the exported
table and every reader of it carry Cube's value. That is one call and it
changes nothing else. If the owner prefers to keep full precision as an
improvement, it needs an `S-*` entry with the magnitude above, because it will
otherwise surface in Phase 7 as an unexplained residual on priced corridors.

One caveat, stated because it is the only thing that could overturn this: the
two-decimal claim rests on Bentley's documented `FORM` default, not on a
Cube-produced `tollseg_length.csv`. The delivery contains no sample of that
file, so it cannot be confirmed against data. A single Cube run of step 0 would
settle it either way.

### F2 [WARNING] I-11 says both `AllLaneToll` branches are written; only the step-0 branch is

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 256):

```
		IF ((TOLLID > 0 && GPID = 0) | (@AllLaneToll@ > 0 && TOLLID > 0))
```

**GISDK** (`Initialization.rsc` lines 726-727):

```gisdk
            n = lyr.SelectByQuery({SetName: "tolled",
                Filter: "[" + d + "_TOLLID] = " + String(seg) + " and nz([" + d + "_GPID]) = 0"})
```

**What differs**: the second half of Cube's disjunction has no counterpart in
the filter. `Args.AllLaneToll` is read once, in `Init Toll Segment Length` line
477, and never again. The register says otherwise:

> **Converted as**: `Args.AllLaneToll`, defaulting to 0, with both branches
> written.

**What it costs**: nothing today, twice over. `AllLaneToll` is 0 in both
delivered scripts and is a script constant no data file can change; and the two
branches select the same links regardless, because no link in any of the three
networks carries a nonzero `TOLLID` and a nonzero `GPID` at once (measured:
0 links of 22,137 / 22,147 / 22,147).

What it costs is the switch the register promises. Setting
`Args.AllLaneToll = 1` today changes step 0 -- every toll segment's length
becomes its twin's -- while step 1 keeps the narrow branch, which is a state
the source cannot produce.

**Registered?**: I-11, and I-11's description of the conversion is wrong.

**Suggested fix**: either add `or " + String(all_lane_toll) + " > 0` to the
tolled filter and pass `Args.AllLaneToll` into `Init Apply Tolls`, or amend
I-11 to say that only the step-0 branch is carried and that the step-1 branch
is provably redundant on all three delivered networks. Both are defensible; the
register must match whichever is chosen.

### N1 [NOTE] U-04's "same values" is true of the delivered data, not of the mechanism

Cube writes `tazhhsums.txt` and `tazsumdata_15.txt` with `form=12.2` (lines 536
and 603), and step 7 reads the first back through `zdati[1]`, so both files
carry TWO decimal places inside Cube. U-04 replaces them with named tables at
full precision and states "Same values", and `UPGRADES.md` is defined as
changes that cannot alter a number.

Measured on the 2035 delivery, U-04's claim holds exactly: every `hhexpfac` in
`2035_raw_household.txt` is 1.0 and every `hhsize` and `hhwkrs` is an integer,
so `TOTHH`, `WKRS` and `POP` are whole numbers on all 2,144 populated zones;
and all thirteen parcel sums are whole numbers on every zone that has any. The
maximum relative difference from two-decimal rounding is exactly 0.0 on all
sixteen columns.

So no change is needed. It is worth recording that the equivalence is a
property of the DATA, not of the conversion: a household file with fractional
expansion factors, or a parcel file with fractional employment, would make
U-04's claim false by up to 0.005 per zone per field, and every consumer of
`tazsumdata_15` (External, Airport, Auxiliary Demand) would inherit it.

### N2 [NOTE] The `Init Apply Tolls` throw message misstates Cube's miss rule

`Initialization.rsc` lines 696-698:

```gisdk
        then Throw("Init Apply Tolls: the toll table has no rows for period " +
                   String(p) + ". Cube would clamp to the nearest coded period.")
```

Cube would not clamp there. With 79 segments coded for the other periods, a key
`seg*100+p` for a missing period falls BETWEEN coded keys, which is "not found
in any range" and returns `FAIL[3]`, whose default is 0. Only a key below the
lowest (101) or above the highest (7909) clamps, and the throw at lines 716-720
describes that case correctly. The file's own header at lines 538-542 states
the rule correctly too. Message text only; the macro throws either way, so no
number moves.

### N3 [NOTE] Two different tests for "this direction exists", and they agree only because the data makes them

`Init Base Fields` line 365 scopes the BA derivation with
`"[BA_DISTANCE] <> null or [BA_CAPCLASS] <> null"`; `Init Network Fields` line
622 scopes the BA per-period writes with `"[" + d + "_DISTANCE] <> null"`
alone. A link with a BA capclass but no BA distance would get `SPDCURV`,
`FFTIME` and `SKIMDIST` and no `TIME`, `LANES` or `USECLASS`, which would reach
`Network.Create` as a half-populated direction.

Measured on all three networks: `BA DISTANCE` is null on exactly the same links
as `BA CAPCLASS` (4,412 of 22,147 on 2035), with zero disagreements in either
direction. Inert. Worth one line so the next reader does not have to measure it
again.

### N4 [NOTE] Cube writes the distance skim with `DEC=4`; the conversion writes full float

Line 466 codes `MATO="skim.auto.distance.mat", MO=1,dec=4`, and Bentley's
`MATO DEC` entry says a numeric value means "the output matrix cells are to be
integerized with that many decimal places preserved". So Cube's stored distance
skim carries 0.0001-mile precision and ours carries float32.

Bounded at 5e-5 miles per cell against a matrix whose longest surviving path is
162.5 miles, so it is below any threshold anything downstream tests. The
intrazonal fill is unaffected in both: Cube's `lowest` runs on the in-memory
double before the `MATO` rounding, exactly as ours runs before the write.

### N5 [NOTE] `Init Derive Direction` takes an `excluded` argument it never reads

`Init Base Fields` lines 358-365 build `excluded_ab` and `excluded_ba` as query
strings and pass them in; `Init Derive Direction` recomputes the condition
inline at line 392 as `dead` and never touches the parameter. The two are not
the same expression -- `excluded_*` carries `nz([_DISTANCE]) = 0` and `dead`
does not -- and `dead` is the one that matches Cube line 199, with the distance
term added separately on the `SKIMDIST` line 408 where it belongs (Cube line
474). So the RESULT is correct and the dead strings are only dead. Recording it
because leaving a second, subtly different copy of a condition beside the live
one is how the wrong one eventually gets used.

### N6 [NOTE] Step 0's `exit` becomes a `Throw`, and the check has never fired

Cube line 137, `if(absDiffLen > 0.25) exit`, carries the source's own comment
"add an error message here". Bentley documents `EXIT` as "terminates the
program", which for a `RUN PGM` block is that block rather than the script, and
whether the surrounding `.s` would continue with a partially written
`tollseg_length.csv` is not settled by the documentation. The macro throws, and
throws BEFORE writing anything rather than after writing the segments already
processed.

Inert on delivered data: the largest toll-versus-twin gap is 0.116 miles on
2035, less than half the threshold. Recorded rather than reported because the
divergence is in the failure path only.

### N7 [NOTE] Two small documentation gaps

`ARGS_REGISTRY.md`'s Initialization section does not list
`Args.IntrazonalFloor` or `Args.IntrazonalCeiling`, although the macro reads
both (lines 1010-1011) and both are declared in `sacsim23.parameters` at 0.005
and 10000. Every other Args name this file uses was checked against the
parameters file and all 34 resolve.

Step 4's `DistributeIntraStep processid='sacsimsub', ProcessList=1-3,
mingroupsize=400` (line 471) has no register entry. It is Cube Cluster
parallelism and changes no number, and I-04 covers the transit loop's cluster
artifact but nothing covers the `DistributeIntraStep` family. One inert-mechanism
entry would close it for the whole deck rather than for this block.

## What was checked and found clean

Recorded so the next reviewer does not repeat it.

- **The two `if v = null` traps.** Every `= null` test in the file is against
  an array (`GetDirectoryInfo`, `GetFileInfo`), a scalar element of a vector
  (lines 458, 1190), or a scalar Args value. No vector reaches an `if`.
- **`AddFields`.** `Init Network Fields` correctly builds its 666-field
  per-period schema in one call, as its own comment requires. `Init Base
  Fields` makes a separate earlier call on the same database through a
  different Table object; the completed 2035 run is the evidence that its
  values survive -- `AB_FFTIME` and `AB_SKIMDIST` feed the distance skim and
  the delay function, both of which produced sane results.
- **Constants (R6.1) for lines 100-620.** Every hardcoded number in the range
  appears in the macro or in `sacsim23.parameters`: the 200-slot array bound,
  the 0.25 gap, all three `capclass` lists, `spdcurv` 0/1/2/3, 9999, the 60
  minutes, periods 4/8/9, `USECLASS` 2/3/4, `CAPCLASS` 8, the three `*100+p`
  key formulas, the `LOOKUP` result columns 3-23 and 2-5, `AllLaneToll` 0,
  `tolls.ntc` 3, the `20*pnrcap` factor, the step-3 literal's 1 / 0.01 / 1
  blocks, and 0.005 / 10000 / 0.5. The three numbers that do NOT appear are the
  three FORMAT precisions -- 10.2 at line 139, 12.2 at lines 536 and 603, and
  `dec=4` at line 466 -- which are F1, N1 and N4.
- **Period and direction coverage.** Nine periods in `todfactors` order; both
  AB and BA handled at every one of the six places a Cube link attribute
  becomes a pair (segment lengths, base-field copy, derived fields, per-period
  copy, toll apportionment, bus lanes).
- **Zone boundaries.** Centroids 1..2315 contiguous; zones 1-30 external and
  carrying no households and no parcels, which both frames return as zeros
  rather than as gaps.
