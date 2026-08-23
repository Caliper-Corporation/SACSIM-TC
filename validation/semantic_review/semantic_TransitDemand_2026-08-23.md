# Semantic review -- TransitDemand.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 4232-4536
Reviewed 2026-08-23. Register ids already covering this file: D-03, D-23,
D-24, I-30, I-31 (and S-19 by inheritance, on the `pattern=ijm:v` read).

## Verdict

**0 ERRORs, 1 WARNING, 7 NOTEs.** The file faithfully reproduces all six of
its Cube blocks. Every formula, bin boundary, override condition, coefficient
and membership test in the range was checked against the Cube text and agrees.
The two things the task flagged as most at risk both hold up under independent
re-derivation: **D-23's `RECO` bare-name reading is correct** (Bentley's own
`RECOFIELDS` text states both halves of the rule and the same-name auto-copy
that the reading depends on), and **the airport proration in step 59 is
transcribed exactly**, including the direction-to-factor-set pairing, the
nine-into-five fold, and the fact that the availability test reaches only the
denominator (D-24). The step's own run log on `mtp_2035` confirms the D-24
magnitude arithmetically: under full availability the spread conserves the
one-directional daily total exactly, because `patot + aptot = grtot`, and the
logged 885.175 -> 896.28 is the +1.25 per cent the register states.

The single WARNING is that Cube's declared output field widths and decimal
counts are not carried anywhere in this file: the trip table's 27 column types
are inferred by TransCAD from the delivered data instead. It is inert on this
delivery in every column that is read, and it is the one place where a Cube
behaviour is silently *not* reproduced.

Six register claims were checked against the delivered data and the produced
tables, and all six are correct as written.

## Block-by-block

### 4232-4306 -- `PGM=MATRIX` "create trip.dbf from Daysim trip table" -> `TD Trip Table`

**Cube.** `RECI = _trip.tsv` with `delimiter[1]=' ,t'`. `RECO[1] = ?_trip.dbf`
declaring 27 fields with explicit widths. Record 1 is the header: the block
walks `reci.cfield[f]` and stores the position of each of the 27 names, and
writes nothing. Every later record is copied field by field with `ro.X =
val(reci.cfield[f_X])` and written with `write reco=1`. So every trip in the
file, transit or not, lands in `?_trip.dbf`, and the `id` column of the TSV is
the one column the RECO does not declare. `array persons=27,27` is declared and
never referenced.

**GISDK.** `Model Open Text Table` opens the TSV (type "CSV", tab delimiter,
`.DCC` deleted first), the 27 names are checked present, the target `.bin` is
deleted, and `trips.Export({FieldNames: cols})` writes them in Cube's order.
Throws if the row count is zero or the column count is not 27.

**Agree.** Cube looks names up in the header so column order in the file does
not matter; the GISDK selects by name for the same reason. The header row is
excluded both ways. `id` is dropped both ways. Verified on the produced file:
`trip.bin` holds 10,488,479 records and exactly the 27 declared columns in
order. Cube's field *widths* are the one thing not carried -- see W1.

### 4309-4313 and 4510-4514 -- `PGM=NETWORK`, `log var=_zones` -> folded away

Token runs whose only purpose is to publish the zone count. `Model Zone IDs`
supplies it directly. U-06's case, already registered.

### 4319-4408 -- `PGM=MATRIX` "create transit trip table by time period" -> `TD Trips By Period`

**Cube.** `RECI = ?_trip.dbf, sort=otaz`. Six `RECO` outputs: five period files
with `fields=id,otaz,dtaz,pathtype,<per>` and a sixth,
`transittrips.all.dbf`, with `fields=tour_id,otaz,dtaz,pathtype,all`.

Everything is inside `if (ri.mode=6 && ri.trexpfac>0)`. Then:

- `trips = ri.trexpfac`.
- `pathtype = ri.pathtype`, and `if (ri.pathtype=0) pathtype=1`. **D-23**, see
  below.
- `arrhr = ri.arrtm/60`, `dephr = ri.deptm/60`,
  `IF (ri.half=1) useTM = arrhr ELSE useTM = dephr`.
- `ro.am4` .. `ro.ni9` and `ro.all` are zeroed, then a six-branch
  `IF/ELSEIF` chain sets `ro.all` to 1 for `[5,9)`, 2 for `[9,15)`, 3 for
  `[15,18)`, 4 for `[18,20)`, 5 for `>= 20`, and 5 again for `[0,5)`. A
  `useTM` outside all six leaves `ro.all = 0`.
- Two unconditional overrides then run in written order:
  `IF (ri.half=1 && useTM < 15 && ri.pathtype=5 && ri.dpurp=1) ro.all=1` and
  `IF (ri.half=2 && useTM >= 15 && useTM <= 24 && ri.pathtype=5 && ri.opurp=1)
  ro.all=3`.
- `IF (ro.all=N) ro.<per_N> = trips` for N = 1..5.
- `if (ro.<per> > 0) write reco=<p>` for the five, then `write reco=6`
  unconditionally.

Note `array seghr=5` holding 5, 9, 15, 18, 20 is declared and never read; the
boundaries are hardcoded in the `IF` chain instead.

**GISDK.** `SelectByQuery({Filter: "mode = 6 and trexpfac > 0"})` on
`trip.bin`, exported to a scratch table carrying the ten columns the block
needs. One `AddFields` call adds `id`, `all`, `CORE` and the five period
columns. Then the vectorised form:

```gisdk
v_use = if v_half = 1 then nz(w.arrtm) / 60 else nz(w.deptm) / 60
v_all = if v_use >= 5 and v_use < 9 then 1
        else if v_use >= 9 and v_use < 15 then 2
        else if v_use >= 15 and v_use < 18 then 3
        else if v_use >= 18 and v_use < 20 then 4
        else if v_use >= 20 then 5
        else if v_use >= 0 and v_use < 5 then 5
        else 0
v_all = if v_half = 1 and v_use < 15 and v_pt = 5 and v_dp = 1 then 1 else v_all
v_all = if v_half = 2 and v_use >= 15 and v_use <= 24 and v_pt = 5 and
           v_op = 1 then 3 else v_all
```

then `w.(tpers[p]) = if v_all = p then v_tr else 0`, a scoped `CORE` write per
path class, five `SelectByQuery(tper + " > 0")` exports, and one unscoped
export of all rows to `transittrips.all.bin`.

**Agree, on every clause.** The bin set, the bin order, the half-open
boundaries, the fall-through to 0, both overrides including the inert `<= 24`
upper bound, and the fact that both overrides read `ri.pathtype` (the input
value) and not the `pathtype` local. Because half is 1 or 2, the two overrides
are mutually exclusive and their order is immaterial, but they are written in
Cube's order anyway.

Cube's bin boundaries match BLOCK_MAP's resolved question 2 and section 3.5.1
of the documentation; **section 3.6.1's 10:00 boundary is the documentation
error, which is D-03 (RETIRED, documentation only). The code uses 9. Correct.**

`useTM <= 24` cannot bind. Measured on the delivered 2020 `_trip.tsv`: across
all 100,323 mode-6 trips, `deptm` runs 112 to 1439 and `arrtm` 0 to 1439, so
`useTM` is in `[0, 23.98]`. The comment in the file header says the same and is
accurate.

Verified on the produced tables: 51,787 + 87,412 + 58,191 + 19,399 + 25,222 =
242,011, which is exactly the row count of `transittrips.all.bin`, and no row
carries `all = 0`. So every transit trip binned, both in the conversion and,
by the same arithmetic, in Cube.

### D-23, re-derived from Bentley rather than taken on trust

The claim is that `pathtype = ri.pathtype` / `if (ri.pathtype=0) pathtype=1`
writes a LOCAL and not the `RECO` column. Bentley's `RECOFIELDS` entry
(`cube_voyager/matrix_program/222_control_statements.md` line 2014) states the
rule in one sentence:

> the `RO.` prefix of the RECO variable name can be omitted when referencing
> the variable in the script if the variable has no matching RECI variable and
> it is not referenced with the `RO.` prefix anywhere in the script

This block's `RECI` is `?_trip.dbf`, which the block above declared with
`pathtype` among its 27 fields, and the block reads `RI.pathtype` three times.
So condition (a) fails and the bare `pathtype` is an ordinary local. The
override never reaches the file. **The reading is correct.**

The same entry's preceding sentence is what makes the rest of the block work
at all, and it is worth stating because the whole D-23 argument rests on it:

> If a RECO variable name matches a variable in the RECI record, the `RO.name`
> variable will take on the same value as the matching `RI.name` variable each
> time a new RECI record is read.

That is why `ro.otaz`, `ro.dtaz`, `ro.tour_id` and `ro.pathtype` are never
assigned in the block and are nonetheless populated -- and why `RO.pathtype`
already holds the unmodified input value when the record is written.

Measured on the delivered 2020 `_trip.tsv`: of the 100,323 mode-6 trips,
pathtype 3 = 55,157, 4 = 40,943, 5 = 4,202, 0 = 21, and nothing else. That is
D-23's 21 and I-30's absence of pathtype 2, both exactly as the register
states. On `mtp_2035` the produced period tables carry 3 rows with
`pathtype = 0` and `CORE` null (2 in pm3, 1 in ev2) out of 242,011, again
matching the register.

### I-31, confirmed on the produced file

`id` is declared on all five period `RECO`s, assigned nowhere with or without
the prefix, and has no matching `RECI` field, so Bentley's rule leaves it
empty. `transittrips.all.dbf` declares `tour_id` instead, which does have a
matching `RECI` field and is therefore auto-populated. Both halves reproduce:
in `transittrips.am4.bin` (51,787 rows) `id` is null on every row, and in
`transittrips.all.bin` (242,011 rows) `tour_id` is null on none.

### 4413-4506 -- `PGM=MATRIX` "create airport transit trip matrix by time period" -> `TD Airport By Period`

**Cube.** `mati[1..5]` are the five general-class transit skims,
`mati[6] = transittrips.airport.mat`. `zdati[1] = todfactors.txt` with
`ap_pa = 15, ap_ap = 16`.

On `i = 1` only, the nine highway TOD factors fold into five transit ones as
`1+2+3`, `4`, `5+6+7`, `8`, `9`, separately for the two directions, and
`patot`, `aptot` and `grtot = patot + aptot` are formed. Those persist for the
rest of the run.

Per origin: `mw[1] = mi.6.1`, `mw[2] = mi.6.1.t`, `mw[3] = mw[1] + mw[2]`.
Inside `jloop`, guarded by `if (mw[3] > 0)`:

- Five `if (mi.p.1 = 0.01-300)` tests. The FIRST one sets `patotav = pa_am4`
  with an `else patotav = 0`; the other four ADD.
- `if (patotav > 0) pafac = mw[1] * patot / (patotav * grtot) else pafac = 0`,
  and the mirror for `apfac`.
- `mw[4..8] = pa_<per> * pafac + ap_<per> * apfac`, written for all five
  periods with no availability gate. That is D-24.

**GISDK.** Same fold table, `fold = {{1,2,3},{4},{5,6,7},{8},{9}}`, over
`Model Read TOD Factors`, whose positional parse puts `ap_pa` at file column 15
and `ap_ap` at 16 (names index 13 and 14, `+2` for the Z and Period columns).
Verified against `todfactors.txt`: 9 rows keyed 1-9 named a1, a2, a3, md, p1,
p2, p3, ev, ni, with `ap_pa` and `ap_ap` as the last two columns.

`wk.PA := air.Trips`, `wk.AP := t_air.Trips` off `Transpose`, `wk.TOT :=
wk.PA + wk.AP`. `PATOTAV`/`APTOTAV` accumulate over the five periods from a
zeroed start (`Model New Matrix` writes `:= 0` into every core). Then

```gisdk
wk.PAFAC := if wk.TOT > 0 and wk.PATOTAV > 0
            then wk.PA * patot / (wk.PATOTAV * grtot) else 0
out.(tpers[p]) := pa[p] * wk.PAFAC + ap[p] * wk.APFAC
```

**Agree, term for term.** The direction pairing is right: `mw[1]` is the
production-to-attraction matrix and takes `pa[]` and `patot`; `mw[2]` is its
transpose and takes `ap[]` and `aptot`. The fold is the AUTO nine-period
division and not the transit one, as coded. All five outputs are written
unconditionally, so D-24 is reproduced rather than fixed.

Cube's outer `if (mw[3] > 0)` becomes the `wk.TOT > 0` conjunct on both
factors: where it fails both factors are 0 and all five outputs are 0.

**The skim core is addressed by name and it is the right one.** Cube's
`mi.p.1` is core 1 of `skim.tran.<per>.mat`, and the deck's own skim block
(line 1122) declares that file as
`mo=1-11, name=ivtt@trper@,railt@trper@,...`, so core 1 is the in-vehicle
time. The converted skim writes the same eleven quantities under the same
names but in the engine's order, and `Model Transit Class` gives the general
class an empty `CoreSuffix`, so `"ivtt" + tper` is exactly `ivtt<per>`. The
file guards this with an explicit core-name check and a Throw.

**The `0.01-300` test is an inclusive range and is converted as one.**
`INCLUSIVE_RANGES.md` now carries all five (deck lines 4437, 4443, 4448, 4453,
4459) and the file's header note that the R0.3 sweep counted 25 where the true
count is 30 is correct; the sweep file has been corrected.

**The null case takes the `else` branch, which is what Cube's missing-is-zero
gives.** This is load-bearing: the general-class transit skim genuinely holds
nulls on unserved pairs (`skim_grid_2026-08-16.txt` counts 3,571,637 served
pairs of 2315^2 for 2020 am4, and its own header note says the masked classes
lose that count *because* `tnw6` writes 0 into masked cells and "destroys the
nulls"). If a null condition propagated to null, one unserved period would
poison `PATOTAV` for the whole cell. It does not: the same
`if <core> > 0 then ... else 0` construct in `TransitSkimming` is what writes
those zeros, so the `else` branch is taken on a null.

**Arithmetic check against the run log.** Under full availability
`PATOTAV = patot` and `APTOTAV = aptot`, so the five outputs sum to
`PA*patot/grtot + AP*aptot/grtot`, and since `patot + aptot = grtot` exactly,
that conserves the ONE-DIRECTIONAL daily total. The `mtp_2035` log reads
`daily both directions 1770.35, spread across the five periods 896.28`, so
one-directionally 885.175 -> 896.28 = **+1.25 per cent**, which is exactly
D-24's stated magnitude and confirms both that the mechanism fires and that no
cell is being zeroed out by null propagation.

### 4526-4536 -- `PGM=MATRIX` "combine regular transit trips and airport transit trips" -> `TD Combine`

**Cube.** Per period: `mati[1] = transittrips.@per@.dbf, fields=otaz,dtaz,
pathtype,@per@, pattern=ijm:v` (note `id` is deliberately absent from FIELDS),
`mati[2] = transittrips.airportod.mat`, `mato[1] = transittrips.@per@.mat,
mo=1-4, name=allpath,loc,lrt,prem`. Then

```
mw[01] = mi.1.1 + mi.2.@per@
mw[02] = mi.1.3
mw[03] = mi.1.4
mw[04] = mi.1.5
```

**GISDK.** `Model New Matrix` with cores `allpath, loc, lrt, prem` in that
order, `UpdateFromTable({RowIDField: "otaz", ColumnIDField: "dtaz",
CoreNameField: "CORE", ValueField: tper, Method: "Add", MissingIsZero:
"true"})`, then `m.allpath := m.allpath + apod.(tper)`.

**Agree.** The pathtype-to-core mapping in `TD Path Class Cores` -- 1 to
`allpath`, 3 to `loc`, 4 to `lrt`, 5 to `prem` -- is exactly Cube's `mi.1.1`,
`mi.1.3`, `mi.1.4`, `mi.1.5`, and `mi.1.2` is never addressed, which is I-30.
The core NAMES matter more than their order, because the assignment block at
deck line 4734 addresses them by name (`tripsij[1]=mi.1.loc`,
`[2]=mi.1.lrt`, `[3]=mi.1.prem`, `[4]=mi.1.allpath`); the conversion uses
Cube's names unchanged and `TA Class Core` matches on the Args suffix rather
than on position, so producer and consumer cannot drift.

The airport matrix joins `allpath` only, as Cube does.

`Method: "Add"` is S-19's inference carried over from step 28, which is right:
the table holds one row per trip. Verified on the run log -- pm3's logged
`loc 32486 lrt 17664 prem 8039` are the exact row counts of
`transittrips.pm3.bin` (32,486 / 17,664 / 8,039), which they could only be
under an ADD with `trexpfac = 1`, and `allpath 151.04` is airport demand alone.
The 2 pm3 rows with `pathtype = 0` and null `CORE` landed nowhere. **D-23's
drop is reproduced, and confirmed against produced output rather than
asserted.**

## Findings

### F1 [WARNING] Cube's declared output field widths and decimal counts are not carried, and the trip table's column types are inferred from the data instead

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 4236-4238, 4335-4340, 4419-4420, 4528-4530):

```
RECO[1]=?_trip.dbf, fields=tour_id(12),hhno(12),pno(2),day(2),tour(2),half(2),
    tseg(2),tsvid(2),opurp(2),dpurp(2),oadtyp(2),dadtyp(2),opcl(8),otaz(4),
    dpcl(8),dtaz(4),mode(2),pathtype(2),dorp(4),deptm(6.2),arrtm(6.2),
    endacttm(6.2),travtime(6.2),travcost(6.2),travdist(6.2),vot(6.2),trexpfac(4)

fileo reco[1] = transittrips.am4.dbf, fields=id(8.0),otaz(5.0),dtaz(5.0),
                                             pathtype(3.0),am4(7.2)

mato=transittrips.airportod.mat, mo=4-8, name=am4,md6,pm3,ev2,ni9 dec=5*3

mato[1]=transittrips.@per@.mat, mo=1-4, dec=4*2, name=allpath,loc,lrt,prem
```

**GISDK** (`TransitDemand.rsc` lines 216-229, and `Utilities.rsc` line 198):

```gisdk
trips = RunMacro("Model Open Text Table", "tdtrip", Args.DaySimTrips, "\t")
...
out = trips.Export({FileName: Args.TripTable, FieldNames: cols})
```

```gisdk
NewMatrixInfo: {FileName: path, MatrixLabel: label, DataType: "Double", ...}
```

**What differs.** Cube declares a width and a decimal count on every output
column and on both matrix outputs. The conversion declares neither for the
trip table (TransCAD's delimited-text reader infers the type from the data) and
neither for the matrices (`Model New Matrix` is always `DataType: "Double"`).
Three concrete consequences, measured on the produced files:

- `trip.bin`'s `.DCB` shows `trexpfac`, `deptm` and `arrtm` all typed as
  4-byte **Integer**, because every value in the delivered file is integral.
  Cube's declaration is `trexpfac(4)` -- a width with no explicit decimal
  count. Bentley's mirrored help documents the `(w.d)` form and a default FORM
  of `10.2` (`222_control_statements.md` line 2016) but does not say what `d`
  becomes when only `w` is coded, so I will not state which Cube writes. What
  is certain is that the conversion's type comes from the DATA and Cube's comes
  from the DECLARATION, so the two are guaranteed to agree only while the data
  happens to be integral.
- `opcl` and `dpcl` are declared `(8)` but the delivered file carries 9-digit
  parcel ids (row 1 of the 2020 `_trip.tsv` has `opcl = 178900411`). Cube's
  8-wide field cannot hold them; the conversion writes them in full. **This is
  a Cube behaviour NOT reproduced.** It is inert: nothing in the deck reads
  `opcl` or `dpcl` after step 57.
- The two matrix outputs lose Cube's `dec=5*3` and `dec=4*2` fixed-point
  rounding. Cells differ by at most 0.005 in the demand matrices, and only in
  `allpath`, since every other core is a whole count.

`tour_id` is a fourth instance: declared `(12)` by Cube, inferred as 4-byte
Integer here. Nothing reads it numerically.

**What it costs.** **Nothing on this delivery, in every column that is read.**
`trexpfac` is 1 on all 9,467,559 rows of the delivered 2020 `_trip.tsv` (I-18,
re-measured here: 0 mode-6 rows have `trexpfac <= 0`, and the sum of the period
column equals the row count in all five produced tables), and `deptm` /
`arrtm` are whole minutes on every mode-6 row. It becomes live the moment
`iter.s` rises above 1 and DaySim writes a fractional expansion factor: the
inferred type would then be Real and carry the fraction, where Cube's declared
field may not. That is the same latent case I-18 already flags for step 26,
approached from the other side.

**Registered?** No. I-18 covers step 26 substituting the sampling rate for
`trexpfac`; nothing covers the output field formats.

**Suggested fix.** Do not change the code. Register it: one entry saying that
Cube's `RECO` widths and `MATO dec=` specifications are not carried, that the
column types of `?_trip.dbf`'s replacement are inferred from the data, and
that the divergence is inert while `iter.s = 1` and every read column is
integral. If it is ever wanted live, `Export` accepts an explicit field
specification and `Model New Matrix` could take a decimal count.

### F2 [NOTE] Cube's per-origin re-zeroing of the `MW` work matrices is undocumented, and step 59 depends on it

**Cube** (lines 4482-4501): `mw[4]` through `mw[8]` are assigned only inside
`jloop { if (mw[3] > 0) { ... } }`. Nothing assigns them where the guard fails.

**GISDK** (`TransitDemand.rsc` lines 500-511): `PAFAC` and `APFAC` are 0 where
`wk.TOT <= 0`, so all five output cores are 0 there.

**What differs.** Nothing, under the reading the conversion took. Bentley's
mirrored help says variables are "initialized to zero (or blank) before the
I-loop" (`221_using_the_matrix_program.md` line 64) and separately "set to zero
at the beginning of the I-loop" (`222_control_statements.md` line 2889), and it
does not settle whether `MW` work matrices are re-zeroed on each origin. The
block itself proves scalars are NOT re-zeroed -- `pa_am4` and its siblings are
computed under `if (i=1)` and used for every later origin. If `MW` behaved the
same way, every origin after the last one with airport demand would inherit
that origin's row in `mw[4..8]`, which the model plainly does not do. Per-origin
zeroing is the only workable reading and it is what the conversion implements.

**What it costs.** Nothing. Recorded so a future session does not re-open it.

**Registered?** No.

**Suggested fix.** None. Worth one line in the register alongside D-24.

### F3 [NOTE] `sort=otaz` on step 58's input is not reproduced

**Cube** (line 4333): `filei reci = ?_trip.dbf, sort=otaz`.

**GISDK**: `TD Trips By Period` reads `trip.bin` in file order.

**What differs.** The row order of the six output tables. Step 60 reads them
with `pattern=ijm:v` and sums into a matrix, so order cannot reach a number,
and `transittrips.all.dbf` is read by nothing.

**What it costs.** Nothing.

**Registered?** No.

**Suggested fix.** None.

### F4 [NOTE] The five bin boundaries are hardcoded in the macro, and Cube declares an unused array holding exactly them

**Cube** (lines 4324-4331):

```
array seghr=5, tripseg=5
seghr[ 1]= 5
seghr[ 2]= 9
seghr[ 3]= 15
seghr[ 4]= 18
seghr[ 5]= 20
```

`seghr` and `tripseg` are then referenced nowhere; the `IF/ELSEIF` chain
hardcodes 5, 9, 15, 18 and 20 instead.

**GISDK** (`TransitDemand.rsc` lines 314-319): the same five numbers, inline in
the vector conditional.

**What differs.** Nothing numerically. The conversion reproduces the
hardcoding, which is right by the project's rule, and drops the dead array,
which cannot change a value.

**What it costs.** Nothing. Noted only because the deck's own author clearly
intended a table, so a reader may go looking for one.

**Registered?** No.

**Suggested fix.** None.

### F5 [NOTE] The D-23 drop relies on undocumented `UpdateFromTable` behaviour, and that behaviour is now verified rather than assumed

**GISDK** (`TransitDemand.rsc` lines 582-588): `CoreNameField: "CORE"`, where
`CORE` is null on any row whose pathtype is not 1, 3, 4 or 5.

**What differs.** Nothing. TransCAD's documentation does not say what
`UpdateFromTable` does with a null core name, and D-23's whole reproduction
depends on it silently skipping the row rather than throwing or inventing a
core.

**Evidence it does skip.** On the `mtp_2035` run, `transittrips.pm3.bin`
carries 58,191 rows of which 2 have `pathtype = 0` and `CORE` null, and the
step's own log line reads `TransitDemand pm3 demand: allpath 151.04 loc 32486
lrt 17664 prem 8039` -- the three class totals are the exact row counts of the
non-null-CORE rows, and `allpath` is airport demand alone. The same holds for
ev2's one null row. So the rows are dropped, the step does not throw, and the
`3 DROPPED, D-23 / I-30` log line is accurate.

**What it costs.** Nothing today. If a future TransCAD build made a null core
name an error, this step would throw on any pathtype-0 trip.

**Registered?** D-23 states the outcome but not that it rests on an
undocumented API behaviour.

**Suggested fix.** None needed. If belt-and-braces is wanted,
`UpdateFromTable` accepts a `Filter`, so `Filter: "CORE <> null"` would make
the drop explicit without changing a number. Add the evidence above to D-23.

### F6 [NOTE] `nz(w.arrtm) / 60` divides an Integer column, and the bins survive it only because every boundary is an integer

**Cube** (lines 4353-4354): `arrhr = ri.arrtm/60`, `dephr = ri.deptm/60`.

**GISDK** (`TransitDemand.rsc` line 310):

```gisdk
v_use = if v_half = 1 then nz(w.arrtm) / 60 else nz(w.deptm) / 60
```

**What differs.** `trip.bin`'s `.DCB` types `arrtm` and `deptm` as 4-byte
Integer (F1). Whether GISDK promotes to Real here or truncates, the binning
result is identical, because every boundary in the chain (5, 9, 15, 18, 20, 0)
and in both overrides (15, 24) is a whole number, and `floor` preserves a
half-open interval `[a, b)` with integer endpoints.

**What it costs.** Nothing. It would cost something the day a boundary became
fractional -- a half-hour shoulder, say -- and the failure would be silent.

**Registered?** No.

**Suggested fix.** None. A comment on that line saying the boundaries must stay
integral would be cheap insurance.

### F7 [NOTE] The delimiter set narrows from "space, comma or tab" to tab

**Cube** (line 4233): `FILEI RECI = _trip.tsv, delimiter[1]=' ,t'`.

**GISDK** (`TransitDemand.rsc` line 216): `RunMacro("Model Open Text Table",
"tdtrip", Args.DaySimTrips, "\t")`.

**What differs.** Cube accepts space, comma or tab as a separator; the
conversion accepts tab only. Verified on the delivered file: it is
tab-separated with CRLF line endings and every one of the 28 columns is
numeric, so no value contains a space or a comma and the two readings are
identical. DaySim writes it that way because `OutputTripDelimiter=9`.

**What it costs.** Nothing.

**Registered?** No; `Model Open Text Table` is U-13's consolidation and the
delimiter is passed by each caller.

**Suggested fix.** None.

## Cross-checks run, with results

| Check | Result |
|---|---|
| Compiles | Clean against TransCAD 10.0 build 40755 (`rscc`). Six lint hits, all `array-append-is-quadratic` on arrays of length 3 to 8; none is a finding |
| `grep "= null then"` (the first-wave trap) | 13 hits, every one on a string, an `opts` array from `GetFileInfo` / `GetDirectoryInfo`, or an Args path. **No accumulator holds a Vector or a matrix currency.** `pa`, `ap`, `counts` and `cores` accumulate with `x = x + {v}`, which is plain array append and correct |
| `AddFields` calls per table | One, on `w`. Correct |
| Inclusive ranges in 4232-4536 | Five, all `mi.p.1 = 0.01-300`, all catalogued in `INCLUSIVE_RANGES.md` (lines 59-63), all converted as `>= 0.01 and <= 300`. No sixth missed: every other test in the range is a plain comparison |
| `RECO` bare names | Two candidates. `pathtype` -- bare, has a matching RECI field, so it is a local (D-23, confirmed). `all` -- no matching RECI field, but referenced as `ro.all` throughout, so the prefixed form is used and there is no ambiguity. `id` -- never referenced in either form, hence empty (I-31, confirmed on the produced `.bin`) |
| Args names resolve | All 13 families present in `sacsim23.parameters`: `DaySimTrips`, `TODFactors`, `TransitTripsAirport`, `TranSkim{Am4,Md6,Pm3,Ev2,Ni9}All`, `DemandFolder`, `TripTable`, `TransitTrips<Sfx>Tab` (5), `TransitTrips<Sfx>` (5), `TransitTripsAirportOD`, `TransitTripsAll` |
| Constants cross-check (R6.1) | Every hardcoded number in 4232-4536 appears in the macro: bin boundaries 5/9/15/18/20/0; override constants 15, 24, 5, 1, 2; `mode = 6`; `trexpfac > 0`; the fold `1+2+3 / 4 / 5+6+7 / 8 / 9`; `0.01` and `300`; matrix numbers 1, 3, 4, 5; the five period names; TOD columns 15 and 16 (positional, in `Model Read TOD Factors`). **Nothing dropped.** The only Cube numbers NOT carried are the field widths and `dec=` counts, which is F1 |
| Period sets | `Args.transitPeriods = {am4, md6, pm3, ev2, ni9}` in Cube's order; `Args.periods` is the nine highway periods in `todfactors` order. Both correct for this file |
| Register descriptions vs code and data | D-03 correct (9:00 boundary, doc error only). D-23 correct, counts re-measured (21 of 100,323 on 2020, 3 of 242,011 on 2035). D-24 correct, magnitude re-derived (885.175 -> 896.28, +1.25 per cent). I-30 correct (no pathtype-2 transit trip exists on the delivered data). I-31 correct on both halves (`id` null everywhere, `tour_id` populated everywhere). S-19's ADD inference holds here for the same reasons |
| Retired / retracted entries in the header | D-03 is RETIRED and the code reflects the resolution (9:00), not the disputed 10:00 |
