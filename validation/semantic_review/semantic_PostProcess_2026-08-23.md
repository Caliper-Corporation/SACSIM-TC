# Semantic review -- PostProcess.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 4817-5127 (three
`RUN PGM` blocks: step 41, the transit roll-up, and step 66), plus
`sacsim23 DayNet vmt_new.s` in full, 171 lines, one `RUN PGM=NETWORK`.

Reviewed 2026-08-23. Register ids already covering this file: D-01, D-25,
D-26, D-27, D-28, D-29, I-32, S-29, S-31, S-33, S-34, U-01, U-06, U-19, U-20.

## Verdict

**Two ERRORs, two WARNINGs, eight NOTEs.** The file is a close and largely
faithful reproduction of its four Cube blocks. Every arithmetic formula in
the line summary and in the daily VMT block transcribes correctly, the
sequential accumulate-and-flush structure matches Cube's including both
flush points and the first-record guard, all four registered defects (D-01,
D-25, D-26, D-27) are reproduced rather than corrected, and Cube's period
groupings, truncation order, county chain and congestion threshold are all
carried exactly. I verified the reproduction of D-01 and D-25 against the
produced tables and both match the register's stated figures to the digit.

The two ERRORs are both in the parts of the block that could not be
transcribed literally, because Cube reads them off nontransit-leg rows that
the converted transit loading table does not carry:

1. The station summary's two transfer columns include TransCAD's DIRECT
   (no-walk) transfers. Bentley's own theory chapter says a Cube direct
   transfer is a "notional" nontransit leg carrying mode **-1** and traversing
   no physical link, so it can never appear in a `LINKO` row and can never
   reach Cube's `elseif (ri.mode=12)` branch. The converted columns are
   therefore 17.2 and 14.6 per cent above what Cube would report.
2. `pkloadper` reports 0 where Cube reports the period of the route's first
   record, on any route whose peak load is zero on every row. Measured: 5 of
   376 rows.

Neither is registered. Both are small in a report nothing reads, but both are
differences from Cube rather than reproductions of it.

The two WARNINGs are documentation rather than code: new Bentley evidence
bearing on D-29's open question, and a stale cross-reference in
`INCLUSIVE_RANGES.md` left behind by D-01's un-retirement.

---

## Block-by-block

### 4817-4821 -- `PGM=NETWORK`, "token run to get number of zones" (step 41) -> folded away

**Cube.** Opens `?_base.net` and does nothing but `log var=_zones`. Its only
consumer in this file's range is step 66's `@network._zones@` at deck lines
5098-5099, the test that separates a zone node from a stop node on a mode-13
nontransit leg.

**GISDK.** Not converted. The header cites "U-06's case".

**Agree.** The token run has no other consumer, and the branch that reads
`_zones` is itself replaced (see step 66 below), so nothing is lost. See NOTE
F11 on the register cross-reference.

### 4824-4996 -- `PGM=MATRIX`, "transit roll-up" -> `PP Transit Roll Up`

**Cube.** Five `DBI` inputs, `trans.link.<trper>.dbf`, each declared
`sort=name,linkseq`. Five explicit `LOOP k=1,dbi.n.NUMRECORDS` blocks, each
reading one record and copying twenty-two of the twenty-four declared output
columns into `trans.link.all.dbf` with `ro.period` stamped `'AM4'` through
`'NI9'`. `SHORTNAME` and `LINECODE` are declared and never assigned (I-32).
`ro.HEADWAY` is taken from `di.<k>.HEADWAY_<k>`, a per-class column indexed by
period (D-29). Alongside, `maxnode = max(maxnode, di.k.A, di.k.B)` accumulates
across all five files and is written to the log; the next block sizes seven
arrays with it.

**GISDK** (lines 186-221). Opens the five `Args.TransitLinkFlow<Suffix>`
tables in `Args.transitPeriods` order (`am4 md6 pm3 ev2 ni9`, which is Cube's
`dbi[1]` to `dbi[5]` order), `BindRows` them, takes `Statistics` Max over `A`
and over `B` for `maxnode`, exports to `Args.TransitLinkFlowAll` and logs the
per-period counts and `maxnode`.

**Agree.** Verified on `mtp_2035`: `trans.link.all.bin` holds 33,025 rows and
the five period tables hold 7,139 + 6,808 + 7,342 + 6,510 + 5,226 = 33,025.
`trans.link.am4.bin` still holds 7,139 rows after the run, so `BindRows` is
not mutating the first source table. The `period` column is written upper case
(`'AM4'`), which is what Cube writes and what the next macro's index expects.

Two differences, both registered or immaterial:

- The converted table carries no `SHORTNAME`, `LINECODE`, `LONGNAME` or
  populated `REV_*` columns (I-32, S-29), and carries `VOL_<classname>` where
  Cube carries `VOL_1` to `VOL_4` (S-29).
- Row ORDER inside the file differs from Cube's, because Cube sorts each
  period's input by `name,linkseq` before writing and the conversion binds in
  the period tables' native order. Immaterial: the only consumer re-sorts.
  NOTE F8.

`di.<k>.HEADWAY_<k>` is D-29 and is the subject of finding F3.

### 5002-5127 -- `PGM=MATRIX`, "Summary by line & LRT station" (step 66) -> `PP Line Summary`, `PP Write Line Summary`, `PP Station Summary`

**Cube.** `reci = trans.link.all.dbf, sort=name, linkseq, period`, so records
arrive grouped by line name, then by link sequence, then by period. Seven
node-indexed arrays sized `@matrix.maxnode@`, and `array duration=5` holding
`{4, 6, 3, 2, 4}` (D-26). Per record:

- `_recno = _recno + 1`; `if (_recno <= 1) _name = ''`.
- `per` from `ri.period` by five equality tests.
- `if (ri.mode=1-4)` -- membership, deck line 5036, catalogued in
  `INCLUSIVE_RANGES.md`. Inside it, `if (_name = ri.name)` continues the six
  accumulations; otherwise, `if (strlen(_name) > 0)` flushes the finished
  group and then a fresh group begins with `_boardings = 0`,
  `_boardings[per] = ri.ona`, `_personmin = ri.vol*ri.time`,
  `_personmil = ri.vol*ri.dist`, a conditional `_revenuhrs`, and
  `_peakload = ri.vol / duration[per] * ri.headway/60` together with
  `_pkloadper = per`, both set **unconditionally**.
- Then, still inside the mode 1-4 branch, `n_ons[ri.A] += ri.ona`,
  `n_offs[ri.B] += ri.offb`, and `if (ri.mode = 1)` flags `n_lrt` at both ends.
- `elseif (ri.mode=12)`: `n_al_busx[ri.A] += ri.vol`,
  `n_bd_busx[ri.B] += ri.vol`.
- `elseif (ri.mode=13)`: `if (ri.A > _zones) n_egr[ri.A] += ri.vol`;
  `if (ri.B > _zones) n_acc[ri.B] += ri.vol`.
- `if (i=0)`: flush the last group with five UNDECLARED column names (D-25),
  then `loop s=1,maxnode` printing `sta_summary.txt` for every `n_lrt[s] >= 1`.

Note the accumulations read `VOL`, `ONA` and `OFFB` and never a `REV_` column,
which is D-27; and they read `ONA` and `OFFB` only, never `ONB` or `OFFA`, so
a route's last node contributes no boardings to `n_ons` and its first node no
alightings to `n_offs`. Both are reproduced.

**On the `I=0` pass, which is load-bearing here.** Bentley's worked example
(`matrix_program/222_control_statements.md` lines 1738-1758) feeds two records
and prints two lines, the second reading `0.0 B 1 2 3 ...`. So `I=0` is set on
the LAST RECORD'S OWN PASS and there is no extra pass afterwards. The last
record is therefore accumulated once and then flushed, not accumulated twice.
The conversion's flush-after-the-loop matches this. Had the other reading held
(an extra pass with the last record's values still in `RI`), Cube would
double-count its last record and the conversion would not.

**GISDK** (lines 264-546). Sorts the roll-up by `NAME`, `LINKSEQ`, `period`
ascending, pulls twelve columns as vectors, recomputes `maxnode`, zeroes three
node arrays, then walks the rows in order with scalar state. `continue` on
`v_md[i] < 1 or v_md[i] > 4` (Cube's membership, correctly as bounds) and on a
name ending in `Args.TransitReverseSuffix` (D-27). Group flush on `nm <> cur`
guarded by `cur <> ""`, then the six accumulations, then the three node
accumulations guarded by `1 <= node <= maxnode`. After the loop, the
end-of-file flush writes the five period columns as `null` (D-25) and sets a
flag that names the affected route in the log.

**Agree on the arithmetic, the structure and both flush points.** Every one of
the six accumulations transcribes term for term:

| Cube (deck line) | GISDK (line) |
|---|---|
| `_boardings[per] + ri.ona` (5041) | `brd[p] + v_on[i]` (400) |
| `_personmin + ri.vol*ri.time` (5042) | `pmin + v_vo[i] * v_tm[i]` (401) |
| `_personmil + ri.vol*ri.dist` (5043) | `pmil + v_vo[i] * v_di[i]` (402) |
| `if (ri.headway > 0) _revenuhrs + ri.time / ri.headway * duration[per]` (5043) | `if v_hw[i] > 0 then revh + v_tm[i] / v_hw[i] * duration[p]` (403-404) |
| `currpeakload = ri.vol / duration[per] * ri.headway/60` (5044) | `cpk = v_vo[i] / duration[p] * v_hw[i] / 60` (405) |
| `n_ons[ri.A] + ri.ona`, `n_offs[ri.B] + ri.offb` (5085-5086) | lines 412-413 |

`Args.TransitPeriodDuration` is `{4, 6, 3, 2, 4}`, D-26 reproduced, with
Cube's own comment in the parameter's description.

**Evidence the sort and the grouping work**: the output has exactly 376 rows,
which is exactly the count of `LINE NAME=` records in `2035_tranline.lin`. If
the sort had not taken effect the row count would be far higher.

**D-25 verified independently.** The last row of `line_summary.bin` is
`ZF_S65MB`, which is the alphabetically last of the deck's 376 line names, and
it carries `board_day` 34.15869 with all five period columns null. That is
exactly what Cube produces and exactly what the register states.

**D-27 verified independently.** `2035_tranline.lin` has 376 `LINE NAME=`
records, 25 with `ONEWAY=F`, and **zero** whose name ends in `_R`;
`2050_tranline.lin` has 399, 35 and zero. So the suffix test cannot catch a
route that is not a reverse expansion on either delivered deck. Bentley's
`LINKO`/`ONOFFS` text reads exactly as D-27 quotes it: "REV_xx* -- Link values
for volume, ons, and offs in the reverse direction of travel. These are only
nonzero values for lines that have ONEWAY set to F." The reasoning holds.

**The mode filter cannot exclude a real line.** Both delivered decks code only
`MODE=1`, `MODE=2` and `MODE=3` (2035: 5 / 110 / 261; 2050: 5 / 112 / 282), so
`mode = 1-4` is a no-op filter on the transit rows and mode 4 is headroom Cube
left. `trans.link.all.bin` carries 640 mode-1, 4,268 mode-2 and 28,117 mode-3
rows and nothing else.

**Differ**: the peak-load period initialisation, F2 below; and the transfer
columns of the station summary, F1 below.

**The station summary's four nontransit columns.** Cube reads them off
`mode=12` and `mode=13` rows of `trans.link.all.dbf`, which the converted
table does not carry (S-29). The substitution reads the boarding split out of
`Args.TransitOnOff<Suffix>` instead. Of the four mappings, two are right and
two are not:

| Cube | converted | verdict |
|---|---|---|
| `n_acc[B] += vol` on a mode-13 leg whose `B` is a stop | `WalkAccessOn` | correct |
| `n_egr[A] += vol` on a mode-13 leg whose `A` is a stop | `EgressOff` | correct |
| `n_bd_busx[B] += vol` on a mode-12 leg | `WalkTransferOn + DirectTransferOn` | **wrong, F1** |
| `n_al_busx[A] += vol` on a mode-12 leg | `WalkTransferOff + DirectTransferOff` | **wrong, F1** |

The two access and egress mappings are right, and the "per LEG not per LINK"
argument in the file header is the correct reason for preferring the on-off
table over the walk-flow tables. Cube's mode-13 `GENERATE` codes
`DIRECTION=3`, and Bentley notes for that keyword that "PT will add new
reverse-direction links to the output links (LINKO) as necessary to
accommodate the NTlegs", so both orientations of an access leg get their own
row and Cube's two tests separate access from egress the way the conversion's
two columns do. A leg is one record whatever number of links it crosses, so
its `VOL` is the boarding count, which is what `WalkAccessOn` holds.

**The `maxnode` difference is harmless and was checked.** Cube's `maxnode`
comes from a roll-up that includes nontransit-leg rows; the converted one does
not, so it can be lower. Measured: the converted `maxnode` is 19,380 and the
highest `NODE` in any of the five on-off tables is also 19,380, so the
`k > maxnode` guard at line 585 drops nothing.

### `sacsim23 DayNet vmt_new.s` -- `PGM=NETWORK` -> `PP Daily VMT`, `PP Daily VMT Direction`

**Cube.** Ten `LINKI`: the base network and the nine loaded networks. Two
outputs, `?day_ghg.net` and `?daynet_vmt.dbf`, under near-identical exclusion
lists (D-28, U-19, S-33). `MERGE RECORD=FALSE`, which Bentley defines as
"Include only the records that exist in the FILEI with the lowest index", so
the output link set is the base network's. Then:

- `county='NA'` and seven tests, six inclusive ranges and one single value
  (D-01).
- `lanemi = lanes*distance`, both unqualified and so taken from `LINKI[1]`
  under the default `FIRST` technique.
- Nine period volumes, each the **plain sum of `V1_1` through `V15_1`**.
- `a3v=int(h07v+h08v+h09v)`, `mdv=int(md5v)`, `p3v=int(h15v+h16v+h17v)`,
  `evv=int(ev2v+n11v)`, `dyv=int(a3v+mdv+p3v+evv)` -- truncation per group,
  then a second truncation over four already-truncated values.
- Nine `vc` copied from `li.k.vc_1`; nine `vmt` from the **untruncated**
  volumes times `distance`; the four group `vmt` and `dayvmt` as plain sums.
- Congested subsets zeroed then set under a strict `if (vc>1.0)`, from the
  untruncated volume and its `vmt`; then group and daily sums, none
  truncated.

**The fifteen-column sum is the right reading, and I verified it.** Bentley's
`FILEO NETO` list gives `Vn _ = Volume for class n for every VOL[n] specified
on any PATHLOAD statement` against `V _ = Total volume calculated applying the
V function`, and this deck's `V` function at lines 3829-3831 IS PCE-weighted:
`V = VOL[01]+VOL[02]*C2PCE+VOL[03]*C3PCE+VOL[04]+VOL[05] + ...`, with
`C2PCE = 1.5` and `C3PCE = 2.0` at lines 3705-3706. So `V_1` and
`sum(V1_1..V15_1)` are different numbers and the script asks for the second.
The macro's own measured figures, 69,912,127 against 78,698,459, are the
12.6 per cent the truck factors put in.

**GISDK** (lines 686-963). Unfolds the one-record-per-link working network
back to one row per direction with a `DIR` column, selecting a direction where
`[<dir>_DISTANCE] <> null` (U-01). Asserts that `HA Class Cores` still returns
15 names before reading `<dir>_<per>_V1` through `_V15`. Builds the county
column as a chain of vectorised conditionals in Cube's own order. Computes
per-period `v`, `vc`, `vmt`, `cv`, `cvmt`; then the four groups
`a3 = {h07,h08,h09}`, `md = {md5}`, `p3 = {h15,h16,h17}`, `ev = {ev2,n11}`;
then the day.

**Agree, on every term.** The group definitions match Cube's, `Floor` is
applied to the group volumes and to `dyv` and nowhere else, the vehicle-mile
columns are computed from the untruncated volumes, and the congested test is a
strict `> 1.0` on both the volume and the mile columns.

**Verified against the produced table**, `daynet_vmt.bin`, 39,882 rows:

- County counts are Sacramento 21,886, Placer 5,600, Yolo 4,172, El Dorado
  3,543, Sutter 2,327, Yuba 1,917, External 38, `'NA'` 399 (395 with
  `rad = 0`, 4 with `rad = 99`). Identical to D-01's table.
- `'NA'` carries 4,341,396.5 of 69,912,127.3 daily vehicle miles, 6.21 per
  cent. Identical to D-01's figure. **D-01 is reproduced, not corrected.**
- Every `a3v` and every `dyv` is integral and no `h07v` is (31,065 fractional
  rows), which is Cube's truncation placement exactly. Spot check on one row:
  93.96 + 101.65 + 81.31 = 276.918, `a3v` 276; `md5v` 435.338, `mdv` 435;
  `dyv` 1,308.

The first-time flags in the group accumulation are scalars (`first`,
`day_first`), not `if gv = null`, and the header records the measurement that
found the earlier form wrong. That is the trap the brief names, and it is
absent here.

---

## Findings

### F1 [ERROR] The station summary's transfer columns add direct transfers, which Cube's mode-12 accumulation cannot contain

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 5093-5095):

```
	elseif (ri.mode=12)   ;accumulate bus transfer link volumes nodes
	n_al_busx[ri.A] = n_al_busx[ri.A] + ri.vol
	n_bd_busx[ri.B] = n_bd_busx[ri.B] + ri.vol
```

Mode 12 is set by one `GENERATE` and only one, at deck lines 4765-4774:

```
				; bus-to-bus transfer access
				GENERATE,
				fromnode=3000-20000, tonode=3000-20000,
				COST=li.distance*15,
				MAXCOST[1]=10*10.,
				NTLEGMODE=12,
```

**GISDK** (`PostProcess.rsc` lines 255-258, applied at lines 587-588):

```
//   Cube's n_bd_busx  WalkTransferOn + DirectTransferOn
//   Cube's n_al_busx  WalkTransferOff + DirectTransferOff
```

```gisdk
            n_bdx[k] = n_bdx[k] + v_d1[i] + v_w1[i]
            n_alx[k] = n_alx[k] + v_d2[i] + v_w2[i]
```

**What differs**: TransCAD splits transfers two ways, and the gisdk reference
(`data/concepts/planning/Results_of_Transit_Assignment.md` lines 240-243)
defines them as "Boarding volume when transferring from a stop of different
route **without walking**" (`DirectTransferOn`) against "Boarding volume after
a transfer **walking** from a stop of different route" (`WalkTransferOn`).

Cube's `n_bd_busx` can only ever hold the second. A same-node transfer in Cube
uses no generated leg at all. Bentley's theory chapter is explicit
(`cube_voyager/public_transport/238_theory.md` line 446):

> The program automatically generates a third type of "notional" nontransit
> leg, which allows transfers between two lines visiting the same node. Such
> nontransit legs do not have any associated cost.

and its sample transfer-leg report (lines 510-528) shows those legs as
node-to-itself rows, zero time, zero distance, carrying **Mode `-1`**, with
the footnote "`-1` indicates a direct transfer, without any walking." Mode -1
is not 12, and a zero-length self-loop traverses no physical link, so a
per-link `LINKO` row cannot exist for it either way. Cube's `elseif
(ri.mode=12)` therefore never sees a direct transfer, and its two columns
count walk transfers only.

**What it costs**: measured on `mtp_2035` iteration 3, summed over the 63
nodes the station summary actually reports:

| column | reported | Cube's quantity (walk only) | added |
|---|---|---|---|
| `n_bd_busx` | 15,660.7 | 13,365.8 | **+2,294.8, +17.2 %** |
| `n_al_busx` | 17,981.3 | 15,686.5 | **+2,294.8, +14.6 %** |

Region-wide across all nodes the direct-transfer term is 35,338.0 boardings
and the same 35,338.0 alightings, against 31,348.2 walk transfers, so on a
non-light-rail node the overstatement can exceed 100 per cent. Only the 63
light-rail nodes are reported.

**Registered?** No. S-29 records the choice of the on-off table over the
walk-flow tables and gives the right reason for it, but says nothing about the
direct-transfer term. The file header states the mapping and asserts it
without an argument.

**Suggested fix**: drop the two direct-transfer terms, so the two lines read
`n_bdx[k] = n_bdx[k] + v_w1[i]` and `n_alx[k] = n_alx[k] + v_w2[i]`, and
remove `DirectTransferOn` and `DirectTransferOff` from the `GetDataVectors`
list. Then register the residual: TransCAD's walk-transfer set is whatever the
converted transfer links produce, and Cube's is what its `GENERATE` produces
under `MAXCOST 10 minutes`, `MAXNTLEGS 3` and the `capclass mod 10 = 1,6,8,9`
exclusion, so the two sets are alike by construction but not identical. That
residual belongs to the network build, not here.

### F2 [ERROR] `pkloadper` is 0 where Cube writes the period of the route's first record

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 5081-5082, the
begin-accumulations branch, both assignments UNCONDITIONAL):

```
			_peakload   = ri.vol / duration[per] * ri.headway/60
			_pkloadper  = per
```

against the continue-accumulations branch at 5044-5048:

```
			currpeakload = ri.vol / duration[per] * ri.headway/60
			if (currpeakload > _peakload)
				_peakload = currpeakload
				_pkloadper = per
			endif
```

**GISDK** (`PostProcess.rsc` lines 390-394 and 405-409):

```gisdk
            pmin = 0
            pmil = 0
            revh = 0
            pkl = 0
            pkp = 0
```

```gisdk
        cpk = v_vo[i] / duration[p] * v_hw[i] / 60
        if cpk > pkl then do
            pkl = cpk
            pkp = p
        end
```

**What differs**: Cube seeds `_pkloadper` with the first record's period and
then improves it under a strict `>`. The conversion seeds `pkp` with 0 and
only ever sets it inside the same strict `>`. The two agree on every route
that has a positive peak load anywhere, and they disagree on a route whose
peak load is 0 on every row, because `if 0 > 0` is false and `pkp` never
leaves its seed. `peakload` itself agrees in both cases (0 either way), so
only the period column moves.

**What it costs**: 5 rows of 376 in `line_summary.bin`, all of them zero
ridership routes. Cube would write, and this writes 0 for each:

| route | rows | first period in sort order | Cube's `pkloadper` | reported |
|---|---|---|---|---|
| `AMTRCCS_A` | 4 | AM4 | 1 | 0 |
| `AMTRCCS_B` | 4 | AM4 | 1 | 0 |
| `AMTRCC_A` | 4 | EV2 | 4 | 0 |
| `AMTRCC_B` | 4 | AM4 | 1 | 0 |
| `SRTD161_B` | 4 | PM3 | 3 | 0 |

The other 371 rows carry 1 through 5 and are right. Nothing downstream reads
the column; the cost is five wrong cells in a client-facing report, and a `0`
that is not one of the five valid period numbers.

**Registered?** No.

**Suggested fix**: seed the group the way Cube does, inside the
begin-accumulations block, rather than with zeroes:

```gisdk
            pkl = v_vo[i] / duration[p] * v_hw[i] / 60
            pkp = p
```

and guard the common accumulation so it does not apply twice to the first row
of a group, or equivalently keep `pkl = 0` and add `pkp = p` beside it, which
reproduces Cube on every route because the first row's own `cpk` is compared
against 0 immediately afterwards and wins whenever it is positive. The second
form is one line and cannot change any route that already reports 1 to 5.

### F3 [WARNING] Two new Bentley arguments bear on D-29, and both point at the reading under which this conversion has silently corrected a defect

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 4976, and its four
siblings at 4859, 4888, 4917, 4946):

```
			ro.HEADWAY = di.5.HEADWAY_5
```

**GISDK**: `PP Line Summary` reads one unsuffixed `HEADWAY` column, which
`TA Link Flows` writes from the route layer's `Headway<p>`.

**What differs**: D-29 states the question correctly and leaves it OPEN --
whether Cube's `LINKO ... BYCLASS=Y` emits column sets for all ten user
classes or only the four this deck defines. Under the four-class reading
`HEADWAY_5` does not exist, every `ni9` row of `trans.link.all.dbf` carries a
blank headway, and the conversion has CORRECTED a Cube defect, which the
project's governing rule forbids. I could not close the question, but I found
two arguments the entry does not carry, and both run against the ten-class
reading:

1. **The `FACTORI` requirement would fire.** Bentley
   (`public_transport/236_control_statements.md` line 880): "Each user class
   that the program references must have FACTORI keywords defined on a FILEI
   control statement". This deck codes `FACTORI[1]` to `FACTORI[4]` and
   `tripsij[1]` to `tripsij[4]` and nothing more, and the run does not fail.
   If `PARAMETERS USERCLASSES` defaulting to 1-10 really made all ten classes
   *referenced* in the run, classes 5 to 10 would have no factor file and the
   program would stop. So the set of classes the run references is 1-4, and
   `BYCLASS`'s "the attributes used in the run for each user class" has four
   members. The sentence D-29 leans on -- "By default, all ten user classes
   are available in the Public Transport network" -- is about what the network
   object can carry, not about how many a given run models.

2. **Ten class sets cannot be named in a DBF.** Bentley
   (`general_syntax/189_control_statement_syntax.md` line 632): "If a database
   file (.dbf) is to be written, the program will truncate the name to 10
   characters (the maximum for the dbf)." Under `ONOFFS=Y` the per-class set
   includes `REV_OFFA` and `REV_OFFB`. `REV_OFFA_10` and `REV_OFFB_10` are
   eleven characters and truncate to `REV_OFFA_1` and `REV_OFFB_1`, colliding
   with class 1's own columns. At four classes the longest name is
   `REV_OFFA_4`, exactly ten, and nothing collides.

Neither is proof. The first assumes PT validates `FACTORI` against the
default `USERCLASSES` rather than against the classes with demand; the second
assumes Cube would refuse to write colliding names rather than writing them.
Together they make the four-class reading the more likely one.

**What it costs**: unquantified, and it is the same quantity D-29 already
states. If the four-class reading is true, `ni9` contributes nothing to
`revenuhrs` or `peakload` in Cube and does contribute here. In the converted
`trans.link.all.bin` no row carries a zero or null `HEADWAY`, `ni9` included
-- 5,226 `ni9` rows, all populated.

**Registered?** D-29, OPEN, priority 2. The entry is accurate as far as it
goes; what is missing is this evidence.

**Suggested fix**: add both arguments to D-29 and say that the balance has
moved toward the four-class reading without reaching it. Do not change the
code on this: D-29's own reasoning for leaving it alone -- that blanking a
column on a guess destroys `ni9`'s revenue hours and peak load for nothing --
still holds, and the only thing that settles it is a Cube run of this deck.

### F4 [WARNING] `INCLUSIVE_RANGES.md` still cites D-01 as RETIRED and repeats the retired evidence

**The register** (`DEFECT_REGISTER.md` lines 23-25 and 46-62): D-01 is
**REPRODUCED**, priority 2, un-retired on 2026-08-23, and the un-retirement's
whole point is that `sacsim23 DayNet vmt_new.s` "does not read
`TAZ21RAD07.txt`. It does not read any lookup file. `rad` in that script is a
LINK ATTRIBUTE off the network".

**The catalogue** (`analysis\INCLUSIVE_RANGES.md` lines 86-89):

```
**SETTLED, and this table was wrong until 2026-08-23**: it previously
omitted line 25 and said "97+ map to no county". Line 25 maps 97, and only
98 and above fall in the final gap. Checked against the actual RAD values
in `TAZ21RAD07.txt`: exactly one value outside the six county ranges
occurs, and it is 97, the external-station RAD. See D-01, RETIRED.
```

**What differs**: the catalogue's own correction was made on the same day D-01
was un-retired, and it still tells a reader that the gap was checked against
`TAZ21RAD07.txt` and that D-01 is retired. Both halves are the exact claim the
un-retirement withdrew, in a file the brief names as one of the four a reviewer
starts from. The `INCLUSIVE_RANGES` row for line 25 -- 97 as a single value,
not a range -- is correct and is what the conversion implements; only the note
beneath it is stale.

**What it costs**: no number. It costs the next reader the same eight days
D-01 cost, because the catalogue independently asserts the retired finding.

**Registered?** The defect is; the stale cross-reference is not.

**Suggested fix**: replace the last two sentences of that note with the
measured figures D-01 now carries -- 399 of 39,882 link directions and 6.21
per cent of daily vehicle miles under `'NA'`, from the link attribute -- and
change "See D-01, RETIRED" to "See D-01, REPRODUCED". Also worth a grep for
any other `RETIRED` cross-reference to D-01 or D-06 elsewhere in `analysis\`.

### F5 [NOTE] Cube's own daily table carries twelve leftover class-volume columns that the converted table does not

Cube's `linko` exclusion list at `sacsim23 DayNet vmt_new.s` lines 14-15 names
`v1_1,v2_1,v3_1` and stops there, while the fields it is excluding come from
nine merged loaded networks that all carry `V1_1` through `V15_1` under the
same names. Under `MERGE`'s default `FIRST` technique the merged record keeps
one copy of each, taken from `LINKI[2]` (`vo.h07.net`), so Cube's
`?daynet_vmt.dbf` carries `V4_1` through `V15_1` holding **h07's** per-class
volumes, twelve columns nobody meant to write and nothing reads. The same
merge also puts the base network's whole surviving link-attribute set into the
file.

The converted table carries a curated schema: `ID`, `A`, `B`, `DIR`, `county`,
`rad`, `capclass`, `lanes`, `distance`, `lanemi`, and then every one of Cube's
computed columns. I checked the computed set term by term and none is missing.
No change is needed; this is recorded so that "the converted daily table has
fewer columns than Cube's" is answered rather than raised.

### F6 [NOTE] The `I=0` semantics were verified, and the alternative reading would have made the conversion wrong

Cube's step 66 puts its end-of-file block AFTER the unconditional mode
branches, with no `if (i>0)` guard on the accumulations. If `I=0` were an
extra pass with the last record's values still in `RI`, Cube would accumulate
its last record twice and the converted single pass would not match. Bentley's
worked example (`matrix_program/222_control_statements.md` lines 1738-1758)
settles it: two input records produce two print lines, and the second reads
`0.0 B 1 2 3 4 5 6 7 8 9 10.Z`, so `I=0` is set on the last record's own pass
and there is no extra one. Example 3 in `223_examples_and_faq.md` relies on
the same behaviour for its running total. The conversion is right, and the
reason is worth recording because it is not obvious from the deck.

### F7 [NOTE] `Vn _` against `V _` was verified against this deck's own V function

The macro's reading is correct and I confirmed both halves. Bentley's `FILEO
NETO` field list (`highway_program/203_control_statements.md` line 860-862)
gives `Vn _ = Volume for class n` against `V _ = Total volume calculated
applying the V function`, and this deck's `V` function (lines 3829-3831 under
`PHASE=ADJUST`) applies `C2PCE = 1.5` to five classes and `C3PCE = 2.0` to
three more, so `sum(V1_1..V15_1)` and `V_1` differ by the truck factors. The
converted `AB_<per>_VOL` is the PCE-weighted one and reading it would have
inflated the report by the 12.6 per cent the macro's comment measures.

### F8 [NOTE] The roll-up's row order differs from Cube's

Cube declares `sort=name,linkseq` on each of its five `DBI` inputs, so
`trans.link.all.dbf` comes out with each period's block internally sorted. The
conversion binds the five period tables in their native order. The only
consumer, `PP Line Summary`, re-sorts by `NAME`, `LINKSEQ`, `period` and gets
the same groups, so no computed value moves. It matters only if a client opens
`trans.link.all` directly and expects Cube's ordering.

### F9 [NOTE] Ties in `peakload` break the same way, and the tie-break was checked

Both sides use a strict `>`, so the earliest row in the sort order wins a tie.
Since the sort keys are `NAME`, `LINKSEQ`, `period` on both sides, a tie
resolves to the same period on both. This is the half of the peak-load logic
that agrees, and F2 is the half that does not.

### F10 [NOTE] `n_ons` and `n_offs` reproduce Cube's one-sided reads

Cube accumulates `ONA` at the A node and `OFFB` at the B node and never `ONB`
or `OFFA`, so a route's terminal node contributes no boardings and its first
node no alightings. The conversion does the same. Visible in the output:
across the 63 reported stations `n_acc` is 59,237.8 against `n_ons` 58,335.9,
and the gap is boardings at nodes that are only ever a B node. That is Cube's
behaviour and it is reproduced, not a discrepancy.

### F11 [NOTE] Step 41's token network run is folded away under U-06, which is scoped to a different step

The file header cites "U-06's case" for dropping the step-41 `PGM=NETWORK`
token run. U-06 is written against `DaySimOutputs.rsc` and Cube step 25, lines
1896-1900. Step 41, deck lines 4817-4821, is the identical construct but a
different block, and it is not named in U-06 or anywhere else in `UPGRADES.md`.
There is also a substantive difference worth writing down: step 25's `_zones`
has no consumer at all, whereas step 41's IS consumed, at deck lines 5098-5099,
by the test that separates a zone node from a stop node on a mode-13 leg. The
conversion drops the token run because that whole branch is replaced by the
on-off table read, not because the token has no consumer. Adding a sentence to
U-06 naming step 41 and that reason closes it. No code change.

### F12 [NOTE] Three output files are deleted by their `.bin` alone while `PP Drop Table` exists for exactly this

`PP Drop Table` deletes a `.bin` and the `.DCB` beside it, and its header
explains why: "A dictionary outliving its data file is read on the next open
of the same name and supplies a schema the new data does not have." The three
real outputs -- `Args.TransitLinkFlowAll`, `Args.LineSummary`,
`Args.StationSummary` -- are cleared with a bare `DeleteFile` on the `.bin`
(lines 208, 533, 641) and then rewritten by `Export`, which writes both files.
Benign as written, and noted only because the two idioms sit in the same file
and the safer one is already there.

---

## Constants cross-check (R6.1, done here)

Every hardcoded number in the four Cube blocks, and where it lands:

| Cube | value | where it is |
|---|---|---|
| `duration[1..5]` (5020-5024) | 4, 6, 3, 2, 4 | `Args.TransitPeriodDuration`, `sacsim23.parameters` line 54 |
| `/60` in `currpeakload` (5044) | 60 | `PostProcess.rsc` line 405 |
| `ri.mode = 1-4` (5036) | 1, 4 | line 366, as bounds |
| `ri.mode = 1` LRT flag (5088) | 1 | line 415 |
| `ri.mode = 12`, `= 13` (5093, 5097) | 12, 13 | replaced by the on-off table read; see S-29 and F1 |
| `n_lrt[s] >= 1` (5122) | 1 | line 594 |
| `array _boardings=5`, `array duration=5` | 5 | `n_per` from `Args.transitPeriods` |
| `parameters zones=1`, `zones=1` | 1 | inert in both blocks, no analogue needed |
| `name(c12)` (5006) | 12 | deliberately 32, documented at line 476, U-20's sibling case |
| `revenuhrs(8.2)`, `pkloadper(2)`, `mode(4)`, `operator(4)` | formats | `Decimals: 2`, Integer, Integer, Integer |
| `rad` ranges (DayNet 19-25) | 1-29, 30-36, 40-47, 50-57, 70-82, 85-96, 97 | lines 875-883, in Cube's order |
| `V1_1`..`V15_1` (DayNet 32-49) | 15 | asserted at lines 776-780 against `HA Class Cores` |
| `if(...vc>1.0)` (DayNet 115-150) | 1.0, strict | lines 892-893 |
| period groupings a3/md/p3/ev | {1,2,3}/{4}/{5,6,7}/{8,9} | line 813 |

No constant in the four blocks is missing from the code or the parameters.
The one Cube token that does not appear, `@network._zones@`, is the subject of
F11 and is deliberately replaced rather than dropped.
