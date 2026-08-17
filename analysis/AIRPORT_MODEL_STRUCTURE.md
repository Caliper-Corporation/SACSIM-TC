# Airport model structure -- Cube steps 30 to 40

Read this before writing `src\AirportModel.rsc`. It is the map of the
largest and least conventional group in the deck, produced by reading all
890 lines of source (master script lines 2360-3244) so that the session
which writes the code does not have to.

**Nothing here is converted yet.** This is analysis only.

## Why this group is different

The other converted groups are zone-by-zone arithmetic. This one is not.
Three structural things in it have no direct TransCAD analogue, and they are
the whole of the difficulty:

1. **A constrained park-and-ride choice model** (steps 30, 31, 39) that loops
   the park-and-ride lots per origin-destination pair and reads single cells
   out of other matrices with `matval()`.
2. ~~**A `PGM=FRATAR` with another `RUN PGM=MATRIX` nested inside it**~~
   **SETTLED 2026-08-17: there is no nesting.** Steps 36 and 37 are two
   consecutive, independent Voyager runs. See section 2 below.
3. **The airport survey file used AS A ZONE SYSTEM.** 777 survey records
   numbered 1 to 786, addressed by their record number, so the COLUMN index of
   every matrix in the Fratar chain is a survey record id rather than a zone.
   The matrices themselves are square; see section 3 below.

## The ten blocks

| Cube | lines | what it does |
|---|---|---|
| 30 | 2360-2426 | exponentiated generalized cost, auto and transit, for the P&R choice |
| 31 | 2430-2518 | the constrained P&R choice itself; ten weighted skim cores |
| 32 | 2534-2537 | token `run pgm=network`, converts to nothing (U-06) |
| 33 | 2541-2628 | airport home-based trip generation off the household file |
| 34 | 2632-2714 | zonal demand and survey-record weights (GENERATION) |
| 35 | 2718-2770 | the zone-to-survey compatibility matrix |
| 36 | 2774-2785 | FRATAR. Ends at 2785; the `RUN PGM=MATRIX` at 2786 closes it |
| 37 | 2786-3087 | seven-alternative mode choice, per survey record |
| 38 | 3091-3130 | the mode choice report becomes a 13-core matrix |
| 39 | 3144-3230 | airport P&R loading, per lot |
| 40 | 3234-3244 | airport transit trips, five cores, four of them zero |

## Facts that will not be obvious from the source

- **The airport is zone 1283, hard-coded.** `jj=1283` at line 2479, `jloop
  j=1283` at 2842 and 3114. It appears three times as a literal with no
  parameter behind it, and the comments beside two of them say "airport only,
  otherwise: loop jj=1,zones". So the model is a general P&R choice narrowed
  to a single destination by hand. Make it `Args.AirportZone`.
- **The survey has 777 records numbered 1 to 786.** `jloop j=1,786` at line
  2882 hard-codes the upper bound with the comment "786=final rno", and the
  bound is correct: reading `..\input\airportsurvey.dbf` gives 777 records,
  `RNO` unique, minimum 1 and maximum 786, with nine numbers absent (39, 56,
  67, 80, 118, 173, 294, 358, 714). Those nine columns carry no survey record,
  so every `zi.2.` reference returns zero there and the column stays empty
  through the whole chain. The survey is addressed by `z=RNO`.
- **Step 37's coefficients are an inline table, 30 rows by 4 segments**, coded
  as `r=` string literals inside a `LOOKUP` (lines 2802-2837). The four
  segments are resident/business, resident/leisure, visitor/business,
  visitor/leisure. This is a calibrated matrix and must be PARSED out of the
  deck, never retyped; it is the largest single block of calibrated numbers in
  the conversion.
- **Steps 37 and 38 are coupled by a FIXED-WIDTH text file.** Step 37 writes
  `airportmc.txt` with `report marginrec=y, form=10.4`, and step 38 reads it
  back by COLUMN RANGE (`z=1-5, AuDrop=6-15, AuPark=16-25, ...`). Both ends
  are ours, so this is the U-04 case again and should become a named table.
- **The time-of-day factors for the airport are in a COMMENT**, lines
  3133-3141, and the live ones come from `todfactors.txt` in step 46. The
  commented block does not match the file; do not use it.

## The three hard problems, and what to think about

### 1. The constrained P&R choice (steps 30, 31, 39)

Step 30 builds two exponentiated-utility cores. Step 31 then, for the airport
zone only:

    loop p=1,npnr                       ; npnr = lots with coded capacity
        k = pnrzone[p]
        eu = mw[1][k] * matval(1,2,k,jj,0) * pnrfac[k]
        denom = denom + eu
    endloop
    ... share = euk[k]/denom, then accumulate ten skim cores weighted by share

`matval(file, core, i, j, ...)` is a single-cell read from another matrix.
The loop is over lots (about 76), not zones, so this is 76 cell reads per
destination rather than a whole-matrix operation.

In TransCAD this is a **per-lot loop over whole-matrix operations**, not a
per-cell loop: for each lot k, `share_k` is a full destination vector, and the
accumulation is a vector operation. That inverts Cube's loop nesting and is
the right shape, but it needs the lot's row of each skim as a vector, which
`GetVector({Core:, Row: k})` gives directly.

`pnrfac[k]` is 1.0 for every lot in both places (lines 2474 and 3178); the
capacity-constrained branch that would vary it is commented out in both. Inert,
and worth registering as such.

Step 31 computes `mw[17]`, the best-only generalized cost, and the output
declares `mo=7-16`. So `mw[17]` is computed and discarded.

### 2. FRATAR and step 37 -- SETTLED, there is no nesting

**Settled 2026-08-17. Steps 36 and 37 are two consecutive, independent
Voyager runs.** The indentation in the deck says otherwise and is cosmetic.
Convert step 36 as `Distribution.IPF` run to convergence, then step 37 as one
ordinary matrix pass over the converged weights. No callback, no loop.

Three independent confirmations, in decreasing order of authority:

1. **Bentley documents it directly.** Pilot program, RUN statement: "ENDRUN
   signals the end of the RUN statement. Though optional, Bentley recommends
   always using ENDRUN. **A system command (\*....) or another RUN statement
   also signals the end of a RUN statement.**" So the `RUN PGM=MATRIX` at line
   2786 terminates the FRATAR block that opened at 2774. The FRATAR receives
   lines 2775-2785 and nothing more. The deck bears this out arithmetically:
   it has 65 `RUN PGM` statements and 64 `ENDRUN`, and the one missing
   `ENDRUN` is the FRATAR's.
2. **FRATAR has no per-iteration user program to call.** Using Fratar,
   "Multiple Purposes": "The distribution is performed **prior to** entering
   the main Matrix program I-loop. When the main I-loop is processed, MW[1]
   through MW[highest purpose] are initialized with the final matrices from
   the Fratar distribution. After the factoring process is complete, a
   standard Matrix program I-loop is performed." The user I-loop runs ONCE,
   after convergence. Even a genuinely nested body could not see intermediate
   iterations.
3. **The file and variable flow only works sequentially.** The FRATAR declares
   `mati[1]=airportalloccompatibility.mat` and `mato=airportallocweight.mat`.
   Step 37 declares `mati[1]=airportallocweight.mat` plus `mati[2]`, `mati[3]`
   and `mati[4]`, which the FRATAR never declares, and reads `mi.4.ivtt` out
   of `skim.pnr.airport.mat`. Step 37 also redefines `zdati[1]` from
   `tripends.airport.dbf` to `airportsurvey.dbf`. One program cannot hold both
   file lists, and step 37 reads as input the file step 36 writes as output.

Consequences for the conversion, all of them simplifying:

- **The FRATAR block has no I-loop body of its own.** Everything after `setpa`
  belongs to step 37. So step 36 is a pure IPF that writes `mo=1-2` and
  nothing else.
- **The FRATAR codes no `MAXITERS` and no `MAXRMSE`,** so Cube's defaults
  apply: **MAXITERS=9, MAXRMSE=10 trips RMSE**. `MAXRMSE` has no
  `Distribution` equivalent; this is the same gap S-20 already records against
  `Distribution.Gravity`, and the iteration cap of 9 is low enough that it,
  not the tolerance, is likely to be what actually stops the process.
- **`control=p`** means production totals control and the attractions are
  factored to match. Step 34 has already balanced them in `phase=adjust`
  (`a[1] = a[1] * p[1][0] / a[1][0]`), so the FRATAR's own balancing should be
  a no-op on well-formed data.
- **Neither register gets an entry.** Converting the two steps sequentially is
  what Cube does, so it is not a substitution and not an upgrade. It is
  recorded here and in `LOG.md` only, because the deck's formatting invites
  the wrong reading.

### 3. The survey as a zone system (steps 34, 35, 36)

`zdati[2]=..\input\airportsurvey.dbf, z=RNO` with the comment "use record
number as its zone (must be unique and <=zones)". So survey record 412 is
"zone 412" for the purposes of the compatibility matrix and the Fratar.

**The matrices are SQUARE, and this corrects an earlier reading here.** The
survey is a zone system precisely because its record numbers are re-used as
zone numbers, which is what "must be unique and <=zones" is asserting. Step 35
codes `zones = @generation.zones@` and step 34 codes `zones=@network._zones@`,
so the compatibility matrix and every matrix downstream of it is ZONES by
ZONES. Columns 787 and above are structurally zero, and so are the nine gap
columns below 786, because `zi.2.` has no record there and the `hbnhb` tests
in step 35 both fail. `CreateFromArrays` is therefore not needed and no part
of the chain has to carry two different index sets.

The trap is the opposite of what was written before: nothing is non-square,
but the **column axis means two different things in the same file**.
`tripends.airport.dbf` carries `P1` and `P2` indexed by ZONE and `A1` and `A2`
indexed by SURVEY RECORD, and step 35 uses both in one `jloop` -- `zi.1.p1`
unsubscripted at the row zone, `zi.1.a1[j]` at the column record. Row targets
and column targets for the IPF come out of the same four-column table and mean
different things.

Step 35's last four lines ("Zero out row and columns with no trips - prevent
Fratar problems") exist to keep the IPF away from rows and columns whose target
is zero. Bentley: "It is impossible to modify any cell, column, or row of the
input matrix that has zero to begin with. If a target value is specified for a
zone that initially had no total, a warning message is issued." Reproduce that
masking exactly; without it the IPF has targets it cannot reach.

## Registry and data gaps found while reading

- **Step 35 reads `?_taz.dbf`**, which is **S-12**: absent from the delivery
  and written by nothing. The register already carries the substitution
  (`TAZ21.dbf`). Note that step 34 reads `TAZ21.dbf` DIRECTLY for the same RAD
  lookup, so the two steps use different files for the same purpose, which is
  **D-06**. Both entries already exist; this is where they land in code.
- **`airportsurvey.dbf`** is staged (`tables1_stage_inputs.py`) and is in
  `input\`. Not currently in the registry's input list with a description.
- **`?_ixxi.dbf` again** (steps 33 and 34, for `SMFPOP`), so **S-21** blocks
  the airport model on 2020 as well.
- **`airporthbtg.txt`** is written by step 33 and read by steps 34 and 35.
  Fixed-width text, both ends ours: another U-04 case.

## Defect candidates spotted, not yet registered

Each of these needs confirming against the data before it earns an entry.

- **Step 30's walk term is a bare constant.** Line 2408 reads
  `wtWalkTime +` with the terminal-time factor commented out beside it, so the
  generalized cost gains a flat 2 rather than a weighted walk time.
- **`wtWaitTime` and `wtXferTime` are set and never used** (lines 2388-2389).
  The transit utility uses the skim's own composite time instead, with the
  component terms commented out at 2416-2419.
- **Step 37 computes the same value twice**: `mw[8] = mi.1.1 + mi.1.2` and
  `trips = mi.1.1 + mi.1.2` on consecutive lines, and `trips` is then never
  read.
- **Step 40 writes five cores and fills one.** `mw[2]` through `mw[5]` are set
  to zero explicitly.
- **Step 33's income bands leave a gap.** The branches test `< 15000`,
  `>=15000 && <35000`, `>=35000 && <50000`, `>=50000 && <75000`, `>=75000`.
  Complete on its face, but a household with a missing or negative income
  falls into the first band and generates trips at 0.0060; confirm what the
  household file actually codes.
- **Van cost is a hard 999999 above 40 miles** (line 2892) and the
  availability test at 3002 zeroes the alternative anyway, so the 999999 never
  reaches a utility that is used. Probably inert; confirm.

## Suggested macro breakdown

    AirportModel                     driver
    AM Check Inputs
    AM PNR Exp Utility               step 30
    AM PNR Choice                    step 31   <- per-lot loop
    AM Airport Trip Generation       step 33
    AM Airport Trip Ends             step 34
    AM Compatibility Matrix          step 35
    AM Allocate Weights              step 36   <- Distribution.IPF
    AM Mode Choice                   step 37   <- the coefficient table
    AM Trips To Matrix               step 38
    AM PNR Loading                   step 39   <- per-lot loop again
    AM Transit Trips                 step 40
    AM Read Coefficients             parses the inline r= table
    AM Rates / AM Zone IDs / AM Frame By Zone / AM New Matrix

Steps 31 and 39 share the lot-choice denominator almost exactly (lines
2485-2494 against 3191-3196); write it once.
