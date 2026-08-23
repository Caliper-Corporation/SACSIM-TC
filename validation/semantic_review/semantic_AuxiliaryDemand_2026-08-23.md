# Semantic review -- AuxiliaryDemand.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines 3253-3448
Reviewed 2026-08-23. Register ids already covering this file: D-14, S-19, S-20,
S-21, I-24 (the file header's own list). D-07 also names step 43 explicitly.

The review brief named D-14, I-21 and I-27 as the covering ids. I read all
three. **I-21 (`Module: ExternalModel.rsc`) and I-27 (`Module:
HighwayAssignment.rsc`) do not apply to this file**, and the ids the file's own
header carries are the ones above. The I-21 question the brief raised is
answered in "The I-21 question" section below.

## Verdict

**0 ERRORs, 1 WARNING, 5 NOTEs.** Every formula, coefficient, conditional,
divisor and time-of-day column position in Cube steps 41 through 46 reproduces
correctly in `AuxiliaryDemand.rsc`. The two things the brief flagged as the
highest-risk items in this file both check out exactly: the occupancy divisors
and vehicle-class shares are each applied to the stream Cube applies them to,
with the same parenthesisation and the same operator precedence, and the
positional parse of `todfactors.txt` matches Cube's `zdati` declaration at deck
line 3382 column for column, including the skipped column 2. Two independent
numerical checks were run against the model's own 2035 outputs: the commercial
vehicle production side reproduces the Cube formula to the last bit on all
2,315 zones (max absolute difference 0), and the trip-end balance closes
exactly (`sum P1 - sum A1 = 0.0`, `sum P2 - sum A2 = 0.0`). D-14 was measured
rather than assumed and is currently **dormant**: the converted 2035 midday
skim contains zero unconnected pairs. The one WARNING is a register-accuracy
problem rather than a code problem, and the five NOTEs are documentation drift
and two unregistered but numerically inert omissions.

## Block-by-block

### 3253-3257 -- `PGM=NETWORK`, step 41 -> nothing (U-06)

**Cube**: a token run whose entire body is `neti=?_base.net` and
`log var=_zones`. It exists only to set the catalog variable
`@network._zones@`, which steps 42 and 45 then use as their `zones=`.

**GISDK**: folded away. `Model Zone IDs` (Utilities.rsc:81) reads the centroid
nodes off the working network directly and returns them ascending.

**Agree.** U-06 covers the class and I-24 covers this pair specifically.

### 3261-3298 -- `PGM=GENERATION`, step 42 -> `AD CV Trip Ends`

**Cube** reads `tazsumdata_15.txt` positionally (`z=#1, tothh=2, empres=3,
stugrd=4, stuhgh=5, stuuni=6, empedu=7, empfoo=8, empgov=9, empind=10,
empmed=11, empofc=12, empret=13, empsvc=14, empoth=15, emptot=16`) and
`?_ixxi.dbf` by field name. It forms

    empnr = empedu+empgov+empofc+empoth+empsvc+empmed+empind
    cv2x  = 1.23 * (0.25*tothh + 0.68*(empret+empfoo) + 0.40*empnr)
    cv3x  = 0.90 * (0.003*tothh + 0.057*(empofc+empmed+empedu)
                                + 0.110*(empind+empoth))

then `p[1]=cv2x+c2xi`, `p[2]=cv3x+c3xi`, `a[1]=cv2x+c2ix`, `a[2]=cv3x+c3ix`,
balances each attraction vector to its own production total in `phase=adjust`
(`a[k] = p[k][0]/a[k][0] * a[k]`), and writes `tripends.cv.dbf` with
`list = Z P[1] P[2] A[1] A[2]` from inside the adjust phase, so the balanced
attractions are what is written.

**GISDK** (lines 155-228) reads the same eleven quantities by NAME off
`Args.ZonalSummary15`, builds the same two rate expressions out of `AD Rates`,
adds the same four gateway columns in the same pairing, and calls `AD Balance`
per class.

**Agree, and verified numerically.** The positional-to-named translation is
sound: the Cube writer at deck lines 602-617 lists `p, tothh, wkrs, stugrd,
stuhgh, stuuni, empedu, empfoo, empgov, empind, empmed, empofc, empret,
empsvc, empoth, emptot, pop`, and the converted
`output\_summaries\tazsumdata_15.bin` carries exactly `TAZ, TOTHH, WKRS,
STUGRD, STUHGH, STUUNI, EMPEDU, EMPFOO, EMPGOV, EMPIND, EMPMED, EMPOFC,
EMPRET, EMPSVC, EMPOTH, EMPTOT, POP` in that field order, so every `zdati`
column number maps to the field the deck intended. `ixxi.dbf` field 1 is `Z`
and carries `C2XI, C2IX, C3XI, C3IX`, and `g[1..4]` binds them in that order,
which is the order the four assignments need.

Recomputing `cv2x + C2XI` and `cv3x + C3XI` in Python straight off
`tazsumdata_15.bin` and `ixxi.dbf` and comparing against the model's own
`tripends.cv.bin` gives **max |P - recomputed| = 0 across all 2,315 zones**.
The balance closes exactly: `sum P1 = sum A1 = 1,005,327.0416`,
`sum P2 = sum A2 = 63,509.4747`.

`Model Frame By Zone` reproduces Cube's zonal-data semantics correctly: a zone
with no record in the 30-row gateway table comes back 0, not null, which is
what makes `p[1] = cv2x + zi.2.c2xi` behave on the 2,285 internal zones.

`AD Balance` throws rather than dividing by zero when total attractions are
zero. Cube would produce a divide-by-zero there. Unreachable on any real input
(`cv2x`/`cv3x` are positive over the region) and it fails loudly rather than
silently, so not reported as a finding.

### 3302-3339 -- `PGM=DISTRIBUTION`, step 43 -> `AD CV Distribution`

**Cube** builds one impedance, `mw[8] = mi.1.1 + 2` (the md5 VOT-class-1 skim
plus a flat two-minute terminal time), then overrides gateway-to-gateway cells
with the 32767 through-trip barrier inside a `jloop`. It runs two
doubly-constrained gravity models over that one impedance, differing only in
the friction column: `LOOKUP[1]=1, RESULT=8` for 2-axle and `LOOKUP[2]=1,
RESULT=9` for 3-plus-axle, both `INTERPOLATE=Y, SETUPPER=N`, both
`losrange=1-200`, `MAXITERS=25 MAXRMSE=10`. Output is `trips.cv.mat`,
`NAME=CV2X,CV3X`. Two `FREQUENCY` trip-length reports close the block.

**GISDK** (lines 256-318) builds the same impedance on a scratch matrix,
applies the same barrier as `if (v_ext_o * v_ext) = 1 then 32767`, calls
`EM Friction Matrix` twice for columns 8 and 9, and runs one
`Distribution.Gravity` with two purposes sharing the impedance.

**Agree on every term.** Checked in detail:

- `mi.1.1` is the DRIVE-ALONE TIME core. Deck line 698 names the twelve cores
  `dati@per@_@votcl@, tollda..., dadi..., s2ti...`, so core 1 is
  `datimd5_1`. `Model Auto Time Core` matches the `dati` prefix and throws
  unless the match is unique. Correct core.
- `Args.CVTerminalTime = 2`, a flat value on every cell, matching the source
  and unlike step 18's per-gateway terminal times.
- The barrier: `v_ext` is 1 where `zone_ids <= Args.ExternalZoneMax` (30);
  `v_ext_o` is the same vector with `rowbased` flipped, so the product is 1
  only when origin and destination are both gateways. That is exactly
  `i<=30 && j<=30`. Symmetric, so the row/column orientation cannot go wrong
  here either way.
- Friction columns: `sacfftpp.txt`'s commented header reads
  `min hbw hbsh hbsc hbo wo oo cv2 cv3`, so columns 8 and 9 are cv2 and cv3.
  `EM Read Friction Table` takes `parts[1]` as the key and `parts[ff_column]`
  as the value. Correct.
- `losrange=1-200` is carried implicitly: `EM Friction Matrix` leaves any cell
  outside `[keys[1], keys[n]] = [1, 200]` at zero friction, which removes it
  from the distribution the same way `losrange` does. Measured on the 2035 md5
  skim: 33 of 5,359,225 cells have impedance above 200 and are excluded,
  0 cells fall below 1.
- `MAXITERS=25` -> `Args.GravityIterations = 25`. `MAXRMSE=10` does not
  convert; S-20.
- Purpose-to-marginal binding matches `SETPA`: CV2X takes P1/A1, CV3X takes
  P2/A2.

**D-14 reproduced, and now measured.** The two-minute floor means an
unconnected pair (skim 0) arrives at impedance exactly 2, which interpolates
onto the table's key-2 row and receives 999999 (2-axle) or 941765
(3-plus-axle). The converted code applies no guard, which is right. I read
`scenarios\mtp_2035\output\skims\skim.auto.md5.1.omx` core `datimd5_1`
directly: **0 zero cells out of 5,359,225**, minimum 0.2567 minutes, maximum
208.97. So on the current 2035 network D-14 is dormant, exactly as the register
says it would be on a fully connected network. See finding F1.

### 3348-3352 -- `PGM=NETWORK`, step 44 -> nothing (U-06, I-24)

Identical to step 41, ninety lines later, with only a GENERATION and a
DISTRIBUTION block between them, neither of which can change
`@network._zones@`. Folded away. **Agree.**

### 3356-3368 -- `PGM=MATRIX`, step 45 -> `AD Thru Trips`

**Cube** reads `?_thru.dbf` with `pattern=IJM:V, fields=i,j,0,auxx,c3xx` and
writes `trips.thru.mat` with `mo=1-2, name=auxx,c3xx`.

Bentley's own MATI PATTERN reference (matrix_program/222_control_statements.md,
"More on MATI PATTERN") settles what the `0` means: "the PATTERN IJM:V, with
the FIELD value of M set to zero, can be used to describe the input data. The
matrix number is implied and always starts with 1 on each record." Its worked
DBF example is `FIELDS=I,J,0,V1,V2,V3,V4`, the same shape. So `auxx` fills core
1 and `c3xx` core 2.

**GISDK** (lines 339-393) checks for duplicate `(I, J)` pairs and throws if any
exist, then loads each core by its own value field through `UpdateFromTable`
with a `CORE` name column.

**Agree.** The delivered `thru.dbf` has 60 records and **60 unique pairs**, so
the S-19 add-versus-replace ambiguity cannot bite on this input, which is what
the duplicate check exists to prove rather than assume. Every one of the 60
pairs has its reverse coded, all zone ids are within 1..30, and the totals are
44,391 auto and 17,328 commercial vehicle daily non-directional trips. One
`AddFields` call on the working table, so the second-`AddFields` trap does not
apply.

### 3372-3448 -- `PGM=MATRIX`, step 46 -> `AD Compile Vehicle Trips`

This is the block that matters. Cube's arithmetic, transcribed from the deck
before opening the `.rsc`:

    mw[1] = (auxx + auxx.t)*0.5          thru autos, symmetrized
    mw[2] = (c3xx + c3xx.t)*0.5          thru commercial vehicles
    mw[3] = (cv2x + cv2x.t)*0.5          CV 2-axle
    mw[4] = (cv3x + cv3x.t)*0.5          CV 3-plus-axle
    mw[5] = apvtda   + ap1td             airport DA,  PA direction
    mw[6] = apvts2   + ap2td/2           airport S2,  PA direction
    mw[7] = apvts3   + ap3td/3.5         airport S3,  PA direction
    mw[8..10] = the same three, transposed          AP direction

    loop p=1,9 / jloop
      xwk = xwk*wk_pa[p] + xwk.t*wk_ap[p]      (and xpb, xsh, xsr the same)
      xx  = mw[1]*xxau[p]
      matp = 5 + p*5
      mw[matp+1] = (xwk*0.890+xpb*0.54+xsh*0.45+xsr*0.29)     + xx*0.40
                   + mw[5]*ap_pa[p] + mw[8] *ap_ap[p]
      mw[matp+2] = (xwk*0.085+xpb*0.29+xsh*0.40+xsr*0.31)/2   + xx*0.35
                   + mw[6]*ap_pa[p] + mw[9] *ap_ap[p]
      mw[matp+3] = (xwk*0.025+xpb*0.17+xsh*0.15+xsr*0.40)/3.5 + xx*0.25
                   + mw[7]*ap_pa[p] + mw[10]*ap_ap[p]
      mw[matp+4] = mw[3]*cv2[p]
      mw[matp+5] = mw[4]*cv3[p] + mw[2]*xxcv[p]

`matp = 5 + p*5` gives 10, 15, ... 50, so `mw[11-15]` go to `mato[1]` and
`mw[51-55]` to `mato[9]`, matching the `mo=` ranges and the period order
h07 h08 h09 md5 h15 h16 h17 ev2 n11.

**GISDK** (lines 447-573) builds five transposes once, the four symmetrized
streams and the six airport streams into a `base` working matrix, then loops
the nine periods writing DA, S2, S3, C2, C3.

**Agree, term by term.** The divisor-and-share audit the brief asked for:

| Cube term | Cube divisor | Cube share | GISDK line | GISDK divisor | GISDK share |
|---|---|---|---|---|---|
| `xwk` -> DA | none | 0.890 | 535 | none | `r.WkDA = 0.890` |
| `xpb` -> DA | none | 0.54 | 535 | none | `r.PbDA = 0.54` |
| `xsh` -> DA | none | 0.45 | 536 | none | `r.ShDA = 0.45` |
| `xsr` -> DA | none | 0.29 | 536 | none | `r.SrDA = 0.29` |
| `xwk` -> S2 | `/2` | 0.085 | 540 | `/o2` | `r.WkS2 = 0.085` |
| `xpb` -> S2 | `/2` | 0.29 | 540 | `/o2` | `r.PbS2 = 0.29` |
| `xsh` -> S2 | `/2` | 0.40 | 541 | `/o2` | `r.ShS2 = 0.40` |
| `xsr` -> S2 | `/2` | 0.31 | 541 | `/o2` | `r.SrS2 = 0.31` |
| `xwk` -> S3 | `/3.5` | 0.025 | 545 | `/o3` | `r.WkS3 = 0.025` |
| `xpb` -> S3 | `/3.5` | 0.17 | 545 | `/o3` | `r.PbS3 = 0.17` |
| `xsh` -> S3 | `/3.5` | 0.15 | 546 | `/o3` | `r.ShS3 = 0.15` |
| `xsr` -> S3 | `/3.5` | 0.40 | 546 | `/o3` | `r.SrS3 = 0.40` |
| `xx` -> DA | **none** | 0.40 | 537 | **none** | `r.XxDA = 0.40` |
| `xx` -> S2 | **none** | 0.35 | 542 | **none** | `r.XxS2 = 0.35` |
| `xx` -> S3 | **none** | 0.25 | 547 | **none** | `r.XxS3 = 0.25` |
| `ap1td` | none | -- | 506 | none | -- |
| `ap2td` | `/2` | -- | 507 | `/o2` | -- |
| `ap3td` | `/3.5` | -- | 508 | `/o3` | -- |
| `ap1td.t` | none | -- | 509 | none | -- |
| `ap2td.t` | `/2` | -- | 510 | `/o2` | -- |
| `ap3td.t` | `/3.5` | -- | 511 | `/o3` | -- |
| `apvtda/s2/s3` | none | -- | 506-511 | none | -- |
| `cv2x` -> C2 | none | -- | 550 | none | -- |
| `cv3x` -> C3 | none | -- | 551 | none | -- |
| `c3xx` -> C3 | none | -- | 551 | none | -- |

`Args.OccupancyS2 = 2.0` and `Args.OccupancyS3 = 3.5` in
`sacsim23.parameters` lines 68-69. Both match the literals.

**The precedence question is the one that could have gone wrong and did not.**
Cube's `(...)/2 + xx*0.35 + ...` divides only the parenthesised external
purposes, not the through-trip or airport terms. The GISDK writes
`(...) / o2 + base.xx * r.XxS2 + ...`, and `/` binds tighter than `+`, so the
grouping is identical. The through-trip shares are NOT divided on either side,
which is right: `thru.dbf` codes vehicles, not persons.

Stream-to-name binding checked, since a stream reading its neighbour's factor
is the failure mode this block invites:

- `base.xxau` (line 497) = thru AUTOS = Cube `mw[1]`. Used only in `base.xx`
  (line 533) with `tod.xxau[p]`. Cube: `xx = mw[1]*zi.1.xxau[p]`. Match.
- `base.xxcv` (line 498) = thru COMMERCIAL = Cube `mw[2]`. Used only in `C3`
  (line 551) with `tod.xxcv[p]`. Cube: `mw[matp+5] = mw[4]*cv3[p] +
  mw[2]*xxcv[p]`. Match, including the asymmetry that a through truck always
  lands in C3 while a through car splits across DA/S2/S3.
- `base.cv2` / `base.cv3` (lines 499-500) = Cube `mw[3]` / `mw[4]`, taking
  `cv2[p]` / `cv3[p]`. Match.
- Airport PA streams take `ap_pa[p]` and AP streams `ap_ap[p]`, per class,
  never crossed (lines 538, 543, 548 against Cube 3439-3441).

**Time-of-day column positions verified against the `zdati` at deck line 3382**
(the brief's second flagged item). Cube declares `z=#1, pb_pa=3, sh_pa=4,
sr_pa=5, wk_pa=6, pb_ap=7, sh_ap=8, sr_ap=9, wk_ap=10, cv2=11, cv3=12,
xxcv=13, xxau=14, ap_pa=15, ap_ap=16`, skipping column 2.
`Model Read TOD Factors` (Utilities.rsc:659) declares

    names = {"pb_pa","sh_pa","sr_pa","wk_pa","pb_ap","sh_ap","sr_ap",
             "wk_ap","cv2","cv3","xxcv","xxau","ap_pa","ap_ap"}

and assigns `row[p] = s2r(parts[k + 2])`, so `names[1]` takes `parts[3]` and
`names[14]` takes `parts[16]`. **Every one of the fourteen positions matches,
and the `+ 2` is what skips column 2.** The delivered `todfactors.txt` confirms
the shape: a `;` description line, a `;`-commented header
`;Z Period pb_pa sh_pa sr_pa wk_pa pb_ap sh_ap sr_ap wk_ap cv2 cv3 xxcv xxau
ap_pa ap_ap`, then nine tab-separated rows keyed 1..9 whose column 2 is the
period's own short name (`a1 a2 a3 md p1 p2 p3 ev ni`). Both comment lines are
rejected by the `Left(parts[1], 1) <> ";"` guard; the second survives it
because `;Z` still begins with `;`. The parser throws unless exactly nine
period rows are read.

**Period ordering.** `Args.periods = {h07, h08, h09, md5, h15, h16, h17, ev2,
n11}` (parameters line 50) matches the `mato[1..9]` order, and
`Model Period Suffix` maps each to the right `Args.VehAux*` name
(`md5 -> Md5`, `ev2 -> Ev2`, `n11 -> N11`). Output core order `DA, S2, S3, C2,
C3` matches Cube's `name=DA,S2,S3,C2,C3`.

**Cube's implicit I-loop against the vectorized form.** In Cube, `mw[1..10]`
are computed as full-row operations for the current row `i`, and inside the
`jloop` a bare `mw[5]` means cell `(i, j)`. Every statement is a pure function
of the current cell, with no accumulation across `i` or `j`, so the
whole-matrix form is equivalent. `xwk`, `xpb`, `xsh`, `xsr` and `xx` are fully
assigned (not accumulated) on every `jloop` pass, so no carried state exists.

**Cores not read.** `trips.airport.mat` also carries `DTVTDA/DTVTS2/DTVTS3`,
which Cube step 46 does not touch. Faithful: those three are consumed by step
39 to build `pnrautopersik.airport.mat`, and `AirportModel.rsc` lines 1871-1873
do the same, so nothing is dropped.

## The I-21 question the brief raised

The brief asked whether any zeroing in this range was omitted on I-21's stated
basis, which a parallel ExternalModel review reports is contradicted by
Bentley's own text.

**Not applicable to this file. There is no variable initialisation anywhere in
lines 3253-3448.** Step 42 assigns `empnr`, `cv2x`, `cv3x`, `p[]` and `a[]`
outright with no prior zeroing; step 46 assigns `mw[]`, `xwk`, `xpb`, `xsh`,
`xsr` and `xx` outright. Nothing was omitted, so the ExternalModel finding
cannot propagate here.

The one superseded statement in the range is not a zeroing: Cube line 3316 sets
`mw[8] = mi.1.1 + 2` and then the `jloop` at 3318-3324 overwrites every cell of
`mw[8]` with the same expression or with 32767. The GISDK reproduces the same
two-step shape (lines 275-276) and lands on the same values.

## The `= null` accumulator sweep the brief mandated

`grep -n "= null then" src\AuxiliaryDemand.rsc` returns nothing. Every null
test in the file is a scalar test: `GetFileInfo(f) = null` (lines 104, 115,
120, 269, 283, 316, 361, 369, 389, 473, 520, 569), `res = null` on the gravity
result (312), `seen.(key) <> null` on an options-array probe (352), and
`target = null` on a string (517). No Vector or matrix currency is tested for
null anywhere, and no accumulator in the file uses the replace-instead-of-add
shape. `AddFields` is called once, on one table (line 371).

## Constants cross-check (R6.1, run here)

Every hardcoded number in Cube lines 3253-3448, and where it lands:

| Cube value | Cube line | Where it lives now |
|---|---|---|
| 1.23, 0.25, 0.68, 0.40 | 3277 | `AD Rates`: CV2Scale, CV2HH, CV2Ret, CV2NonRet |
| 0.90, 0.003, 0.057, 0.110 | 3278 | `AD Rates`: CV3Scale, CV3HH, CV3Off, CV3Ind |
| result columns 8, 9 | 3314-3315 | `AD CV Distribution` lines 280-281 |
| 999999, 0, 0 (`FAIL`) | 3312 | **not carried** -- see F2 |
| 25 (`MAXITERS`) | 3317 | `Args.GravityIterations = 25` |
| 10 (`MAXRMSE`) | 3317 | not carried; S-20 |
| 2 (terminal time) | 3323, 3329 | `Args.CVTerminalTime = 2` |
| 32767 | 3321 | line 276, hardcoded, as in the source |
| 30 (`i<=30 && j<=30`) | 3320 | `Args.ExternalZoneMax = 30` |
| 1-200 (`losrange`) | 3333-3334 | implicit in `EM Friction Matrix`'s table bounds |
| 0.5 (four times) | 3410-3416 | lines 497-500 |
| 2 (airport S2 divisor, twice) | 3420, 3423 | `Args.OccupancyS2 = 2.0` |
| 3.5 (airport S3 divisor, twice) | 3421, 3424 | `Args.OccupancyS3 = 3.5` |
| 0.890 0.085 0.025 / 0.54 0.29 0.17 / 0.45 0.40 0.15 / 0.29 0.31 0.40 | 3439-3441 | `AD Rates` Wk/Pb/Sh/Sr x DA/S2/S3 |
| 2 and 3.5 (external divisors) | 3440, 3441 | `Args.OccupancyS2`, `Args.OccupancyS3` |
| 0.40, 0.35, 0.25 (through autos) | 3439-3441 | `AD Rates` XxDA, XxS2, XxS3 |
| `matp = 5 + p*5` | 3437 | structural; replaced by the `Args.VehAux*` lookup |
| `form=20.3slr`, `dec=2*4`, `dec=5*4` | 3293, 3306, 3386-3394 | not carried -- see F6 |

Two entries are not carried and are the subject of F2 and F6. Everything else
is present.

## Findings

### F1 [WARNING] D-14's stated detection mechanism does not exist, and the register points at a TODO item that is not there

**Register** (`DEFECT_REGISTER.md` lines 704-708, D-14):

```
**Detect it rather than assume it.** The converted step should count the
cells whose midday skim is zero and log them, so a run where this is
material says so instead of hiding. That count is not written yet and is in
TODO.md.
```

**GISDK** (`AuxiliaryDemand.rsc` lines 273-277):

```gisdk
    skim = CreateObject("Matrix", Args.HwySkimMd5V1)
    core = RunMacro("Model Auto Time Core", skim)
    m.Impedance := skim.(core) + Args.CVTerminalTime
    m.Impedance := if (v_ext_o * v_ext) = 1 then 32767 else m.Impedance
    skim = null
```

**What differs**: the count is not written, which the register states. What the
register gets wrong is the second half of the sentence: **`TODO.md` contains no
item for it.** I grepped `C:\projects\SACOG\TODO.md` (346 lines) for `D-14`, for
the zero-skim count, and for every commercial-vehicle keyword in it. There is
nothing. So a priority-2 defect whose magnitude the register itself says is
"not knowable until the converted skim has run" has no owner, no tracked item,
and no instrument, and the register asserts otherwise.

The good news, which should also go into the entry: **the skim has now run and
the defect is dormant.** Reading `datimd5_1` out of
`scenarios\mtp_2035\output\skims\skim.auto.md5.1.omx` directly gives 0 zero
cells out of 5,359,225, minimum 0.2567 minutes. So on the 2035 network as
built, no pair reaches the gravity model as an unconnected two-minute trip and
D-14 contributes nothing. That is the measurement the entry was waiting for and
it is currently unrecorded.

**What it costs**: on 2035, zero. The exposure is that nothing detects it
changing. Any future network edit that strands a centroid, and any widening of
the S-15 exclusion groups, makes it live again silently, and there is no
instrument and no tracked item to add one.

**Registered?**: D-14, but the entry's "is in TODO.md" clause is false and its
status paragraph is now out of date on the evidence.

**Suggested fix**: two edits, neither to the model code. First, add the
detection count for real -- a `SumMatrix` on `if skim = 0 then 1 else 0` before
line 275, logged with `AppendToLogFile`, is three lines and cannot change a
number. Second, correct D-14 to record the measured result (0 of 5,359,225
cells on the mtp_2035 iteration-3 md5 skim, dormant) and either create the
TODO item or drop the claim that one exists.

### F2 [NOTE] The friction lookup this step calls does not implement Cube's `FAIL[1]`, which D-07 says it must

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 3312-3315):

```
LOOKUP  FAIL=999999,0,0  LIST=N, FILE=..\input\sacfftpp.txt, NAME=FF,
        LOOKUP[1]=1, RESULT=8,
        LOOKUP[2]=1, RESULT=9,
        INTERPOLATE=Y, SETUPPER=N
```

**GISDK** (`ExternalModel.rsc` lines 384-398, called from
`AuxiliaryDemand.rsc` lines 280-281):

```gisdk
    m.(ff_core) := 0
    for k = 1 to n - 1 do
        t0 = keys[k]
        t1 = keys[k + 1]
        ...
```

**What differs**: `FAIL[1] = 999999` says a key BELOW the table's range returns
999999. The converted macro seeds the friction core at 0 and only ever adds
inside `[keys[1], keys[n]] = [1, 200]`, so a below-range key returns **0**, the
opposite extreme. `FAIL[2] = 0` (above range) does match. Neither boundary
branch is counted or logged.

D-07 is explicit that this is the thing to carry: "this is a boundary rule to
REPRODUCE exactly: below-range maps to 999999, above-range to 0, and the
converted friction lookup must implement Cube's FAIL semantics rather than a
join's null", with "a count of how many O-D pairs took each boundary branch
logged per run".

**What it costs**: **nothing in step 43**, and this is measurable rather than
argued. The impedance is `skim + 2` and the 2035 md5 skim's minimum is 0.2567
minutes, so the minimum impedance is 2.2567 and **0 cells fall below 1**. The
above-range branch does fire, on 33 cells, and there the converted behaviour is
correct. The divergence is live only for a caller whose impedance can fall
under one minute, which step 43 structurally cannot.

**Registered?**: D-07, status PENDING, and it names step 43 in its "Where".
Reported here because the register's "Reproduce as" is unimplemented in the
code this file calls, not because step 43 is affected.

**Suggested fix**: none for this file. When D-07 is worked, `EM Friction
Matrix` needs a below-range branch returning 999999 and both boundary counts
logged; the measurement above (0 below-range, 33 above-range on md5) can go
into the entry now, and settles step 43's half of it.

### F3 [NOTE] Cube's two commercial vehicle trip-length reports are not produced

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 3336-3337):

```
FREQUENCY BASEMW=8,VALUEMW=1,RANGE=1-100-1,TITLE='CV 2-Axle TLF (minutes)'
FREQUENCY BASEMW=8,VALUEMW=2,RANGE=1-100-1,TITLE='CV 3+Axle TLF (minutes)'
```

**GISDK** (`AuxiliaryDemand.rsc` lines 310-317): the block ends at `obj.Run()`
and the result check. There is no trip-length frequency output.

**What differs**: two trip-length frequency distributions, one per commercial
vehicle class, binned at one minute over 1 to 100, are not written.

**What it costs**: no downstream number. Cube's `FREQUENCY` writes to the print
listing only, and nothing in the deck or in either auxiliary script reads it.
What is lost is a calibration check a modeller uses to see whether the
distributed trip lengths are plausible, on the one step in this file that has a
free parameter set worth checking.

**Registered?**: no, and the same omission exists at deck line 1536 in
`ExternalModel.rsc` (`'Workers TLF (minutes)'`) and at lines 3077-3083 in
`AirportModel.rsc` (seven `frequency` reports). Grepping both registers for
`FREQUENCY` returns nothing relevant, so this is a systematic and undocumented
gap across three files rather than a one-off.

**Suggested fix**: one register entry, probably a `U-*`, stating that Cube's
`FREQUENCY` diagnostic reports are not carried in any converted step and why
they cannot change a number. If any of them is wanted back, `Matrix` supports
the binning directly and it is a handful of lines per report.

### F4 [NOTE] "Four times in step 46" is three, in the header, the Args registry and the parameter file

**Cube**: `3.5` appears at lines 3421 (`mi.5.ap3td/3.5`), 3424
(`mi.5.ap3td.t/3.5`) and 3441 (`.../3.5`). Three occurrences. `2` as an
occupancy divisor appears at 3420, 3423 and 3440. Also three.

**GISDK** (`ARGS_REGISTRY.md` line 648):

```
Args.OccupancyS3          double    3.5. Appears four times in step 46
```

and `src\flow_chart\sacsim23.parameters` line 69:

```
Args.OccupancyS3 = { "Type": "double", "Value": 3.5, "Description": "Shared-ride 3+ occupancy, four times in step 46" }
```

and `AuxiliaryDemand.rsc` line 420:

```
// SACSIM's assumed occupancy for the three-or-more category and appears in
// four separate places in this block.
```

**What differs**: only the count in the prose. `Args.OccupancyS3` is referenced
three times in `AD Compile Vehicle Trips` (lines 508, 511, 546) and Cube uses
3.5 three times, so **the code is right and the three descriptions agree with
each other and disagree with the deck.**

**What it costs**: nothing numerically. It costs a reviewer, because the count
is the exact thing someone would use to check that no use site was missed, and
it points at a fourth site that does not exist.

**Registered?**: no.

**Suggested fix**: change "four" to "three" in all three places, or drop the
count. If the intent was to count all six occupancy divisions in the block
(three at 3.5 and three at 2), say that instead.

### F5 [NOTE] The file header's legacy-call section is stale

**GISDK** (`AuxiliaryDemand.rsc` lines 44-50):

```
// THE ONE LEGACY CALL, AND WHY IT IS HERE
// ----------------------------------------
// `tier_check.py` reports `contains_legacy` on this file on `OpenFile` only,
// at one site: `todfactors.txt` opens with two `;` comment lines, the second
// of which is the column header, so a table open would take one for data.
//
// A NEW legacy call that is not `OpenFile` is a defect.
```

**What differs**: there is no `OpenFile` in this file any more. Grepping for
`OpenFile`, `OpenTable`, `OpenMatrix`, `GetDataVector` and `TCB Run` returns
only these two comment lines. The `todfactors.txt` parse moved to
`Model Read TOD Factors` in `Utilities.rsc` on 2026-08-23, which is recorded in
that macro's own header, and the caller is now a plain `RunMacro` at line 451.

**What it costs**: nothing numerically. The header now describes a call site
that is not in the file, and it sets a rule ("a NEW legacy call that is not
`OpenFile` is a defect") whose baseline has moved to zero.

**Registered?**: no.

**Suggested fix**: replace the section with a note that the file is Tier 1
throughout and that the one legacy `OpenFile` moved to `Utilities.rsc` with the
TOD parse.

### F6 [NOTE] Cube's write precision is not carried on any of this file's three outputs

**Cube** (lines 3293, 3306, 3386-3394):

```
pao = tripends.cv.dbf, dbf=1, form=20.3slr,
MATO = "trips.cv.mat", MO=1-2, NAME=CV2X,CV3X, DEC=2*4
mato[1]="veh.aux.h07.mat", mo=11-15, dec=5*4, name=DA,S2,S3,C2,C3,
```

**GISDK** (`AuxiliaryDemand.rsc` lines 200-207 and `Utilities.rsc` 198-215):

```gisdk
        {FieldName: "P1", Type: "Real", Decimals: 3,
```

and, for every matrix this file writes, `Model New Matrix` with
`DataType: "Double"`.

**What differs**: Cube rounds on write -- trip ends to three decimals in the
DBF, `trips.cv.mat` and the nine `veh.aux.*.mat` to four. The conversion holds
full double precision throughout, and the `Decimals: 3` on the trip-end table
is a display format rather than a stored rounding. So the productions and
attractions that reach the gravity model carry more precision than Cube's did,
and the nine period matrices that reach the assignment likewise.

**What it costs**: bounded by half a unit in the last carried place, so under
5e-4 trips per zone on the trip ends and under 5e-5 per cell on the period
matrices. Zero-mean and far below anything the feedback loop resolves. Not
quantifiable beyond that bound without a Cube run.

**Registered?**: no. U-10 sets the precedent for the class -- it converts
`workpa.txt` from `form=12.2` fixed-width text to a named table and calls the
result "Same values" -- but no entry names `AuxiliaryDemand.rsc` or the three
outputs above.

**Suggested fix**: one `U-*` entry covering Cube `DEC=` / `form=` write
precision generally, stating the bound and that it is not carried anywhere in
the conversion. Extending U-10 would also do. No code change.

## What was checked and found correct, for the record

- Field-position translation on `tazsumdata_15` (17 positional columns to 17
  named fields, verified against both the Cube writer at deck line 602 and the
  converted `.bin` header).
- `ixxi.dbf` gateway columns `C2XI/C2IX/C3XI/C3IX` bound in the right order to
  `p[1]/a[1]/p[2]/a[2]`.
- The CV generation formulas, reproduced to zero error on all 2,315 zones
  against the model's own output.
- The `phase=adjust` balance, closing to exactly 0.0 on both classes.
- `mi.1.1` resolving to the drive-alone time core.
- The `i<=30 && j<=30` barrier as a vector outer product.
- Friction columns 8 and 9; `losrange=1-200` carried as table bounds; 33
  above-range cells, 0 below-range.
- `pattern=IJM:V` with `M=0`, against Bentley's own reference text.
- 60 unique `(I, J)` pairs in `thru.dbf`, so S-19 cannot bite.
- All fourteen `todfactors.txt` column positions, including the skipped
  column 2.
- All nine period-to-output-file bindings and the `DA S2 S3 C2 C3` core order.
- Operator precedence on the `/2` and `/3.5` divisions.
- Every occupancy divisor and vehicle-class share, per stream (table above).
- No `= null` on a Vector; one `AddFields` per table.
- Every hardcoded constant in the range accounted for (table above).
