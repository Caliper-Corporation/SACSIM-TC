"""Reconstruct DaySim's transit walk term and isolate Cube's skim cores.

WHY THIS EXISTS
---------------
`from_client\\DaySim Outs\\_trip.bin` is the only external, Cube-produced
reference for SACSIM's transit level of service (ROADMAP 4.8). Each transit
trip record carries

    travtime = ivtime + iwaittime + xwaittime + originWalk + destinationWalk

where the first three are read RAW and UNWEIGHTED out of the Cube skim for
that trip's path type and period, and the last two are computed by DaySim
itself from parcel-to-stop distances -- not from Cube's `walk` skim core,
which DaySim never reads.

Subtract the two walk terms and what remains is the sum of exactly three Cube
skim cores on a real O-D pair. That is the numeric target this file produces.

THE RULE, TRANSCRIBED FROM THE SOURCE
-------------------------------------
`DaySim/PathTypeModels/PathTypeModel.cs`, `GetTransitWalkTime`:

    walkDist = parcel.DistanceToLocalBus            # default, any submode
    altDist  = DistanceToLightRail    if pathType == LightRail
               DistanceToExpressBus   if pathType == PremiumBus
               DistanceToCommuterRail if pathType == CommuterRail
               DistanceToFerry        if pathType == Ferry
               -1                     otherwise (incl. LocalBus)

    if (altDist >= 0 and altDist < walkDist) or \
       (boardings < SINGLE_BOARDING_LIMIT and altDist >= 0
        and altDist < WALK_ACCESS_DIRECT_LIMIT):
        walkDist = altDist

    return walkDist * WALK_MINUTES_PER_MILE  if 0 <= walkDist < WALK_ACCESS_DISTANCE_LIMIT
           else -1                            # -1 means the path is unavailable

and `RunSimpleWalkTransitModel`:

    originWalkTime      = GetTransitWalkTime(originParcel,      pathType, Boardings1)
    destinationWalkTime = GetTransitWalkTime(destinationParcel, pathType, Boardings2)
    pathTime            = transitPath.Time + originWalkTime + destinationWalkTime

THREE THINGS THE CALLER DOES THAT ARE EASY TO MISS
--------------------------------------------------
1.  `TripWrapper.GetTripModeImpedance` passes `minute2 = -parkTime2`, which is
    never positive, so `returnTime > 0` is false on every trip-level call.
    The return-direction skim reads drop out and the walk terms are NOT
    doubled. `Boardings2` is therefore 0 on every trip.

2.  `IsHalfTourFromOrigin` swaps the parcels INSIDE the wrapper:

        origin      = IsHalfTourFromOrigin ? DestinationParcel : OriginParcel
        destination = IsHalfTourFromOrigin ? OriginParcel      : DestinationParcel

    **Do NOT re-apply that swap to the exported record.** DaySim simulates an
    outbound half-tour in reverse, so the wrapper's own Origin/Destination are
    in SIMULATION order and this ternary restores travel order -- but `opcl` /
    `dpcl` are written to `_trip.bin` already in travel order, so swapping on
    `half == 1` double-applies it.

    Settled by measurement, not by reading, because the source alone is
    genuinely ambiguous about what the exporter writes. Both variants were run
    over all 91,053 usable trips against the ceiling test below:

        swap on   ambiguous 16,989 (18.7%)   violations 36
        swap off  ambiguous 14,557 (16.0%)   violations  0

    Zero against 36 is not a marginal preference. Swap off.

3.  The origin end is passed `Boardings1`, which is Cube's `nboard` skim value
    and is exactly what we do not have. The destination end is passed
    `Boardings2 = 0`, which always satisfies the boarding test.

    The `boardings` term only decides anything when the FIRST clause is false
    and the second could be true, i.e. when

        altDist >= walkDist  and  0 <= altDist < WALK_ACCESS_DIRECT_LIMIT

    Outside that window the walk term is fully determined by parcel data. Rows
    inside it are emitted with `walk_lo` / `walk_hi` and `ambiguous = 1`, never
    with a guessed value.

VALIDATION BUILT IN
-------------------
The reconstruction is testable without any model run, because DaySim applies a
hard availability ceiling to the same quantity we are isolating:

    PathImpedance_AvailablePathUpperTimeLimit = 180.0

is tested against `path.Time`, which is precisely `travtime - walk`. So every
row must satisfy `0 < (travtime - walk) <= 180`. Rows that violate it are
counted and reported; a nonzero rate means the reconstruction is wrong, not
that the data is.

Because ambiguous rows carry an INTERVAL rather than a point, the test is that
the interval must contain a feasible value -- `resid_hi > 0` and
`resid_lo <= 180` -- not that both endpoints are feasible. Testing the
endpoints instead flags every ambiguous row whose interval merely straddles
the bound, which is a property of our uncertainty and not an error.

Usage:
    python ref_walk_term.py            # 2020 reference run, writes the CSV
    python ref_walk_term.py --check    # validation summary only, no output file
"""

import csv
import os
import struct
import sys
from collections import Counter

# ---------------------------------------------------------------- paths

ROOT = r"C:\projects\SACOG"
TRIP_BIN = os.path.join(ROOT, "from_client", "DaySim Outs", "_trip.bin")
PARCEL_CSV = os.path.join(ROOT, "from_client", "SACSIM inputs", "2020_raw_parcel.csv")
PERSON_TSV = os.path.join(ROOT, "from_client", "DaySim Outs", "_person.tsv")
OUT_CSV = os.path.join(ROOT, "working", "analysis", "daysim_transit_reference.csv")

# `_trip.bin` is not the only delivered DaySim output, and the rest of them are
# oracles too. `_person.tsv` carries `pptyp`, the person type, which is what
# decides whether a trip paid a discounted fare -- and the fare comparison is
# uninterpretable without it, because `travcost` records what THAT PERSON paid.
# Joining it costs one pass over 2.5M rows, about seven seconds.
#
# The type CODES are deliberately not hardcoded to a discount rule here. Which
# types SACSIM discounts is derived from the fare comparison itself, in
# score3_score.py, so the reference stays a statement of what DaySim recorded
# rather than an assumption about what it meant.
PNO_MAX = 20  # pno runs 1..16 in this run; 20 keeps the packed key unambiguous


def load_person_types():
    """(hhno, pno) packed -> pptyp, for every person in the run."""
    types = {}
    with open(PERSON_TSV, newline="") as fh:
        rd = csv.DictReader(fh, delimiter="\t")
        for r in rd:
            pno = int(r["pno"])
            if pno >= PNO_MAX:
                raise SystemExit(
                    "pno %d meets the packing bound of %d; raise PNO_MAX"
                    % (pno, PNO_MAX))
            types[int(r["hhno"]) * PNO_MAX + pno] = int(r["pptyp"])
    return types

# ------------------------------------------- config, from the delivered run
# config.sacsim.trips.properties. Every one of these is read, not assumed.
# `PathImpedance_WalkMinutesPerDistanceUnit` is unset, so Global.cs falls back
# to `PathImpedance_WalkMinutesPerMile`, and the parcel distances are in miles
# (82.4% of parcels sit under the 2.0 limit, and 2.0 x 20 = 40 minutes, which
# is exactly Cube's own access MAXCOST -- two independent confirmations).
WALK_MINUTES_PER_MILE = 20.0
WALK_ACCESS_DISTANCE_LIMIT = 2.0
WALK_ACCESS_DIRECT_LIMIT = 1.0
SINGLE_BOARDING_LIMIT = 1.1
AVAILABLE_PATH_UPPER_TIME_LIMIT = 180.0

NO_SERVICE = 999.0  # the parcel file's own sentinel; fails the limit test anyway
DEFAULT_VALUE = -1.0  # DaySim Constants.DEFAULT_VALUE

# ------------------------------------------------- _trip.bin record layout
# Offsets are 1-based in the paired _trip.DCB; these are 0-based.
REC = 187
OFF = {
    "hhno": 8,       # I4  with pno, the join key into _person.tsv
    "pno": 12,       # I4  1..16 in this run
    "half": 24,      # I4  1 = OriginToDestination, 2 = DestinationToOrigin
    "dpurp": 40,     # I4  10 = ChangeMode, the park-and-ride transfer
    "opcl": 52,      # I4
    "otaz": 56,      # I4
    "dpcl": 60,      # I4
    "dtaz": 64,      # I4
    "mode": 68,      # I4  6 = transit
    "pathtype": 72,  # I4  3 local-bus, 4 light-rail, 5 premium-bus
    "deptm": 80,     # I4  minute of day
    "travtime": 92,  # R8
    "travcost": 100, # R8
    "travdist": 108, # R8  NB: the HOV2 AUTO skim, not a transit distance
    "trexpfac": 124, # I4
}
MODE_TRANSIT = 6
PURPOSE_CHANGE_MODE = 10

# PARK-AND-RIDE LEGS ARE EXCLUDED, and the two exclusions are one phenomenon.
#
# `TripWrapper.GetTripModeImpedance` branches before it ever reaches the path
# model: a transit trip whose DestinationPurpose is ChangeMode takes
#
#     modeImpedance.TravelTime = Tour.ParkAndRideTransitTime / 2.0
#
# so its `travtime` is half a TOUR-level quantity, not the sum this file
# decomposes. Those legs must go regardless of anything else.
#
# Separately, 61 parcel ids in the trip file (230400302-230400365) exist in
# neither `2020_raw_parcel.csv` nor `2035_raw_parcel.txt`, both of which stop
# at 230400300. They are the park-and-ride lot pseudo-parcels, and the
# crosstab proves it rather than assuming it: of 100,323 transit trips, every
# single trip referencing an unknown parcel is either a ChangeMode leg (4,204)
# or a work leg departing one (4,204). No other purpose is affected at all.
#
# So both exclusions remove the same 8,408 park-and-ride legs, 8.4% of transit
# trips. This is a PROPERTY OF THE REFERENCE, not a data gap: park-and-ride
# level of service is out of scope for a walk-transit skim comparison.

# DaySim PathTypes, confirmed against sacsim_roster_mat.csv, which declares
# exactly three transit path types in this order.
PT_LOCAL_BUS = 3
PT_LIGHT_RAIL = 4
PT_PREMIUM_BUS = 5
PT_NAME = {PT_LOCAL_BUS: "local-bus", PT_LIGHT_RAIL: "light-rail", PT_PREMIUM_BUS: "premium-bus"}

# Cube PT user class each path type reads, for the eventual comparison.
PT_CUBE_CLASS = {PT_LOCAL_BUS: "onlyloc", PT_LIGHT_RAIL: "mustrail", PT_PREMIUM_BUS: "mustcomm"}

# Transit skim periods, from the roster's start/end minutes. The trip record's
# own TimePeriod field is the NINE-period HIGHWAY code and must not be used.
# The late-night band 1380-299 is coded null: no transit skim exists.
TRANSIT_PERIODS = [
    ("am4", 300, 539),
    ("md6", 540, 899),
    ("pm3", 900, 1079),
    ("ev2", 1080, 1199),
    ("ni9", 1200, 1379),
]


def transit_period(minute):
    """Roster period for a departure minute, or None for the late-night gap."""
    for name, lo, hi in TRANSIT_PERIODS:
        if lo <= minute <= hi:
            return name
    return None


def load_parcels(path):
    """parcel id -> (dist_lbus, dist_ebus, dist_crt, dist_lrt, dist_fry), miles."""
    with open(path, newline="") as fh:
        rdr = csv.reader(fh)
        hdr = next(rdr)
        ix = {n: hdr.index(n) for n in
              ("parcelid", "dist_lbus", "dist_ebus", "dist_crt", "dist_lrt", "dist_fry")}
        out = {}
        for row in rdr:
            out[int(row[ix["parcelid"]])] = (
                float(row[ix["dist_lbus"]]),
                float(row[ix["dist_ebus"]]),
                float(row[ix["dist_crt"]]),
                float(row[ix["dist_lrt"]]),
                float(row[ix["dist_fry"]]),
            )
    return out


def alt_distance(dists, pathtype):
    """The submode-specific distance, or DEFAULT_VALUE where the path type has none."""
    lbus, ebus, crt, lrt, fry = dists
    if pathtype == PT_LIGHT_RAIL:
        return lrt
    if pathtype == PT_PREMIUM_BUS:
        return ebus
    # LocalBus and anything else fall to the else branch in the source.
    return DEFAULT_VALUE


def walk_time(dists, pathtype, boardings):
    """GetTransitWalkTime. Returns minutes, or DEFAULT_VALUE if unavailable."""
    walk_dist = dists[0]  # DistanceToLocalBus, the default for any submode
    alt = alt_distance(dists, pathtype)

    substitute = (alt >= 0 and alt < walk_dist) or (
        boardings < SINGLE_BOARDING_LIMIT and alt >= 0 and alt < WALK_ACCESS_DIRECT_LIMIT
    )
    if substitute:
        walk_dist = alt

    if 0 <= walk_dist < WALK_ACCESS_DISTANCE_LIMIT:
        return walk_dist * WALK_MINUTES_PER_MILE
    return DEFAULT_VALUE


def walk_time_bounds(dists, pathtype):
    """Origin end, where `boardings` is Cube's unknown nboard.

    Returns (lo, hi, ambiguous). When the boardings test cannot change the
    outcome, lo == hi and ambiguous is False.
    """
    with_sub = walk_time(dists, pathtype, 0.0)                       # boardings test passes
    without_sub = walk_time(dists, pathtype, SINGLE_BOARDING_LIMIT)  # boardings test fails
    if with_sub == without_sub:
        return with_sub, with_sub, False
    return min(with_sub, without_sub), max(with_sub, without_sub), True


def main(argv):
    check_only = "--check" in argv

    print("loading parcels ...", flush=True)
    parcels = load_parcels(PARCEL_CSV)

    print("loading person types ...", flush=True)
    person_types = load_person_types()
    print(f"  {len(person_types):,} persons", flush=True)
    print(f"  {len(parcels):,} parcels")

    n_records = os.path.getsize(TRIP_BIN) // REC
    print(f"scanning {n_records:,} trip records ...", flush=True)

    rows = []
    stat = Counter()
    by_pt = Counter()
    resid_by_pt = {}
    widths = []

    with open(TRIP_BIN, "rb") as fh:
        while True:
            blk = fh.read(REC * 60000)
            if not blk:
                break
            for i in range(0, len(blk) - REC + 1, REC):
                if struct.unpack_from("<i", blk, i + OFF["mode"])[0] != MODE_TRANSIT:
                    continue
                stat["transit"] += 1

                pt = struct.unpack_from("<i", blk, i + OFF["pathtype"])[0]
                if pt not in PT_NAME:
                    stat["pathtype_out_of_range"] += 1
                    continue

                if struct.unpack_from("<i", blk, i + OFF["dpurp"])[0] == PURPOSE_CHANGE_MODE:
                    stat["park_and_ride_changemode"] += 1
                    continue

                hhno = struct.unpack_from("<i", blk, i + OFF["hhno"])[0]
                pno = struct.unpack_from("<i", blk, i + OFF["pno"])[0]
                half = struct.unpack_from("<i", blk, i + OFF["half"])[0]
                opcl = struct.unpack_from("<i", blk, i + OFF["opcl"])[0]
                dpcl = struct.unpack_from("<i", blk, i + OFF["dpcl"])[0]
                otaz = struct.unpack_from("<i", blk, i + OFF["otaz"])[0]
                dtaz = struct.unpack_from("<i", blk, i + OFF["dtaz"])[0]
                deptm = struct.unpack_from("<i", blk, i + OFF["deptm"])[0]
                travtime, travcost, travdist = struct.unpack_from("<ddd", blk, i + OFF["travtime"])
                trexpfac = struct.unpack_from("<i", blk, i + OFF["trexpfac"])[0]

                # No half-tour swap: the exported record is already in travel
                # order. See note 2 in the module docstring -- measured, 0
                # violations against 36. `half` is read only for the report.
                p_org, p_dst = opcl, dpcl
                z_org, z_dst = otaz, dtaz
                stat["half_from_origin"] += (half == 1)

                d_org = parcels.get(p_org)
                d_dst = parcels.get(p_dst)
                if d_org is None or d_dst is None:
                    # A park-and-ride lot pseudo-parcel; see the note above.
                    stat["park_and_ride_lot_leg"] += 1
                    continue

                # Destination end: Boardings2 is 0 on every trip-level call.
                w_dst = walk_time(d_dst, pt, 0.0)
                # Origin end: Boardings1 is Cube's nboard, unknown.
                w_org_lo, w_org_hi, ambiguous = walk_time_bounds(d_org, pt)

                if w_dst == DEFAULT_VALUE or w_org_lo == DEFAULT_VALUE:
                    # DaySim would have called the path unavailable, yet it
                    # chose transit. Means our parcel file is not the one the
                    # run used, or a parcel id has moved.
                    stat["walk_unavailable"] += 1
                    continue

                period = transit_period(deptm)
                if period is None:
                    stat["late_night_no_skim"] += 1
                    continue

                walk_lo = w_org_lo + w_dst
                walk_hi = w_org_hi + w_dst
                # Larger walk -> smaller residual, hence the crossed naming.
                resid_hi = travtime - walk_lo
                resid_lo = travtime - walk_hi

                stat["kept"] += 1
                by_pt[pt] += 1
                if ambiguous:
                    stat["ambiguous_boardings"] += 1
                    widths.append(walk_hi - walk_lo)

                # The test that validates the whole reconstruction. Interval
                # form: the row fails only if NO value in [resid_lo, resid_hi]
                # is feasible.
                if resid_hi <= 0:
                    stat["VIOLATION_nonpositive"] += 1
                if resid_lo > AVAILABLE_PATH_UPPER_TIME_LIMIT:
                    stat["VIOLATION_over_ceiling"] += 1

                resid_by_pt.setdefault(pt, []).append(resid_hi if not ambiguous else (resid_lo + resid_hi) / 2)

                if not check_only:
                    rows.append((
                        z_org, z_dst, p_org, p_dst, PT_NAME[pt], PT_CUBE_CLASS[pt], period, deptm,
                        f"{travtime:.4f}", f"{travcost:.4f}", f"{travdist:.4f}",
                        f"{walk_lo:.4f}", f"{walk_hi:.4f}", int(ambiguous),
                        f"{resid_lo:.4f}", f"{resid_hi:.4f}", trexpfac,
                        person_types.get(hhno * PNO_MAX + pno, -1),
                    ))

    # ------------------------------------------------------------- report
    print()
    print("counts")
    for k in ("transit", "kept", "ambiguous_boardings", "pathtype_out_of_range",
              "park_and_ride_changemode", "park_and_ride_lot_leg",
              "walk_unavailable", "late_night_no_skim"):
        if stat[k]:
            print(f"  {k:26s} {stat[k]:>9,}")

    print()
    print("VALIDATION -- residual must satisfy 0 < (travtime - walk) <= 180")
    v1, v2 = stat["VIOLATION_nonpositive"], stat["VIOLATION_over_ceiling"]
    kept = max(1, stat["kept"])
    print(f"  residual <= 0        {v1:>9,}  ({v1/kept*100:.3f}%)")
    print(f"  residual >  180      {v2:>9,}  ({v2/kept*100:.3f}%)")
    print(f"  VERDICT              {'PASS' if v1 == 0 and v2 == 0 else 'FAIL -- reconstruction is wrong'}")

    exact = stat["kept"] - stat["ambiguous_boardings"]
    print(f"  exact rows           {exact:>9,}  ({exact/kept*100:.1f}% -- walk is a point value)")
    if widths:
        widths.sort()
        print(f"  ambiguous interval   p50 {widths[len(widths)//2]:.1f} min, "
              f"p90 {widths[int(len(widths)*0.9)]:.1f} min, max {widths[-1]:.1f} min")

    print()
    print("residual = Cube ivtt + iwait + xwait, by path type")
    print(f"  {'path type':14s} {'Cube class':11s} {'n':>8s} {'mean':>8s} {'p50':>8s} {'p90':>8s}")
    for pt in (PT_LOCAL_BUS, PT_LIGHT_RAIL, PT_PREMIUM_BUS):
        v = sorted(resid_by_pt.get(pt, []))
        if not v:
            continue
        print(f"  {PT_NAME[pt]:14s} {PT_CUBE_CLASS[pt]:11s} {len(v):>8,} "
              f"{sum(v)/len(v):>8.2f} {v[len(v)//2]:>8.2f} {v[int(len(v)*0.9)]:>8.2f}")

    if not check_only:
        os.makedirs(os.path.dirname(OUT_CSV), exist_ok=True)
        with open(OUT_CSV, "w", newline="") as fh:
            w = csv.writer(fh)
            # `travdist` is the HOV2 AUTO skim, NOT a transit distance -- DaySim
            # says so outright and the offset table repeats the warning. It is
            # carried because that is exactly what makes it useful: it is an
            # independent road distance for the same O-D pair, and therefore the
            # only denominator available for asking whether our in-vehicle
            # distance is PLAUSIBLE. Never compare it to a transit distance as
            # though the two measured the same thing.
            w.writerow(["otaz", "dtaz", "opcl", "dpcl", "pathtype", "cube_class", "period",
                        "deptm", "travtime", "travcost", "travdist",
                        "walk_lo", "walk_hi", "ambiguous",
                        "resid_lo", "resid_hi", "trexpfac", "pptyp"])
            w.writerows(rows)
        print()
        print(f"wrote {len(rows):,} rows to {OUT_CSV}")
        print("  compare our (ivtt + iwait + xwait) against resid_lo..resid_hi,")
        print("  keyed on (otaz, dtaz, cube_class, period), in that direction.")
        print("  Rows with ambiguous = 0 are point values; score those first.")

    return 0 if stat["VIOLATION_nonpositive"] == 0 and stat["VIOLATION_over_ceiling"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
