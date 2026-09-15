# Data provenance screen -- R1.4

Every delivered data file classified as **genuine model input**,
**prototype output**, or **reference output**. The conversion converts
only the first class. The conversion skill flags this exact trap: a file
sitting in an inputs folder is not necessarily an input, and converting a
prior run's saved output is wasted work.

Method: for each candidate, check whether the Cube master script ever
names it. `grep -ic` against `RUN_sacsim23_2035_AO181_pricing.s`.

---

## Prototype output -- DO NOT CONVERT

`from_client\SACSIM net\SkimmingAndAssignment\` is roughly 7 GB and is
almost entirely output from the earlier TransCAD prototype
(`process_sacog.rsc`, assessed in `PRIOR_WORK_ASSESSMENT.md`).

**The Cube model references none of it.** Reference counts in the master
script: `ODTrips` 0, `sacog_DA*` 0, `sacog_S2*` 0, `sacog_S3*` 0,
`sacog_flow*` 0, `LinkID` 0, `acname` 0, `_trip_sorted` 0.

| File(s) | Size | What it is |
|---|---|---|
| `sacog_{DA,S2,S3}{1,2,3}.mtx`, `sacog_{DA,S2,S3}_VOT{1,2,3}.mtx` | 18 files, ~1.3 GB | Prototype auto skims, 3 modes x 3 VOT, written twice under two naming schemes |
| `ODTrips.mtx` | 83 MB | Prototype demand matrix assembled from DaySim trips |
| `sacog_flow_<per>.bin`, `sacog_flow_<per>_iter.bin` | 18 files | Prototype assignment flow tables and iteration logs |
| `_trip.bin`, `_trip_sorted.bin`, `_trip.txt` | ~5.6 GB | DaySim trip file converted to TransCAD FFB and sorted |
| `sacsim_2020.net` | 6.2 MB | Prototype TransCAD **routing** network, built by `Network.Create`. Not a Cube file despite the `.net` extension |
| `LinkID.bin`, `acname.bin`, `tp.bin` | small | Prototype lookup tables |
| `~ffb1.bin` | | TransCAD scratch |

**One exception worth keeping.** `capclass.bin` is a genuine lookup table
the prototype joined to get capacity per capacity class. The Cube source
supplies the same values inline via `SPDCAP CAPACITY[...]` statements, so
the table is not needed as an input, but it is a useful cross-check when
converting the capacity logic. Verify it against the `SPDCAP` values
rather than trusting it.

## Reference output -- compare against, do not convert

| File(s) | Size | Notes |
|---|---|---|
| `DaySim Outs\_household.tsv` | 62 MB | 910,298 records, **exactly matching `2020_raw_household.txt`** |
| `DaySim Outs\_person.tsv`, `_person_day.tsv`, `_tour.tsv`, `_trip.tsv` | ~1.9 GB | The 2020 DaySim run output set |
| `DaySim Outs\_trip.bin`, `_trip.DCB` | 1.77 GB | Prototype FFB conversion of the above, not client data |

This is the Phase 7 reference. See ROADMAP Phase 7 for why it is a strong
target despite being a microsimulation output.

## Genuine model input

### Shared across scenarios

`RAD_UserFee.csv`, `TAZ21.dbf`, `TAZ21RAD07.txt`, `sacsim_roster_mat.csv`,
`transit_lanes.csv`, and the whole `input\` set (`PTsystem.txt`,
`PTfactor.*.txt` x4, `PTfare.txt`, `airportsurvey.dbf`,
`todfactors*.txt`, `sacfftpp.txt`, `PTfare_old.txt`).

`tolls.csv` sits in the run folder alongside these but **differs between
2035 and 2050**, so treat it as scenario-specific, not shared.

**What is actually STAGED out of that set, corrected 2026-08-16 by the R2.5
registry audit** (`validation/audit_args_registry.py`). The first staging
pass copied only `sacfftpp.txt` and `airportsurvey.dbf` from `input\`,
because dataprep reads the rest straight from the delivery through
`scenarios.py` and so nothing complained. But the CONVERTED MODEL reaches
them by `Args`, and a Phase 2 step reading `Args.PTSystem` would have found
nothing and reported nothing. Now staged as well:

`PTsystem.txt`, `PTfactor.txt`, `PTfactor.onlyloc.txt`,
`PTfactor.mustlrt.txt`, `PTfactor.mustcom.txt`, `PTfare.txt`,
`todfactors.txt`; plus `sacog_roster.combinations.csv` and `p_r_Nodes.dat`
from `daysim\`.

**`PTfare_old.txt` is deliberately NOT staged.** It is the superseded fare
year that `live_lines` exists to skip, and putting it in the input tree
invites a future reader to open it. It stays in the delivery.

### Per-scenario transit source files

Staged to `<scen>\input\transit\source\` under neutral names, with the paths
taken from `dataprep/scenarios.py` so there is ONE definition of where each
scenario's deck lives:

| staged as | source |
|---|---|
| `tranline.lin` | `<Y>_tranline.lin` |
| `transit_links.csv` | `<Y>_transit_links.csv` |
| `station_links.csv` | `<Y>_station_links.csv` -- **2020 has its own since 2026-09-08, S-01 CLOSED** |
| `PNR.dbf` | `<Y>_PNR.dbf` |

Also per scenario: `ixxi.dbf` and `thru.dbf` into `tables\`, and
`raw_parcel_pnr.dat` into `daysim\`. **2020 now has its own `ixxi.dbf` and
`thru.dbf` too (S-21 CLOSED, 2026-09-08)**. `raw_parcel_pnr.dat` is not
staged for 2020 and this is not a gap: it is S-17's bootstrap, needed only
to exercise the DaySim seam before `Initialization.rsc` has run, and
`base_2020` already runs its full pipeline end to end without it. The
2026-09-08 delivery does include a `daysim\raw_parcel_pnr.dat` for 2020, and
it is byte-identical to 2035's -- confirming it is the same engine-folder
boilerplate S-27 found for `worker_ixxifractions.dat`, not 2020-specific
data.

**Correction, 2026-08-15.** The two DaySim `config.sacsim.*.properties` files
were listed here as shared and are NOT: `tables1_stage_inputs.py`'s own
2035-against-2050 byte check caught it. They differ in exactly three lines,
all of them input PATHS (`RawParcelPath`, `RawHouseholdPath`,
`RawPersonPath`), with every behavioural parameter byte-identical. Treat them
as per-scenario. The identical behavioural half is what makes
`validation/ref_walk_term.py` sound: it reads its walk-speed and availability
constants from the 2035 file and applies them to the 2020 reference run.
2020 has no properties file anywhere in the delivery and borrows 2035's,
the same class of substitution as S-01.

### Per scenario

| Input | 2020 | 2035 | 2050 |
|---|---|---|---|
| `<Y>_base.net` highway network | yes | yes | yes |
| `<Y>_raw_parcel` | yes (`.csv`) | yes (`.txt`) | yes |
| `<Y>_raw_household.txt` | yes | yes | yes |
| `<Y>_raw_person.txt` | yes | yes | yes |
| `<Y>_tranline.lin` | yes | yes | yes |
| `<Y>_transit_links.csv` | yes | yes | yes |
| `<Y>_PNR.dbf` | yes | yes | yes |
| `<Y>_station_links.csv` | **yes, since 2026-09-08** | yes | yes |
| `<Y>_ixxi.dbf` | **yes, since 2026-09-08** | yes | yes |
| `<Y>_thru.dbf` | **yes, since 2026-09-08** | yes | yes |
| `tolls.csv` | **yes, since 2026-09-08** | yes | yes |

## The 2020 package WAS incomplete, and this section is history

**RESOLVED 2026-09-15.** All four scenario inputs below arrived in
`SACSIM23.00.01.beta.02_2020.zip` (files dated 2026-09-08). Each was
confirmed by byte comparison to differ from the 2035 file that had stood in
for it, so this is real 2020 data. The table records what the gap cost
while it stood, since the bias it introduced is still what every `base_2020`
number on record before this date carries.

| Was missing | Consumed by | Effect of absence | Resolution while it stood |
|---|---|---|---|
| `2020_station_links.csv` | TransitSkimming, TransitAssignment | **Walk access to light rail and other exclusive-ROW stops.** Without it, transit skims lose station access and transit levels of service are wrong | **BORROWED from 2035**, filtered to endpoints that exist -- 480 of 532 records. S-01, CLOSED |
| `2020_ixxi.dbf` | ExternalModel, AirportModel, AuxiliaryDemand | The external trip model cannot run, and DaySim will not START -- `ImportIxxi` is unconditional | **BORROWED from 2035** by owner decision 2026-08-24. Overstated a 2020 gateway by about 4.6% on person trips. S-21, CLOSED |
| `2020_thru.dbf` | AuxiliaryDemand | Through (X-X) trips absent from assignment | **BORROWED from 2035**, same decision. Overstated by about 20% on autos and 26% on trucks -- the largest bias of the three. S-21, CLOSED |
| `tolls.csv` for 2020 | Initialization, HighwayAssignment | Toll network undefined on 598 links that ARE coded in the 2020 network | **BORROWED from 2035**, same decision. 711 rows, identical to 2035. No growth bias -- it prices infrastructure that is present -- but the optimizer starts from these rates. S-21, CLOSED |

**A `base_2020` re-run on the real tables is owed and not yet done.**

**Consequence for Phase 3 (the DaySim seam proof).** The seam still
works: network, parcels, households and persons are all present, so we
can produce skims, run DaySim, and compare against `DaySim Outs`. But
**transit skims will differ from the ones that produced the reference**,
because station access is missing. So the comparison is clean for auto
trips and contaminated for transit trips. Say so when reporting Phase 3
results rather than treating a transit mismatch as a conversion error.

**Consequence for Phase 7 (full run).** A complete 2020 run is not
possible from the delivery as given.

Options, in order of preference:

1. **Borrow the 2035 files.** Station locations are built infrastructure
   and change slowly, so `2035_station_links.csv` may reference nodes
   that exist in the 2020 network. Testable: once the 2020 network is in
   TransCAD (R2.1), check what fraction of the 2035 station-link nodes
   are present. If coverage is high, use it and register the
   substitution. External and thru matrices are forecast-year specific
   and borrowing them introduces more error, but their absence is total.
2. **Validate the seam on 2020, the full run on 2035.** Accept that the
   full 2035 run has no external reference at all, which the no-more-data
   decision already established for volumes and skims.
3. Reconstruct `station_links` from the network by finding walk
   connections to LRT stop nodes. Rebuilding an input we were given for
   other years is a poor trade, and it makes the comparison test our
   reconstruction rather than the conversion.

**This was decision D6.** Option 1 was taken for station links on
2026-08-12, with the node-coverage check as the deciding evidence (S-01).

**Option 1 was ALSO taken for external and thru, by the owner on 2026-08-24**,
reversing the recommendation above. What changed is not the error -- it is
measured, and this document's "borrowing them introduces more error" is
correct -- but what the alternative costs. Chapter 11 of the model
documentation publishes SACSIM's own 2020 regional VMT, link validation
statistics and transit boardings; all three need the 2020 assignment, the
assignment needs these tables, and without them the conversion has no external
comparison at all. The bias is quantified in S-21 from the 2035-to-2050 growth
the delivery does contain, and it is stated wherever a 2020 number is reported.

**Superseded 2026-09-15.** SACOG delivered real 2020 versions of all four
files this section discusses. The borrow, and the measured bias it carried,
is history rather than the present state of the model; see the resolved
section above.

## Loose ends

- `SACSIM net\inputs\2020_PNR.dbf` and `PNR_2020.dbf` are **different
  files**, not duplicates (different MD5). Determine which the model
  wants. The Cube script reads `?_pnr.dbf`, which resolves to
  `2020_pnr.dbf`, so `2020_PNR.dbf` is the match and `PNR_2020.dbf` is
  probably a stale variant.
- `2020_tranline.lin` (6,304 lines) and `2020_tranlinesmall.lin` (6,183
  lines) are two transit decks. The script reads `?_tranline.lin`, so the
  full one is the input. Confirm the "small" deck is not the one the
  reference run used, since a 121-line difference is a real service
  difference.
- `SacramentoHere\` is HERE street data, 319 MB, with no reference anywhere
  in the Cube model. **CORRECTED 2026-08-26. It was listed here as "probably
  supplied for map background or a geocoding exercise. Ignore unless a display
  need appears." That was wrong, and the reason it was wrong is worth keeping:
  it is not an input to the MODEL, it is an input to the TOOL THAT BUILDS THE
  MODEL'S INPUTS.**

  Columns 25-102 of the parcel file -- buffered land use, distance to transit
  by mode, and 24 circuity factors, 77% of a 465 MB file -- are produced by
  `DaySimParcelBufferingV3.exe`, which runs before the model and is not in the
  delivery (S-38). Documentation section 4.6.2 says that tool consumes a
  walkable street network with intersection valence, and this is the only
  all-streets network delivered. The SACSIM highway network is a model network
  of about 2,300 zones and cannot supply quarter-mile intersection density.

  Whether it is the same network SACOG buffered against is NOT established,
  and is not worth establishing while the tool is missing. Still not a model
  input. No longer "ignore".

  The general lesson, since a second file could sit here for the same reason:
  **"unreferenced by the Cube deck" is not the same as "not needed to build
  this model's inputs."** A delivered file with no reference deserves the
  question "what upstream step would consume this" before it is dismissed.
- The 2020 parcel file is `.csv` while 2035 and 2050 use `.txt`. Same
  content type; the DaySim config sets `RawParcelDelimiter=44` (comma)
  regardless, so the extension is cosmetic.
