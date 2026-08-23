# Semantic review -- TransitSkimming.rsc

Cube source: `RUN_sacsim23_2035_AO181_pricing.s` lines 934-1237
(3 `RUN PGM` blocks: step 10 lines 934-950, step 11 lines 957-1065,
step 12 lines 1094-1174, plus the 15 `CONVERTMAT` calls at 1214-1232).
Reviewed 2026-08-23. Register ids already covering this file: D-02, S-01,
S-04, S-05, S-08, S-09, S-11, S-13, S-18, I-03, I-04, U-16.

## Verdict

**One ERROR, one WARNING, six NOTEs.** The heart of the file is sound. The
step 11 link-time chain is transcribed in Cube's own order, term for term, and
the one place where the transcription of a condition is not exact is measured
inert on this network. The `MUSTUSEMODE` conversion is implemented exactly as
`MODEUSE_vs_MAINMODE.md` concludes -- priority 2 in the class's `MODEUSED_*`
column plus a post-skim zero-in-vehicle-time mask, with `MainModeField` unset
everywhere in the tree -- and it is verified on the delivered skims: zero
served cells in `mustrail` or `mustcomm` carry no required-mode in-vehicle
time. The per-mode in-vehicle cores are requested as the qualified
`"<MODE_NAME>.<IMP_FLD>"` form and NOT as `"<mode>.TransitTime"`, so S-09 is
not reintroduced. The S-13 boarding reconstruction implements exactly the rule
the register states, including the `> 0` test the entry warns about. The
period-to-`HDWAYPERIOD` mapping, the five reverse-direction factors, the two
blend weights, the floor and the dead-link threshold all resolve to the right
parameters, and the accumulator patterns the brief warns about are absent.

The ERROR is in a single core. `compti` is Cube's `COMPCOST`, a generalized
cost expressed in **minutes** (Bentley: `VALUEOFTIME` "converts monetary fares
into generalized cost"). It is mapped to TransCAD's `"Generalized Cost"`,
which is measured here to be in **dollars**. The two differ by exactly the
value-of-time conversion, `6.13 / 60 = 0.102167`, and the only live consumer,
`AirportModel.rsc`'s park-and-ride utility, transcribes Cube's `-0.07`
coefficient literally against it.

---

## Block-by-block

### 934-950 -- `PGM=NETWORK`, "step 10 Transit background network prep" -> folded into `TS Link Times` and dataprep

**What Cube computes.** One pass over `?_base.net`. For each directional base
link record it writes `fftime_r = distance * 20` (3 mph), overridden by
`distance * 60 / speed` where a speed is coded, and dumps `a, b, distance,
fftime_r, capclass` to `templink.dbf`. The table exists for exactly one
purpose: step 11 reads it back with A and B swapped, which both makes the
transit background network two-way and hands each reversed record the FORWARD
direction's free-flow time.

**What the conversion does.** There is no `templink` and no
`Args.TempLinkTable`. `dataprep\geo2_build.rsc` reproduced the two-way
topology as `Dir = 0` on every link, and the value the flipped table carried
is recomputed in `TS Link Times` from the opposite direction's coded speed
(`ff_other`, line 481) or from `Args.TransitReverseSpeed = 3.0` (line 482).
U-16 records the retirement of both Args names.

**Agree.** `d * 60 / 3` is `d * 20` and the 3 mph value is parameterised with
Cube's own spelling in the Description. See F2 for the one condition that does
not carry.

### 957-1065 -- `PGM=NETWORK`, "step 11 Transit background network prep" -> `TS Link Times` + `TS Build Network`

**What Cube computes.** Merges five loaded highway networks
(`vo.h07`, `vo.md5`, `vo.h15`, `vo.ev2`, `vo.n11` as `neti[1..5]`), the base
network (`linki[6]`), `transit_links.csv` (`linki[7]`), `station_links.csv`
(`linki[8]`), the flipped `templink.dbf` (`linki[9]`) and `pnr.dbf`
(`linki[10]`), with `merge record=true`. Then, in this order:

1. `fftime = 0`; `if (li.6.speed>0) fftime = li.6.distance*60/li.6.speed`
2. `<per>time = max(fftime, 0.35*fftime + 0.65*li.<n>.time_1)` for the five
   periods, `neti[1..5]` mapping to `am4, md6, pm3, ev2, ni9`
3. `if (li.<n>.buslane > 0)` the same with `0.85 / 0.15`
4. `if (fftime=0)` all five times become `li.9.fftime_r` times
   `1.2 / 1.1 / 1.2 / 1.05 / 1.0`
5. the distance chain: base, then `transit_links`, then `station_links`, then
   the reverse direction, then the 0.10 mile park-and-ride cap, then
   straight-line from the endpoint coordinates
6. `if (<per>time = 0 || li.<n>.time_1 >= 999) <per>time = distance*4`
7. `if (li.7.speed>0)` all five times become `distance*60/li.7.speed`
8. `mode`, `or_tomode` copied from `transit_links.csv`; `neto` with a
   thirteen-field `exclude=` list

**What the macro does.** `TS Link Times` (348-529) runs the same seven stages
in the same order on the transit line geography, per direction, with the
congested term and the bus-lane flag read from the working highway database by
link id and the period selected through `Args.transitPeriodNet`. Stage 5 is
absent because it was resolved once into `Length2` by
`dataprep\build_transit_nodes.py` (`PNR_MAX_MILES = 0.10`,
`FEET_PER_MILE = 5280.0`) and `geo2_build.rsc`. Stage 8's `mode` and
`or_tomode` are `TransitMode` and the route-system mode assignment, both built
offline. `TS Build Network` (549-634) is `neto`, as five `.tnw` files rather
than one network with five time columns (U-16).

**Agree, with one exception.** Every coefficient and every threshold matches:

| Cube | converted | value |
|---|---|---|
| `0.65` congested weight | `Args.TransitCongestedWeight` | 0.65 |
| `0.35` free-flow weight | `1 - w`, line 471 | derived |
| `0.15` bus-lane congested weight | `Args.TransitBusLaneWeight` | 0.15 |
| `0.85` bus-lane free-flow weight | `1 - w`, line 471 | derived |
| `1.2, 1.1, 1.2, 1.05, 1.0` | `Args.transitReverseFactor` | same, same order |
| `distance*4` | `Args.TransitFloorSpeed` | 15.0 mph |
| `distance*20` | `Args.TransitReverseSpeed` | 3.0 mph |
| `li.n.time_1 >= 999` | `Args.TransitDeadTime` | 999.0 |

`max(fftime, blend)` is `if ff > t then t = ff` (line 472). The bus-lane
variant is expressed as a change of weight rather than a second `max`, which
is algebraically the same statement. The ORDER claim in the file's own header
holds: the reverse-direction branch is at 480-485 and the floor at 489-492, so
a reverse-direction time survives the floor's `t = 0` test; and the
`transit_links.csv` speed override is at 496-499, last, so it beats
everything.

The `neti[n]` to period mapping is right.
`Args.transitPeriodNet = {am4: "h07", md6: "md5", pm3: "h15", ev2: "ev2",
ni9: "n11"}` is exactly Cube's `neti[1..5]` against its `am4time..ni9time`.

The exception is stage 4's guard. See F2.

Verified on data rather than by reading: on `mtp_2035` all 1,543 base links
with no coded speed in either direction carry `AB CAPCLASS = 99`, `61` or
`62`, and every capclass-99 link carries `AB_h07_TIME = 9999`, so the floor
fires on the forward direction in both models and the reverse-direction branch
fires on the reverse in both. The two agree exactly on all of them.

### 1068-1090 and 1176-1206 -- the period loop and the Cube Cluster scaffolding

`loop p=1,6` with `trper` set for `p=1..5` and `p=6` carrying only
`pid=3 ; dummy thread to carry wait4files`. `IF (p = 1-5)` is a membership
test, correctly read as periods 1 through 5. The `hdp` assignment is
`1,2,4,3,5` against `trper` `am4, md6, ev2, pm3, ni9`, which is one ordering
of the same pairing: `HDWAYPERIOD` 1..5 is `am4, md6, pm3, ev2, ni9`.

`Args.transitPeriods` is `{am4, md6, pm3, ev2, ni9}`, so the loop index `p`
IS Cube's `hdp`, and `Headway<p>`, `TimeFac<p>`, `TN_IWAIT<p>` and
`IMP_FLD<p>` all address the right column. `dataprep\tnw7_boardings.rsc:73`
carries the same pairing explicitly. `Args.transitReverseFactor[p]` is indexed
by the same `p` and its values are in the same order.

`DistributeMultiStep` / `EndDistributeMultiStep` / `Wait4Files` and the sixth
pass convert to nothing: I-04.

### 1094-1174 -- `PGM=PUBLIC TRANSPORT`, "step 12 transit skims" -> `TS Skim Class` + `TS Mode Groups` + `TS Cube Cores`

**What Cube computes.** One PT run per period over `transitbackground.net`,
against four factor files, writing four eleven-core matrices. `PARAMETERS
TRANTIME = (li.@trper@time)`, `HDWAYPERIOD = @hdp@`, `FARE = T`.

`PHASE=DATAPREP` emits two `GENERATE` blocks:

- zonal access and egress, `fromnode=31-2999 tonode=3000-20000`,
  `COST=li.distance*15` (4 mph), `MAXCOST[1]=10*40.`, `NTLEGMODE=13`,
  `ONEWAY=F`, `DIRECTION=3`, `MAXNTLEGS=10*5`
- stop-to-stop transfers, `fromnode=3000-20000 tonode=3000-20000`, same cost,
  `MAXCOST[1]=10*10.`, `NTLEGMODE=12`, `MAXNTLEGS=10*3`

both excluding `((li.capclass-(10.0*int(li.capclass*0.1))) = 1,6,8,9)`, which
is `capclass mod 10` in the LIST {1,6,8,9}, not a range.

`PHASE=SKIMIJ` writes eleven working matrices, listed in the finding F7 table.

**What the macros do.** `TS Skim Class` (651-717) re-applies
`Model Transit Pathfinder` for the class, then runs
`Network.PublicTransportSkims` with `Method = "PF"` over every node with
`ID <= Args.MaxTransitZone`. `TS Mode Groups` (732-779) reads the mode table
and builds the per-mode core list and the mask test. `TS Cube Cores` (790-897)
turns the engine's cores into Cube's eleven.

**Agree on the DATAPREP half.** `COST=li.distance*15` is `WalkTime` at 4 mph
(the `.DCB` description states the transcription). `MAXCOST` 40 and 10 are
`TransitMaxAccessWalk` and `TransitMaxTransferWalk`, set in `TimeGlobals` with
`MaxEgressWalk` equal to the access cap because Cube's one block codes
`DIRECTION=3`. `MAXNTLEGS=5` is `MaxWalkAccessPaths` (S-10 covers what does
not carry). `EXCLUDELINK` is `WalkOK = 1` (S-05). `NTLEGMODE` 12 and 13 are
I-03. `fromnode=31-2999` is the `CentroidFilter`, which is why the external
stations come out empty in both models.

**Agree on the must-use-mode half, and this is the part that matters most.**
`MODEUSED_LOC/LRT/COM/ALL` on `mtp_2035`'s 50-row mode table read:

| Cube mode | LOC | LRT | COM | ALL | rows |
|---|---|---|---|---|---|
| 1 Guideway | (blank) | **2** | 1 | 1 | 2 |
| 2 Commuter | (blank) | (blank) | **2** | 1 | 12 |
| 3 Local | 1 | 1 | 1 | 1 | 32 |
| 12-15 non-transit | 1 | 1 | 1 | 1 | 4 |

which is exactly `delmode=1-2` / `mustusemode=1, delmode=2` /
`mustusemode=2` / neither, with the inclusive range `1-2` read as membership.
`MainModeField` is set nowhere in `src\` or `dataprep\`. `TS Mode Groups`
derives the mask target from the priority value rather than from a list
(769-772), and `TS Cube Cores` applies the mask against the Cube-mode
AGGREGATE (`railt`, `commt`), not against a single TransCAD mode, which is
right because a TransCAD mode here is a (Cube mode, fare system, TIMEFAC)
triple.

Verified on the delivered `mtp_2035` OMX files, a 400x400 block: 129,840
served cells in `am4 mustrail` and 127,940 in `am4 mustcomm`, and in both
**zero** served cells carry a zero required-mode in-vehicle time. The mask
does what the design document says it does.

**Agree on the per-mode core requests.** `v_if = tbl.("IMP_FLD" + String(p))`
and `cores = cores + {nm + "." + fld}` (738, 762), so the qualified variable
names each mode's own `TT_<n>` field and never `TransitTime`. That is the S-09
requirement, met.

**Agree on the boarding reconstruction.** `TS By Mode` (950-974) implements
S-13's table exactly: `In-Vehicle Time = 0` to 0, group time `= 0` to 0, group
time equal to the whole of in-vehicle time (within `1e-6`) to `brds`, and
everything else left null. The group test is written `m.(timecore) > 0`, which
is the form the entry's warning insists on. `brds` itself is
`Number of Transfers + 1` gated on `In-Vehicle Time > 0`, and it is computed
AFTER the mask, which is the ordering the macro's own comment calls
load-bearing. On the delivered matrices `brds` runs 0 on unserved pairs and 1
to 4 on served ones, and 4 is `MAXFERS=3` plus one.

**Agree on the skim variable set.** All nine engine names are in the
documented valid list for `Network.PublicTransportSkims`
(`classes.tier1.md:8343`). `Total Time`, `Transfer Penalty Time`,
`Dwelling Time` and `In-Vehicle Distance` are correctly absent: Cube asks for
none of them.

**Differ on `mw[11]`.** See F1.

### 1208-1212, 1214-1232 -- the archival copies and `CONVERTMAT` -> `TS Export OMX`

Cube copies four `.mat` files to iteration-suffixed names (1208-1212) and one
`.prn` per period (1202). `ROUTEI` appears zero times in the deck and nothing
reads any of the five names, so they are pure archive.

The fifteen `CONVERTMAT` calls cover three classes for five periods; the
general class stays a `.mat`. `TS Export OMX` (1028-1072) loops
`for c = 1 to 3` over five periods and asserts a count of 15, and the core
names already carry Cube's own spellings, so the DaySim roster addresses
resolve without an edit. `Type: "Double"` and the full ascending zone set are
S-18's two requirements.

**Agree.** `COMPRESSION=7` has no counterpart, which cannot change a number.

---

## Findings

### F1 [ERROR] `compti` is Cube's generalized cost in MINUTES and the conversion writes it in DOLLARS

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` line 1171, with the definition
from `input/PTfactor.txt` line 26 and Bentley's `VALUEOFTIME`):

```
        phase=skimij
          ...
          mw[11]=compcost(0)
        endphase
```

```
valueoftime=3*6.13
```

> VALUEOFTIME - Transit-mode-specific value of time, in monetary units per
> hour. **Converts monetary fares into generalized cost.** Only code if using
> fares.
>
> -- `bentley/cube_voyager/public_transport/236_control_statements.md:1352`

> You code fares in monetary units. The program converts fares to generalized
> costs using the FACTORS keyword VALUEOFTIME.
>
> -- `238_theory.md:1458`

So Cube's composite cost is a TIME: weighted minutes, with the fare divided by
`VALUEOFTIME` and multiplied by 60 to reach minutes.

**GISDK** (`TransitSkimming.rsc` lines 696 and 850-854):

```gisdk
    obj.SkimVariables = {"Generalized Cost",
                         "In-Vehicle Time",
                         ...
```

```gisdk
    m.RenameCores({CurrentNames: {..., "Generalized Cost"},
                   NewNames: {..., "compti" + tag}})
```

**What differs**: TransCAD's `"Generalized Cost"` is in MONETARY units.
Measured by least squares on the delivered `mtp_2035`
`skim.tran.am4.onlyloc.omx`, a 200x200 block, 39,402 served cells:

```
compti = 0.102167*ivtt + 0.204333*iwait + 0.204333*xwait
       + 0.204333*walk + 1.000000*fare + 0.715170*brds
R^2 = 1.000000
```

`0.102167` is exactly `Args.TransitVOT / 60 = 6.13 / 60`. The fare
coefficient is exactly 1. `0.715170 / 0.102167 = 7.00` minutes per boarding,
which is `PTfactor.txt`'s `brdpen=4.0,4.0,7.0` for mode 3, the only transit
mode `onlyloc` admits. The same fit on `am4 mustrail` and `am4 mustcomm`
returns ivtt 0.1028 and 0.1006 with fare 0.987 and 1.028, the residual coming
from `BRDPEN` varying by mode within those classes.

So the converted core is `Cube's compti x VOT/60`, a factor of **0.10217**, or
9.79 times too small, and in dollars rather than minutes. On the block
measured, mean `compti` is 16.44 where Cube's would be 160.9.

**What it costs**: `compti` is not one of the seven cores DaySim addresses, so
the seam is unaffected. Its one live consumer is Cube step 30, line 2415,
which `AirportModel.rsc` transcribes literally:

```
                mw[2] = exp(-0.07*(mi.2.compti@pertr@ + wtCost*TWFare))
```

```gisdk
    m.eut := if (tran.(c_ivtt) > 0 and v_cap_orig > 0)
             then Exp(scale * (tran.(c_comp) + wt_cost * tran.(c_fare)))
             else 0
```

with `Args.AirportGCScale = -0.07` and `Args.AirportWtCost = 0.09765`. The
exponent is per MINUTE. On the measured block `exp(-0.07 x 16.44) = 0.317`
against Cube's `exp(-0.07 x 160.9) = 1.3e-5`. In step 31 this `eut` is
multiplied by the auto branch's `eua` and normalised across candidate
park-and-ride lots, so the level partly cancels, but the SPREAD does not: the
transit contribution to the differences between lots is compressed by 9.79,
which pushes the lot choice toward uniform, and `mw[15] = ln(denom)/(-0.07)`,
the logsum composite time written back as a skim core, is wrong by the same
mechanism. Unquantified in trips, because the airport model has run only on
2035.

**Registered?**: **No.** `compti`, `COMPCOST` and the generalized cost's units
appear nowhere in `DEFECT_REGISTER.md` or `UPGRADES.md`. S-11 covers the
route-set averaging that also separates the two quantities, but not the units,
and it does not name this core.

**Suggested fix**: convert in `TS Cube Cores`, before the rename, so the core
leaves this file in Cube's units and every consumer stays a literal
transcription:

```gisdk
    m.("Generalized Cost") := m.("Generalized Cost") * 60 / Args.TransitVOT
```

That requires passing `Args` into `TS Cube Cores`, which currently takes it
and does not use it. The identity above says the result is exact to floating
point. Two things it does NOT close, and both should be said in the register
entry that comes out of this: Cube's `COMPCOST` is a COMPOSITE (choice-model)
cost over the attractive route set, strictly below the average cost by
`ValOfChoice`, while the pathfinder returns one strategy's expected cost; and
Cube's bundle is enumerated inside the S-11 spread band. Fixing the units
makes the two comparable rather than equal.

### F2 [WARNING] The 3 mph reverse-direction fallback fires where Cube falls through to the 15 mph floor

**Cube** (`RUN_sacsim23_2035_AO181_pricing.s` lines 943-945, 975-976,
1020-1026, 1045-1049):

```
		fftime_r=li.1.distance*20 
		if (li.1.speed>0) fftime_r=li.1.distance*60/li.1.speed
		linko=templink.dbf, format=DBF, include=a,b,distance,fftime_r,capclass
```

```
		linki[9]=templink.dbf,
			rename=A-temp, B-A, temp-B
```

```
		if (fftime=0) 
			am4time=li.9.fftime_r*1.2     ;1.2 in sacsim15
			...
		endif
		...
		if (am4time = 0 || li.1.time_1 >= 999) am4time = distance*4
```

`templink.dbf` holds one record per DIRECTIONAL BASE LINK. `linki[9]` has no
`rev=`, unlike `linki[8]` and `linki[10]`, so a merged record gets a
`li.9.fftime_r` only where the OPPOSITE direction exists in `?_base.net`.
Where it does not, `li.9.fftime_r` is 0, the branch sets the time to 0, and
the floor at 1045-1049 then gives `distance*4`, i.e. 15 mph.

**GISDK** (`TransitSkimming.rsc` lines 417-418, 480-492):

```gisdk
    g_ab_s = nz(lyr.("AB SPEED"))
    g_ba_s = nz(lyr.("BA SPEED"))
```

```gisdk
            if ff = 0 then do
                rev = ff_other
                if s_other <= 0 then rev = d_i * 60 / rev_speed
                t = rev * rev_fac
                n_reverse = n_reverse + 1
            end

            // 15 mph where no time could be derived, or where the assignment
            // disabled the link. Initialization writes 9999 on those.
            if t = 0 or cong >= dead_time then do
                t = d_i * 60 / floor_speed
```

**What differs**: `nz()` on lines 417-418 erases the distinction between "the
opposite direction has a base record whose coded speed is zero"
(`AB SPEED = 0`) and "the opposite direction has no base record at all"
(`AB SPEED = null`). Cube gives the first `distance*20` and the second 0. The
GISDK gives both `d_i * 60 / 3`, so `t` is never 0 and the floor cannot fire.
The link ends up at 2.5 mph in am4 and pm3, 2.73 in md6, 2.86 in ev2 and 3.0
in ni9, where Cube would put it at 15 mph.

The data DOES carry the distinction. On `mtp_2035`'s `TransitGeo.bin`, 825
base links have `BA SPEED = 0` and 718 have `BA SPEED = null`, and every
STATION, PNR and TRANSIT-only link has both fields null.

**What it costs**: **430 links, and none of them is currently read.** Broken
down by `LinkSource` on `mtp_2035`:

| source | links | AB/BA speed | TransitSpeed | Cube | here |
|---|---|---|---|---|---|
| STATION | 361 | null / null | 0 | 15 mph | 2.5-3.0 mph |
| PNR | 69 | null / null | 0 | 15 mph | 2.5-3.0 mph |
| TRANSIT, TRANSIT+STATION | 90 | null / null | > 0 | override | override, agrees |
| BASE, one-way, capclass 99 | 718 | 0 / null | 0 | 15 mph fwd | 15 mph fwd, agrees |
| BASE, two-way, speed 0 | 825 | 0 / 0 | 0 | 3 mph x factor | same, agrees |

The 718 one-way capclass-99 links agree only because they carry
`AB_h07_TIME = 9999`, so `cong >= dead_time` fires the floor anyway; the
agreement is accidental, not designed. All 236 rows of
`2035_transit_links.csv` code a `SPEED`, so the stage 7 override rescues every
transit-only link.

The 430 STATION and PNR links are walk connectors. Cross-checked against
`RouteLinks.bin`: of the 5,547 links any route traverses, 5,444 are `BASE`,
102 are `BASE+TRANSIT` and 1 is `BASE+TRANSIT+STATION`. **Zero routes traverse
a STATION or PNR link**, and `AddLinkField` gives a non-transit link its
`WalkTime` rather than `AB_TransitTime`, so the wrong value is never read on
this network. It becomes live the moment a scenario routes a line over a
station or park-and-ride link.

**Registered?**: **No.** S-04 asserts that the step 11 chain is reproduced in
full and names the reverse-direction factors among the things that carry.

**Suggested fix**: read the two speed fields WITHOUT `nz()` and test for null
rather than for `<= 0`:

```gisdk
    g_ab_s = lyr.("AB SPEED")          // no nz()
    g_ba_s = lyr.("BA SPEED")
    ...
            if ff = 0 then do
                if s_other = null then rev = 0                  // no base record
                else if s_other <= 0 then rev = d_i * 60 / rev_speed
                else rev = ff_other
                t = rev * rev_fac
            end
```

`ff_ab` / `ff_ba` at 437-438 must then guard against null in their `> 0` test,
which they already do structurally since both start at 0. With `rev = 0` the
floor at 489 fires, which is Cube's answer. `LinkSource` would work as a
second route to the same test but is a string comparison over 22,667 records
per period.

### F3 [NOTE] Thirty-two of the forty-six per-mode in-vehicle cores are skimmed and never used

`TS Mode Groups` (756-773) adds a qualified core for EVERY `TYPE = "T"` row of
the mode table, but only rows with `CUBE_MODE` 1 or 2 are ever summed:

```gisdk
        cores = cores + {nm + "." + fld}
        core = fld + " (" + nm + ")"
        if v_cm[i] = 1 then rail = rail + {core}
        if v_cm[i] = 2 then comm = comm + {core}
```

On `mtp_2035` the mode table has 46 transit rows: 2 at Cube mode 1, 12 at mode
2 and **32 at mode 3**. The 32 mode-3 cores are requested, skimmed, never
summed into anything, and dropped by the `Left(nm, 3) = "TT_"` sweep at 863-865.

This sits directly against the file's own stated reason for trimming
`SkimVariables` at lines 692-695: "asking for them would cost a 43 MB core
apiece on twenty matrices per iteration for nothing". At 2,315 zones a double
core is 42.9 MB, so the 32 unused cores are about 1.4 GB per skim before
compression, on twenty skims per feedback iteration.

No number changes. Restricting the `cores` accumulation to
`if v_cm[i] = 1 or v_cm[i] = 2` would remove it, and `TS Sum Cores` already
tolerates a member that comes back absent.

### F4 [NOTE] Step 12's `REPORTO` and `NETO` are unaccounted for in the register

Cube step 12 writes two outputs beyond the four matrices:

```
        FILEO REPORTO = trans@trper@.prn
        FILEO NETO = trans@trper@.net 
```

and line 1202 archives the first per iteration. Neither is read anywhere in
the deck. Neither is produced here, which is right.

The gap is in the register. S-30's table covers `trans.load.<trper>.net` and
`trans.load.<trper>.prn`, which are step 63's outputs in `TransitAssignment`,
and `Args.TransitLoaded<TrPer>` / `Args.TransitReport<TrPer>` map to those.
`analysis\BLOCK_MAP.md` lists `trans@trper@.net` and `trans@trper@.prn` as
outputs of the 1094-1174 block, so a reader working from the block map finds
two named outputs with no counterpart and no entry. The natural home is I-05,
which already covers the route sets of the same block.

### F5 [NOTE] D-02 cites the wrong line range

D-02 reads "**Where**: master script, lines 1117-1120 (transit skims)". The
four `FILEO routeo[1..4]` statements are at lines **1114-1117**. The same four
statements also appear at 4726-4729 in the transit assignment block, which the
entry does not mention while S-30's table attributes them to
`TransitAssignment.rsc`. The substance of the entry is correct and the
disposition is right.

### F6 [NOTE] Six `PTfactor.txt` constants have no home in code or register

The step 12 block reads four factor files. Their contents are mapped through
`Model Transit Pathfinder`, the mode table and the mode-transfer table, and
S-08 explains the two that are deliberately not bound. Six are not accounted
for anywhere:

```
SPREADFUNC = 1
ALPHA = 1.0
LAMBDAW = 0.3
LAMBDAA = 0.3
choicecut=0.02
xferfactor=2.0, from=1-18, to=1-18
```

The first five are route enumeration and evaluation controls, that is, the
machinery that produces the probability weights S-11 is about. S-11 names
`SPREADFACT`, `SPREADCONST` and `BESTPATHONLY` and stops there. Naming these
five in the same entry would let a constants sweep close them out instead of
re-finding them.

`XFERFACTOR` is different and is inert. Bentley:
"Transit-mode-to-transit-mode weighting factor for transfer penalties
specified by XFERPEN" (`236_control_statements.md:1408`). SACSIM does not code
`XFERPEN`, which `Utilities.rsc:419` already records
("XFERPEN is not coded: 0"), so a weight of 2.0 on an uncoded penalty is zero
either way. Worth one line in the register so the next constants pass does not
have to re-derive it.

### F7 [NOTE] The output core ORDER differs from Cube's, which is inert because everything addresses by name

Cube's `mo=1-11` fixes both the order and the names:

```
        fileo mato[1]=skim.tran.@trper@.onlyloc.mat,  mo=1-11, name=ivtt@trper@lo,railt@trper@lo,commt@trper@lo,walk@trper@lo,iwait@trper@lo,xwait@trper@lo,fare@trper@lo,brds@trper@lo,rabrds@trper@lo,cobrds@trper@lo,compti@trper@lo
```

The converted matrix ends up in creation order, which after the drops at
860-870 is `compti, ivtt, iwait, xwait, fare, railt, commt, walk, brds,
rabrds, cobrds`. Confirmed on the delivered OMX, where `h5py` lists the
datasets alphabetically and the eleven names are all present and correct.

This is inert on every consumer found: DaySim's roster addresses
`data/ivttam4lo` and its siblings by name; `AirportModel.rsc` goes through
`AM Transit Core`, which resolves by name; and the deck's own step 30 reads
`mi.2.compti@pertr@` by name. It matters only if a future consumer indexes
`mi.n.k`, which Cube step 31 does elsewhere and which is how D-16 happened.

### F8 [NOTE] Constants cross-check (R6.1) for lines 934-1237: everything resolves except the transfer-leg count cap

Every hardcoded number in the range, and where it lands:

| Cube | value | lands in |
|---|---|---|
| `distance*20` (step 10) | 3 mph | `Args.TransitReverseSpeed` |
| `0.35` / `0.65` | | `Args.TransitCongestedWeight`, `1 - w` |
| `0.85` / `0.15` | | `Args.TransitBusLaneWeight`, `1 - w` |
| `1.2, 1.1, 1.2, 1.05` (and implicit `1.0`) | | `Args.transitReverseFactor` |
| `0.10` park-and-ride cap | | `dataprep\build_transit_nodes.py` `PNR_MAX_MILES` |
| `5280` | | same file, `FEET_PER_MILE` |
| `distance*4` | 15 mph | `Args.TransitFloorSpeed` |
| `999` | | `Args.TransitDeadTime` |
| `p=1,6`; `hdp=1,2,4,3,5` | | period index 1..5; I-04 for the sixth pass |
| `fromnode=31-2999` | | `Args.ExternalZoneMax + 1`, `Args.MaxTransitZone` |
| `tonode=3000-20000` | | structural in TransCAD (stop nodes); no expression needed |
| `COST=li.distance*15` | 4 mph | `WalkTime`, `dataprep\tnw2_prepare.rsc` |
| `MAXCOST[1]=10*40.` | | `Args.TransitMaxAccessWalk`, also `MaxEgressWalk` |
| `MAXNTLEGS=10*5` | | `Args.TransitMaxWalkAccessPaths`; S-10 for the rest |
| `MAXCOST[1]=10*10.` | | `Args.TransitMaxTransferWalk` |
| **`MAXNTLEGS=10*3`** | | **nowhere; see below** |
| `NTLEGMODE=13` / `12` | | mode table `TN_LINKMODE`; I-03 |
| `capclass mod 10 = 1,6,8,9` | | `WalkOK`; S-05 |
| `timea(0,1)` / `(0,2)` | | `CUBE_MODE` 1 and 2 groups |
| `timea(0,12,-17)` | modes 12-17 | access + egress + transfer walk |
| `MAXFERS=3` | | `Args.TransitMaxTransfers` |
| `COMPRESSION=7` | | `Compression: true` on the `.mtx`; OMX default |

`timea(0,12,-17)` was checked against Bentley rather than assumed:
"the standard way of specifying ranges, Arg2 =1-5 would result in Arg2 =-4",
and the worked example `TIMEA(0,1,7,-9,11,31,-33)` is documented as modes
1,7,8,9,11,31,32,33 (`234_processes.md:286-296`). So `12,-17` is 12 through
17, `PTsystem.txt` declares only 12 through 15, and only 12 and 13 carry legs,
so the three-component walk sum is complete.

The one number with no home is the transfer block's `MAXNTLEGS=10*3`. It is
mentioned in `Args.TransitMaxWalkAccessPaths`'s Description ("The transfer
block's `MAXNTLEGS=10*3` has no TransCAD analogue at all") and in
`Args.TransitMaxTransferWalk`'s, but not in the register. S-10 registers
exactly this mechanism for the ACCESS block's `MAXNTLEGS=10*5` and does not
extend to the transfer block. One sentence added to S-10 closes it.

---

## What was checked and found clean

- **`grep -n "= null then"`**, all 33 hits inspected. Every one is a scalar
  (a file path, a period name, a record count) or an ARRAY accumulator built
  with `out = out + {...}`. No Vector and no matrix currency is compared to
  null. `TS Sum Cores` (906-921), the one accumulator over matrix currencies,
  initialises with `m.(outname) := 0` and adds unconditionally, which is the
  correct form.
- **`AddFields` called once per table.** `TS Link Times` does one
  `DropFields` then one `AddFields` (412-413) covering all fourteen specs.
- **Inclusive ranges in range.** `INCLUSIVE_RANGES.md` lists four for lines
  934-1237: `p = 1-5` (line 1093), `capclass = 1,6,8,9` (1144 and 1156), and
  the `fromnode` / `tonode` node ranges (1136, 1148). All four convert
  correctly. The sweep missed `delmode=1-2` in `PTfactor.onlyloc.txt`, which
  is in an input file rather than the master script; the mode table reads it
  as membership {1,2} and it is right.
- **Both directions handled.** Every attribute test in `TS Link Times` runs
  inside `for d = 1 to 2` with `ff`, `cong`, `bus` and `s_other` swapped
  (451-465), and both `AB_` and `BA_` variants of `TransitTime` and every
  `TT_<n>` are written.
- **Period and class loops.** Five transit periods in Cube's `HDWAYPERIOD`
  order, four path classes in Cube's `FACTORI[1..4]` order, fifteen OMX
  exports asserted by count.
- **RECO bare names.** Not applicable: all three blocks are `NETWORK` and
  `PUBLIC TRANSPORT`, neither of which has a `RECI` / `RECO` pair.
- **`dim` versus Cube `ARRAY`.** The two lookups built with `dim`
  (`k_ab_t` and friends at 376, `ab_t` / `ba_t` at 422) are both guarded:
  `if k >= 1 and k <= max_id` at 444 keeps index 0 out, and every read goes
  through `nz()`.
