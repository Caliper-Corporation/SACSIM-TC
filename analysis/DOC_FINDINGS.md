# Model documentation findings -- R0.2

Source: `from_client\Model Documentation\SACSIM Model Documentation.pdf`,
251 pages, titled "PROVISIONAL User Guide and Model Documentation for
SACSIM23 -- November 2025". Extracted text kept at
`working\analysis\sacsim_doc.txt` for grepping.

**Standing rule: the source governs.** Structural content here (tables,
period definitions, class lists, formulas) is reliable and worth
carrying. Procedural prose is not, and one internal contradiction is
already noted below. Every number below that matters was cross-checked
against the `.S` script.

## Structure worth carrying

### The 9 highway assignment periods (doc table 3-19)

| Code | Period | Begin | End | Hours |
|---|---|---|---|---|
| h07 | 7am | 7:00 | 7:59 | 1 |
| h08 | 8am | 8:00 | 8:59 | 1 |
| h09 | 9am | 9:00 | 9:59 | 1 |
| md5 | Mid-Day | 10:00 | 14:59 | 5 |
| h15 | 3pm | 15:00 | 15:59 | 1 |
| h16 | 4pm | 16:00 | 16:59 | 1 |
| h17 | 5pm | 17:00 | 17:59 | 1 |
| ev2 | Evening | 18:00 | 19:59 | 2 |
| n11 | Late Evening / Early Morning | 20:00 | 6:59 | 11 |

The period codes encode the hour count: `md5` is 5 hours, `ev2` is 2,
`n11` is 11.

**Resolved in R1.1**: the capacity factor is NOT the hour count. Cube
lines 3604-3607 set `capfac` to 1.0 by default, 5.00 for `md5`, 2.00 for
`ev2` and **5.30** for `n11`. So `n11` spans 11 clock hours but is
factored as 5.30, deliberately, because night demand does not use all 11
hours of capacity. The prior prototype's `{1,1,1,5,1,1,1,2,5.3}` matches
the source exactly.

### The 12 assignment classes (doc section 3.5.3)

15 demand streams (5 vehicle types x 3 VOT) collapse to 12 classes,
because SOV and 2-axle commercial share a class within each VOT band.

| Class | VOT | Content |
|---|---|---|
| 1, 5, 9 | low / med / high | SOV **and** CV2 together |
| 2, 6, 10 | low / med / high | CV3+ |
| 3, 7, 11 | low / med / high | S2 |
| 4, 8, 12 | low / med / high | S3+ |

Vehicle trip equivalents, applied to person trips: **1.0** drive alone,
**0.5** shared ride 2, **0.3** shared ride 3+.

Assignment is deterministic user equilibrium: Dijkstra shortest paths
with a Frank-Wolfe (conditional gradient) step. Controls tighten across
feedback iterations: increasing maximum iterations, decreasing relative
gap.

### The 5 transit periods -- doc contradiction, RESOLVED

Section 3.6.1 says period 1 runs to **10:00AM**; section 3.5.1 says
**9:00am**. **R1.1 settled it from the source: 3.5.1 is correct and
3.6.1 is wrong.** The binning code at lines 4363-4380 uses a 9:00
boundary, and the period names encode their own durations (`am4` 4 hours,
`md6` 6, `pm3` 3, `ev2` 2, `ni9` 9, summing to 24).

Actual boundaries: `am4` 05:00-09:00, `md6` 09:00-15:00, `pm3`
15:00-18:00, `ev2` 18:00-20:00, `ni9` 20:00-05:00. See `BLOCK_MAP.md`.

Exactly the carried-forward-prose failure the conversion skill warns
about, caught by going to the source.

### Transit modes and operators (doc tables 3-23, 3-24)

Modes 1 light rail and local guideway, 2 commuter bus and rail, 3 local
bus, 12 PT-generated transfer links, 13 PT-generated access and egress
links. **14 and 15 are declared but not used** (reserved for separate
egress and separate park-and-ride access). `PTsystem.txt` does define
them as WEGR and PNRS, so their presence in the system file is not
evidence they carry legs.

Twelve operators, 1 through 11 real plus 12 reserved for future.
Operator 1 (Sacramento Regional Transit) now absorbs the former Folsom
Stage Line and Elk Grove E-Tran.

### Fares

"There are no zone- or distance-based fares in the model." Confirms the
finding from `PTfare.txt` that every `FARESYSTEM` is `structure=flat`.
Fares are an initial boarding fare per operator plus an
operator-to-operator transfer matrix.

### Timed-transfer wait curves

Codes 105, 107 and 110 are 5, 7 and 10 minute maximum wait (pulse)
periods, assigned per station or stop node. Confirms the reading of the
~25 `XWAITCURVE` node-list overrides in the factor files.

## Structural facts that shape the conversion

### The transit background network depends on assigned auto volumes

Section 3.6.2. The background network on which transit lines run is
built from the **loaded** highway networks for the five transit periods,
plus reverse directions of one-way links (for walk access, and so
two-way lines can use one-way streets), plus exclusive transit links from
`transit_links.csv`, plus station walk links from `station_links.csv`,
plus the park-and-ride file.

Two consequences. Transit speeds are a function of the auto assignment,
so the transit chain sits downstream of assignment inside the feedback
loop. And the 9 highway periods must map onto the 5 transit periods;
find that mapping in the `.S` script during R1.1.

Bus speeds are background traffic speed times a per-line time factor that
may vary by segment, covering stop, dwell, acceleration and bus-only
lanes.

### All transit is assigned walk-transit-walk

Section 3.6.1 and 3.6.5. PT never sees a drive access leg. Park-and-ride
lot choice is a **separate model outside PT**, using auto and transit
skims. It splits a drive-access trip into an auto leg (home to lot, into
the highway assignment) and a transit leg (lot to destination, into the
transit assignment as walk-transit-walk).

So the PT conversion only has to reproduce walk-transit-walk, and the
park-and-ride lot choice is ordinary matrix work in its own step. That is
a meaningful simplification of the transit scope.

### Airport vehicle-trip conversion assumptions

Section 3.5.2.4, needed when converting steps 30-40. These are stated as
judgment calls, not survey-derived.

- **Auto drop**: one pick-up or drop-off vehicle trip plus the traveler's
  trip. Party size 1 or 2, 80% met by one person and 20% by two. Larger
  parties, 90% by one and 10% by two.
- **Auto park**: one vehicle trip per traveler, stratified by party size.
- **Taxi**: 1.5 vehicle trips per traveler, the half being an assumed
  deadhead trip with the driver alone.
- **Van**: 0.1 vehicle trips per traveler.
- **Transit drive and transit drop**: same assumptions as auto park and
  auto drop, then the auto leg is relocated to a park-and-ride lot.

### Other

- External models produce partial P-A matrices between gateways and
  internal zones. **No external transit, walk or bike trips are
  predicted.**
- Commercial vehicle and through trips have no P-A orientation; they are
  split equally in both directions and factored by time of day with
  non-directional factors.
- DaySim auto person trips arrive already in O-D format with departure
  and arrival times, so no P-A to O-D conversion and no daily-to-period
  factoring is needed for them.
- HOV lanes: the model assumes every HOV lane vehicle carries the
  specified minimum occupancy. No allowance for exempt clean-air or
  electric vehicles.

## Chapter 11, calibration and validation -- READ 2026-08-24

Read to answer one question: **does the documentation carry an external
reference for a FORECAST year, so that a 2035 run could be validated without
the 2020 comparison?**

**It does not.** Chapter 11 contains exactly one 2035 figure, Table 11-5's
work-from-home rates (3.5% home-based, 23.6% teleworkers, 27.1% total), and
that is an INPUT ASSUMPTION rather than a validated output -- SACOG set the
future-year rate to 27% from Survey of Working Arrangements and Attitudes
data, conservatively adjusted for California's July 2025 telework policy.
Comparing a converted model to it tests whether we read the assumption, not
whether the port is faithful.

Every validation target in the chapter is the base year. The chapter says so:
"Year 2020 is the base year for SACSIM23 and for analysis of the 2025
Metropolitan Transportation Plan", and the count window is the closest
pre-pandemic span, September-October 2019 plus January-February 2020.

### What it DOES give, and it is more than observed data

The chapter prints **SACSIM's own model outputs for 2020 beside the observed
data**. Those are an answer key for the conversion, not just for the model:

| table | SACSIM 2020, as published |
|---|---|
| 11-17 | regional daily VMT **60,509** (thousands), VMT per capita 23.8, plus six county rows |
| 11-19 | link validation: 83% within the Caltrans deviation, correlation 0.97, RMSE 0.36 |
| 11-20 | modeled volume by functional class over 2,356 counts; freeway ratio 0.99, total 0.99 |
| 11-21 | gateways: 100% within deviation, correlation 1.00, RMSE 0.15 |
| 11-24 | weekday boardings: light rail **43,571**, express bus **4,237**, local bus **95,090**, all **142,897**; 1.43 boardings per trip |
| 11-23 | vehicle service hours: light rail 241, fixed route bus 2,361, express bus 280 |
| 11-6 | 2020 trip mode split: walk 9.1, bike 2.5, drive alone 42.6, SR2 22.7, SR3+ 21.7, transit 1.1, other 0.6 |
| 11-10 | average trip distance by mode: drive alone 6.9, SR2 5.9, SR3+ 5.9, transit 5.3, walk 1.5, bike 3.8 |

**Table 11-24 is the one to notice.** The transit chain has never been scored
against anything and there is no boardings scorer; this is a published
boardings figure by service type for the base year.

### Two things the chapter settles that were open here

- **The regional VMT scale check.** SACSIM's own 2020 is 60.5 million daily
  VMT against HPMS 62.2 million. Our converted `mtp_2035` produces 69.6
  million, fifteen years later. Nothing follows from that arithmetically --
  different year, different network, different land use -- but a converted
  model reporting 30 million or 200 million would have been caught by it, and
  it was not previously anchored to anything.
- **Boardings per trip.** SACSIM reports 1.43 regionally and defends it
  against the 2013 Connect Card Survey's 1.78 on the grounds that the survey
  omitted Unitrans. Our own transfer arithmetic can be read against 1.43.

## Not yet read

Chapters 4 and 5 (land use and demographics), 6 through 8 (networks),
9 (auto and transit cost and pricing), and 10 (system equilibration). Read
chapter 9 before converting the toll optimization loop, and chapter 10 before
wiring the feedback loop in the flowchart. The extracted text is on disk, so
these are cheap to revisit when the matching conversion step comes up.
