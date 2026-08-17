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
2. **A `PGM=FRATAR` with another `RUN PGM=MATRIX` nested inside it** (steps 36
   and 37). Cube runs the nested program once per Fratar iteration.
3. **The airport survey file used AS A ZONE SYSTEM.** 786 survey records,
   addressed by their record number, so the matrices in the Fratar chain are
   zone-by-survey-record rather than zone-by-zone.

## The ten blocks

| Cube | lines | what it does |
|---|---|---|
| 30 | 2360-2426 | exponentiated generalized cost, auto and transit, for the P&R choice |
| 31 | 2430-2518 | the constrained P&R choice itself; ten weighted skim cores |
| 32 | 2534-2537 | token `run pgm=network`, converts to nothing (U-06) |
| 33 | 2541-2628 | airport home-based trip generation off the household file |
| 34 | 2632-2714 | zonal demand and survey-record weights (GENERATION) |
| 35 | 2718-2770 | the zone-to-survey compatibility matrix |
| 36 | 2774-3087 | FRATAR, with step 37 nested inside it |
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
- **The survey has 786 records** and `jloop j=1,786` at line 2882 hard-codes
  the count with the comment "786=final rno". The survey is
  `..\input\airportsurvey.dbf`, addressed by `z=RNO`, and every matrix in the
  Fratar chain is 2,315 zones by 786 records.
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

### 2. FRATAR with a nested program (steps 36 and 37)

    RUN PGM=FRATAR
        setpa p[1]=..., a[1]=..., mw[1]=mi.1.1, control=p
        RUN PGM=MATRIX          ; step 37, 300 lines
        ...
        endrun
    endrun

Cube's FRATAR runs the nested MATRIX program on each iteration, so the mode
choice sees the current allocation weights. `control=p` makes it
production-constrained.

`Distribution.IPF` is the TransCAD growth-factor class and it has no hook for
a per-iteration callback. Two candidate shapes, and the choice needs deciding
before any code is written:

- Run `Distribution.IPF` to convergence FIRST, then run the mode choice ONCE
  on the converged weights. Correct if the mode choice does not feed back into
  the allocation, which on reading it does not: step 37 writes `mw[1]` to
  `mw[16]`, and the Fratar's own `mw[1]` and `mw[2]` come from `mi.1.1` and
  `mi.1.2`, the compatibility matrix, not from the nested program's output.
  **This appears to be right and would make the nesting incidental.**
- Reimplement the Fratar loop so the nested step can run inside it. Only
  needed if the first reading is wrong.

**Settle this by reading Bentley's FRATAR page on nested programs before
writing code.** If the first reading holds, the nesting is a Cube packaging
detail and converts to two sequential steps, which should be recorded as an
upgrade rather than a substitution.

### 3. The survey as a zone system (steps 34, 35, 36)

`zdati[2]=..\input\airportsurvey.dbf, z=RNO` with the comment "use record
number as its zone (must be unique and <=zones)". So survey record 412 is
"zone 412" for the purposes of the compatibility matrix and the Fratar.

The matrices are therefore 2,315 by 786 and NOT square, and their column index
is a survey record id. `CreateFromArrays` takes `RowIDs` and `ColIDs`
separately, so this is expressible; the trap is assuming a square matrix
anywhere in the chain.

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
