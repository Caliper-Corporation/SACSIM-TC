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

## Decisions forced by gaps in the delivered data

**S-01. The 2020 scenario has no station link file and no PT support files.**
None exists in the delivery. Both were borrowed from 2035, which is
byte-identical to 2050 for these files, filtered to records whose endpoints
already exist in the 2020 network. The filter admits no 2035-only stations.
The light rail alignment file is identical between years, so the borrowed
records describe infrastructure that existed in 2020.

**S-04. Transit link times stand at free-flow.** The five congested
assignment networks the source reads for transit link times are absent from
the delivery. Free-flow is exact under no congestion, and scoring against
the DaySim reference showed the transit time gap flat across all five time
periods, so this substitution is not driving any observed difference. It
closes on its own when the converted highway assignment produces the
equivalent networks.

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

**Transfer behavior differs in three bounded ways.** The source's transfer
cap adapts per origin-destination pair and its transfer walk legs are
count-limited per stop; TransCAD has a single flat cap and no count limit
(register: D4 structural gaps). Expect the conversion to connect somewhat
more transfer-heavy paths than the source. And transfer fares are keyed by
mode change rather than by boarding (S-06), which on full-fare riders
leaves direct trips priced exactly and overcharges transferring trips by
about eleven cents at the median; the boarding fare itself matches the
source to the cent.

**S-07. Zero-fare transfer pairs are carried at one cent.** The
transfer-fare mechanism requires a non-negative fare column with at least
one nonzero value; genuinely free transfers are coded at $0.01. The
difference is one cent per affected transfer.

**S-05, S-08.** The walk-link exclusion cannot be made directional (the
source disables one direction of certain links; TransCAD's walk eligibility
is per link), and the source's route-enumeration wait clamps are
deliberately not carried because they do not act on the reported skim
values. Both are detailed in the register.

## Source behavior investigated and kept as found

**D-01. County VMT summaries silently drop external stations.** The
source's county mapping leaves the external-station district unmapped.
Investigation showed this is intentional (gateways belong to no county), so
the conversion reproduces the mapping exactly, gaps included.

**D-02 / I-05. Route-set outputs are omitted.** The source writes four
route enumeration files to a single filename, so at most one survives, and
nothing in the model ever reads them back. The conversion omits the output.

**D-03. The model documentation contradicts itself on transit period 1**
(9:00am boundary in section 3.5.1, 10:00am in 3.6.1). The code uses 9:00.
Flagging for a documentation correction; no model impact.

## Inert mechanisms carried as-is

Features present in the source whose delivered inputs make them do nothing.
They are converted or omitted deliberately, not deleted as dead code; the
register records each choice.

- I-01: a retired external-worker program still ships; the live computation
  is inline and is what was converted.
- I-02: a DaySim controller executable ships and is never invoked.
- I-03: transit modes 14 and 15 are declared and carry no service; there is
  no park-and-ride access to reproduce.
- I-04: the master script's sixth feedback pass is a cluster artifact.
- I-06: two transit links are disabled by blanking a node number; carried
  as disabled.
- I-07: one timed-transfer node exists in no scenario's network; carried,
  generating no rows.
- I-08: five agency customization libraries ship and none is selected.
- I-09: DaySim and Cube walk at different speeds by design; the two numbers
  never interact.

## Register statistics

26 items: 5 source defects (4 retired after investigation, 1 open), 11
conversion substitutions, 10 inert mechanisms. Priority 1 items: S-09 (the
per-line time factor mechanism, implemented and validated) and S-11 (the
route-set averaging difference above). The open item is D-04.
