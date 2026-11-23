"""Generate `src/flow_chart/sacsim23.parameters` from the Args registry.

WHY THIS IS A SCRIPT AND NOT A HAND-WRITTEN FILE
------------------------------------------------
The model declares about 390 concrete parameters, and roughly 300 of them
are members of nine families that differ only by a period, VOT class or
transit class suffix (27 highway skims, 27 OMX exports, 20 transit skims,
nine of each per-period matrix and table). Typing those by hand guarantees
a transposed digit somewhere, and a transposed digit in a path is silent:
`Args.HwySkimH16V2` pointing at `skim.auto.h17.2.mtx` produces a run that
completes and is wrong.

So the families are declared once and expanded mechanically, and the
generator ASSERTS at the end that its output covers every `Args` name the
nine step files actually reference. That assertion is the real product.

HOW TO USE IT
-------------
This is a BUILD tool, run when a family is added or a path changes, not on
every run. The generated `.parameters` is the committed file of record and
may be edited by hand or through the TransCAD parameter editor afterwards;
regenerating would discard those edits, so regenerate deliberately.

The standing guarantee lives in `validation/audit_parameters.py`, which
checks the COMMITTED file against the code and never rewrites anything.

    python dataprep/gen_parameters.py [out_path]

NAMING
------
File names reproduce Cube's exactly, so that a converted output and a Cube
output can be compared by name. Only the extension moves with the platform:
`.mat` -> `.mtx`, and a Cube `.dbf` the model WRITES becomes a TransCAD
`.bin`. A `.dbf` the model READS keeps its extension, because it is the
delivered file.

Cube's own naming is inconsistent in one place and that is reproduced, not
tidied: the transit factor files say `mustlrt` / `mustcom` while the transit
skims for the same two classes say `mustrail` / `mustcomm`.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "src" / "flow_chart" / "sacsim23.parameters"
SKILL = Path(r"C:\Users\kyle\.claude\skills\gisdk\scripts")

PERIODS = ["h07", "h08", "h09", "md5", "h15", "h16", "h17", "ev2", "n11"]
TRPERIODS = ["am4", "md6", "pm3", "ev2", "ni9"]
VOT = [1, 2, 3]
# Args-name suffix -> the token Cube uses in the matching file name.
CLASSES = {"OnlyLoc": "onlyloc", "MustRail": "mustrail",
           "MustComm": "mustcomm", "All": ""}
# The three path classes Cube CONVERTMATs to OMX. The general class is skimmed
# and written as a .mat and never exported, so DaySim's roster names 15 transit
# OMX files and not 20. Deck lines 1216-1237.
OMXCLASSES = {"OnlyLoc": "onlyloc", "MustRail": "mustrail",
              "MustComm": "mustcomm"}
SPITER = [0, 1, 2, 3, 4]

BS = chr(92)


def pascal(per: str) -> str:
    """h07 -> H07, md5 -> Md5. Matches Utilities.rsc "Model Period Suffix"."""
    return per[0].upper() + per[1:]


# --------------------------------------------------------------------------
# The declarations. Each row is (name, type, value, description), where the
# name may carry a family token and the value the matching lowercase token:
#
#   @Per@ / @per@      the nine highway periods
#   @TrPer@ / @trper@  the five transit periods
#   @N@ / @n@          the three VOT classes, or the five shadow-price passes
#   @Cls@ / @cls@      the four transit path classes
#   @OCls@ / @ocls@    the three path classes Cube exports to OMX
# --------------------------------------------------------------------------

SECTIONS = []


def section(title, rows):
    SECTIONS.append((title, rows))


section("Scenario", [
    ("[Base Folder]", "Folder", "%Model Folder%",
     "Root model folder. Framework-reserved spelling -- do not rename"),
    ("ScenariosFolder", "Folder", "%Base Folder%" + BS + "scenarios",
     "Holds every scenario folder"),
    ("ScenarioFolder", "Folder", "%ScenariosFolder%" + BS + "base_2020",
     "The active scenario. A scenario overlay repoints this and the whole tree follows"),
    ("ScenarioYear", "int", "2020",
     "2020, 2035 or 2050. 2020 is the validation reference"),
])

section("Folders", [
    ("ParametersFolder", "Folder", "%Base Folder%" + BS + "parameters",
     "ESTIMATED PARAMETERS. Model-level, one copy, shared by every scenario. "
     "No scenario token appears in this path, so a scenario overlay cannot "
     "repoint it without editing .parameters -- which shows up in a diff"),
    ("InputFolder", "Folder", "%ScenarioFolder%" + BS + "input",
     "Scenario inputs. NEVER written during a run"),
    ("OutputFolder", "Folder", "%ScenarioFolder%" + BS + "output",
     "Scenario outputs. The run copies inputs here and mutates only these"),
    ("NetworkFolder", "Folder", "%OutputFolder%" + BS + "networks",
     "The working link database and the nine built highway networks"),
    ("SkimFolder", "Folder", "%OutputFolder%" + BS + "skims",
     "Highway, transit and bike skims"),
    ("DemandFolder", "Folder", "%OutputFolder%" + BS + "demand",
     "Trip matrices, and the scratch matrices several steps write and delete"),
    ("SummaryFolder", "Folder", "%OutputFolder%" + BS + "_summaries",
     "Logs, reports and the appended per-iteration diagnostics"),
    ("DaySimFolder", "Folder", "%Base Folder%" + BS + "daysim",
     "The model's DaySim HOME: software, coefficients, taz indexes, roster "
     "combinations. Staged once by dataprep/daysim1_stage_engine.py and gitignored"),
    ("DaySimRunFolder", "Folder", "%OutputFolder%" + BS + "daysim_run",
     "DaySim's current directory: configs, the raw files, the roster, working"),
    ("DaySimSupportFolder", "Folder", "%OutputFolder%" + BS + "daysim",
     "The SIBLING folder the delivered configs reach as ..\\daysim\\. Mirrored "
     "from DaySimFolder so everything DaySim touches is inside this scenario"),
])

section("Feedback and Convergence", [
    ("FeedbackIterations", "int", "3",
     "Cube `loop iteration=1,3`. A FIXED count -- the deck has no early exit"),
    ("Iteration", "int", "1",
     "The current feedback iteration, 1..3. Framework-reserved name. "
     "Set by the Feedback Control decision node"),
    ("AssignIterations", "int", "300", "Cube MAXITERS"),
    ("AssignConvergence", "array", "{0.0006, 0.0003, 0.0002}",
     "Relative gap, one per feedback iteration. TIGHTENS as the loop proceeds"),
    ("ShadowPriceIters", "int", "4",
     "Cube `loop spiter=1,4`. Five work/school-location runs on iteration 1 "
     "with the raw-conversion run, six DaySim invocations with the trips run. "
     "Lower ONLY for a pipeline test: shadow prices need the passes. U-15"),
    ("DaySimSampleRate", "int", "1",
     "Cube `iter.s`, the household sampling rate as 1-in-X. 1 is every "
     "household, which is what the deck runs. 20 gives a 5 percent pipeline "
     "test, and a sampled run is NOT a validation run. U-15"),
    ("DaySimSampleStart", "int", "1",
     "Cube `iter.m`, which household the sample starts from. Only meaningful "
     "when DaySimSampleRate is above 1"),
    ("[Disable Steps]", "array", "null",
     "Node names to skip. EMPTY: all fourteen model steps are converted and "
     "none is skipped. Companion Reports is NOT a node -- it is a hand-run "
     "macro, see D-44. Do NOT author a Disabled attribute on a step: the "
     "framework overwrites it from here"),
])

section("Model Constants", [
    ("periods", "hidden",
     '{"h07", "h08", "h09", "md5", "h15", "h16", "h17", "ev2", "n11"}',
     "The nine highway periods, in todfactors order"),
    ("transitPeriods", "hidden", '{"am4", "md6", "pm3", "ev2", "ni9"}',
     "The five transit periods"),
    ("transitClasses", "hidden",
     '{"OnlyLoc", "MustRail", "MustComm", "All"}', "The four transit path classes"),
    ("periodCapFactor", "hidden", "{1, 1, 1, 5, 1, 1, 1, 2, 5.3}",
     "Hours per period, converting an hourly per-lane capacity to the period's. "
     "n11 is 5.3 and NOT 11 despite the name -- see DOC_FINDINGS"),
    ("TransitPeriodDuration", "hidden", "{4, 6, 3, 2, 4}",
     "Hours per transit period, for the line summary's revenue hours and "
     "peak load. ni9 is 4 and NOT 9 despite spanning 20:00 to 05:00, and the "
     "five sum to 19 rather than 24. Cube's own array and its own comment, "
     "'8pm-12am'. Reproduced -- D-26"),
    ("TransitReverseSuffix", "hidden", '"_R"',
     "The name suffix dataprep gives the reverse of a Cube ONEWAY=F line. "
     "The line summary EXCLUDES these routes, because Cube parks the reverse "
     "direction in REV_ columns its summary never reads -- D-27"),
    ("transitPeriodNet", "hidden",
     '{am4: "h07", md6: "md5", pm3: "h15", ev2: "ev2", ni9: "n11"}',
     "Each transit period inherits congested speeds from ONE representative "
     "highway period, not from an average across the hours it spans"),
    ("AutoCostPerMile", "double", "0.1810",
     "Cube CostPerMile. The ONE line that differs between the delivered 2035 "
     "and 2050 scripts. No 2020 value was delivered -- see S-26"),
    ("UserFeePerMile", "double", "0.008", "Cube UserFeePerMile"),
    ("VOTBreak1", "double", "7.25",
     "Dollars per hour the ASSIGNMENT gives class 1. VOI = VOTBreak / 60"),
    ("VOTBreak2", "double", "16.85", "... class 2"),
    ("VOTBreak3", "double", "38.80", "... class 3"),
    ("VOTClassBreak1", "double", "7.23",
     "The boundary that ADMITS a trip to class 1. Disagrees with VOTBreak1 -- D-10"),
    ("VOTClassBreak2", "double", "16.85", "... to class 2; above it is class 3"),
    ("HOV2Divisor", "double", "1.00", "Divides the MONEY term only -- I-27"),
    ("HOV3Divisor", "double", "1.00", "I-27"),
    ("C2PCE", "double", "1.5", "Two-axle commercial vehicle PCE"),
    ("C3PCE", "double", "2.0", "Three-axle commercial vehicle PCE"),
    ("OccupancyS2", "double", "2.0", "Shared-ride 2 occupancy"),
    ("OccupancyS3", "double", "3.5", "Shared-ride 3+ occupancy, four times in step 46"),
    ("TollClasses", "int", "3",
     "HA Auxiliary Shares THROWS on any other value"),
    ("AllLaneToll", "int", "0", "Cube script constant, line 99 -- I-11"),
    ("IntrazonalFloor", "double", "0.005",
     "Miles. Cube's `lowest(core, 1, 0.005, 10000)`: an interzonal distance "
     "below this is ignored when the intrazonal is taken, so two centroids a "
     "few feet apart cannot set a zone's intrazonal. See BikeIntrazonalFloor"),
    ("IntrazonalCeiling", "double", "10000.0",
     "The other end of the same `lowest` argument list. Above it a value is "
     "a no-path sentinel rather than a distance"),
    ("BikeIntrazonalFloor", "double", "0.0005",
     "Miles. The bike skim's own `lowest(n, 1, 0.0005, 10000)`. TEN TIMES "
     "LOWER than the distance skim's, in the same deck, and reproduced as "
     "coded rather than reconciled"),
    ("ExternalZoneMax", "int", "30",
     "The highest gateway zone id. Zones 1-30 are external, 31+ internal"),
])

section("Transit Skim", [
    ("transitReverseFactor", "hidden", "{1.2, 1.1, 1.2, 1.05, 1.0}",
     "Cube step 11, per transit period in transitPeriods order. The reverse "
     "of a one-way link is in no loaded network, so Cube takes the FORWARD "
     "free-flow time and scales it by this"),
    ("TransitCongestedWeight", "double", "0.65",
     "Cube step 11, the John Gibb blend: time = max(fftime, (1-w)*fftime + "
     "w*congested). Reduces transit times that would otherwise inherit the "
     "full auto congestion"),
    ("TransitBusLaneWeight", "double", "0.15",
     "The same blend where the link has a bus lane in this period, so the "
     "time weights heavily toward free flow"),
    ("TransitFloorSpeed", "double", "15.0",
     "Miles per hour. Cube writes `distance*4`, which is 15 mph, wherever no "
     "time could be derived or the link is disabled in the assignment "
     "(time_1 >= 999)"),
    ("TransitReverseSpeed", "double", "3.0",
     "Miles per hour. Cube step 10 writes `fftime_r = distance*20`, which is "
     "3 mph, for a link whose coded speed is zero. It feeds the reverse "
     "direction only"),
    ("TransitDeadTime", "double", "999.0",
     "A loaded-highway time at or above this marks a link the assignment "
     "disabled, and transit falls back to TransitFloorSpeed. Cube tests "
     "`li.1.time_1 >= 999`; Initialization writes 9999 on such links"),
    ("MaxTransitZone", "int", "2999",
     "The other end of the same range: the highest zone-node number"),
    ("TransitVOT", "double", "6.13",
     "Parameters({VOTPerHour:}), DOLLARS PER HOUR. Cube's "
     "`valueoftime=3*6.13` is the same quantity in the same units. Leaving it "
     "unset takes the platform default of 12 and roughly doubles the weight "
     "fares carry in path cost"),
    ("TransitMaxTransfers", "int", "3",
     "Cube MAXFERS. NOT equivalent: Cube's real cap is adaptive per O-D pair, "
     "min(MINXOD + EXTRAXFERS2, EXTRAXFERS1, MAXFERS). 3 is the loosest of "
     "the three, so expect more transferring paths than Cube"),
    ("TransitInterArrival", "double", "0.5",
     "Parameters({InterArrival:}). Load-bearing: SACSIM's XWAITCURVE 2 is "
     "exactly half the headway at every headway, so this one number "
     "reproduces it and no transfer-wait override is needed"),
    ("TransitMaxWalkAccessPaths", "int", "5",
     "AccessControl({MaxWalkAccessPaths:}). Cube's access GENERATE codes "
     "MAXNTLEGS=10*5. The transfer block's MAXNTLEGS=10*3 has no TransCAD "
     "analogue at all"),
    ("TransitMaxAccessWalk", "double", "30.0",
     "Minutes, DELIBERATELY BELOW Cube's 40 -- S-37. DaySim refuses a transit "
     "path beyond 2.0 miles of access walk, which is 30 min at our 15 "
     "min/mile; Cube's MAXCOST[1]=10*40 reaches 2.67 miles"),
    ("TransitMaxTransferWalk", "double", "10.0",
     "Minutes. The transfer GENERATE's MAXCOST[1]=10*10, and the only lever "
     "acting on the transfer-leg COUNT cap TransCAD cannot express. Set to "
     "Cube's coded value and deliberately not tuned below it"),
    ("TransitCombinationFactor", "double", "1.0",
     "Combination({CombinationFactor:}), NOT the platform default of 0.10. "
     "Cube builds trunk links from overlapping route segments with a liberal "
     "tolerance; a low factor combines almost nothing and shows as quantised "
     "wait values"),
    ("TransitInitialWaitWeight", "double", "2.0",
     "GlobalWeights({InitialWait:}). Cube WAITFACTOR. It belongs here and "
     "NOT in the wait fields: SACSIM skims IWAITA, the ACTUAL wait, so the "
     "factor is a path-cost weight. Folding it into the field would double "
     "every wait in the skim"),
    ("TransitTransferWaitWeight", "double", "2.0",
     "GlobalWeights({TransferWait:}), the same WAITFACTOR"),
    ("TransitWalkTimeFactor", "double", "1.0",
     "GlobalWeights({WalkTimeFactor:}). Stated as an intention and measured "
     "to do NOTHING on this build -- skims at 1.0, 2.0 and 3.0 agree to three "
     "decimals. Cube's walk weighting reaches the model through ModeWeights "
     "RUNFACTOR instead. I-10"),
])

# --------------------------------------------------------------------------
# ESTIMATED PARAMETERS -- the tier that must NOT vary by scenario.
#
# The test is not "identical in the three delivered scenarios". That is a
# fact about a sample of size three: it says what SACOG happened not to
# vary, not what an agency may vary. The test is whether the value was
# DERIVED FROM OBSERVED DATA -- a household survey, a boarding count, an
# estimated logit -- or, more generally, whether a competent modeller would
# change it between scenarios.
#
# A fare, a toll, a user fee and a transit lane all fail that test: they are
# policy levers, and testing a fare policy is a legitimate scenario. They
# stay in Scenario Inputs|Tables. What lands here is the estimated tier, and
# it lands under %Base Folder% rather than %ScenarioFolder% so that two
# scenarios cannot silently disagree about a relationship neither of them is
# entitled to change. If they could, the model would no longer measure the
# policy; it would measure the analyst.
#
# THE TIER IS A PROPERTY OF A ROW, NOT OF A FILE, and two Cube files here
# straddle the boundary:
#
#   PTfactor*.txt   estimated weights (VALUEOFTIME, RUNFACTOR, WAITFACTOR,
#                   XFERFACTOR, BRDPEN) plus the XWAITCURVE pulse-node list,
#                   which names timed-transfer stations by network node and
#                   is therefore scenario infrastructure. Cube forced the two
#                   together -- the file's own comment says "You have to put
#                   this into the Factors file". The conversion already split
#                   them: the pulse nodes are xferwait_@trper@.bin, which is
#                   a SCENARIO input. What is left here is the estimated half.
#
#   PTsystem.txt    wait curves, which its header derives from "avg exp-util
#                   from uniform arrivals and service at -0.06 for coeff of
#                   ovtt" -- an estimated relationship -- plus the mode and
#                   operator registry, which is structural. The scenario-
#                   varying half again reaches the run through the derived
#                   mode_table.bin / mode_transfer.bin, not through this file.
#
# Neither PT source file is opened by a model step. Both are read by dataprep
# to BUILD the scenario-tier .bin tables. They sit here because that is what
# they are, and so that a fare change edits the scenario and an estimated
# weight cannot be edited by accident.
# --------------------------------------------------------------------------
section("Estimated Parameters", [
    ("FrictionFactors", "File", "%ParametersFolder%" + BS + "sacfftpp.txt",
     "200 rows of gravity friction factors. Its own header: \"2000 Sacramento "
     "Friction Factors (2000 survey fitted hbw)\". Columns 8 and 9 feed the "
     "commercial vehicle distribution"),
    ("TODFactors", "File", "%ParametersFolder%" + BS + "todfactors.txt",
     "Nine rows, one per highway period, by fifteen purposes. Observed "
     "time-of-day shares. A peak-spreading or telework scenario is the one "
     "arguable reason to vary this, and it is shared by decision so that "
     "varying it is a deliberate, visible act"),
    ("AirportSurvey", "File", "%ParametersFolder%" + BS + "airportsurvey.dbf",
     "777 observed survey records, RNO 1-786. Estimation input"),
    ("AirportMCCoef", "File", "%ParametersFolder%" + BS + "airport_mc_coef.bin",
     "Airport mode-choice coefficients, 30 rows by 4 segments. The textbook "
     "case for this tier"),
    ("PTSystem", "File", "%ParametersFolder%" + BS + "PTsystem.txt",
     "Wait curves (estimated, at -0.06 for the ovtt coefficient) plus the "
     "mode and operator registry. Read by dataprep, not by a model step"),
    ("PTFactorOnlyLoc", "File", "%ParametersFolder%" + BS + "PTfactor.onlyloc.txt",
     "Local-only path factors: the estimated path weights"),
    ("PTFactorMustRail", "File", "%ParametersFolder%" + BS + "PTfactor.mustlrt.txt",
     "Must-rail path factors. Cube's file says mustlrt where the skim says mustrail"),
    ("PTFactorMustComm", "File", "%ParametersFolder%" + BS + "PTfactor.mustcom.txt",
     "Must-commuter path factors. Cube's file says mustcom where the skim says mustcomm"),
    ("PTFactorAll", "File", "%ParametersFolder%" + BS + "PTfactor.txt",
     "All-modes path factors"),
])

section("Scenario Inputs|Network", [
    ("InputLinks", "File", "%InputFolder%" + BS + "networks" + BS + "Highway.dbd",
     "Scenario highway network, imported from ?_base.net"),
    ("InputTAZs", "File", "%InputFolder%" + BS + "tazs" + BS + "TAZ.dbd",
     "Zone layer. NO DATA BEHIND THIS: the delivery contains no zone .dbd. "
     "Zones live as the 2,315 centroid nodes of the highway network. Declared "
     "but unbound until a step needs zone GEOMETRY"),
    ("InputRoutes", "File",
     "%InputFolder%" + BS + "transit" + BS + "rts" + BS + "TransitRoutes.rts",
     "Route system built from ?_tranline.lin by dataprep rts0..rts4"),
    ("InputTransitGeo", "File",
     "%InputFolder%" + BS + "networks" + BS + "TransitGeo.dbd",
     "The line geography the route system sits on: Highway.dbd plus the "
     "transit-only, station and park-and-ride links Cube step 11 merges in. "
     "Built by dataprep geo1/geo2"),
])

section("Scenario Inputs|Tables", [
    ("TAZData", "File", "%InputFolder%" + BS + "tables" + BS + "TAZ21.dbf",
     "Zone attributes including the RAD district per zone"),
    ("TollTable", "File", "%InputFolder%" + BS + "tables" + BS + "tolls.bin",
     "Converted from tolls.csv (U-03). ABSENT for 2020 -- S-21"),
    ("TransitLanes", "File", "%InputFolder%" + BS + "tables" + BS + "transit_lanes.bin",
     "Converted from transit_lanes.csv (U-03)"),
    ("RADUserFee", "File", "%InputFolder%" + BS + "tables" + BS + "RAD_UserFee.bin",
     "Converted from RAD_UserFee.csv (U-03) -- D-09"),
    ("ExternalIXXI", "File", "%InputFolder%" + BS + "tables" + BS + "ixxi.dbf",
     "Thirty rows, one per gateway. 2020 BORROWS 2035's, which overstates a "
     "2020 gateway by roughly 4% on person trips and 20% on through trips -- "
     "S-21"),
    ("ThruTrips", "File", "%InputFolder%" + BS + "tables" + BS + "thru.dbf",
     "Sixty rows, gateway to gateway. 2020 BORROWS 2035's -- S-21"),
    ("PNRLots", "File", "%InputFolder%" + BS + "transit" + BS + "source" + BS + "PNR.dbf",
     "ZONE / PNRCAP / PRKCOST"),
    ("TransitLinks", "File", "%InputFolder%" + BS + "tables" + BS + "transit_links.bin",
     "Converted from ?_transit_links.csv"),
    ("StationLinks", "File", "%InputFolder%" + BS + "tables" + BS + "station_links.bin",
     "Converted from ?_station_links.csv. Borrowed from 2035 for 2020 -- S-01"),
    ("PTFare", "File", "%InputFolder%" + BS + "tables" + BS + "PTfare.txt", "Fare system"),
])

section("Scenario Inputs|Transit Supply", [
    ("TransitModeTable", "File",
     "%InputFolder%" + BS + "transit" + BS + "mode_table.bin",
     "ModeTable({TableName:}). One row per (Cube mode, fare system, TIMEFAC) "
     "triple -- S-06, S-09. Carries the four MODEUSED_* net-definition columns, "
     "which are the four Cube factor files"),
    ("TransitModeTransfer", "File",
     "%InputFolder%" + BS + "transit" + BS + "mode_transfer.bin",
     "ModeTransfers({TableName:}). Cube's FAREFROMFS matrix and its "
     "per-boarding BRDPEN, since TransCAD charges both once per path -- S-07"),
    ("TransitTimeFacFields", "File",
     "%InputFolder%" + BS + "transit" + BS + "timefac_fields.bin",
     "FieldName / Factor: one TT_<n> link field per distinct Cube LINE "
     "TIMEFAC. This is how a per-LINE factor reaches a per-LINK network -- S-09"),
    ("TransitXferWait@TrPer@", "File",
     "%InputFolder%" + BS + "transit" + BS + "xferwait_@trper@.bin",
     "TransferWaitTable for @trper@: Cube's XWAITCURVE pulse-node overrides, "
     "which outrank the half-headway default at the timed-transfer stations"),
])

section("Scenario Inputs|DaySim Raw", [
    ("RawParcels", "File", "%InputFolder%" + BS + "daysim" + BS + "raw_parcel.txt",
     "102 columns for 2035/2050; 2020 ships a .csv with 104 -- S-16"),
    ("RawHouseholds", "File", "%InputFolder%" + BS + "daysim" + BS + "raw_household.txt",
     "Read by Initialization step 6, by airport step 33, and by DaySim's raw "
     "conversion as RawHouseholdPath"),
    ("InputWorkerIXXIFractions", "File",
     "%InputFolder%" + BS + "daysim" + BS + "worker_ixxifractions.dat",
     "Would WIN over the computed file if ever staged again. Nothing is "
     "staged for any scenario since S-21 closed 2026-09-15: 2020 now has "
     "its own real ixxi.dbf, so step 19 computes this file for 2020 the "
     "same as 2035 and 2050. S-27 is the record of the recovered file "
     "that used to stand in, proved on 2105 of 2105 zones"),
    ("RawPersons", "File", "%InputFolder%" + BS + "daysim" + BS + "raw_person.txt",
     "Read ONLY by DaySim's raw conversion, as RawPersonPath. No converted "
     "step opens it, which is why it had no registry entry until the first "
     "DaySim run asked for it"),
])

section("Highway Network|Working Copies", [
    ("Links", "File", "%NetworkFolder%" + BS + "Highway.dbd",
     "The working highway network. Read and WRITTEN. Carries every period's "
     "loaded volume, time and V/C as AB_<per>_VOL / _TIME / _VC fields (U-01)"),
    ("TAZs", "File", "%OutputFolder%" + BS + "tazs" + BS + "TAZ.dbd",
     "Working zone layer. NO DATA -- see InputTAZs"),
    ("Routes", "File",
     "%OutputFolder%" + BS + "transit" + BS + "rts" + BS + "TransitRoutes.rts",
     "Working route system. Re-pointing a route system counts as mutation, so "
     "it happens on this copy and never on InputRoutes"),
    ("TransitGeo", "File", "%NetworkFolder%" + BS + "TransitGeo.dbd",
     "Working transit line geography. TransitSkimming rewrites its per-period "
     "link times from the loaded highway on every feedback iteration, which is "
     "a mutation, so it happens here and never on InputTransitGeo"),
    ("TollSegLength", "File", "%NetworkFolder%" + BS + "tollseg_length.bin",
     "TOLLSEG / TOLL_LEN / GP_LEN. Cube writes tollseg_length.csv and copies it "
     "nine times; one table replaces all nine"),
    ("HwyNet@Per@", "File", "%NetworkFolder%" + BS + "hwy_@per@.net",
     "Built highway network for the @per@ period"),
    ("TransitNet@TrPer@", "File", "%NetworkFolder%" + BS + "transit_@trper@.tnw",
     "Built transit network for @trper@. A .tnw bakes its link attribute "
     "VALUES at build time, where Cube keeps one network and selects the "
     "period with TRANTIME. Rebuilt every feedback iteration"),
    ("BikeNet", "File", "%NetworkFolder%" + BS + "bike07.net",
     "Bike network. Cube's capclass DELETE becomes Network.Create's Filter, "
     "and only zones 1-30 are designated centroids, which is what Cube's "
     "THRUNODE=31 does -- D-21"),
    ("TransitLoaded@TrPer@", "File",
     "%OutputFolder%" + BS + "trans.load.@trper@.bin",
     "Cube's `FILEO NETO = trans.load.@trper@.net`, the loaded transit "
     "network. TransCAD's PT assignment has no loaded-network output; its "
     "equivalent is the AGGREGATE LINK FLOW table, which is what this holds. "
     "S-30"),
])

section("Highway Network|Delay Function", [
    ("HwyVDF", "File", "%Base Folder%" + BS + "vdf" + BS + "sacsim.vdf",
     "The SACSIM volume-delay function: a customized conical, three variants by "
     "link class, each with a ceiling, plus an additive ramp delay. Built and "
     "verified against the deck's own TC[n]= expressions -- S-23"),
    ("HwyVDFFields", "array",
     '{"T0", "ASGNCAP", "SpdCurv", "RAMPMTR", "None"}',
     "The DelayFunction Fields list. POSITIONAL against the plugin's slot "
     "order, fixed in three places at once: sacsim.c's fieldname[], this "
     "array, and S-23. Slot 1 is T0, step 49's recomputed free-flow time, NOT "
     "FFTime and its 9999 dead-link sentinel -- D-37"),
    ("HwyVDFDefaults", "array", "{, , 1, 0, 0}",
     "The DelayFunction Defaults list, positional against the same slots"),
    ("HwyInfiniteCapacity", "double", "1e9",
     "Cube treats a link capacity of 0 as INFINITE; the plugin's lower bound "
     "is 1, so zero is carried as this instead. Measured on curve 3: at 1e9 a "
     "link carrying 50,000 vehicles comes out 1.0000066 x free flow. S-25"),
])

section("Highway Skims", [
    ("HwySkim@Per@V@N@", "File", "%SkimFolder%" + BS + "skim.auto.@per@.@n@.mtx",
     "Auto skim, @per@ period, VOT class @n@. Twelve cores"),
    ("HwySkim@Per@V@N@Old", "File",
     "%SkimFolder%" + BS + "skim.auto.@per@.@n@.old.mtx",
     "The prior iteration's copy, read only by the step 9 convergence report"),
    ("HwySkimOMX@Per@V@N@", "File", "%SkimFolder%" + BS + "skim.auto.@per@.@n@.omx",
     "The OMX export DaySim's roster reads. Row ORDER is the contract -- S-18"),
    ("DistanceSkim", "File", "%SkimFolder%" + BS + "skim.auto.distance.mtx",
     "Free-flow distance skim, built once before the loop"),
    ("BikeSkimWalk", "File", "%SkimFolder%" + BS + "_work.bike.walk.mtx",
     "Transient. The second PATHLOAD, minimising plain distance, whose one "
     "core becomes WALKDIST. Deleted once copied in"),
    ("BikeSkimOMX", "File", "%SkimFolder%" + BS + "skim.bike.omx",
     "The OMX export DaySim's roster reads: six of the seven cores by name. "
     "Row ORDER is the contract -- S-18"),
    ("BikeSkim", "File", "%SkimFolder%" + BS + "skim.bike.mtx",
     "Seven cores including WALKDIST"),
    ("TranSkim@TrPer@@Cls@", "File", "%SkimFolder%" + BS + "skim.tran.@trper@@cls@.mtx",
     "Transit skim, @trper@ period, @Cls@ path class. Cube's eleven cores "
     "under Cube's own names"),
    ("TranSkimOMX@TrPer@@OCls@", "File",
     "%SkimFolder%" + BS + "skim.tran.@trper@.@ocls@.omx",
     "The OMX export DaySim's roster reads. Fifteen, not twenty: Cube does "
     "not convert the general class. Row ORDER is the contract -- S-18"),
    ("PNRAirportSkim", "File", "%SkimFolder%" + BS + "skim.pnr.airport.mtx",
     "Ten cores. Read by airport steps 39 and 37"),
    ("ExpUtilTransitSkim", "File", "%SkimFolder%" + BS + "exputil.Tskim.mtx",
     "Two exponentiated generalized costs, step 30 -> steps 31 and 39"),
])

section("DaySim|Engine", [
    ("DaySimExe", "File",
     "%DaySimSupportFolder%" + BS + "software" + BS + "DaySim.exe",
     "The MIRROR, not the home, so everything DaySim touches is in this "
     "scenario's output tree"),
    # The DELIVERED configs, which live in the scenario INPUT tree. They are
    # inputs and nothing writes them, so they belong there rather than in the
    # run folder: `DaySim Write Config` copies each one into the run folder as
    # config.run1/run2.properties and appends its overrides there, so the file
    # DaySim actually reads is always beside it whatever the source path.
    # Declaring them under %DaySimRunFolder% instead made DaySim Check Layout
    # throw on a file nothing had ever put there.
    ("DaySimConfigWksLoc", "File",
     "%InputFolder%" + BS + "daysim" + BS + "config.sacsim.wkscloc.properties",
     "Delivered work and school location config. Copied into the run folder "
     "and overridden there; run five times on iteration 1"),
    ("DaySimConfigTrips", "File",
     "%InputFolder%" + BS + "daysim" + BS + "config.sacsim.trips.properties",
     "Delivered trips config. Copied into the run folder and overridden "
     "there; run once per feedback iteration"),
    ("SkimRoster", "File", "%InputFolder%" + BS + "daysim" + BS + "sacsim_roster_mat.csv",
     "The skim roster. Copied local because the config names it as .\\"),
    ("RosterCombinations", "File",
     "%DaySimSupportFolder%" + BS + "sacog_roster.combinations.csv",
     "Roster combinations"),
    ("TAZIndexes", "File", "%DaySimSupportFolder%" + BS + "sacog_taz_indexes.dat",
     "2,313 zones -- omits the two retired external stations 10 and 14"),
    ("DaySimLog", "File", "%DaySimSupportFolder%" + BS + "last-run.log",
     "DaySim writes it beside software\\, which is where Cube reads it from"),
])

section("DaySim|Raw Interface", [
    ("RawParcelPNR", "File", "%DaySimRunFolder%" + BS + "raw_parcel_pnr.txt",
     "Written by Initialization step 3 (Cube `print file=`, line 426)"),
    ("PNRNodes", "File", "%DaySimRunFolder%" + BS + "p_r_Nodes.dat",
     "Written by Initialization step 3, line 444. The one raw file the deck "
     "writes, and the one that is broken -- D-08"),
    ("PNRLookup", "File", "%DaySimRunFolder%" + BS + "p_r_lookup.dat",
     "Written by Initialization step 3, line 445"),
    ("WorkerIXXIFractions", "File",
     "%DaySimRunFolder%" + BS + "worker_ixxifractions.dat",
     "From ExternalModel. Feeds DaySim's IxxiPath key"),
])

section("DaySim|Shadow Prices", [
    ("ShadowPricesStart", "File",
     "%InputFolder%" + BS + "daysim" + BS + "shadow_prices_start.txt",
     "Seeds iteration 1. NOT IN THE DELIVERY -- I-16"),
    ("ShadowPrices", "File",
     "%DaySimRunFolder%" + BS + "working" + BS + "shadow_prices.txt",
     "The live shadow prices DaySim reads and rewrites"),
    ("ShadowPricesSave", "File",
     "%DaySimRunFolder%" + BS + "working" + BS + "shadow_prices_save.txt",
     "Saved before the trips run and restored after it"),
    ("ShadowPricesIter@N@", "File",
     "%DaySimRunFolder%" + BS + "working" + BS + "shadow_prices_@n@.txt",
     "One per work and school location pass, kept for inspection"),
    ("PNRShadowPrices", "File",
     "%DaySimRunFolder%" + BS + "working" + BS + "park_and_ride_shadow_prices.txt",
     "Park-and-ride shadow prices"),
    ("PNRShadowPricesSave", "File",
     "%DaySimRunFolder%" + BS + "working" + BS + "park_and_ride_shadow_prices_save.txt",
     "Saved and restored on the same schedule"),
])

section("DaySim|Outputs", [
    ("DaySimTrips", "File", "%DaySimRunFolder%" + BS + "_trip.tsv",
     "TAB delimited. Read TWICE by DaySimOutputs"),
    ("DaySimPersons", "File", "%DaySimRunFolder%" + BS + "_person.tsv", "TAB delimited"),
    ("DaySimHouseholds", "File", "%DaySimRunFolder%" + BS + "_household.tsv",
     "Written by DaySim. Read by nothing in the converted scope; the 2020 "
     "reference set's copy is what the run is validated against"),
    ("DaySimTours", "File", "%DaySimRunFolder%" + BS + "_tour.tsv",
     "Written by DaySim, read by nothing in the converted scope"),
    ("DaySimPersonDays", "File", "%DaySimRunFolder%" + BS + "_person_day.tsv",
     "Written by DaySim, read by nothing in the converted scope"),
    ("DaySimHouseholdDays", "File", "%DaySimRunFolder%" + BS + "_household_day.tsv",
     "Written by DaySim, read by nothing in the converted scope"),
])

section("External Model", [
    ("WorkPA", "File", "%DemandFolder%" + BS + "workpa.bin",
     "Cube workpa.txt. Read only by steps 18 and 19"),
    ("WorkerGravityDist", "File", "%DemandFolder%" + BS + "workers.gravitydist.mtx",
     "ONE core, WORKERS"),
    ("TripsExternal1", "File", "%DemandFolder%" + BS + "trips.external1.mtx",
     "Six cores"),
    ("TripsExternal", "File", "%DemandFolder%" + BS + "trips.external.mtx",
     "Four cores: xwk xpb xsh xsr"),
    ("IXXIMatrixText", "File", "%SummaryFolder%" + BS + "ixximat.txt",
     "Read by nothing -- I-22"),
    ("HBWTripsPerWorker", "double", "1.7",
     "Divides in step 17 and multiplies back in step 21"),
    ("IXXIFractionCap", "double", "0.9", "Cube's min(0.9, ...) on both fractions"),
    ("IXXIWriteFloor", "double", "0.00001",
     "Step 22's column-alignment guard -- I-22"),
    ("GravityIterations", "int", "25", "Cube MAXITERS=25"),
    ("GravityConvergence", "double", "0.001",
     "NOT Cube's criterion. Cube's is an absolute trips RMSE with no class "
     "equivalent -- S-20"),
    ("DeterrencePB", "double", "-0.0823", "Personal business deterrence"),
    ("DeterrenceSH", "double", "-0.0916", "Shopping deterrence"),
    ("DeterrenceSR", "double", "-0.0555", "Social and recreation deterrence"),
])

section("Airport Model|Files", [
    ("AirportHBTG", "File", "%DemandFolder%" + BS + "airporthbtg.bin",
     "Step 33 -> steps 34 and 35 (U-04)"),
    ("AirportTripEnds", "File", "%DemandFolder%" + BS + "tripends.airport.bin",
     "Step 34 -> steps 35 and 36"),
    ("AirportMC", "File", "%DemandFolder%" + BS + "airportmc.bin",
     "Step 37 -> step 38 (U-04)"),
    ("PNRTransitPerSkim", "File", "%DemandFolder%" + BS + "pnrtranperskj.airport.bin",
     "Step 39 -> step 40 (U-04)"),
    ("AirportAllocCompat", "File",
     "%DemandFolder%" + BS + "airportalloccompatibility.mtx", "Step 35 -> step 36"),
    ("AirportAllocWeight", "File", "%DemandFolder%" + BS + "airportallocweight.mtx",
     "Step 36 -> step 37"),
    ("TripsAirport", "File", "%DemandFolder%" + BS + "trips.airport.mtx",
     "Thirteen cores. Read by steps 39, 40 and 46"),
    ("PNRAutoPersonIK", "File", "%DemandFolder%" + BS + "pnrautopersik.airport.mtx",
     "Three cores. Read by step 46"),
    ("TransitTripsAirport", "File", "%DemandFolder%" + BS + "transittrips.airport.mtx",
     "Five cores, four of them zero"),
    ("TransitTripsAirportOD", "File",
     "%DemandFolder%" + BS + "transittrips.airportod.mtx", "Airport transit OD"),
])

section("Airport Model|Constants", [
    ("AirportZone", "int", "1283", "Hard coded three times in the deck"),
    ("AirportSurveyMaxRNO", "int", "786", 'Cube `jloop j=1,786`, "786=final rno"'),
    ("AirportAutoPeriod", "string", "md5",
     "Deck line 2353, perau. The LOWERCASE Cube period code: it names matrix "
     "CORES directly and is Pascal-cased for Args keys by Model Period Suffix"),
    ("AirportAutoVOTClass", "int", "1", "Every airport block reads class 1"),
    ("AirportTransitPeriod", "string", "md6", "Deck line 2352, pertr"),
    ("AirportGCScale", "double", "-0.07", "The exponent in steps 30 and 31"),
    ("AirportWtAutoTime", "double", "2", "Deck line 2386"),
    ("AirportWtWalkTime", "double", "2", "Deck line 2387. Added bare -- D-18"),
    ("AirportWtCost", "double", "0.09765",
     "= 1.75 * 5.58 / 100, deck line 2390"),
    ("AirportVehPerPers", "double", "0.57", "Deck line 2350"),
    ("AirportParkCharge", "double", "10.00", "Dollars, deck line 2861"),
    ("AirportWalkCrit", "double", "15", "Minutes, deck line 2862"),
    ("AirportOvernitePark", "int", "0", "Deck line 2863"),
    ("AirportTransitFareFactor", "double", "1.36", "Deck lines 2848 and 2855"),
    ("AirportIncomeCode50k", "int", "4",
     "Survey income CODE below which a household is under 50k"),
    ("AirportDowntownRAD", "int", "13", "The downtown non-home-based rate override"),
    ("AirportIPFIterations", "int", "9", "Cube's FRATAR default -- S-22"),
    ("AirportIPFConvergence", "double", "0.001",
     "Stands in for Cube MAXRMSE=10, which is an ABSOLUTE trips criterion with "
     "no class equivalent -- S-22"),
    ("AirportPNRWriteFloor", "double", "0.0001", "Step 39's write threshold"),
])

section("Auxiliary Demand", [
    ("CVTripEnds", "File", "%DemandFolder%" + BS + "tripends.cv.bin",
     "Cube `pao=`, line 3293"),
    ("TripsCV", "File", "%DemandFolder%" + BS + "trips.cv.mtx", "CV2X and CV3X"),
    ("TripsThru", "File", "%DemandFolder%" + BS + "trips.thru.mtx", "auxx and c3xx"),
    ("VehAux@Per@", "File", "%DemandFolder%" + BS + "veh.aux.@per@.mtx",
     "Five cores for the @per@ period"),
    ("CVTerminalTime", "double", "2",
     "A FLAT terminal time, unlike step 18's zone-specific one"),
])

section("DaySim Outputs", [
    ("WorkersStudentsByTAZ", "File", "%SummaryFolder%" + BS + "taz.bin",
     "Workers and students by zone, stamped per iteration"),
    ("AllTripsTable", "File", "%DemandFolder%" + BS + "alltrips.bin",
     "Read only by step 27"),
    ("AutoTrips@Per@Table", "File", "%DemandFolder%" + BS + "autotrips.@per@.bin",
     "Read only by step 28"),
    ("AutoTrips@Per@", "File", "%DemandFolder%" + BS + "autotrips.@per@.mtx",
     "Nine cores for the @per@ period"),
    ("PNRTrips", "File", "%DemandFolder%" + BS + "pnrtrips.bin", "Read by nothing"),
    ("PNRTotLoad", "File", "%SummaryFolder%" + BS + "pnr_tot_load.txt",
     "Cube `print file=`"),
])

section("Highway Assignment", [
    ("Veh@Per@", "File", "%DemandFolder%" + BS + "veh.@per@.mtx",
     "Fifteen cores. This iteration's demand for the @per@ period"),
    ("VehAvg@Per@", "File", "%DemandFolder%" + BS + "veh.avg.@per@.mtx",
     "The MSA-averaged demand actually assigned. Seeded with 15 zero cores by "
     "Initialization step 2 (U-02)"),
    ("VehAvg@Per@Previous", "File",
     "%DemandFolder%" + BS + "veh.avg.@per@.previous.mtx",
     "The MSA state carried in from the last iteration"),
    ("HwyFlow@Per@", "File", "%OutputFolder%" + BS + "flow_@per@.bin",
     "The assignment flow table for the @per@ period"),
    ("HwyIterLog@Per@", "File", "%SummaryFolder%" + BS + "hwyiter_@per@.bin",
     "Per-equilibrium-iteration convergence log. A TABLE: a .txt path fails "
     "validation"),
    ("NextToll@Per@", "File", "%OutputFolder%" + BS + "nexttoll_@per@.bin",
     "The toll optimizer's output, read by the apportioner"),
    ("TollLoops", "int", "5", "Cube `loop toop = 1,5`"),
    ("TollChangeThreshold", "double", "0.05",
     "Dollars. The deck records the change from 0.50 to 0.05"),
    ("TollIncrement", "double", "2.0", "The escalation factor"),
    ("TollAvgVOT", "double", "17.80",
     "Dollars per hour. The toll optimizer's own value of time, which is none "
     "of the three assignment classes"),
    ("TollMaxVOC", "double", "0.8", "The congestion test in the escalation branch"),
    ("TollDAtoCV", "double", "1.5",
     "The commercial toll is this times the drive-alone toll, capped. It is "
     "not optimized independently -- that block is commented out in the deck"),
])

section("Transit Demand and Assignment", [
    ("TripTable", "File", "%DemandFolder%" + BS + "trip.bin",
     "DaySim trips as a table, Cube ?_trip.dbf"),
    ("TransitTrips@TrPer@Tab", "File",
     "%DemandFolder%" + BS + "transittrips.@trper@.bin", "Transit trips table"),
    ("TransitTrips@TrPer@", "File",
     "%DemandFolder%" + BS + "transittrips.@trper@.mtx", "Four cores"),
    ("TransitTripsAll", "File", "%DemandFolder%" + BS + "transittrips.all.bin",
     "All transit trips"),
    ("TransitLinkFlow@TrPer@", "File",
     "%OutputFolder%" + BS + "trans.link.@trper@.bin", "Transit link flows"),
    ("TransitReport@TrPer@", "File",
     "%SummaryFolder%" + BS + "trans.load.@trper@.bin",
     "Cube's `FILEO REPORTO`, a formatted text report, as a native summary "
     "table. All four path classes append into one file per period, which is "
     "what Cube's single four-class run produces. U-18"),
    ("TransitOnOff@TrPer@", "File",
     "%OutputFolder%" + BS + "trans.onoff.@trper@.bin",
     "Cube's `onoffs=Y`: boardings and alightings at every route stop, "
     "summed over the four path classes and split by how the rider reached "
     "the stop. PostProcess's station summary reads the split"),
    ("TransitWalkFlow@TrPer@", "File",
     "%OutputFolder%" + BS + "trans.walk.@trper@.bin",
     "Walk-leg flows by link and direction, summed over the four path "
     "classes. Cube carries these as mode-12 and mode-13 rows inside "
     "trans.link.@trper@.dbf; TransCAD keeps them separate. S-29"),
    ("TransitLinkFlowAll", "File", "%OutputFolder%" + BS + "trans.link.all.bin",
     "Transit link flows, all periods"),
    ("LineSummary", "File", "%SummaryFolder%" + BS + "line_summary.bin",
     "Route-level boardings summary"),
    ("StationSummary", "File", "%SummaryFolder%" + BS + "sta_summary.bin",
     "Cube's sta_summary.txt, a fixed-width text file, as a named table. "
     "One row per light-rail station node -- U-20"),
])

section("Bike and Post Process", [
    ("DailyVMTTable", "File", "%SummaryFolder%" + BS + "daynet_vmt.bin",
     "Daily VMT by county, from the RAD link attribute -- D-01"),
    ("TripsWithSkims", "File", "%OutputFolder%" + BS + "trips_with_skims.bin",
     "DaySim trips with skim values attached"),
])

# --------------------------------------------------------------------------
# COMPANION REPORTS -- the two hand-run .S scripts, S-34.
#
# NOT part of a model run. `Companion Reports` ships in
# `Args.[Disable Steps]` and only executes when a modeller enables it, which
# reproduces what these scripts ARE: neither is invoked by the master deck,
# there is no shell escape naming either one, and neither is among the deck's
# 64 RUN PGM blocks. They are post-processing somebody runs by hand.
#
# THE SECOND SKIM IS THE REASON IT IS OPT-IN. `attach skims to trips` builds
# its own nine-period, nine-core auto skim on constants that are NOT the
# model's: cost per mile 0.181 in the peaks and 0.16 off peak against
# `Args.AutoCostPerMile`, and a value of time of 60/17.80 against
# `Args.VOT`. Reproducing that faithfully means the model carries a second,
# parallel auto skim that contradicts its own. Running it on every pass would
# add nine skims and a 9.5-million-row join to a ten-hour run, for outputs
# nothing else reads. Opt-in keeps the arithmetic faithful and the cost off
# the default path.
#
# The constants live in this section rather than in Model Constants for the
# same reason: they belong to that script, not to this model, and putting
# them beside `AutoCostPerMile` would invite someone to reconcile the two.
# --------------------------------------------------------------------------
section("Companion Reports", [
    ("CompanionSkimH07", "File", "%SkimFolder%" + BS + "tempsk.h07.mtx",
     "Companion auto skim, @per@ period. NINE cores: da/s2/s3 x time/dist/"
     "congested-dist. Cube `tempsk@per@.mat`. A SECOND skim, on that "
     "script's own constants -- see the section note"),
    ("CompanionSkimH08", "File", "%SkimFolder%" + BS + "tempsk.h08.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimH09", "File", "%SkimFolder%" + BS + "tempsk.h09.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimMd5", "File", "%SkimFolder%" + BS + "tempsk.md5.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimH15", "File", "%SkimFolder%" + BS + "tempsk.h15.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimH16", "File", "%SkimFolder%" + BS + "tempsk.h16.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimH17", "File", "%SkimFolder%" + BS + "tempsk.h17.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimEv2", "File", "%SkimFolder%" + BS + "tempsk.ev2.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("CompanionSkimN11", "File", "%SkimFolder%" + BS + "tempsk.n11.mtx",
     "Companion auto skim, @per@ period. Nine cores"),
    ("IXXITazTable", "File", "%SummaryFolder%" + BS + "ixxi_taz.bin",
     "Cube `ixxi_taz.dbf`. Fourteen columns of external-trip zonal "
     "indicators. Carries D-42: its ix_* columns understate evening "
     "shared-ride travel"),
    ("CVehTazTable", "File", "%SummaryFolder%" + BS + "cveh_taz.bin",
     "Cube `cveh_taz.dbf`. Nine columns of commercial-vehicle zonal "
     "indicators, two- and three-axle"),
    ("CompanionCostPerMilePeak", "double", "0.181",
     "Inline in `attach skims to trips` for the six peak periods. NOT "
     "Args.AutoCostPerMile: 2050 runs the model at 0.1856 and this at 0.181"),
    ("CompanionCostPerMileOffPeak", "double", "0.16",
     "The same constant for md5/ev2/n11. It has no counterpart anywhere "
     "else in the model"),
    ("CompanionVOT", "double", "17.80",
     "`ivot = 60/17.80`, commented in the source as \"17.80 average VOT from "
     "tolling update\". Args.VOT is 6.13 and is a different quantity used a "
     "different way; these are not reconcilable and are not reconciled"),
    ("CompanionTollPerception", "double", "150.0",
     "The no-toll class's toll perception factor. Inert here because this "
     "script only ever runs its tolled class (`tnt=1`), so the branch that "
     "reads it cannot be taken. Carried so the dead branch is visible"),
])

section("Reports and Logs", [
    # These two are TABLES, not logs, which is why they are .bin and the
    # other entries in this section are .txt. Cube writes both with
    # `print file=` as fixed-width text read back by COLUMN POSITION, and
    # U-04 makes them named tables because both ends are ours. Every reader
    # opens them with CreateObject("Table", {FileName: ...}) and the writer
    # uses Table.Export, which writes .bin / .csv / .xls / .xlsx and NOT
    # .txt -- a .txt here fails at run time with "SetView returned an error".
    ("ZonalHHSums", "File", "%SummaryFolder%" + BS + "tazhhsums.bin",
     "Cube `print file=` tazhhsums.txt, line 536. A TABLE (U-04)"),
    ("ZonalSummary15", "File", "%SummaryFolder%" + BS + "tazsumdata_15.bin",
     "Cube `print file=` tazsumdata_15.txt, line 603. A TABLE (U-04)"),
    ("SkimDeltaLog", "File", "%SummaryFolder%" + BS + "skimdeltas.txt",
     "Step 9's per-period skim change report, appended"),
    ("ConvergenceStats", "File", "%SummaryFolder%" + BS + "convergencestats.txt",
     "Appended per period per feedback iteration"),
    ("PersonTripsLog", "File", "%SummaryFolder%" + BS + "persontripslog.txt", "Appended"),
    ("VehTripsLog", "File", "%SummaryFolder%" + BS + "vehtripslog.txt", "Appended"),
])

# The model-output dashboard (src\Dashboard.rsc). The library is shared by
# every scenario, one package per scenario folder name. The producer paths
# point at a sibling ABM_Dashboard checkout while the product is a prototype;
# a delivered model repoints them at the compiled dashboard.exe and its
# project folder.
section("Dashboard", [
    ("DashboardBuild", "int", "1",
     "1 rebuilds this scenario's dashboard package at the end of Post Process "
     "(a few minutes); 0 skips it"),
    ("DashboardLibrary", "Folder", "%ScenariosFolder%" + BS + "_dashboard_library",
     "The dashboard library: one data package per scenario, plus the viewer "
     "(index.html, _viewer). Shown in a window beside the flowchart"),
    ("DashboardProgram", "File",
     "%Base Folder%" + BS + ".." + BS + "ABM_Dashboard" + BS + "dashboard.py",
     "The dashboard producer: dashboard.exe, or dashboard.py (run with py)"),
    ("DashboardProject", "File",
     "%Base Folder%" + BS + ".." + BS + "ABM_Dashboard" + BS + "projects" + BS
     + "sacsim23" + BS + "project.json",
     "The producer's SACSIM23 project config"),
    ("DashboardSupplyConfig", "File",
     "%Base Folder%" + BS + ".." + BS + "ABM_Dashboard" + BS + "adapters" + BS
     + "transcad" + BS + "sacsim23.json",
     "The link-geometry export config (read by GISDK, the one step that "
     "needs TransCAD)"),
])


# --------------------------------------------------------------------------

def expand(name, value):
    """One declaration -> its concrete members, as (name, value) pairs."""
    out = [(name, value)]

    def sub(pairs, name_tok, val_tok, members):
        nxt = []
        for n, v in pairs:
            if name_tok in n:
                for key, fval in members:
                    nxt.append((n.replace(name_tok, key),
                                v.replace(val_tok, fval)))
            else:
                nxt.append((n, v))
        return nxt

    out = sub(out, "@Per@", "@per@", [(pascal(p), p) for p in PERIODS])
    out = sub(out, "@TrPer@", "@trper@", [(pascal(p), p) for p in TRPERIODS])
    out = sub(out, "@Cls@", "@cls@",
              [(k, ("." + v) if v else "") for k, v in CLASSES.items()])
    out = sub(out, "@OCls@", "@ocls@", list(OMXCLASSES.items()))
    if any("ShadowPricesIter" in n for n, _ in out):
        out = sub(out, "@N@", "@n@", [(str(i), str(i)) for i in SPITER])
    else:
        out = sub(out, "@N@", "@n@", [(str(i), str(i)) for i in VOT])
    return out


def render():
    lines = [
        "// ==========================================================================",
        "// sacsim23.parameters -- the Args schema",
        "//",
        "// GENERATED by dataprep/gen_parameters.py from ARGS_REGISTRY.md. The",
        "// families (27 highway skims, 27 OMX exports, 20 transit skims, and nine",
        "// each of several per-period matrices and tables) are expanded",
        "// mechanically, because a transposed period suffix in a path is silent.",
        "//",
        "// Editing this file by hand is fine; regenerating discards those edits.",
        "// validation/audit_parameters.py checks this file against the step code",
        "// and never rewrites it.",
        "//",
        "// File names reproduce Cube's exactly so a converted output and a Cube",
        "// output compare by name. Only extensions move: .mat -> .mtx, and a .dbf",
        "// the model WRITES becomes .bin (a .dbf it READS keeps its extension).",
        "// ==========================================================================",
        "",
    ]
    count = 0
    for title, rows in SECTIONS:
        lines.append('Section = "%s"' % title)
        lines.append("")
        for name, typ, value, desc in rows:
            for cname, cvalue in expand(name, value):
                key = cname if cname.startswith("[") else cname
                if typ in ("hidden", "array", "int", "double"):
                    val = cvalue
                else:
                    val = '"' + cvalue.replace(BS, BS + BS) + '"'
                # A Description needs its backslashes doubled exactly like a
                # Value: the quoted strings in this file follow GISDK
                # string-literal escaping, and a lone backslash in prose
                # breaks the entry. Escaping both on ONE code path is the
                # point of doing it here, because nothing downstream catches
                # it: rscc cannot compile a .parameters at all (it fails on
                # the first `Section = ` line), so the compile gate is not a
                # backstop, and the failure surfaces only at model open as
                # "Error compiling files of type Parameters", against a
                # generated .rsc whose line numbers match nothing here.
                safe_desc = desc.replace(BS, BS + BS).replace('"', "'")
                lines.append(
                    '    Args.%s = { "Type": "%s", "Value": %s, "Description": "%s" }'
                    % (key, typ, val, safe_desc))
                count += 1
        lines.append("")
    return chr(10).join(lines), count


def code_args():
    """Every Args name the nine step files reference, via the skill's scanner."""
    src = sorted((ROOT / "src").glob("*.rsc"))
    res = subprocess.run(
        [sys.executable, str(SKILL / "scan_args.py"), "--json"] + [str(p) for p in src],
        capture_output=True, text=True, check=True)
    import json
    data = json.loads(res.stdout)
    return set(data["union"]["keys"]), data["union"]["computed"]


def main():
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    text, count = render()

    declared = set()
    for _, rows in SECTIONS:
        for name, _t, value, _d in rows:
            for cname, _cv in expand(name, value):
                declared.add(cname)

    # A GISDK STRING LITERAL CANNOT EXCEED 254 DECODED CHARACTERS. This is
    # not our finding: the gisdk skill's `language/compile_errors.md` carries
    # it under "String constant is too long", bisected twice, and it names a
    # `.parameters` Description as the most common place it bites. We
    # re-derived it the slow way by not grepping that page first.
    #
    # DECODED, not raw source: an escape such as `\` counts as the ONE
    # character it decodes to, so a Value full of doubled backslashes is
    # shorter than it looks and counting raw would reject legal paths.
    # The lengths below are therefore measured on the UNESCAPED text, which
    # is what these tuples already hold -- the doubling happens later, at
    # render time.
    #
    # Checked HERE because nothing downstream catches it: rscc cannot compile
    # a .parameters at all, so the compile gate is blind, and the failure
    # surfaces at model open as the generic "Some source code files cannot be
    # compiled". A 274-character Description got through once and cost a run.
    MAX_LITERAL = 254
    too_long = []
    for title, rows in SECTIONS:
        for name, typ, value, desc in rows:
            if len(desc) > MAX_LITERAL:
                too_long.append(("Description", name, len(desc)))
            if typ not in ("hidden", "array", "int", "double")                     and len(value) > MAX_LITERAL:
                too_long.append(("Value", name, len(value)))
    if too_long:
        print("REFUSING TO WRITE -- %d string literal(s) over %d characters:"
              % (len(too_long), MAX_LITERAL))
        for what, name, n in too_long:
            print("   Args.%-24s %s is %d chars" % (name, what, n))
        return 1

    literal, computed = code_args()
    # Framework-reserved: referenced by the engine, never by our code.
    missing = sorted(k for k in literal if k not in declared
                     and "[" + k + "]" not in declared)
    if missing:
        print("REFUSING TO WRITE -- %d Args used in code are not declared:" % len(missing))
        for m in missing:
            print("   Args." + m)
        return 1

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(text + chr(10), encoding="utf-8")
    print("wrote %s" % out_path)
    print("  %d parameters in %d sections" % (count, len(SECTIONS)))
    print("  every one of the %d literal Args in src/*.rsc is declared" % len(literal))
    print("  %d computed Args.(expr) forms -- checked by validation/audit_parameters.py"
          % len(computed))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
