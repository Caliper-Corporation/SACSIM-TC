# Block map -- R1.1

Every `RUN PGM=` block in `RUN_sacsim23_2035_AO181_pricing.s`, with line
range, inputs, outputs, and the `.rsc` file it converts into.

**There are 64 blocks, not 43.** The earlier count came from a
case-sensitive grep that missed the lowercase `run pgm=` form. Nine
blocks carry no `MSG=` at all and are easy to miss by eye; they are
listed here with a blank description.

Line ranges are `RUN PGM=` to its matching `ENDRUN`, inclusive.
Inputs and outputs are the distinct `FILEI`/`FILEO` targets named in the
block; `?` is the Cube catalog's scenario-year prefix and becomes an
`Args` token. `@name@` is Cube loop-variable substitution.


## Resolved: the three open questions

### 1. The 9-to-5 period mapping is a REPRESENTATIVE HOUR, not an average

Step 11 (lines 957-1065) builds the transit background network by reading
exactly five loaded highway networks:

    neti[1]=vo.h07.net   ; 7-8 am  Auto skim
    neti[2]=vo.md5.net
    neti[3]=vo.h15.net   ; 3-4 pm Auto skim
    neti[4]=vo.ev2.net
    neti[5]=vo.n11.net

So each transit period inherits congested speeds from ONE representative
highway period, not from an average across the hours it spans:

| Transit period | Hours | Highway network used | That network's span |
|---|---|---|---|
| `am4` | 05:00-09:00 | `vo.h07.net` | 07:00-07:59 |
| `md6` | 09:00-15:00 | `vo.md5.net` | 10:00-14:59 |
| `pm3` | 15:00-18:00 | `vo.h15.net` | 15:00-15:59 |
| `ev2` | 18:00-20:00 | `vo.ev2.net` | 18:00-19:59 |
| `ni9` | 20:00-05:00 | `vo.n11.net` | 20:00-06:59 |

Reproduce the pick, do not "improve" it into a weighted average.

### 2. Transit period boundaries -- doc section 3.6.1 is WRONG

The doc contradicts itself: section 3.5.1 says transit period 1 ends at
9:00am, section 3.6.1 says 10:00AM. **3.5.1 is correct.** The binning
code at lines 4363-4380 is unambiguous:

    IF     (useTM >= 5  && useTM < 9)   ro.all=1   ; am4
    ELSEIF (useTM >= 9  && useTM < 15)  ro.all=2   ; md6
    ELSEIF (useTM >= 15 && useTM < 18)  ro.all=3   ; pm3
    ELSEIF (useTM >= 18 && useTM < 20)  ro.all=4   ; ev2
    ELSEIF (useTM >= 20)                ro.all=5   ; ni9
    ELSEIF (useTM >= 0  && useTM < 5)   ro.all=5   ; ni9

The period names encode their own durations and confirm it: am4 is 4
hours, md6 is 6, pm3 is 3, ev2 is 2, ni9 is 9, summing to 24.

Two things in that same block are easy to miss and both change results:

**Binning uses arrival time on the outbound half tour and departure time
on the return.**

    IF (ri.half=1) useTM = arrhr ELSE useTM = dephr

**Two overrides force drive-access work trips into the peaks**,
regardless of what the clock says:

    IF (ri.half=1 && useTM < 15 && ri.pathtype=5 && ri.dpurp=1)  ro.all=1
    IF (ri.half=2 && useTM >= 15 && useTM <= 24 && ri.pathtype=5 && ri.opurp=1)  ro.all=3

Carry both. Neither is documented.

### 3. `CAPFAC` -- the prototype was right, the doc's hour counts are not the factor

Lines 3604-3607:

    capfac = 1.0
    if (per='md5') capfac = 5.00
    if (per='ev2') capfac = 2.00
    if (per='n11') capfac = 5.30

So `n11` spans 11 clock hours but is capacity-factored as **5.30**. That
is deliberate: night demand does not use all 11 hours of capacity. The
prior prototype's `{1,1,1,5,1,1,1,2,5.3}` matches the source exactly. Do
not "correct" 5.3 to 11.

## Loop structure

    loop p=1,9                    lines 156-400    one-time per-period prep
    loop iteration=1,3            lines 626-4224   THE FEEDBACK LOOP
      loop p=1,9                  lines 656-896      highway skim, per period
        loop votcl=1,3            lines 669-891        per VOT class
      loop p=1,6                  lines 1068-1206    transit skim, 5 real + 1 dummy
      loop spiter=1,4             lines 1805-1809    DaySim shadow prices
      (toll optimization loop)    inside 3881-4096   toll adjustment
    (post-loop transit chain)     lines 4232-5127

`loop p=1,6` for transit runs five real periods plus `p=6`, a "dummy
thread to carry wait4files" that exists only for Cube Cluster
synchronization. It has no modelling content and converts to nothing.

Transit loop order is deliberately out of sequence: `p` 1 to 5 maps to
`am4, md6, ev2, pm3, ni9` while the headway period `hdp` maps to
`1, 2, 4, 3, 5`. The reordering balances the three cluster processes
(`pid` cycles 1,2,3,1,2,3). Convert by `trper`, not by `p`.

## Grouping rationale

Twelve `.rsc` files carrying the 64 blocks, plus `FeedbackControl.rsc` for
the loop decision and `Utilities.rsc` for the shared helpers: fifteen files
in `src\`, and ALL FIFTEEN ARE WRITTEN as of 2026-08-23. This differs from
the conversion skill's standard grouping because SACSIM is an ABM wrapper: there is no internal trip
generation, distribution, or mode choice to convert, and instead there is
a large DaySim interface, an airport submodel, and a two-stage transit
chain.

`TransitDemand.rsc` is split out from `TransitAssignment.rsc` because the
demand side (binning DaySim trips into the 5 periods, the airport transit
matrices, and combining them) is ordinary matrix work, while the
assignment is a `PGM=PUBLIC TRANSPORT` run with its own system, factor
and fare files. Keeping them apart means the risky part is isolated.

## Initialization.rsc

8 blocks, lines 100-620.


### 100-150  `PGM=HWYNET`  step 0 Calculate toll segment length

- **in**: `?_base.net`
- **out**: `1`, `tollseg_length.csv`

### 170-345  `PGM=NETWORK`  step 1 Initialize network

- **in**: `1`, `2`, `3`, `?_base.net`, `tolls.csv`, `tollseg_length.csv`, `transit_lanes.csv`
- **out**: `vo.@per@.net`

### 348-396  `PGM=MATRIX`  step 2 Initialize successive-average vehicle trips matrices

- **out**: `veh.avg.@per@.mat`

### 404-450  `PGM=MATRIX`  step 3 Prepare park-and-ride data from raw file

- **in**: `.\?_raw_parcel.txt`, `?_pnr.dbf`

### 462-494  `PGM=HIGHWAY`  step 4 Highway distance skim

- **in**: `vo.md5.net`
- **out**: `skim.auto.distance.mat`

### 500-503  `PGM=NETWORK`  step 5 get zones from network

- **in**: `?_base.net`

### 507-540  `PGM=MATRIX`  step 6 Compile zonal housing and employment

- **in**: `.\?_raw_household.txt`

### 544-620  `PGM=MATRIX`  step 7 Compile zonal employment

- **in**: `.\?_raw_parcel.txt`, `tazhhsums.txt`

## HighwaySkimming.rsc

2 blocks, lines 692-883.


### 692-796  `PGM=HIGHWAY`  step 8 Highway skims

- **in**: `1`, `RAD_UserFee.csv`, `vo.@per@.net`
- **out**: `skim.auto.@per@.@votcl@.mat`

### 808-883  `PGM=MATRIX`  step 9 report iteration progress statistics

- **in**: `skim.auto.@per@.@votcl@.mat`, `skim.auto.@per@.@votcl@.old.mat`, `veh.@per@.mat`

## TransitSkimming.rsc

3 blocks, lines 934-1174.


### 934-950  `PGM=NETWORK`  step 10 Transit background network prep

- **in**: `?_base.net`
- **out**: `templink.dbf`

### 957-1065  `PGM=NETWORK`  step 11 Transit background network prep

- **in**: `?_base.net`, `?_pnr.dbf`, `?_station_links.csv`, `?_transit_links.csv`, `templink.dbf`, `vo.ev2.net`, `vo.h07.net`, `vo.h15.net`, `vo.md5.net`, `vo.n11.net`
- **out**: `transitbackground.net`

### 1094-1174  `PGM=PUBLIC TRANSPORT`  step 12 transit skims

- **in**: `..\input\PTfactor.mustcom.txt`, `..\input\PTfactor.mustlrt.txt`, `..\input\PTfactor.onlyloc.txt`, `..\input\PTfactor.txt`, `..\input\PTfare.txt`, `..\input\PTsystem.txt`, `?_tranline.lin`, `transitbackground.net`
- **out**: `skim.tran.@trper@.mat`, `skim.tran.@trper@.mustcomm.mat`, `skim.tran.@trper@.mustrail.mat`, `skim.tran.@trper@.onlyloc.mat`, `tran@trper@.rte`, `trans@trper@.net`, `trans@trper@.prn`

## BikeAndDailyVolume.rsc

5 blocks, lines 1239-1468.


### 1239-1249  `PGM=NETWORK`  step 13 Compute daily volume

- **in**: `?_base.net`, `vo.h07.net`, `vo.h08.net`, `vo.h09.net`, `vo.md5.net`
- **out**: `temp.net`

### 1252-1404  `PGM=NETWORK`  step 14Build Bike Skim Matrix

- **in**: `temp.net`, `vo.ev2.net`, `vo.h15.net`, `vo.h16.net`, `vo.h17.net`, `vo.n11.net`
- **out**: `bike07l.dbf`, `bike07n.dbf`

### 1409-1414  `PGM=NETWORK`  (no MSG)

- **in**: `bike07l.dbf`
- **out**: `bike07.net`

### 1417-1452  `PGM=HIGHWAY`  step 15 build bike skims

- **in**: `bike07.net`
- **out**: `skim.bike.mat`

### 1465-1468  `PGM=NETWORK`  (no MSG)

- **in**: `?_base.net`

## ExternalModel.rsc

6 blocks, lines 1471-1774.


### 1471-1494  `PGM=GENERATION`  step 17external.s: External trip distribution

- **in**: `.\?_ixxi.dbf`, `tazsumdata_15.txt`

### 1498-1538  `PGM=DISTRIBUTION`  step 18 trip distribution of external trips

- **in**: `.\?_ixxi.dbf`, `skim.auto.h08.1.mat`, `workpa.txt`
- **out**: `workers.gravitydist.mat`

### 1542-1574  `PGM=MATRIX`  step 19 calculate ix & xi fractions

- **in**: `workers.gravitydist.mat`, `workpa.txt`

### 1578-1705  `PGM=MATRIX`  step 20 Generate and distribute external trips

- **in**: `.\?_ixxi.dbf`, `skim.auto.md5.1.mat`, `tazsumdata_15.txt`
- **out**: `trips.external1.mat`

### 1709-1732  `PGM=MATRIX`  step 21 external trips matrix

- **in**: `trips.external1.mat`, `workers.gravitydist.mat`
- **out**: `trips.external.mat`

### 1736-1774  `PGM=MATRIX`  step 22 ixxi

- **in**: `tazsumdata_15.txt`, `trips.external1.mat`, `workers.gravitydist.mat`
- **out**: `ixximat.txt`

## DaySimOutputs.rsc

6 blocks, lines 1846-2332.


### 1846-1887  `PGM=MATRIX`  step 24 Get workers and students by taz modeled from DaySim

- **in**: `_person.tsv`

### 1896-1900  `PGM=NETWORK`  (no MSG)

- **in**: `?_base.net`

### 1904-1972  `PGM=MATRIX`  step 26 Get trips from DaySim into matrices

- **in**: `_trip.tsv`
- **out**: `1`, `alltrips.dbf`

### 1976-2138  `PGM=MATRIX`  step 27 autotrips by time period

- **in**: `alltrips.dbf`
- **out**: `1`, `2`, `3`, `4`, `5`, `6`, `7`, `8`, `9`, `autotrips.ev2.dbf`, `autotrips.h07.dbf`, `autotrips.h08.dbf`, `autotrips.h09.dbf`, `autotrips.h15.dbf` (+4 more)

### 2154-2188  `PGM=MATRIX`  step 28 autotrips matrix

- **in**: `autotrips.@per@.dbf`
- **out**: `autotrips.@per@.mat`

### 2196-2332  `PGM=MATRIX`  step 29 Get P&R trips from DaySim

- **in**: `_trip.tsv`
- **out**: `1`, `pnrtrips.dbf`

## AirportModel.rsc

10 blocks, lines 2360-3244.


### 2360-2426  `PGM=MATRIX`  step 30 Park-and-ride skim for airport

- **in**: `?_pnr.dbf`, `skim.auto.@perau@.1.mat`, `skim.tran.@pertr@.mat`
- **out**: `exputil.Tskim.mat`

### 2430-2518  `PGM=MATRIX`  step 31 DTW with constrained choices of parking location

- **in**: `?_pnr.dbf`, `exputil.Tskim.mat`, `skim.auto.@perau@.1.mat`, `skim.tran.@pertr@.mat`
- **out**: `skim.pnr.airport.mat`

### 2534-2537  `PGM=NETWORK`  (no MSG)

- **in**: `?_base.net`

### 2541-2628  `PGM=MATRIX`  step 33 Airport trips model

- **in**: `.\?_ixxi.dbf`, `.\?_raw_household.txt`

### 2632-2714  `PGM=GENERATION`  step 34 airport model trip generation

- **in**: `..\input\airportsurvey.dbf`, `.\?_ixxi.dbf`, `airporthbtg.txt`, `tazsumdata_15.txt`

### 2718-2770  `PGM=MATRIX`  step 35 airport model build compatibility matrix

- **in**: `..\input\airportsurvey.dbf`, `airporthbtg.txt`, `tripends.airport.dbf`
- **out**: `airportalloccompatibility.mat`

### 2774-3087  `PGM=FRATAR`  step 36 airport model fratar

- **in**: `..\input\airportsurvey.dbf`, `airportalloccompatibility.mat`, `airportallocweight.mat`, `skim.auto.@perau@.1.mat`, `skim.pnr.airport.mat`, `skim.tran.@pertr@.mat`, `tripends.airport.dbf`
- **out**: `airportallocweight.mat`

### 3091-3130  `PGM=MATRIX`  step 38 convert airport trips to matrix

- **in**: `airportmc.txt`
- **out**: `trips.airport.mat`

### 3144-3230  `PGM=MATRIX`  step 39 airport P&R

- **in**: `?_pnr.dbf`, `exputil.tskim.mat`, `trips.airport.mat`
- **out**: `pnrautopersik.airport.mat`

### 3234-3244  `PGM=MATRIX`  step 40 airport transittraips matrix

- **in**: `pnrtranperskj.airport.txt`, `trips.airport.mat`
- **out**: `transittrips.airport.mat`

## AuxiliaryDemand.rsc

6 blocks, lines 3253-3448.


### 3253-3257  `PGM=NETWORK`  step 41

- **in**: `?_base.net`

### 3261-3298  `PGM=GENERATION`  step 42Commercial vehicle trips model

- **in**: `.\?_ixxi.dbf`, `tazsumdata_15.txt`

### 3302-3339  `PGM=DISTRIBUTION`  step 43 airport commercial vehicle trip distribution

- **in**: `skim.auto.@perau@.1.mat`, `tripends.cv.dbf`
- **out**: `trips.cv.mat`

### 3348-3352  `PGM=NETWORK`  step 44

- **in**: `.\?_base.net`

### 3356-3368  `PGM=MATRIX`  step 45 Prepare thru trips

- **in**: `.\?_thru.dbf`
- **out**: `trips.thru.mat`

### 3372-3448  `PGM=MATRIX`  step 46 Compile auxiliary model vehicle trips

- **in**: `..\input\todfactors.txt`, `pnrautopersik.airport.mat`, `trips.airport.mat`, `trips.cv.mat`, `trips.external.mat`, `trips.thru.mat`
- **out**: `veh.aux.ev2.mat`, `veh.aux.h07.mat`, `veh.aux.h08.mat`, `veh.aux.h09.mat`, `veh.aux.h15.mat`, `veh.aux.h16.mat`, `veh.aux.h17.mat`, `veh.aux.md5.mat`, `veh.aux.n11.mat`

## HighwayAssignment.rsc

6 blocks, lines 3470-4216.


### 3470-3574  `PGM=MATRIX`  step 47 create vehicle trips matrices

- **in**: `autotrips.@per@.mat`, `veh.aux.@per@.mat`, `veh.avg.@per@.previous.mat`
- **out**: `veh.@per@.mat`, `veh.avg.@per@.mat`

### 3659-3680  `PGM=NETWORK`  step 48 set prevvol and prevtime

- **in**: `vo.@per@.net`
- **out**: `vi.@per@.net`

### 3684-3873  `PGM=HIGHWAY`  step 49 Vehicle trip assignment

- **in**: `1`, `RAD_UserFee.csv`, `veh.avg.@per@.mat`, `vi.@per@.net`
- **out**: `vo.@per@.net`

### 3881-4096  `PGM=NETWORK`  step xx optimize tolls

- **in**: `1`, `tolls.csv`, `vo.@per@.net`
- **out**: `1`, `nextToll.@per@.@toll_loop@.csv`

### 4115-4154  `PGM=NETWORK`  step xx apportion new tolls to the links

- **in**: `1`, `2`, `nextToll.@per@.@toll_loop@.csv`, `tollseg_length.@per@.csv`, `vo.@per@.net`
- **out**: `vo.@per@.out.net`

### 4190-4216  `PGM=NETWORK`  step 50 summary convergence monitoring

- **in**: `vo.@per@.net`

## TransitDemand.rsc

6 blocks, lines 4232-4536.


### 4232-4306  `PGM=MATRIX`  create trip.dbf from Daysim trip table

- **in**: `_trip.tsv`
- **out**: `1`, `?_trip.dbf`

### 4309-4313  `PGM=NETWORK`  (no MSG)

- **in**: `?_base.net`

### 4319-4408  `PGM=MATRIX`  create transit trip table by time period

- **in**: `?_trip.dbf`
- **out**: `1`, `2`, `3`, `4`, `5`, `6`, `transittrips.all.dbf`, `transittrips.am4.dbf`, `transittrips.ev2.dbf`, `transittrips.md6.dbf`, `transittrips.ni9.dbf`, `transittrips.pm3.dbf`

### 4413-4506  `PGM=MATRIX`  create airport transit trip matrix by time period

- **in**: `..\input\todfactors.txt`, `skim.tran.am4.mat`, `skim.tran.ev2.mat`, `skim.tran.md6.mat`, `skim.tran.ni9.mat`, `skim.tran.pm3.mat`, `transittrips.airport.mat`
- **out**: `transittrips.airportod.mat`

### 4510-4514  `PGM=NETWORK`  (no MSG)

- **in**: `?_base.net`

### 4526-4536  `PGM=MATRIX`  combine regular transit trips and airport transit trips

- **in**: `transittrips.@per@.dbf`, `transittrips.airportod.mat`
- **out**: `transittrips.@per@.mat`

## TransitAssignment.rsc

3 blocks, lines 4547-4779.


### 4547-4563  `PGM=NETWORK`  Final transit background network prep step 1

- **in**: `?_base.net`
- **out**: `templink.dbf`

### 4570-4677  `PGM=NETWORK`  Final transit background network prep step 2

- **in**: `?_base.net`, `?_pnr.dbf`, `?_station_links.csv`, `?_transit_links.csv`, `templink.dbf`, `vo.ev2.net`, `vo.h07.net`, `vo.h15.net`, `vo.md5.net`, `vo.n11.net`
- **out**: `transitbackground.net`

### 4704-4779  `PGM=PUBLIC TRANSPORT`  transit assignment

- **in**: `..\input\PTfactor.mustcom.txt`, `..\input\PTfactor.mustlrt.txt`, `..\input\PTfactor.onlyloc.txt`, `..\input\PTfactor.txt`, `..\input\PTfare.txt`, `..\input\PTsystem.txt`, `?_tranline.lin`, `transitbackground.net`, `transittrips.@trper@.mat`
- **out**: `tran@trper@.rte`, `trans.link.@trper@.dbf`, `trans.load.@trper@.net`, `trans.load.@trper@.prn`

## PostProcess.rsc

3 blocks, lines 4817-5127.


### 4817-4821  `PGM=NETWORK`  step 41

- **in**: `?_base.net`

### 4824-4996  `PGM=MATRIX`  transit roll-up

- **in**: `trans.link.am4.dbf`, `trans.link.ev2.dbf`, `trans.link.md6.dbf`, `trans.link.ni9.dbf`, `trans.link.pm3.dbf`
- **out**: `1`, `trans.link.all.dbf`

### 5002-5127  `PGM=MATRIX`  (no MSG)

- **in**: `trans.link.all.dbf`
- **out**: `1`, `line_summary.dbf`
