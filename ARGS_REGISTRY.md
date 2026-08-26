# Args Registry -- SACSIM23 TransCAD conversion

**This is the single source of truth for every `Args.X` parameter name.**
Phase 2 must use these names exactly. If a file needs an Args not listed
here, add an `// UNLISTED ARGS:` comment at the end of that file and
raise it. Do NOT invent a name and use it.

Built in R1.2 from `analysis\BLOCK_MAP.md`, which lists the `FILEI` and
`FILEO` of all 64 `RUN PGM` blocks, plus the `*copy` shell operations the
block parser cannot see (see "Files created by shell copy" below).

Naming follows the gisdk skill's `references/modeling/standard_args.md`:
CamelCase, no spaces. `Args.[Model Folder]` and `Args.[Base Folder]` keep
their framework-reserved bracketed spelling; nothing else does.

---

## Conventions

### No master tier

SACSIM ships as self-contained scenario folders, and R0.1 proved the two
delivered scenarios differ only in data plus one constant. So the model
uses the **two-tier** collapse of the standard three-tier scheme:
scenario `input` is never written during a run, and the run copies to
`output` and mutates only there. There is no regionwide master.

Bare names (`Args.Links`, `Args.Routes`, `Args.TAZs`) are the **output
working copies**. `Input*` names are read only by the run-start copy step.

### Period and class families

Cube parameterizes filenames by substituting loop variables. The
converted model declares each member explicitly and accesses them
dynamically in loops with `Args.(name)`, the same pattern the delivered
prototype used for field names (`jv.("AB_" + per + "_Capacity")`).

| Family | Members | Count |
|---|---|---|
| `Args.periods` | `h07 h08 h09 md5 h15 h16 h17 ev2 n11` | 9 |
| `Args.transitPeriods` | `am4 md6 pm3 ev2 ni9` | 5 |
| the VOT classes | `1 2 3` | 3, and the count is `Args.TollClasses` |
| `Args.transitClasses` | `OnlyLoc MustRail MustComm All` | 4 |

Suffix convention for declared names: period code in Pascal case
(`H07`, `Md5`, `Am4`), VOT class as `V1` `V2` `V3`. So
`Args.HwySkimH07V2` is the 7am, medium-VOT auto skim, and
`Args.TranSkimAm4MustRail` is the AM must-rail transit skim.

**Never merge names that differ only by a period, VOT or class suffix.**
They are distinct parameters even where their current values coincide.

### The year prefix

Cube's `?` resolves the scenario year from the catalog, so `?_base.net`
is `2035_base.net` in the 2035 run. In the converted model the year is
`Args.ScenarioYear` and the files live under `Args.InputFolder`; the
prefix disappears rather than being reproduced as string surgery.

---

## Global parameters

```
Args.[Base Folder]      Folder   %Model Folder%                    (reserved spelling)
Args.ScenariosFolder    Folder   %Base Folder%\scenarios
Args.ScenarioFolder     Folder   %ScenariosFolder%\<name>
Args.ParametersFolder   Folder   %Base Folder%\parameters -- THE ESTIMATED TIER.
                                 Nine files that must not vary by scenario. No
                                 scenario token appears in this path, which is
                                 the point: a scenario overlay cannot repoint
                                 something whose path has no scenario in it
                                 without editing .parameters, and that edit
                                 shows up in a diff. See "The four tiers" below
Args.InputFolder        Folder   %ScenarioFolder%\input
Args.OutputFolder       Folder   %ScenarioFolder%\output
Args.NetworkFolder      Folder   %OutputFolder%\networks
Args.SkimFolder         Folder   %OutputFolder%\skims
Args.DemandFolder       Folder   %OutputFolder%\demand
Args.SummaryFolder      Folder   %OutputFolder%\_summaries
Args.DaySimFolder       Folder   %Base Folder%\daysim -- the model's DaySim HOME:
                                 software\, coefficients\, sacog_taz_indexes.dat,
                                 sacog_roster.combinations.csv. Staged out of the
                                 delivery once by dataprep\daysim1_stage_engine.py,
                                 and gitignored (ROADMAP D3, redistribution)

Args.ScenarioYear       int      2020 | 2035 | 2050
```

### The four tiers

Every input belongs to exactly one of four tiers, and the tier decides where
the file lives. The test is NOT "is this file identical in the three delivered
scenarios". That is a fact about a sample of size three: it says what SACOG
happened not to vary, not what an agency may vary.

| tier | the test | where |
|---|---|---|
| **estimated** | derived from observed data -- a household survey, a boarding count, an estimated logit -- or, more usefully, a value a competent modeller would not change between scenarios | `%ParametersFolder%` |
| **shared geography** | fixed by the region, not by the forecast | `%Base Folder%` (see the parcel note below) |
| **scenario** | a policy lever, a forecast, a network, a population | `%InputFolder%` |
| **computed** | derivable during the run from the tiers above | `%OutputFolder%` |

Two scenarios that disagree about an estimated relationship are not
comparable, and a model that lets them disagree stops measuring the policy and
starts measuring the analyst. That is why the estimated tier is a correctness
constraint and not a storage optimisation.

**A fare is not estimated.** Nor is a toll, a district user fee, or a transit
lane. Testing a fare policy is exactly as legitimate a scenario as testing a
new light rail line, so `PTfare.txt`, `tolls.csv`, `RAD_UserFee.csv` and
`transit_lanes.csv` stay in `%InputFolder%` even though all three delivered
copies of each are byte-identical today. The RAD district assignment in
`TAZ21.dbf` is the same case: districts are a policy construct and a scenario
may redraw them.

**`todfactors.txt` is shared by decision, not by derivation.** Observed
time-of-day shares are not estimated in the logit sense, and a peak-spreading
or telework scenario is a real reason to vary them. Shared is the default so
that varying them is a deliberate, visible act.

**The tier is a property of a ROW, not of a file**, and two Cube files here
straddle the boundary. `PTfactor*.txt` holds the estimated path weights
(`VALUEOFTIME`, `RUNFACTOR`, `WAITFACTOR`, `XFERFACTOR`, `BRDPEN`) and then the
`XWAITCURVE` pulse-node list, which names timed-transfer stations by network
node and is therefore scenario infrastructure. Cube forced them together and
the file says so: "You have to put this into the Factors file". The conversion
splits them on import -- the pulse nodes become `xferwait_@trper@.bin`, a
SCENARIO input. `PTsystem.txt` is the same shape: wait curves are estimated
("avg exp-util from uniform arrivals and service at -0.06 for coeff of ovtt")
and the mode and operator registry is structural, and the scenario-varying half
reaches the run through the derived `mode_table.bin` / `mode_transfer.bin`.

**The parcel file has not been split yet and that is deliberate.** Its
geography (`parcelid`, `xcoord_p`, `ycoord_p`, `sqft_p`, `taz_p`) is
byte-identical across all 830,280 rows of all three scenarios, so it is shared
geography by measurement. Columns 25-102 -- buffered land use, distance to
transit by mode, and circuity -- are the COMPUTED tier: 77% of a 465 MB file,
none of it input. Moving them is held until `base_2020` is signed off against
chapter 11 of the documentation, because recomputing what DaySim consumes
introduces a residual into the middle of the two the conversion is already
chasing. Registered rather than done.

**Every run stamps the estimated tier.** `Init Stamp Parameters` writes
`_summaries\parameter_stamp.txt` naming each of the nine files with its size
and modified time, so any result can answer which coefficients produced it.
It is size and mtime and not a digest: nothing in GISDK computes one, and
shelling out for it would break the rule that this model runs on GISDK and
DaySim alone.

```
Args.FrictionFactors    File     %ParametersFolder%\sacfftpp.txt
Args.TODFactors         File     %ParametersFolder%\todfactors.txt
Args.AirportSurvey      File     %ParametersFolder%\airportsurvey.dbf
Args.AirportMCCoef      File     %ParametersFolder%\airport_mc_coef.bin
Args.PTSystem           File     %ParametersFolder%\PTsystem.txt
Args.PTFactorAll        File     %ParametersFolder%\PTfactor.txt
Args.PTFactorOnlyLoc    File     %ParametersFolder%\PTfactor.onlyloc.txt
Args.PTFactorMustRail   File     %ParametersFolder%\PTfactor.mustlrt.txt
Args.PTFactorMustComm   File     %ParametersFolder%\PTfactor.mustcom.txt
Args.periods            hidden   {"h07","h08","h09","md5","h15","h16","h17","ev2","n11"}
Args.transitPeriods     hidden   {"am4","md6","pm3","ev2","ni9"}
Args.TollClasses        int      3 -- the VOT class COUNT, and there is no
                                 votClasses array. Every loop over the classes
                                 is `for v = 1 to Args.TollClasses`. This file
                                 named an `Args.votClasses` until 2026-08-23,
                                 which had nothing behind it -- it was never
                                 declared and no file ever read it
Args.transitClasses     hidden   {"OnlyLoc","MustRail","MustComm","All"}
Args.periodCapFactor    hidden   {1,1,1,5,1,1,1,2,5.3}     see DOC_FINDINGS, n11 is 5.3 NOT 11
Args.transitPeriodNet   hidden   {am4:"h07", md6:"md5", pm3:"h15", ev2:"ev2", ni9:"n11"}

Args.FeedbackIterations int      3
Args.Iteration          int      the CURRENT feedback iteration, 1..3.
                                 Set by the flowchart loop; step 9 reports only when > 1
Args.AssignIterations   int      300
Args.AssignConvergence  array    {0.0006, 0.0003, 0.0002}   relative gap, TIGHTENS per iteration
Args.AutoCostPerMile    double   0.1810 (2035) | 0.1856 (2050)
Args.UserFeePerMile     double   0.008
Args.VOTBreak1          double   7.25    the value ASSIGNMENT gives class 1
Args.VOTBreak2          double   16.85   ... class 2
Args.VOTBreak3          double   38.80   ... class 3
Args.VOTClassBreak1     double   7.23    the boundary that ADMITS a trip to class 1
Args.VOTClassBreak2     double   16.85   ... to class 2; above it is class 3
Args.HOV2Divisor        double   1.0
Args.HOV3Divisor        double   1.0
Args.C2PCE              double   1.5
Args.C3PCE              double   2.0
Args.TollClasses        int      3
```

**`VOTBreak*` and `VOTClassBreak*` are two different things, and on this
deck they disagree.** The first three are the dollars-per-hour values the
assignment gives each class (deck lines 62-64, `tolls.ivot1 = 60/7.25`); the
last two are the boundaries that sort a trip into a class (deck line 1942).
Class 1 is admitted at 7.23 and then assigned at 7.25. D-10.

---

## Initialization.rsc

Cube steps 0-7, lines 100-620. Eight blocks.

```
# Inputs
Args.InputLinks           DATABASE  Scenario highway network (.dbd), from ?_base.net
Args.InputTAZs            DATABASE  Zone layer                     -- NO DATA, see below
Args.InputTransitGeo      DATABASE  Transit line geography, from dataprep geo1/geo2
Args.InputRoutes          DATABASE  Route system, from dataprep rts0..rts4
Args.RawParcels           Table     ?_raw_parcel.txt (2035/2050, 102 cols) | .csv (2020, 104). S-16
Args.RawHouseholds        Table     ?_raw_household.txt
Args.TollTable            Table     tolls.bin, converted from tolls.csv (U-03)
Args.TransitLanes         Table     transit_lanes.bin, converted from transit_lanes.csv (U-03)
Args.PNRLots              Table     ?_pnr.dbf
Args.TAZData              Table     TAZ21.dbf
Args.AllLaneToll          int       0. Cube script constant, line 99. I-11

# Outputs
Args.Links                DATABASE  Working highway network, copied from InputLinks
Args.TAZs                 DATABASE  Working zone layer             -- NO DATA, see below
Args.TransitGeo           DATABASE  Working transit line geography, copied
Args.Routes               DATABASE  Working route system, copied and re-pointed
Args.TollSegLength        Table     tollseg_length.bin (Cube writes .csv; U-03 class)
Args.HwyNet@Per@          NETWORK   9 built networks: HwyNetH07 .. HwyNetN11
Args.VehAvg@Per@          Matrix    9 MSA demand matrices, 15 zero cores (U-02)
Args.DistanceSkim         Matrix    skim.auto.distance.mat
Args.ZonalHHSums          Table     tazhhsums.txt -- Cube `print file=`, line 536
Args.ZonalSummary15       Table     tazsumdata_15.txt -- Cube `print file=`, line 603
Args.RawParcelPNR         Table     ?_raw_parcel_pnr.txt -- Cube `print file=`, line 426
Args.PNRNodes             File      p_r_Nodes.dat -- Cube `print file=`, line 444
Args.PNRLookup            File      p_r_lookup.dat -- Cube `print file=`, line 445
```

**Note**: one Cube `NETI` becomes TWO Args, a `.dbd` and a built `.net`.
See the conversion skill's file-format mapping.

**`Init Copy Transit` is a copy plus a RE-POINT, and the re-point is the part
that matters.** An `.rts` stores the path of the line geography it sits on, so
a copied route system still reads the INPUT geography until
`ModifyRouteSystem` rewrites the reference. Without it the run writes its
congested transit link times into the output copy and then skims the input
one: nothing errors, and every transit skim comes back uncongested on every
iteration. The route system is copied as a whole DIRECTORY rather than a name
list, because an `.rts` is a pointer file with a companion family and a
partial copy fails as "AddRouteSystemLayer returned an error" or silently
loses attributes.

**Three corrections made when the file was written (2026-08-16).** A registry
entry is a NAME, not evidence the data exists, and these are what checking
that turned up:

- **`Args.InputTAZs` / `Args.TAZs` have nothing behind them.** The delivery
  contains no zone `.dbd`. Zones live as the 2,315 centroid NODES of the
  highway network (`[Zone Centroid] = 'Y'`, contiguous 1..2315 in all three
  scenarios), and their attributes live in `TAZ21.dbf`. Nothing in steps 0-7
  needs a zone polygon layer. Leave both declared but unbound until a step
  needs zone GEOMETRY, and bind them then rather than inventing a layer now.
- **`Args.ZonalEmployment` was a duplicate** of `Args.ZonalSummary15` (both
  named step 7's output). Removed; use `ZonalSummary15`.

**Three more removed by the R5.2 whole-set audit (2026-08-18).** All three
were names with no code on either side of them:

- **`Args.CapClassLookup` had nothing behind it.** It named a `capclass.bin`
  the prototype carried, but the SPDCAP capacities are six statements in the
  deck, not a file, and they live inline in `HA Capacity Per Lane` with their
  line numbers. The HighwayAssignment section had already declined the same
  entry under the name `CapClassTable`; this one survived in a different
  section under a different name, which is exactly what a whole-set check
  catches and a per-file check does not.
- **`Args.TAZRAD` is read by no block in the deck.** `TAZ21RAD07.txt` is in
  the delivery, but the deck gets RAD two other ways: as a LINK attribute
  (`li.RAD`, and `sacsim23 DayNet vmt_new.s` reads the same link field), and
  in step 34 out of `TAZ21.dbf`, which is `Args.TAZData`. The file is
  reference data the ANALYSIS used to settle D-01, not a model input. Removed
  here and from the PostProcess section.
- **`Args.ZoneCount` is produced by nothing and read by nothing.** Cube's
  `log var=_zones` is a log line, not a file, and every step that needs the
  count derives it from `Model Zone IDs`.
- **Three step-3 outputs were declared only as DaySim.rsc INPUTS**, so the
  data-flow check would have reported them as read-but-never-produced. They
  are `print file=` outputs of step 3, which is an Initialization block, and
  they are now declared here as well. `Args.PNRLookup` had no entry at all.

---

## HighwaySkimming.rsc

Cube steps 8-9, lines 692-883. Two blocks, inside the feedback loop,
looping 9 periods x 3 VOT classes.

```
# Inputs
Args.Links                DATABASE
Args.HwyNet@Per@          NETWORK   9
Args.Veh@Per@             Matrix    9, from HighwayAssignment (prior iteration)
Args.HwySkim@Per@V@N@Old  Matrix    27, prior-iteration copy for convergence stats
Args.RADUserFee           Table     RAD_UserFee.bin, converted from RAD_UserFee.csv (U-03). D-09
Args.AutoCostPerMile      double    Cube CostPerMile
Args.UserFeePerMile       double    Cube UserFeePerMile
Args.VOTBreak1/2/3        double    ivot = 60 / VOT, MINUTES per dollar
Args.HOV2Divisor          double    1.0; divides the MONEY term only
Args.HOV3Divisor          double    1.0
Args.TollClasses          int       3
Args.Iteration            int       the current feedback iteration
Args.SkimFolder           Folder    holds the 27 skims and the transient work matrices

# Outputs
Args.HwySkim@Per@V@N@     Matrix    27: HwySkimH07V1 .. HwySkimN11V3
Args.HwySkimOMX@Per@V@N@  File      27 OMX exports for DaySim (see D1)
Args.SkimDeltaLog         File      skimdeltas.txt
```

---

## TransitSkimming.rsc

Cube steps 10-12, lines 934-1237. Three blocks plus the OMX conversions.
Loops 5 transit periods (the source loops to 6; the sixth is a cluster
artifact, see I-04) by 4 path classes.

```
# Inputs
Args.Links                    DATABASE  the working highway; the congested
                                        times and bus lanes are FIELDS on it
Args.TransitGeo               DATABASE  the working transit line geography
Args.Routes                   DATABASE  the working route system
Args.TransitModeTable         Table     mode_table.bin
Args.TransitModeTransfer      Table     mode_transfer.bin
Args.TransitTimeFacFields     Table     timefac_fields.bin
Args.TransitXferWait@TrPer@   Table     5: xferwait_am4.bin .. xferwait_ni9.bin
Args.transitPeriods           hidden    {am4 md6 pm3 ev2 ni9}
Args.transitClasses           hidden    {OnlyLoc MustRail MustComm All}
Args.transitPeriodNet         hidden    each transit period's representative
                                        highway hour
Args.transitReverseFactor     hidden    {1.2 1.1 1.2 1.05 1.0}
Args.TransitCongestedWeight   double    0.65, the John Gibb blend
Args.TransitBusLaneWeight     double    0.15, the same blend under a bus lane
Args.TransitFloorSpeed        double    15 mph, Cube's `distance*4`
Args.TransitReverseSpeed      double    3 mph, Cube's `distance*20`
Args.TransitDeadTime          double    999, the assignment's disabled-link mark
Args.MinTransitZone           int       31
Args.MaxTransitZone           int       2999
Args.TransitVOT               double    6.13 dollars per hour
Args.TransitMaxTransfers      int       3, Cube MAXFERS
Args.TransitInterArrival      double    0.5
Args.TransitMaxWalkAccessPaths int      5
Args.TransitMaxAccessWalk     double    40 minutes
Args.TransitMaxTransferWalk   double    10 minutes
Args.TransitCombinationFactor double    1.0
Args.TransitInitialWaitWeight double    2.0, Cube WAITFACTOR
Args.TransitTransferWaitWeight double   2.0
Args.TransitWalkTimeFactor    double    1.0, and inert on this build (I-10)
Args.SkimFolder               Folder
Args.NetworkFolder            Folder

# Outputs
Args.TransitNet@TrPer@        NETWORK   5 .tnw, rebuilt every iteration
Args.TranSkim@TrPer@@Cls@     Matrix    20: TranSkimAm4OnlyLoc .. TranSkimNi9All
Args.TranSkimOMX@TrPer@@OCls@ File      15 OMX exports for DaySim
```

**The congested times this step needs are FIELDS on `Args.Links`, not
files.** The section used to declare `Args.HwyLoaded@Per@`, naming Cube's
five representative `vo.<per>.net` files. Those files do not exist in the
converted model: U-01 and U-12 collapse Cube's 27 per-period, per-toll-pass
networks into one geographic database carrying `AB_<per>_VOL`,
`AB_<per>_TIME`, `AB_<per>_VC` and `AB_<per>_BUSLANE`, which is what
`HA Write Back` and `Init Apply Bus Lanes` write. The declaration was removed
in the R5.2 audit (2026-08-18); the periods it named are still the right five
(BLOCK_MAP: the mapping is a representative hour, not an average), and they
are now field suffixes rather than filenames.

**`Args.TransitBackgroundNet` and `Args.TempLinkTable` are RETIRED** (both
removed 2026-08-19). Cube keeps one `transitbackground.net` and selects the
period with `PARAMETERS TRANTIME=(li.@trper@time)`; a `.tnw` bakes its link
attribute VALUES at build time, so there is one network per period and the
family is `Args.TransitNet@TrPer@`. `templink.dbf` exists only so Cube can
flip A and B into reverse-direction records; `dataprep\geo2_build.rsc`
reproduced that as `Dir = 0` on every link, so there is no table to declare.

**Route-set output is omitted**; see D-02 and I-05.

**The transit SUPPLY is a dataprep product, and its own inputs are declared
but never opened by a step.** `Args.PTSystem`, the four `Args.PTFactor*`,
`Args.PTFare`, `Args.TransitLinks` and `Args.StationLinks` are digested
offline into the mode table, the mode-transfer table, the wait fields and the
added links. `validation\audit_parameters.py` carries them in its
`DATAPREP_ONLY` map with the stage that consumes each, so they are explained
rather than merely exempted.

**`Args.InputTransitGeo` and `Args.InputRoutes` belong to `Initialization`,
not here.** `Init Copy Transit` copies both into the output tree and
re-points the route system at the copy with `ModifyRouteSystem`, because this
step rewrites the transit link times on every feedback iteration and the
scenario input tree is never written during a run.

---

## BikeAndDailyVolume.rsc

Cube steps 13-15, lines 1239-1456. Five blocks plus the OMX conversion.
Inside the feedback loop, once per pass.

```
# Inputs
Args.Links                DATABASE  read AND written. Carries all nine periods'
                                    loaded volumes as AB_<per>_VOL / BA_<per>_VOL
                                    (U-01), and the imported `AB BIKE` column
Args.periods              hidden    the nine highway periods
Args.ExternalZoneMax      int       30. Cube's THRUNODE=31 is this plus one -- D-21
Args.BikeIntrazonalFloor  double    0.0005 miles, Cube's own `lowest` threshold
Args.IntrazonalCeiling    double    10000, the other end of the same argument list
Args.NetworkFolder        Folder
Args.SkimFolder           Folder

# Outputs
Args.BikeNet              NETWORK   bike07.net
Args.BikeSkim             Matrix    skim.bike.mtx, Cube's seven cores
Args.BikeSkimWalk         Matrix    transient; the walk-distance pass, deleted
Args.BikeSkimOMX          File      skim.bike.omx, the last of DaySim's 43
```

**Three of Cube's intermediates are retired** (2026-08-19): `temp.net`
(`Args.DailyVolumeNet`), `bike07l.dbf` (`Args.BikeLinkTable`) and
`bike07n.dbf` (`Args.BikeNodeTable`). The first carries a running sum across
two blocks because one Cube `RUN PGM=NETWORK` cannot read nine networks; U-01
leaves one link database with all nine periods as fields. The other two are
Cube's way of building a network with links removed; `Network.Create` takes a
`Filter`. See U-17.

**The link fields this step ADDS to `Args.Links`** are `DAILYVOL`
(non-directional, Cube's two-way `dyv`), `BIKEOK` (the capclass exclusion,
S-05), and the AB/BA pairs `BIKEDIST`, `DIST01`, `DIST02`, `DIST03`,
`DIST04`. They are rewritten on every feedback pass and carry the last one's
values between passes.

**`AB BIKE` is read with its imported SPACE**, not through an underscore
twin. `Init Base Fields` copies ten Cube columns into space-free names
because `Network.Create`'s `Field` cannot resolve a name with a space; `BIKE`
is not among them and does not need to be, because it is only read to compute
`BIKEDIST` and never registered on a network.

---

## ExternalModel.rsc

Cube steps 17-22, lines 1465-1774. Six blocks plus a token
`run pgm=network` at 1465 that converts to nothing (U-06 class).

```
# Inputs
Args.Links                DATABASE  for the centroid node ids only
Args.HwySkimH08V1         Matrix    the 8am low-VOT auto skim, step 18's impedance
Args.HwySkimMd5V1         Matrix    the midday low-VOT auto skim, step 20's deterrence
Args.ExternalIXXI         Table     ?_ixxi.dbf. THIRTY rows, one per gateway.
                                    NOT DELIVERED FOR 2020 -- S-21
Args.ZonalSummary15       Table     from Initialization step 7
Args.FrictionFactors      File      %ParametersFolder%\sacfftpp.txt. 200 rows keyed on
                                    whole minutes; column 2 is home-based work.
                                    Shared with the airport and CV models
Args.DemandFolder         Folder    two scratch matrices are written and deleted here

# Outputs
Args.WorkPA               Table     workpa.txt. Read only by steps 18 and 19
Args.WorkerGravityDist    Matrix    workers.gravitydist.mat, ONE core, WORKERS
Args.TripsExternal1       Matrix    trips.external1.mat, 6 cores:
                                    ixpb xipb ixsh xish ixsr xisr, gateway as origin
Args.TripsExternal        Matrix    trips.external.mat, 4 cores: xwk xpb xsh xsr,
                                    production to attraction. Read by step 46
Args.IXXIMatrixText       File      ixximat.txt. Read by nothing -- I-22
Args.WorkerIXXIFractions  File      worker_ixxifractions.dat -> DaySim `IxxiPath`

# Parameters
Args.HBWTripsPerWorker    double    1.7. Divides in step 17, multiplies in step 21
Args.ExternalZoneMax      int       30. The highest gateway zone id
Args.IXXIFractionCap      double    0.9. Cube's `min(0.9, ...)` on both fractions
Args.IXXIWriteFloor       double    0.00001. Step 22's column-alignment guard, I-22
Args.GravityIterations    int       25. Cube `MAXITERS=25`
Args.GravityConvergence   double    0.001. NOT Cube's criterion -- S-20
Args.DeterrencePB         double    -0.0823
Args.DeterrenceSH         double    -0.0916
Args.DeterrenceSR         double    -0.0555
```

**Checked when the file was written (2026-08-17).** `Args.FrictionFactors`
had no entry anywhere in this registry, and it is a real staged input
(`tables1_stage_inputs.py` line 55, into all three scenarios) read by this
step and by the airport and commercial vehicle models. Nine parameters are
new. `Args.WorkPA` was declared as both an input and an output of this file,
which is correct: step 17 writes it and steps 18 and 19 read it.

**Step 20's ~30 calibrated coefficients are NOT here.** Three production
rates per household and per job, and three attraction-rate vectors over
eleven categories, are declared in the macro `EM Trip Rates` with their Cube
line numbers. They belong in a parameter table and that is a Phase 3 move;
only the three deterrence coefficients are exposed now, because they are the
behavioural core.

`Args.WorkerIXXIFractions` is the file `CalculateIXXIFractions.exe` used
to produce. That program is retired; step 19 computes it inline. See
I-01.

---

## DaySim.rsc

Cube step 23, lines 1782-1840. No `RUN PGM` block: this is the shell-out
region, and it converts to a step macro that launches the engine.

```
# Inputs
Args.DaySimExe            File      %DaySimSupportFolder%\software\DaySim.exe -- the
                                    MIRROR, not the home, so everything DaySim touches
                                    lives in this scenario's output tree
Args.DaySimConfigWksLoc   File      config.sacsim.wkscloc.properties
Args.DaySimConfigTrips    File      config.sacsim.trips.properties
Args.SkimRoster           File      sacsim_roster_mat.csv
Args.RosterCombinations   File      sacog_roster.combinations.csv
Args.TAZIndexes           File      sacog_taz_indexes.dat
Args.WorkerIXXIFractions  File      from ExternalModel
Args.PNRNodes             File      p_r_Nodes.dat
Args.RawParcelPNR         Table     ?_raw_parcel_pnr.txt
Args.HwySkimOMX@Per@V@N@  File      27, from HighwaySkimming
Args.ShadowPriceIters     int       4  (Cube `loop spiter=1,4`). DaySim runs FIVE
                                    times on iteration 1: this loop plus the
                                    raw-conversion run before it
Args.ShadowPricesStart    File      shadow_prices_start.txt -- NOT IN THE DELIVERY, I-16
Args.DaySimRunFolder      Folder    %OutputFolder%\daysim_run. DaySim's current
                                    directory: configs, the raw files step 3
                                    writes, the roster, working\, the outputs
Args.DaySimSupportFolder  Folder    the SIBLING `daysim` folder the configs reach
                                    as `..\daysim\`: software\, coefficients\,
                                    sacog_taz_indexes.dat, the roster combinations

# Outputs
Args.DaySimTrips          Table     _trip.tsv
Args.DaySimPersons        Table     _person.tsv
Args.DaySimHouseholds     Table     _household.tsv
Args.DaySimTours          Table     _tour.tsv
Args.DaySimPersonDays     Table     _person_day.tsv
Args.DaySimHouseholdDays  Table     _household_day.tsv
Args.ShadowPrices         File      working\shadow_prices.txt
Args.ShadowPricesSave     File      working\shadow_prices_save.txt
Args.ShadowPricesIter@N@  File      working\shadow_prices_0.txt .. _4.txt, one per
                                    work/school run, kept for inspection
Args.PNRShadowPrices      File      working\park_and_ride_shadow_prices.txt
Args.PNRShadowPricesSave  File      working\park_and_ride_shadow_prices_save.txt
Args.DaySimLog            File      %DaySimSupportFolder%\last-run.log. DaySim writes it
                                    beside software\, which is where Cube reads it from
                                    (`*copy ..\daysim\last-run.log`)
```

The shadow-price sequence is order-dependent and must be reproduced
exactly: seed from `shadow_prices_start.txt` on iteration 1, loop the
work/school-location config 4 times, save, run the trips config, then
restore the save. See the copy chain under "Files created by shell copy".

---

## DaySimOutputs.rsc

Cube steps 24-29, lines 1846-2335. Six blocks. Step 25 is a token
`run pgm=network` and converts to nothing (U-06).

```
# Inputs
Args.DaySimTrips          Table     _trip.tsv, TAB delimited, read TWICE
Args.DaySimPersons        Table     _person.tsv, TAB delimited
Args.Links                DATABASE  for the centroid node ids only
Args.PNRLookup            File      p_r_lookup.dat, from Initialization step 3
Args.OutputFolder         Folder    two scratch tables are written and deleted here
Args.Iteration            int       stamps the per-iteration diagnostics
Args.periods              hidden    the nine highway periods
Args.VOTClassBreak1       double    7.23. D-10
Args.VOTClassBreak2       double    16.85

# Outputs
Args.WorkersStudentsByTAZ Table     workers and students by zone, stamped per
                                    iteration. Cube `print file=`, line 1883
Args.AllTripsTable        Table     alltrips.dbf. Read only by step 27
Args.AutoTrips@Per@Table  Table     9, autotrips.<per>.dbf. Read only by step 28.
                                    Carries a `CORE` column Cube's does not (U-08)
Args.AutoTrips@Per@       Matrix    9, autotrips.<per>.mat, NINE cores:
                                    DA_VOT1 S2_VOT1 S3_VOT1 DA_VOT2 S2_VOT2
                                    S3_VOT2 DA_VOT3 S2_VOT3 S3_VOT3, in that
                                    order. Step 47 reads them positionally
Args.PNRTrips             Table     pnrtrips.dbf. Read by nothing
Args.PNRTotLoad           File      pnr_tot_load.txt. Cube `print file=`, line
                                    2326. Read by nothing
Args.PersonTripsLog       File      persontripslog.txt, appended
Args.VehTripsLog          File      vehtripslog.txt, appended
```

**Checked when the file was written (2026-08-17).** `Args.PNRLookup` and
`Args.PNRTotLoad` had no entry in this section; the first is produced by
Initialization step 3 and was declared only there, the second was not
declared anywhere. `Args.VOTClassBreak1` / `2` are new and are NOT the same
parameters as `Args.VOTBreak1` / `2` -- see the note under Global parameters.

The nine matrix core names are declared here because step 47 reads them by
POSITION (`mi.1.1` through `mi.1.9`), so the order is a contract between two
files and belongs in one place. They follow the delivered prototype's own
names (`process_sacog.rsc` assigns against `<per>_DA_VOT1` and its siblings),
minus the period prefix, because these matrices are already per period.

---

## AirportModel.rsc

Cube steps 30-40, lines 2360-3244. Ten blocks, the largest group.

```
# Inputs
Args.Links                DATABASE  the working network, for the centroid list
Args.HwySkimMd5V1         Matrix    the midday low-VOT auto skim (perau='md5')
Args.TranSkimMd6All       Matrix    the midday all-modes transit skim (pertr='md6')
Args.AirportSurvey        Table     airportsurvey.dbf, 777 records, RNO 1-786
Args.AirportMCCoef        Table     airport_mc_coef.bin, 30 rows x 4 segments,
                                    parsed from the deck by
                                    dataprep\airport1_coefficients.py (U-11)
Args.RawHouseholds        Table     ?_raw_household.txt, read for step 33
Args.ExternalIXXI         Table     ?_ixxi.dbf, SMFPOP only. ABSENT for 2020, S-21
Args.ZonalSummary15       Table     from Initialization step 7
Args.TAZData              Table     TAZ21.dbf, the RAD district per zone
Args.PNRLots              Table     ?_pnr.dbf, ZONE / PNRCAP / PRKCOST
Args.DemandFolder         Folder    three scratch files are written and deleted here

# Intermediates: written by one block of this file and read by another
Args.AirportHBTG          Table     airporthbtg.txt, step 33 -> steps 34 and 35 (U-04)
Args.AirportTripEnds      Table     tripends.airport.dbf, step 34 -> steps 35 and 36
Args.AirportMC            Table     airportmc.txt, step 37 -> step 38 (U-04)
Args.PNRTransitPerSkim    Table     pnrtranperskj.airport.txt, step 39 -> step 40 (U-04)
Args.ExpUtilTransitSkim   Matrix    exputil.Tskim.mat, step 30 -> steps 31 and 39
Args.AirportAllocCompat   Matrix    airportalloccompatibility.mat, step 35 -> step 36
Args.AirportAllocWeight   Matrix    airportallocweight.mat, step 36 -> step 37

# Outputs
Args.PNRAirportSkim       Matrix    skim.pnr.airport.mat, 10 cores. Also read by step 37
Args.TripsAirport         Matrix    trips.airport.mat, 13 cores. Read by steps 39, 40, 46
Args.PNRAutoPersonIK      Matrix    pnrautopersik.airport.mat, 3 cores. Read by step 46
Args.TransitTripsAirport  Matrix    transittrips.airport.mat, 5 cores, 4 of them zero

# Parameters
Args.AirportZone            int     1283. Hard coded three times in the deck
Args.AirportSurveyMaxRNO    int     786. `jloop j=1,786`, "786=final rno"
Args.AirportAutoPeriod      string  "md5"   deck line 2353, perau
Args.AirportAutoVOTClass    int     1       every airport block reads class 1
Args.AirportTransitPeriod   string  "md6"   deck line 2352, pertr
Args.AirportGCScale         double  -0.07   the exponent in steps 30 and 31
Args.AirportWtAutoTime      double  2       deck line 2386
Args.AirportWtWalkTime      double  2       deck line 2387. Added bare, D-18
Args.AirportWtCost          double  0.09765 = 1.75*5.58/100, deck line 2390
Args.AirportVehPerPers      double  0.57    deck line 2350
Args.AirportParkCharge      double  10.00   dollars, deck line 2861
Args.AirportWalkCrit        double  15      minutes, deck line 2862
Args.AirportOvernitePark    int     0       deck line 2863
Args.AirportTransitFareFactor double 1.36   deck lines 2848 and 2855
Args.AirportIncomeCode50k   int     4       survey income CODE below which
                                            income is under 50k, deck line 2925
Args.AirportDowntownRAD     int     13      the downtown NHB rate override
Args.AirportIPFIterations   int     9       Cube's FRATAR default. S-22
Args.AirportIPFConvergence  double  0.001   stands in for MAXRMSE=10. S-22
Args.AirportPNRWriteFloor   double  0.0001  step 39's write threshold
Args.ExternalZoneMax        int     30      shared with ExternalModel
```

**Checked when the file was written (2026-08-17).** Every input above resolves
to a file that exists, with ONE registered exception:

- `Args.TAZData` and `Args.PNRLots` are staged in all three scenarios
  (`input\tables\TAZ21.dbf`, `input\transit\source\PNR.dbf`).
- **`Args.AirportSurvey` and `Args.AirportMCCoef` moved to the estimated tier
  on 2026-08-26** and are now ONE copy in `parameters\`, not three. So did
  `FrictionFactors`, `TODFactors`, `PTSystem` and the four `PTFactor*`.
  `airport_mc_coef.bin` is written there directly by
  `dataprep\airport1_coefficients.py`, which no longer takes a scenario
  argument.
- **`Args.ExternalIXXI` is present for 2035 and 2050 and ABSENT for 2020**
  (`input\tables\ixxi.dbf` exists in the two future scenarios only). That is
  S-21, and it blocks this file on the validation reference the same way it
  blocks `ExternalModel.rsc`.

Corrected from the earlier draft of this section, which was written from the
Cube source before the code:

- **`Args.HwySkim@Per@V1` and `Args.TranSkim@TrPer@All` were over-declared.**
  The airport model reads exactly two skims, the midday auto and the midday
  all-modes transit, not one per period.
- **Four names appeared only as inputs and are also outputs**: `AirportHBTG`,
  `AirportTripEnds`, `AirportMC` and `PNRTransitPerSkim` are all written by
  one block of this file and read by another. They are intermediates and are
  listed as such now.
- **`Args.TAZData` had no entry** and step 34's downtown override needs it.

**Note the case collision**: the source writes `exputil.Tskim.mat` and
reads `exputil.tskim.mat`. Windows does not care; a case-sensitive
platform would. One Args name covers both.

---

## AuxiliaryDemand.rsc

Cube steps 41-46, lines 3253-3448. Six blocks: commercial vehicles, thru
trips, and the auxiliary compilation.

```
# Inputs
Args.Links                DATABASE  for the centroid node ids only
Args.HwySkimMd5V1         Matrix    the midday low-VOT auto skim, step 43's impedance
Args.ThruTrips            Table     ?_thru.dbf. SIXTY rows, gateway to gateway.
                                    NOT DELIVERED FOR 2020
Args.ExternalIXXI         Table     ?_ixxi.dbf, for the C2/C3 gateway columns. S-21
Args.ZonalSummary15       Table     from Initialization step 7
Args.FrictionFactors      File      sacfftpp.txt. Columns 8 and 9 here, where
                                    ExternalModel reads column 2
Args.TODFactors           File      %ParametersFolder%\todfactors.txt. Nine rows, one per
                                    highway period, 14 factor columns
Args.TripsExternal        Matrix    from ExternalModel (xwk, xpb, xsh, xsr)
Args.TripsAirport         Matrix    from AirportModel (apvtda, apvts2, apvts3)
Args.PNRAutoPersonIK      Matrix    from AirportModel (ap1td, ap2td, ap3td),
                                    PERSON trips, divided by occupancy here
Args.DemandFolder         Folder    six scratch matrices are written and deleted here

# Outputs
Args.CVTripEnds           Table     tripends.cv.dbf -- Cube `pao=`, line 3293.
                                    TAZ P1 P2 A1 A2. Read only by step 43
Args.TripsCV              Matrix    trips.cv.mat (CV2X, CV3X)
Args.TripsThru            Matrix    trips.thru.mat (auxx, c3xx)
Args.VehAux@Per@          Matrix    9, veh.aux.<per>.mat, 5 cores each in this
                                    order: DA S2 S3 C2 C3. Step 47 reads them

# Parameters
Args.CVTerminalTime       double    2. A FLAT terminal time, unlike step 18's
Args.OccupancyS2          double    2.0
Args.OccupancyS3          double    3.5. Appears four times in step 46
Args.ExternalZoneMax      int       30      (shared with ExternalModel)
Args.GravityIterations    int       25      (shared)
Args.GravityConvergence   double    0.001   (shared) -- S-20
Args.periods              hidden    the nine highway periods, in todfactors order
```

**Checked when the file was written (2026-08-17).** `Args.CVTripEnds` was
declared as both an input and an output, which is correct: step 42 writes it
and step 43 reads it. `Args.HwySkim@Per@V1` was over-declared -- only the
midday skim is read here, so it is named explicitly.
`Args.FrictionFactors` and `Args.DemandFolder` were missing, and three
parameters are new.

**The airport inputs are a HARD dependency and there is no stub.** Step 46
adds `TripsAirport` and `PNRAutoPersonIK` straight into the DA, S2 and S3
cores, so this file cannot run before `AirportModel.rsc` exists. ROADMAP's
minimal-feedback-loop milestone has to account for that.

Step 42's commercial vehicle rates and step 46's occupancy splits are in the
macro `AD Rates` with their Cube line numbers, the same arrangement
`ExternalModel.rsc` uses, and for the same reason.

---

## HighwayAssignment.rsc

Cube steps 47-50 plus the toll loop, lines 3470-4216. Six blocks.

```
# Inputs
Args.Links                DATABASE  the working network, read and WRITTEN
Args.HwyNet@Per@          NETWORK   9, refreshed per toll-loop pass
Args.AutoTrips@Per@       Matrix    from DaySimOutputs, 9 cores
Args.VehAux@Per@          Matrix    from AuxiliaryDemand, 5 cores
Args.TollTable            Table     tolls.bin, from tables2_lookup_tables.py (U-03)
Args.TollSegLength        Table     tollseg_length.bin, from Initialization step 0.
                                    TOLLSEG / TOLL_LEN / GP_LEN. NOT per period:
                                    Cube copies one file nine times (`*copy`)
Args.HwyVDF               File      converted_model\vdf\sacsim.vdf -- the SACSIM
                                    delay function, BUILT AND VERIFIED (S-23)
Args.HwyVDFFields         array     the DelayFunction Fields list, POSITIONAL
                                    against the plugin's own slot order:
                                    {"T0","ASGNCAP","SpdCurv","RAMPMTR","None"}
                                    Slot 1 is T0, Cube step 49's recomputed
                                    free-flow time, NOT FFTime, which carries
                                    step 1's 9999 dead-link sentinel (D-37)
Args.HwyVDFDefaults       array     the DelayFunction Defaults list, {, , 1, 0, 0}

# Intermediates: written by one block of this file and read by another
Args.Veh@Per@             Matrix    9, veh.<per>.mat, 15 cores, this iteration's demand
Args.VehAvg@Per@Previous  Matrix    9, the MSA state carried in from last iteration
Args.NextToll@Per@        Table     9, the optimizer's output, read by the apportioner

# Outputs
Args.VehAvg@Per@          Matrix    9, the MSA-averaged demand actually assigned.
                                    Seeded with 15 zero cores by Initialization
                                    step 2 (U-02)
Args.HwyFlow@Per@         Table     9, the assignment flow table
Args.HwyIterLog@Per@      Table     9, per-equilibrium-iteration convergence log.
                                    A TABLE: a .txt path fails validation
Args.ConvergenceStats     File      convergencestats.txt, appended per period per
                                    feedback iteration

# Parameters
Args.AssignIterations     int       300     Cube MAXITERS
Args.AssignConvergence    array     {0.0006, 0.0003, 0.0002} -- TIGHTENS per iteration
Args.periodCapFactor      hidden    the nine CAPFAC values; n11 is 5.3, not 11
Args.VOTBreak1/2/3        double    7.25 / 16.85 / 38.80 dollars per HOUR.
                                    VOI = VOTBreak / 60
Args.C2PCE                double    1.5
Args.C3PCE                double    2.0
Args.HOV2Divisor          double    1.00 -- I-27
Args.HOV3Divisor          double    1.00 -- I-27
Args.TollClasses          int       3. HA Auxiliary Shares THROWS on any other value
Args.TollLoops            int       5       `loop toop = 1,5`
Args.TollChangeThreshold  double    0.05    dollars; the deck records 0.50 -> 0.05
Args.TollIncrement        double    2.0     the escalation factor
Args.TollAvgVOT           double    17.80   dollars per hour, the optimizer's own
Args.TollMaxVOC           double    0.8
Args.TollDAtoCV           double    1.5
```

**Checked when the file was written (2026-08-17).** Corrections to the Phase 1
draft of this section, all found by writing the code against it:

- **`Args.TollSegLength@Per@` was over-declared.** Cube copies ONE
  `tollseg_length.csv` to nine per-period names with a shell `*copy` and never
  varies it. `Initialization.rsc` already writes one table; the nine names were
  an artefact of reading the `*copy`.
- **Its columns were wrong.** Declared `TOLLID` / `TOLLLEN`; Initialization
  writes `TOLLSEG` / `TOLL_LEN` / `GP_LEN`.
- **`Args.HwyLoadedIn@Per@`, `Args.HwyLoadedOut@Per@` and
  `Args.HwyLoaded@Per@` are gone.** They named Cube's `vi.<per>.net`,
  `vo.<per>.out.net` and `vo.<per>.net`, which exist because Cube writes a new
  network file per assignment and per toll pass. One geographic database with
  per-period fields replaces all 27 (U-01, U-12).
- **`Args.PrevToll` and `Args.GapStats` are gone.** `prev_toll.csv` is written
  by a `*copy` and read by nothing, and `gapstats.txt` is written by nothing in
  the converted scope.
- **`Args.RADUserFee` is not read here.** The user fee reaches the assignment
  through `AB_<per>_AOCOST`, which `HighwaySkimming.rsc` builds per period;
  this file consumes the cost field, not the fee table. The period suffix is
  D-38: the field was unsuffixed until 2026-08-23 and the assignment read
  whichever period the skim had run last.
- **`Args.CapClassTable` was considered and NOT created.** The SPDCAP capacities
  are six statements in the deck, not a file, and inventing a registry entry
  with nothing behind it is the exact failure this check exists to catch. They
  are in `HA Capacity Per Lane` with their line numbers, as `EM Trip Rates`
  does.

**15 demand streams, 12 Cube paths, 15 TransCAD classes.** Cube loads two
matrices down one tree wherever they share an impedance (`VOL[01]=mi.1.da1,
VOL[02]=mi.1.c21`). Two TransCAD classes agreeing on `VOI`, `LinkTollField`
and `ExclusionFilter` build the same tree, so 15 `AddClass` calls give the
identical result and keep each stream's PCE where it belongs.

**S-23 is RESOLVED.** The volume-delay function is a customized conical,
three variants by link class, each with a ceiling, plus an additive ramp
delay. It is NOT BPR and NOT `emme2.vdf`, so it is a plugin we wrote and
built: `converted_model\vdf\`. `Args.HwyVDF` now resolves.

`Args.HwyVDFFields` is POSITIONAL against the plugin's own slot order and
names NETWORK field aliases, not line-layer columns. Slot 1 is `T0`, bound to
`AB_T0` / `BA_T0` -- Cube step 49 recomputes the free-flow time on every link
and never sentinels it, so the delay function must not see step 1's 9999
(D-37). `Initialization.rsc`
registers `ASGNCAP` and `RAMPMTR` into the `.net` with `AddLinkField`, and
`HighwayAssignment.rsc` refreshes both per period with `Network.Update`.
The registration is deliberate but NOT required -- measured 2026-08-17 by
`validation\probe_network_update.rsc`, which shows `Network.Update` DOES
add a field. It stays so the delay-function parameter set has one home.

---

## Utilities.rsc

No Args of its own, but it READS six. Corrected 2026-08-23: this section named
three, and `audit_parameters.py` checks the `.parameters` file against the
code rather than against this document, so the omission was not caught by the
standing audit.

```
Args.Links                DATABASE  Model Zone IDs, the centroid set
Args.Iteration            int       Feedback Iteration Params
Args.AssignConvergence    array     Feedback Iteration Params, the per-pass gap
Args.DaySimSampleRate     int       Feedback Iteration Params -- U-15
Args.DaySimSampleStart    int       Feedback Iteration Params -- U-15
Args.TODFactors           File      Model Read TOD Factors
```

Everything else takes its inputs as arguments, including the whole of
`Model Transit Pathfinder`, which is given a plain options array rather than
`Args` because `dataprep	nw4_pathfinder.rsc` calls it with no `Args` at all
and compiles outside the model.

U-13 records what moved here and what deliberately did not.

---

## TransitDemand.rsc

Lines 4232-4536. Six blocks: bin DaySim trips into the 5 transit periods,
build the airport transit matrices, combine.

```
# Inputs
Args.DaySimTrips          Table     _trip.tsv
Args.TranSkim@TrPer@All   Matrix    5, the general-class transit skim
Args.TransitTripsAirport  Matrix    from AirportModel
Args.TODFactors           File

# Outputs
Args.TripTable            Table     ?_trip.dbf, all 27 of Cube's columns
Args.TransitTrips@TrPer@Tab Table   5, transittrips.<trper>.bin
Args.TransitTrips@TrPer@  Matrix    5, transittrips.<trper>.mtx, 4 cores
Args.TransitTripsAirportOD Matrix   transittrips.airportod.mtx, 5 cores
Args.TransitTripsAll      Table     transittrips.all.bin
```

**Period binning uses arrival time on the outbound half tour and
departure time on the return**, plus two undocumented overrides that
force drive-access work trips into the peaks. See BLOCK_MAP section 2.

The four demand cores are the four PT factor files, and the mapping is fixed:
DaySim pathtype 1 becomes `allpath` (the general class), 3 `loc`, 4 `lrt` and
5 `prem`. Pathtype 2 is never read (I-30) and pathtype 0 is dropped (D-23).
`TD Path Class Cores` holds the mapping and `TransitAssignment` reads the same
macro, so the producer and the consumer cannot disagree.

The airport skim read addresses the `ivtt<trper>` core BY NAME. Cube's
`mi.p.1` is the in-vehicle time because that is `mw01` of its skim; our core
order is the engine's, so core 1 is the generalized cost and reading it
positionally would test the wrong quantity.

---

## TransitAssignment.rsc

Lines 4547-4779. Three blocks: rebuild the background network from the
final loaded networks, then the PT assignment run.

```
# Inputs
Args.Links                DATABASE  the loaded highway, for the congested times
Args.TransitGeo           DATABASE  the working transit geography
Args.Routes               DATABASE
Args.TransitModeTable     Table
Args.TransitModeTransfer  Table
Args.TransitTimeFacFields Table
Args.TransitXferWait@TrPer@ Table   5
Args.TransitTrips@TrPer@  Matrix    5, from TransitDemand

# Outputs
Args.TransitNet@TrPer@    NETWORK   5, REBUILT here off the final assignment
Args.TransitLinkFlow@TrPer@ Table   5, trans.link.<trper>.bin
Args.TransitOnOff@TrPer@  Table     5, boardings and alightings by stop
Args.TransitWalkFlow@TrPer@ Table   5, walk-leg link flows
Args.TransitLoaded@TrPer@ Table     5, the aggregate link flows -- S-30
Args.TransitReport@TrPer@ Table     5, the run summary -- U-18
```

`Args.TransitBackgroundNet` was already retired (see above). U-16 makes one
Cube background network into five `.tnw` files, and they are the SAME five
`TransitSkimming` builds -- Cube steps 61 and 62 are byte-identical to steps
10 and 11, so this step calls the same two macros rather than carrying a
second copy. `Args.TransitNet@TrPer@` is therefore both a `TransitSkimming`
output and a `TransitAssignment` output.

The four PT factor files and `PTsystem.txt` are read by the OFFLINE data
build, not by this step, and so is `PTfare.txt`; `TransitLinks`,
`StationLinks` and `PNRLots` are the same case. See the dataprep note above.

---

## PostProcess.rsc

Lines 4817-5127 plus the three companion `.S` scripts.

```
# Inputs
Args.TransitLinkFlow@TrPer@ Table   5, from TransitAssignment
Args.TransitOnOff@TrPer@  Table     5, the boarding split the station
                                    summary needs
Args.Links                DATABASE  all nine periods' loaded PER-CLASS volumes
                                    and V/C as AB_<per>_V1..V15 and
                                    AB_<per>_VC fields (U-01), plus RAD,
                                    LANES, DISTANCE and CAPCLASS
Args.Routes               DATABASE

# Outputs
Args.TransitLinkFlowAll   Table     trans.link.all.bin
Args.LineSummary          Table     line_summary.bin
Args.StationSummary       Table     sta_summary.bin -- U-20
Args.DailyVMTTable        Table     ?daynet_vmt.bin

# Declared and NOT written -- see S-34
Args.TripsWithSkims       Table     for the unconverted attach-skims script
```

**`Args.DailyNet` was RETIRED.** Cube writes the same daily link content
twice, as a network and as a table, and a TransCAD `.net` cannot carry it.
U-19 and S-33.

Covers `sacsim23 DayNet vmt_new.s` in full. The other two companion scripts
are NOT converted and neither is invoked by the master deck: S-34 states what
they do, what their absence costs, and the exact fix.

**The daily volume is the sum of the FIFTEEN per-class columns, not `_VOL`.**
Cube's script sums `V1_1` through `V15_1`, which Bentley documents as
unweighted per-class volumes, where `_VOL` is the PCE-weighted total. Measured
on `mtp_2035` iteration 3: 69,912,127 daily vehicle miles from the per-class
sum against 78,698,459 from `_VOL`, and the first agrees to five significant
figures with the nine assignment runs' own reported VMT.

**`rad` is a LINK attribute here and NOT a zone lookup.**
`sacsim23 DayNet vmt_new.s` has no `LOOKUP` statement, and `TAZ21RAD07.txt`
-- the zone-keyed district file in the same run folder -- is read by nothing
at all. That distinction re-opened D-01: measured on the link attribute, 399
of 39,882 link directions carry no county and 6.21 per cent of daily vehicle
miles with them.

Two inputs were removed here in the R5.2 audit (2026-08-18), both folded
into `Args.Links`: the nine per-period loaded networks, for the U-01 reason
above, and the RAD table. `sacsim23 DayNet vmt_new.s` reads `rad` as a LINK
attribute, so the county mapping needs the network and not a lookup file.

---

## Files created by shell copy

The block parser sees only `FILEI` and `FILEO`. These files are created
by `*copy` and are invisible to it. **Split into two classes, because
they convert very differently.**

### Functional -- reproduce these, they carry data

| Copy | Purpose |
|---|---|
| `vo.@per@.out.net` -> `vo.@per@.net` | **Closes the assignment loop.** The output network becomes the next iteration's input, and the source for transit background and bike skims |
| `veh.avg.@per@.mat` -> `veh.avg.@per@.previous.mat` | MSA previous state |
| `skim.auto.@per@.@votcl@.mat` -> `*.old.mat` | Prior skim, for convergence statistics |
| `nextToll.@per@.@toll_loop@.csv` -> `prev_toll.csv` | Toll optimization feedback |
| `tollseg_length.csv` -> `tollseg_length.@per@.csv` | Per-period toll segment lengths |
| `config.sacsim.wkscloc.properties` -> `config.run1.properties` | Selects the DaySim work/school config |
| `config.sacsim.trips.properties` -> `config.run2.properties` | Selects the DaySim trips config |
| `shadow_prices_start.txt` -> `working\shadow_prices.txt` | Seeds shadow prices, iteration 1 only |
| `working\shadow_prices.txt` -> `..._save.txt` | Saves converged shadow prices |
| `working\shadow_prices_save.txt` -> `..._shadow_prices.txt` | Restores them after the trips run |
| `working\park_and_ride_shadow_prices.txt` -> `..._save.txt` | Same, for park-and-ride |

In TransCAD most of these become ordinary Args distinctions rather than
file copies. The `vo.out -> vo` rename in particular disappears entirely:
U-01 and U-12 leave one working network with per-period fields, so there
is no second file to rename into the first. The two-Args pattern this note
once recommended (`HwyLoadedOut@Per@` written, `HwyLoaded@Per@` read) was
retired with those names in the R5.2 audit.

### Archival -- diagnostics with no downstream consumer

`vo.@per@_@iter.i@.net`, `trans@trper@_@iter.i@.prn`,
`skim.tran.{am4,pm3}.{mustrail,mustcomm}_@iter.i@.mat`,
`pnrtrips_@iter.i@.dbf`, `pnr_tot_load_@iter.i@.txt`,
`last-run.wkscloc@spiter@.@iter.i@.log`,
`park_and_ride_shadow_prices@iter.i@.txt`, `shadow_prices_@spiter@.txt`,
`shadow_prices_0.txt`.

Nothing reads any of these. They exist so a modeler can inspect a
per-iteration snapshot. Reproduce them if useful for debugging the
conversion, but they are not part of the data flow and their absence
changes no result.

---

## Data-flow summary

87 distinct file families, once period and class expansions are
collapsed: **36 true inputs, 33 intermediates, 18 write-only or
terminal**.

Two normalization notes for anyone re-deriving this from the block map:

- The transit demand block reuses the Cube loop variable `@per@` for
  **transit** periods, so `transittrips.@per@.dbf` and
  `transittrips.am4.dbf` are the same family. Do not treat them as two.
- `skim.auto.@perau@.1.mat` is the VOT-class-1 member of the auto skim
  family, not a separate input. Airport, auxiliary and external models
  all read only the low-VOT skim.
