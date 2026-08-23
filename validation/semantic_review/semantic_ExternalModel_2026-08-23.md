# Semantic review -- ExternalModel.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines 1465-1774 (6 `RUN PGM`
blocks, Cube steps 17 through 22, plus the token `PGM=NETWORK` at 1465).
Reviewed 2026-08-23. Register ids already covering this file: S-20, S-21,
D-07, I-21, I-22, I-23, I-24, U-04, U-06, U-10.

## Verdict

**One ERROR, three WARNINGs, six NOTEs.**

The arithmetic of five of the six blocks reproduces its Cube source exactly.
Every calibrated constant in the range 1471-1774 is accounted for: the six
production rates, the twenty-seven attraction rates, the three deterrence
coefficients, the 1.7 trips-per-worker factor, the 0.9 fraction cap, the
32767 through-trip barrier, the 100 / 0.01 terminal-time rescale, the 0.00001
denominator floor and the 0.00001 write floor all appear either inline with
their Cube line numbers or in `sacsim23.parameters`. The zone-range tests are
carried on `Args.ExternalZoneMax`, the friction-factor interpolation is
reconstructed cell by cell because the class option is a step function, and
the friction table's `LOSRANGE=1-200` window is carried by the same matrix.
The only membership test the R0.3 sweep lists in this line range (line 1534,
`losrange=1-200`) is translated correctly.

The exception is step 20's attraction size terms. A helper macro that sums
eleven, four and twelve weighted zonal categories **replaces its accumulator
instead of adding to it**, so each of the three cross-boundary attraction
vectors collapses to its last category alone. This is the vector-versus-null
trap the brief names, it is the third instance of it in this project, and it
is confirmed on the delivered 2035 output rather than inferred: personal
business and social-recreation external-to-internal trips reach only the 357
zones that have high-school enrolment, and shopping only the 1,507 that have
service employment, out of 2,254, 2,252 and 1,769 eligible zones. The
gateway row totals survive because the row normalization rescales them, so
nothing about the run looks wrong; only the destinations are.

The three WARNINGs are all cases where a register entry or a code comment
states a reason that the source material does not support. None of them
changes a number today. Two of them would change what a later reader
believes about a number, which is the failure mode the brief singles out.

## Block-by-block

### 1465-1468 -- `PGM=NETWORK`, token run for `_zones` -> folded away

Cube opens `?_base.net` purely to publish `@network._zones@`. The conversion
takes the zone count from the centroid nodes of the working network
(`Model Zone IDs`). Measured at 2,315 for 2035, which is what the arrays and
matrices below are sized to. Registered as the U-06 class and duplicated
three more times elsewhere in the deck (I-24). **Agrees.**

### 1471-1494 -- `PGM=GENERATION` step 17, workers by residence and workplace -> `EM Worker PA`

Cube builds two zonal marginals over the full zone system:

    p[1] = zi.1.empres + zi.2.hbwxi/1.7
    a[1] = zi.1.emptot + zi.1.univenr + zi.2.hbwix/1.7

then, in a `PHASE=ADJUST` stack that Bentley's own introduction says runs
once after the I-loop, scales the attractions onto the production total using
the `[0]` marginal subscript. `zdati[1]` is `tazsumdata_15.txt` read
positionally (`tothh=2, empres=3, univenr=6, emptot=16`) and `zdati[2]` is
the thirty-row gateway DBF, whose fields Cube resolves by name because the
file is a DBF. `sum=hbwix,hbwxi` is the duplicate-record aggregation keyword,
not a field declaration; the delivered table has exactly one record per zone
(30 records, verified off the DBF header), so it is inert.

The macro frames both tables onto the full 2,315-zone vector with zero fill,
which is what Cube's zonal reader does for a zone with no record, and forms
the same two expressions. `zsum.WKRS` is column 3 of `tazsumdata_15`, which
step 17 calls `empres` and the writer at Cube line 604 calls `wkrs`;
`zsum.STUUNI` is column 6, which step 17 calls `univenr` and step 20 calls
`stuuni`. Both aliases check out against the `print file=tazsumdata_15.txt`
list at Cube lines 603-618, and reading by name is what U-04 bought. The
balance is `v_a * (tot_p / tot_a)`, associated differently from Cube's
`a[1] * p[1][0] / a[1][0]` but identical to float precision. Measured on the
2035 run: both marginals total 1,266,233.7. **Agrees.**

The output goes to a named `.bin` rather than Cube's fixed-width text, U-10,
and both readers are ours.

### 1498-1538 -- `PGM=DISTRIBUTION` step 18, worker-workplace gravity -> `EM Worker Distribution`

Cube's impedance is the h08 VOT-class-1 drive-alone skim plus an origin and a
destination terminal time, each floored at one minute and rescaled by 0.01
above 100, with gateway-to-gateway pairs forced to 32767 to suppress through
trips. `mi.1.1` is table 1 of `skim.auto.h08.1.mat`, which the `MATO ... name=`
list at Cube line 697 names `dati<per>_<votcl>`, the drive-alone time; the
macro resolves it by that prefix through `Model Auto Time Core`. Friction
factors come from a `LOOKUP` on column 2 of `sacfftpp.txt` with
`INTERPOLATE=Y`, and the gravity runs doubly constrained with
`MAXITERS=25 MAXRMSE=10` over `losrange=1-200`.

The macro builds the same impedance into a working matrix. The two terminal
times land on the two different dimensions correctly: an unflagged vector
broadcasts along the destination and `rowbased = false` puts one on the
origin, which matches `tti` on `i` and `ttj` on `j`. The gateway product test
`(v_ext_o * v_ext) = 1` is `i<=30 && j<=30` written as arithmetic and covers
both directions. `EM Friction Matrix` then evaluates Cube's interpolated
lookup onto a second core in 199 half-open interval passes, closing the last
one on its upper bound, so a cell outside 1-200 matches no interval and stays
at zero -- which is `LOSRANGE` and `FAIL[2]=0` at once. **Agrees on every
term.** The stopping rule does not convert and is S-20; see F3.

The `FREQUENCY` trip-length report at line 1536 is dropped, see F6.

### 1542-1574 -- `PGM=MATRIX` step 19, IX and XI worker fractions -> `EM IXXI Fractions`

Cube accumulates, per origin row, the workers matrix over columns 1 to 30 and
its transpose over the same range, divides by that zone's `P1` and `A1`, caps
both at 0.9, and prints three values per line for zones above 30 only.

The macro takes the same two sums as marginals through a `Gateways` matrix
index applied to the columns and then to the rows, divides by the same two
`workpa` columns with the same `> 0` guards, applies the same cap, and writes
the same zones. `min(0.9, x)` in Cube is a cap and not a clamp -- a negative
value passes through -- and `if ixfrac > cap` reproduces that. 2,285 lines
written, matching the delivered file's row count. **Agrees.**

The comment at line 486 gives the wrong reason for I-21; see F4. It does not
affect the result, because a vectorized row sum has no accumulator.

### 1578-1705 -- `PGM=MATRIX` step 20, external non-work generation and distribution -> `EM External Trips`

Cube fills six zonal arrays each origin pass: three production rates per
household and per job, and three attraction rates over eleven, four and twelve
employment and enrolment categories. It then gates everything below on the
gateway having coded totals, forms `exp(coefficient * 0.5 * (skim + skim'))`
against the md5 skim, multiplies each of the six work matrices by the matching
internal size term, and normalizes each row onto the gateway's coded control
total. The pairing crosses over -- the IX cores use the internal PRODUCTION
rate and are controlled to the gateway's ATTRACTION total, and the reverse for
XI -- and the conversion carries that crossover correctly, `g` framed as
`{PBATTR, PBPROD, SHATTR, SHPROD, SRATTR, SRPROD}` against cores
`{ixpb, xipb, ixsh, xish, ixsr, xisr}`, which matches `fac1..fac6` at Cube
lines 1686-1691 one for one.

All thirty-three calibrated numbers at Cube lines 1614-1650 are present and
correct in `EM Trip Rates`, checked term by term. The three deterrence
coefficients are `Args.DeterrencePB/SH/SR` at -0.0823, -0.0916 and -0.0555.
The size vectors broadcast along the destination, which is `pbprodj[j]`, and
the row factors carry `rowbased = false`, which is `fac1` on `i`.

**Differs in two places.** The attraction size terms are wrong, F1. The gate
is not reproduced and the argument given for not reproducing it does not hold,
F2.

### 1709-1732 -- `PGM=MATRIX` step 21, the assignable external matrix -> `EM External Trips Matrix`

Cube keeps the workers matrix only where either end is a gateway, multiplies
it back by 1.7 to turn workers into home-based-work trips, and folds each IX
core's transpose onto the matching XI core so both directions sit in one
production-to-attraction matrix.

`if (1 - v_ext_o) * (1 - v_ext) = 1 then 0` is `NOT (i<=30 || j<=30)` and
covers both ends. The three transposes pair correctly: `mi.1.1.t + mi.1.2` is
`t1.ixpb + ext1.xipb`, and likewise for cores 3/4 and 5/6. **Agrees.**

### 1736-1774 -- `PGM=MATRIX` step 22, the IX/XI text matrix -> `EM IXXI Matrix Text`

Ten values per gateway-to-internal pair. `mw[1]` is the workers transpose and
`mw[2]` the matrix as stored; `mw[3]` to `mw[8]` copy the six step 20 cores in
order; `mw[9]` is a hard zero, the no-college-out-commuters assumption; and
`mw[10]` splits incoming workers into students in proportion to the
destination's university enrolment against its employment, with the 0.00001
denominator floor and the `max(0, min(mw[2], ...))` clamp, then subtracts.
The column-alignment guard raises the first and last of the ten to 0.00001 on
any pair that carries data.

The macro reproduces all ten in the same order with the same clamps and the
same guard, gated on `i <= 30`. **Agrees on values.** Formatting and row
coverage differ, F7; nothing reads the file (I-22).

## Findings

### F1 [ERROR] `EM Weighted Sum` replaces its accumulator instead of adding, so all three external XI attraction size terms collapse to a single category

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 1619-1650, the personal
business vector shown, shopping and social-recreation are the same shape):

```
            pbattrj[j] =
                zi.2.empedu[j]  * 0.26 +
                zi.2.empfoo[j]  * 0.107 +
                zi.2.empgov[j]  * 0.286 +
                zi.2.empofc[j]  * 0.324 +
                zi.2.empret[j]  * 0.244 +
                zi.2.empsvc[j]  * 0.538 +
                zi.2.empmed[j]  * 1 +
                zi.2.empind[j]  * 0.063 +
                zi.2.tothh[j]   * 0.035 +
                zi.2.stugrd[j]  * 0.113 +
                zi.2.stuhgh[j]  * 0.113
```

**GISDK** (`ExternalModel.rsc` lines 951-961, reached from lines 645-647):

```gisdk
Macro "EM Weighted Sum" (z, rates)
    out = null
    for i = 1 to rates.length do
        pair = rates[i]
        name = pair[1]
        coef = pair[2]
        term = coef * z.(name)
        if out = null then out = term else out = out + term
    end
    Return(out)
endMacro
```

**What differs**: `out` is a genuine null on the first pass, so `out = term`
runs correctly and `out` becomes a VECTOR. On every later pass `out = null`
is an ELEMENTWISE comparison against a vector, which yields a vector of flags
that `if` reads as true, so the `then` branch runs again and REPLACES the
accumulated sum with the current term. The macro returns its LAST term only.

This is the trap the brief names, and this file's own sibling documents it
after it cost a run: `AirportModel.rsc` line 1462 carries the comment
"`TypeOf`, not `= null`: an equality test against a VECTOR compares
elementwise and yields a vector, which the `if` reads as true".

The three affected vectors and the term that survives, in declaration order
inside `EM Trip Rates`:

| core | Cube array | terms | surviving term |
|---|---|---|---|
| `xipb` | `pbattrj` | 11 | `0.113 * STUHGH` |
| `xish` | `shattrj` | 4 | `0.088 * EMPSVC` |
| `xisr` | `srattrj` | 12 | `0.173 * STUHGH` |

In each case the dominant category is one of the ones dropped: `EMPMED` at
weight 1.0 for personal business, `EMPRET` at 1.0 for shopping, `EMPSVC` at
1.0 for social-recreation.

The IX cores are NOT affected. Their size terms are the three production
rates, which are written out inline at lines 640-642 and never go through
this macro.

**What it costs**: **measured on the delivered 2035 run**, not inferred.
Reading `scenarios\mtp_2035\output\_summaries\ixximat.txt` (64,210 pairs
carrying any value) against `tazsumdata_15.bin`:

- `pb_xi` is non-zero in 10,332 pairs and **zero in every pair whose
  destination has `STUHGH = 0`**, 0 exceptions.
- `sh_xi` is non-zero in 43,330 pairs and zero in every pair whose
  destination has `EMPSVC = 0`, 0 exceptions.
- `sr_xi` is non-zero in 10,353 pairs, zero wherever `STUHGH = 0`, and
  **zero in 35,496 pairs whose destination has `EMPSVC > 0`** -- the category
  that carries weight 1.0 in `srattrj`.

By zone, of 2,285 internal zones: 2,254 are eligible destinations for XI
personal business under the Cube formula and 357 receive any; 2,252 are
eligible for XI social-recreation and 357 receive any; 1,769 are eligible for
XI shopping and 1,507 receive any.

By size-term mass, the surviving term is **3.00%** of the correct personal
business total, **6.21%** of shopping and **4.25%** of social-recreation.

The gateway row totals are UNCHANGED, because the row normalization at lines
678-691 rescales each row onto the gateway's coded control total whatever the
shape. So the count of external non-work trips is right and only their
destinations are wrong, which is why nothing in the run looks abnormal. The
error reaches assignment through step 21's `xpb`, `xsh` and `xsr` cores, where
XI is one of the two halves of each.

**Registered?**: no. Cube's code is correct here; this is a conversion error,
not a reproduced defect.

**Suggested fix**: use the type test, matching `AirportModel.rsc` line 1466:

```gisdk
        if TypeOf(out) = "null" then out = term else out = out + term
```

Then sweep every `.rsc` in `src\` for `= null` on anything that can hold a
vector. `PostProcess.rsc` line 196 (`if all = null then all = t`) has the same
shape and should be checked; the other hits from that grep are on file paths,
ids and scalars.

### F2 [WARNING] Step 20's block gate is not reproduced, and the reason given for not reproducing it does not hold

**Cube** (lines 1654-1656 and 1703; the `endif` encloses the row
normalization, not only the size terms):

```
        if (zi.1.pbprod + zi.1.pbattr +
            zi.1.shprod + zi.1.shattr +
            zi.1.srprod + zi.1.srattr > 0)    ;if I is a gateway with trips

            jloop                                    ; mw[1..6] assigned here
            ...
            rs1 = rowsum(1)                          ; and factored here
            if (rs1 > 0) fac1 = zi.1.pbattr / rs1
            ...
            jloop
                mw[1] = mw[1] * fac1
            ...
        endif
```

**GISDK** (`ExternalModel.rsc` lines 597-615):

```
// so a row that is not a gateway, or a gateway with nothing coded, never has
// its working matrices assigned. Whether Cube then writes zeros or the
// previous row's values for that row is not stated anywhere in Bentley's
// documentation, and it would matter a great deal ...
//
// The conversion does not depend on the answer. The row factor is
// `gateway total / row sum`, and a row whose gateway total is zero therefore
// factors to zero whether or not it was ever assigned. Applying the factor to
// every row unconditionally gives the same result as Cube's gate under either
// reading, so the ungated form is used and the question does not arise.
```

**What differs**: the argument proves what the CONVERTED code does, not what
Cube does. The row factoring is INSIDE the gate, so on a row where the gate
is false Cube never computes a factor at all; the "factors to zero" step never
happens. The two readings therefore do not converge:

- If `MW` is cleared per origin record, Cube writes zeros for internal rows
  and the conversion matches.
- If `MW` persists, Cube writes the previously factored gateway row into
  every internal row, and the conversion does not match at all.

Bentley's own text points at the second reading rather than the first.
`matrix_program/221_using_the_matrix_program.md` line 64: "All variables are
initialized to zero (or blank) **before** the I-loop, and are thereafter
altered only by computational statements or internal processing."
`222_control_statements.md` line 2889, on `SET`: "All variables are set to
zero at the beginning of the I-loop, and are **then changed only by the
user**." Neither describes a per-record reset. The HIGHWAY program's help
does state one explicitly for its own work matrices
(`203_control_statements.md` line 2962, "MW[6] was cleared at the beginning of
the ILOOP for I"), and the MATRIX program's help conspicuously does not.

Against that, if `MW` really persisted here the source model would put 2,285
copies of one gateway's trip pattern into `trips.external.mat` and assign
them, which SACSIM's own validation would not have survived. So the
conversion's OUTPUT is very probably right. The reasoning that says so is
not.

The same shape occurs at step 22, Cube lines 1745 and 1772, where the `jloop`
sits inside `if (i <= 30)`; there it lands on a file nothing reads (I-22).

**What it costs**: nothing if `MW` clears per record. If it does not, every
internal row of `trips.external1.mat` and therefore of `trips.external.mat`
differs from the source's, which is the whole non-work external demand.
Unquantified, and it cannot be quantified from the delivery: no Cube-produced
`trips.external1.mat` exists anywhere in `from_client` or `working`.

**Registered?**: no. The question is discussed in the file header and in no
register entry.

**Suggested fix**: no code change. Replace the argument with the honest one --
the conversion takes the "cleared per record" reading, that reading is not
documented, and the evidence for it is that the source model's assignment
results would be absurd under the other. Register it as an `I-*` or `S-*`
entry so it is visible, and note that one run of the Cube deck on 2035 with a
dump of row 31 of `trips.external1.mat` settles it outright.

### F3 [WARNING] S-20 states that no available option reproduces Cube's stopping rule, and `Distribution.UTPS` exposes exactly that option

**Cube** (line 1514):

```
        MAXITERS=25 MAXRMSE=10
```

Bentley defines `MAXRMSE` as a cutoff on `sqrt(Sum(diff^2)/(n-1))` over the
estimated-versus-desired ATTRACTIONS, in trips
(`distribution/229_introduction_to_the_distribution_program.md` line 140).

**GISDK** (`ExternalModel.rsc` lines 334-339, and `DEFECT_REGISTER.md` S-20):

```gisdk
                    // S-20. Cube's `MAXITERS=25 MAXRMSE=10` is 25 iterations
                    // or a root-mean-square error of 10 trips against the
                    // desired attractions, whichever comes first. The
                    // iteration cap converts; the RMSE criterion does not.
                    Iterations: Args.GravityIterations,
                    Convergence: Args.GravityConvergence,
```

S-20 says: "`Convergence` is not an RMSE in trips against the desired
attractions, and the class exposes no option that is", and "there is no
arrangement of the available options that reproduces Cube's exact stopping
point".

**What differs**: `Distribution.Gravity` indeed exposes no such option. Its
sibling `Distribution.UTPS` does -- `ConvergenceMethod`, "Optional. Default is
'RMSE'. Either 'RMSE' or 'Attraction'", alongside `Convergence` and
`Iterations` (`gisdk/references/data/classes.tier1.md` lines 3513-3518). The
same class also carries `FrictionFactorMethod: "Interpolate"`, which is the
other Cube behaviour this file works around, at the cost of 199 whole-matrix
passes per iteration. So the two documented divergences of this block have a
single class that addresses both, and neither S-20 nor the file header
connects them. The header rejects `UTPS` on the friction question for three
reasons -- documented only by a help example, in no shipped model, and applies
K-factors globally rather than per purpose -- and the third does not apply
here, because this deck codes no K-factors.

Separately, both of S-20's premises about which criterion binds first are
unmeasured, and nothing in the converted run reports either. "`Convergence:
0.001`, tight enough that the iteration cap is what normally stops the run"
and "Cube stops as soon as its RMSE drops below 10 trips" are two assumptions
about two different programs, and the entry's stated cost -- "the converted
matrix is at least as well balanced as Cube's and usually better" -- follows
only if both hold. Caliper's help does not define what
`Distribution.Gravity`'s `Convergence` measures at all, so even its units are
an assumption.

The entry's supporting arithmetic does check out. Measured off `workpa.bin`
for 2035: P and A both total 1,266,233.7 over 1,940 zones with non-zero
attractions, mean 653. An RMSE of 10 trips is roughly a 1.5% typical
deviation, and a single deviation of 480 trips on the largest zone (A =
41,396, so 1.2% of it) reaches RMSE 10 on its own. So "already tight" is
right, and priority 3 is defensible.

**What it costs**: nothing today; the substitution errs toward a better
balanced matrix under any reading. What it costs is the decision: S-20 closes
off an avenue that is open.

**Registered?**: S-20, and the entry is the thing in error.

**Suggested fix**: amend S-20 to say that `Distribution.Gravity` exposes no
RMSE criterion, that `Distribution.UTPS` does, and why `UTPS` was not taken.
Add the acceptance test the entry's "if it needs closing" paragraph already
proposes -- compute `sqrt(Sum((estimated_A - A1)^2)/(n-1))` after
`EM Worker Distribution` and log it -- which settles both premises in one run
and costs one vector subtraction.

### F4 [WARNING] I-21's stated basis is contradicted by Bentley, and two of the eight statements it calls redundant are required

**Cube** (lines 1551-1557):

```
        ixworkers = 0
        xiworkers = 0

        jloop j=1,30
            ixworkers = ixworkers + mw[1]
            xiworkers = xiworkers + mw[2]
        endjloop
```

**GISDK** (`ExternalModel.rsc` lines 486-489, and `DEFECT_REGISTER.md` I-21):

```
// I-21. Cube sets `ixworkers = 0` and `xiworkers = 0` before the loop. All
// variables are already zeroed at the start of each I-loop pass, so the two
// statements are redundant. They are correct and harmless, and they are not
// reproduced as anything because a vectorized sum has nothing to zero.
```

I-21 quotes the `SET` help as "All variables are set to zero at the beginning
of the I-loop, and are then changed only by the user" and concludes "Both
blocks run a real I-loop, so all eight statements are redundant."

**What differs**: the quote says the zeroing happens at the beginning of the
I-loop -- once -- and the clause the entry drops, "and are **then changed only
by the user**", rules out any automatic reset between passes. The Matrix
program's own introduction says the same thing without the ambiguity: "All
variables are initialized to zero (or blank) **before** the I-loop"
(`221_using_the_matrix_program.md` line 64).

Under the correct reading, `ixworkers = 0` and `xiworkers = 0` are **required**.
Without them the two accumulators would run across all 2,315 origin records
and every fraction after the first few zones would be nonsense. They are not
redundant, they are the reason step 19 works.

The other six statements I-21 names, `fac1` through `fac6` at Cube lines
1672-1677, ARE redundant, but for a different reason than the entry gives:
each is only read after `if (rsK > 0) facK = ...`, and when `rsK = 0` the
corresponding `mw[K]` row is identically zero, so the factor's value cannot
matter.

The same wrong reading also underpins I-21's closing paragraph, which uses it
to distinguish step 29's `RECI`-driven carried state (D-13) from an I-loop's.
If nothing is cleared between I-loop passes either, that distinction does not
hold as stated. **D-13 is in `DaySimOutputs.rsc` and is outside this review's
scope; it should be re-read against the same two Bentley sentences.**

**What it costs**: no number in this file. The conversion is right: a
vectorized row sum has no accumulator to clear. What it costs is that the
register asserts a Cube semantic that is the opposite of the documented one,
in an entry other entries lean on.

**Registered?**: I-21, and the entry is the thing in error.

**Suggested fix**: rewrite I-21 to say that Cube zeroes variables ONCE before
the I-loop and never again, that step 19's two statements are therefore
load-bearing rather than redundant, and that step 20's six are redundant
because a zero row sum makes the factor unreadable. Then re-read D-13 and
F2 above against the corrected rule.

### F5 [NOTE] D-07 is still PENDING and its stated "reproduce as" is not implemented, correctly

D-07 asks for "explicit boundary handling in the converted distribution steps,
with a count of how many O-D pairs took each boundary branch logged per run".
`EM Friction Matrix` implements the above-range branch (`FAIL[2]=0`) through
the interval sweep and implements no below-range branch at all, and logs no
counts.

That is the right call and the file header at lines 89-102 argues it: the
impedance is the skim plus two terminal times each floored at one minute, so
it is at least 2 on every cell, and `LOSRANGE=1-200` would exclude a
sub-minute cell in any case. Verified against the friction table itself --
`sacfftpp.txt` keys run 1 to 200 with no gaps, exactly the `LOSRANGE` window,
so neither FAIL branch is reachable from step 18 at all.

D-07's status should move to REPRODUCED-as-inert for this module, with the
reachability argument attached, so a later reader does not go looking for the
missing counter. The step 43 half of the entry stays open on its own terms
(D-14).

### F6 [NOTE] Step 18's trip-length frequency report is dropped and is in no register

**Cube** (line 1536):

```
        FREQUENCY BASEMW=8,VALUEMW=1,RANGE=1-100-1,TITLE='Workers TLF (minutes)'
```

The converted step produces no equivalent. `Distribution.Gravity` carries
`CalculateTLD`, which returns trip length distribution statistics through
`GetResult()`, and the macro does call `GetResult()` already -- only to test
it for null.

No number changes; the source's own diagnostic on the worker distribution
does. It belongs in `UPGRADES.md` as a `U-*` entry, or the two lines it takes
to set `CalculateTLD = true` and log the result belong in the macro.

### F7 [NOTE] Step 22's writer differs from Cube's in precision and in row coverage

Cube writes `mato=ixximat.txt, mo=1-10, dec=10*2, pattern=ijm:v,
fields=5,5,0,10` -- ten values at two decimals, in fixed 10-character fields,
with the zero-run compression the writer's help describes
(`222_control_statements.md`, `MAXFIELDS`: "if the repeating portion of
PATTERN is only V and the program encounters a string of zero values, the
program will start a new record"). `EM IXXI Matrix Text` writes all twelve
fields space separated at full precision for all 30 x 2,315 = 69,450 pairs.

Two consequences worth having on the record, neither of which matters because
nothing reads the file (I-22): the 0.00001 write floor prints as `0.00` in
Cube and as `1e-05` here, and Cube writes no record at all for an all-zero
pair where the converted file writes a row of zeros (64,210 of the 69,450
rows carry any value).

### F8 [NOTE] Twelve rows of the friction table are in exponent notation and `s2r`'s handling of them is unverified

`EM Read Friction Table` parses `sacfftpp.txt` with `s2r`, which the gisdk
skill records as returning 0 rather than null on anything it cannot parse.
Column 2, the one this file reads, carries exponent notation on 12 rows, all
at keys 189 and above, first occurrence `9.50136E-05` at key 189. If `s2r`
does not accept exponents those twelve friction factors become 0.

The effect here is nil: the values are around 1e-4 against a table that runs
to 4.9e5 at key 1, so a linear ramp to zero over the last twelve keys is
below any meaningful precision. Recorded because the same reader serves
`AuxiliaryDemand.rsc` lines 280-281 on columns 8 and 9, and those two columns
were checked -- **neither contains any exponent notation**, so the commercial
vehicle distribution is unaffected. Columns 3 to 7 do contain it, from key 71
onward, and no converted step reads them today.

Worth one range assertion in the reader (`if vals[count] <= 0 then Throw`) if
anyone adds a column, since a silent 0 there would be a real friction factor
loss rather than a rounding one.

### F9 [NOTE] The terminal-time floor and rescale are applied in the opposite order to Cube, and the two are equivalent

**Cube** (lines 1520-1521):

```
        tti = max(1, zi.2.termtime[i])   ;now in external data file
        if (tti > 100) tti = tti*0.01    ;should be whole minutes, but rescale if likely in hundredths
```

**GISDK** (`ExternalModel.rsc` lines 283-284):

```gisdk
    v_tt = if v_tt > 100 then v_tt * 0.01 else v_tt
    v_tt = if v_tt < 1 then 1 else v_tt
```

Cube floors then rescales; the macro rescales then floors. The two agree over
every input: the rescale only fires above 100, and 100 * 0.01 = 1, so a
rescaled value can never land below the floor, and a value at or below 100
reaches the floor unchanged either way. Negative and zero inputs floor to 1 in
both. I-23 records that the rescale never fires on the delivered table (all
30 coded values are between 5 and 30), so the branch is currently dead as
well.

Recorded only because a reordered guard is exactly the shape a real defect
takes, and the next reader should not have to re-derive that this one is safe.
