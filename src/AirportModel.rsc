// ===========================================================================
// AirportModel.rsc -- SACSIM23, Cube steps 30 through 40
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 2360-3244.
// Block map: converted_model\analysis\BLOCK_MAP.md, "AirportModel.rsc".
// Structure: converted_model\analysis\AIRPORT_MODEL_STRUCTURE.md -- READ IT.
// Args:      converted_model\ARGS_REGISTRY.md, "AirportModel.rsc".
//
// THE TEN BLOCKS, in the order the flowchart node runs them
// ----------------------------------------------------------
//   step 30  exponentiated generalized cost for the P&R choice  "AM PNR Exp Utility"
//   step 31  the constrained P&R choice, ten weighted skims     "AM PNR Choice"
//   step 32  token `run pgm=network` for _zones                 folded away, U-06 class
//   step 33  airport home-based trip generation                 "AM Trip Generation"
//   step 34  zonal demand and survey-record weights             "AM Trip Ends"
//   step 35  the zone-to-survey compatibility matrix            "AM Compatibility Matrix"
//   step 36  FRATAR of the compatibility matrix                 "AM Allocate Weights"
//   step 37  seven-alternative airport mode choice              "AM Mode Choice"
//   step 38  the mode choice report becomes a matrix            "AM Trips To Matrix"
//   step 39  airport P&R loading                                "AM PNR Loading"
//   step 40  airport transit trips                              "AM Transit Trips"
//
// WHAT THIS STEP IS FOR
// ----------------------
// Air passenger travel is outside DaySim's scope, so the whole of it is built
// here: how many airport trips each zone generates, which of seven access
// modes each takes, and where the park-and-ride share of them parks. Three
// products leave the step:
//
//   `trips.airport.mat` carries seven person-trip cores and six vehicle-trip
//   cores. Step 46 adds the vehicle cores straight into the drive-alone and
//   shared-ride demand, which is why `AuxiliaryDemand.rsc` cannot run until
//   this file does.
//
//   `pnrautopersik.airport.mat` is the origin-to-lot leg of the drive-to-
//   transit trips, also read by step 46.
//
//   `transittrips.airport.mat` is the airport's transit demand, read by the
//   transit assignment.
//
// STEP 36 IS NOT NESTED, AND THE DECK MAKES IT LOOK AS THOUGH IT IS
// ------------------------------------------------------------------
// Cube's step 36 is a `PGM=FRATAR` with no `ENDRUN`, and step 37's 300-line
// `PGM=MATRIX` is indented inside it. It is NOT nested. Bentley's Pilot
// reference: "ENDRUN signals the end of the RUN statement. Though optional,
// Bentley recommends always using ENDRUN. A system command (*....) or another
// RUN statement also signals the end of a RUN statement." So step 37's own
// `RUN PGM=` closes the FRATAR, which receives eleven lines and nothing more.
//
// Two further confirmations, because a wrong answer here would have made the
// conversion an explicit Fratar loop with a callback. FRATAR runs its
// distribution to convergence BEFORE its Matrix I-loop and then runs that loop
// ONCE, so no nested body could ever see an intermediate iteration. And step
// 37 declares `mati[2]` through `mati[4]`, which the FRATAR never declares,
// and reads as its own `mati[1]` the file the FRATAR writes as `mato`.
//
// So step 36 is `Distribution.IPF` run to convergence and step 37 is one
// ordinary pass over the converged weights. Neither register gets an entry:
// this is what Cube does, so it is neither a substitution nor an upgrade. The
// full evidence is in `AIRPORT_MODEL_STRUCTURE.md` and in `LOG.md`.
//
// THE SURVEY IS A ZONE SYSTEM, AND THE MATRICES ARE STILL SQUARE
// ---------------------------------------------------------------
// `airportsurvey.dbf` is addressed by `z=RNO`, its own record number, with the
// deck's comment "use record number as its zone (must be unique and <=zones)".
// So COLUMN j of the compatibility matrix and of the allocation weights is
// survey record j, not zone j.
//
// The matrices are nonetheless square. Step 34 codes `zones=@network._zones@`
// and step 35 `zones=@generation.zones@`, so every matrix in the chain is
// ZONES by ZONES with columns above the survey's range structurally zero. The
// survey has 777 records numbered 1 to 786, with nine numbers absent (39, 56,
// 67, 80, 118, 173, 294, 358 and 714); those nine columns are empty for the
// same reason the columns above 786 are.
//
// The real trap is that ONE table carries both index meanings.
// `tripends.airport.dbf` holds `P1` and `P2` indexed by ZONE and `A1` and `A2`
// indexed by SURVEY RECORD, and step 35 reads both inside one loop. The IPF's
// row targets and column targets come out of the same four columns and do not
// mean the same kind of thing.
//
// THE PARK-AND-RIDE CHOICE IS CONVERTED WITH ITS LOOPS INVERTED
// --------------------------------------------------------------
// Cube's steps 31 and 39 loop the coded lots inside the zone loop and read
// single cells with `matval()`. That is about 91 cell reads per origin. The
// conversion turns it inside out: ONE pass per lot, each pass a whole-vector
// operation over every origin. `GetVector({Core: c, Column: k})` supplies the
// lot's column of the exponentiated utility directly, and the transit leg from
// the lot to the airport is a single scalar per lot. Same arithmetic, 91
// vector operations instead of 91 times 2,315 scalar ones.
//
// Steps 31 and 39 share the choice denominator almost verbatim (Cube lines
// 2485-2494 against 3191-3196). It is written once, in "AM Lot Shares".
//
// THE ONE LEGACY CALL, AND WHY IT IS HERE
// ----------------------------------------
// `tier_check.py` reports `contains_legacy` on this file, deliberately, and on
// `OpenTable` only, at one site: `AM Trip Generation` opens
// `?_raw_household.txt`, a comma-delimited text file with a header, and
// `OpenTable` is the only way to open delimited text. A NEW legacy call that
// is not that one is a defect.
//
// THE COEFFICIENTS ARE PARSED OUT OF THE DECK, NEVER RETYPED
// -----------------------------------------------------------
// Step 37's coefficients are 30 rows by 4 market segments, coded as quoted
// string literals inside a `LOOKUP`. That is 120 calibrated numbers, the
// largest single block in the conversion, and a digit changed by hand would be
// indistinguishable from a modelling decision.
// `dataprep\airport1_coefficients.py` lifts them out of BOTH delivered decks,
// checks the two against each other, and writes `airport_mc_coef.bin`. This
// file reads that table and addresses it by ROW NUMBER, exactly as
// `coef(seg, 19)` does.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-15  Step 35 reads the survey's income UNSUBSCRIPTED, so the compatibility
//         matrix segments home-based trips on the wrong entity's income.
//   D-16  Step 31 labels the drive-alone TOLL core `audist`.
//   D-17  Step 30's drive-access cost carries the ORIGIN zone's parking cost
//         rather than the lot's.
//   D-18  Step 30's walk term is a bare constant of 2.
//   S-21  2020 has no `?_ixxi.dbf`, so steps 33 and 34 have no external
//         population for the validation reference scenario.
//   S-22  Cube's FRATAR stopping rule does not convert.
//   I-25  `pnrfac` is 1.0 for every lot in both places; the capacity-
//         constrained branch that would vary it is commented out in both.
//   I-26  Six computed quantities are never read.
//   U-04  Three fixed-width text intermediates become named tables.
//   U-11  Step 32 is a token network run and converts to nothing.
// ===========================================================================

Macro "AirportModel" (Args, Result)
    RunMacro("AM Check Inputs", Args)
    RunMacro("AM PNR Exp Utility", Args)
    RunMacro("AM PNR Choice", Args)
    RunMacro("AM Trip Generation", Args)
    RunMacro("AM Trip Ends", Args)
    RunMacro("AM Compatibility Matrix", Args)
    RunMacro("AM Allocate Weights", Args)
    RunMacro("AM Mode Choice", Args)
    RunMacro("AM Trips To Matrix", Args)
    RunMacro("AM PNR Loading", Args)
    RunMacro("AM Transit Trips", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// S-21. Steps 33 and 34 read `?_ixxi.dbf` for the external population that
// generates gateway airport trips, and the delivery has one for 2035 and 2050
// only. The 2020 scenario -- the validation reference -- has none anywhere.
// This fails here, naming the file, rather than producing a plausible airport
// demand with no external component.
// ---------------------------------------------------------------------------
Macro "AM Check Inputs" (Args)
    for f in {Args.ExternalIXXI, Args.ZonalSummary15, Args.AirportSurvey,
              Args.PNRLots, Args.TAZData, Args.AirportMCCoef,
              Args.RawHouseholds} do
        if GetFileInfo(f) = null
            then Throw("AirportModel: required input not found: " + f +
                       ". The 2020 delivery contains no ixxi table (S-21); " +
                       "steps 33 and 34 cannot run without one.")
    end
    for f in {Args.("HwySkim" + RunMacro("AM Auto Tag", Args)),
              Args.("TranSkim" + RunMacro("AM Transit Tag", Args))} do
        if GetFileInfo(f) = null
            then Throw("AirportModel: a skim the airport model reads is " +
                       "missing: " + f)
    end
    if GetFileInfo(Args.Links) = null
        then Throw("AirportModel: the working network is missing: " +
                   Args.Links)
    Return(1)
endMacro


// The Args suffix naming the auto skim this step reads. Cube sets
// `perau='md5'` at line 2353 and every airport block reads VOT class 1.
//
// `Args.AirportAutoPeriod` is the LOWERCASE Cube period code, because
// `AM Auto Core` needs it that way: the skim's core names are `datimd5_1`
// and friends. An Args KEY spells the same period `Md5`, so the code goes
// through `Model Period Suffix` here and only here. Without it this builds
// `Args.HwySkimmd5V1`, which is declared nowhere and resolves to null.
Macro "AM Auto Tag" (Args)
    Return(RunMacro("Model Period Suffix", Args.AirportAutoPeriod) +
           "V" + String(Args.AirportAutoVOTClass))
endMacro

// The Args suffix naming the transit skim. Cube sets `pertr='md6'` at line
// 2352 and reads the all-modes skim, not one of the three submode variants.
// Same lowercase-code / Pascal-key split as the auto tag above.
Macro "AM Transit Tag" (Args)
    Return(RunMacro("Model Period Suffix", Args.AirportTransitPeriod) + "All")
endMacro


// ---------------------------------------------------------------------------
// Cube step 30, lines 2360-2426. Two exponentiated generalized costs, one for
// the drive leg to a lot and one for the transit leg from a lot.
//
//     if (AuTime > 0 && zi.2.pnrcap[j]>0)
//         mw[1] = exp(-0.07*(wtAutoTime*AuTime + wtWalkTime + wtCost*AuCost))
//     else mw[1] = 0
//     if (TWInVe > 0 && zi.2.pnrcap[i]>0)
//         mw[2] = exp(-0.07*(mi.2.compti@pertr@ + wtCost*TWFare))
//     else mw[2] = 0
//
// The two guards are the whole geometry of the choice. `eua` is nonzero only
// where the DESTINATION is a coded lot, so `eua(i,k)` is "drive from i to lot
// k". `eut` is nonzero only where the ORIGIN is a lot, so `eut(k,j)` is "ride
// from lot k to j". Steps 31 and 39 multiply one by the other.
//
// D-18. `wtWalkTime +` is a bare constant. The terminal-time factor that would
// have multiplied it is commented out on the same line
// (`*** terminal time***  *(zi.1.ptime)/100`) and the zonal file that would
// have supplied `ptime` is commented out too, so the generalized cost gains a
// flat 2 minutes on every cell instead of a weighted walk time. Reproduced.
//
// D-17. `AuCost` adds `zi.2.prkcost/2`, unsubscripted. A Cube `ZI` reference
// with no subscript takes the I zone (Bentley: "the zone index (not explicitly
// expressed) will be supplied as I"), so the drive-access cost to lot j
// carries the parking cost of the TRAVELLER'S ORIGIN rather than of the lot.
// It is zero on every origin that is not itself a lot zone. Reproduced.
//
// I-26. `CostPerMin` is computed at line 2384 and never read. `wtWaitTime` and
// `wtXferTime` are set at lines 2388-2389 and never read either: the transit
// utility uses the skim's own composite time, with the component terms
// commented out at lines 2416-2419.
// ---------------------------------------------------------------------------
Macro "AM PNR Exp Utility" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length

    lots = CreateObject("Table", {FileName: Args.PNRLots})
    RunMacro("AM Require Fields", lots, {"ZONE", "PNRCAP", "PRKCOST"},
             "the park-and-ride table")

    // Cube's `sum=pnrcap` and `avex0=prkcost` aggregate several lots in one
    // zone: capacity is summed, parking cost averaged over the NONZERO values.
    cap = RunMacro("AM Lot Capacity By Zone", Args, zone_ids)
    v_cap = cap.Capacity
    v_prk = cap.ParkCost

    // Orientation decides which matrix dimension a vector lands on, and it is
    // the reverse of what the name suggests: a DEFAULT (row-based) vector
    // gives cell(i,j) = v(j), so it indexes the DESTINATION; setting
    // `rowbased = false` gives cell(i,j) = v(i) and indexes the ORIGIN. Both
    // are needed here, because `eua`'s guard is on the destination and
    // `eut`'s on the origin.
    v_cap_dest = v_cap
    v_cap_orig = CopyVector(v_cap)
    v_cap_orig.rowbased = false
    v_prk_orig = CopyVector(v_prk)
    v_prk_orig.rowbased = false

    // Cube lines 2354-2356. Cents per mile, not dollars.
    cost_per_mile = Args.AutoCostPerMile * 100
    link_user_fee = Args.UserFeePerMile * 100
    wt_auto_time = Args.AirportWtAutoTime
    wt_walk_time = Args.AirportWtWalkTime
    wt_cost = Args.AirportWtCost
    veh_per_pers = Args.AirportVehPerPers
    scale = Args.AirportGCScale

    atag = RunMacro("AM Auto Tag", Args)
    ttag = RunMacro("AM Transit Tag", Args)
    auto = CreateObject("Matrix", Args.("HwySkim" + atag))
    tran = CreateObject("Matrix", Args.("TranSkim" + ttag))
    c_time = RunMacro("AM Auto Core", Args, auto, "dati")
    c_dist = RunMacro("AM Auto Core", Args, auto, "dadi")
    c_ivtt = RunMacro("AM Transit Core", Args, tran, "ivtt")
    c_fare = RunMacro("AM Transit Core", Args, tran, "fare")
    c_comp = RunMacro("AM Transit Core", Args, tran, "compti")

    if GetFileInfo(Args.ExpUtilTransitSkim) <> null
        then DeleteFile(Args.ExpUtilTransitSkim)
    m = RunMacro("Model New Matrix", Args.ExpUtilTransitSkim, zone_ids,
                 {"eua", "eut"},
                 "Airport P&R exponentiated generalized costs")

    // D-17 is `v_prk_orig`: the parking cost of the TRAVELLER'S ORIGIN, which
    // is what an unsubscripted `zi.2.prkcost` gives Cube. The lot is the
    // destination here, so its own parking cost never enters this cost.
    //
    // The auto cost is written INLINE rather than built into a variable
    // first. MATRIX CURRENCY ARITHMETIC EXISTS ONLY INSIDE A `:=` STATEMENT:
    // `au_cost = auto.(c_dist) * k` on its own line raises "Wrong types to
    // binary operator" at run time, and the failure then cascades into a
    // "SetView returned an error" at macro teardown that names neither the
    // line nor the cause.

    // `if (AuTime > 0 && zi.2.pnrcap[j]>0)` -- the DESTINATION is the lot.
    m.eua := if (auto.(c_time) > 0 and v_cap_dest > 0)
             then Exp(scale * (wt_auto_time * auto.(c_time) + wt_walk_time +
                               wt_cost * ((auto.(c_dist) *
                                   (cost_per_mile + link_user_fee) +
                                   v_prk_orig / 2) * veh_per_pers)))
             else 0
    // `if (TWInVe > 0 && zi.2.pnrcap[i]>0)` -- the ORIGIN is the lot.
    m.eut := if (tran.(c_ivtt) > 0 and v_cap_orig > 0)
             then Exp(scale * (tran.(c_comp) + wt_cost * tran.(c_fare)))
             else 0

    auto = null
    tran = null
    m = null

    AppendToLogFile(0, "AM PNR Exp Utility: " + String(cap.Count) +
                       " zones carry coded park-and-ride capacity")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 31, lines 2430-2518. The constrained park-and-ride choice, for the
// airport destination only.
//
//     jj=1283 ;airport only, otherwise: loop jj=1,zones
//     loop p=1,npnr
//         k = pnrzone[p]
//         eu = mw[1][k] * matval(1,2,k,jj,0) * pnrfac[k]
//         ...
//     mw[15][jj] = ln(denom)/(-0.07) - mw[11][jj]*1.75*5.58/100
//
// Ten cores are written into the airport's column: six transit quantities
// carried from the lot to the airport, two auto quantities carried from the
// origin to the lot, the logsum composite time, and the chosen lot.
//
// D-16. `fillmw mw[2] = mi.2.1, mw[3]=mi.2.2` reads the auto skim by CORE
// NUMBER, and core 2 of that skim is `tollda`, not distance -- the order is
// `dati, tollda, dadi, ...`. So the core this step names `audist` carries the
// drive-alone TOLL. Nothing reads it: step 37 takes `autime`, `ivtt`, `walk`,
// `iwait`, `xwait`, `fare` and `brds` from this file and never `audist`.
// Reproduced, mislabel and all.
//
// I-26. `mw[17]`, the best-only generalized cost, is computed at line 2510 and
// the output declares `mo=7-16`, so it is discarded.
// ---------------------------------------------------------------------------
Macro "AM PNR Choice" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    dest = Args.AirportZone
    dpos = RunMacro("AM Zone Position", zone_ids, dest)

    atag = RunMacro("AM Auto Tag", Args)
    ttag = RunMacro("AM Transit Tag", Args)
    auto = CreateObject("Matrix", Args.("HwySkim" + atag))
    tran = CreateObject("Matrix", Args.("TranSkim" + ttag))

    // The auto cores, addressed as Cube addresses them. `c_toll` is D-16: it
    // is core 2 of the skim, which the step goes on to call `audist`.
    c_time = RunMacro("AM Auto Core", Args, auto, "dati")
    c_toll = RunMacro("AM Auto Core", Args, auto, "tollda")

    // The transit cores. Cube reads these by number -- `matval(3,1,...)`,
    // `(3,4,...)`, `(3,5,...)`, `(3,6,...)`, `(3,7,...)`, `(3,8,...)` -- and
    // the skim's own `name=` list at line 1122 is
    // `ivtt, railt, commt, walk, iwait, xwait, fare, brds, rabrds, cobrds,
    // compti`, so those six numbers ARE these six names. Addressed by name
    // here, which fails loudly if the transit skim's core set ever changes.
    t_names = {"ivtt", "walk", "iwait", "xwait", "fare", "brds"}
    out_names = {"ivtt", "walk", "iwait", "xwait", "fare", "brds",
                 "autime", "audist", "comptime", "parkzone"}

    lots = RunMacro("AM Lot List", Args, zone_ids)
    shares = RunMacro("AM Lot Shares", Args, zone_ids, lots, dest, "eua", "eut")

    if GetFileInfo(Args.PNRAirportSkim) <> null
        then DeleteFile(Args.PNRAirportSkim)
    out = RunMacro("Model New Matrix", Args.PNRAirportSkim, zone_ids, out_names,
                   "Airport park-and-ride access skim")

    // Six accumulators over the transit quantities, two over the auto ones.
    dim acc[out_names.length]
    for c = 1 to 8 do
        acc[c] = Vector(n, "Double", {{"Constant", 0}})
        acc[c].rowbased = false
    end

    expu = CreateObject("Matrix", Args.ExpUtilTransitSkim)
    for p = 1 to lots.Zones.length do
        k = lots.Zones[p]
        v_share = shares.Share[p]

        // The transit leg from lot k to the airport: one scalar per core.
        for c = 1 to t_names.length do
            core = RunMacro("AM Transit Core", Args, tran, t_names[c])
            v_row = tran.GetVector({Core: core, Row: k})
            value = nz(v_row[dpos])
            // Cube adds the lot's own parking cost to the fare, and THIS one
            // is subscripted `[k]`, so it really is the lot's.
            if t_names[c] = "fare" then value = value + nz(lots.ParkCost[p])
            acc[c] = acc[c] + v_share * value
        end

        // The drive leg from every origin to lot k: a whole column.
        v_time = auto.GetVector({Core: c_time, Column: k})
        v_toll = auto.GetVector({Core: c_toll, Column: k})
        acc[7] = acc[7] + v_share * nz(v_time)
        acc[8] = acc[8] + v_share * nz(v_toll)
    end
    expu = null
    auto = null
    tran = null

    // Cube writes nothing at all when the denominator is zero, so every core
    // stays at zero there rather than taking a share-weighted value of nothing.
    v_ok = shares.Denominator
    for c = 1 to 8 do
        acc[c] = if v_ok > 0 then acc[c] else 0
        out.SetVector({Core: out_names[c], Column: dest, Vector: acc[c]})
    end

    // The logsum composite time, less the cost term the fare core carries.
    v_comp = if v_ok > 0
             then Log(v_ok) / Args.AirportGCScale -
                  acc[5] * Args.AirportWtCost
             else 0
    out.SetVector({Core: "comptime", Column: dest, Vector: v_comp})
    out.SetVector({Core: "parkzone", Column: dest,
                   Vector: if v_ok > 0 then shares.BestZone else 0})
    out = null

    AppendToLogFile(0, "AM PNR Choice: " + String(lots.Zones.length) +
                       " lots, destination zone " + String(dest))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The park-and-ride choice denominator and shares, shared by steps 31 and 39.
// Cube codes it twice, at lines 2485-2494 and 3191-3196, and the two agree.
//
//     eu = mw[1][k] * matval(1,2,k,jj,0) * pnrfac[k]
//     denom = denom + eu
//     share = euk[k]/denom
//
// `mw[1][k]` is `eua(i,k)`, a whole column. `matval(1,2,k,jj,0)` is
// `eut(k,jj)`, one scalar per lot. So a lot's share is a vector over origins
// and the whole loop is 91 vector operations, not 91 times 2,315 cell reads.
//
// Cube's `if (!(i=jj))` leaves the destination's own row untouched, which is
// the one element zeroed below.
//
// I-25. `pnrfac[k]` is set to 1.0 for every lot in both places, lines 2474 and
// 3178, with the capacity-constrained expression that would vary it commented
// out in both. It is carried as a factor of 1 rather than dropped, because the
// mechanism works and only its input is missing.
// ---------------------------------------------------------------------------
Macro "AM Lot Shares" (Args, zone_ids, lots, dest, drive_core, ride_core)
    n = zone_ids.length
    dpos = RunMacro("AM Zone Position", zone_ids, dest)
    npnr = lots.Zones.length

    expu = CreateObject("Matrix", Args.ExpUtilTransitSkim)

    dim eu[npnr]
    v_denom = Vector(n, "Double", {{"Constant", 0}})
    v_denom.rowbased = false
    v_best = Vector(n, "Double", {{"Constant", 0}})
    v_best.rowbased = false
    v_bestz = Vector(n, "Double", {{"Constant", 0}})
    v_bestz.rowbased = false

    for p = 1 to npnr do
        k = lots.Zones[p]
        v_ride = expu.GetVector({Core: ride_core, Row: k})
        ride = nz(v_ride[dpos])
        v_drive = expu.GetVector({Core: drive_core, Column: k})
        v = nz(v_drive) * ride * lots.Factor[p]
        // Cube's `if (!(i=jj))`: the destination chooses no lot for itself.
        v[dpos] = 0
        eu[p] = v
        v_denom = v_denom + v
        // The order matters: the zone has to be captured against the OLD best
        // before the best is raised. Cube's test is a strict `>`, so a lot
        // whose utility is zero never wins and an all-zero row keeps `bestk=0`.
        v_bestz = if v > v_best then lots.Zones[p] else v_bestz
        v_best = if v > v_best then v else v_best
    end
    expu = null

    dim share[npnr]
    for p = 1 to npnr do
        share[p] = if v_denom > 0 then eu[p] / v_denom else 0
    end

    out = null
    out.Share = share
    out.Denominator = v_denom
    out.BestZone = v_bestz
    out.BestUtility = v_best
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// The coded lots, in the order Cube discovers them.
//
//     loop jj=1,zones
//         if (zi.1.pnrcap[jj] >= 1)  npnr = npnr + 1  pnrzone[npnr] = jj
//
// Ascending zone order, capacity of at least one. Both steps that use it
// accumulate a sum over the lots, so the order does not change a number, but
// it is kept because `parkzone` reports a zone id and a reader comparing
// against a Cube run will want the same one.
// ---------------------------------------------------------------------------
Macro "AM Lot List" (Args, zone_ids)
    cap = RunMacro("AM Lot Capacity By Zone", Args, zone_ids)
    v_cap = cap.Capacity
    v_prk = cap.ParkCost

    zones = null
    park = null
    factor = null
    for z = 1 to zone_ids.length do
        if nz(v_cap[z]) >= 1 then do
            zones = zones + {zone_ids[z]}
            park = park + {nz(v_prk[z])}
            // I-25: the constrained branch is commented out in the source.
            factor = factor + {1.0}
        end
    end
    if zones = null
        then Throw("AM Lot List: no zone carries a park-and-ride capacity of " +
                   "1 or more. The whole park-and-ride choice is empty.")

    out = null
    out.Zones = zones
    out.ParkCost = park
    out.Factor = factor
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// `?_pnr.dbf` collapsed onto the zone system the way Cube's ZDATI does it.
//
//     zdati[2]=?_pnr.dbf, avex0=prkcost, sum=pnrcap
//
// Several lots can share a zone, and the two keywords say what happens then:
// `SUM` totals the capacity, `AVEX0` averages the parking cost over the
// records whose value is NOT zero. A zone with no lot reads zero for both.
//
// Step 30 omits `z=` and step 31 codes `z=zone`. Both key on the same column:
// Bentley makes `Z` required only "if a DBF file is being used and one of the
// special field names {Z, I, J, ZONE, ZONA, TAZ} is NOT in the DBF file", and
// this one carries `ZONE`.
// ---------------------------------------------------------------------------
Macro "AM Lot Capacity By Zone" (Args, zone_ids)
    n = zone_ids.length
    max_zone = r2i(zone_ids[n])

    lots = CreateObject("Table", {FileName: Args.PNRLots})
    RunMacro("AM Require Fields", lots, {"ZONE", "PNRCAP", "PRKCOST"},
             "the park-and-ride table")
    v_zone = lots.ZONE
    v_cap = lots.PNRCAP
    v_prk = lots.PRKCOST

    dim sum_cap[max_zone]
    dim sum_prk[max_zone]
    dim cnt_prk[max_zone]
    for r = 1 to v_zone.length do
        z = v_zone[r]
        if z = null then continue
        z = r2i(z)
        if z < 1 or z > max_zone then continue
        sum_cap[z] = nz(sum_cap[z]) + nz(v_cap[r])
        if nz(v_prk[r]) <> 0 then do
            sum_prk[z] = nz(sum_prk[z]) + nz(v_prk[r])
            cnt_prk[z] = nz(cnt_prk[z]) + 1
        end
    end

    out_cap = Vector(n, "Double", {{"Constant", 0}})
    out_prk = Vector(n, "Double", {{"Constant", 0}})
    count = 0
    for z = 1 to n do
        id = r2i(zone_ids[z])
        out_cap[z] = nz(sum_cap[id])
        if nz(cnt_prk[id]) > 0 then out_prk[z] = sum_prk[id] / cnt_prk[id]
        if out_cap[z] >= 1 then count = count + 1
    end

    out = null
    out.Capacity = out_cap
    out.ParkCost = out_prk
    out.Count = count
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Cube step 33, lines 2541-2628. Airport home-based trip generation off the
// synthetic household file, into four income-by-auto-sufficiency classes.
//
//     if (hhincome < 15000)                     ci=1  trips=0.0060*hhexpfac
//     elseif (hhincome >=15000 && <35000)       ci=1  trips=0.0068*hhexpfac
//     elseif (hhincome >=35000 && <50000)       ci=1  trips=0.0133*hhexpfac
//     elseif (hhincome >=50000 && <75000)       ci=2  trips=0.0156*hhexpfac
//     elseif (hhincome >=75000)                 ci=2  trips=0.0269*hhexpfac
//     ca = 1;  if (hhvehs=0) ca=2;  if (hhvehs<2 && hhsize>1) ca=2
//
// The five branches partition the real line, so there is no gap: the earlier
// reading that a missing or negative income would fall through does not hold,
// and the delivered 2020 file has no negative and no blank income (910,297
// records read; 12,384 code exactly zero, which is band one legitimately).
//
// The gateway term is the one piece that is not household arithmetic. Zones 1
// to 30 gain trips in proportion to the external population coded in
// `?_ixxi.dbf`, at four rates that do not match any of the household rates:
//
//     t11 += smfpop*0.00090   t12 += smfpop*0.00039
//     t21 += smfpop*0.00179   t22 += smfpop*0.00022
//
// U-04. Cube writes `airporthbtg.txt` fixed width and steps 34 and 35 read it
// back by field. Both ends are ours, so it is a named table here.
// ---------------------------------------------------------------------------
Macro "AM Trip Generation" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax
    rates = RunMacro("AM Trip Rates", Args)

    // `?_raw_household.txt` is comma delimited with a header row, and the
    // Table class does not open delimited text. `Model Open Text Table` owns
    // that one legacy open for the whole model (U-13).
    hh = RunMacro("Model Open Text Table", "airport_hh", Args.RawHouseholds,
                  ",")
    RunMacro("AM Require Fields", hh,
             {"hhtaz", "hhsize", "hhvehs", "hhincome", "hhexpfac"},
             "the raw household file")
    d = hh.GetDataVectors({FieldNames: {"hhtaz", "hhsize", "hhvehs",
                                        "hhincome", "hhexpfac"}})
    v_taz = d.hhtaz
    v_size = d.hhsize
    v_vehs = d.hhvehs
    v_inc = d.hhincome
    v_exp = d.hhexpfac

    // The five income bands, in the source's order, as a trip rate per
    // household times the expansion factor.
    v_rate = if v_inc < 15000 then rates.Inc1
             else if v_inc < 35000 then rates.Inc2
             else if v_inc < 50000 then rates.Inc3
             else if v_inc < 75000 then rates.Inc4
             else rates.Inc5
    v_trips = v_rate * nz(v_exp)

    // Income class 1 is every band below 50,000; class 2 is the rest.
    v_ci = if v_inc < 50000 then 1 else 2
    // Auto sufficiency: class 2 is "fewer vehicles than the household needs".
    v_ca = if nz(v_vehs) = 0 then 2
           else if (nz(v_vehs) < 2 and nz(v_size) > 1) then 2
           else 1

    // Four class columns on a scratch table, aggregated by zone in one pass.
    // A per-record GISDK loop over 910,000 households would not finish.
    work = Args.DemandFolder + "\\_work_airporthh.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    src = CreateObject("Table", {Fields: {
        {FieldName: "HHTAZ", Type: "Integer"},
        {FieldName: "T11", Type: "Real", Decimals: 8},
        {FieldName: "T12", Type: "Real", Decimals: 8},
        {FieldName: "T21", Type: "Real", Decimals: 8},
        {FieldName: "T22", Type: "Real", Decimals: 8}}})
    src.AddRows({EmptyRows: v_taz.length})
    src.HHTAZ = v_taz
    src.T11 = if (v_ci = 1 and v_ca = 1) then v_trips else 0
    src.T12 = if (v_ci = 1 and v_ca = 2) then v_trips else 0
    src.T21 = if (v_ci = 2 and v_ca = 1) then v_trips else 0
    src.T22 = if (v_ci = 2 and v_ca = 2) then v_trips else 0
    total_trips = v_trips.Sum()
    hh = null

    agg = src.Aggregate({GroupBy: "HHTAZ",
                         FieldStats: {T11: "sum", T12: "sum",
                                      T21: "sum", T22: "sum"}})
    v = RunMacro("Model Frame By Zone", zone_ids, agg.HHTAZ,
                 {agg.sum_T11, agg.sum_T12, agg.sum_T21, agg.sum_T22})
    src = null
    agg = null
    if GetFileInfo(work) <> null then DeleteFile(work)

    // The gateway term. `?_ixxi.dbf` carries thirty records and Cube's zonal
    // reader returns zero elsewhere, so framing it zero-filled reproduces
    // `loop zz=1,30` without testing the zone number.
    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("AM Require Fields", ixxi, {"Z", "SMFPOP"}, "the gateway table")
    x = RunMacro("Model Frame By Zone", zone_ids, ixxi.Z, {ixxi.SMFPOP})
    v_pop = x[1]
    ext = rates.External
    v_t11 = v[1] + v_pop * ext[1]
    v_t12 = v[2] + v_pop * ext[2]
    v_t21 = v[3] + v_pop * ext[3]
    v_t22 = v[4] + v_pop * ext[4]

    out = CreateObject("Table", {Fields: {
        {FieldName: "TAZ", Type: "Integer", Description: "Zone"},
        {FieldName: "C11", Type: "Real", Decimals: 4,
         Description: "HB airport trips, income class 1, auto sufficient"},
        {FieldName: "C12", Type: "Real", Decimals: 4,
         Description: "HB airport trips, income class 1, auto deficient"},
        {FieldName: "C21", Type: "Real", Decimals: 4,
         Description: "HB airport trips, income class 2, auto sufficient"},
        {FieldName: "C22", Type: "Real", Decimals: 4,
         Description: "HB airport trips, income class 2, auto deficient"}}})
    out.AddRows({EmptyRows: n})
    out.TAZ = zone_ids
    out.C11 = v_t11
    out.C12 = v_t12
    out.C21 = v_t21
    out.C22 = v_t22
    out.Export({FileName: Args.AirportHBTG})

    // Assigned before the sum: a method chained onto a parenthesised
    // expression is a compile error, so the vector gets a name first.
    v_ext_trips = v_pop * (ext[1] + ext[2] + ext[3] + ext[4])
    AppendToLogFile(0, "AM Trip Generation: " + String(total_trips) +
                       " household airport trips, plus " +
                       String(v_ext_trips.Sum()) + " from the gateways")
    RunMacro("Model Close Text Table", "airport_hh")   // D-39
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 34, lines 2632-2714. Zonal demand and survey-record weights, the
// two marginals the Fratar balances to.
//
//     p[1]=demhb   p[2]=demnhb        (by ZONE)
//     a[1]=srvhb   a[2]=srvnhb        (by SURVEY RECORD)
//     phase=adjust
//         a[1] = a[1] * p[1][0] / a[1][0]
//         a[2] = a[2] * p[2][0] / a[2][0]
//
// This is the block where one table starts carrying two index meanings. `P1`
// and `P2` are indexed by zone; `A1` and `A2` are indexed by survey record,
// through `zdati[2]=..\input\airportsurvey.dbf, z=RNO`. Downstream everything
// reads P as a row target and A as a column target, and the arithmetic works
// because the survey's record numbers are inside the zone numbering.
//
// Non-home-based demand is generated from non-retail, non-food employment plus
// external population, with a flat downtown override:
//
//     demnhb = 0.006*nonret + 0.00095*zi.4.smfpop
//     if (rad(1,i)=13) demnhb = 0.010*nonret        ;downtown special rate
//
// The override REPLACES the expression rather than adding to it, so a downtown
// zone loses its external-population term entirely. Coded that way; carried.
//
// The survey filter drops a record whose home zone is outside the zone system:
// `if (zi.2.taz<=0 || zi.2.taz>zones)`. Its companion distance test is
// commented out.
//
// `phase=adjust` scales the attractions to the production total, which is what
// makes the Fratar's own balancing a no-op on well-formed data.
// ---------------------------------------------------------------------------
Macro "AM Trip Ends" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    max_rno = Args.AirportSurveyMaxRNO
    rates = RunMacro("AM Trip Rates", Args)

    hbtg = CreateObject("Table", {FileName: Args.AirportHBTG})
    RunMacro("AM Require Fields", hbtg, {"TAZ", "C11", "C12", "C21", "C22"},
             "the airport trip generation table")
    g = RunMacro("Model Frame By Zone", zone_ids, hbtg.TAZ,
                 {hbtg.C11, hbtg.C12, hbtg.C21, hbtg.C22})
    v_demhb = g[1] + g[2] + g[3] + g[4]

    zsum = CreateObject("Table", {FileName: Args.ZonalSummary15})
    need = {"TAZ", "EMPEDU", "EMPGOV", "EMPOFC", "EMPOTH", "EMPSVC",
            "EMPMED", "EMPIND"}
    RunMacro("AM Require Fields", zsum, need, "the zonal summary")
    cols = null
    for f in need do
        if f <> "TAZ" then cols = cols + {zsum.(f)}
    end
    e = RunMacro("Model Frame By Zone", zone_ids, zsum.TAZ, cols)
    v_nonret = e[1] + e[2] + e[3] + e[4] + e[5] + e[6] + e[7]

    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("AM Require Fields", ixxi, {"Z", "SMFPOP"}, "the gateway table")
    x = RunMacro("Model Frame By Zone", zone_ids, ixxi.Z, {ixxi.SMFPOP})
    v_pop = x[1]

    // The RAD district per zone, from `TAZ21.dbf`. Step 34 reads this file
    // directly while step 35 declares `?_taz.dbf` for the same lookup (D-06);
    // in step 35 the lookup is never called, so only this one binds.
    taz = CreateObject("Table", {FileName: Args.TAZData})
    RunMacro("AM Require Fields", taz, {"TAZ", "RAD"}, "the TAZ attribute table")
    r = RunMacro("Model Frame By Zone", zone_ids, taz.TAZ, {taz.RAD})
    v_rad = r[1]

    v_demnhb = if v_rad = Args.AirportDowntownRAD
               then rates.NHBDowntown * v_nonret
               else rates.NHBEmp * v_nonret + rates.NHBExtPop * v_pop

    // The survey side. Records are addressed by RNO, and a record number with
    // no record reads zero, which is what drops the nine absent numbers.
    s = RunMacro("AM Survey Vectors", Args, max_rno,
                 {"HBNHB", "EXFAC", "TAZ"})
    v_hbnhb = s[1]
    v_exfac = s[2]
    v_staz = s[3]

    // `if (zi.2.taz<=0 || zi.2.taz>zones)` -- an invalid home zone voids the
    // record. `zones` is the highest zone id.
    max_zone = zone_ids[n]
    v_valid = if (v_staz > 0 and v_staz <= max_zone) then 1 else 0
    v_srvhb = if v_hbnhb = 1 then v_exfac * v_valid else 0
    v_srvnhb = if v_hbnhb = 2 then v_exfac * v_valid else 0

    // `phase=adjust`: scale each attraction array to its production total.
    v_a1 = RunMacro("AM Balance To", v_srvhb, v_demhb.Sum(), "A1")
    v_a2 = RunMacro("AM Balance To", v_srvnhb, v_demnhb.Sum(), "A2")

    // One table, two index meanings. P is by zone over all n rows; A is by
    // survey record and is zero above the survey's range.
    v_a1f = RunMacro("AM Frame Records Onto Zones", zone_ids, v_a1)
    v_a2f = RunMacro("AM Frame Records Onto Zones", zone_ids, v_a2)

    out = CreateObject("Table", {Fields: {
        {FieldName: "Z", Type: "Integer",
         Description: "zone id, and for rows 1-786 also a survey record number"},
        {FieldName: "P1", Type: "Real", Decimals: 6,
         Description: "home-based airport demand BY ZONE"},
        {FieldName: "P2", Type: "Real", Decimals: 6,
         Description: "non-home-based airport demand BY ZONE"},
        {FieldName: "A1", Type: "Real", Decimals: 6,
         Description: "home-based survey weight BY SURVEY RECORD"},
        {FieldName: "A2", Type: "Real", Decimals: 6,
         Description: "non-home-based survey weight BY SURVEY RECORD"}}})
    out.AddRows({EmptyRows: n})
    out.Z = zone_ids
    out.P1 = v_demhb
    out.P2 = v_demnhb
    out.A1 = v_a1f
    out.A2 = v_a2f
    out.Export({FileName: Args.AirportTripEnds})

    AppendToLogFile(0, "AM Trip Ends: HB " + String(v_demhb.Sum()) +
                       ", NHB " + String(v_demnhb.Sum()) + " trips")
    Return(1)
endMacro


// Cube's `a[k] = a[k] * p[k][0] / a[k][0]`. `[0]` is its total-over-all-zones
// subscript, so this scales one array to the other's grand total.
Macro "AM Balance To" (v, target, what)
    total = v.Sum()
    if total <= 0
        then Throw("AM Trip Ends: the " + what + " survey weights total " +
                   String(total) + ", so they cannot be balanced to the " +
                   "production total. Check the survey's expansion factors.")
    Return(v * (target / total))
endMacro


// ---------------------------------------------------------------------------
// Cube step 35, lines 2718-2770. The zone-to-survey compatibility matrix: for
// each zone i and survey record j, how much of zone i's demand record j is
// eligible to represent.
//
//     if (zi.2.hbnhb[j] = 1)                          ;HB
//         IncLT50k=0
//         if (zi.2.hhinc<4) IncLT50k = 1
//         AuLTpers=0
//         if (zi.2.hvehs[j]=0) AuLTpers = 1
//         if (zi.2.hvehs[j]=1 && zi.2.hsize[j]>1) AuLTpers = 1
//         mw[1]=hbtg[(2-IncLT50k)*10+(AuLTpers+1)]
//     endif
//     if (zi.2.hbnhb[j] = 2) mw[2]=1                  ;NHB
//
// The home-based cell is zone i's trip count in the class that record j
// belongs to. The non-home-based cell is a flat 1, so the Fratar spreads
// non-home-based demand purely on the marginals.
//
// D-15. `zi.2.hhinc` IS NOT SUBSCRIPTED. Every other survey reference in the
// block carries `[j]`, and this one does not, so Cube supplies I -- the ORIGIN
// ZONE number used as a record number. For a zone at or below 786 that reads
// some unrelated survey record's income; above 786 there is no record at all
// and the value reads zero, which is below 4, so `IncLT50k` is 1 and the
// income class is 1 for every origin zone in most of the region. Reproduced
// exactly, because correcting it would change the class split of every
// home-based airport trip and make a validation difference unattributable.
//
// The last four lines are not cosmetic:
//
//     if (zi.1.p1 = 0)    mw[1]=0        ;row with no demand
//     if (zi.1.a1[j] = 0) mw[1]=0        ;column with no weight
//
// Bentley: "It is impossible to modify any cell, column, or row of the input
// matrix that has zero to begin with. If a target value is specified for a
// zone that initially had no total, a warning message is issued." The masking
// is what keeps the IPF from being handed targets it cannot reach, and it is
// also where the P-by-zone / A-by-record split shows plainly: `p1` unsubscripted
// is the ROW, `a1[j]` is the COLUMN.
//
// The `?_taz.dbf` RAD lookup declared at line 2732 is never called: its only
// use, line 2748, is commented out. S-12 therefore costs this block nothing
// but the file's existence, and the conversion does not open it at all.
// ---------------------------------------------------------------------------
Macro "AM Compatibility Matrix" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    max_rno = Args.AirportSurveyMaxRNO

    hbtg = CreateObject("Table", {FileName: Args.AirportHBTG})
    g = RunMacro("Model Frame By Zone", zone_ids, hbtg.TAZ,
                 {hbtg.C11, hbtg.C12, hbtg.C21, hbtg.C22})

    s = RunMacro("AM Survey Vectors", Args, max_rno,
                 {"HBNHB", "HHINC", "HVEHS", "HSIZE"})
    v_hbnhb = s[1]
    v_hvehs = s[3]
    v_hsize = s[4]

    // D-15: the income read is by ZONE, framed onto the zone vector, because
    // that is what an unsubscripted `zi.2.hhinc` gives Cube. A zone with no
    // matching survey record reads zero.
    inc = RunMacro("AM Survey Vectors", Args, r2i(zone_ids[n]), {"HHINC"})
    v_inc_by_zone = RunMacro("AM Frame Records Onto Zones", zone_ids, inc[1])
    v_inc_lt50 = if v_inc_by_zone < Args.AirportIncomeCode50k then 1 else 0

    pa = CreateObject("Table", {FileName: Args.AirportTripEnds})
    p = RunMacro("Model Frame By Zone", zone_ids, pa.Z, {pa.P1, pa.P2, pa.A1, pa.A2})
    v_p1 = p[1]
    v_p2 = p[2]
    v_a1 = p[3]
    v_a2 = p[4]

    if GetFileInfo(Args.AirportAllocCompat) <> null
        then DeleteFile(Args.AirportAllocCompat)
    m = RunMacro("Model New Matrix", Args.AirportAllocCompat, zone_ids,
                 {"HB", "NHB"}, "Airport zone-to-survey compatibility")

    // Every vector below is indexed by ROW POSITION and is only ever handed to
    // `SetVector({Column: ...})`, which fills a column from a row-indexed
    // vector. So none of them is re-oriented: nothing here broadcasts into a
    // core, and mixing orientations in the conditionals would be a runtime
    // error rather than a wrong number.
    dim v_class[4]
    for c = 1 to 4 do
        v_class[c] = g[c]
    end

    n_hb = 0
    n_nhb = 0
    for j = 1 to max_rno do
        jpos = RunMacro("AM Zone Position", zone_ids, j)
        if jpos = 0 then continue

        hbnhb = nz(v_hbnhb[j])
        if hbnhb = 1 then do
            au_lt = 0
            if nz(v_hvehs[j]) = 0 then au_lt = 1
            if (nz(v_hvehs[j]) = 1 and nz(v_hsize[j]) > 1) then au_lt = 1
            // (2 - IncLT50k) * 10 + (AuLTpers + 1) over {11, 12, 21, 22},
            // which is class index (ci - 1) * 2 + ca in this table's order.
            v_ci = 2 - v_inc_lt50
            ca = au_lt + 1
            // The income class varies by ORIGIN (D-15), so the column is
            // assembled from the two candidate class vectors rather than
            // picked once per record.
            v_col = if v_ci = 1 then v_class[ca] else v_class[2 + ca]
            v_col = if (v_p1 > 0 and nz(v_a1[jpos]) > 0) then v_col else 0
            m.SetVector({Core: "HB", Column: j, Vector: v_col})
            n_hb = n_hb + 1
        end
        if hbnhb = 2 then do
            v_col = if (v_p2 > 0 and nz(v_a2[jpos]) > 0) then 1 else 0
            m.SetVector({Core: "NHB", Column: j, Vector: v_col})
            n_nhb = n_nhb + 1
        end
    end
    m = null

    AppendToLogFile(0, "AM Compatibility Matrix: " + String(n_hb) +
                       " home-based and " + String(n_nhb) +
                       " non-home-based survey columns")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 36, lines 2774-2785. The Fratar, and nothing else -- see the file
// header for why step 37 is not inside it.
//
//     setpa p[1]=zi.1.P1, a[1]=zi.1.A1, mw[1]=mi.1.1, control=p,
//           p[2]=zi.1.P2, a[2]=zi.1.A2, mw[2]=mi.1.2, control=p
//
// Two purposes, each balancing one core of the compatibility matrix to a zone
// production marginal and a survey-record attraction marginal.
//
// S-22. The block codes NEITHER `MAXITERS` NOR `MAXRMSE`, so Cube's defaults
// apply: nine iterations, or a root-mean-square error of 10 TRIPS against the
// desired marginals, whichever comes first. Nine is a low cap, so the
// iteration limit rather than the tolerance is the likely stopping condition.
// `Distribution.IPF` has an iteration count and a relative convergence, and no
// equivalent of an absolute trips-RMSE criterion. The iteration cap converts;
// the stopping rule does not. This is the same gap S-20 records against
// `Distribution.Gravity`.
//
// `control=p` IS NOT A CONSTRAINT TYPE. IT IS A GRAND-TOTAL RULE.
// ----------------------------------------------------------------
// This block is `RUN PGM=FRATAR`, and a Fratar is ALWAYS doubly constrained:
// rows are factored to the P targets, then columns to the A targets, and the
// pass repeats. `CONTROL` decides only which grand total wins when the two
// disagree. Bentley, "Controlling target totals":
//
//     There are several options for adjustment; they are specified by the use
//     of the CONTROL keywords on the SETPA statement. ... The valid values
//     for CONTROL are: P, A, PA, PL, AL, and PAL.
//     P - The P totals control; all values in the A array will be factored so
//         that the A totals will match the P totals.
//
// So `control=p` converts to: scale the ATTRACTION array by
// `sum(P) / sum(A)`, then run a DOUBLY-constrained balance. It does NOT
// convert to `Method = "Production"` -- that would hold the productions and
// leave the attraction marginal entirely unenforced, which is a different
// model. Step 34 has already balanced the two totals on this data, so the
// scale factor comes out at 1 and the rule costs nothing; it is applied
// anyway, because a scenario where the totals part is exactly where a silent
// difference would appear.
//
// `Method` is therefore left at its `Doubly` default and never assigned --
// which is as well, because IT CANNOT BE ASSIGNED. The class reference and
// the INSTALLED help at `<install>\Help\GISDK\api\distributionipf.htm` both
// give it as `Method string -- Either 'Doubly', 'Production' or
// 'Attraction'`, and on TransCAD 10.0 build 40755 `obj.Method = "Production"`
// answers `Invalid balancing method` AT THE ASSIGNMENT. The class ships
// compiled in `gis_ui.4`, and its setter reads
//
//     Data.Method = CheckValueInList(arr.Method,
//                       {"Doubly", "Production", "Attraction"},
//                       "Invalid balancing method")
//
// where the setters either side of it read their assigned value directly
// (`GetIntegerValue(val, ...)`, `GetNumericValue(val, ...)`). It dereferences
// `.Method` off something that is not the value. Measured on this build: the
// bare string, `{Method: "Production"}` and `{{"Method", "Production"}}` are
// all rejected outright, and passing it as a CreateObject option is accepted
// and then IGNORED -- a run configured that way reproduces BOTH margins,
// which is the doubly-constrained fingerprint. The vocabulary is right and
// the property is unreachable. Anything other than `Doubly` needs the legacy
// `"Growth Factor"` procedure and its `Opts.Global.[Constraint Type]`.
//
// S-28. **17 zones on 2035 carry a home-based production the compatibility
// matrix cannot reach**, and the two engines disagree about what that means.
// Cube warns and carries on -- Bentley: "If a target value is specified for a
// zone that initially had no total, a warning message is issued." TransCAD
// refuses the whole procedure with `Matrices could not be balanced`. A zero
// seed row cannot be scaled to a positive target under either engine, so the
// OUTCOME Cube produces is that those zones' airport trips are dropped. The
// conversion produces the same outcome deliberately: the unreachable
// productions and attractions are zeroed on a WORK COPY of the trip-end
// table, the count and the trips lost are logged every run, and the delivered
// table is never modified. It costs 20.3223 trips of 22,325.9941, which is
// 0.09%, and the difference from Cube is that Cube carries the residual into
// an unconvergeable balance while this removes it first. The cause sits
// upstream in D-15, which pins most zones to income class 1 and so leaves a
// zone whose demand is entirely in the other class with no compatible record.
// ---------------------------------------------------------------------------
Macro "AM Allocate Weights" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    purposes = {{"HB", "P1", "A1"}, {"NHB", "P2", "A2"}}

    // S-28 and `control=p`. The marginals the engine is given, rather than the
    // ones the delivered table carries. ONE work table for both purposes,
    // because one Fratar run does both.
    reach = RunMacro("AM Fratar Marginals", Args, purposes)
    for k = 1 to purposes.length do
        if reach.(purposes[k][1]).Reachable > 0 then continue
        Throw("AM Allocate Weights: no zone carries a " + purposes[k][1] +
              " production the compatibility matrix can reach, so there is " +
              "nothing to balance. Step 35's masking or step 34's trip ends " +
              "are empty.")
    end

    // ONE RUN, BOTH PURPOSES -- and it is not a tidiness choice.
    // `OutputMatrix` REPLACES the file it names; it does not write a core into
    // an existing one. Run per purpose against the same path and the second
    // pass silently discards the first, leaving a one-core matrix that reads
    // as an all-zero weight downstream while both balance checks still report
    // healthy margins. Measured: `airportallocweight.mtx` came out with the
    // single core `NHB`, and `AM Mode Choice` then found 0 of 786 survey
    // records carrying weight.
    //
    // This is also the shape the source has. Cube's step 36 is ONE `FRATAR`
    // block whose single `setpa` names both purposes.
    if GetFileInfo(Args.AirportAllocWeight) <> null
        then DeleteFile(Args.AirportAllocWeight)

    // `Method` is left at its `Doubly` default: a Fratar is doubly constrained
    // and `control=p` is handled on the marginals above. See the block above
    // for why it could not be set even if it should be.
    obj = CreateObject("Distribution.IPF")
    obj.ResetPurposes()
    obj.DataSource = {TableName: reach.TripEnds}
    // The compatibility matrix IS the seed, both cores of it, and the purpose
    // names match its core names as `AddPurpose` requires.
    obj.BaseMatrix = {MatrixFile: Args.AirportAllocCompat}
    // S-22. Cube's own defaults, MAXITERS=9 and MAXRMSE=10 trips. The
    // iteration cap converts; the trips-RMSE criterion has no equivalent,
    // so a relative convergence stands in for it.
    obj.Iterations = Args.AirportIPFIterations
    obj.Convergence = Args.AirportIPFConvergence
    for k = 1 to purposes.length do
        spec = purposes[k]
        obj.AddPurpose({Name: spec[1], Production: spec[2],
                        Attraction: spec[3]})
    end
    obj.OutputMatrix({MatrixFile: Args.AirportAllocWeight,
                      MatrixLabel: "Airport allocation weights"})
    ret = obj.Run()
    if !ret
        then Throw("AM Allocate Weights: the Fratar did not run. Both " +
                   "marginals must be reachable from the compatibility " +
                   "matrix, which step 35's masking is what supplies.")
    obj = null

    RunMacro("AM Check Balance", Args, zone_ids, reach, purposes)
    RunMacro("AM Drop Work Table", reach.TripEnds)

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The marginals the Fratar is actually given, and why neither is the one the
// delivered table carries.
//
// `control=p` (Cube's grand-total rule): the ATTRACTION array is factored so
// that its total matches the production total, PER PURPOSE. On this data step
// 34 has already balanced the two, so the factor is 1 -- it is applied anyway,
// because a scenario where the totals part is exactly where a silent
// difference would appear, and the factor is logged whenever it is not 1.
//
// S-28 (the unreachable targets): a zone whose seed ROW is entirely zero
// cannot be scaled to a positive production, and a record whose seed COLUMN is
// entirely zero cannot be scaled to a positive attraction. Cube issues a
// warning and carries on, which loses those trips; TransCAD refuses the whole
// procedure with `Matrices could not be balanced`. This zeroes those targets
// on a WORK COPY so the run reaches the outcome Cube reaches, and logs what it
// cost. The delivered `tripends.airport.bin` is never modified -- three later
// steps read it and they must see the unmasked marginal.
//
// ORDER MATTERS: the unreachable targets are removed FIRST and the attraction
// scale is computed against what is left, so the engine is handed two totals
// that agree. Cube scales against the full production total and then carries
// the unreachable residual into a balance that cannot close it.
//
// ONE work table carries both purposes, because one Fratar run does both.
// Returns {TripEnds: <file>, <purpose>: {DroppedP, LostP, DroppedA, LostA,
// AScale, Reachable, TotalP}, ...}.
// ---------------------------------------------------------------------------
Macro "AM Fratar Marginals" (Args, purposes)
    compat = CreateObject("Matrix", Args.AirportAllocCompat)
    ids = compat.GetVector({Core: purposes[1][1], Index: "Row"})
    n = ids.length
    max_zone = r2i(ids[n])

    work = Args.DemandFolder + "\\_work_airportends.bin"
    RunMacro("AM Drop Work Table", work)
    src = CreateObject("Table", Args.AirportTripEnds)
    t = src.Export({FileName: work})
    src = null
    v_z = t.Z

    out = null
    out.TripEnds = work

    for k = 1 to purposes.length do
        spec = purposes[k]
        core = spec[1]

        v_row = compat.GetVector({Core: core, Marginal: "Row Sum"})
        v_col = compat.GetVector({Core: core, Marginal: "Column Sum"})
        dim rowsum[max_zone]
        dim colsum[max_zone]
        for i = 1 to n do
            z = r2i(nz(ids[i]))
            if z >= 1 and z <= max_zone then do
                rowsum[z] = nz(v_row[i])
                colsum[z] = nz(v_col[i])
            end
        end

        v_p = t.(spec[2])
        v_a = t.(spec[3])
        dropped_p = 0
        lost_p = 0
        dropped_a = 0
        lost_a = 0
        reachable = 0
        tot_p = 0
        tot_a = 0

        for r = 1 to v_z.length do
            z = r2i(nz(v_z[r]))
            rs = 0
            cs = 0
            if z >= 1 and z <= max_zone then do
                rs = nz(rowsum[z])
                cs = nz(colsum[z])
            end

            p = nz(v_p[r])
            if p > 0 then do
                if rs > 0 then do
                    reachable = reachable + 1
                    tot_p = tot_p + p
                end
                else do
                    v_p[r] = 0
                    dropped_p = dropped_p + 1
                    lost_p = lost_p + p
                end
            end

            a = nz(v_a[r])
            if a > 0 then do
                if cs > 0
                    then tot_a = tot_a + a
                else do
                    v_a[r] = 0
                    dropped_a = dropped_a + 1
                    lost_a = lost_a + a
                end
            end
        end

        // Cube's `control=p`, applied to what survived.
        scale = 1
        if tot_a > 0 and tot_p > 0 then scale = tot_p / tot_a
        if scale <> 1 then v_a = v_a * scale

        t.(spec[2]) = v_p
        t.(spec[3]) = v_a

        if dropped_p > 0 or dropped_a > 0
            then AppendToLogFile(0, "AM Allocate Weights " + core + ": " +
                                    String(dropped_p) + " zones and " +
                                    String(dropped_a) + " survey records " +
                                    "carry a target the compatibility matrix " +
                                    "cannot reach; " + String(lost_p) +
                                    " productions and " + String(lost_a) +
                                    " attractions dropped (S-28)")
        AppendToLogFile(0, "AM Allocate Weights " + core + ": control=p " +
                           "scaled the attractions by " + String(scale) +
                           " onto a production total of " + String(tot_p))

        out.(core) = {DroppedP: dropped_p, LostP: lost_p,
                      DroppedA: dropped_a, LostA: lost_a, AScale: scale,
                      Reachable: reachable, TotalP: tot_p}
    end

    t = null
    compat = null
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// How close did the balance get, on BOTH margins and BOTH purposes?
//
// A Fratar is doubly constrained, and Cube stops it at nine iterations rather
// than at a tolerance (S-22), so neither margin is guaranteed exact and a
// residual is not a fault. What this catches is the shape that ISN'T a
// residual: a purpose whose core never reached the output file at all. That
// happened -- `OutputMatrix` replaces the file it names, so a per-purpose run
// left one core behind and the missing purpose read as zero everywhere
// downstream while its own balance check had already passed. The core list is
// therefore checked before the margins are.
// ---------------------------------------------------------------------------
Macro "AM Check Balance" (Args, zone_ids, reach, purposes)
    m = CreateObject("Matrix", Args.AirportAllocWeight)
    names = m.GetCoreNames()

    for k = 1 to purposes.length do
        core = purposes[k][1]
        if ArrayPosition(names, {core}, ) = 0
            then Throw("AM Allocate Weights: the balanced matrix has no '" +
                       core + "' core. It carries " + String(names.length) +
                       ", the first being '" + names[1] + "'. `OutputMatrix` " +
                       "REPLACES the file it names, so a per-purpose run " +
                       "discards every earlier purpose -- both purposes have " +
                       "to go through one Run().")
    end

    t = CreateObject("Table", reach.TripEnds)
    for k = 1 to purposes.length do
        spec = purposes[k]
        core = spec[1]

        v_row = m.GetVector({Core: core, Marginal: "Row Sum"})
        v_col = m.GetVector({Core: core, Marginal: "Column Sum"})
        framed = RunMacro("Model Frame By Zone", zone_ids, t.Z,
                          {t.(spec[2]), t.(spec[3])})
        v_p = framed[1]
        v_a = framed[2]

        total = 0
        worst_p = 0
        worst_a = 0
        for i = 1 to zone_ids.length do
            p = nz(v_p[i])
            total = total + p
            dp = Abs(nz(v_row[i]) - p)
            da = Abs(nz(v_col[i]) - nz(v_a[i]))
            if dp > worst_p then worst_p = dp
            if da > worst_a then worst_a = da
        end

        AppendToLogFile(0, "AM Allocate Weights " + core + ": worst zone off " +
                           "by " + String(worst_p) + " productions and " +
                           String(worst_a) + " attractions, on a total of " +
                           String(total))
    end
    t = null
    m = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// A table exported to `.bin` carries a `.DCB` beside it, and deleting only the
// data file leaves a schema that the next export trips over.
// ---------------------------------------------------------------------------
Macro "AM Drop Work Table" (path)
    if GetFileInfo(path) <> null then DeleteFile(path)
    parts = SplitPath(path)
    dcb = parts[1] + parts[2] + parts[3] + ".DCB"
    if GetFileInfo(dcb) <> null then DeleteFile(dcb)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 37, lines 2786-3087. The airport access mode choice: seven
// alternatives, a multinomial logit, evaluated for every zone against every
// survey record.
//
// THE SHAPE OF THE CONVERSION
// ----------------------------
// Cube runs zone by zone and loops the 786 survey records inside. Everything
// it reads splits cleanly into two groups: the skims to the airport
// (`jloop j=1283`) vary by ORIGIN ZONE and not by record, and the survey
// attributes vary by RECORD and not by zone. Only the allocation weight varies
// with both, and it is one column of the Fratar output per record.
//
// So the loop is inverted: one pass per survey record, each pass a whole
// vector over origins. 786 passes of vector arithmetic replace 786 times 2,315
// scalar evaluations, and nothing about the arithmetic changes.
//
// The step's output is thirteen ROW TOTALS per zone, not a matrix. Cube writes
// them with `REPORT MARGINREC=Y`, and Bentley: "A record is written for each
// zone (J=1,Zones), and J is the zone variable that is used", with `Rn` the row
// total of work matrix n. So the thirteen quantities are accumulated across
// the record loop and land as thirteen zone vectors. U-04: the fixed-width
// `airportmc.txt` becomes a named table, since step 38 is the only reader.
//
// THE AVAILABILITY RULES
// -----------------------
//     van        AuDist <= 40
//     transit walk-access   twwalk < 15 and twivtt > 0
//     transit drive-access  (overnitepark > 0 or stay < 3) and tdivtt > 0
//                           and tddriv > 0
//     transit drop-off      tdivtt > 0 and tddriv > 0
//
// I-26. `vancost` is set to 999999 above 40 miles at line 2892 and the
// availability test at line 3002 zeroes the alternative over the same bound, so
// the sentinel never reaches a utility that is used. It is carried because the
// two tests are written independently and a later edit could separate them.
//
// I-26 again. `mw[8]` and `trips` are assigned the same expression on
// consecutive lines, 3067-3068, and `trips` is never read.
//
// THE VEHICLE TRIPS
// ------------------
// Cores 11 to 16 turn person trips into vehicle trips by party size, adding the
// return leg for the drop-off and pick-up modes. Three branches, on party size
// 1 or less, exactly 2, and 3 or more, and the third divides by
// `min(party, 4)`. The coefficients differ per branch and are the source's.
// ---------------------------------------------------------------------------
Macro "AM Mode Choice" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    max_rno = Args.AirportSurveyMaxRNO
    dest = Args.AirportZone
    if RunMacro("AM Zone Position", zone_ids, dest) = 0
        then Throw("AM Mode Choice: the zone system does not carry the " +
                   "airport zone, " + String(dest) + ".")

    coef = RunMacro("AM Read Coefficients", Args)
    set = RunMacro("AM Mode Choice Settings", Args)

    // The skims to the airport, one vector per quantity, Cube lines 2841-2858.
    sk = RunMacro("AM Airport Skims", Args, zone_ids, dest)

    s = RunMacro("AM Survey Vectors", Args, max_rno,
                 {"STAY", "ACMP4", "HSIZE", "HBNHB", "HHINC", "HVEHS",
                  "SEG", "PARTY"})
    v_stay = s[1]
    v_acmp4 = s[2]
    v_hsize = s[3]
    v_hbnhb = s[4]
    v_hhinc = s[5]
    v_hvehs = s[6]
    v_seg = s[7]
    v_party = s[8]

    // The thirteen accumulators, in the order `REPORT ... LIST=` writes them:
    // R1 to R7 then R11 to R16.
    out_names = {"AuDrop", "AuPark", "Taxi", "Van", "TrWalk", "TrDriv",
                 "TrDrop", "APVTDA", "APVTS2", "APVTS3", "DTVTDA", "DTVTS2",
                 "DTVTS3"}
    dim acc[out_names.length]
    for c = 1 to out_names.length do
        acc[c] = Vector(n, "Double", {{"Constant", 0}})
        acc[c].rowbased = false
    end

    // The allocation weight, `mw[8] = mi.1.1 + mi.1.2`, summed once so the
    // record loop reads one column instead of two.
    work = Args.DemandFolder + "\\_work_airportweight.mtx"
    if GetFileInfo(work) <> null then DeleteFile(work)
    w = RunMacro("Model New Matrix", work, zone_ids, {"W"},
                 "Airport allocation weight, both purposes")
    alloc = CreateObject("Matrix", Args.AirportAllocWeight)
    w.W := alloc.HB + alloc.NHB
    alloc = null

    // The record loop reads this matrix ONE COLUMN AT A TIME and skips a
    // column that carries nothing, so a matrix that came out empty would look
    // exactly like a survey none of whose records were used. The total is
    // logged here, where it can be compared against the two marginals
    // `AM Allocate Weights` logged a moment earlier.
    v_wcol = w.GetVector({Core: "W", Marginal: "Column Sum"})
    n_wcol = 0
    for i = 1 to v_wcol.length do
        if nz(v_wcol[i]) > 0 then n_wcol = n_wcol + 1
    end
    AppendToLogFile(0, "AM Mode Choice: allocation weight totals " +
                       String(v_wcol.Sum()) + " over " +
                       String(n_wcol) + " non-empty columns of " +
                       String(v_wcol.length))

    // Cube's van cost and its availability bound are both on the auto
    // distance, so both are zone vectors.
    v_van_cost = if sk.AuDist <= set.VanDistMax
                 then set.VanBase + set.VanPerMile * sk.AuDist
                 else set.VanCostSentinel

    used = 0
    for j = 1 to max_rno do
        v_w = w.GetVector({Core: "W", Column: j})
        // `TypeOf`, not `= null`: an equality test against a VECTOR compares
        // elementwise and yields a vector, which the `if` reads as true -- so
        // written `if v_w = null then continue` this loop skipped EVERY survey
        // record and the mode choice produced nothing, silently.
        if TypeOf(v_w) = "null" then continue
        if v_w.Sum() <= 0 then continue
        used = used + 1

        seg = r2i(nz(v_seg[j]))
        if seg < 1 or seg > coef.Segments
            then Throw("AM Mode Choice: survey record " + String(j) +
                       " carries market segment " + String(seg) +
                       " and the coefficient table has " +
                       String(coef.Segments) + " segments.")
        c = coef.Column[seg]

        party = nz(v_party[j])
        acmp = Min(nz(v_acmp4[j]) + 1, set.PartyCap)
        stay = nz(v_stay[j])
        hb = if nz(v_hbnhb[j]) = 1 then 1 else 0

        park_cost = set.ParkCharge * stay * 0.5 / acmp
        v_taxi_cost = (set.TaxiBase + set.TaxiPerMile * sk.AuDist) / acmp

        // Demographic dummies apply to home-based records only.
        pers_eq1 = if (nz(v_hsize[j]) = 1 and hb = 1) then 1 else 0
        pers_ge3 = if (nz(v_hsize[j]) >= 3 and hb = 1) then 1 else 0
        inc_lt50 = if (nz(v_hhinc[j]) < Args.AirportIncomeCode50k and hb = 1)
                   then 1 else 0
        au_lt = 0
        if hb = 1 then do
            if nz(v_hvehs[j]) = 0 then au_lt = 1
            if (nz(v_hvehs[j]) = 1 and nz(v_hsize[j]) > 1) then au_lt = 1
        end

        // Segments 1 and 2 are residents, 3 and 4 visitors, and several terms
        // apply to one group only.
        seg12 = if seg <= 2 then 1 else 0
        seg34 = if seg >= 3 then 1 else 0

        u_audrop = c[19] * sk.AuTime +
                   c[13] * pers_eq1 * seg12 +
                   c[14] * pers_ge3 * seg12 +
                   c[22] * 2 * sk.AuTime

        u_aupark = c[3] +
                   c[19] * (sk.AuTime + 10 * seg34) +
                   c[16] * park_cost * seg12 +
                   c[12] * au_lt * seg12 +
                   c[26]

        u_taxi = c[4] + c[19] * sk.AuTime + c[17] * v_taxi_cost
        u_van = c[5] + c[19] * sk.AuTime + c[17] * v_van_cost

        u_trwalk = c[6] +
                   c[15] * inc_lt50 * seg12 +
                   c[18] * sk.TWFare +
                   c[19] * (sk.TWIvtt + set.EgrIvtt) +
                   c[20] * (sk.TWOvtt + set.EgrOvtt - 5) +
                   c[25] * set.EgrWalkTime +
                   c[26] * set.EgrWalkDummy +
                   c[27] * set.EgrShutTime +
                   c[28] * set.EgrShutDummy +
                   c[23] * sk.TWXfer1 +
                   c[24] * sk.TWXfer2

        u_trdriv = c[7] +
                   c[12] * au_lt * seg12 +
                   c[15] * inc_lt50 * seg12 +
                   c[18] * sk.TDFare +
                   c[19] * (sk.TDIvtt + set.EgrIvtt) +
                   c[20] * (sk.TDOvtt + set.EgrOvtt - 5) +
                   c[21] * sk.TDDrive +
                   c[25] * set.EgrWalkTime +
                   c[26] * set.EgrWalkDummy +
                   c[27] * set.EgrShutTime +
                   c[28] * set.EgrShutDummy +
                   c[23] * sk.TDXfer1 +
                   c[24] * sk.TDXfer2

        u_trdrop = c[8] +
                   c[13] * pers_eq1 * seg12 +
                   c[14] * pers_ge3 * seg12 +
                   c[15] * inc_lt50 * seg12 +
                   c[18] * sk.TDFare +
                   c[19] * (sk.TDIvtt + set.EgrIvtt) +
                   c[20] * (sk.TDOvtt + set.EgrOvtt - 5) +
                   c[21] * sk.TDDrive +
                   c[22] * sk.TDDrive * 2 +
                   c[25] * set.EgrWalkTime +
                   c[26] * set.EgrWalkDummy +
                   c[27] * set.EgrShutTime +
                   c[28] * set.EgrShutDummy +
                   c[23] * sk.TDXfer1 +
                   c[24] * sk.TDXfer2

        us = c[29]
        eu_audrop = Exp(us * u_audrop)
        eu_aupark = Exp(us * u_aupark)
        eu_taxi = Exp(us * u_taxi)
        eu_van = if sk.AuDist <= set.VanDistMax then Exp(us * u_van) else 0
        eu_trwalk = if (sk.TWWalk < set.WalkCrit and sk.TWIvtt > 0)
                    then Exp(us * u_trwalk) else 0
        drive_ok = if (set.OvernitePark > 0 or stay < 3) then 1 else 0
        eu_trdriv = if (drive_ok = 1 and sk.TDIvtt > 0 and sk.TDDrive > 0)
                    then Exp(us * u_trdriv) else 0
        eu_trdrop = if (sk.TDIvtt > 0 and sk.TDDrive > 0)
                    then Exp(us * u_trdrop) else 0

        denom = eu_audrop + eu_aupark + eu_taxi + eu_van + eu_trwalk +
                eu_trdriv + eu_trdrop

        // `if (mw[8] > 0)` is a per-cell test in Cube, so it is elementwise
        // here: a zone with no allocation weight for this record contributes
        // nothing rather than being skipped wholesale.
        ok = if (v_w > 0 and denom > 0) then 1 else 0
        p1 = ok * v_w * eu_audrop / denom
        p2 = ok * v_w * eu_aupark / denom
        p3 = ok * v_w * eu_taxi / denom
        p4 = ok * v_w * eu_van / denom
        p5 = ok * v_w * eu_trwalk / denom
        p6 = ok * v_w * eu_trdriv / denom
        p7 = ok * v_w * eu_trdrop / denom

        // Vehicle trips, Cube lines 3033-3062. Three party-size branches.
        if party <= 1 then do
            t11 = p1 * 0.8 + p2 + p3 * 0.5
            t12 = p1 + p3
            t13 = p1 * 0.2 + p4 / 10
            t14 = p6 + p7 * 0.8
            t15 = p7
            t16 = p7 * 0.2
        end
        // CORRECTED 2026-08-23 by the Phase 6 semantic review. The two
        // branches below read the park-and-ride terms ONE SLOT LOW: every
        // Cube `mw[6]` was written `p5` and every `mw[7]` was written `p6`,
        // so `t14`, `t15` and `t16` were built from TrWalk and TrDriv where
        // Cube builds them from TrDriv and TrDrop. The `party <= 1` branch
        // above was correct, which is why the mistake is invisible unless the
        // three branches are read against each other.
        //
        // `t11` to `t13`, the airport-end vehicle trips, were correct in all
        // three branches. Only the six lot-end expressions moved.
        else if party = 2 then do
            t11 = (p1 * 0.8 + p3 * 0.5) / 2
            t12 = (p1 * 0.2 + p2) / 2
            t13 = (p1 + p3) / 2 + p4 / 10
            t14 = (p7 * 0.8) / 2
            t15 = (p6 + p7 * 0.2) / 2
            t16 = (p7) / 2
        end
        else do
            div = Min(party, 4)
            t11 = (p1 * 0.9 + p3 * 0.5) / div
            t12 = (p1 * 0.1) / div
            t13 = (p1 + p2 + p3) / div + p4 / 10
            t14 = (p7 * 0.9) / div
            t15 = (p7 * 0.1) / div
            t16 = (p6 + p7) / div
        end

        acc[1] = acc[1] + p1
        acc[2] = acc[2] + p2
        acc[3] = acc[3] + p3
        acc[4] = acc[4] + p4
        acc[5] = acc[5] + p5
        acc[6] = acc[6] + p6
        acc[7] = acc[7] + p7
        acc[8] = acc[8] + t11
        acc[9] = acc[9] + t12
        acc[10] = acc[10] + t13
        acc[11] = acc[11] + t14
        acc[12] = acc[12] + t15
        acc[13] = acc[13] + t16
    end
    w = null
    if GetFileInfo(work) <> null then DeleteFile(work)

    fields = {{FieldName: "Z", Type: "Integer", Description: "Zone"}}
    for c = 1 to out_names.length do
        fields = fields + {{FieldName: out_names[c], Type: "Real",
                            Decimals: 6}}
    end
    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n})
    out.Z = zone_ids
    for c = 1 to out_names.length do
        out.(out_names[c]) = acc[c]
    end
    out.Export({FileName: Args.AirportMC})

    v_persons = acc[1] + acc[2] + acc[3] + acc[4] + acc[5] + acc[6] + acc[7]
    AppendToLogFile(0, "AM Mode Choice: " + String(used) +
                       " survey records carried weight, " +
                       String(v_persons.Sum()) + " person trips")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The skims from every origin to the airport, Cube lines 2841-2858. All of
// them are read inside `jloop j=1283`, so each is one column of a skim.
//
// The transit fare is scaled by 1.36 in both directions, and the deck's own
// comment records where the number came from: "used to be 1.36 [*$1.50/$1.10
// ratio of used to skim]". Carried as `Args.AirportTransitFareFactor`.
//
// `twxfrs = max(0, brds-1)` turns boardings into transfers, and the two
// transfer dummies below it are the "at least one" and "at least two" flags
// the utilities use.
// ---------------------------------------------------------------------------
Macro "AM Airport Skims" (Args, zone_ids, dest)
    atag = RunMacro("AM Auto Tag", Args)
    ttag = RunMacro("AM Transit Tag", Args)
    ff = Args.AirportTransitFareFactor

    auto = CreateObject("Matrix", Args.("HwySkim" + atag))
    tran = CreateObject("Matrix", Args.("TranSkim" + ttag))
    pnr = CreateObject("Matrix", Args.PNRAirportSkim)

    o = null
    o.AuTime = RunMacro("AM Column To Dest", auto,
                        RunMacro("AM Auto Core", Args, auto, "dati"), dest)
    o.AuDist = RunMacro("AM Column To Dest", auto,
                        RunMacro("AM Auto Core", Args, auto, "dadi"), dest)

    tw_ivtt = RunMacro("AM Column To Dest", tran,
                       RunMacro("AM Transit Core", Args, tran, "ivtt"), dest)
    tw_iwait = RunMacro("AM Column To Dest", tran,
                        RunMacro("AM Transit Core", Args, tran, "iwait"), dest)
    tw_xwait = RunMacro("AM Column To Dest", tran,
                        RunMacro("AM Transit Core", Args, tran, "xwait"), dest)
    tw_walk = RunMacro("AM Column To Dest", tran,
                       RunMacro("AM Transit Core", Args, tran, "walk"), dest)
    tw_fare = RunMacro("AM Column To Dest", tran,
                       RunMacro("AM Transit Core", Args, tran, "fare"), dest)
    tw_brds = RunMacro("AM Column To Dest", tran,
                       RunMacro("AM Transit Core", Args, tran, "brds"), dest)

    o.TWIvtt = tw_ivtt
    o.TWOvtt = tw_iwait + tw_xwait + tw_walk
    o.TWWalk = tw_walk
    o.TWFare = tw_fare * ff
    tw_xfrs = tw_brds - 1
    tw_xfrs = if tw_xfrs < 0 then 0 else tw_xfrs
    o.TWXfer1 = if tw_xfrs >= 1 then 1 else 0
    o.TWXfer2 = if tw_xfrs >= 2 then 1 else 0

    // The drive-access leg comes from step 31's own output, whose cores are
    // already share-weighted composites over the lots.
    td_ivtt = RunMacro("AM Column To Dest", pnr, "ivtt", dest)
    td_iwait = RunMacro("AM Column To Dest", pnr, "iwait", dest)
    td_xwait = RunMacro("AM Column To Dest", pnr, "xwait", dest)
    td_walk = RunMacro("AM Column To Dest", pnr, "walk", dest)
    td_fare = RunMacro("AM Column To Dest", pnr, "fare", dest)
    td_brds = RunMacro("AM Column To Dest", pnr, "brds", dest)

    o.TDIvtt = td_ivtt
    o.TDOvtt = td_iwait + td_xwait + td_walk
    o.TDWalk = td_walk
    o.TDDrive = RunMacro("AM Column To Dest", pnr, "autime", dest)
    o.TDFare = td_fare * ff
    td_xfrs = td_brds - 1
    td_xfrs = if td_xfrs < 0 then 0 else td_xfrs
    o.TDXfer1 = if td_xfrs >= 1 then 1 else 0
    o.TDXfer2 = if td_xfrs >= 2 then 1 else 0

    auto = null
    tran = null
    pnr = null
    Return(o)
endMacro


// One column of a matrix as an ORIGIN-oriented vector, nulls zeroed. A column
// read is already column oriented, which is what the origin dimension wants.
//
// `Column:` takes the matrix index's ID, which is the ZONE NUMBER, not the
// vector position. The two coincide on this zone system -- ids run 1 to 2,315
// with no gaps -- and relying on that is exactly how a later zone system with
// a gap would read the wrong column without saying so.
Macro "AM Column To Dest" (m, core, zone_id)
    v = m.GetVector({Core: core, Column: zone_id})
    // `if v = null` on a VECTOR is an ELEMENTWISE COMPARISON, not a null test:
    // it yields a vector of flags, which the `if` then reads as true, so the
    // guard fired on every healthy call. `TypeOf` asks the question that was
    // meant. `core` is a STRING and goes in bare -- `String()` on a string
    // throws "Expected Real, found String", which is how this surfaced.
    if TypeOf(v) = "null"
        then Throw("AM Column To Dest: core '" + core +
                   "' returned nothing at column zone " + String(zone_id))
    Return(nz(v))
endMacro


// ---------------------------------------------------------------------------
// The coefficient table, parsed out of the deck by
// `dataprep\airport1_coefficients.py` and read here by ROW NUMBER, which is
// how `coef(seg, n)` addresses it.
//
// Returns one array per segment, indexed 1 to 30, so a utility term reads
// `c[19]` where the source reads `coef(seg, 19)`.
// ---------------------------------------------------------------------------
Macro "AM Read Coefficients" (Args)
    tbl = CreateObject("Table", {FileName: Args.AirportMCCoef})
    names = {"RESBUS", "RESLEIS", "VISBUS", "VISLEIS"}
    RunMacro("AM Require Fields", tbl, {"IDX"} + names,
             "the airport mode-choice coefficient table")

    v_idx = tbl.IDX
    nrow = v_idx.length
    if nrow < 30
        then Throw("AM Read Coefficients: the coefficient table has " +
                   String(nrow) + " rows and the utilities address row 29. " +
                   "Re-run dataprep\\airport1_coefficients.py.")
    for r = 1 to nrow do
        if r2i(v_idx[r]) <> r
            then Throw("AM Read Coefficients: row " + String(r) +
                       " carries index " + String(v_idx[r]) +
                       ". The table must be a dense 1..n sequence, because " +
                       "the utilities address it by row number.")
    end

    dim col[names.length]
    for s = 1 to names.length do
        v = tbl.(names[s])
        dim c[nrow]
        for r = 1 to nrow do
            c[r] = nz(v[r])
        end
        col[s] = CopyArray(c)
    end

    out = null
    out.Column = col
    out.Segments = names.length
    out.Rows = nrow
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Cube step 38, lines 3091-3130. The thirteen per-zone totals become thirteen
// matrix cores, each carrying its whole value in the airport's column.
//
//     jloop j=1283
//         mw[1] = zi.1.AuDrop[i]   ... mw[13] = zi.1.DTVTS3[i]
//
// Every other column is zero, which is what makes the downstream reads in
// steps 39 and 46 pick out the airport column without testing for it.
// ---------------------------------------------------------------------------
Macro "AM Trips To Matrix" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    dest = Args.AirportZone

    names = {"AuDrop", "AuPark", "Taxi", "Van", "TrWalk", "TrDriv", "TrDrop",
             "APVTDA", "APVTS2", "APVTS3", "DTVTDA", "DTVTS2", "DTVTS3"}

    mc = CreateObject("Table", {FileName: Args.AirportMC})
    RunMacro("AM Require Fields", mc, {"Z"} + names,
             "the airport mode choice table")
    cols = null
    for f in names do
        cols = cols + {mc.(f)}
    end
    v = RunMacro("Model Frame By Zone", zone_ids, mc.Z, cols)

    if GetFileInfo(Args.TripsAirport) <> null
        then DeleteFile(Args.TripsAirport)
    out = RunMacro("Model New Matrix", Args.TripsAirport, zone_ids, names,
                   "Airport trips by access mode")
    for c = 1 to names.length do
        out.SetVector({Core: names[c], Column: dest, Vector: v[c]})
    end
    out = null

    AppendToLogFile(0, "AM Trips To Matrix: 13 cores written into column " +
                       String(dest))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 39, lines 3144-3230. The drive-to-transit trips are split over the
// lots by the same choice model step 31 used, twice: once as vehicle trips
// from the origin to the lot, and once as person trips from the lot onward.
//
//     apttr = mi.7.trdriv[jj]+mi.7.trdrop[jj]     ;airport TD PT
//     ap1tr = mi.7.dtvtda[jj]  ap2tr = ...  ap3tr = ...
//     if (!(i=jj) && loading>0)
//         ... share = euk[k]/denom
//         mw[7][k] = mw[7][k] + ap1tr*share       ;origin to lot, vehicles
//         kjtrips[p][jj] = kjtrips[p][jj] + apttr*share   ;lot onward, persons
//
// The two outputs sit on different axes. `pnrautopersik.airport.mat` is
// origin-by-lot and keeps the origin dimension. `pnrtranperskj.airport.txt`
// is summed OVER origins -- the `i`-loop accumulates into `kjtrips` and only
// the final pass writes it -- so it is lot-by-destination.
//
// Cube loops `jj=1,zones`, but `trips.airport.mat` is zero everywhere except
// the airport column, so `loading>0` can only hold there. The conversion works
// the airport column directly and the result is identical.
//
// U-04. The text file both ends of which are ours becomes a named table.
// The `> 0.0001` threshold is NOT formatting: it drops small values from the
// file and therefore from step 40's matrix, so it is reproduced.
// ---------------------------------------------------------------------------
Macro "AM PNR Loading" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)
    n = zone_ids.length
    dest = Args.AirportZone
    dpos = RunMacro("AM Zone Position", zone_ids, dest)

    lots = RunMacro("AM Lot List", Args, zone_ids)
    shares = RunMacro("AM Lot Shares", Args, zone_ids, lots, dest, "eua", "eut")

    trips = CreateObject("Matrix", Args.TripsAirport)
    v_pt = RunMacro("AM Column To Dest", trips, "TrDriv", dest) +
           RunMacro("AM Column To Dest", trips, "TrDrop", dest)
    v_da = RunMacro("AM Column To Dest", trips, "DTVTDA", dest)
    v_s2 = RunMacro("AM Column To Dest", trips, "DTVTS2", dest)
    v_s3 = RunMacro("AM Column To Dest", trips, "DTVTS3", dest)
    trips = null

    // `if (!(i=jj) && loading>0)`. The destination loads nothing onto itself,
    // and a zone with no drive-access transit trips is skipped.
    v_load = if v_pt > 0 then 1 else 0
    v_load[dpos] = 0

    if GetFileInfo(Args.PNRAutoPersonIK) <> null
        then DeleteFile(Args.PNRAutoPersonIK)
    out = RunMacro("Model New Matrix", Args.PNRAutoPersonIK, zone_ids,
                   {"ap1td", "ap2td", "ap3td"},
                   "Airport drive-access vehicle trips, origin to lot")

    threshold = Args.AirportPNRWriteFloor
    npnr = lots.Zones.length
    dim kj_zone[npnr]
    dim kj_trips[npnr]
    kept = 0

    for p = 1 to npnr do
        k = lots.Zones[p]
        v_share = shares.Share[p] * v_load
        out.SetVector({Core: "ap1td", Column: k, Vector: v_da * v_share})
        out.SetVector({Core: "ap2td", Column: k, Vector: v_s2 * v_share})
        out.SetVector({Core: "ap3td", Column: k, Vector: v_s3 * v_share})
        // Person trips from the lot onward, summed over every origin.
        v_kj = v_pt * v_share
        total = v_kj.Sum()
        if total > threshold then do
            kept = kept + 1
            kj_zone[kept] = k
            kj_trips[kept] = total
        end
    end
    out = null

    v_k = Vector(kept, "Long", {{"Constant", 0}})
    v_j = Vector(kept, "Long", {{"Constant", dest}})
    v_t = Vector(kept, "Double", {{"Constant", 0}})
    for i = 1 to kept do
        v_k[i] = kj_zone[i]
        v_t[i] = kj_trips[i]
    end

    tbl = CreateObject("Table", {Fields: {
        {FieldName: "K", Type: "Integer", Description: "park-and-ride lot zone"},
        {FieldName: "J", Type: "Integer", Description: "destination zone"},
        {FieldName: "TRIPS", Type: "Real", Decimals: 4,
         Description: "transit person trips from the lot, summed over origins"}}})
    tbl.AddRows({EmptyRows: kept})
    tbl.K = v_k
    tbl.J = v_j
    tbl.TRIPS = v_t
    tbl.Export({FileName: Args.PNRTransitPerSkim})

    AppendToLogFile(0, "AM PNR Loading: " + String(kept) + " of " +
                       String(npnr) + " lots above the " + String(threshold) +
                       " trip write threshold")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 40, lines 3234-3244. The airport's transit demand, in five cores.
//
//     mw[1] = mi.1.trwalk + mi.2.1
//     mw[2] = 0 ... mw[5] = 0
//
// `mi.2` is `pnrtranperskj.airport.txt` read as a matrix with
// `pattern=IJM:V, fields=#1,2,0,3`, so its cell (k, j) is the lot-to-
// destination person trips step 39 wrote.
//
// The walk-access trips keep their own origin; the drive-access ones are moved
// onto the LOT as their origin, which is what makes the boarding happen at the
// lot in the assignment.
//
// I-26. Four of the five cores are explicitly zeroed and nothing writes them
// afterwards. They are carried, not dropped: the transit assignment reads this
// file by core position and a four-core file would shift every later read.
// ---------------------------------------------------------------------------
Macro "AM Transit Trips" (Args)
    zone_ids = RunMacro("Model Zone IDs", Args)

    if GetFileInfo(Args.TransitTripsAirport) <> null
        then DeleteFile(Args.TransitTripsAirport)
    out = RunMacro("Model New Matrix", Args.TransitTripsAirport, zone_ids,
                   {"Trips", "Reserved2", "Reserved3", "Reserved4",
                    "Reserved5"},
                   "Airport transit trips")

    trips = CreateObject("Matrix", Args.TripsAirport)
    out.Trips := trips.TrWalk
    trips = null

    // The lot-to-destination table, laid onto the same matrix. Cube reads the
    // text file as a matrix and ADDS it, so a lot that also has walk-access
    // trips of its own keeps both.
    kj = CreateObject("Table", {FileName: Args.PNRTransitPerSkim})
    RunMacro("AM Require Fields", kj, {"K", "J", "TRIPS"},
             "the lot-to-destination transit table")
    v_k = kj.K
    v_j = kj.J
    v_t = kj.TRIPS
    added = 0
    for r = 1 to v_k.length do
        k = r2i(v_k[r])
        v_row = out.GetVector({Core: "Trips", Row: k})
        jpos = RunMacro("AM Zone Position", zone_ids, r2i(v_j[r]))
        if jpos = 0 then continue
        v_row[jpos] = nz(v_row[jpos]) + nz(v_t[r])
        out.SetVector({Core: "Trips", Row: k, Vector: v_row})
        added = added + 1
    end
    out = null

    AppendToLogFile(0, "AM Transit Trips: " + String(added) +
                       " lot-to-destination cells added to the walk-access trips")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The calibrated numbers of steps 33, 34 and 37 that are not in the parsed
// coefficient table, in one place with their Cube line numbers.
//
// The mode-choice coefficients are NOT here: they are 120 numbers parsed out
// of the deck into `airport_mc_coef.bin`. These are the scattered ones.
//
// They belong in a parameter table rather than in code, which is a Phase 3
// task and is recorded in TODO.md. This mirrors "EM Trip Rates".
// ---------------------------------------------------------------------------
Macro "AM Trip Rates" (Args)
    r = null

    // Cube lines 2585-2599. Airport trips per household, by income band.
    r.Inc1 = 0.0060
    r.Inc2 = 0.0068
    r.Inc3 = 0.0133
    r.Inc4 = 0.0156
    r.Inc5 = 0.0269

    // Cube lines 2616-2620. Gateway trips per unit of external population,
    // in the class order t11, t12, t21, t22.
    r.External = {0.00090, 0.00039, 0.00179, 0.00022}

    // Cube lines 2676-2677. Non-home-based generation.
    r.NHBEmp = 0.006
    r.NHBExtPop = 0.00095
    r.NHBDowntown = 0.010

    Return(r)
endMacro


// ---------------------------------------------------------------------------
// Step 37's settings block, Cube lines 2860-2882, and the two cost formulas
// beside it. The egress package is one of three the comment offers and the
// deck has package 2 selected; the other two are recorded there and not here.
// ---------------------------------------------------------------------------
Macro "AM Mode Choice Settings" (Args)
    s = null

    // Cube lines 2861-2864.
    s.ParkCharge = Args.AirportParkCharge
    s.WalkCrit = Args.AirportWalkCrit
    s.OvernitePark = Args.AirportOvernitePark

    // Cube lines 2876-2882, egress option package 2.
    s.EgrIvtt = 0
    s.EgrOvtt = 0
    s.EgrShutTime = 0
    s.EgrWalkTime = 2
    s.EgrShutDummy = 0
    s.EgrWalkDummy = 1

    // Cube lines 2886-2894.
    s.PartyCap = 5
    s.TaxiBase = 5.9
    s.TaxiPerMile = 1.3
    s.VanBase = 6
    s.VanPerMile = 0.55
    s.VanDistMax = 40
    s.VanCostSentinel = 999999

    Return(s)
endMacro


// The 1-based position of a zone id in the zone vector, or 0. Every matrix
// read that Cube writes as `[1283]` goes through this, so a zone system that
// does not carry the airport fails here rather than reading the wrong column.
Macro "AM Zone Position" (zone_ids, id)
    p = ArrayPosition(V2A(zone_ids), {id}, )
    Return(p)
endMacro


// ---------------------------------------------------------------------------
// The survey read the way `z=RNO` reads it: an array indexed by record number,
// zero where the number has no record. The survey has 777 records numbered 1
// to 786, so nine positions come back zero, and every consumer treats that the
// way Cube does.
// ---------------------------------------------------------------------------
Macro "AM Survey Vectors" (Args, max_rno, fields)
    tbl = CreateObject("Table", {FileName: Args.AirportSurvey})
    RunMacro("AM Require Fields", tbl, {"RNO"} + fields, "the airport survey")

    v_rno = tbl.RNO
    out = null
    for f in fields do
        src = tbl.(f)
        v = Vector(max_rno, "Double", {{"Constant", 0}})
        for r = 1 to v_rno.length do
            k = v_rno[r]
            if k = null then continue
            k = r2i(k)
            if k >= 1 and k <= max_rno then v[k] = nz(src[r])
        end
        out = out + {v}
    end
    Return(out)
endMacro


// A record-indexed array laid onto the zone vector: position z takes record
// z's value when the zone id is inside the record range, and zero otherwise.
// This is what an unsubscripted survey read gives Cube, and what the
// record-keyed A columns of the trip-end table need.
Macro "AM Frame Records Onto Zones" (zone_ids, v_by_record)
    n = zone_ids.length
    max_rno = v_by_record.length
    out = Vector(n, "Double", {{"Constant", 0}})
    for z = 1 to n do
        id = r2i(zone_ids[z])
        if id >= 1 and id <= max_rno then out[z] = nz(v_by_record[id])
    end
    Return(out)
endMacro


// The named core of the auto skim. Cube builds the name from the period and
// VOT class (`dati@per@_@votcl@`), and `HighwaySkimming.rsc` writes exactly
// those names, so a rename there fails HERE with a message.
Macro "AM Auto Core" (Args, m, base)
    want = base + Args.AirportAutoPeriod + "_" +
           String(Args.AirportAutoVOTClass)
    names = m.GetCoreNames()
    if ArrayPosition(names, {want}, ) = 0
        then Throw("AM Auto Core: the auto skim has no core '" + want +
                   "'. It carries " + String(names.length) +
                   " cores, the first being " + names[1] + ".")
    Return(want)
endMacro


// The named core of the transit skim, `ivtt@trper@` and friends. Cube's step
// 31 addresses six of these BY NUMBER through `matval`, and the skim's own
// name list at deck line 1122 is what maps those numbers onto these names.
Macro "AM Transit Core" (Args, m, base)
    want = base + Args.AirportTransitPeriod
    names = m.GetCoreNames()
    if ArrayPosition(names, {want}, ) = 0
        then Throw("AM Transit Core: the transit skim has no core '" + want +
                   "'. It carries " + String(names.length) +
                   " cores, the first being " + names[1] + ".")
    Return(want)
endMacro


Macro "AM Require Fields" (tbl, fields, what)
    have = tbl.GetFieldNames()
    for f in fields do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("AirportModel: " + what + " has no '" + f +
                       "' column.")
    end
    Return(1)
endMacro
