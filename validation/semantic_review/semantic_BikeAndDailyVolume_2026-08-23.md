# Semantic review -- BikeAndDailyVolume.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines 1239-1468
Reviewed 2026-08-23. Register ids already covering this file: D-20, D-21,
I-28, S-04, S-05, S-14 (RETIRED then RETRACTED), S-15, S-18, U-01, U-17

## Verdict

**One ERROR, one WARNING, five NOTEs.** The per-link arithmetic in this file
is exact. Every distance factor, every clamp, every exposure threshold and the
prohibitive-impedance substitution were recomputed independently in Python
straight off the Cube source, over all 22,147 links and both directions
(44,294 link-directions x 6 derived fields = 265,764 values), and **not one
value differs from what the converted step wrote**. The two-stage CLAMP U-17
warns about survives intact in all four of its stages, the same nine periods
are summed, the same links are excluded by the same test, D-20 and D-21 are
reproduced exactly, and the file does NOT carry the pre-retirement S-14 code
(it uses `Neighbors`, the correct spelling for `Matrix.CalculateIntrazonals`,
and it passes both `MinimumValue` and `MaximumValue`).

The single ERROR is in the matrix stage, not the link stage. Cube's
`NOACCESS=0` is written on all six work matrices of the first `PATHLOAD`, and
the macro correctly recognises that the test must be made on the minimised
core and applied to all six. It then destroys its own mask: the loop that
applies it iterates `BIKEDIST` FIRST, so the first pass zeroes `BIKEDIST` and
the five later passes test a core that is now zero everywhere. **59,976 pairs
(1.12% of all interzonal cells) carry a plausible non-zero `DISTANCE`,
`dist01`, `dist02`, `dist03` and `dist04` where Cube writes zero**, and four of
those five cores are read by DaySim. Measured off the delivered
`skim.bike.omx`, not inferred.

## Block-by-block

### 1239-1249 -- `PGM=network` step 13 Compute daily volume -> "BK Daily Volume"

**Cube.** Reads `?_base.net` plus `vo.h07.net`, `vo.h08.net`, `vo.h09.net`,
`vo.md5.net` and writes `temp.net` carrying
`dyv = li.02.vt_1 + li.03.vt_1 + li.04.vt_1 + li.05.vt_1`. Four of the nine
periods. The split into two blocks exists because one `RUN PGM=NETWORK` cannot
read enough `NETI` files.

**Cube's `vt_1`, confirmed from the Bentley HIGHWAY help rather than from
recall** (`bentley/cube_voyager/highway_program/203_control_statements.md`
line 864):

> VT _ = Non-directional (two-way) total volume (counterpart of V)

So `vt_1` is `V_1(AB) + V_1(BA)`, and `HA Write Back` sets
`AB_<per>_VOL = AB_Flow_PCE`, which is that deck's `V` function. The sum of the
AB and BA columns is therefore `vt_1` exactly.

**Macro.** One pass over `Args.Links`, `total = 0` then
`total = total + nz(AB_<per>_VOL) + nz(BA_<per>_VOL)` over all nine
`Args.periods` (`h07 h08 h09 md5 h15 h16 h17 ev2 n11`), written to a single
non-directional `DAILYVOL` field. U-17 / U-01, and `temp.net` is retired.

**Agree.** The nine periods are the four of step 13 plus the five of step 14,
in that set. The accumulator is NOT the `= null then` trap the brief warns
about -- it initialises to the scalar `0` and uses `+`, so the first pass
promotes it to a Vector and every later pass adds. Verified on the delivered
network: `sum(DAILYVOL) / sum(nine-period AB+BA volumes now on the layer) =
1.0159`, which is the one-iteration lag a converged feedback run produces
(Cube has the identical lag, since its `vo.*.net` are the previous pass's
assignment output). The last period alone would have given a ratio near 0.18,
so all nine terms are present.

### 1252-1404 -- `PGM=NETWORK` step 14 Build Bike Skim Matrix -> "BK Daily Volume" (tail) + "BK Bike Distance" + "BK Dist Factor"

**Cube.** Adds the remaining five periods to `dyv`; deletes every link whose
`capclass mod 10` is 1, 6, 8 or 9; writes a constant `tsva=100`; then computes
per record a distance factor, a generalized distance and four exposure
measures, and dumps the survivors to `bike07l.dbf` / `bike07n.dbf`.

The exclusion, line 1263-1264:

```
comp _func=capclass-(10.0*int(capclass*0.1))
if (_func=1,6,8,9)delete
```

That is Cube LIST MEMBERSHIP, not an arithmetic expression. It is the only
inclusive-range construct in this line range and `analysis\INCLUSIVE_RANGES.md`
line 50 catalogues it as `list`.

The factor, per class, written as four separate statements each time:
accumulator to `0.0`, the quadratic ONLY when `dyv >= 10000`, a ceiling, then a
floor. The floor is what a quiet link gets, because the formula never ran.

**Macro.** `BK Bike Distance` transcribes the sequence rather than the intent,
per class, through `BK Dist Factor`:

```gisdk
Macro "BK Dist Factor" (dyv, dv2, base, lin, quad, ceiling, floor)
    f = 0.0
    if dyv >= 10000 then f = base - lin * dyv + quad * dv2
    if f > ceiling then f = ceiling
    if f < floor then f = floor
```

with the six class parameter sets, a default of 1.0 for any class outside
{0,1,2,3,8,9}, and the four overlapping exposure tests. The `delete` becomes
`BIKEOK = 0` and a prohibitive 999999 on both minimised fields, per S-15.

**Agree, verified numerically rather than by eye.** All 22,147 records of
`scenarios\mtp_2035\output\networks\Highway.bin` were re-derived in Python
from `AB BIKE` / `BA BIKE`, `DAILYVOL`, `AB DISTANCE` / `BA DISTANCE` and the
capclass rule, using the Cube statements above and nothing from the `.rsc`:

| checked | link-directions | mismatches > 1e-4 |
|---|---|---|
| `AB/BA_BIKEDIST` | 44,294 | **0** |
| `AB/BA_BIKEWLK` | 44,294 | **0** |
| `AB/BA_DIST01` | 44,294 | **0** |
| `AB/BA_DIST02` | 44,294 | **0** |
| `AB/BA_DIST03` | 44,294 | **0** |
| `AB/BA_DIST04` | 44,294 | **0** |

`BIKEOK` sums to 16,666 and my independent count of the AB-then-BA capclass
rule is also 16,666. The reported direction-split count is 50 on 2035 and my
independent count is 50.

Bike classes present on the network are exactly {0, 1, 2, 3, 8, 9} in both
2020 and 2035, so the default-1.0 branch never fires (NOTE F5).

`comp tsva=100` is not converted -- I-28, correctly registered as inert.

### 1409-1414 -- `PGM=NETWORK` step 14b, build `bike07.net` -> "BK Build Network"

**Cube.** Builds `bike07.net` from the two DBFs, sized with
`zones=@network._zones@`. That is Cube's mechanism for getting a network with
links removed; the node table drops orphaned nodes with them.

**Macro.** `Network.Create` off `Args.Links` with NO `Filter`, registering
`GenDist` (the generalized distance), `Walk` (plain distance, also carrying
999999 on an excluded link), `Dist` (the real coded distance) and `D01`-`D04`.
Then `Network.Settings.CentroidFilter = "[Zone Centroid] = 'Y' and ID <= 30"`.

**Agree on the network. D-21 is reproduced exactly.** Cube's `THRUNODE=31`
(lines 1423 and 1431) bars node numbers below 31 from being intermediate points
and admits everything at or above 31, so the 2,285 internal centroids become
legal through nodes. Read off the delivered node table: 13,762 nodes, 2,315
carry `Zone Centroid = 'Y'`, their ids are 1..2315 contiguous, and exactly 30
of them are <= 30. So the filter designates precisely nodes 1-30 as centroids,
which bars precisely nodes 1-30 as through nodes -- the identical set Cube's
`THRUNODE=31` bars. The register's reading and the code's implementation are
the same reading.

The `Filter` question is F2 below: the code does not use one, but three
documents still say it does.

### 1417-1452 -- `PGM=HIGHWAY` step 15 build bike skims -> "BK Skim"

**Cube.** Two `PATHLOAD`s over one network into seven named work matrices.
The first minimises `li.BikeDist` and takes `pathcost` plus five
`PATHTRACE`s, every one of them carrying `NOACCESS=0`. The second minimises
`li.distance` into `mw[7]`, also `noaccess=0`. Then seven `lowest(n, 1,
0.0005, 10000) * 0.5` intrazonals written into the diagonal by `jloop j=i`,
with the seventh reading core SIX (D-20).

**Macro.** Two `Network.Skims` runs over `Args.BikeNet`, origins and
destinations `[Zone Centroid] = 'Y'`, minimising `GenDist` and `Walk`. The
walk core is copied in, the cores are renamed to Cube's names, the noaccess
zeroing is applied, then `CalculateIntrazonals` over six cores and the D-20
copy of `dist04`'s diagonal into `WALKDIST`'s.

**Differ on the noaccess zeroing.** See F1. Everything else agrees:

- `AddSkimField({"Dist", "All"})` -- "All" is the whole-path accumulation, so
  it is `PATHTRACE`. Confirmed against `data/classes.tier1.md` line 9486.
- The intrazonal call carries all four of Cube's `lowest` arguments:
  `Neighbors: 1` (Cube's neighbour count), `Factor: 0.5` (the `* 0.5`),
  `MinimumValue: Args.BikeIntrazonalFloor` = **0.0005**, and
  `MaximumValue: Args.IntrazonalCeiling` = 10000. `Args.IntrazonalFloor`
  (0.005, the distance skim's) is correctly NOT used here.
- **The file does NOT carry the pre-retirement S-14 code.** The parallel
  finding on `HighwaySkimming.rsc` does not repeat here. `Neighbors` is the
  American spelling, which is the correct one for
  `Matrix.CalculateIntrazonals` (`data/classes.tier1.md` line 6008); the
  British `Neighbours` belongs to the sibling `Distribution.Intrazonal` class,
  and the skill's `modeling/skimming.md` warns against carrying one spelling
  to the other. Both `MinimumValue` and `MaximumValue` are present.
- Ordering is Cube's: noaccess zeroing first, so a zeroed cell then falls
  below the 0.0005 floor and the intrazonal ignores it.
- **D-20 confirmed in the delivered output.** `WALKDIST`'s diagonal is
  bit-identical to `dist04`'s across all 2,315 zones (`numpy.array_equal`
  returns True; both run 0.004887198098003864 to 2.3882460594177246).
- The 999999 / 100000 pair is safe on this data: the longest surviving path in
  the whole file is 184.89 miles, three orders of magnitude below the cut.

### 1456 -- `CONVERTMAT` -> "BK Export OMX"

**Cube.** `skim.bike.mat` -> `skim.bike.omx`, OMX, compression 7.

**Macro.** `CopyMatrix` on the first core's currency with `OMX: True` and
`Type: Double`. No `Cores` option, so every core is copied.

**Agree.** Read off the delivered file: seven datasets (`BIKEDIST`,
`DISTANCE`, `WALKDIST`, `dist01`-`dist04`), all `float64`, all 2,315 x 2,315,
`lookup/Origin` = 1..2315 ascending and contiguous. S-18's two hard
requirements both hold. `COMPRESSION=7` has no `CopyMatrix` equivalent and
cannot change a value.

### 1465-1468 -- `PGM=NETWORK`, `log var=_zones`

Not in this file. `analysis\BLOCK_MAP.md` files it under
`BikeAndDailyVolume.rsc`, but the conversion accounts for it in
`ExternalModel.rsc` line 10 ("token `run pgm=network` for _zones -- folded
away, U-06 class"), which is where it belongs, since the variable it sets is
consumed by step 17. Not a gap. Worth a one-line correction to BLOCK_MAP.

## Findings

### F1 [ERROR] The `NOACCESS=0` mask is destroyed by the first pass of the loop that applies it, so five of six cores are never zeroed

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 1423-1429):

```
        PATHLOAD PATH=li.BikeDist, thrunode=31,
           MW[1]=pathcost,NOACCESS=0,
           MW[2]=PATHTRACE(LI.DISTANCE),NOACCESS=0,
           MW[3]=PATHTRACE(LI.dist01),NOACCESS=0,
           MW[4]=PATHTRACE(LI.dist02),NOACCESS=0,
           MW[5]=PATHTRACE(LI.dist03),NOACCESS=0,
           MW[6]=PATHTRACE(LI.dist04),NOACCESS=0
```

Every one of the six work matrices carries its own `NOACCESS=0`, so a pair with
no path gets zero on all six.

**GISDK** (`BikeAndDailyVolume.rsc` lines 552-560):

```gisdk
    // NOACCESS IS PER PAIR, NOT PER CORE. Cube writes `NOACCESS=0` on every
    // MW of the PATHLOAD, so an unreachable pair zeroes its WHOLE vector --
    // including the traced real distance, which would otherwise come back as
    // a perfectly plausible number on a pair that has no path. The test is
    // therefore on the MINIMIZED core and the result is applied to all six.
    for c in {"BIKEDIST", "DISTANCE", "dist01", "dist02", "dist03",
              "dist04"} do
        m.(c) := if m.("BIKEDIST") >= 100000 then 0 else m.(c)
    end
```

**What differs**: the comment states the requirement correctly and the loop
then breaks it. `"BIKEDIST"` is the FIRST element of the list, so the first
pass writes zeros into `BIKEDIST` wherever it was at or above 100000. Every
later pass evaluates `m.("BIKEDIST") >= 100000` against the core it has just
zeroed, the condition is false everywhere, and the `else` branch copies each
core onto itself unchanged. `DISTANCE`, `dist01`, `dist02`, `dist03` and
`dist04` are never zeroed on an unreachable pair.

This is the mask-consumed-by-its-own-first-write shape, not the `= null`
elementwise trap, and it survives review because the list reads like a plain
set of cores rather than a sequence with a dependency in it.

`WALKDIST` is unaffected: line 563 tests it against itself, in its own
statement, after the loop. `BIKEDIST` itself is correct, because it is the
first pass.

**What it costs**: measured off the delivered
`scenarios\mtp_2035\output\skims\skim.bike.omx`, 2,315 x 2,315.

| | |
|---|---|
| unreachable interzonal pairs (`BIKEDIST` = 0 off-diagonal) | **59,976** of 5,356,910 (1.120%) |
| the same count on `WALKDIST`, which zeroes correctly | 59,976 |
| off-diagonal zeros on `DISTANCE` | **0** |
| of the 59,976, cells carrying a non-zero `DISTANCE` | **59,976** (mean 94.02 mi, max 184.89) |
| carrying a non-zero `dist01` | 57,337 (mean 15.65, max 47.08) |
| carrying a non-zero `dist02` | 57,014 (mean 10.19, max 52.10) |
| carrying a non-zero `dist03` | 58,468 (mean 2.94, max 20.44) |
| carrying a non-zero `dist04` | 50,024 (mean 0.86, max 7.26) |
| zones affected | **all 2,315**, as origin and as destination |

`DISTANCE` having exactly zero off-diagonal zeros while `BIKEDIST` has 59,976
is the direct signature of the bug: no cell on any core after the first one
was touched.

The cost lands in two places.

*Off the diagonal.* Four of the five wrong cores -- `dist01` through `dist04`
-- are in DaySim's roster as attributes of the bike route. On 1.12% of pairs
DaySim is handed a set of exposure distances describing a route that does not
exist, alongside a `BIKEDIST` of zero for the same pair. `DISTANCE` is the one
core the roster does not name, so its 59,976 wrong cells are inert.

*On the diagonal.* `CalculateIntrazonals` takes the lowest value in the row at
or above 0.0005, so a contaminated cell can become a zone's own intrazonal.
Recomputed against a mask that excludes the unreachable pairs:

| core | zones whose intrazonal comes from an unreachable pair | largest change |
|---|---|---|
| `dist01` | 22 of 2,315 | 1.142 mi |
| `dist02` | 15 of 2,315 | 0.299 mi |
| `dist03` | 11 of 2,315 | 0.900 mi |
| `dist04` | **12 of 2,315** | 0.899 mi |
| `DISTANCE` | 6 of 2,315 | 6.209 mi |

The `dist04` row is the one that carries furthest: D-20 copies `dist04`'s
diagonal into `WALKDIST`'s, and DaySim reads `WALKDIST` as both the intrazonal
walk distance and the intrazonal walk time. So twelve zones' intrazonal walk
distance is currently derived from a path that does not exist, on top of being
derived from the wrong core.

**Registered?**: **No.** S-15 registers the 999999 substitution and states that
the step "zeroes every cell at or above 100000 -- which is Cube's own
`noaccess=0` for those pairs". That is what the code intends and not what it
does. Nothing in the register describes the five cores being missed.

**Suggested fix**: move `"BIKEDIST"` to the END of the list, so the mask
survives until the last pass:

```gisdk
    for c in {"DISTANCE", "dist01", "dist02", "dist03", "dist04",
              "BIKEDIST"} do
        m.(c) := if m.("BIKEDIST") >= 100000 then 0 else m.(c)
    end
```

That is a one-line change and it is order-fragile in exactly the way that
caused this, so it should carry a comment saying `BIKEDIST` must stay last.
The order-robust alternative is to add a scratch core holding the flag, zero
the six against the scratch core, and drop it before the export; it costs one
core and removes the dependency. Either way, `BK Skim` should re-run before the
next validation pass, since the current `skim.bike.omx` on all scenarios
carries the wrong values and the step is inside the feedback loop.

### F2 [WARNING] U-17, the parameters file and ARGS_REGISTRY all still describe the link exclusion as a `Network.Create` `Filter`, which the code does not use

**Register** (`UPGRADES.md`, U-17):

```
**`bike07l.dbf` and `bike07n.dbf`.** ... That is Cube's
way of getting a network with links removed. `Network.Create` takes a
`Filter`, so the exclusion is a query and the network is built in one call
from the link layer directly. ...

**No value changes.** The same links are excluded by the same test, the same
nine periods are summed, and the network the skim runs on carries the same
attributes. What changes is that three files stop existing.
```

`src\flow_chart\sacsim23.parameters` line 165 says the same thing:

```
    Args.BikeNet = { ... "Description": "Bike network. Cube's capclass DELETE becomes Network.Create's Filter, and only zones 1-30 are designated centroids, which is what Cube's THRUNODE=31 does -- D-21" }
```

and `ARGS_REGISTRY.md`, "BikeAndDailyVolume.rsc", repeats it:

```
The other two are
Cube's way of building a network with links removed; `Network.Create` takes a
`Filter`. See U-17.
```

**GISDK** (`BikeAndDailyVolume.rsc` lines 423-428):

```gisdk
    o = CreateObject("Network.Create")
    o.LayerDB = Args.Links
    o.OutNetworkName = Args.BikeNet
    // NO `Filter`. Cube deletes the excluded links and we price them out
    // instead, because removing them orphans the external stations' centroids
    // and the skim then refuses to run at all. See the header, and S-15.
```

**What differs**: the mechanism. `Network.Create`'s `Filter` was tried on
2026-08-19, orphaned the external stations' centroids and made `Network.Skims`
refuse the whole run; the second half of the S-15 entry records that and the
999999 substitution that replaced it. U-17 was never updated. Three documents
therefore describe a mechanism the code abandoned, and the one that says
loudest that this is safe -- U-17's "No value changes" -- rests on it.

The distinction is not cosmetic. A `Filter` removes the link and its orphaned
nodes, which reproduces Cube's `delete` and genuinely changes no value. The
999999 impedance keeps the link and every node, and reproduces Cube only
because the noaccess zeroing catches the resulting absurd path costs. That
makes the exclusion a registered SUBSTITUTION with a documented failure mode,
not a value-neutral upgrade -- and F1 is that failure mode firing on five of
six cores. Anyone auditing the exclusion from U-17 alone would conclude there
was nothing to check.

**What it costs**: nothing directly. It made F1 harder to find, which is what a
wrong register entry costs.

**Registered?**: the mechanism is, under "S-15's SECOND REASON, found on the
bike network 2026-08-19". The three documents above contradict it.

**Suggested fix**: rewrite U-17's second paragraph to say that `Network.Create`
is called with no `Filter` and that the exclusion is carried as S-15's
prohibitive impedance, cross-reference S-15's second reason, and downgrade "No
value changes" to cover only the two claims that survive independently -- the
same links are excluded by the same test (verified, 16,666 of 22,147 kept on
2035) and the same nine periods are summed (verified). Correct the
`Args.BikeNet` description and the ARGS_REGISTRY paragraph to match.

### F3 [NOTE] ARGS_REGISTRY's list of added link fields omits `BIKEWLK`

`ARGS_REGISTRY.md`, "BikeAndDailyVolume.rsc":

```
**The link fields this step ADDS to `Args.Links`** are `DAILYVOL`
(non-directional, Cube's two-way `dyv`), `BIKEOK` (the capclass exclusion,
S-05), and the AB/BA pairs `BIKEDIST`, `DIST01`, `DIST02`, `DIST03`,
`DIST04`.
```

The macro also adds `AB_BIKEWLK` / `BA_BIKEWLK` (line 258), and both are on the
delivered link table. They are the field the walk `PATHLOAD` minimises and the
only reason the walk path does not ride a freeway, so they are the least
droppable pair in the list. No code change; the registry line needs the two
names.

### F4 [NOTE] Two `AddFields` passes run on the same populated layer, and it is measured safe here

`BK Daily Volume` opens `Args.Links`, adds `DAILYVOL` and writes it.
`BK Bike Distance` reopens the same layer, adds thirteen more fields, then
reads `lyr.DAILYVOL` back. That is the shape the brief flags -- a second
`AddFields` on a populated table nulling an earlier field.

It is safe as written, and the evidence is direct rather than argued: my
independent recomputation of all six derived fields depends on `DAILYVOL`
having been read correctly, and it matched on all 44,294 link-directions. The
distinguishing detail is that no added name collides case-insensitively with an
existing column, which is the mechanism behind the documented failure
(`gisdk/references/domains/table_construction.md`). Recording it so the next
reader does not have to re-derive it.

### F5 [NOTE] The default distance factor of 1.0 has no data behind it on any delivered network

Cube sets `distfac = 1.0` at line 1275 and only overwrites it for classes 0, 1,
2, 3, 8 and 9; the macro mirrors that with `f = 1.0` before the six tests.
Counted over both directions of every link:

| scenario | bike classes present |
|---|---|
| base_2020 (22,137 links) | 0: 35,020 / 1: 1,874 / 2: 6,170 / 3: 721 / 8: 316 / 9: 173 |
| mtp_2035 (22,147 links) | 0: 30,771 / 1: 3,552 / 2: 9,070 / 3: 523 / 8: 201 / 9: 177 |

Nothing outside {0,1,2,3,8,9}, so the fall-through never fires. It is correctly
carried anyway -- a future network could code a class 4 -- but no test of this
model exercises it.

### F6 [NOTE] S-05's "take AB where it is coded" rule cannot tell a coded capclass 0 from a blank, and the case is empty on both networks

`BK Bike Distance` line 290 is `if cc = 0 then cc = v_ccb[i]`, character for
character `dataprep\tnw2_prepare.rsc` line 205. Cube's capclass 0 is a real
coded class -- the auto skim's own exclusion list is `capclass = 0,7,99,61` --
so a link genuinely coded 0 in AB is indistinguishable from a blank and falls
through to the BA value. `capclass 0 mod 10 = 0` is not in the excluded set, so
Cube would keep such a link; if its BA value were excluded, our rule would drop
the whole link. The diagnostic counter would not report it either, because
`n_split` only counts records where both directions are above zero.

Measured, and the exposure is nil: `AB CAPCLASS = 0` occurs on **0 of 22,147**
links in 2035 and **0 of 22,137** in 2020. Every link is coded in the AB
direction; the 4,412 blanks are all on the BA side, where the fallback is doing
exactly its intended job. No change wanted. Worth adding to S-05, which
currently states the blank-is-zero reasoning without noting that the zero is
also a live class value.

## Constants cross-check (R6.1) for lines 1239-1468

Every literal in the Cube range, and where it lands:

| Cube constant | where |
|---|---|
| the nine `li.NN.vt_1` terms | `Args.periods`, `.parameters` line 50 |
| `10.0`, `0.1` (the mod-10 expression) | macro line 291 |
| `1,6,8,9` (list membership) | macro line 293, and again at 297 for the BA verdict |
| `100` (`comp tsva=100`) | **deliberately dropped, I-28** |
| `1.0` (distfac default) | macro line 317 |
| `10000` (the formula guard) | `BK Dist Factor` line 393 |
| `1.00 / 1.0E-06 / 1.0E-09 / 2.5 / 1.0` (class 0) | macro line 318-319 |
| `0.80` (class 1) | macro line 320 |
| `0.9 / 1.0E-06 / 4.5E-10 / 1.5 / 0.90` (class 2) | macro line 321-322 |
| `1.0 / 1.0E-06 / 6.0E-10 / 2.0 / 1.00` (class 3) | macro line 323-324 |
| `1.1 / 1.0E-06 / 1.85E-09 / 4.0 / 1.10` (class 8) | macro line 325-326 |
| `1.0 / 1.0E-06 / 1.3E-09 / 3.0 / 1.00` (class 9) | macro line 327-328 |
| `15000` (dist02 and dist03) | macro lines 340, 341, 342 |
| `20000` (dist03 class 2, dist04 class >= 8) | macro lines 341, 345 |
| `10000` (dist03 class >= 8) | macro line 342 |
| `25000 / 40000 / 30000` (dist04) | macro lines 344, 344, 345 |
| `31` (`THRUNODE`, both PATHLOADs) | `Args.ExternalZoneMax` = 30, used as `ID <= 30`, macro line 464 |
| `1-7` (`MO=1-7`) | the seven cores, macro lines 539-542 and 549-550 |
| `0.0005` (`lowest` floor, all seven) | `Args.BikeIntrazonalFloor`, `.parameters` line 74 |
| `10000` (`lowest` ceiling, all seven) | `Args.IntrazonalCeiling`, `.parameters` line 73 |
| `1` (`lowest` neighbour count) | `Neighbors: 1`, macro line 572 |
| `0.5` (the halving) | `Factor: 0.5`, macro line 573 |
| `6` in `iz7=lowest(6,...)` | D-20, reproduced at macro lines 582-583 |
| `COMPRESSION=7` | no `CopyMatrix` equivalent; cannot change a value |

No dropped coefficient. The one omission is `tsva=100`, which is I-28 and
registered.
