# Semantic review -- AirportModel.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 2360-3244 (10 `RUN PGM`
blocks, Cube steps 30 through 40).
Converted: `converted_model\src\AirportModel.rsc`, 2151 lines.
Reviewed 2026-08-23. Register ids already covering this file: D-15, D-16,
D-17, D-18, S-21, S-22, S-28, I-25, I-26, U-04, U-11.

## Verdict

**One ERROR, one WARNING, nine NOTEs.** Nine of the ten blocks reproduce their
Cube source faithfully, including all four deliberately reproduced defects and
both substitutions, and the 120-number coefficient block is byte-exact against
the deck. The single ERROR is in step 37's vehicle-trip conversion: two of the
three party-size branches address the wrong mode-choice probabilities, shifting
every index down by one, so the drive-to-transit vehicle trips are built out of
walk-access transit and drive-access-park trips instead of drive-access-park
and drop-off trips. It is unregistered, it is not a reproduced Cube defect, and
it affects 29.9 percent of the survey allocation weight. Its regional footprint
is bounded: it touches only the three `DTVT*` cores, which total 586.91 vehicle
trips, and leaves the 34,393.81 `APVT*` cores untouched.

Everything else checked out. All 30 coefficient rows and all four segment
columns in `airport_mc_coef.bin` match the deck's quoted string literals to the
last digit; every utility term reads the row number the Cube utility reads;
every hardcoded constant in the Cube range appears either in the macro or in
`sacsim23.parameters`; both membership tests in the range are handled
correctly; and the file carries no instance of the `= null` accumulator trap
(its two vector null tests correctly use `TypeOf`).

## Block-by-block

### 2360-2426 -- step 30, "Park-and-ride skim for airport" -> `AM PNR Exp Utility`

**Cube.** Reads the md5 auto skim and the md6 all-modes transit skim, and the
PNR lot table aggregated `sum=pnrcap, avex0=prkcost`. Writes two exponentiated
generalized costs into `exputil.Tskim.mat`:

- `eua(i,j) = exp(-0.07 * (2*AuTime + 2 + 0.09765*AuCost))` where
  `AuCost = (AuDist*(CostPerMile + Link_UserFee) + prkcost_i/2) * 0.57`, guarded
  on `AuTime > 0 && pnrcap[j] > 0` -- the DESTINATION is the lot.
- `eut(i,j) = exp(-0.07 * (compti + 0.09765*fare))`, guarded on
  `TWInVe > 0 && pnrcap[i] > 0` -- the ORIGIN is the lot.

`CostPerMin`, `wtWaitTime` and `wtXferTime` are computed and never read.
`TWWalk`, `TWWait` and `TWXfer` are read into locals that no expression uses.

**Macro.** Identical arithmetic, written as two matrix `:=` statements. The two
capacity guards get the two orientations right: `v_cap_dest` is left row-based
(cell(i,j) = v(j), the destination) and `v_cap_orig` is set `rowbased = false`
(cell(i,j) = v(i), the origin). `scale` is `Args.AirportGCScale = -0.07`,
`wt_cost` is `Args.AirportWtCost = 0.09765 = 1.75*5.58/100`,
`veh_per_pers = 0.57`.

**Agree.** D-18 is reproduced: `wt_walk_time` is added bare, unmultiplied.
D-17 is reproduced: the cost uses `v_prk_orig`, the ORIGIN's parking charge,
which is what an unsubscripted `zi.2.prkcost` gives Cube. I-26 items 1 and 2
are correctly absent.

### 2430-2518 -- step 31, "DTW with constrained choices of parking location" -> `AM PNR Choice`

**Cube.** For the airport column only (`jj=1283`), and skipping `i=jj`: builds
`eu_k = eua(i,k) * eut(k,1283) * pnrfac[k]` over the 75 coded lots, takes
`share = eu_k / sum(eu)`, and accumulates ten cores. Six are transit quantities
carried from the lot to the airport (`matval(3,1/4/5/6/7/8)`, which the skim's
own `name=` list at deck line 1122 makes `ivtt, walk, iwait, xwait, fare,
brds`), with the lot's own `prkcost[k]` added into the fare. Two are auto
quantities from the origin to the lot: `mw[2]=mi.2.1` and `mw[3]=mi.2.2`. The
ninth is the logsum composite time `ln(denom)/(-0.07) - fare*1.75*5.58/100`
and the tenth is the best lot's zone number. `mw[17]`, the best-only
generalized cost, is computed and falls outside `mo=7-16`.

**Macro.** Loops inverted: one vector pass per lot instead of 91 scalar cell
reads per origin, through the shared `AM Lot Shares`. The transit cores are
addressed by name rather than by number. `c_toll = AM Auto Core(..., "tollda")`
is core 2, written into the output core named `audist`.

**Agree.** D-16 is reproduced -- the auto skim's core order is
`dati, tollda, dadi, ...` (verified at deck line 697), so `mi.2.2` really is the
drive-alone toll and the conversion carries the mislabel. Cube's
`if (!(i=jj))` becomes `v[dpos] = 0` inside `AM Lot Shares`, which drives
`denom` to zero at the airport row and therefore every core to zero there, the
same outcome. The `bestk` tracking preserves Cube's strict `>` and its
update order (zone captured against the old best, then the best raised).

### 2534-2537 -- step 32, `PGM=NETWORK`, `log var=_zones` -> folded away

**Cube.** Publishes the zone count as a token for steps 33 and 34.

**Macro.** `RunMacro("Model Zone IDs", Args)`. No arithmetic. Correct.

### 2541-2628 -- step 33, "Airport trips model" -> `AM Trip Generation`

**Cube.** Reads the comma-delimited synthetic household file, parses the header
row for field positions, and for each household assigns an income band
(`< 15000`, `15000-35000`, `35000-50000`, `50000-75000`, `>= 75000`) with trip
rates `0.0060 / 0.0068 / 0.0133 / 0.0156 / 0.0269` times the expansion factor,
an income class (1 below 50k, 2 at or above) and an auto-sufficiency class
(`ca=2` if `hhvehs=0` or `hhvehs<2 && hhsize>1`). Accumulates into four
zone arrays. At EOF adds gateway trips for `zz=1,30` at
`smfpop * 0.00090 / 0.00039 / 0.00179 / 0.00022`. Writes
`airporthbtg.txt` `form=10.4`. `records`, `households`, `persons` and
`totaltrips` are accumulated and never printed.

**Macro.** Same five bands as a nested `if` chain over vectors, same class
rules, aggregated by `HHTAZ` in one `Table.Aggregate` pass. The gateway term is
applied to a zero-filled frame of `ixxi.dbf` rather than to a `1..30` loop.

**Agree** on the arithmetic. Two observations below (N3 on the four unread
counters, F2 on the missing `1..30` bound).

### 2632-2714 -- step 34, "airport model trip generation" (`PGM=GENERATION`) -> `AM Trip Ends`

**Cube.** `demhb` is the sum of the four class columns. `nonret` is the seven
non-retail, non-food employment fields. `demnhb = 0.006*nonret +
0.00095*smfpop`, REPLACED by `0.010*nonret` where the `TAZ21.dbf` RAD lookup
returns 13, so a downtown zone loses its external-population term entirely.
Survey weights are the expansion factor placed into HB or NHB by `hbnhb`, then
voided where `taz <= 0 || taz > zones`. `phase=adjust` scales each attraction
array to its production grand total.

**Macro.** Term for term the same. `Args.AirportDowntownRAD = 13`, and the
override replaces rather than adds. The lookup's `fail=0,0,0` becomes
`Model Frame By Zone`'s zero fill. `AM Balance To` implements
`a = a * p[0]/a[0]`.

**Agree.** The `TAZ21.dbf` / `?_taz.dbf` split is D-06 and the macro binds the
right one: step 35's lookup is declared but its only call site (deck line 2748)
is commented out.

### 2718-2770 -- step 35, "build compatibility matrix" -> `AM Compatibility Matrix`

**Cube.** For each zone i and survey record j: if `hbnhb[j]=1`, the HB cell is
zone i's trip count in the class record j belongs to, indexed
`hbtg[(2-IncLT50k)*10 + (AuLTpers+1)]` over `{11,12,21,22}`. If `hbnhb[j]=2`,
the NHB cell is a flat 1. Then four masking lines zero a cell whose row
production or column attraction is zero.

**Macro.** One pass per record, writing a column. The index arithmetic maps
`IncLT50k=1 -> c11/c12` and `IncLT50k=0 -> c21/c22`, which the macro writes as
`v_class[ca]` against `v_class[2+ca]`. Masking uses `v_p1 > 0` (row,
unsubscripted in Cube) and `v_a1[jpos] > 0` (column, `[j]` in Cube).

**Agree.** D-15 is reproduced exactly. `zi.2.hhinc` carries no subscript, so
Cube supplies I; the macro builds `v_inc_by_zone` by framing the survey's
income onto the ZONE vector (record z's income at zone z, zero above the record
range) and lets the class vary by origin, which is why the column is assembled
from two candidate class vectors instead of being picked once per record. This
is the priority-1 defect and it is NOT silently corrected.

### 2774-2785 -- step 36, `PGM=FRATAR` -> `AM Allocate Weights`

**Cube.** One `setpa` naming both purposes, each balancing one core of the
compatibility matrix to `P` by zone and `A` by survey record, `control=p`. No
`MAXITERS`, no `MAXRMSE`, so Cube's documented defaults apply: 9 iterations and
an absolute trips RMSE of 10 (verified in the Bentley mirror,
`cube_voyager/fratar/198_control_statements.md` lines 68 and 80).

**Macro.** One `Distribution.IPF.Run()` for both purposes, `Iterations = 9`,
`Convergence = 0.001`, `Method` left at `Doubly`. `control=p` is applied on the
marginals as a scale of the A array by `sum(P)/sum(A)`.

**Agree**, with S-22 and S-28 as registered. Both substitutions were tested
rather than accepted; see N4 and N5.

### 2786-3087 -- step 37, "airport model matrix adjustment" (mode choice) -> `AM Mode Choice`

**Cube.** A 30-row by 4-segment `LOOKUP name=coef` addressed by row number.
Skims to the airport read once per origin inside `jloop j=1283`; survey
attributes read per record inside `jloop j=1,786`. Seven alternatives, a
multinomial logit scaled by `coef(seg,29)`, four availability rules, then a
party-size conversion into six vehicle-trip quantities. Output is thirteen row
totals per zone through `REPORT MARGINREC=Y`.

**Macro.** Loop inverted to one vector pass per record. Every utility term was
checked against the source line by line:

| alternative | Cube coefficient rows, in order | macro |
|---|---|---|
| AuDrop | 19, 13, 14, 22 | identical |
| AuPark | 3, 19, 16, 12, 26 | identical |
| Taxi | 4, 19, 17 | identical |
| Van | 5, 19, 17 | identical |
| TrWalk | 6, 15, 18, 19, 20, 25, 26, 27, 28, 23, 24 | identical |
| TrDriv | 7, 12, 15, 18, 19, 20, 21, 25, 26, 27, 28, 23, 24 | identical |
| TrDrop | 8, 13, 14, 15, 18, 19, 20, 21, 22, 25, 26, 27, 28, 23, 24 | identical |
| scale | 29 | identical |

All four availability rules match, and both cost formulas
(`parkcharge*stay*0.5/min(acmp4+1,5)` and `(5.9+1.3*audist)/min(acmp4+1,5)`)
match. `mw[8] = mi.1.1 + mi.1.2` becomes `w.W := alloc.HB + alloc.NHB`, and
Cube's per-cell `if (mw[8] > 0)` becomes an elementwise `ok` mask rather than a
record skip, which is right.

**Differ** on the party-size conversion. See F1.

### 3091-3130 -- step 38, "convert airport trips to matrix" -> `AM Trips To Matrix`

**Cube.** Reads `airportmc.txt` by fixed column positions and writes the
thirteen values into column 1283 of a thirteen-core matrix.

**Macro.** Reads the named table and does the same. The core name list matches
the Cube `name=` list exactly. Correct.

### 3144-3230 -- step 39, "airport P&R" -> `AM PNR Loading`

**Cube.** For every destination `jj` with `TrDriv+TrDrop > 0` and `jj != i`,
splits the three `DTVT*` vehicle cores over the lots by the same share formula
step 31 used, accumulating origin-by-lot into `mw[7..9]`, and accumulates the
person trips `apttr*share` into `kjtrips[p][jj]` summed over ALL origins,
printed at the end where the total exceeds 0.0001.

**Macro.** Works the airport column directly (only that column carries
loading), shares through the same `AM Lot Shares`, and sums `v_pt * v_share`
over origins for the lot-to-destination table. `Args.AirportPNRWriteFloor =
0.0001`. Correct, and the `> 0.0001` threshold is treated as data rather than
formatting, which it is.

**Note** that this block consumes the `DTVT*` cores F1 corrupts, so the error
propagates into `pnrautopersik.airport.mtx` and from there into step 46. The
person-trip side (`apttr = TrDriv + TrDrop`) is unaffected.

### 3234-3244 -- step 40, "airport transittraips matrix" -> `AM Transit Trips`

**Cube.** `mw[1] = mi.1.trwalk + mi.2.1`, where `mi.2` is the lot-to-
destination text file read as a matrix; `mw[2..5] = 0`.

**Macro.** Same, with the four zero cores carried as `Reserved2` through
`Reserved5` (I-26 item 6). Correct.

## Findings

### F1 [ERROR] The party-size vehicle-trip conversion reads the wrong mode probabilities in two of its three branches

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 3042-3063):

```
                if (zi.1.party[j] <= 1)
                    mw[11] =  mw[1]*0.8 + mw[2] + mw[3]*0.5
                    mw[12] =  mw[1]             + mw[3]
                    mw[13] =  mw[1]*0.2                     + mw[4]/10
                    mw[14] =  mw[6]     + mw[7]*0.8
                    mw[15] =              mw[7]
                    mw[16] =              mw[7]*0.2
                elseif(zi.1.party[j] = 2)
                    mw[11] = (mw[1]*0.8         + mw[3]*0.5  )/2
                    mw[12] = (mw[1]*0.2 + mw[2]              )/2
                    mw[13] = (mw[1]             + mw[3]      )/2 + mw[4]/10
                    mw[14] = (            mw[7]*0.8          )/2
                    mw[15] = (mw[6]     + mw[7]*0.2          )/2
                    mw[16] = (            mw[7]              )/2
                else
                    mw[11] = (mw[1]*0.9         + mw[3]*0.5  )/min(zi.1.party[j], 4)
                    mw[12] = (mw[1]*0.1                      )/min(zi.1.party[j], 4)
                    mw[13] = (mw[1]     + mw[2] + mw[3]      )/min(zi.1.party[j], 4) + mw[4]/10
                    mw[14] = (            mw[7]*0.9          )/min(zi.1.party[j], 4)
                    mw[15] = (            mw[7]*0.1          )/min(zi.1.party[j], 4)
                    mw[16] = (mw[6]     + mw[7]              )/min(zi.1.party[j], 4)
                endif
```

**GISDK** (`AirportModel.rsc` lines 1587-1611):

```gisdk
        if party <= 1 then do
            t11 = p1 * 0.8 + p2 + p3 * 0.5
            t12 = p1 + p3
            t13 = p1 * 0.2 + p4 / 10
            t14 = p6 + p7 * 0.8
            t15 = p7
            t16 = p7 * 0.2
        end
        else if party = 2 then do
            t11 = (p1 * 0.8 + p3 * 0.5) / 2
            t12 = (p1 * 0.2 + p2) / 2
            t13 = (p1 + p3) / 2 + p4 / 10
            t14 = (p6 * 0.8) / 2
            t15 = (p5 + p6 * 0.2) / 2
            t16 = (p6) / 2
        end
        else do
            div = Min(party, 4)
            t11 = (p1 * 0.9 + p3 * 0.5) / div
            t12 = (p1 * 0.1) / div
            t13 = (p1 + p2 + p3) / div + p4 / 10
            t14 = (p6 * 0.9) / div
            t15 = (p6 * 0.1) / div
            t16 = (p5 + p6) / div
        end
```

**What differs.** `p1` through `p7` are the macro's names for `mw[1]` through
`mw[7]`, and the mapping holds everywhere else in the file, including the
`party <= 1` branch, which is correct. In the `party = 2` and `party >= 3`
branches the last three lines are shifted down by one index:

| line | Cube reads | macro reads |
|---|---|---|
| `t14` / `mw[14]` (DTVTDA) | `mw[7]` = TrDrop | `p6` = TrDriv |
| `t15` / `mw[15]` (DTVTS2) | `mw[6]`, `mw[7]` | `p5` = TrWalk, `p6` |
| `t16` / `mw[16]` (DTVTS3) | `mw[7]` | `p5`, `p6` |

Two consequences, both wrong in kind and not only in magnitude. TrWalk is the
WALK-access transit alternative and generates no vehicle trip anywhere in the
source; the macro feeds it straight into the drive-access vehicle cores. TrDrop
is the alternative that generates TWO vehicle trips per party (the drop-off and
the deadhead return), which is why Cube's coefficients on it sum to `2*mw[7]`
across the three lines in every branch; the macro drops it entirely for
party >= 2. The `t11`/`t12`/`t13` group is correct in all three branches, so
the `APVT*` cores are untouched.

**What it costs.** Measured on the survey (`airportsurvey.dbf`, 777 records,
756 passing the `taz > 0` filter): 133 records with `party = 2` and 92 with
`party >= 3` carry 1,337.90 and 929.30 of the 7,586.30 total expansion factor,
so the two wrong branches govern **29.9 percent of the allocation weight**.
Because `control=p` makes each record's post-Fratar column total its scaled
expansion factor, that is also very close to its share of the trips.

The affected quantity is the three `DTVT*` cores, which on the delivered
`mtp_2035` run of `airportmc.bin` total **586.91 vehicle trips** (DTVTDA
237.98, DTVTS2 280.12, DTVTS3 68.81) against `APVT*` at 34,393.81 and 29,798.40
person trips. The regional footprint is therefore small. Assuming mode shares
that do not vary with party size -- an approximation, stated as one -- the
aggregate `DTVT*` total is roughly 6 percent low, but the split across the
three occupancy classes is badly wrong inside the affected slice: DTVTDA loses
about 20 trips of 238 and DTVTS2 gains about 31 of 280.

Downstream, step 39 splits `DTVT*` over the lots into
`pnrautopersik.airport.mtx` and step 46 adds those vehicles into the period
auto demand, so the error reaches the assignment. The lot-to-destination
person-trip table is built from `TrDriv + TrDrop` and is unaffected.

**Registered?** No. Grepping both registers for `party`, `DTVTDA` and `DTVTS2`
returns nothing, and `analysis\AIRPORT_MODEL_STRUCTURE.md` does not discuss the
block. This is not a reproduced Cube defect: the source is internally
consistent and the conversion's own `party <= 1` branch uses the correct
mapping.

**Suggested fix.** In the `party = 2` branch, `t14 = (p7 * 0.8) / 2`,
`t15 = (p6 + p7 * 0.2) / 2`, `t16 = (p7) / 2`. In the `else` branch,
`t14 = (p7 * 0.9) / div`, `t15 = (p7 * 0.1) / div`, `t16 = (p6 + p7) / div`.
Six lines. A paired run is worth taking, because `pnrautopersik.airport.mtx`
feeds the assignment.

### F2 [WARNING] The gateway trip loop's `1..30` bound is enforced by the data, not by the code, and the parameter that would enforce it is read and discarded

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 2616-2621):

```
            loop zz=1,30     ;Gateways
                t11[zz] = t11[zz] + zi.1.smfpop[zz]*0.00090
                t12[zz] = t12[zz] + zi.1.smfpop[zz]*0.00039
                t21[zz] = t21[zz] + zi.1.smfpop[zz]*0.00179
                t22[zz] = t22[zz] + zi.1.smfpop[zz]*0.00022
            endloop
```

**GISDK** (`AirportModel.rsc` line 625 and lines 691-699):

```gisdk
    ext_max = Args.ExternalZoneMax
    ...
    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("AM Require Fields", ixxi, {"Z", "SMFPOP"}, "the gateway table")
    x = RunMacro("Model Frame By Zone", zone_ids, ixxi.Z, {ixxi.SMFPOP})
    v_pop = x[1]
    ext = rates.External
    v_t11 = v[1] + v_pop * ext[1]
    v_t12 = v[2] + v_pop * ext[2]
    v_t21 = v[3] + v_pop * ext[3]
    v_t22 = v[4] + v_pop * ext[4]
```

**What differs.** Cube's loop stops at zone 30 whatever the file contains. The
macro adds the gateway rate to EVERY zone for which `ixxi.dbf` supplies an
`SMFPOP`, and relies on the file never carrying a row above zone 30.
`ext_max = Args.ExternalZoneMax` is assigned on line 625 and then never
referenced anywhere in the macro, so the intent to bound the loop is visible in
the code and the bound itself is not applied. The comment above the block
states the assumption ("carries thirty records ... so framing it zero-filled
reproduces `loop zz=1,30`") but nothing tests it, and `AM Require Fields` only
checks that `Z` and `SMFPOP` exist.

**What it costs.** Nothing today, verified rather than assumed: both delivered
`ixxi.dbf` files were read directly and each carries exactly 30 records,
`Z = 1` through `30`. It costs whatever a future or edited gateway table costs,
silently, because an internal zone gaining airport productions at the gateway
rate would look like a modelling result.

**Registered?** No. S-21 covers the file's absence for 2020, not its extent.

**Suggested fix.** Use the variable that is already there:
`v_pop = if zone_ids <= ext_max then v_pop else 0`, or assert the maximum `Z`
in `AM Require Fields` and throw.

### F3 [NOTE] The three fixed-width text intermediates lose four decimals in Cube and none in the conversion

Cube writes `airporthbtg.txt` at `form=10.4` (line 2622), `airportmc.txt` at
`form=10.4` (line 3073) and `pnrtranperskj.airport.txt` at `tripsout5(11.4)`
(line 3220), and in each case the next step reads the rounded text back. The
conversion carries all three as `.bin` tables at full double precision (U-04).
U-04 says "Same values"; strictly they are the same values before rounding, and
the conversion's are more precise. The relative difference is on the order of
1e-5 on `airporthbtg` and smaller on the other two, so nothing observable
follows, but the register sentence is stronger than the code supports and the
gap is systematic rather than random. No code change; U-04 could say so.

### F4 [NOTE] I-26's count of six is short by at least five

Step 33 accumulates `records`, `households`, `persons` and `totaltrips` (lines
2571-2573 and 2609) and prints none of them; it also parses `f_hhno` and reads
`hhno` for nothing. Step 37's seven `FREQUENCY` reports on `mw[10]=seg` (lines
3077-3083) go to the print file only and are dropped by the conversion. None of
these changes a number and the conversion's handling is right either way
(`total_trips` is in fact computed and logged), but I-26's title and enumeration
claim completeness and do not have it.

### F5 [NOTE] D-17's stated exposure is one origin zone, not the "91 lot records" the entry implies

D-17 says "`prkcost` is nonzero only on a zone that is itself a coded
park-and-ride lot: 91 lot records over 2,315 zones. So the term is zero on the
overwhelming majority of origins and wrong on the rest." Read directly out of
`PNR.dbf`: 91 records, and **exactly one** carries a nonzero `PRKCOST` (zone
1219, value 200, "SSCP2 CRC LRT PNR"). So the unsubscripted parking charge can
be wrong on precisely one origin row of the drive-access utility, not on 91.
The reproduction in the code is correct; only the register's magnitude
paragraph overstates it.

### F6 [NOTE] S-22's acceptance test is answered by the completed run and the substitution costs nothing on this data

S-22 asks for "the achieved trips-RMSE against the P and A marginals" at
`Iterations: 9`. `AM Check Balance` logs a maximum rather than an RMSE, but the
maximum bounds the RMSE and the completed `mtp_2035` run reports:

```
AM Allocate Weights HB: worst zone off by 0.00004 productions and 0.001163
attractions, on a total of 22305.6718
AM Allocate Weights NHB: worst zone off by 0.000021 productions and 0.000002
attractions, on a total of 7492.7325
```

A worst-case residual of 0.0012 trips cannot produce an RMSE anywhere near
Cube's `MAXRMSE = 10`, so on this data the iteration cap is what stops both
engines and the cap does convert. The entry can be narrowed to say so.

### F7 [NOTE] S-28's numbers reproduce, and the `control=p` divergence it describes is visible in the log

Verified against the run log: 17 zones, 20.3223 productions dropped, on an HB
production total of 22,325.9941 -- 0.091 percent. The consequence S-28 predicts
is also visible: because the conversion removes the unreachable productions
before scaling, `control=p` comes out at 0.99909 rather than Cube's 1.0, so the
converted attraction array sits 0.09 percent below Cube's. The register
describes exactly this. Nothing to change.

### F8 [NOTE] `AM Lot Capacity By Zone` applies `AVEX0` in all three blocks; Cube declares it in only one

Cube declares `avex0=prkcost` at step 30 (line 2374) and omits it at steps 31
(line 2439) and 39 (line 3151), where `PRKCOST` therefore falls to Cube's
default ZDATI aggregation. The conversion uses one macro with `AVEX0`
semantics everywhere. Measured on `PNR.dbf`: exactly one zone appears twice
(918, two rows), and both of its rows carry `PRKCOST = 0`, so no aggregation
rule can differ on this data. `PNRCAP` is `sum=` in all three blocks and the
macro sums it. Inert, worth recording because the collapse is shared.

### F9 [NOTE] The two membership tests convert as inequalities, and the survey makes them equivalent

`if (seg = 1,2)` and `if (seg = 3,4)` (lines 2924-2925, both catalogued in
`INCLUSIVE_RANGES.md`) become `seg <= 2` and `seg >= 3`. These diverge for
`seg < 1` or `seg > 4`, but `AM Mode Choice` throws on any segment outside
1..4 before reaching them, and all 777 survey records carry `SEG` in
`{1,2,3,4}` (191/206/194/186). A sweep of the whole 2360-3244 range for other
`=` list or range tests found none besides these two, so `INCLUSIVE_RANGES.md`
is complete for this file.

### F10 [NOTE] Two small semantic stand-ins in `AM Trip Ends` and `AM Mode Choice`

Cube's survey validity test is `if (zi.2.taz <= 0 || zi.2.taz > zones)` where
`zones` is `@network._zones@`, a COUNT. The macro uses
`max_zone = zone_ids[n]`, the highest zone ID. The two coincide on this zone
system (2,315 zones numbered 1 to 2,315 with no gaps) and would not on a
sparse one.

`AM Mode Choice` adds `denom > 0` to Cube's unguarded division. `denom` is the
sum of seven terms of which three (`EUAuDrop`, `EUAuPark`, `EUTaxi`) are
unconditional `exp()` of a bounded argument, so it cannot reach zero and the
guard cannot fire. Defensive, not divergent.

### F11 [NOTE] I-26 item 3 is carried in a weaker sense than the entry states

I-26 says `mw[17]`, `ln(besteu)/(-0.07)`, is one of the three items that "ARE
carried". `AM Lot Shares` returns `BestUtility`, which is `besteu` itself; the
`ln(.)/(-0.07)` transform is not written and no caller reads the field. The
mechanism is preserved and the value is one operation short of the source's.

## What was checked and found clean

- **All 120 mode-choice coefficients.** `airport_mc_coef.bin` was parsed
  directly and compared row by row and column by column against the deck's
  thirty quoted string literals at lines 2806-2836. All 30 indexes form a dense
  1..30 sequence, all 120 values match to the last digit, and every `LABEL`
  matches the deck's trailing comment. U-11 holds.
- **The coefficient ADDRESSING**, term by term, for all seven utilities and the
  scale. Table in the block-by-block section above. No row number is misread,
  no term dropped, added or reordered.
- **`= null` on an accumulator.** Every hit of `grep -n "= null" AirportModel.rsc`
  was inspected. The thirteen mode-choice accumulators and the eight P&R skim
  accumulators are all initialised with `Vector(n, "Double", {{"Constant", 0}})`,
  never null, so the replace-instead-of-add trap cannot occur. The two places
  where a Vector could have been null-tested (`AM Mode Choice` line 1467 and
  `AM Column To Dest` line 1740) both use `TypeOf(v) = "null"` and both carry a
  comment recording that they were wrong once.
- **`AddFields`.** The file makes none. Every table is created with its full
  `Fields` list in one `CreateObject`.
- **Constants cross-check (R6.1).** Every hardcoded number in Cube lines
  2360-3244 was traced. The seventeen scenario constants are in
  `sacsim23.parameters` lines 374-392; the trip rates and the mode-choice
  settings are in `AM Trip Rates` and `AM Mode Choice Settings` with their Cube
  line numbers; the party-split coefficients and the `10*seg34` and `-5` offsets
  are inline in the utilities. The only Cube numbers with no counterpart are the
  ones I-26 records as unread (`35/60`, `1.5`, `2` for the two dead weights),
  the `LOOKUP fail=-999999` (unreachable, since the table is asserted dense),
  and `matvalcache=400` and `array kjtrips=100` which are Cube memory
  directives. No dropped coefficient.
- **Skim core mapping.** The transit skim's `name=` list (deck line 1122) and
  the auto skim's (deck line 697) were read to confirm that `matval(3,1/4/5/6/7/8)`
  is `ivtt/walk/iwait/xwait/fare/brds` and that `mi.2.1` and `mi.2.2` are
  `dati` and `tollda`. Both mappings in the macro are right, and the second is
  what makes D-16 a mislabel rather than a wrong number.
- **Bentley semantics, read rather than recalled.** `REPORT MARGINREC` (`Rn` is
  the row total, "A record is written for each zone (J=1,Zones)"), the FRATAR
  defaults (`MAXITERS` 9, `MAXRMSE` 10), and the ZDATI unsubscripted-index rule
  D-15 and D-17 rest on.
