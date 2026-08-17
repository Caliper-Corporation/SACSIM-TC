// ===========================================================================
// AuxiliaryDemand.rsc -- SACSIM23, Cube steps 41 through 46
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 3253-3448.
// Block map: converted_model\analysis\BLOCK_MAP.md, "AuxiliaryDemand.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "AuxiliaryDemand.rsc".
//
// THE SIX BLOCKS, in the order the flowchart node runs them
// ---------------------------------------------------------
//   step 41  token `run pgm=network` for _zones      folded away, U-06 class
//   step 42  commercial vehicle trip ends            "AD CV Trip Ends"
//   step 43  commercial vehicle distribution         "AD CV Distribution"
//   step 44  a SECOND token network run              folded away, U-06 class
//   step 45  through trips into a matrix             "AD Thru Trips"
//   step 46  compile the auxiliary vehicle trips     "AD Compile Vehicle Trips"
//
// WHAT THIS STEP IS FOR
// ----------------------
// Everything the activity model does not produce, assembled into nine
// period matrices of vehicle demand that the assignment adds to DaySim's own.
// Four streams feed it, and only one is generated here:
//
//   commercial vehicles     generated and distributed in steps 42 and 43
//   through trips           a coded 60-row table, step 45
//   external trips          from ExternalModel.rsc
//   airport trips           from AirportModel.rsc
//
// So this file is mostly step 46, which is time-of-day splitting and
// occupancy splitting rather than demand generation.
//
// IT CANNOT RUN UNTIL AirportModel.rsc EXISTS
// --------------------------------------------
// Step 46 reads `trips.airport.mat` and `pnrautopersik.airport.mat`, both
// produced by Cube steps 30 to 40, which are not converted yet. There is no
// way round it: the airport streams enter the drive-alone, shared-ride-2 and
// shared-ride-3 cores directly, so a run without them understates auxiliary
// demand rather than merely omitting a report.
//
// `AD Check Inputs` therefore throws when they are absent, naming them. That
// is deliberate, and it means ROADMAP's "minimal feedback loop" milestone
// (skim, DaySim, assign) needs either AirportModel converted first or an
// explicit zero-airport stub decided on the record. See TODO.md.
//
// THE ONE LEGACY CALL, AND WHY IT IS HERE
// ----------------------------------------
// `tier_check.py` reports `contains_legacy` on this file on `OpenFile` only,
// at one site: `todfactors.txt` opens with two `;` comment lines, the second
// of which is the column header, so a table open would take one for data.
//
// A NEW legacy call that is not `OpenFile` is a defect.
//
// TWO TOKEN NETWORK RUNS, NOT ONE
// --------------------------------
// Steps 41 and 44 are both `run pgm=network` blocks whose entire body is
// `log var=_zones`, thirty lines apart, with no intervening block that could
// have disturbed the value. The second is redundant even in Cube. Both
// convert to nothing, for the reason U-06 gives.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-14  An unconnected zone pair reaches the commercial vehicle gravity
//         model as a two-minute trip and receives the most attractive
//         friction factor in the table. This is D-07's hazard arriving by a
//         different route, and unlike step 18's it is REACHABLE.
//   S-20  The gravity stopping rule again; step 43 codes the same
//         `MAXITERS=25 MAXRMSE=10` as step 18.
//   S-21  The gateway table is not delivered for 2020, and step 42 needs it.
//   I-24  A second token network run that even Cube did not need.
//
// WHERE THE CALIBRATED NUMBERS LIVE
// ----------------------------------
// Step 42's commercial vehicle rates and step 46's occupancy splits are
// declared in "AD Rates" with their Cube line numbers, the same arrangement
// `ExternalModel.rsc` uses and for the same reason: they belong in a
// parameter table and Phase 2 has none yet.
//
// The occupancy splits are worth reading before changing anything. Each of
// the four external purposes splits across drive alone, shared ride 2 and
// shared ride 3+ in shares that sum to 1.0, and the shared-ride shares are
// then DIVIDED by 2 and 3.5 to turn person trips into vehicle trips. The
// through-trip split (0.40 / 0.35 / 0.25) is NOT divided, because through
// trips are coded as vehicles already. Losing that distinction would inflate
// through demand by roughly a factor of two.
// ===========================================================================

Macro "AuxiliaryDemand" (Args, Result)
    RunMacro("AD Check Inputs", Args)
    RunMacro("AD CV Trip Ends", Args)
    RunMacro("AD CV Distribution", Args)
    RunMacro("AD Thru Trips", Args)
    RunMacro("AD Compile Vehicle Trips", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The airport inputs are checked FIRST and named separately, because their
// absence is a sequencing problem rather than a data problem and the message
// should say so.
// ---------------------------------------------------------------------------
Macro "AD Check Inputs" (Args)
    for f in {Args.TripsAirport, Args.PNRAutoPersonIK} do
        if GetFileInfo(f) = null
            then Throw("AuxiliaryDemand: " + String(f) + " is missing. It is " +
                       "produced by AirportModel.rsc (Cube steps 30-40), " +
                       "which must run before this step. Step 46 adds the " +
                       "airport streams into the drive-alone and shared-ride " +
                       "cores, so a run without them understates demand " +
                       "rather than omitting a report.")
    end
    for f in {Args.ZonalSummary15, Args.ExternalIXXI, Args.ThruTrips,
              Args.FrictionFactors, Args.TODFactors, Args.HwySkimMd5V1,
              Args.TripsExternal} do
        if GetFileInfo(f) = null
            then Throw("AuxiliaryDemand: required input not found: " +
                       String(f) + ". The 2020 delivery contains no gateway " +
                       "table (S-21).")
    end
    if GetFileInfo(Args.Links) = null
        then Throw("AuxiliaryDemand: the working network is missing: " +
                   String(Args.Links))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 42, lines 3261-3298. Commercial vehicle trip ends, two vehicle
// classes, from households and employment.
//
//     empnr = empedu+empgov+empofc+empoth+empsvc+empmed+empind
//     cv2x  = 1.23 * (0.25*tothh + 0.68*(empret+empfoo) + 0.40*empnr)
//     cv3x  = 0.90 * (0.003*tothh + 0.057*(empofc+empmed+empedu)
//                                 + 0.110*(empind+empoth))
//
// `empnr` is employment that is neither retail nor food, and the deck's own
// comment cites Table 13 of the Sacmet-2001 documentation for the rates.
//
// The generated value is used for BOTH ends: `p[1] = cv2x + c2xi` and
// `a[1] = cv2x + c2ix`. A commercial vehicle trip is treated as symmetric in
// generation, and the two ends differ only by the gateway columns added to
// them. That is why the balance below moves so little.
//
// Cube then balances attractions to the production total, per class, exactly
// as step 17 does:
//
//     a[1] = p[1][0] / a[1][0] * a[1]
//
// which is what makes step 43's doubly-constrained run legal.
//
// The output is a DBF here (`pao = tripends.cv.dbf, dbf=1`), not the
// fixed-width text step 17 writes, and it is written INSIDE the adjust phase
// so it carries the balanced attractions rather than the raw ones.
// ---------------------------------------------------------------------------
Macro "AD CV Trip Ends" (Args)
    zone_ids = RunMacro("AD Zone IDs", Args)
    n = zone_ids.length
    r = RunMacro("AD Rates", Args)

    zsum = CreateObject("Table", {FileName: Args.ZonalSummary15})
    need = {"TAZ", "TOTHH", "EMPEDU", "EMPFOO", "EMPGOV", "EMPIND", "EMPMED",
            "EMPOFC", "EMPRET", "EMPSVC", "EMPOTH"}
    RunMacro("AD Require Fields", zsum, need, "the zonal summary")
    cols = null
    for f in need do
        if f <> "TAZ" then cols = cols + {zsum.(f)}
    end
    fv = RunMacro("AD Frame By Zone", zone_ids, zsum.TAZ, cols)
    z = null
    for i = 2 to need.length do
        z.(need[i]) = fv[i - 1]
    end

    empnr = z.EMPEDU + z.EMPGOV + z.EMPOFC + z.EMPOTH + z.EMPSVC + z.EMPMED +
            z.EMPIND

    cv2x = r.CV2Scale * (r.CV2HH * z.TOTHH +
                         r.CV2Ret * (z.EMPRET + z.EMPFOO) +
                         r.CV2NonRet * empnr)
    cv3x = r.CV3Scale * (r.CV3HH * z.TOTHH +
                         r.CV3Off * (z.EMPOFC + z.EMPMED + z.EMPEDU) +
                         r.CV3Ind * (z.EMPIND + z.EMPOTH))

    ixxi = CreateObject("Table", {FileName: Args.ExternalIXXI})
    RunMacro("AD Require Fields", ixxi, {"Z", "C2XI", "C2IX", "C3XI", "C3IX"},
             "the gateway table")
    g = RunMacro("AD Frame By Zone", zone_ids, ixxi.Z,
                 {ixxi.C2XI, ixxi.C2IX, ixxi.C3XI, ixxi.C3IX})

    v_p1 = cv2x + g[1]
    v_a1 = cv2x + g[2]
    v_p2 = cv3x + g[3]
    v_a2 = cv3x + g[4]

    v_a1 = RunMacro("AD Balance", v_p1, v_a1, "CV 2-axle")
    v_a2 = RunMacro("AD Balance", v_p2, v_a2, "CV 3-plus-axle")

    out = CreateObject("Table", {Fields: {
        {FieldName: "TAZ", Type: "Integer", Description: "Zone"},
        {FieldName: "P1", Type: "Real", Decimals: 3,
         Description: "2-axle commercial vehicle productions"},
        {FieldName: "P2", Type: "Real", Decimals: 3,
         Description: "3-plus-axle commercial vehicle productions"},
        {FieldName: "A1", Type: "Real", Decimals: 3,
         Description: "2-axle attractions, balanced to P1"},
        {FieldName: "A2", Type: "Real", Decimals: 3,
         Description: "3-plus-axle attractions, balanced to P2"}}})
    out.AddRows({EmptyRows: n})
    out.TAZ = zone_ids
    out.P1 = v_p1
    out.P2 = v_p2
    out.A1 = v_a1
    out.A2 = v_a2
    out.Export({FileName: Args.CVTripEnds})

    Return(1)
endMacro


// Cube's `phase=adjust` balance: scale attractions to the production total.
Macro "AD Balance" (v_p, v_a, what)
    tot_p = v_p.Sum()
    tot_a = v_a.Sum()
    if tot_a <= 0
        then Throw("AD Balance: " + what + " has zero total attractions, so " +
                   "the balance to the production total cannot be applied.")
    Return(v_a * (tot_p / tot_a))
endMacro


// ---------------------------------------------------------------------------
// Cube step 43, lines 3302-3339. Two doubly-constrained gravity models over
// one impedance, each with its own friction column.
//
//     LOOKUP[1]=1, RESULT=8      ; 2-axle
//     LOOKUP[2]=1, RESULT=9      ; 3-plus-axle
//     mw[8] = mi.1.1 + 2         ; midday skim plus a flat terminal time
//     if (i<=30 && j<=30) mw[8] = 32767
//
// The terminal time is a flat two minutes on every cell, not the per-gateway
// value step 18 uses, and the barrier on gateway-to-gateway cells is the same
// 32767 that suppresses through trips there.
//
// The friction factors are interpolated onto a matrix and handed over as
// `FFMatrix`, for the reason `ExternalModel.rsc`'s header gives: TransCAD's
// tabulated friction option is a step function and Cube codes
// `INTERPOLATE=Y`. Both purposes share one impedance and differ only in the
// friction column, so the impedance matrix is built once and two friction
// cores are computed on it.
//
// D-14. The flat two minutes is also what makes this step reachable where
// step 18 was not. An unconnected pair comes out of the highway skim at zero,
// so it arrives here as a two-minute trip, which is INSIDE the table's range
// and lands on its most attractive row. See the register.
// ---------------------------------------------------------------------------
Macro "AD CV Distribution" (Args)
    zone_ids = RunMacro("AD Zone IDs", Args)
    n = zone_ids.length
    ext_max = Args.ExternalZoneMax

    v_ext = Vector(n, "Double", {{"Constant", 0}})
    for z = 1 to n do
        if zone_ids[z] <= ext_max then v_ext[z] = 1
    end
    v_ext_o = CopyVector(v_ext)
    v_ext_o.rowbased = false

    work = Args.DemandFolder + "\\_work_cvimp.mtx"
    if GetFileInfo(work) <> null then DeleteFile(work)
    m = RunMacro("AD New Matrix", work, zone_ids,
                 {"Impedance", "FF2", "FF3"}, "CV distribution working")

    skim = CreateObject("Matrix", Args.HwySkimMd5V1)
    core = RunMacro("AD Time Core", skim)
    m.Impedance := skim.(core) + Args.CVTerminalTime
    m.Impedance := if (v_ext_o * v_ext) = 1 then 32767 else m.Impedance
    skim = null

    // Columns 8 and 9 of the friction table: 2-axle and 3-plus-axle.
    RunMacro("EM Friction Matrix", Args, m, "Impedance", "FF2", 8)
    RunMacro("EM Friction Matrix", Args, m, "Impedance", "FF3", 9)

    if GetFileInfo(Args.TripsCV) <> null then DeleteFile(Args.TripsCV)

    obj = CreateObject("Distribution.Gravity")
    obj.AddDatasource({TableName: Args.CVTripEnds})
    obj.OutputMatrix({MatrixFile: Args.TripsCV,
                      MatrixLabel: "Commercial vehicle trips",
                      Compression: "true",
                      ColumnMajor: "false"})
    obj.ResetPurposes()
    obj.AddPurpose({Name: "CV2X",
                    Production: "P1",
                    Attraction: "A1",
                    ConstraintType: "Doubly",
                    Iterations: Args.GravityIterations,
                    Convergence: Args.GravityConvergence,
                    ImpedanceMatrix: {MatrixFile: work, Matrix: "Impedance"},
                    FFMatrix: {MatrixFile: work, Matrix: "FF2"}})
    obj.AddPurpose({Name: "CV3X",
                    Production: "P2",
                    Attraction: "A2",
                    ConstraintType: "Doubly",
                    Iterations: Args.GravityIterations,
                    Convergence: Args.GravityConvergence,
                    ImpedanceMatrix: {MatrixFile: work, Matrix: "Impedance"},
                    FFMatrix: {MatrixFile: work, Matrix: "FF3"}})
    obj.Run()
    res = obj.GetResult()
    if res = null
        then Throw("AD CV Distribution: the gravity model returned no result.")

    m = null
    if GetFileInfo(work) <> null then DeleteFile(work)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 45, lines 3356-3368. The coded through-trip table becomes a
// two-core matrix.
//
//     filei mati[1]=.\?_thru.dbf, pattern=IJM:V, fields=i,j,0,auxx,c3xx
//
// M is implied and starts at 1 on each record, so `auxx` fills core 1 and
// `c3xx` core 2. The delivered 2035 table carries SIXTY records over the
// thirty gateways: through movements only, gateway to gateway, coded by hand.
//
// The values are daily NON-DIRECTIONAL vehicle trips, which is why step 46
// averages each with its own transpose before splitting by time of day.
//
// S-19 asks whether Cube's per-record matrix read adds or replaces on a
// repeated cell. Here the question is settled by the data rather than left
// open: the loader below CHECKS that no (i, j) pair appears twice and throws
// if one does, so the two readings cannot differ on this input.
// ---------------------------------------------------------------------------
Macro "AD Thru Trips" (Args)
    zone_ids = RunMacro("AD Zone IDs", Args)

    thru = CreateObject("Table", {FileName: Args.ThruTrips})
    RunMacro("AD Require Fields", thru, {"I", "J", "AUXX", "C3XX"},
             "the through-trip table")

    v_i = thru.I
    v_j = thru.J
    nrec = v_i.length
    seen = null
    for k = 1 to nrec do
        key = String(r2i(nz(v_i[k]))) + "_" + String(r2i(nz(v_j[k])))
        if seen.(key) <> null
            then Throw("AD Thru Trips: " + String(Args.ThruTrips) +
                       " codes the pair " + key + " more than once. Cube's " +
                       "per-record matrix read is documented neither to add " +
                       "nor to replace on a repeated cell (S-19), so a " +
                       "duplicate here has no faithful conversion.")
        seen.(key) = 1
    end

    if GetFileInfo(Args.TripsThru) <> null then DeleteFile(Args.TripsThru)
    m = RunMacro("AD New Matrix", Args.TripsThru, zone_ids, {"auxx", "c3xx"},
                 "Through trips, daily non-directional vehicles")

    // A core-name column is what `UpdateFromTable` addresses a core by, and
    // this table has none, so each core is loaded by its own value field.
    // U-08's reasoning, applied to a table we did not write.
    work = Args.DemandFolder + "\\_work_thru.bin"
    if GetFileInfo(work) <> null then DeleteFile(work)
    w = thru.Export({FileName: work, FieldNames: {"I", "J", "AUXX", "C3XX"}})
    w.AddFields({Fields: {{FieldName: "CORE", Type: "String", Width: 8}}})

    pairs = {{"auxx", "AUXX"}, {"c3xx", "C3XX"}}
    for pr in pairs do
        core_name = pr[1]
        value_field = pr[2]
        w.CORE = core_name
        m.UpdateFromTable({Table: w,
                           RowIDField: "I",
                           ColumnIDField: "J",
                           CoreNameField: "CORE",
                           ValueField: value_field,
                           Method: "Add",
                           MissingIsZero: "true"})
    end

    w = null
    m = null
    if GetFileInfo(work) <> null then DeleteFile(work)

    AppendToLogFile(0, "AD Thru Trips: " + String(nrec) + " coded pairs")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 46, lines 3372-3448. Nine period matrices, five cores each.
//
// THREE SYMMETRIZATIONS FIRST, Cube lines 3410-3416
// --------------------------------------------------
//     mw[1] = (auxx + auxx.t)*0.5        through autos
//     mw[2] = (c3xx + c3xx.t)*0.5        through commercial vehicles
//     mw[3] = (cv2x + cv2x.t)*0.5        commercial 2-axle
//     mw[4] = (cv3x + cv3x.t)*0.5        commercial 3-plus-axle
//
// All four are daily non-directional totals, so averaging each with its
// transpose turns a production-to-attraction table into a directional one
// carrying half the movement each way.
//
// THE AIRPORT STREAMS, Cube lines 3420-3425
// ------------------------------------------
//     mw[5] = apvtda + ap1td            drive alone, PA direction
//     mw[6] = apvts2 + ap2td/2          shared ride 2
//     mw[7] = apvts3 + ap3td/3.5        shared ride 3+
//     mw[8..10] the same, transposed    the AP direction
//
// `apvt*` is already vehicles; `ap*td` is the park-and-ride auto PERSON
// matrix, so it is divided by the occupancy of its own class. The 3.5 is
// SACSIM's assumed occupancy for the three-or-more category and appears in
// four separate places in this block.
//
// THE PERIOD LOOP, Cube lines 3427-3446
// --------------------------------------
// Each external purpose is split by time of day with SEPARATE production-to-
// attraction and attraction-to-production factors, which is what lets the
// morning peak carry outbound work trips and the evening peak the return:
//
//     xwk = xwk*wk_pa[p] + xwk.t*wk_ap[p]
//
// Then occupancy. The four external purposes split across the three
// occupancy classes in shares summing to 1.0, and the shared-ride shares are
// divided by 2 and 3.5 to become vehicles. Through trips take their own
// split and are NOT divided, because they are coded as vehicles already.
// Commercial vehicles are not split by occupancy at all: they are their own
// two classes.
//
// The one asymmetry worth noting is in the last core. Through COMMERCIAL
// vehicles ride in C3, the three-plus-axle class, alongside the generated
// 3-axle demand:
//
//     C3 = cv3x_sym * cv3[p] + thrucv_sym * xxcv[p]
//
// while through AUTOS are split across the three passenger classes. So a
// through truck is always a heavy truck and a through car can be any
// occupancy. That is as coded.
// ---------------------------------------------------------------------------
Macro "AD Compile Vehicle Trips" (Args)
    zone_ids = RunMacro("AD Zone IDs", Args)
    periods = Args.periods
    r = RunMacro("AD Rates", Args)
    tod = RunMacro("AD Read TOD Factors", Args, periods.length)
    scratch = Args.DemandFolder + "\\_work_auxT.mtx"

    thru = CreateObject("Matrix", Args.TripsThru)
    cv = CreateObject("Matrix", Args.TripsCV)
    ext = CreateObject("Matrix", Args.TripsExternal)
    air = CreateObject("Matrix", Args.TripsAirport)
    pnr = CreateObject("Matrix", Args.PNRAutoPersonIK)

    RunMacro("AD Require Cores", ext, {"xwk", "xpb", "xsh", "xsr"},
             Args.TripsExternal)
    RunMacro("AD Require Cores", air, {"apvtda", "apvts2", "apvts3"},
             Args.TripsAirport)
    RunMacro("AD Require Cores", pnr, {"ap1td", "ap2td", "ap3td"},
             Args.PNRAutoPersonIK)

    // One transposed copy of each source, built once rather than per period.
    if GetFileInfo(scratch) <> null then DeleteFile(scratch)
    t_thru = thru.Transpose({OutputFile: scratch + ".thru",
                             Cores: {"auxx", "c3xx"}})
    t_cv = cv.Transpose({OutputFile: scratch + ".cv",
                         Cores: {"CV2X", "CV3X"}})
    t_ext = ext.Transpose({OutputFile: scratch + ".ext",
                           Cores: {"xwk", "xpb", "xsh", "xsr"}})
    t_air = air.Transpose({OutputFile: scratch + ".air",
                           Cores: {"apvtda", "apvts2", "apvts3"}})
    t_pnr = pnr.Transpose({OutputFile: scratch + ".pnr",
                           Cores: {"ap1td", "ap2td", "ap3td"}})

    // The four daily non-directional streams, halved onto each direction.
    base = RunMacro("AD New Matrix", scratch + ".base", zone_ids,
                    {"xxau", "xxcv", "cv2", "cv3",
                     "apda", "aps2", "aps3", "apdaT", "aps2T", "aps3T",
                     "xwk", "xpb", "xsh", "xsr", "xx"},
                    "Auxiliary demand working")
    base.xxau := (thru.auxx + t_thru.auxx) * 0.5
    base.xxcv := (thru.c3xx + t_thru.c3xx) * 0.5
    base.cv2 := (cv.CV2X + t_cv.CV2X) * 0.5
    base.cv3 := (cv.CV3X + t_cv.CV3X) * 0.5

    // Airport: vehicles plus park-and-ride persons converted at their own
    // occupancy.
    o2 = Args.OccupancyS2
    o3 = Args.OccupancyS3
    base.apda := air.apvtda + pnr.ap1td
    base.aps2 := air.apvts2 + pnr.ap2td / o2
    base.aps3 := air.apvts3 + pnr.ap3td / o3
    base.apdaT := t_air.apvtda + t_pnr.ap1td
    base.aps2T := t_air.apvts2 + t_pnr.ap2td / o2
    base.aps3T := t_air.apvts3 + t_pnr.ap3td / o3

    for p = 1 to periods.length do
        per = periods[p]
        suffix = RunMacro("AD Period Suffix", per)
        target = Args.("VehAux" + suffix)
        if target = null
            then Throw("AD Compile Vehicle Trips: Args.VehAux" + suffix +
                       " is not declared.")
        if GetFileInfo(target) <> null then DeleteFile(target)

        out = RunMacro("AD New Matrix", target, zone_ids,
                       {"DA", "S2", "S3", "C2", "C3"},
                       "Auxiliary vehicle trips " + per)

        // The four external purposes, split by time of day in both
        // directions. The cores are declared once with the matrix and
        // overwritten each period, rather than added and dropped nine times.
        base.xwk := ext.xwk * tod.wk_pa[p] + t_ext.xwk * tod.wk_ap[p]
        base.xpb := ext.xpb * tod.pb_pa[p] + t_ext.xpb * tod.pb_ap[p]
        base.xsh := ext.xsh * tod.sh_pa[p] + t_ext.xsh * tod.sh_ap[p]
        base.xsr := ext.xsr * tod.sr_pa[p] + t_ext.xsr * tod.sr_ap[p]
        base.xx := base.xxau * tod.xxau[p]

        out.DA := (base.xwk * r.WkDA + base.xpb * r.PbDA +
                   base.xsh * r.ShDA + base.xsr * r.SrDA) +
                  base.xx * r.XxDA +
                  base.apda * tod.ap_pa[p] + base.apdaT * tod.ap_ap[p]

        out.S2 := (base.xwk * r.WkS2 + base.xpb * r.PbS2 +
                   base.xsh * r.ShS2 + base.xsr * r.SrS2) / o2 +
                  base.xx * r.XxS2 +
                  base.aps2 * tod.ap_pa[p] + base.aps2T * tod.ap_ap[p]

        out.S3 := (base.xwk * r.WkS3 + base.xpb * r.PbS3 +
                   base.xsh * r.ShS3 + base.xsr * r.SrS3) / o3 +
                  base.xx * r.XxS3 +
                  base.aps3 * tod.ap_pa[p] + base.aps3T * tod.ap_ap[p]

        out.C2 := base.cv2 * tod.cv2[p]
        out.C3 := base.cv3 * tod.cv3[p] + base.xxcv * tod.xxcv[p]

        out = null
    end

    thru = null
    cv = null
    ext = null
    air = null
    pnr = null
    t_thru = null
    t_cv = null
    t_ext = null
    t_air = null
    t_pnr = null
    base = null
    for s in {".thru", ".cv", ".ext", ".air", ".pnr", ".base"} do
        if GetFileInfo(scratch + s) <> null then DeleteFile(scratch + s)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `todfactors.txt`, Cube's `zdati[1]` at line 3382. Nine rows, one per
// highway period, keyed 1 to 9 in the same order as `Args.periods`.
//
// Read positionally because Cube reads it positionally (`z=#1, pb_pa=3, ...`).
// Column 2 is the period's own name and is skipped by both.
//
// The two leading `;` lines are a description and a column header, and the
// header is itself commented, which is why this is a hand parse rather than a
// table open.
// ---------------------------------------------------------------------------
Macro "AD Read TOD Factors" (Args, n_periods)
    names = {"pb_pa", "sh_pa", "sr_pa", "wk_pa", "pb_ap", "sh_ap", "sr_ap",
             "wk_ap", "cv2", "cv3", "xxcv", "xxau", "ap_pa", "ap_ap"}
    n_col = names.length + 2

    dim slot[n_periods]
    for k = 1 to n_periods do
        slot[k] = 0
    end
    out = null
    for nm in names do
        out.(nm) = CopyArray(slot)
    end

    count = 0
    fh = OpenFile(Args.TODFactors, "r")
    while not FileAtEOF(fh) do
        line = ReadLine(fh)
        parts = null
        if line <> null then parts = ParseString(line, " \t")
        if parts <> null and parts.length >= n_col then do
            if Left(parts[1], 1) <> ";" then do
                p = r2i(s2r(parts[1]))
                if p >= 1 and p <= n_periods then do
                    for k = 1 to names.length do
                        row = out.(names[k])
                        row[p] = s2r(parts[k + 2])
                        out.(names[k]) = row
                    end
                    count = count + 1
                end
            end
        end
    end
    CloseFile(fh)

    if count <> n_periods
        then Throw("AD Read TOD Factors: " + String(Args.TODFactors) +
                   " parsed " + String(count) + " period rows, expected " +
                   String(n_periods) + ".")
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// The calibrated numbers of steps 42 and 46, in one place.
//
// Commercial vehicle rates: Cube lines 3277-3278, cited there to Table 13 of
// the Sacmet-2001 documentation.
//
// Occupancy splits: Cube lines 3439-3441. Each purpose's three shares sum to
// 1.0. The shared-ride shares become vehicles by division at the call site,
// not here, because the through-trip shares are NOT divided.
// ---------------------------------------------------------------------------
Macro "AD Rates" (Args)
    r = null

    // Cube line 3277.
    r.CV2Scale = 1.23
    r.CV2HH = 0.25
    r.CV2Ret = 0.68
    r.CV2NonRet = 0.40

    // Cube line 3278.
    r.CV3Scale = 0.90
    r.CV3HH = 0.003
    r.CV3Off = 0.057
    r.CV3Ind = 0.110

    // Cube lines 3439-3441, external purposes: person-trip occupancy shares.
    r.WkDA = 0.890
    r.WkS2 = 0.085
    r.WkS3 = 0.025
    r.PbDA = 0.54
    r.PbS2 = 0.29
    r.PbS3 = 0.17
    r.ShDA = 0.45
    r.ShS2 = 0.40
    r.ShS3 = 0.15
    r.SrDA = 0.29
    r.SrS2 = 0.31
    r.SrS3 = 0.40

    // Through autos: already VEHICLES, so these are a vehicle-class split and
    // are deliberately not divided by occupancy.
    r.XxDA = 0.40
    r.XxS2 = 0.35
    r.XxS3 = 0.25

    Return(r)
endMacro


Macro "AD Require Fields" (tbl, fields, what)
    have = tbl.GetFieldNames()
    for f in fields do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("AuxiliaryDemand: " + what + " has no '" + f +
                       "' column.")
    end
    Return(1)
endMacro


Macro "AD Require Cores" (m, cores, what)
    have = m.GetCoreNames()
    for c in cores do
        if ArrayPosition(have, {c}, ) = 0
            then Throw("AuxiliaryDemand: " + String(what) + " has no '" + c +
                       "' core.")
    end
    Return(1)
endMacro


Macro "AD New Matrix" (path, zone_ids, cores, label)
    obj = CreateObject("Matrix", {Empty: TRUE})
    obj.CreateFromArrays({
        RowIDs: V2A(zone_ids),
        ColIDs: V2A(zone_ids),
        MatrixNames: cores,
        RowIndexName: "Origin",
        ColIndexName: "Destination",
        NewMatrixInfo: {FileName: path,
                        MatrixLabel: label,
                        DataType: "Double",
                        Compressed: 1,
                        ColumnMajor: 0}})
    m = CreateObject("Matrix", path)
    for c in cores do
        m.(c) := 0
    end
    Return(m)
endMacro


Macro "AD Time Core" (m)
    names = m.GetCoreNames()
    for want in {"Time", "CongTime", "TravelTime"} do
        if ArrayPosition(names, {want}, ) > 0 then Return(want)
    end
    Throw("AD Time Core: the auto skim carries no time core.")
endMacro


// "h07" -> "H07", "md5" -> "Md5", matching the Args registry's suffixes.
Macro "AD Period Suffix" (per)
    Return(Upper(Left(per, 1)) + Right(per, 2))
endMacro


Macro "AD Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids", Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("AD Zone IDs: the network has no centroid nodes.")
    ids = SortVector(nodes.ID)
    nodes.ChangeSet()
    Return(ids)
endMacro


Macro "AD Frame By Zone" (zone_ids, keys, values)
    n_zone = zone_ids.length
    max_zone = r2i(zone_ids[n_zone])

    dim slot[max_zone]
    for i = 1 to keys.length do
        k = keys[i]
        if k = null then continue
        k = r2i(k)
        if k >= 1 and k <= max_zone then slot[k] = i
    end

    out = null
    for c = 1 to values.length do
        v = Vector(n_zone, "Double", {{"Constant", 0}})
        src = values[c]
        for z = 1 to n_zone do
            i = slot[r2i(zone_ids[z])]
            if i <> null then v[z] = nz(src[i])
        end
        out = out + {v}
    end
    Return(out)
endMacro
