# SACSIM23 in TransCAD: how closely the conversion reproduces the Cube model

Base year 2020, converted model run of 8 October 2026 (three feedback iterations, full household sample).
Prepared 17 November 2026.

## Key points

- **Highway assignment reproduces SACSIM23's own validation.** Against the 2,367 directional 2020 counts coded
  on the network (SACOG's tables list 2,356), the converted model scores a correlation of 0.97 (SACSIM23: 0.97) and a percent RMSE of 0.37 (SACSIM23: 0.36).
  Both meet the CTC guidelines. By functional class, the converted error statistics match SACSIM23's to the
  percentage point on arterials, collectors, ramps and rural arterials.
- **Auto travel times reproduce Cube's skims.** On 4.0 million drive-alone trips from SACOG's own 2020 run, the
  converted skim time is 0.995 of Cube's at the median and the distance is 1.000.
- **Two highway measures sit below SACSIM23:** freeway volumes run 5% under the counts (SACSIM23: 1% under), and
  75% of count locations fall within the Caltrans deviation (SACSIM23: 83%; CTC threshold 75%). Regional VMT is
  5.3% above SACSIM23's published figure. The cause of these three is being investigated.
- **Transit skims reproduce Cube's on most trips** (median 0.99 of Cube's). They differ on long local-bus trips,
  where Cube averages over several routes and TransCAD reports the best one. This is a structural difference
  between the two platforms.
- **Transit demand is 24% above SACOG's own run**, and boardings follow it: 1.28 times SACSIM23's modeled
  boardings. Boardings per transit trip (1.47) are close to SACSIM23's (1.43), so the excess comes from the
  number of transit trips.

## How replication is measured

SACOG's delivery contains no Cube skim matrices, no loaded Cube networks and no Cube transit reports, so no link
or zone pair can be compared directly with the Cube value for the same item. Three references are used instead.

1. **SACOG's own 2020 DaySim run.** Every trip in it records the travel time and distance DaySim read from
   Cube's skims for that trip. The trip file is therefore a sample of Cube's skims on the trips that actually
   happened: 4.0 million drive-alone trips and 76,500 transit trips. Sections 1 and 4.
2. **SACSIM23's published 2020 validation** (Chapter 11 of the model documentation). The converted run is scored
   with the same measures, so the comparison is method against method. Sections 2, 3 and 6.
3. **Observed data**: the 2020 weekday counts coded on the network, observed boardings (Table 11-24) and HPMS VMT.

All figures below come from `validation\replication_scores_2026-11-17.txt`, produced by
`validation\replication_scores.py` from the run outputs.

---

## Highway

### 1. Auto skims against Cube's

![Auto skim ratio by period and value-of-time class](fig4_auto_skims.png)

| | Converted / Cube, median | Middle 50% |
|---|---|---|
| Travel time, all 27 period and value-of-time cells | **0.995** | 0.974 to 1.002 |
| Distance | **1.000** | |
| Trips within 10% of Cube's time | 79.6% | |

Distance agrees exactly, which confirms the network and the shortest paths. Times agree to within 0.5% off-peak.
In the peak hours (7-8 am and 4-6 pm) the converted skims are 1.3 to 1.9% faster than Cube's. That is consistent
with the converted model carrying slightly less freeway traffic (section 2), but the link has not been tested.

### 2. Link volumes against 2020 counts

![Assigned volume against count](fig1_link_volumes.png)

![CTC validation measures](fig2_ctc_measures.png)

| Measure | CTC guideline | SACSIM23 (Table 11-19) | Converted |
|---|---|---|---|
| Count locations within maximum deviation | over 75% | 83% | **75%** |
| Correlation, model with counts | over 0.88 | 0.97 | **0.97** |
| Percent RMSE | under 0.40 | 0.36 | **0.37** |
| Sum of model / sum of counts | | 0.99 | **0.95** |

The counts are the 2020 directional weekday counts in the `C20DYD` field of the delivered network: 2,367
directional values, against the 2,356 that Table 11-1 lists. The maximum deviation curve is the one in Figure
11.6, which runs from 100% of the count at 2,000 vehicles a day down to 15% at 100,000. Below 2,000 vehicles
it is held at 100%. If the curve is extended upward at its 2,000-5,000 slope instead, the converted share
rises to 76%. Either way it sits at the CTC threshold rather than at SACSIM23's 83%.

![By functional class](fig3_functional_class.png)

| Functional class | Counts | Model / count, SACSIM23 | Model / count, converted | Percent RMSE, SACSIM23 | Percent RMSE, converted |
|---|---|---|---|---|---|
| Freeway | 444 | 0.99 | **0.95** | 0.20 | 0.22 |
| Major arterial | 411 | 1.04 | 1.00 | 0.32 | 0.31 |
| Minor arterial | 494 | 0.93 | 0.90 | 0.51 | 0.52 |
| Collector | 493 | 0.89 | 0.87 | 0.76 | 0.76 |
| Ramp | 77 | 0.97 | 0.93 | 0.57 | 0.57 |
| Rural arterial / collector | 422 | 1.02 | 1.00 | 0.46 | 0.45 |
| All | 2,367 | 0.99 | 0.95 | 0.36 | 0.37 |

The table omits expressways (4 counts) and rural highways (17); both are in the report file. The converted
class counts follow the capacity classes in Table 6-2 and differ from Table 11-20 by four freeway and two
expressway counts.

Table 11-20's average link error, read as the sum of absolute errors over the sum of counts, also matches
SACSIM23 exactly for five classes: major arterial 23%, minor arterial 36%, collector 53%, ramp 38% and rural
arterial 33%. Below the freeway level, the converted assignment lands on the counts the way SACSIM23 does.

**The difference is on freeways.** Freeway volumes are 5% under the counts where SACSIM23's are 1% under. On
freeways the deviation curve allows only 15-25%, so a 5% shortfall moves many freeway locations outside it:
69% of converted freeway counts are within the curve. Minor arterials (68%) and ramps (69%) are also low on
this measure. SACSIM23 does not publish the measure by class, so how much of the gap to 83% each class
explains cannot be compared.

Gateway validation (Table 11-21) was not repeated. Only four counted links touch the 40 external stations, so
the gateway count locations cannot be identified on the network.

### 3. Regional VMT

![Regional daily VMT](fig8_vmt.png)

| | Daily VMT | Converted against it |
|---|---|---|
| HPMS 2019, observed | 62.2 million | +2.5% |
| SACSIM23, Table 11-17 | 60.5 million | **+5.3%** |
| Converted | 63.7 million | |

Converted VMT is above SACSIM23's while volumes on counted links are below the counts. The extra travel is
therefore on links without counts. Which links, and why, is the open question. The travel times are an
unlikely cause, because the auto skims match Cube's (section 1). So is the DaySim demand: the converted run
makes 2.3% fewer trips and 4.9% fewer person miles than SACOG's (section 5). The candidates are the parts of the model outside DaySim:
external, commercial vehicle and airport demand, and how the daily volumes are totalled.

---

## Transit

### 4. Transit skims against Cube's

![Transit skim ratios](fig5_transit_skims.png)

The comparison is in-vehicle time plus initial and transfer wait. Walk is excluded because DaySim replaces the
skim's walk time with its own parcel-level walk.

| | Trips | Converted / Cube, median | Within 10% |
|---|---|---|---|
| All transit trips | 75,404 | **0.990** | 57% |
| Local bus only | 52,922 | 0.979 | 58% |
| Must use rail | 19,126 | 1.000 | 58% |
| Must use commuter bus | 3,356 | 1.065 | 32% |
| No transfer | 40,438 | 0.972 | 64% |
| Two or more transfers | 7,775 | 1.08 to 1.13 | 34 to 40% |

1,092 of the 76,496 reference trips (1.4%) use a zone pair the converted skim does not serve.

**Why the transit skims differ**

- **Cube averages over a set of routes; TransCAD returns the best one.** Cube's transit path builder lists every
  route within a cost band of the best (here 10% plus 10 minutes) and reports a probability-weighted average
  across them. TransCAD reports a single best strategy. Where only one sensible route exists, the two agree:
  no-transfer rail trips sit at 0.94 to 0.98 up to 70 minutes. Where many local routes overlap, Cube's average sits above the
  best route. The gap widens with trip length: no-transfer local-bus trips hold at 0.98 to 1.00 up to 40
  minutes, then fall to 0.93 at 40-50, 0.83 at 50-70 and 0.57 at 70-100 minutes. No TransCAD setting
  reproduces the averaging. Every available parameter was tested and none closes the gap.
- **The walk settings are calibrated, not copied.** Fed Cube's own walk weight (2.0) and 40-minute access cap,
  TransCAD chose paths that bought a short ride with a long walk, and DaySim never saw that walk. The converted
  model therefore uses a walk weight of 4.0 and a 30-minute cap, set to reproduce Cube's skim values rather than
  its settings. This cut the transit trip excess from 60% to 24%. It is the one deliberate departure from the
  source parameters.
- **The transfer rules differ in bounded ways.** Cube's transfer limits vary by zone pair and limit transfer walk
  connections per stop. TransCAD applies one flat limit. This is the likely reason paths with two or more
  transfers come out 8 to 13% slower than Cube's.

### 5. Transit demand

![Trips by mode](fig7_trips_by_mode.png)

| Mode | SACOG run | Converted | Difference |
|---|---|---|---|
| Drive alone | 4,025,726 | 3,812,298 | -5.3% |
| Shared ride 2 | 2,142,275 | 2,138,877 | -0.2% |
| Shared ride 3+ | 2,044,898 | 2,053,861 | +0.4% |
| Transit | 100,323 | 124,856 | **+24.5%** |
| Walk | 882,625 | 855,639 | -3.1% |
| Bike | 208,543 | 204,349 | -2.0% |
| All trips | 9,467,559 | 9,250,149 | -2.3% |

Both runs use the same synthetic population, coefficients and random seed. Every difference comes from the
skims and the shadow prices. Shared ride, school bus and bike reproduce within 2%. Transit is 24% high. The
project's diagnosis attributes this to the transit skim differences in section 4, compounded when DaySim adds
its own walk time. Vehicle
ownership, which DaySim models before any mode choice, reproduces within 0.03 percentage points in every class.

### 6. Boardings

![Boardings by service type](fig6_boardings.png)

| Service | Observed | SACSIM23 (Table 11-24) | Converted | Converted / SACSIM23 |
|---|---|---|---|---|
| Light rail | 37,016 | 43,571 | 47,461 | 1.09 |
| Express bus | 6,659 | 4,237 | 8,952 | 2.11 |
| Local bus | 74,993 | 95,090 | 126,545 | 1.33 |
| All | 118,668 | 142,897 | **182,958** | **1.28** |
| Boardings per transit trip | | 1.43 | **1.47** | |

Boardings are summed from the five period on-off tables, so both directions of two-way lines are counted.
Service types follow the transit mode codes in `PTsystem.txt`: guideway as light rail (Amtrak excluded),
commuter as express bus, local as local bus.

SACSIM23 itself is 20% above observed boardings. The converted model is 28% above SACSIM23, and almost all of
that is the 24% transit trip excess in section 5. Each transit trip boards about as many vehicles as in
SACSIM23 (1.47 against 1.43). So the transit assignment is behaving like Cube's, and the boardings difference
will close as the transit demand does. Express bus is the exception at twice SACSIM23's boardings. SACSIM23
under-predicts express bus against observed (0.64), and the converted model over-predicts it (1.34).

---

## Summary of differences and their causes

| Difference | Size | Cause | Status |
|---|---|---|---|
| Freeway volumes below counts | 0.95 against SACSIM23's 0.99 | not established | under investigation |
| Count locations within Caltrans deviation | 75% against 83% | mostly the freeway shortfall | follows the freeway item |
| Regional VMT | +5.3% on SACSIM23 | on links without counts; source not established | under investigation |
| Long local-bus trips, skim time | 0.57 to 0.93 of Cube's beyond 40 minutes | Cube averages over routes; TransCAD returns the best one | structural |
| Transit trips | +24.5% | the skim difference above, after DaySim adds its own walk time | reduced from +60% by calibrating the walk settings |
| Boardings | 1.28 times SACSIM23 | the transit trip excess; boardings per trip match | follows the transit trip item |
| Paths with 2+ transfers | 8 to 13% slower than Cube's | different transfer rules | structural, bounded |

## Files

| File | What it is |
|---|---|
| `validation\replication_scores_2026-11-17.txt` | every number in this summary |
| `validation\replication_scores_2026-11-17.json` | the same numbers, for the charts |
| `validation\replication_scores.py` | the scoring script |
| `validation\replication_charts.py` | the chart script |
| `validation\auto_skim_score_2026-11-17_run1008.txt` | the single-period auto skim score |
| `validation\daysim_2020_score_2026-11-17_run1008.txt` | the DaySim comparison with SACOG's run |
