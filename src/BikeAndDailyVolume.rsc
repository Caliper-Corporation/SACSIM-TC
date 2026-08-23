// ===========================================================================
// BikeAndDailyVolume.rsc -- SACSIM23, Cube steps 13, 14 and 15
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 1239-1456.
// Block map: converted_model\analysis\BLOCK_MAP.md, "BikeAndDailyVolume.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "BikeAndDailyVolume.rsc".
//
// WHAT IS HERE
// ------------
//   steps 13+14  daily volume, accumulated       "BK Daily Volume"
//   step 14      bike route-choice distances     "BK Bike Distance"
//   step 14b     the bike network                "BK Build Network"
//   step 15      the seven-core skim             "BK Skim"
//   (post-15)    one CONVERTMAT call             "BK Export OMX"
//
// This runs INSIDE the feedback loop, once per pass. It is the LAST of
// DaySim's 43 skim files: 27 auto, 15 transit, and `skim.bike.omx`.
//
// THE MODEL THIS STEP CARRIES
// ----------------------------
// A bike path is not chosen on distance. It is chosen on a GENERALIZED
// distance that penalises riding in traffic and rewards a bike facility, so
// the same mile counts for less on a class 1 path and for up to four times
// more on a busy street with no bike lane. Cube builds that as a per-link
// multiplier on the coded distance:
//
//     bikedist = distance * distfac(bike class, daily volume)
//
// and then skims the minimum-generalized-distance path while PATHTRACING the
// real distance and four exposure measures along it. DaySim reads the
// generalized distance as the bike impedance (and as time, at 6 minutes per
// mile) and the four exposure cores as attributes of the route.
//
// So `dyv`, the daily two-way volume, is not a reporting quantity here. It is
// an INPUT to route choice, and that is why this step sits inside the
// feedback loop and reads the assignment.
//
// STEPS 13 AND 14 ARE ONE SUM SPLIT IN TWO, AND THE SPLIT IS A CUBE LIMIT
// -----------------------------------------------------------------------
// Cube accumulates the nine periods' volumes in two passes through two
// networks, because one `RUN PGM=NETWORK` can only read so many `NETI` files:
//
//     step 13   dyv  = h07 + h08 + h09 + md5              -> temp.net
//     step 14   dyv += h15 + h16 + h17 + ev2 + n11
//
// U-01 leaves one working link database carrying every period as a field, so
// there are no nine networks to read and no `temp.net` to write. The two
// passes collapse into one sum and `Args.DailyVolumeNet` is retired. U-17.
//
// `vt_1` is Cube's TWO-WAY total volume for the assignment, so the sum here
// is `AB_<per>_VOL + BA_<per>_VOL` over the nine periods, which is what
// `HA Write Back` writes.
//
// **On feedback iteration 1 those fields are zero**, because no assignment
// has run yet. Every link therefore reads as `dyv = 0`, which puts every
// distance factor on its own floor -- 1.0 with no facility, 0.80 on class 1,
// 0.90 on class 2 -- and leaves `dist03` and `dist04` empty. Cube has the
// same shape on its first pass for the same reason, except that its
// `vo.*.net` files are left over from an earlier run. Same warm-start
// residual as the transit skim; see S-04.
//
// WHAT THE DISTANCE FACTOR DOES, AND THE CLAMPS THAT MAKE IT PIECEWISE
// ---------------------------------------------------------------------
// Each bike class has a quadratic in daily volume, a ceiling and a floor:
//
//   bike  formula (dyv >= 10000)                       floor   ceiling
//   ----  ----------------------------------------     -----   -------
//    0    1.00 - 1.0e-6*dyv + 1.00e-9*dyv^2             1.00     2.50
//    1    (no formula -- a flat 0.80)                    --       --
//    2    0.90 - 1.0e-6*dyv + 4.5e-10*dyv^2             0.90     1.50
//    3    1.00 - 1.0e-6*dyv + 6.0e-10*dyv^2             1.00     2.00
//    8    1.10 - 1.0e-6*dyv + 1.85e-9*dyv^2             1.10     4.00
//    9    1.00 - 1.0e-6*dyv + 1.30e-9*dyv^2             1.00     3.00
//
// **Below 10,000 vehicles a day the factor is the FLOOR, and that is a
// consequence of how Cube writes it rather than something it states.** The
// source sets `distfacN = 0.0`, computes the formula only when
// `dyv >= 10000`, and then clamps. On a quiet link the formula never runs, so
// the clamp lifts 0.0 up to the floor. Transcribing the three statements in
// order reproduces it; "simplifying" the guard away does not.
//
// A bike class outside {0, 1, 2, 3, 8, 9} keeps the default factor of 1.0.
// Class 8 and 9 are the deck's "gauntlet" facilities, without and with a
// bike lane.
//
// THE FOUR EXPOSURE CORES
// ------------------------
// Distance ridden on each kind of link, traced along the chosen path:
//
//   dist01  on a class 1 facility
//   dist02  on a class 2 facility carrying at most 15,000 a day
//   dist03  on a high-volume road WITH a lane, or a moderate one WITHOUT
//   dist04  on a very high-volume road WITH a lane, or a high one WITHOUT
//
// The thresholds are per bike class and they overlap deliberately: a link can
// be in both `dist03` and `dist04`. `bike >= 8` catches both gauntlet
// classes and anything above them.
//
// TWO SOURCE DEFECTS, BOTH REPRODUCED
// ------------------------------------
//   D-20  The WALK intrazonal distance is computed from the WRONG CORE.
//         Cube writes `iz7 = lowest(6,...)` where every sibling reads its own
//         core, so `WALKDIST`'s diagonal is half the smallest non-zero
//         `dist04` in the row -- a distance on very high-volume roads --
//         rather than half the nearest walk distance. Reproduced exactly.
//   D-21  Bike and walk paths may route THROUGH zone centroids. Cube sets
//         `THRUNODE=31` on both PATHLOADs, where the default is `ZONES+1`
//         and excludes every centroid as an intermediate point. At 31 only
//         the thirty external stations are barred, so all 2,285 internal
//         centroids become through-nodes and a path may hop between zones on
//         their connectors.
//
// D-21 is reproduced by designating ONLY nodes 1-30 as centroids on this
// network. That is the exact inverse of what every other network in this
// model does, and it is deliberate: read the register entry before
// "correcting" it.
//
// THE LINK EXCLUSION IS THE TRANSIT WALK RULE AGAIN
// --------------------------------------------------
// Step 14 deletes every link whose `capclass mod 10` is 1, 6, 8 or 9 --
// freeways, ramps and their kin. That is character for character the
// `EXCLUDELINK` test on both of the transit skim's `GENERATE` blocks, and it
// carries the same limitation: Cube's test is not directional and our layer
// splits `capclass` into an AB and a BA column, so the AB value decides and
// the count of links that disagree is reported. See S-05.
//
// **CUBE DELETES THE LINK AND WE CANNOT.** `Network.Create` takes a `Filter`
// and it looks like the obvious mapping, but building the bike network that
// way ORPHANS NODES: the external stations reach the network through ramps,
// which are exactly what the test excludes, so their centroids end up on no
// link at all. `Network.Skims` then refuses the whole run with "Some of the
// nodes were not found in the network. See Selection Set 'Nodes Not Found'"
// -- measured, first run, 2026-08-19 -- where Cube simply reports no path and
// writes a zero.
//
// So the exclusion is carried as a PROHIBITIVE IMPEDANCE instead: an excluded
// link keeps its place in the network and is given a generalized distance of
// 999999, which no path can afford. Every node stays present, every zone
// keeps its row, and a pair reachable only over an excluded link comes back
// above the zeroing threshold and is written as 0 -- which is Cube's own
// `NOACCESS=0`.
//
// That is the same substitution S-15 makes for the auto skims' class
// exclusions, for a different underlying reason, and the same 999999
// sentinel against a region whose longest real path is 163 miles.
//
// THE INTRAZONALS, AND THE FLOOR THAT S-14 SAID DID NOT EXIST
// ------------------------------------------------------------
// Cube fills each diagonal with `lowest(core, 1, 0.0005, 10000) * 0.5` -- the
// single lowest value in the row that is at least 0.0005 and at most 10000,
// halved. All four arguments map onto `Matrix.CalculateIntrazonals`:
// `Neighbors: 1`, `Factor: 0.5`, `MinimumValue`, `MaximumValue`.
//
// **S-14 recorded the floor as having no equivalent and registered a
// substitution on that basis. It was wrong**, and `Init Distance Skim` was
// corrected in the same commit as this file. Note also that the two floors in
// this one deck DIFFER by a factor of ten -- 0.005 in the distance skim,
// 0.0005 here -- and both are carried as coded.
//
// `NOACCESS=0` comes first: an unreachable pair is zeroed, and the zero then
// falls below the 0.0005 floor, so the intrazonal ignores it. That ordering
// is Cube's and it matters.
//
// THE OMX SEAM
// -------------
// DaySim's roster names SIX of the seven cores -- `BIKEDIST`, `dist01`
// through `dist04`, and `WALKDIST` -- and not `DISTANCE`, which Cube writes
// anyway. It reads `BIKEDIST` as both the bike distance and the bike time
// (at a factor of 6, ten miles an hour) and `WALKDIST` as both the walk
// distance and the walk time (at 20, three miles an hour). DaySim's three
// miles an hour is not the four miles an hour Cube's own transit access
// walks at; see I-09.
//
// The two hard requirements are S-18's: the rows must be the full ascending
// zone set, and the cores must be DOUBLE.
//
// ONE INERT MECHANISM
// --------------------
//   I-28  `comp tsva=100` writes a constant into every link of the bike link
//         table, which is carried into `bike07.net` and read by nothing --
//         not by the skim, not by any later block, not by DaySim.
//
// LEGACY CALLS IN THIS FILE
//   CreateDirectory   the only way to make a folder from GISDK
// ===========================================================================

Macro "BikeAndDailyVolume" (Args, Result)
    RunMacro("BK Daily Volume", Args)
    RunMacro("BK Bike Distance", Args)
    RunMacro("BK Build Network", Args)
    RunMacro("BK Skim", Args)
    RunMacro("BK Export OMX", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube steps 13 and 14's accumulation, in one pass.
//
// `dyv` is NON-DIRECTIONAL because Cube's `vt_1` is: it is the two-way total
// for the assignment, so both directions of a link share one daily volume and
// therefore one distance factor. The generalized distance that comes out of
// it is still directional, because the bike class and the coded distance are.
// ---------------------------------------------------------------------------
Macro "BK Daily Volume" (Args)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    lyr.DropFields({FieldNames: {"DAILYVOL"}, NotFoundError: false})
    lyr.AddFields({Fields: {
        {FieldName: "DAILYVOL", Type: "Real", Width: 14, Decimals: 2,
         Description: "Cube step 14's `dyv`: the daily TWO-WAY volume, summed " +
                      "over all nine periods and both directions. Zero on " +
                      "feedback iteration 1, because no assignment has run"}
    }})

    total = 0
    for per in Args.periods do
        total = total + nz(lyr.("AB_" + per + "_VOL")) +
                        nz(lyr.("BA_" + per + "_VOL"))
    end
    lyr.DAILYVOL = total

    n = lyr.GetRecordCount()
    v_max = lyr.Statistics({FieldName: "DAILYVOL", Method: "Max"})
    n_loaded = lyr.SelectByQuery({SetName: "loaded", Filter: "DAILYVOL > 0"})
    lyr.ChangeSet()
    lyr = null

    AppendToLogFile(0, "BikeAndDailyVolume: daily volume on " +
                    String(n_loaded) + " of " + String(n) + " links, highest " +
                    String(v_max) +
                    (if n_loaded = 0
                     then "   (iteration 1, no assignment yet -- every " +
                          "distance factor sits on its floor)"
                     else ""))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 14's route-choice arithmetic, per direction.
//
// TRANSCRIBED IN CUBE'S OWN ORDER, including the parts that look redundant.
// Each class sets its own accumulator to 0, computes the formula ONLY above
// 10,000 vehicles, clamps high, then clamps low -- and it is that last clamp
// that turns the untouched 0.0 on a quiet link into the class floor. Writing
// the intent instead of the statements loses that.
// ---------------------------------------------------------------------------
Macro "BK Bike Distance" (Args)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    drops = {"BIKEOK"}
    specs = {{FieldName: "BIKEOK", Type: "Integer",
              Description: "1 if the bike network may use this link. Cube " +
                           "step 14 DELETES capclass mod 10 in {1,6,8,9}; the " +
                           "same test as the transit walk links. S-05"}}
    for d in {"AB", "BA"} do
        for nm in {"BIKEDIST", "BIKEWLK", "DIST01", "DIST02", "DIST03",
                   "DIST04"} do
            drops = drops + {d + "_" + nm}
            specs = specs + {{FieldName: d + "_" + nm, Type: "Real",
                              Width: 12, Decimals: 6,
                              Description: "Cube step 14 " + Lower(nm) +
                                           ", " + d + " direction"}}
        end
    end
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: specs})

    // Prohibitive against a region whose longest real path is 163 miles, and
    // an order of magnitude above the threshold the skim zeroes at. S-15.
    prohibit = 999999

    v_dyv = nz(lyr.DAILYVOL)
    v_cca = nz(lyr.("AB CAPCLASS"))
    v_ccb = nz(lyr.("BA CAPCLASS"))

    n = lyr.GetRecordCount()

    // ---- the link exclusion ------------------------------------------------
    // Cube's test is on ONE capclass per record and ours is split in two.
    // Take the AB value where it is coded and fall back to BA, which resolves
    // every one-way link; report the links whose two directions disagree,
    // because a link-level filter cannot honour both. S-05.
    dim ok[n]
    n_ok = 0
    n_split = 0
    for i = 1 to n do
        cc = v_cca[i]
        if cc = 0 then cc = v_ccb[i]
        m10 = cc - 10 * r2i(Floor(cc / 10))
        keep = 1
        if m10 = 1 or m10 = 6 or m10 = 8 or m10 = 9 then keep = 0
        if v_cca[i] > 0 and v_ccb[i] > 0 and v_cca[i] <> v_ccb[i] then do
            b10 = v_ccb[i] - 10 * r2i(Floor(v_ccb[i] / 10))
            keepb = 1
            if b10 = 1 or b10 = 6 or b10 = 8 or b10 = 9 then keepb = 0
            if keepb <> keep then n_split = n_split + 1
        end
        ok[i] = keep
        n_ok = n_ok + keep
    end
    lyr.BIKEOK = a2v(ok)

    // ---- the generalized distance, per direction ---------------------------
    for d in {"AB", "BA"} do
        v_bike = nz(lyr.(d + " BIKE"))
        v_dist = nz(lyr.(d + "_DISTANCE"))

        dim fac[n], bd[n], wd[n], d1[n], d2[n], d3[n], d4[n]
        for i = 1 to n do
            b = r2i(v_bike[i])
            dyv = v_dyv[i]
            dv2 = dyv * dyv
            dist = v_dist[i]

            f = 1.0
            if b = 0 then f = RunMacro("BK Dist Factor", dyv, dv2,
                                       1.00, 1.0e-06, 1.00e-09, 2.50, 1.00)
            if b = 1 then f = 0.80
            if b = 2 then f = RunMacro("BK Dist Factor", dyv, dv2,
                                       0.90, 1.0e-06, 4.50e-10, 1.50, 0.90)
            if b = 3 then f = RunMacro("BK Dist Factor", dyv, dv2,
                                       1.00, 1.0e-06, 6.00e-10, 2.00, 1.00)
            if b = 8 then f = RunMacro("BK Dist Factor", dyv, dv2,
                                       1.10, 1.0e-06, 1.85e-09, 4.00, 1.10)
            if b = 9 then f = RunMacro("BK Dist Factor", dyv, dv2,
                                       1.00, 1.0e-06, 1.30e-09, 3.00, 1.00)
            fac[i] = f
            bd[i] = dist * f
            wd[i] = dist

            // The four exposure measures. A link can qualify for more than
            // one of them; the thresholds overlap on purpose.
            d1[i] = 0
            d2[i] = 0
            d3[i] = 0
            d4[i] = 0
            if b = 1 then d1[i] = dist
            if b = 2 and dyv <= 15000 then d2[i] = dist
            if (b = 0 and dyv > 15000) or (b = 2 and dyv > 20000) or
               (b = 3 and dyv > 15000) or (b >= 8 and dyv > 10000)
                then d3[i] = dist
            if (b = 0 and dyv > 25000) or (b = 2 and dyv > 40000) or
               (b = 3 and dyv > 30000) or (b >= 8 and dyv > 20000)
                then d4[i] = dist

            // Cube DELETES this link; we price it out of every path instead,
            // so the node it hangs off stays in the network. BOTH minimized
            // fields have to carry it -- the walk path runs over the same
            // network and would otherwise ride a freeway -- and the four
            // exposure measures go to zero, because a path that cannot use
            // the link cannot accumulate miles on it.
            if ok[i] = 0 then do
                bd[i] = prohibit
                wd[i] = prohibit
                d1[i] = 0
                d2[i] = 0
                d3[i] = 0
                d4[i] = 0
            end
        end

        lyr.(d + "_BIKEDIST") = a2v(bd)
        lyr.(d + "_BIKEWLK") = a2v(wd)
        lyr.(d + "_DIST01") = a2v(d1)
        lyr.(d + "_DIST02") = a2v(d2)
        lyr.(d + "_DIST03") = a2v(d3)
        lyr.(d + "_DIST04") = a2v(d4)
    end

    lyr = null

    AppendToLogFile(0, "BikeAndDailyVolume: bike network keeps " +
                    String(n_ok) + " of " + String(n) + " links" +
                    ", capclass direction-split " + String(n_split) +
                    "   (S-05)")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One bike class's distance factor. `base - lin*dyv + quad*dyv^2`, computed
// ONLY at or above 10,000 vehicles a day, then clamped high and clamped low.
//
// The low clamp is what gives a quiet link the floor: Cube starts the
// accumulator at 0.0 and the formula never runs, so the clamp lifts it. That
// is the whole reason this is written as a sequence rather than as a single
// expression.
// ---------------------------------------------------------------------------
Macro "BK Dist Factor" (dyv, dv2, base, lin, quad, ceiling, floor)
    f = 0.0
    if dyv >= 10000 then f = base - lin * dyv + quad * dv2
    if f > ceiling then f = ceiling
    if f < floor then f = floor
    Return(f)
endMacro


// ---------------------------------------------------------------------------
// Cube step 14b, the network rebuild -- and D-21, which lives entirely in the
// centroid designation.
//
// Cube writes the surviving links and nodes to `bike07l.dbf` / `bike07n.dbf`
// and builds `bike07.net` from them, which is its way of getting a network
// with links removed. `Network.Create`'s `Filter` does it in one step, so
// neither table exists here and neither is declared.
//
// **ONLY NODES 1-30 ARE DESIGNATED CENTROIDS, AND THAT IS NOT A MISTAKE.**
// Every other network in this model designates all 2,315, because a centroid
// is a node the path builder may not pass THROUGH and routing traffic through
// zones is close to a universal bug. Cube's `THRUNODE=31` says the opposite
// here: the default is `ZONES+1`, which bars every centroid, and 31 bars only
// the external stations. So the internal centroids become ordinary nodes and
// a bike path may cross a zone on its connectors. D-21 carries the evidence
// and the two readings of why the deck does it.
// ---------------------------------------------------------------------------
Macro "BK Build Network" (Args)
    if GetDirectoryInfo(Args.NetworkFolder, "All") = null
        then CreateDirectory(Args.NetworkFolder)
    if GetFileInfo(Args.BikeNet) <> null then DeleteFile(Args.BikeNet)

    o = CreateObject("Network.Create")
    o.LayerDB = Args.Links
    o.OutNetworkName = Args.BikeNet
    // NO `Filter`. Cube deletes the excluded links and we price them out
    // instead, because removing them orphans the external stations' centroids
    // and the skim then refuses to run at all. See the header, and S-15.
    o.TimeUnits = "Minutes"
    // NAMED `GenDist` AND NOT `BikeDist`, WHICH MATTERS. The minimized field
    // is written to the matrix under its own name, and the core then has to be
    // renamed to Cube's `BIKEDIST`. GISDK names are case-INSENSITIVE, so
    // renaming `BikeDist` to `BIKEDIST` collides with itself and the run dies
    // on "Duplicate name 'BIKEDIST' not allowed" -- measured, 2026-08-19. A
    // network attribute name that differs from Cube's core name by more than
    // its case removes the question.
    o.AddLinkField({Name: "GenDist", Field: {"AB_BIKEDIST", "BA_BIKEDIST"},
                    IsTimeField: false})
    // The plain distance the second PATHLOAD minimizes. It is NOT
    // `AB_DISTANCE`: it carries the same prohibitive value on an excluded
    // link, because the walk path runs over this same network and would
    // otherwise ride a freeway.
    o.AddLinkField({Name: "Walk", Field: {"AB_BIKEWLK", "BA_BIKEWLK"},
                    IsTimeField: false})
    // The real coded distance, traced along whichever path is chosen.
    o.AddLinkField({Name: "Dist", Field: {"AB_DISTANCE", "BA_DISTANCE"},
                    IsTimeField: false})
    for k = 1 to 4 do
        nm = "DIST0" + String(k)
        o.AddLinkField({Name: "D0" + String(k),
                        Field: {"AB_" + nm, "BA_" + nm}, IsTimeField: false})
    end
    ok = o.Run()
    if !ok then Throw("BK Build Network: the bike network build failed.")
    o = null

    if GetFileInfo(Args.BikeNet) = null
        then Throw("BK Build Network: no network written at " + Args.BikeNet)

    ns = CreateObject("Network.Settings")
    ns.LayerDB = Args.Links
    ns.LoadNetwork(Args.BikeNet)
    // D-21, and the reason it is expressed here rather than anywhere else.
    ns.CentroidFilter = "[Zone Centroid] = 'Y' and ID <= " +
                        String(Args.ExternalZoneMax)
    ok = ns.Run()
    if !ok then Throw("BK Build Network: the centroid designation failed.")
    ns = null

    sz = GetFileInfo(Args.BikeNet)
    AppendToLogFile(0, "BikeAndDailyVolume: bike network built, " +
                    String(sz[6]) + " bytes, centroids limited to zones 1-" +
                    String(Args.ExternalZoneMax) + " (D-21)")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 15: two PATHLOADs over one network, seven cores out.
//
// The first minimizes the generalized bike distance and PATHTRACES five
// quantities along that path. The second minimizes plain distance and reports
// only its own cost, which is `WALKDIST` -- a different path, which is why it
// cannot be a sixth trace on the first.
//
// The minimized field is written under its OWN name and every `AddSkimField`
// core carries a ` (Skim)` suffix, so the cores come back mixed and are
// renamed to Cube's names in one pass at the end.
// ---------------------------------------------------------------------------
Macro "BK Skim" (Args)
    if GetDirectoryInfo(Args.SkimFolder, "All") = null
        then CreateDirectory(Args.SkimFolder)
    for f in {Args.BikeSkim, Args.BikeSkimWalk} do
        if GetFileInfo(f) <> null then DeleteFile(f)
    end

    // ---- the bike path -----------------------------------------------------
    obj = CreateObject("Network.Skims")
    obj.Network = Args.BikeNet
    obj.LayerDB = Args.Links
    obj.Origins = "[Zone Centroid] = 'Y'"
    obj.Destinations = "[Zone Centroid] = 'Y'"
    obj.Minimize = "GenDist"
    obj.AddSkimField({"Dist", "All"})
    for k = 1 to 4 do
        obj.AddSkimField({"D0" + String(k), "All"})
    end
    obj.OutputMatrix({MatrixFile: Args.BikeSkim, Matrix: "BikeSkim"})
    ok = obj.Run()
    if !ok then Throw("BK Skim: the bike skim failed.")
    obj = null

    // ---- the walk path -----------------------------------------------------
    obj = CreateObject("Network.Skims")
    obj.Network = Args.BikeNet
    obj.LayerDB = Args.Links
    obj.Origins = "[Zone Centroid] = 'Y'"
    obj.Destinations = "[Zone Centroid] = 'Y'"
    obj.Minimize = "Walk"
    obj.OutputMatrix({MatrixFile: Args.BikeSkimWalk, Matrix: "WalkSkim"})
    ok = obj.Run()
    if !ok then Throw("BK Skim: the walk-distance skim failed.")
    obj = null

    m = CreateObject("Matrix", Args.BikeSkim)
    mw = CreateObject("Matrix", Args.BikeSkimWalk)

    // Copying a core between matrices RAISES rather than aligning by position
    // when the zone ids differ, which is the behaviour that makes this safe:
    // both skims came off the same network with the same origin and
    // destination filters, so a mismatch here would be a real fault and would
    // say so. S-18.
    m.AddCores({"WALKDIST"})
    m.("WALKDIST") := mw.("Walk")
    mw = null
    DeleteFile(Args.BikeSkimWalk)

    // ---- Cube's names ------------------------------------------------------
    m.RenameCores({CurrentNames: {"GenDist", "Dist (Skim)", "D01 (Skim)",
                                  "D02 (Skim)", "D03 (Skim)", "D04 (Skim)"},
                   NewNames: {"BIKEDIST", "DISTANCE", "dist01", "dist02",
                              "dist03", "dist04"}})

    // ---- Cube's `NOACCESS=0` ----------------------------------------------
    // An unreachable pair is zeroed, and it is zeroed BEFORE the intrazonal
    // fill so the zero falls below that fill's own 0.0005 floor and is
    // ignored. The threshold is far above any real path in the region and far
    // below one unreachable pair.
    cores = {"BIKEDIST", "DISTANCE", "dist01", "dist02", "dist03", "dist04",
             "WALKDIST"}

    // NOACCESS IS PER PAIR, NOT PER CORE. Cube writes `NOACCESS=0` on every
    // MW of the PATHLOAD, so an unreachable pair zeroes its WHOLE vector --
    // including the traced real distance, which would otherwise come back as
    // a perfectly plausible number on a pair that has no path. The test is
    // therefore on the MINIMIZED core and the result is applied to all six.
    //
    // THE MASK GOES IN A SCRATCH CORE, AND THAT IS THE WHOLE POINT. This loop
    // used to test `m.("BIKEDIST") >= 100000` directly with `"BIKEDIST"` FIRST
    // in the list, so its own first pass zeroed the core the other five passes
    // tested against. The condition was then false everywhere and `DISTANCE`,
    // `dist01`, `dist02`, `dist03` and `dist04` copied onto themselves
    // unchanged. Measured on the delivered `skim.bike.omx` before the fix:
    // 59,976 unreachable interzonal pairs, 1.120 per cent, and `DISTANCE`
    // carried exactly ZERO off-diagonal zeros against `WALKDIST`'s 59,976 --
    // `WALKDIST` being the one core that tests itself in its own statement
    // below and was therefore correct. Four of the five wrong cores are named
    // in DaySim's roster. D-31.
    //
    // Moving `"BIKEDIST"` to the end of the list would also work and is a
    // one-line change. It is NOT what is done here, because it leaves the
    // result depending on list order for a reason nothing in the list says,
    // which is exactly how the defect survived review the first time.
    m.AddCores({"_bk_noaccess"})
    m.("_bk_noaccess") := if m.("BIKEDIST") >= 100000 then 1 else 0
    for c in {"BIKEDIST", "DISTANCE", "dist01", "dist02", "dist03",
              "dist04"} do
        m.(c) := if m.("_bk_noaccess") = 1 then 0 else m.(c)
    end
    m.DropCores({"_bk_noaccess"})
    // The walk path is its own PATHLOAD with its own noaccess, so it tests
    // itself.
    m.("WALKDIST") := if m.("WALKDIST") >= 100000 then 0 else m.("WALKDIST")

    // ---- the intrazonals ---------------------------------------------------
    // Cube: iz_n = lowest(n, 1, 0.0005, 10000) * 0.5. All four arguments have
    // an option here; see the header on S-14, which said otherwise.
    m.CalculateIntrazonals({Core: {"BIKEDIST", "DISTANCE", "dist01", "dist02",
                                   "dist03", "dist04"},
                            OperationType: "Replace",
                            TreatMissingAsZero: false,
                            Neighbors: 1,
                            Factor: 0.5,
                            MinimumValue: Args.BikeIntrazonalFloor,
                            MaximumValue: Args.IntrazonalCeiling})

    // D-20, REPRODUCED DELIBERATELY. Cube's `iz7 = lowest(6,...)` reads core
    // SIX where every sibling reads its own, so the walk intrazonal is half
    // the smallest non-zero distance-on-very-high-volume-roads in the row.
    // The one-line correction is to run WALKDIST through the call above with
    // the others; do not, without the decision recorded.
    v = m.GetVector({Core: "dist04", Diagonal: true})
    m.SetVector({Core: "WALKDIST", Vector: v, Diagonal: true})

    // ---- NULLS BECOME ZEROS ---------------------------------------------
    // Moved to `Model Zero Nulls` in Utilities.rsc when the auto and transit
    // exports turned out to carry the same fault. The block below is kept as
    // the place it was found; the reasoning lives with the macro now.
    // ---- (was) NULLS BECOME ZEROS, AND THIS IS NOT TIDYING --------------
    // `CalculateIntrazonals` leaves a diagonal cell NULL when no neighbour
    // qualified, which happens on every zone of a core that is entirely zero
    // -- `dist03` and `dist04` on any pass with no assignment behind it -- and
    // on any zone the bike network cannot reach.
    //
    // A null does not survive the OMX export as a null. TransCAD writes it as
    // the raw double -1.7976931348623157e+308, and DaySim reads each dataset
    // into a `double[,]` with no missing-value handling, so it would take that
    // as a distance. Measured on the first successful run: every one of the
    // 2,315 diagonal cells of `dist03`, `dist04` and `WALKDIST` came out at
    // -DBL_MAX.
    //
    // Cube has no such value. Its matrices are zero-initialised, `lowest()`
    // finds nothing and returns nothing, and `NOACCESS=0` makes zero the
    // model's own no-value throughout. So zero is the faithful answer as well
    // as the safe one.
    //
    // The test is `>= 0` rather than a null test on purpose: a null fails
    // every comparison, so it falls to the else branch, and so does -DBL_MAX.
    // One expression covers both without ever comparing a matrix currency to
    // null.
    n_cores = RunMacro("Model Zero Nulls", m)

    n_zero = RunMacro("BK Count Diagonal", m, "WALKDIST", 0)
    m = null

    AppendToLogFile(0, "BikeAndDailyVolume: skim written, seven cores. " +
                    "WALKDIST intrazonal taken from dist04 (D-20); " +
                    String(n_zero) + " zones get zero from it")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// How many diagonal cells of a core equal a value. D-20's cost is exactly
// this count: a zone whose row carries no `dist04` at all gets an intrazonal
// walk distance of zero.
// ---------------------------------------------------------------------------
Macro "BK Count Diagonal" (m, core, value)
    a = v2a(m.GetVector({Core: core, Diagonal: true}))
    n = 0
    for x in a do
        if x = null or x = value then n = n + 1
    end
    Return(n)
endMacro


// ---------------------------------------------------------------------------
// Cube's one `CONVERTMAT`, deck line 1456.
//
// All seven cores are exported because Cube exports all seven; DaySim's
// roster names six of them. The core names are already Cube's, so the
// roster's addresses -- `skim.bike.omx/data/BIKEDIST` and its siblings --
// reproduce exactly and the roster needs no edit.
//
// `Type` is DOUBLE because DaySim reads each dataset into a `double[,]`
// buffer while passing the file's own datatype as the memory type. S-18.
// ---------------------------------------------------------------------------
Macro "BK Export OMX" (Args)
    if GetFileInfo(Args.BikeSkim) = null
        then Throw("BK Export OMX: " + Args.BikeSkim + " was not written.")
    if GetFileInfo(Args.BikeSkimOMX) <> null then DeleteFile(Args.BikeSkimOMX)

    m = CreateObject("Matrix", Args.BikeSkim)
    names = m.GetCoreNames()
    mc = m.(names[1])
    newm = CopyMatrix(mc, {{"File Name", Args.BikeSkimOMX},
                           {"Label", "bike and walk distance skim"},
                           {"OMX", "True"},
                           {"Type", "Double"}})
    newm = null
    mc = null
    m = null

    if GetFileInfo(Args.BikeSkimOMX) = null
        then Throw("BK Export OMX: the bike OMX was not written.")
    Return(1)
endMacro
