# SACSIM23 conversion -- source behavior preserved and known differences

The conversion's goal is to reproduce SACSIM23's results as closely as
possible, including behavior in the source that looks wrong. A conversion
that quietly corrects things is worse than one that does not: once outputs
differ, a genuine conversion error cannot be told apart from an intended
improvement, and validation loses its reference point.

This document lists what was preserved, what could not be carried across,
and what each item costs. Each item cites a register ID (`D-*` source
defects, `S-*` conversion substitutions, `I-*` inert mechanisms); the full
evidence and the exact fix for every item is in `DEFECT_REGISTER.md`.

Where a claim below carries a number, that number was measured against the
delivered data rather than estimated. The register records the measurement
and its date.

## Decisions forced by gaps in the delivered data

**S-01. The 2020 scenario has no station link file and no PT support files.**
None exists in the delivery. Both were borrowed from 2035, which is
byte-identical to 2050 for these files, filtered to records whose endpoints
already exist in the 2020 network. The filter admits no 2035-only stations.
The light rail alignment file is identical between years, so the borrowed
records describe infrastructure that existed in 2020.

**S-04. Transit link times start uncongested on the first feedback
iteration.** The source reads its transit link speeds from five congested
assignment networks, and its own comment says those are left over from an
earlier assignment-only run. They are not in the delivery, so the first pass
of the converted model starts from free flow where the source starts warm.
From the second pass onward the two behave identically: the converted highway
assignment writes the congested times back and the transit step reads them.

Free-flow is exact rather than approximate at its own inputs -- the source's
own blending formula returns the free-flow time when the congested time
equals it -- so the difference is confined to which times the first pass
sees. Scoring against the reference showed the transit time gap flat across
all five time periods, which is the signature of something other than
congestion.

Closing it is a run procedure rather than a code change or a data request.
A warm start is a normal way to run a feedback model, and the converted model
produces the file itself: run it through the feedback loop, with extra passes
beyond the three the source codes, and keep the converged loaded network as
the starting point for later runs. Nothing in the model changes.

**Measured on the 2035 scenario, 2026-08-22, and it narrows what this can
explain.** The second feedback iteration is the first pass in which the
activity model sees congested skims, so the two passes differ in exactly one
thing. Congesting the network costs the auto modes 0.22 share points and the
non-auto modes gain the same, which is the response the mechanism should
produce and confirms it is wired through correctly.

Transit, however, moves UP by 1.08%. That matters because the base-year
comparison showed our uncongested run carrying more transit than your own run,
and the natural hypothesis was that congestion would account for it. It moves
the wrong way to do so, and by about one percent where the base-year gap is
far larger. Whatever explains that gap, this is not it. The base year itself
cannot be re-run to settle the question until the missing 2020 tables arrive,
so this is stated as the strongest available evidence rather than as a
conclusion.

**S-21. The 2020 base year is missing three hand-maintained input tables.**
The 2020 package contains no gateway table (`ixxi`), no through-trip table
and no toll table, all three of which exist for 2035 and 2050. They are
hand-maintained and derivable from nothing, so the external trip model, the
airport model and the commercial vehicle model cannot run for 2020, and
neither can the 2020 highway assignment that depends on their output.

This is the largest open item in the delivery and it is the one place where
the standing decision not to request further data has a clear cost. The 2020
scenario is the validation year.

The toll table differs from the other two in a way worth separating. The
obvious reading -- that 2020 predates the priced facilities -- is wrong, and
the delivered networks say so: all three code the same 79 toll segments on
the same 598 links. The 2020 network is fully tolled infrastructure with no
rates to go with it. Borrowing the 2035 rates is the same class of act as
borrowing the 2020 station links above, because a toll is a price on
infrastructure that is present and identical in all three years, whereas the
gateway and through tables are demand. That recommendation is on the record
and the decision is not ours to take.

**S-38. Most of the parcel file is produced by a tool that is not in the
package, so the model cannot build a new scenario's land use inputs.** The
parcel file carries 102 columns. Nineteen of them are the land use and parking
data that describes a scenario; five are the parcel's identity and location.
The remaining seventy-eight are buffered land use, distance to the nearest
transit service by type, and twenty-four circuity factors, and together they
are 77 percent of the file's 465 megabytes.

Nothing in the model computes them. The Cube scripts read the parcel file and
add the park-and-ride records, and that is all they do with it. The activity
model reads those columns and stores them; it has no code that derives one.
They are produced beforehand by `DaySimParcelBufferingV3.exe`, driven by
`sacogbuffering_.ctl`, as described in sections 4.6 and 4.7 of the model
documentation.

Neither the executable nor its control file is in the package. Appendix F,
"Circuity Surface Data Preparation Memo", which the documentation cites twice
as the place the method is specified, is not in the package either; Appendix A
is the only appendix supplied.

The documentation gives a four-page summary of the method: a circuity surface
built from twenty-four points per parcel, at eight directions and three
distance bands, each snapped to its nearest node on a walkable street network,
with buffer bands of 0.125 and 0.25 miles and a logistic decay limited at three
miles. That is enough to describe what the tool does and not enough to
reproduce what it produced. It does not state the buffer weighting function,
the tie-breaking on nearest-node snapping, the treatment of parcels whose
points fall outside the network, or the units and rounding of any output
column. Writing our own version would produce a method that resembles yours
and agrees with it nowhere in particular, and once the activity model's
outputs moved there would be no way to separate a buffering difference from a
conversion error.

So those seventy-eight columns are carried exactly as delivered. Every
scenario in the converted model runs correctly on the parcel files you
supplied. What it cannot do is build a new one: a new land use scenario means
editing the nineteen land use columns and then re-buffering, and the
re-buffering step is yours. Supplying the tool, its control file and Appendix F
would close this.

One related note, because it changes how a file in the package should be read.
`SacramentoHere\` is HERE street data with no reference anywhere in the model
scripts, and it was originally set aside as map background. It is the only
all-streets network in the package, and it is the right kind of input for the
buffering tool. It is not an input to the model; it appears to be an input to
the process that builds the model's inputs.

**S-27. One derived 2020 file was recovered from the delivery rather than
requested.** The activity model needs the share of each zone's workers who
work outside the region, which the external model would normally compute from
the missing gateway table. That file turned out to be in the delivery
already. Your own 2020 run records the value it was given for every
household, and it matches the delivered copy on all 2,105 zones exactly, so
the base year runs on its own numbers rather than on borrowed ones. The
recovery re-verifies all three of its checks every time it runs and refuses
to stage anything if one fails.

This unblocked the activity model on 2020. It does not close S-21: the
external, airport and commercial vehicle models still cannot run there.

**S-26. The 2020 scenario runs on 2035's auto cost per mile, and this is
accepted.** The delivered 2035 and 2050 master scripts differ by exactly one
line, the auto cost per mile (0.1810 and 0.1856). There is no delivered 2020
master script at all -- the 2020 package is inputs, network and a DaySim
output set -- so the one constant that distinguishes a scenario has no 2020
value anywhere. The conversion uses 0.1810 and says so at the point of use.

**Decided 2026-08-28: the substitution stands.** The constant is not a
reporting value; it enters the money term of every auto skim the base-year
comparison rests on. But the delivered numbers themselves suggest the
difference is small. A rise from 0.1810 to 0.1856 across fifteen years is 2.5
percent, far too flat to be a nominal series tracking inflation. If the figure
is instead held in constant dollars, as that flatness implies, then all three
years legitimately share a value and the substitution is not an approximation
at all.

If it is a nominal series, the true 2020 figure is below 0.1810, the
conversion overstates the cost of driving in the base year, and the effect is
to understate auto use. That is the direction of any residual error, and it is
one-directional rather than uncertain in sign.

One number from SACOG would settle it outright, and it remains the least
expensive of the outstanding 2020 data questions -- a single value, against the
three hand-maintained tables described under S-21. It is worth including if a
data request is reopened for any other reason.

**D-20. The intrazonal walk distance is taken from the wrong quantity.**
The source fills seven intrazonal values at the end of the bike skim, one per
output measure. Six read their own measure and the seventh reads the sixth,
so the walk distance for a trip that starts and ends in the same zone is
derived from "distance ridden on very high-volume roads" instead of from
walking distance. The demand model reads this as both walk distance and walk
time, and it applies to exactly the short trips most likely to be walked.
Preserved, with the one-character correction recorded.

Measured on a converged network, the value that results is a plausible
non-zero distance rather than an obviously missing one, which is what makes it
hard to spot: on the second feedback iteration, with daily volumes present on
17,713 of 22,147 links, **none** of the 2,315 zones falls back to zero. On an
unloaded first iteration all 2,315 do, because no link qualifies as
high-volume yet. The step logs that count every run, so the two situations
cannot be confused.

**D-21. Bike and walk paths may pass through zone centroids.** The source
lifts a default that normally prevents a path from routing through a zone,
leaving only the thirty external stations protected. A path may therefore
enter a zone on one access connector and leave on another, which shortens
distances wherever the real network is sparse. This may be deliberate: the
bike network has already had freeways and ramps removed, and barring
centroids on a network thinned that far can disconnect neighbourhoods a
cyclist can plainly ride between. Preserved as coded, and the comparison that
would settle it is a short run we can make on request.

**D-04. One station walk connector has two conflicting coded lengths.**
The source file codes the same node pair at 0.05 and 0.02 miles, Cube's
behavior for within-file duplicates is undefined, and settling which value
the delivered run used would need a Cube run. The conversion keeps the first
record (0.05). Worst case is one walk connector 2.5 times longer than
intended.

**S-02. 73 transit nodes have synthesized coordinates.** The light rail
alignment references node numbers the delivered network does not contain;
Cube tolerates topological nodes without coordinates and the conversion
cannot. Coordinates were interpolated between anchors (56) or extrapolated
along dead-end spurs (17). Path building uses coded distances, not
geometry, so this affects display only.

**S-12. One airport-model input is absent and nothing produces it.** Step 35
reads a per-scenario TAZ table that is neither in the delivery nor written by
any delivered script. The conversion substitutes the delivered `TAZ21.dbf`,
which makes the two airport steps consistent with each other; see D-06 below
for why that consistency is itself a judgment call.

**S-17. Two park-and-ride support files in the delivery are earlier
vintages.** `raw_parcel_pnr.dat` and `p_r_Nodes.dat` are both produced by the
network preparation step, and both copies shipped with the model predate the
current script: the parcel file carries 78 columns where the script now
writes 102, and the node file carries 46 lots where the current lot table
codes 76. The delivered DaySim configuration does not name the parcel one at
all. The node file is staged as a starting input so DaySim can run before the
network step has ever run, and it is overwritten the first time that step
executes. Nothing in the converted model reads the stale values after that.

**I-16. The shadow-price seed file is referenced and not delivered.** The
source copies `shadow_prices_start.txt` into DaySim's working directory if it
exists and deletes the working copy if it does not. No such file exists
anywhere in the delivery, so the delete is the live branch and DaySim's work
and school location shadow prices start cold on every run. That is almost
certainly intended, since a warm start would make each run depend on the
previous one. Both branches are carried, and the delete in particular is
kept: a stale file left by an earlier run would otherwise seed the next one
silently.

## Differences a TransCAD pathfinder cannot express

These are structural. Every parameter that could be tuned to shrink one of
them was measured and rejected, because each closes the gap by distorting a
component that is not the one at fault. The register carries the
measurements.

**S-11. Cube's transit skims are averages over a set of alternative routes;
TransCAD's are not.** Cube reports a probability-weighted mean over every
route within roughly ten percent of the best one. TransCAD reports the best
strategy. Where the route set is thin the two agree closely: on the premium
bus path type, which is nearly point-to-point, the converted skim reproduces
the source within a few percent at every trip length. Where many local
routes overlap, the source's average sits well above the best route and the
converted skim reads low, increasingly so on long trips. This is the
largest known difference in the transit level of service, it affects the
local-bus path type most, and no TransCAD setting reproduces the averaging.
It is stated rather than tuned away.

**S-10. The walk access catchment is wider than the source's.** Both
platforms cap access walking at the coded 40 minutes, but Cube additionally
generates only the five nearest access connections per mode, which TransCAD
cannot express. In dense areas the source's effective catchment is much
tighter than 40 minutes. Tightening our cap below the coded value would
trade coverage for fit (at a 10-minute cap, a quarter of observed transit
trips become unservable), so the coded value stands and the difference is
stated.

**Transfer behavior differs in two bounded ways.** The source's transfer cap
adapts per origin-destination pair and its transfer walk legs are
count-limited per stop; TransCAD has a single flat cap and no count limit.
Expect the conversion to connect somewhat more transfer-heavy paths than the
source.

**Fares are correct; the fare comparison inherits the route-set difference.**
The transfer fare table was audited exhaustively against the source: 1,149 of
1,225 mode pairs are priced identically, and the 76 that differ do so by
exactly one cent, on exactly the pairs the source prices free (S-07 below).
A direct full-fare trip is priced exactly. Transferring trips read high
against the source's reported fare by about eleven cents at one transfer,
which is the same route-set averaging as S-11: the source's fare is a
probability-weighted mean over its route set, so it lands between the discrete
fares any single path can pay, and agreement falls from 70% of trips at zero
transfers to 11% at two as the number of routes available to average over
grows.

**S-07. Zero-fare transfer pairs are carried at one cent.** The
transfer-fare mechanism requires a non-negative fare column with at least
one nonzero value; genuinely free transfers are coded at $0.01. The
difference is one cent per affected transfer.

**S-06. A transit mode in the converted model is a Cube mode paired with a
fare system.** Cube declares three transit modes and prices transfers from a
20-by-20 matrix over fare systems; TransCAD prices a transfer from a table
keyed by mode. Three modes cannot carry twenty fare systems, so the converted
model declares one mode per distinct combination that the scenario's own line
file actually uses (20 in 2020, 25 in 2035, 26 in 2050). Every row still
traces back to a coded line, and both dimensions survive. One residual: a
transfer between two routes that share a mode and a fare system is not a mode
change, so the per-transfer charge on that pair may not apply. The source
charges 25 cents for it.

**S-05, S-08.** The walk-link exclusion cannot be made directional (the
source disables one direction of certain links; TransCAD's walk eligibility
is per link), and the source's route-enumeration wait clamps are
deliberately not carried because they do not act on the reported skim
values. Both are detailed in the register.

**S-13. Boardings by mode are reconstructed, and about a fifth of cells
cannot be.** The source reports three boarding counts: total, rail and
commuter. TransCAD's transit skim has no boarding-count variable at all, so
all three are reconstructed after the skim. The total is exact, because a
path with n transfers boarded n plus 1 times, which is the source's own
identity rather than an approximation; it was verified to sum to zero
residual against the skimmed transfer counts. The rail and commuter splits
are certain wherever a group rides all of the in-vehicle time or none of it,
which covers 78.6% and 86.7% of the origin-destination cells respectively.
The remaining cells, where a path mixes the two groups, are left empty rather
than filled by apportioning the total in proportion to time. An apportioned
value would be complete, plausible and indistinguishable from a measured one;
an empty cell says that the value is not known. Coverage is reported to a
dated file on every run, so a partly filled column cannot be read as a full
one.

## The highway network and its skims

**S-15. The source's skim exclusions act on one direction of a link; a
TransCAD link disable acts on both.** A Cube network stores one record per
direction of travel, so a link excluded from the distance skim can be
excluded in one direction and kept in the other. Measured across the three
converted networks, that is the case for 99, 57 and 46 links in 2020, 2035
and 2050. Disabling the whole link would have removed a direction the source
kept. The exclusion is therefore reproduced as a prohibitive per-direction
impedance, with the affected cells zeroed afterwards, which is exactly what
the source's own "no access" setting does. The result is exact; only the
mechanism differs. Any future step that must honor the same exclusion has to
minimize the same field, and that requirement is recorded in the code.

**D-09. 219 links per scenario take a doubled user fee, because a lookup
clamps.** The per-mile user fee is looked up by regional analysis district.
The lookup table codes districts 1 through 99 and specifies no behavior for a
key below the range, so Cube's default applies: the key clamps to the lowest
row rather than returning zero. In every scenario, 219 links carry no district
assignment, and those links therefore receive district 1's fee factor of 2.0
where the script's own comment states the factor defaults to 1. The fee enters
both the skimmed impedance and the reported cost, on those links, in all nine
periods and all three value-of-time classes. Reproduced as an explicit clamp,
because a table join would have returned an empty value and an empty value is
not what the source returns. Correcting it is a data change: either code a
fallback in the lookup, or add a row for district 0.

**S-14 was here and has been withdrawn.** It recorded that the converted
intrazonal distance had no minimum-value floor where the source's has one.
That turned out to be wrong: the platform's intrazonal calculation carries the
option all along. The floor is applied and the diagonal matches the source's
rule exactly. The entry is retained in the register as retired, because a
withdrawn difference is worth as much on the record as a confirmed one.

## The highway assignment

**S-23. The volume-delay function has no TransCAD equivalent, so it was
built.** SACSIM's delay curve is three conical functions selected per link,
each with its own volume-capacity multiplier and its own ceiling, plus an
additive ramp-metering delay with a second conical form and a second ceiling.
No function shipped with TransCAD reproduces it: the closest, the conical
congestion function, takes a single parameter and carries no per-curve
multiplier, no ceiling and no additive term. This was checked by reading the
parameter lists out of the shipped binaries rather than assumed.

Refitting to a standard curve was rejected. It would change every congested
time on every link, and a validation difference could then no longer be
attributed to anything. TransCAD ships a C toolkit for authoring a delay
function, which is the supported answer, and that is what was done.

It is verified in two independent layers. The first evaluates the compiled
function against the deck's own expressions -- parsed out of the master
script rather than retyped, so a mistyped constant on our side would not
cancel -- across 832 combinations of time, capacity, curve and ramp state,
and the two agree exactly. The second loads it into a live TransCAD alongside
two shipped functions as controls and confirms the platform reads its
parameters in the order the model supplies them. A third check, that the
assignment engine itself supplies all five parameters rather than falling
back on defaults for any of them, runs against the loaded network.

**S-25. A link whose capacity computes to zero is carried as infinite
capacity, because that is what the source does with it.** Cube treats a coded
capacity of zero as infinite, so such a link never congests and keeps its
free-flow time at any volume. Four capacity classes carry a zero capacity,
and two of them are ordinary usable links: the park-and-ride dummy link and
the centroid connector, of which the 2035 network has about 5,740 per
direction. Every trip in the model uses two centroid connectors.

The converted delay function must be given a positive capacity, so zero is
carried as a very large one. The substitution is bounded and measured: on the
steepest of the three curves, a link carrying 50,000 vehicles comes out at
1.0000066 times its free-flow time against the source's exact 1.0, which is
seven parts per million at a volume no connector approaches.

This entry previously recorded the opposite treatment -- a nominal capacity of
one vehicle -- on the reasoning that the affected links are unreachable. That
reasoning was wrong, and the first assignment run is what exposed it. It is
recorded here rather than quietly amended because the failure mode is worth
stating: a nominal capacity of one would have returned 505 times free-flow
time on a connector carrying 1,000 vehicles, the assignment would still have
converged, and it would still have reported a healthy convergence gap. The
gap measures whether paths and costs agree with each other, and they would
have agreed perfectly on the wrong number.

**D-19. The unusable-link guard leaves those links open to one assignment
class.** The source assigns every link with zero speed or an unusable capacity
class into all four exclusion groups, which removes it from the drive-alone,
commercial and two-person carpool classes. The three-plus carpool class
excludes no group at all, so the guard does not reach it and those links stay
open to that one class. A guard plainly intended to remove unusable links from
the assignment therefore misses a quarter of it. Reproduced as coded.

**D-22. Switched-off links carry a toll segment id, so the toll optimizer
prices against a 9999-minute travel time.** The optimizer sets each priced
segment's next toll by valuing the time the segment saves against its free
alternative, and it builds both time sums over every link carrying a segment
id, with no other filter. 205 of the 598 tolled links are in the source's
switched-off capacity class, which the network preparation step stamps with a
travel time of 9999 minutes, and all of it enters the sum.

Measured on 2035 in the morning peak: 33 of the 79 segments contain at least
one switched-off tolled link, and the implied toll comes out negative on 33 to
34 of them depending on the pass, the worst at about minus $77,000.

Most of that is harmless. Thirty of the 33 have no usable tolled link at all
-- the priced facility does not exist in that scenario -- so whatever toll is
computed is spread onto links no path can use. Three segments carry both, and
those are mispriced: on the clearest of them, eight usable tolled links whose
real travel time sums to about 2.8 minutes against a free alternative at 5.8
imply a toll near $0.88, and one switched-off link sharing the id drives it to
its coded minimum instead.

Reproduced as coded. The correction is a single condition -- exclude the links
the network preparation step has already marked unusable -- and it changes
nothing on the 46 segments that contain none. It is worth a decision, because
a toll segment id on a switched-off link reads more like a network coding
oversight than an intention, and your own runs carry the same result.

**S-24. Bucket rounding is replaced by per-cell rounding.** The source
averages this iteration's vehicle demand with the previous iteration's, then
integerizes each matrix row in a way that carries the remainder forward from
cell to cell so the row total is preserved exactly. TransCAD has no
row-conserving rounding, so each cell is rounded independently. The whole
construct is a four-decimal quantization either way; the per-cell error is at
most 5e-5 and the per-row error at most about 0.06 trips on a row carrying
thousands.

## The airport model

**D-15. The compatibility matrix segments trips on the wrong entity's
income.** The step that decides how much of each zone's home-based airport
demand each survey record may represent chooses a class from two survey
attributes, income and auto sufficiency. Every other survey reference in the
block is subscripted by the survey record. The income one is not, so the
source supplies the zone number in its place and reads it as a record number.
For a zone numbered below the last survey record that returns some unrelated
respondent's income; above it there is no record at all and the value reads
zero, which falls in the low-income class. The effect is that the income class
is pinned to 1 for most origin zones in the region.

This is the highest-consequence source defect in the model that is not a data
gap, because it changes the class split of every home-based airport trip.
Reproduced exactly. Correcting it is one subscript, and it moves regional
airport totals, so it is a decision rather than a fix.

**D-18. The generalized cost adds a bare 2 where a walk time belongs.** A
weight set to 2 beside the auto-time weight is added on its own rather than
multiplying anything, because the quantity it was meant to weight -- the
origin's terminal time -- is commented out on the same line, and the zonal
file that would have supplied it is commented out fourteen lines above. Every
drive-access utility in the step therefore carries a constant 2 where it
should carry two times a terminal time. Reproduced.

**D-17. The drive-access cost carries the origin's parking charge, not the
lot's.** The same missing-subscript mechanism as D-15. The cost being built is
the cost of driving from an origin to a candidate park-and-ride lot, and its
own guard is written on the lot, so the parking charge in it should be the
lot's. The unsubscripted read supplies the origin's instead. Reproduced.

**D-16. The park-and-ride skim labels the drive-alone toll `audist`.** The
step writes ten named output measures, and the one named for auto distance is
filled from the auto skim's toll core rather than its distance core. The name
is wrong, not the value's provenance: anything downstream reading `audist`
receives a toll. Reproduced, with the label kept as coded.

**S-22. The Fratar's stopping rule does not convert.** The step that balances
the compatibility matrix codes neither an iteration cap nor an error
tolerance, so the source's defaults apply: nine iterations, or a root mean
square error of ten trips against the desired marginals, whichever comes
first. Nine is a low cap, so the iteration limit rather than the tolerance is
the likely stopping condition. TransCAD's equivalent has an iteration count
and a relative convergence and no absolute trips-error criterion. The
iteration cap converts; the stopping rule does not.

**S-28. Seventeen zones ask that Fratar for trips no survey record can
carry.** Seventeen of the 2,156 zones with home-based airport demand have a
compatibility row that is entirely zero, so there is no record their demand
can be allocated to. No balancing method can scale a zero row up to a positive
target, and the two platforms differ in what they do about it: the source
issues a warning and continues, losing those trips, while TransCAD refuses the
procedure outright. The conversion removes those unreachable targets so the
balance can run, which reaches the same outcome the source reaches. It costs
20.3 trips of 22,326, or 0.09%. The cause is D-15 upstream, and correcting
that would close this as a side effect.

## The external and commercial vehicle models

**D-14. An unconnected zone pair looks maximally attractive to the commercial
vehicle model.** The commercial vehicle distribution reads friction factors
from a table keyed 1 to 200 minutes and returns the table's most attractive
value for any time below the range. A zero skim time means "no service"
everywhere else in the model. Here it means "maximally attractive", and unlike
the same hazard in the external model this one is reachable. Reproduced, with
the count of pairs taking each boundary branch logged so the behavior is
preserved without being silent.

**S-20. The gravity model's stopping rule does not convert.** The external
model's distribution codes both an iteration cap and an error tolerance, and
only the cap converts. The tolerance is an absolute root mean square error in
trips against the desired attractions; TransCAD's equivalent offers a relative
convergence instead. The deck raises the iteration cap well above the default
and leaves the error criterion at its default, so the cap is the more likely
binding constraint, but that is an argument rather than a measurement.

## The DaySim interface

**S-18. The skim files exchanged with DaySim are read by row position, not by
zone number.** The exchange format carries a table naming the zone of every
row, and DaySim's reader will use it, but only when the file holds exactly one
such table. TransCAD writes two, one per matrix dimension, so DaySim ignores
them and falls back to treating row N as zone N. The converted export
therefore writes the full set of 2,315 zones in ascending order, which makes
that fallback correct. Exporting only the 2,313 zones DaySim itself models
would have been silently wrong: every row from the first gap onward would hold
the wrong zone, with plausible values throughout. This was verified by writing
probe files whose every cell states its own zone pair and reading them back
through DaySim's own rules; a contiguous set reads correctly and a gapped one
reproduces the off-by-one exactly as predicted. The row order is the contract
between the two models until a future release of either changes it.

**I-14. DaySim ships a TransCAD matrix reader and the conversion does not use
it.** Reading the converted matrices directly, with no intermediate format,
is an option the delivered DaySim offers. It was declined on the reader's own
code rather than by default. That reader addresses a matrix layer by number
where the exchange format addresses it by name, which would mean rewriting
all 1,164 rows of the delivered skim roster; and its zone mapping is commented
out in favor of raw row position, with a note questioning whether the mapping
is needed. SACOG's zone system has gaps, so a direct read would be off by one
from zone 11 and by two from zone 15, silently. The chosen path has neither
problem. If a future DaySim restores the mapping and addresses layers by name,
the intermediate step could be dropped, which would remove 27 file conversions
per feedback iteration.

**D-08. The park-and-ride node file the source writes cannot be read by the
DaySim it feeds, and this one was corrected on purpose.** The network
preparation step writes the file with no header line. Every raw-file reader in
DaySim consumes the first line unconditionally before it starts reading data,
so the source's file silently loses its first park-and-ride lot, and it loses
it quietly because the file is otherwise well formed. On the delivered lot
table that is a ten-space lot. The conversion writes a header line, which is
the smaller of the two possible changes and is what the script's own comment
("for DaySim use") implies was intended. The content of that line is discarded
without inspection, so it carries the names the delivered file already used.
Reproducing the defect faithfully would mean DaySim does not receive one of
the lots it is supposed to choose among.

This raises a question the delivery does not answer, and it is recorded here
rather than resolved: the delivered 2020 run did use park-and-ride, yet the
script as written cannot have produced a file DaySim could import in full.
Either that run's working directory already held a previously converted copy,
in which case the import was skipped, or the file was prepared outside the
script. Neither is in the delivery.

**S-16. The 2020 and 2035 parcel files do not share a column layout, and both
Cube and DaySim read that file by position.** The 2035 and 2050 parcel files
carry 102 columns beginning with the parcel identifier. The delivered 2020
file carries 104: a leading row-number column and a trailing geocoding
precision field. The network preparation step reads column 1 as the parcel
identifier and appends its synthetic park-and-ride parcels against the
102-column layout, so running it against the 2020 file as written would take a
row number for a parcel identifier and misalign every appended value.
DaySim reads the same file positionally as well, so passing the 2020 file
through unchanged would shift its coordinates and zone too.

Because 2020 is the reference scenario, this matters directly. The conversion
reads and writes by column name throughout, and drops the leading row-number
column from the 2020 output. On 2035 and 2050 that reproduces the source
exactly, column for column; on 2020 it produces the only arrangement either
reader can consume. There is no delivered 2020 output to check it against,
which is why it is recorded as a substitution rather than as an exact
reproduction.

## Trip processing and vehicle demand

These items are in the step that reads DaySim's output back into trip
tables and matrices. Three of them affect only files that nothing reads.

**D-10. A trip enters value-of-time class 1 at $7.23 per hour and is then
assigned at $7.25.** The trip classification uses 7.23 as the upper boundary
of the lowest class. The value that class is actually assigned at, set at the
top of the same script, is 7.25. The middle boundary agrees exactly in both
places at 16.85, and 7.23 appears nowhere else in the model or its inputs, so
the two numbers appear to be intended as the same number. A trip valuing time
between 7.23 and 7.25 dollars an hour is placed in the middle class and
assigned as though it valued time at 16.85, an overstatement of about 2.3
times. The window is narrow, so few trips fall in it, but those trips carry a
different toll response for the whole run. The boundary is reproduced as
coded and is exposed as a model parameter, so correcting it is a parameter
change rather than a code change. Before changing it, it is worth confirming
which of the two numbers SACOG intends: 7.23 could be the real percentile
boundary and 7.25 the rounded value used in assignment, in which case the
defect is in the comment and not in the number.

**D-11. The park-and-ride step shifts trip times by three hours, and the
data carries no such offset.** The step converts departure and arrival times
with a three-hour rotation under a comment reading "minutes since start
(3am?)", question mark included in the source. The step that reads the same
two columns a few hundred lines earlier states, correctly, that they are
minutes since midnight. Measured across all 9,467,559 trips in the delivered
file, both columns run 0 to 1439: they are minutes since midnight, and the
rotation is applied to data that does not need it. It displaces the time axis
of the parking-load profile by three hours, and it changes which tours are
treated as crossing the end of the day, which is a different calculation
rather than a different label. It does not change the total or peak load at
any lot. Reproduced as coded. The affected outputs are read by nothing in the
model.

**D-12. The park-and-ride trip file declares a value-of-time column and never
fills it.** The four lines that would have set it are commented out in the
source, and the commented version is itself a placeholder that assigns the
same value in both branches. Cube leaves an unassigned output column empty
rather than zero, so every row of that file carries a blank there. The
conversion does the same. Nothing reads the file; the item is recorded because
the column looks like data and is not.

**D-13. The park-and-ride load calculation carries state between records, and
the state is not tied to a person.** The source charges each departure from a
lot to whichever lot and whichever arrival minute the most recent arrival
record happened to set, with nothing tying the two records to the same
traveler, tour or day. The source's own comment states the assumption: it
presumes the records arrive in chronological sequence and properly matched.
Reproduced exactly, including two details that are easy to miss: the lot and
the start minute are updated under different conditions, so a passenger's
arrival can move the lot without moving the start minute; and a parcel that is
not a lot returns a zero index, which Cube reads and discards, so those
contributions are dropped. Where the file order breaks the assumption, the
per-lot load profile can be attributed to the wrong lot. Lot totals and tour
counts are unaffected. Nothing reads the output. It would matter considerably
if the lot loads were ever used to constrain parking supply.

**S-19. One conversion reading rests on inference rather than on
measurement.** The step that turns per-period trip records into matrices reads
a file holding one row per trip, so many rows land on the same
origin-destination-and-class cell. Bentley's documentation for that read
describes the file layout in full and does not state what happens when a cell
is written twice. The conversion adds, on three pieces of evidence from the
model itself: the file carries a per-trip identifier that the matrix read
deliberately excludes; the summary written immediately afterwards reports the
resulting totals as regional vehicle trips; and replacing rather than adding
would reduce regional auto demand to one trip per cell. This is the only item
in the register whose reading is an argument rather than a measurement, and it
is recorded so that it can be settled: one Cube run of that step, comparing
the matrix total against the sum of the input column, decides it in minutes.

## The transit assignment and the transit reports

**S-32. One four-class transit assignment run becomes four runs, added
together.** The source loads four path classes -- local only, must use light
rail, must use commuter rail, and unrestricted -- in a single public transport
run. TransCAD's pathfinder assignment takes one demand matrix per run, so the
converted model runs each class separately over the same network and sums the
resulting flows and boardings. TransCAD does have a method that takes several
demand matrices at once, and it was rejected deliberately: that method is a
capacity-constrained equilibrium, and the source codes no capacity restraint
at all, so using it would have changed the model rather than the plumbing.
Each class finds its own best path over an uncongested network in both
systems, so the flows add the same way.

**S-29. The transit loading file is written per stop-to-stop segment where
the source writes it per link.** TransCAD reports a route's ridership between
consecutive stops; the source reports it on every link the route uses. The
route-level totals every summary is built from -- boardings, person minutes,
person miles, peak load -- are identical either way, because ridership does
not change between stops and the two ways of cutting the route partition the
same distance and the same time.

Four columns of that file do not carry across. Two of them, `SHORTNAME` and
`LINECODE`, are written empty by the source itself. One, `LONGNAME`, is real
data in the line file that the converted route system does not hold; nothing
reads it, and recovering it means rebuilding the route system. The last five
are the reverse-direction columns, and they are the subject of the next item.

**D-27. The line and station summaries count only one direction of a two-way
transit line.** The source's loading file puts a two-way line's reverse
direction into a separate set of columns on the same row, and the summary step
reads the forward columns and never the reverse ones. Boardings, person
minutes, person miles, revenue hours and peak load on the reverse direction of
every two-way line are therefore absent from both summaries.

Twenty-five of the 2035 network's 376 lines are coded two-way. Measured on the
2035 scenario:

| | daily boardings |
|---|---|
| all routes, all five periods | 309,570 |
| what the line summary reports | 275,724 |
| the reverse direction of the 25 two-way lines, omitted | **33,846** |

**Just under eleven per cent of the region's transit ridership is missing from
the line summary and the station summary.** It is preserved, because
correcting it would make every converted summary differ from the source's for
a reason that could not then be told apart from a conversion error. The fix is
a single change in either system and is written out in the register.

**D-26. The night period is treated as four hours long in the summaries and
nine hours everywhere else.** The source's summary step carries a table of
period durations, and its fifth entry is 4 under a comment reading "8pm-12am".
The night period runs from 8pm to 5am and is nine hours; the five durations
sum to 19 hours rather than 24. The value divides into two reported
quantities, so night revenue hours come out at 44 per cent of their correct
value and a night peak load reads 2.25 times its correct value. Because peak
load is reported as a maximum over the day, an inflated night figure can also
displace a real peak-period maximum and take the reported peak period with it.
Preserved; the fix is one number.

**D-25. The last route in the line summary loses its five period boarding
columns.** The step writes one route at a time and has two places that write a
record: one used for every route but the last, and one used for the last. The
second names five columns that were never declared, so those five values land
nowhere and the last route's period columns come out blank. Its daily total,
written on the line above with a correct name, is right. One route out of 376
is affected, and the row is otherwise complete, which is what makes the blanks
easy to misread as a fact about the route.

**D-24. Airport transit trips are placed in periods that have no transit
service.** The step spreads a daily airport transit matrix across the five
periods in proportion to the auto time-of-day factors, and it correctly tests
which periods actually have a transit path for each origin-destination pair --
but it uses that test only to rescale the shares, never to decide which
periods receive trips. So all five periods are written for every pair,
including periods the test has just shown carry no service, and the daily
total comes out slightly high as a result. Measured on the 2035 scenario:
885 daily airport transit trips become 896 after the spread, about eleven
trips against a regional transit demand of 242,011.

**D-23. Transit trips with no assigned path type are dropped.** The step that
sorts transit trips into periods contains three lines meant to give a trip
with no path type the unrestricted one. Under the source language's own rule
for that construct, those lines write a local variable rather than the output
column, so the correction never reaches the file and the trip is later asked
for a matrix that does not exist. Twenty-one trips of 100,323 in the 2020
reference run; three of 242,011 in 2035. Preserved, and the exact one-line
correction is in the register.

**S-30 and U-18. Three transit assignment reports have no equivalent in their
own form.** The source writes a loaded transit network, a formatted text
report and a line-load text file. TransCAD's assignment produces an aggregate
link-flow table, which carries the loaded network's information, and a run
summary table, which carries more than the text report did -- assigned and
unassigned demand, person miles and person time by class, and maximum
ridership -- and less, in that it has no per-line breakdown. The per-line
figures are not lost: they are the line summary, at a finer grain than the
report gave them.

**S-31. Transit segment distances are measured along the drawn route rather
than from coded link lengths.** The source reports each link's coded distance;
the converted model differences the route's mileposts, which accumulate the
geometry. The two differ wherever a link's coded length differs from its drawn
length, which on this network reaches 76 per cent on an individual link. It
reaches exactly one reported quantity, person-miles in the line summary.
Person-minutes are unaffected, because the segment time comes from the transit
network's own travel time, which is built from the coded distance.

## The daily volume and VMT report

**U-19 and S-33. The daily link report is produced once rather than twice.**
The source's daily volume script writes the same computed link fields both as
a network file and as a table. Only the table is produced. A Cube network file
is a data file a GIS reads; a TransCAD network file is a compiled routing
structure that carries no readable link attributes, so producing one would
give a reader nothing. The table carries the whole of the content, under the
source's own column names.

If SACOG's off-model greenhouse-gas tooling reads that network file directly,
it will need to read the table instead. The columns are the same.

**D-28. A typo in the source's column-exclusion list makes its two daily
outputs differ by one column.** The network output excludes a field name that
does not exist where the table output excludes the shared-ride-2 toll, so that
column survives into one file and not the other. It has no effect here,
because only the table is produced.

**S-34. All three companion scripts are now converted.** Three standalone
scripts ship alongside the main model deck. None of the three is invoked by
the deck itself; they are post-processing run by hand. The daily volume and
VMT script was converted first. The remaining two were converted on
2026-08-28:

- The skim-attachment script re-skims all nine time periods into a nine-core
  skim the model does not otherwise produce, and attaches a time-weighted
  average of those skims to each of the 11.4 million trip records. Verified
  against your own activity model's distances: drive alone 6.02 miles against
  6.00, shared-ride-2 4.55 against 4.55, shared-ride-3 4.47 against 4.47, and
  ride-hailing 2.94 against 2.97. Travel times agree to within one percent.
- The regional indicator script reads that skim, together with the external
  and commercial vehicle matrices, and writes the two zonal indicator tables,
  2,315 zones each.

**These run as an OPT-IN step and are switched off by default.** That
reproduces what they are. Neither is called by the model, and the
skim-attachment script builds a second nine-period network and skim of its
own, on a cost per mile and a value of time that appear nowhere else in the
model. Running that on every pass would add several hours to a ten-hour model
run to produce outputs nothing else reads. Enable the step when the reports
are wanted.

**Two arithmetic faults in the second script are reproduced rather than
corrected**, and both affect its published table only:

- The evening shared-ride external trips keep only the social-recreational
  purpose. The work, personal-business and shopping shares for that period are
  computed and then overwritten, because three of the four lines that should
  accumulate do not. Every external-trip column in the zonal table understates
  evening shared-ride travel as a result. The same fault is present in both
  the 2035 and the 2050 deliveries, so it is in the source rather than in one
  copy of it.
- Off-peak shared-ride external trips are priced on the drive-alone skim,
  where the two peak periods use the average of the shared-ride skims. There
  is a defensible reading of this -- off-peak shared-ride vehicles gain no
  advantage from carpool lanes -- but it is not stated anywhere and the pattern
  breaks in the middle of an expression rather than at a natural boundary.

Correcting either would change a published number on an argument the source
never makes. Both are recorded, and either can be corrected on request.

**Two smaller items, both preserved and both without consequence here.** The
transit trip tables declare an identifier column the trip file cannot fill, so
it is written empty, exactly as the source writes it (I-31). The transit
roll-up declares two route-name columns that neither it nor its input can
fill, so both are blank in the source as well (I-32). A third, path type 2, is
never read out of the transit trip table -- the source addresses four of the
five path types and none of the delivered data uses the fifth (I-30).


## Source behavior investigated and kept as found

**D-06. The run folder ships two TAZ-to-district mappings and only one of
them is read.** The two agree on 142 of 2,315 zones; both are internally sane
and appear to be different vintages of the district system. Only the airport
model reads either of them, and it reads the `.dbf`. Nothing reads the text
file: the VMT report takes its district code from a link attribute, not from a
lookup table.

Recorded here because a reader finding two district files in the run folder
will assume both are inputs, and because it was an audit of lookup coverage
that found the disagreement rather than either step failing -- with the
source's own miss rules, neither could fail. Earlier versions of this document
said the VMT reporting read the second file; that was wrong, and correcting it
is what re-opened D-01 above.

**D-07. A zero or sub-minute travel time gets the maximum friction factor.**
The external, airport and commercial vehicle gravity models read friction
factors keyed 1 to 200 minutes; below-range times return 999999 (the most
attractive value in the table) and above-range times return 0. A zero skim
time means "no service" elsewhere in the model but "maximally attractive"
here. The conversion reproduces the boundary rules exactly and logs how many
zone pairs take each boundary branch, so the behavior is preserved but no
longer silent. D-14 is the same hazard on a path where it is reachable.

**D-01. Six per cent of daily vehicle miles land in the county VMT report
with no county.** The source's daily VMT script maps a link's district code to
a county through six range tests and one single-value test, and leaves
anything outside them labelled `NA`. Measured on the 2035 scenario: 399 of
39,882 link directions fall outside the mapping and carry **4,341,396 daily
vehicle miles, 6.21 per cent of the region's 69,912,127**. Almost all of them
carry a district code of zero, meaning unset rather than out of range, and
they concentrate in centroid connectors and special-purpose link classes. The
source has a line that would have removed those classes from the report and it
is commented out.

Three things would each close it and they are not equivalent: uncomment the
suppressed filter, which also changes every county's total; code the missing
district values on the network, which is the only option that puts the miles
in a real county; or label them explicitly so the report says the miles are
unattributed rather than implying a place. That is a decision, and the
register carries all three.

This item was recorded as retired in earlier versions of this document, on the
grounds that the unmapped district was the external-station one and excluding
gateways is intentional. **That was checked against the wrong file.** The
investigation had enumerated a zone-keyed lookup table, and the script reads a
link attribute and no lookup table at all. Re-measured against the data the
step actually reads, the gap fires on 399 link directions. The external
stations are a separate and much smaller case: 38 link directions, correctly
labelled `External` by the source's seventh test.

**D-02 / I-05. Route-set outputs are omitted.** The source writes four
route enumeration files to a single filename, so at most one survives, and
nothing in the model ever reads them back. The conversion omits the output.

**D-03. The model documentation contradicts itself on transit period 1**
(9:00am boundary in section 3.5.1, 10:00am in 3.6.1). The code uses 9:00.
Flagging for a documentation correction; no model impact.

**D-05. Station walk connectors coded at zero length are never used as
zeros.** Thirteen records in the station link file code a distance of 0.00 and
a further 27 leave the field blank. That looked like a defect and is not: the
step that would apply those lengths is guarded on a positive value, so the
zeros never reach a connector. Investigated and retired.

**S-09. The per-line time factor is applied, and finding that it had been
missed was the single largest correction in the transit conversion.** Cube
scales each line's running time by a factor coded on the line, and the model
codes it on nearly every route, with a service-weighted mean of 1.86. Carrying
it required restructuring the transit mode definition, because the factor is a
property of a line while a link time is a property of a link. With it in
place, the converted transit level of service moved from 0.644 of the observed
reference to 0.851, and the strata that transfer are now essentially exact
(0.911 at one transfer, 0.982 at two, 0.990 at three or more). The residual
concentrates in trips that do not transfer, and it is the route-set averaging
of S-11.

## Inert mechanisms carried as-is

Features present in the source whose delivered inputs make them do nothing.
They are converted or omitted deliberately, not deleted as dead code; the
register records each choice, and every one of them would come alive on a
scenario that codes the corresponding data.

- I-01: a retired external-worker program still ships; the live computation
  is inline and is what was converted.
- I-02: a DaySim controller executable ships and is never invoked.
- I-03: transit modes 14 and 15 are declared and carry no service; there is
  no park-and-ride access to reproduce.
- I-04: the transit chain's loop runs six passes where only five are time
  periods. The sixth carries no modeling content and exists to synchronize
  Cube's distributed processing. The converted loop runs five.
- I-06: two transit links are disabled by blanking a node number; carried
  as disabled.
- I-07: one timed-transfer node exists in no scenario's network; carried,
  generating no rows.
- I-08: five agency customization libraries ship and none is selected.
- I-09: DaySim and Cube walk at different speeds by design; the two numbers
  never interact.
- I-10: one pathfinder walk-weight setting is accepted and reported back by
  the platform and has no effect on the skim; measured at three different
  values, which produced identical results. All of the model's walk weighting
  reaches the skim through the mode table instead, at the value the source
  codes.
- I-11: an all-lane tolling switch is hard-coded off, so the branch that
  substitutes a toll segment's length for its general-purpose twin never runs.
- I-12: all four reversible-lane columns of the toll table are zero on every
  one of its 711 rows, in both delivered scenarios. The auxiliary-lane columns
  are coded and do apply. The whole mechanism is converted, since the
  difference is in the data.
- I-13: the three-plus carpool toll columns are zero on every row, so every
  priced facility in the model is free to those vehicles in every period. An
  assignment class reading that column receives zeros, which is correct.
- I-14: DaySim's direct matrix reader is declined; see the DaySim interface
  section above.
- I-15: a shadow-price restore that applies only when households are sampled
  below 100 percent, which the delivered feedback loop never does.
- I-16: the shadow-price seed file; see the delivered-data section above.
- I-17: a toll class variable in the vehicle-trip step is set once and read
  nowhere, and the branch that would derive it from the path type is commented
  out. A second commented branch beside it would restrict vehicle trips to
  drivers only and would change every occupancy factor if it were enabled.
  Both are carried as comments.
- I-18: the step that builds the trip table substitutes the household sampling
  rate for DaySim's own trip expansion factor. Both are 1 throughout the
  delivered model, so nothing changes; the two would disagree in a scenario
  that sampled below 100 percent, and the park-and-ride step reads the file's
  value rather than substituting.
- I-19: the workers-and-students step searches the person file for a column
  name that file does not use, and never uses the value it fails to find.
- I-20: the three autonomous-vehicle branches of the ride-hailing split never
  run on the 2020 scenario, which codes no autonomous fleet. All six branches
  are carried for the horizon years.
- I-21: six accumulators in the external model are zeroed in a block that
  already zeroes them; the redundant initialisation is omitted.
- I-22: the external model writes an IX/XI text matrix whose own comment says
  it is for DaySim, and nothing reads it -- not this deck, not either
  auxiliary script, not either delivered DaySim configuration.
- I-23: a rescale in the gravity impedance that converts a terminal time from
  hundredths of a minute to whole minutes fires only above a threshold no
  delivered value reaches.
- I-24: two token network runs exist only to recover a zone count the
  converted model already has; both convert to nothing.
- I-25: the park-and-ride capacity constraint is switched off in both places
  that use it, each carrying a flat weight with the varying expression
  commented out. Carried as a weight rather than dropped, so restoring the
  constraint is a one-macro change.
- I-26: six quantities computed in the airport model are never read, including
  a cost per minute that is superseded twelve lines later and a best-path
  generalized cost that the output declaration excludes. Three of the six are
  carried anyway, because each could become live from a one-line edit and
  their absence would read as a conversion omission.
- I-27: the two shared-ride cost divisors are set to 1.00, and the deck states
  the reason (shared-ride trips are now placed in higher value-of-time bins
  instead). Carried as divisors of 1 rather than dropped.
- I-28: a constant is written into the bike link table and read by nothing.
- I-29: a per-run DaySim log copy never fires, because the delivered engine
  timestamps its own log rather than overwriting the name the copy expects.
- I-30: the transit demand step addresses four of DaySim's five transit path
  types and never the fifth, so a trip carrying it would be dropped. None of
  the delivered data uses it: the 2020 reference run's transit trips carry
  path types 3, 4, 5 and 0 and nothing else.
- I-31: the five period transit trip tables declare an identifier column that
  is assigned nowhere and does not exist in their input, so the source writes
  it empty on every row. The sixth table declares a column that DOES exist and
  is populated.
- I-32: the transit roll-up declares two route-name columns, `SHORTNAME` and
  `LINECODE`, that neither it nor its input can fill, so the source writes
  both empty on all 33,025 rows. Their absence from the converted file
  therefore costs nothing; a third name column, `LONGNAME`, is a real omission
  and is S-29.

## The line-by-line review of the converted code, and what it found

Every one of the fifteen converted code files was read against its source
block, formula by formula, in a dedicated review pass. Fifteen reviews, one per
file, each starting from the source rather than from the converted code.

The pass found **eight defects in the CONVERSION** -- errors introduced by the
translation, as distinct from source behavior preserved on purpose. Six are
corrected. Two remain open and are the first work of the next session; they are
described below because they affect results.

This section exists because a reader is entitled to know that the check
happened, what it cost, and what it did not reach.

### Corrected

**The bike and walk skims were wrong on 1.1 per cent of zone pairs, and four
of the affected values are inputs to the travel model.** The step that blanks
unreachable pairs applied its test to the first of six matrices and then, on
every later matrix, tested a value it had already blanked. Five of the six were
therefore never blanked. On 59,976 pairs the model was handed exposure
distances describing a bike route that does not exist, alongside a zero
distance for the same pair. Twelve zones' intrazonal walk distance was derived
from one of those non-existent routes.

**The transit composite cost was delivered in dollars where the source
produces minutes**, a tenth of its correct magnitude, and the airport model
applied a per-minute coefficient to it. That made transit far too attractive in
the airport mode choice. Confirmed by regression against the delivered skim,
which reproduced the relationship exactly.

**Airport park-and-ride vehicle trips were built from the wrong two mode
probabilities** for every travelling party above one person. The terms were
read one position low, so walk-access transit trips -- which put no vehicle at
a park-and-ride lot -- were being converted into vehicles. The single-traveller
case was correct, which is why the block read as correct.

**The external model's attraction size terms each collapsed to a single
rate** of the eleven, four and twelve the source sums. This changed how
external trips distribute, though not their totals.

**Two reporting errors**: the station summary counted a class of transfer the
source's own accumulation cannot contain, overstating transfer boardings by 17
per cent at light-rail stations; and the line summary reported an invalid peak
period on five of 376 routes.

### The last two, both in the highway assignment, fixed 2026-08-23

**The delay function received the disabled-link marker where the source
recomputes a real free-flow time.** The source recalculates free-flow time from
distance and speed on every link during assignment; the conversion fed it a
stored field carrying a 9999-minute marker on links the model treats as
disabled. Measured on the 2035 network: 6,480 link-directions, of which 3,837
are in no source exclusion group and are open to every vehicle class. The
source routes traffic on those links with a free-flow time of about nine
minutes; the conversion was effectively removing them.

The source holds both quantities at the same time on the same link -- a
9999-minute stored time AND a recomputed free-flow time -- and the conversion
had one field where the source has two. The fix adds the second field rather
than correcting the first, because the 9999 is faithful where it is used: it is
what the skim is meant to see. Verified on a rebuilt 2035 network, the new
field carries a real time on all 6,480 and a median of 8.72 minutes on the
directions that had been sentinelled.

**What it cost, now that the model has been re-run with the fix in: almost
nothing.** Of the 6,480 restored link-directions, 51 carry any traffic in any
of the nine periods, and they account for 2,836 daily vehicle miles out of
73.5 million -- four thousandths of one per cent. The reason is in the source's
own description of those capacity classes: walk, bike only, switched-off,
transit only. A bike-only link averaging nearly nine minutes end to end is
rarely on a competitive driving route. The correction stands on being faithful
to the source rather than on the size of what it changed, and the earlier
description of it in this document overstated the consequence. One caveat: the
restored links are uncapacitated, so their share should be expected to rise as
the network becomes more congested across the feedback iterations.

**The auto operating cost was stored in a single field for all nine time
periods**, so the assignment read whichever period was computed last, and six
of the nine assigned on a money term $0.008 per mile short. The field is now
stored per period, as the toll fields already were. The period-varying term is
the regional user fee, not the auto cost per mile, which is one value for the
whole run.

**Both fixes require a full re-run of the model, which is under way.** No
assignment result produced before 2026-08-23 reflects them.

### What the review says about the documentation

Eleven of the twenty-nine lesser findings were the project's own defect
register being wrong about the code rather than the code being wrong. One case
is worth stating plainly: the register asserted that the bike skim blanked all
six matrices correctly. It did not, and anyone auditing the conversion by
reading the register would have confirmed the defect as correct behavior.

The register is now corrected on every point the review raised. The general
lesson has been recorded with it: a register entry marked retired records that
a fix was made, not that it was made everywhere, and one such entry had been
carrying a claim about a file that was never corrected.


## Register statistics

**106 items: 38 source defects, 36 conversion substitutions, 32 inert
mechanisms.** All fifteen model code files are written and all fifteen have
been reviewed line by line against their source.

Twelve items were added on 2026-08-23, ten by that review and two while the
last of its findings were being fixed.
**Eight of them are defects in the CONVERSION rather than in the source** --
the first such entries this register carries. **All eight are now fixed**, six
on the day they were found and the two assignment defects on 2026-08-23. The register keeps them alongside the source defects because the
question a reader asks of any difference is the same one either way: where does
it come from, what does it cost, and what would close it.

Of the 38 defect entries, twenty-three are source behavior reproduced in
converted code, three were retired after investigation, one is pending, two are
formally open source questions, and **nine are conversion defects found by the
line-by-line review and fixed**, all on 2026-08-23.

**One item moved out of "retired" and back into "reproduced" on 2026-08-23**:
D-01, the county VMT mapping, whose retirement had been argued against a file
the step in question does not read. Re-measured against the data the step
actually reads, the gap fires on 6.21 per cent of daily vehicle miles. A
retirement is a claim like any other and is re-checked when its evidence
moves.

Of the 36 substitutions, seventeen are reproduced in converted code, five were
accepted as the shape the target platform imposes, six were decided and
closed, one was fixed and validated, one was narrowed, one was retired, one is
pending its module, and three are open.

**Two substitutions were added on 2026-08-23**, both recording choices the
review found argued in the code and nowhere in the register. Neither is a new
behavior; both are existing behavior that had not been written down where a
reader would look for it. The first is the equilibrium algorithm: the source
uses Frank-Wolfe and the conversion uses its conjugate variant, which solves
the same problem to the same convergence tolerance but does not have to
reproduce individual link volumes, because equilibrium volumes are not unique
where equal-cost parallel paths exist. **Compare regional and corridor totals,
not single links.** The second is that the class exclusions operate on links
rather than on directions of travel, so a link excluded in one direction is
excluded in both: fifty-nine link records of 17,735, and the conservative
direction of the error.

**Priority 1 items, meaning they can move regional totals**, are seven:

| | |
|---|---|
| D-15 | the airport income subscript |
| S-11 | the transit route-set averaging difference |
| S-16 | the parcel file column layout |
| S-18 | the skim row order at the DaySim interface |
| S-21 | the three missing 2020 input tables |
| S-23 | the volume-delay function, built as a plugin and verified |
| S-25 | zero capacity carried as infinite |

S-09 was priority 1 and is resolved, implemented and validated.

**No items are left for you to decide.** S-26 (the 2020 auto cost per mile)
was accepted on 2026-08-28 and S-34 is closed, all three companion scripts
converted. What remains open is not a decision but a data gap: the parcel
buffering tool described under S-38, and the two questions that need a Cube
run to settle.

**S-21 was decided on 2026-08-24: the 2020 scenario borrows the 2035 gateway
and through-trip tables.** Those two tables have no 2020 version anywhere in
the delivery and cannot be derived from anything in it, and without them the
base year cannot run its external trip model, its airport model, its auxiliary
demand, or its highway assignment -- which are the only route to the three
figures the model documentation publishes for 2020 (regional vehicle miles
travelled, the link validation statistics, and transit boardings by service
type). Borrowing them is not free: gateway tables are demand, and demand grows.
Measured on the two years the delivery does contain, the 2035 table is about
4.6 per cent high for person trips crossing the boundary and about 20 to 26 per
cent high for trips passing through the region. Because those are long trips,
the effect concentrates in vehicle miles travelled, estimated at one to two per
cent of the regional total. **Every 2020 figure this conversion reports will
carry that statement.** The alternative was to report nothing external at all.

The same decision covered the 2020 toll rates, which were also absent. That one
carries no growth bias: all three delivered networks price the same 79 toll
segments on the same 598 links, so the 2020 network is fully tolled
infrastructure that arrived without its rate table, and borrowing the rates
prices something that is already there. It is not free either -- the toll
optimisation loop starts from the delivered rates and adjusts them over five
passes, so a rate that was right for 2035 and wrong for 2020 carries into the
volumes on those 598 links. Unlike the gateway tables there is no second year
to measure that against, because a change in toll rates between two years is a
policy decision rather than a trend.

**Two need a run of the source model to settle**, not a decision: D-04 (the
duplicated station connector length) and D-29 (whether the source's transit
roll-up reads a column that exists, which decides whether this conversion has
silently corrected a source defect in the night period's transit summaries).

D-37 and D-38, the two assignment defects described above, were fixed on
2026-08-23 and are no longer open.

**Two items rest on argument rather than measurement**, and both say so:
S-19, whose per-record matrix read is inferred from three pieces of internal
evidence, and S-20, whose stopping-rule analysis assumes the iteration cap
binds before the error tolerance.

One class of register entry is deliberately not listed in this document,
because it does not describe model behavior: S-03 records a platform-level
misdiagnosis during development and the operating rule that came out of it. It
remains in `DEFECT_REGISTER.md`. Deliberate conversion changes that cannot
alter a number -- output formats, file organisation, mechanisms with no
numeric consequence -- are recorded separately in `UPGRADES.md` and are not
repeated here.
