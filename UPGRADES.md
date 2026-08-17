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

The cost to know about: the link layer carries about 280 extra columns. That
is the price of the collapse and it is paid once, at initialization.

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

## U-05 -- The period time field is split from an immutable free-flow copy

**Module**: Initialization.rsc, HighwaySkimming.rsc | **Cube**: step 1, line 203

Cube has ONE time field per period network, `time_1`. Step 1 sets it to free
flow, the assignment overwrites it with congested time, and both step 8's skim
and step 11's transit background read whatever it currently holds.

The converted model keeps that field, per period, as `AB_<per>_TIME`, and adds
an immutable free-flow copy `AB_FFTIME` beside it. The network registers the
per-period field as `Time` and the copy as `FFTime`.

Why: Cube can recompute free flow from `distance` and `speed` whenever it
wants one (step 11 does exactly that), so it never needs to store it. Storing
it costs one field pair and removes a whole class of question about whether a
given read wanted the congested or the uncongested value. Nothing reads
`FFTime` where Cube reads `time_1`, so no number moves.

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
