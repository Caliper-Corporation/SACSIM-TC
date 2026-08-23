# Semantic review -- DaySimOutputs.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 1846-2332 (6 `RUN PGM`
blocks, Cube steps 24 through 29).
Reviewed 2026-08-23. Register ids already covering this file: D-10, D-11,
D-12, D-13, S-19, I-17, I-18, I-19, I-20, U-06, U-07, U-08, U-09.

## Verdict

**0 ERRORs, 2 WARNINGs, 9 NOTEs.** The file faithfully reproduces its six
Cube blocks. Every formula, coefficient, conditional, membership test and
accumulator in the Cube range has a counterpart in the macro, and the two
substantive pieces of arithmetic were verified numerically rather than by
reading: step 27's fractional period-overlap split was re-implemented
independently from the Cube text and agrees with the shipped `.rsc` output to
**2.7e-16 relative on every one of the nine periods**, and step 24's two
accumulators agree with a direct Cube-rule pass over `_person.tsv` to the last
digit (1,078,000 workers and 665,358 students). No Cube defect has been
silently corrected. The two WARNINGs are both about how a coefficient reaches
the code rather than about a wrong number: one behavioural coefficient is a
literal here while its sibling is a parameter, and the header states a
data-typing rule that one of the file's three writers does not apply and that
rests on a measurably wrong premise.

I was also asked to judge S-19's inference. **I agree that the Cube matrix read
must ADD**, and I have measured the third of the register's three arguments,
which was the only one stated qualitatively. It is weaker than the register
implies but still decisive. See F3.

One question that looked like a defect on first reading -- Cube's `IF (I=0)`
end-of-file pass double-counting the last record in all three RECI blocks --
was chased to the Bentley documentation and **is not a defect**. Bentley's own
worked example (`222_control_statements.md` lines 1739-1755) prints two lines
for a two-record file, the second with `I=0`, which shows that `I=0` is set ON
the last record and that there is no extra pass. Every accumulation in steps
24, 26 and 29 sits above the `if (i=0)` block, so each is complete when the
summary prints. Recorded so nobody re-opens it.

## Block-by-block

### 1846-1887 -- step 24 "Get workers and students by taz modeled from DaySim" -> `DSO Workers And Students`

**Cube.** Reads `_person.tsv` record by record. Record 1 is a header and is
consumed only to locate seven column positions; every later record parses those
seven and then, unconditionally, does `if (pwtaz>0) Workers[pwtaz] += psexpfac`
and `if (pstaz>0) Students[pstaz] += psexpfac`. At end of file it prints one
fixed-width line per zone `k = 1 .. zones`, including zones with nothing in
them, into `workers and students by taz.<iter>.txt`.

**Macro.** Opens the TSV as a CSV-typed view, checks the three columns that
matter exist, and runs two `Aggregate` calls grouped on `pwtaz` and `pstaz`
with `psexpfac` summed. `Model Frame By Zone` then reframes each aggregate onto
the full centroid list, filling a zone with no record as zero. Written as a
named table with `TAZ`, `WORKERS`, `STUDENTS` and the iteration stamp (U-07).

**Agree.** The `>0` guard is reproduced structurally rather than as a test:
group key 0 exists in the aggregate and is never mapped, because `Model Frame
By Zone` only slots keys in `1..max_zone` and the centroid list has no zone 0.
Four of Cube's seven parsed columns (`id`, `hhno`, `pno`, `pptype`) are dead in
the source and are not read here, which is I-19 -- and `pptype` does not exist
in the file anyway, so Cube reads field 0 and gets zero.

Verified on the shipped run: `_summaries\taz_1.bin` holds 2,315 rows, TAZ 1
through 2,315 contiguous, summing to 1,078,000.00 workers and 665,358.00
students. An independent pass over `_person.tsv` (2,540,353 rows) applying
Cube's two guards gives exactly the same two totals.

### 1896-1900 -- `PGM=NETWORK`, token run -> nothing (U-06)

**Cube.** `neti=?_base.net`, `log var=_zones`, nothing else. It exists only
because `@network._zones@` can be set by a NETWORK block and steps 26, 28 and
29 reference it.

**Macro.** No counterpart. `Model Zone IDs` reads the centroid nodes off the
working network directly, which is what step 28 actually needs.

**Agree.** Cube's `zones` count and the converted zone-id list coincide on this
network: the centroids are 1 through 2,315 with no gaps, confirmed off
`taz_1.bin` above. If a future network gave the centroids non-contiguous ids,
Cube's `loop k=1,zones` and the converted list would diverge in step 24's
diagnostic output only -- nothing reads it.

### 1904-1972 -- step 26 "Get trips from DaySim into matrices" -> `DSO All Trips`

**Cube.** Parses the header for ten column positions, then for every trip
record writes one row to `alltrips.dbf` with ten fields. `trexpfac` is NOT read
from the file: it is overwritten with `@iter.s@`, the household sampling rate
(I-18). The value-of-time class is `vot = max(1.00, vot)` then `<= 7.23 -> 1`,
`<= 16.85 -> 2`, else 3 (D-10). Separately it accumulates
`Trips[mode][pathtype+1] += trexpfac` for `mode = 1-10 && pathtype = 0-9` and,
at end of file, prints one line per non-empty combination with mode outermost.

**Macro.** Exports the nine needed columns to a working `.bin` (a CSV-backed
view refuses `AddFields`), adds three fields in ONE `AddFields` call, computes
`votclass` off `Args.VOTClassBreak1` / `VOTClassBreak2`, writes
`fb.SampleRate` into `trexpfac`, builds `MPKEY = mode*10 + pathtype` inside the
membership window and 0 outside, renames `deptm`/`arrtm` to
`deptime`/`arrtime`, and exports Cube's ten columns in Cube's order.
`DSO Person Trips Log` aggregates on `MPKEY`, sorts ascending and decodes back.

**Agree.** The two membership tests are handled as real ranges
(`md >= 1 and md <= 10 and pt >= 0 and pt <= 9`), not as subtraction. The
`MPKEY` sort order reproduces Cube's nested loop exactly, because
`mode*10 + pathtype` is monotone in mode first and pathtype second, and the
sentinel 0 cannot collide with a real key (the smallest real key is 10). The
decode is safe: `r2i` truncates (`RealToInt (12.3) returns 12`), so
`r2i(19/10) = 1` and `19 - 10 = 9`.

Verified on the shipped run: `_summaries\persontripslog.txt` reproduces, line
for line and to the unit, an independent Cube-rule tabulation of
`alltrips.bin`'s 9,261,113 rows -- including the `1 6 0 17` row, which is the
only pathtype-0 combination in the file and therefore the only proof that
pathtype 0 survives the key round trip.

Bare-name binding checked. The RECI is a delimited text file with no declared
variables, so there is no `RI.otaz` to shadow the output field, and `RO.` is
used only on `id`. Every other bare assignment in the block (`otaz`, `dtaz`,
`mode`, `pathtype`, `dorp`, `deptime`, `arrtime`, `votclass`, `trexpfac`)
therefore binds to the output column, which is what the conversion writes.
`vot`, `f_*` and `_pti` are not in the `FIELDS=` list and stay scratch.

### 1976-2138 -- step 27 "autotrips by time period" -> `DSO Auto Trips By Period`

**Cube.** Reads `alltrips.dbf` sorted by origin. Sets a dead `tollclass = 1`
(I-17). Assigns an assignment user class and a vehicle-trip factor: mode 3, 4,
5 give `(votclass-1)*3 + 1|2|3` with factors 1.0, 0.5 and 0.3; mode 9 reads a
two-digit code out of `dorp` and gives classes 10, 11 or 12 with factors 1.0,
0.5 or 0.25 (I-20); anything else gives class 0 and no trips. Then, only when
`autoclass > 0 && trips > 0`, it spreads the trip over the nine periods: the
duration in hours, a 0.0001-hour nudge when arrival equals departure, a
plus-24 correction when arrival precedes departure, a split into a
pre-midnight piece running to hour 24 and a post-midnight piece running from
hour 0, eight fractional-overlap shares against the boundary array
`7, 8, 9, 10, 15, 16, 17, 18, 20`, and `n11` as one minus the eight, floored at
zero. Nine `write reco=p` statements, each conditional on that period's value
being positive.

**Macro.** Filters to Cube's write set on the table
(`trexpfac > 0` plus the mode and `dorp` membership), exports it, then computes
`v_class` and `v_trips` as two vector conditionals with the same branch set,
the hour arithmetic as five vector expressions, and the eight shares in an
eight-pass loop with `v_rem` carrying the remainder. `CORE` is added as a
twelve-scoped-scalar-write column (U-08). Nine exports, each scoped by
`per > 0`.

**Agree, and this one is verified numerically rather than argued.** The branch
order matters in two places and both are preserved: the zero-duration nudge
happens before the straddles-midnight test (so a zero-length trip cannot enter
the midnight branch, because `arr0 + 0.0001 > dephr`), and
`arr2 = if arrhr < dephr ...` reads the already-nudged `arrhr`. The
`arrhr = if arrhr < dephr then 24 else arrhr` line reads its own pre-update
value on the right, which GISDK evaluates fully before assigning.

I re-implemented the Cube text independently in NumPy over `alltrips.bin` and
compared against the nine shipped `autotrips.<per>.bin` files:

| period | independent | shipped `.rsc` | rel. diff |
|---|---|---|---|
| h07 | 360,791.8580 | 360,791.8580 | 1.6e-16 |
| h08 | 402,034.4784 | 402,034.4784 | 1.4e-16 |
| h09 | 337,127.0592 | 337,127.0592 | 0 |
| md5 | 1,728,699.5899 | 1,728,699.5899 | 2.7e-16 |
| h15 | 492,387.8862 | 492,387.8862 | 1.2e-16 |
| h16 | 489,796.2248 | 489,796.2248 | 2.4e-16 |
| h17 | 426,485.1928 | 426,485.1928 | 1.4e-16 |
| ev2 | 506,189.4857 | 506,189.4857 | 2.3e-16 |
| n11 | 760,910.0750 | 760,910.0750 | 0 |

The nine sum to 5,504,421.85, which equals the total vehicle trips computed
straight off `alltrips.bin` by applying the occupancy factors -- so the split
conserves trips exactly, which is what the `n11`-as-remainder construction is
for. The zero-duration branch is live (188,900 rows) and the midnight branch is
live (12,817 rows), so neither edge case is untested by the data.

The `keep` filter and Cube's `autoclass > 0 && trips > 0` guard select the same
rows on this data. They are not the same test: Cube's guard would also reject a
mode-3 row whose `votclass` was 0, since `(0-1)*3+1 = -2`, and the converted
filter does not look at `votclass` at all. Step 26 writes `votclass` in
`{1,2,3}` for every row it emits and the shipped file confirms it (counts
3,377,116 / 3,076,510 / 2,807,487, none zero or null), so the gap cannot fire
from this pipeline. Recorded in F6.

`autoclass` and `CORE` on the shipped `autotrips.h07.bin` carry classes 1-9,
11 and 12 with the right core names, and class 10 is absent, which is I-20
showing exactly as the register predicts.

### 2141-2191 -- step 28 "autotrips matrix" -> `DSO Auto Trip Matrices`

**Cube.** Inside a nine-pass period loop, reads `autotrips.<per>.dbf` as a
matrix with `pattern=ijm:v` and folds the three temporary TNC classes into the
nine assignment classes: class 4 takes `(40/60)` of all three, class 7 takes
class 10, class 8 takes class 11, class 9 takes class 12. `mo=1-9` writes only
the nine. Then it row-sums each of the nine and prints the regional total per
class to `vehtripslog.txt`.

**Macro.** Builds a twelve-core matrix over every centroid, zeroes it, calls
`UpdateFromTable({Method: "Add"})` keyed on `otaz`/`dtaz`/`CORE`, applies the
same four fold lines, drops the three TNC cores, and writes the nine row-sum
totals to the same log.

**Agree.** The class-to-core mapping is right in both directions:
`(votclass-1)*3 + occupancy` gives 1-3 for VOT1, 4-6 for VOT2, 7-9 for VOT3,
and `DSO Auto Class Cores` lists them in exactly that order, so step 47's
positional read of `mi.1.1` through `mi.1.9` lands on Cube's cores. The three
`@tolls.codeN@` prefixes on Cube's nine assignment lines all expand to a blank
on this deck (`tolls.ntc = 3`, deck lines 59 and 71-84), so all nine lines are
live, which is what the macro carries. See F8 on the fact that the mechanism
itself does not convert.

The fold reproduces Cube's asymmetry as coded: TNC passenger legs all land in
the HIGH value-of-time band and TNC deadheading lands in the MIDDLE band as
drive-alone, regardless of the trip's own value of time. That is odd and it is
the source's.

### 2196-2332 -- step 29 "Get P&R trips from DaySim" -> `DSO Park And Ride Trips`

**Cube.** Reads `_trip.tsv` a second time, for sixteen columns rather than
ten, and reads `trexpfac` from the file instead of overriding it (the other
half of I-18). Rotates both times by three hours to a convention the data does
not use (D-11). Writes one row to `pnrtrips.dbf` for every trip with a
park-and-ride purpose at either end, leaving the declared `votclass` column
unassigned and therefore blank (D-12). Accumulates `TotTours` per lot,
`TotLoad` per lot, and a minute-by-minute `Load` profile per lot, pairing a
depart-park-and-ride leg with whatever lot and start minute the last drive-to
leg left in two carried variables (D-13). A `Trips[mode][pathtype+1]`
accumulator is built and never printed. At end of file it writes one line per
lot that saw a load.

**Macro.** `DSO Read PNR Lookup` hand-parses the five-column headerless
`p_r_lookup.dat`; `DSO Write PNR Trips` writes the sixteen columns in Cube's
order with the shift applied and `votclass` never touched; `DSO PNR Load
Profile` runs the one deliberately sequential loop in the file over the
mode-3/4/5 park-and-ride legs in file order, keeping `loadindex` and
`loadstart` as ordinary carried variables.

**Agree.** Four things worth stating because they are easy to get wrong and
were checked rather than assumed:

- The sequential subset is exactly the set of records that either SETS or READS
  the carried state. A mode-3/4/5 record with neither purpose equal to 10
  changes nothing in Cube (both of Cube's inner tests fail), and a record
  outside modes 3-5 changes nothing either, so filtering them out is
  semantics-preserving. Measured 8,408 records on the delivered `_trip.tsv`,
  which is the register's own number.
- Cube's two carries are genuinely different carries and the macro keeps them
  different: `loadindex` moves on any mode-3/4/5 record with `dpurp = 10`,
  driver or not, while `loadstart` moves only on the ones that are also
  driving. That asymmetry is reachable -- 98 of the 4,204 drive-to legs on the
  delivered file are passengers.
- The `fail=0,0,0` lookup returns 0 on any miss. Bentley's LOOKUP page confirms
  `INTERPOLATE` defaults to false and that a value not found returns `FAIL[3]`,
  so there is no interpolation to reproduce. Zero misses occur on the delivered
  file against the 65 lots in the 2020 `p_r_lookup.dat`, so the index-0 guard is
  inert on this data.
- `DSO Shift To SP`'s single subtraction equals Cube's `(t + 1440 - 180) % 1440`
  for any `t` in 0..1439, which is the measured range of both columns.

The shipped `pnrtrips.bin` has 17,376 rows, all with a purpose 10 at one end,
`votclass` null on every row, and the columns in Cube's order.

Cube's dead `Trips[mode][pathtype+1]` accumulator (lines 2279-2282) is not
carried, correctly: nothing in the end-of-file block prints it and no output
of the block contains it. See F7.

## Findings

### F1 [WARNING] The 3-plus occupancy is a parameter in one step and a literal in another, and the two disagree

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 2030, step 27):

```
       elseif (ri.mode=5)  ; HOV 3+
           autoclass=(ri.votclass-1)*3 + 3
           trips = ri.trexpfac * 0.3
```

**Cube** (same file, lines 3422 and 3441, step 46):

```
        mw[7] = mi.2.apvts3   + mi.5.ap3td/3.5
...
                mw[matp+3]  = (xwk*0.025 + xpb*0.17 + xsh*0.15 + xsr*0.40)/3.5 + xx*0.25 + ...
```

**GISDK** (`DaySimOutputs.rsc` lines 480-486):

```gisdk
    v_trips = if md = 3 then tx
              else if md = 4 then tx * 0.5
              else if md = 5 then tx * 0.3
```

**GISDK** (`src\flow_chart\sacsim23.parameters` lines 68-69):

```
    Args.OccupancyS2 = { "Type": "double", "Value": 2.0, "Description": "Shared-ride 2 occupancy" }
    Args.OccupancyS3 = { "Type": "double", "Value": 3.5, "Description": "Shared-ride 3+ occupancy, four times in step 46" }
```

**What differs**: nothing numerically. Cube carries both 0.3 (an implied
occupancy of 3.333) and 3.5 as literals in two different steps, and the
conversion reproduces both values faithfully. What the conversion changed is
the ROUTE: 3.5 became a parameter with a description that names the concept
("Shared-ride 3+ occupancy"), while 0.3 stayed an anonymous literal inside a
vector expression. A maintainer who edits `Args.OccupancyS3` to run a
sensitivity test gets step 46 and not step 27, and nothing anywhere says so.
The same applies to `Args.OccupancyS2 = 2.0` against the `0.5` on the line
above, where the two DO agree today and would silently stop agreeing.

**What it costs**: nothing on any run made so far. The exposure is that step
27 produces 5.50 million vehicle trips out of 9.26 million person trips on the
2020 run, so the occupancy factors set the scale of everything the assignment
sees, and one of the three is currently unreachable from the parameter file.

**Registered?**: no. `Args.OccupancyS2/S3` are not mentioned in
`DaySimOutputs.rsc`, and neither is the 0.3/3.5 disagreement in the source.

**Suggested fix**: either add `Args.OccupancyS3Step27` (or a
`Args.VehicleTripFactorS3` defaulting to 0.3) so the literal is reachable and
the disagreement with `OccupancyS3` is visible in the parameter file, or leave
the literal and add a one-line comment at line 482 saying that this 0.3 is NOT
`Args.OccupancyS3` and why. The same treatment should cover the TNC factors
(1.0 / 0.5 / 0.25) and the `40.0 / 60.0` deadhead share at line 677, all of
which are behavioural coefficients a scenario could plausibly want to move. Do
not unify 0.3 and 3.5 -- that would correct a source inconsistency.

### F2 [WARNING] The header states an `id` typing rule that `DSO All Trips` does not apply, on a premise the data contradicts

**GISDK** (`DaySimOutputs.rsc` lines 131-135, the file header):

```
//   The DaySim trip `id` reaches 2,147,483,151 on the delivered run, which is
//   496 short of the 32-bit signed ceiling. Cube's `id(12.0)` holds twelve
//   digits, so `id` is carried as a Real with no decimals rather than as an
//   Integer. An Integer would round-trip today and overflow on a slightly
//   larger synthetic population.
```

**GISDK** (`DaySimOutputs.rsc` lines 293 and 332-335): `DSO All Trips` never
declares `id`. It comes across as whatever the text-file export inferred:

```gisdk
    w = trips.Export({FileName: work, FieldNames: src})
...
    out = w.Export({FileName: Args.AllTripsTable,
                    FieldNames: {"id", "otaz", "dtaz", "mode", "pathtype",
                                 "dorp", "deptime", "arrtime", "votclass",
                                 "trexpfac"}})
```

Measured on the shipped `alltrips.bin`:

```
alltrips.bin: 9261113 records, 44 bytes/record
  id                       I    @1    w4
```

**What differs**: two things.

The rule is not applied where the header says it is. `id` is a 4-byte Integer
in `alltrips.bin`. It IS a Real in the two tables the file declares by hand
(`autotrips.<per>.bin` and `pnrtrips.bin`, both `R @1 w8`), so the file is
inconsistent with itself as well as with its header.

The premise is wrong. `id` does not reach 2,147,483,151 and stop 496 short of
the ceiling: **1,394,764 of the 9,261,113 rows, 15.06 per cent, carry a
NEGATIVE id**, running from -2,147,483,195 to -1,754,616,145. Those are 32-bit
wrapped values whose true magnitudes run to 2,540,351,151. The wrap is not
introduced here -- SACOG's own delivered `from_client\DaySim Outs\_trip.tsv`
already contains the identical negative values, so **DaySim writes an
already-overflowed id** and Cube's `val()` reads the same negative number into
`id(12.0)`. The number 2,147,483,151 in the header is the largest NON-NEGATIVE
id, mistaken for the largest id.

**What it costs**: no number in the model. Nothing downstream reads `id`: step
28's matrix read excludes it from `FIELDS` deliberately, and `pnrtrips` is read
by nothing. Both an Integer and a Real reproduce the source's negative values
identically, so `alltrips.bin` is faithful in spite of the rule not being
applied. The cost is that a reader of the header will believe the trip id is
usable as a join key and that the file guards it, and neither is true.

**Registered?**: no.

**Suggested fix**: correct the header to say that DaySim's `id` is already
32-bit wrapped on the delivered run, that 15 per cent of rows are negative,
that Cube carries the same wrapped values, and that `id` is therefore a label
and not a key. Then either declare `id` as `Real` with 0 decimals in
`DSO All Trips` for consistency with the other two writers, or say in the
header that `alltrips.bin` takes the export's inferred type because the value
is already lossy at the source.

### F3 [NOTE] S-19's inference is sound, and its third argument is now measured

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 2156):

```
	mati[1]=autotrips.@per@.dbf, fields=otaz,dtaz,autoclass,@per@, pattern=ijm:v
```

**GISDK** (`DaySimOutputs.rsc` lines 660-666):

```gisdk
            m.UpdateFromTable({Table: tbl,
                               RowIDField: "otaz",
                               ColumnIDField: "dtaz",
                               CoreNameField: "CORE",
                               ValueField: per,
                               Method: "Add",
                               MissingIsZero: "true"})
```

**What differs**: nothing, on my reading. I read the `MATI`, `MPATTERN` and
`MOREONMATI` sections end to end and confirm the register's statement: they
define the letter-to-field alignment completely, work three examples, and never
address a cell written twice. The `IJM:V` alignment itself is confirmed --
"There may be one M to specify the starting matrix number", so `autoclass`
selects `mi.1.<autoclass>` and the period column supplies the value, which is
what `CoreNameField` plus `ValueField` reproduce.

I agree the read must ADD, and I would add a fourth argument to the register's
three: Cube's step 27 sorts its RECI `sort=otaz` specifically so that step 28
can read the file in origin order, which is a file laid out for a per-record
matrix load and not for a one-row-per-cell matrix.

The register's third argument is the one that carries the inference and it was
the only one stated qualitatively -- "a REPLACE would reduce the region's auto
demand to one trip per origin-destination-class cell, which is a defect no
model generation would survive unnoticed". Measured on the shipped 2020 run:

| period | rows | distinct (i,j,class) cells | ADD total | REPLACE total | ratio |
|---|---|---|---|---|---|
| h07 | 647,805 | 518,430 | 360,791.9 | 290,738.1 | 0.806 |
| h08 | 699,381 | 561,921 | 402,034.5 | 321,037.2 | 0.799 |
| md5 | 2,624,548 | 1,535,431 | 1,728,699.6 | 972,931.8 | 0.563 |
| h17 | 709,497 | 577,682 | 426,485.2 | 339,920.5 | 0.797 |
| ev2 | 814,825 | 641,487 | 506,189.5 | 391,516.7 | 0.773 |
| n11 | 1,407,289 | 967,550 | 760,910.1 | 573,528.2 | 0.754 |

**What it costs**: the argument survives but is weaker than written. A REPLACE
would not collapse regional demand -- it would remove 19 to 44 per cent of it,
because most origin-destination-class cells hold exactly one trip already and
the multi-trip cells keep their LAST trip rather than one nominal trip. A 20 to
44 per cent loss of auto demand would still be caught by any validation, so the
conclusion holds; the phrase "one trip per cell" overstates the magnitude and
should not be quoted as though it were a measurement.

**Registered?**: yes, S-19, and this note is an amendment to it rather than a
new item.

**Suggested fix**: replace S-19's third bullet with the measured range above,
and add the `sort=otaz` argument. Leave the substitution alone.

### F4 [NOTE] `DSO PNR Load Profile` adds a `loadstart <= 0` guard that Cube does not have

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 2297-2310):

```
              elseif (opurp=10)   ;depart P&R
                  loadend = deptime+1
                  if (loadstart <= loadend)
                      loop intv = loadstart, loadend
                          Load[loadindex][intv] = Load[loadindex][intv] + trexpfac
                      endloop
```

**GISDK** (`DaySimOutputs.rsc` lines 944-952):

```gisdk
        else if opurp = 10 then do
            loadend = r2i(nz(v_dept[i])) + 1
            // Index 0 is a lookup miss. Cube writes into ARRAY[0] and the
            // write is discarded; dropping it here is the same outcome.
            if loadindex <= 0 or loadstart <= 0 then continue
```

**What differs**: the `loadindex <= 0` half is D-13's documented index-0 guard
and is right. The `loadstart <= 0` half has no Cube counterpart. `loadstart`
can only be 0 before the first driving drive-to-park-and-ride leg in file
order, because every assignment to it is `arrtime + 1` with `arrtime` in
0..1439. In that window Cube would run `loop intv = 0, loadend`, discard the
index-0 write and then post `trexpfac` to minutes 1 through `loadend`; the
macro drops the whole contribution.

**What it costs**: nothing on either file available. I checked both the
delivered `from_client\DaySim Outs\_trip.tsv` and the converted 2020 run's
`_trip.tsv`: in both, the FIRST record of the sequential subset is a driving
drive-to leg, so the count of depart legs seen while `loadstart` is still 0 is
**zero in both cases**. The divergence is latent, not active, and it can only
ever touch `pnr_tot_load.txt`, which nothing reads.

**Registered?**: no. D-13 documents the index-0 guard and says nothing about
this one, so a reader of the register would conclude the index guard is the
only added condition.

**Suggested fix**: either drop `or loadstart <= 0` and let `loadstart = 0`
start the loop at 1 the way Cube effectively does (`for intv = Max(loadstart,1)
to loadend`), or add a sentence to D-13 recording the second guard and the
measurement above. The first is closer to the source.

### F5 [NOTE] Cube's `sort=otaz` on step 27's input is dropped, and it is safe to drop

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 1990):

```
       filei reci = alltrips.dbf, sort=otaz
```

**GISDK** (`DaySimOutputs.rsc` line 445): the table is opened with no ordering
at all.

```gisdk
    all = CreateObject("Table", {FileName: Args.AllTripsTable})
```

**What differs**: Cube's step 27 emits its nine period files in origin order.
The converted step emits them in `alltrips` order. Nothing in step 27 itself
carries state across records, so the sort affects only the row order of the
outputs.

**What it costs**: nothing. The sole consumer is step 28's matrix load, and
`UpdateFromTable({Method: "Add"})` is order-independent, so only the order of
floating-point additions within a cell changes. The reason Cube needs the sort
at all is that its `MATI` read advances with the I-loop and therefore wants the
records grouped by origin -- a Cube implementation constraint with no TransCAD
counterpart.

**Registered?**: no.

**Suggested fix**: one comment line beside the table open saying the sort is
Cube's matrix-read requirement and not a semantic one, so a later reader does
not add a sort back in and slow the step down for nothing.

### F6 [NOTE] Step 27's row filter tests mode and `dorp`, where Cube tests the derived `autoclass`

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 2078):

```
       if (autoclass>0 && trips>0)
```

**GISDK** (`DaySimOutputs.rsc` lines 449-452):

```gisdk
    keep = "trexpfac > 0 and (mode = 3 or mode = 4 or mode = 5 or " +
           "(mode = 9 and (dorp = 11 or dorp = 21 or dorp = 12 or " +
           "dorp = 22 or dorp = 13 or dorp = 23)))"
```

**What differs**: Cube filters on the computed class, the macro on the inputs
that compute it. The two agree for every `votclass` in 1, 2 or 3. They diverge
for `votclass = 0` or null on a mode 3, 4 or 5 row: Cube computes
`(0-1)*3 + 1 = -2` and rejects the row, and the macro keeps it and writes a
negative `autoclass` that would match no core in step 28.

**What it costs**: nothing from this pipeline. Step 26 assigns `votclass` on
every row it writes and the shipped `alltrips.bin` confirms it -- 3,377,116 /
3,076,510 / 2,807,487 in classes 1, 2 and 3, with nothing in class 0 and no
nulls. The gap matters only if `alltrips.bin` were ever produced by something
other than `DSO All Trips`.

**Registered?**: no.

**Suggested fix**: add `and votclass >= 1` to the filter string, which cannot
change a row on this pipeline and closes the case Cube closes.

### F7 [NOTE] Two dead source constructs in step 29 are correctly not carried

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 2220-2223 and 2279-2282):

```
        array Trips=10,10
        array Load=200,1440     ;something > number of P&R lots, x num of intervals
        array TotLoad = 200, TotTours = 200    ;something > number of P&R lots
        array price=1440
...
          if (mode=1-10 && pathtype=0-9)
              _pti = pathtype+1
              Trips[mode][_pti] = Trips[mode][_pti] + trexpfac
          endif
```

**GISDK**: neither is present. `array price=1440` is declared and never
touched, and step 29's `Trips` accumulator is built on every record and then
never printed -- the end-of-file block at lines 2316-2330 reports only
`TotLoad`, `MaxLoad` and `TotTours`. Step 26 does print its identically shaped
accumulator, which is what makes this one easy to mistake for a missing output.

**What it costs**: nothing. Omitting an accumulator whose only consumer does
not exist cannot move a number.

**Registered?**: no, and it does not need a register entry. Recorded so that a
future reviewer comparing the two `mode=1-10 && pathtype=0-9` tests -- one
converted, one not -- does not read the difference as an omission.

**Suggested fix**: a comment in `DSO Park And Ride Trips` naming both, in the
style the file already uses for I-17's dead `tollclass`.

### F8 [NOTE] The `@tolls.codeN@` line-activation mechanism does not convert, and is inert at `ntc = 3`

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 59, 71-84 and 2163-2173):

```
tolls.ntc = 3
...
	if (tolls.ntc >= 1)
		tolls.code1 = ' '
	...
		tolls.code1 = ';'
...
	@tolls.code1@ mw[01] = mi.1.01
	...
	@tolls.code3@ mw[09] = mi.1.09 + mi.1.12 ;add TNC HOV3+ trips - high vot
```

**GISDK** (`DaySimOutputs.rsc` lines 672-681): all nine cores are built
unconditionally and the fold is unconditional.

**What differs**: Cube can switch its value-of-time classes off one at a time
by making the token expand to a semicolon, which comments the line out. The
conversion has no equivalent: three classes are structural.

**What it costs**: nothing on this delivery or on either horizon scenario, all
of which set `tolls.ntc = 3`, so all three tokens expand to a blank and every
line is live. It would cost a run at `tolls.ntc = 1` or `2`, which this
conversion cannot express.

**Registered?**: no, in this file. The mechanism is deck-wide rather than
specific to step 28, so if it is registered it belongs as a single entry
covering every `@tolls.codeN@` site in the deck.

**Suggested fix**: one register entry, inert-mechanism class, naming
`tolls.ntc` and the line-commenting tokens as a source configurability the
conversion fixes at 3.

### F9 [NOTE] Three small carry-overs that change no number

**a. Cube's `dec=9*4` on the output matrices becomes `DataType: "Float"`.**
Cube line 2157 is `mato[1]=autotrips.@per@.mat, mo=1-9, dec=9*4`, four decimals
on each of nine matrices; the macro writes float32 (`DaySimOutputs.rsc` line
646). On cell values in the range this model produces the two are comparable in
precision, and the matrix feeds an assignment whose own convergence tolerance is
1.2e-4 to 2.0e-4 relative, so neither storage choice is the binding constraint.
Not registered.

**b. The three text logs change format.** Cube writes `persontripslog.txt` with
`list=_iter(3), mode(3), pathtype(3), _trips(12)` and `vehtripslog.txt` with
`list=_iter(3), ' @per@', aclass(3), _vtrips(12)`, both fixed width; the macro
writes both space separated with `WriteArraySeparated`. U-09 covers exactly
this change for `pnr_tot_load.txt` and does not mention the other two, which
have the same justification (nothing reads them) and the same values. The two
header lines are reproduced verbatim from deck lines 48-52, checked
character for character.

**c. The working `.bin` files are deleted and their `.DCB` dictionaries are
not.** `DaySimOutputs.rsc` lines 292, 345, 459, 577, 793 and 802 all call
`DeleteFile(work)` on the `.bin` only, and the shipped run has
`_work_alltrips.DCB`, `_work_autotrips.DCB` and `_work_pnrtrips.DCB` left in
the output folder with no data file beside them. Harmless -- the next `Export`
rewrites both -- but the file goes to some trouble to delete stale `.DCC`
dictionaries in `Model Open Text Table` for exactly the reason that a stale
dictionary can win over a changed file, and the same care is not taken here.

### F10 [NOTE] `INCLUSIVE_RANGES.md` mislabels the step-29 membership test

**Register** (`analysis\INCLUSIVE_RANGES.md` lines 53-54):

```
| 2279 | `mode = 1-10` | range | Auto trips by period |
| 2279 | `pathtype = 0-9` | range | Same test |
```

Line 2279 is inside step 29, the park-and-ride block, not step 27 "auto trips
by period" -- that is line 1952, listed two rows above with the same
description. Both tests themselves are catalogued correctly as ranges and both
are handled correctly in the code (line 1952's as an explicit four-part bound
in `DSO All Trips`, line 2279's not carried at all because it feeds the dead
accumulator in F7). Only the description column is wrong. No sweep entries are
missing for this line range: I re-read lines 1846-2332 for membership syntax
and found the six the sweep lists (1952 twice, 2279 twice, 2285, 2293) and no
others.

**Suggested fix**: change the description on the two 2279 rows to
"Park-and-ride trips, dead accumulator".

## Constants cross-check (R6.1, for lines 1846-2332)

Every hardcoded number in the Cube range accounted for. Present in the macro
unless a parameter is named.

| Cube line | constant | where it lands |
|---|---|---|
| 1854 | `zones` | `Model Zone IDs` off the network centroids (U-06) |
| 1912, 2220 | `array Trips=10,10` | the `1-10` / `0-9` bounds, line 324 |
| 1938 | `@iter.s@` | `Args.DaySimSampleRate` = 1 (I-18) |
| 1941 | `max(1.00, vot)` | line 311, literal `1.0` |
| 1942 | 7.23 | `Args.VOTClassBreak1` (D-10) |
| 1944 | 16.85 | `Args.VOTClassBreak2` |
| 1943/45/47 | classes 1, 2, 3 | lines 312-314 |
| 1959-1960 | loops 1-10, 0-9 | `MPKEY` window, line 324 |
| 1980-1988 | seghr 7,8,9,10,15,16,17,18,20 | line 442, literal array |
| 2009 | `tollclass = 1` | comment only (I-17) |
| 2023/26/29 | `(votclass-1)*3 + 1|2|3` | lines 472-474 |
| 2024/27/30 | 1.0, 0.5, 0.3 | lines 480-482, literals (see F1) |
| 2035-2053 | classes 10, 11, 12 | lines 475-477 |
| 2036/40/44/48/53 | 1, 1, 0.5, 0.5, 0.25 | lines 483-485 |
| 2055/2066 | class 0, trips 0 | lines 478, 486 |
| 2085-2086 | 0.0001 | lines 493-494 |
| 2088 | `+ 24` | line 494 |
| 2096 | `arrhr = 24` | line 496 |
| 2102 | `n11 = 1` | line 520, `Constant 1.0` |
| 2103 | `loop s=1,8` | line 521 |
| 2112 | `max(0, n11)` | line 543 |
| 2157 | `mo=1-9` | `DropCores`, line 681 |
| 2157 | `dec=9*4` | not carried, `DataType: "Float"` (F9a) |
| 2167 | `40/60` | line 677, literal (see F1) |
| 2177 | `loop aclass=1,9` | line 685 |
| 2208-2212 | `fail=0,0,0`, the four lookup/result pairs | `DSO Read PNR Lookup`, `DSO PNR Index` |
| 2221-2222 | 200, 1440 | `max_lots`, `minutes`, lines 769-770 |
| 2223 | `array price=1440` | not carried, dead (F7) |
| 2264-2265 | 1440, 180 | `+ 1260` and the 1440 wrap, lines 872-873 |
| 2275 | `opurp=10 || dpurp=10` | line 786 |
| 2285, 2293 | `mode=3,4,5` | lines 889, 452 |
| 2294/2297 | `dpurp=10`, `opurp=10` | lines 931, 939, 944 |
| 2295/2298 | `+ 1` | lines 940, 945 |
| 2317 | `loop 1,200` | line 987 |
| 2321 | `loop 1,1440` | line 992 |

Nothing dropped. Two entries (`dec=9*4`, `array price`) are deliberately not
carried and are covered by F9a and F7.

## Inclusive-range check (R6.2 item 2, for lines 1846-2332)

Six membership tests in range, all six in `INCLUSIVE_RANGES.md`, none
mistranslated as subtraction or as a list-versus-range confusion.

| Cube line | test | kind | converted as |
|---|---|---|---|
| 1952 | `mode = 1-10` | range | `md >= 1 and md <= 10`, line 324 |
| 1952 | `pathtype = 0-9` | range | `pt >= 0 and pt <= 9`, line 324 |
| 2279 | `mode = 1-10` | range | not carried, dead accumulator (F7) |
| 2279 | `pathtype = 0-9` | range | not carried, dead accumulator (F7) |
| 2285 | `mode = 3,4,5` | list | `mode = 3 or mode = 4 or mode = 5`, line 889 |
| 2293 | `mode = 3,4,5` | list | same filter, line 889, plus `dorp <> 1` at line 937 |

The `pathtype = 0-9` pair is the one that starts at zero and therefore the one
a subtraction mistranslation would hide, since `0-9` read as arithmetic is -9.
It is handled as a bound and the shipped `persontripslog.txt` proves pathtype 0
survives (the `1 6 0 17` row).

## What was checked and found clean

- Both of the brief's GISDK traps. No `if v = null` on anything that could be a
  vector: the only `= null` tests in the file are on `GetFileInfo` returns
  (scalars), on `Args.(...)` lookups (scalars), on `parts` from `ParseString`
  (an array), on `load[loadindex]` (an array slot) and on `prof` (an array).
  One `AddFields` per table: `DSO All Trips` line 302 is the file's only
  `AddFields` call, and it declares all three fields together; every other
  table is built with `CreateObject("Table", {Fields: ...})`.
- Every `Args.` name in the file resolves in `sacsim23.parameters`:
  `DaySimTrips`, `DaySimPersons`, `PNRLookup`, `Links`, `Iteration`,
  `PersonTripsLog`, `VehTripsLog`, `WorkersStudentsByTAZ`, `AllTripsTable`,
  `periods`, `VOTClassBreak1`, `VOTClassBreak2`, `OutputFolder`, `PNRTrips`,
  `PNRTotLoad`, `DaySimSampleRate`, and the nine `AutoTrips<Suffix>Table` plus
  nine `AutoTrips<Suffix>` pairs. `Model Period Suffix` produces `H07`, `H08`,
  `H09`, `Md5`, `H15`, `H16`, `H17`, `Ev2`, `N11`, and all eighteen exist.
- The nine highway periods are the right nine in the right order
  (`Args.periods` = h07 h08 h09 md5 h15 h16 h17 ev2 n11), and `seghr[s]` /
  `seghr[s+1]` bound them as 7-8, 8-9, 9-10, 10-15, 15-16, 16-17, 17-18, 18-20
  with n11 the remainder, which matches Cube's array element for element.
- The three value-of-time classes and their mapping onto the nine assignment
  cores, in the order step 47 reads positionally.
- `p_r_lookup.dat`'s column order against `Initialization.rsc`'s writer (deck
  line 445, `list=recno, di.2.zone, di.2.pnrcap, pno, di.2.sta_node`), which is
  PRindex, ZoneID, Capacity, ParcelID, Sta_Node and is what
  `DSO Read PNR Lookup` parses.
- `RECO` bare-name binding in all three RECI blocks, against each block's
  `FIELDS=` list and against the absence of RECI variables on a delimited text
  file. Step 27's `n11` is the one that looks like a trap and is not: `ro.n11`
  appears at line 2123, so the bare `n11 = 1` at line 2102 is a scratch
  variable, which is how the macro treats it.
- `r2i` truncation, confirmed against the GISDK reference
  (`RealToInt (12.3) returns 12`), which is what the `MPKEY` decode depends on.
- Cube's `IF (I=0)` semantics, confirmed against Bentley's worked example, which
  is what says the three RECI blocks do not double-count their last record.
- Cube's `LOOKUP` defaults, confirmed against the Bentley page:
  `INTERPOLATE` defaults false, `FAIL[3]` defaults 0 and is set to 0 here, so a
  parcel that is not a lot returns 0 and there is no interpolation to
  reproduce.
