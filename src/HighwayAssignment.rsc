// ===========================================================================
// HighwayAssignment.rsc -- SACSIM23, Cube steps 47 through 50 plus the toll
// optimization loop
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 3470-4216.
// Block map: converted_model\analysis\BLOCK_MAP.md, "HighwayAssignment.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "HighwayAssignment.rsc".
//
// THE SIX BLOCKS
// ---------------
//   step 47  successive-average vehicle trip matrices    "HA Vehicle Trips"
//   step 48  set prevvol and prevtime                    "HA Prepare Network"
//   step 49  the multiclass equilibrium assignment       "HA Run Assignment"
//   step xx  optimize tolls                              "HA Optimize Tolls"
//   step xx  apportion new tolls to the links            "HA Apportion Tolls"
//   step 50  summary convergence monitoring              "HA Convergence Stats"
//
// Three loops are nested in the source and all three are reproduced: the
// feedback iteration (outside this file, driven by the flowchart), the nine
// periods, and a toll optimization loop of up to five passes per period.
//
// ===========================================================================
// THE DELAY FUNCTION IS A PLUGIN WE BUILT. S-23, RETIRED.
// ===========================================================================
// SACSIM's volume-delay function has no TransCAD equivalent, so it is
// reproduced as a compiled `.vdf` plugin: `converted_model\vdf\sacsim.c`,
// built against the SDK TransCAD ships at `<install>\GISDK\VDF\`.
//
// It is verified in two layers, and `vdf\README.md` carries both. Layer 1
// evaluates the plugin as a plain DLL against the deck's OWN `TC[n]=`
// expressions, parsed out of the master script rather than retyped: 832 grid
// rows, and `VDFValue` matches to 0.0e+00 -- exactly, not approximately.
// Layer 2 loads it in a live TransCAD alongside two shipped plugins as
// controls and confirms the slot order TransCAD reads is the one
// `Args.HwyVDFFields` is written against.
//
// Cube lines 3805-3812 define three curves selected by `LINKCLASS = li.spdcurv`,
// each a conical function with a per-curve v/c multiplier and a CEILING, plus
// an additive ramp-metering delay with its own conical form and its own
// ceiling:
//
//     TC[1] = T0 * min( 9/10 - 6.0*(1-0.88*(V/C))
//                       + sqrt(36.0*(1-0.88*(V/C))^2 + 121/100),
//                       9.1 + 0.5*(V/C) )
//             + lw.ramp * min( -0.029 + sqrt(324.0*(1-1.8*(v/c))^2 + 1.06)
//                              - 18.0*(1-1.8*(v/c)),
//                              12 + (v/c) )
//     TC[2] = ... alpha 5.0, factor 0.86, ceiling 7.2 ...
//     TC[3] = ... alpha 4.0, factor 0.83, ceiling 5.3 ...
//
// TransCAD 10 ships `bpr.vdf`, `bpr2.vdf`, `emme2.vdf`, `bpremme2.vdf`,
// `akcelik.vdf`, `gc_vdf.vdf`, `IITPR.vdf` and `Sig_VDF.vdf`. Their parameter
// slots were read straight out of the compiled binaries, so this is checked
// rather than assumed: `emme2.vdf` is the "Conical Congestion Function" and
// takes {Time, Capacity, Alpha, Preload} -- ONE alpha and nothing else. It
// carries no per-curve v/c multiplier, no ceiling, and no additive term. No
// shipped function fits.
//
// Refitting to BPR is the wrong trade in a conversion whose whole purpose is
// matching the source: it would change every congested time on every link, and
// a validation difference could no longer be attributed. TransCAD ships the C
// SDK for authoring a `.vdf` plugin (`<install>\GISDK\VDF\`), which is the
// correct answer and is what S-23 asks for.
//
// THE SLOT CONTRACT this file is written against, so the plugin and the
// `Fields` list cannot drift apart:
//
//     1  Time       free-flow time, minutes            AB_T0 / BA_T0
//     2  Capacity   period capacity, vehicles          AB_<per>_ASGNCAP
//     3  CurveID    1, 2 or 3, from SPDCURV            AB_SPDCURV
//     4  RampMeter  1 if the link is metered, else 0   AB_<per>_RAMPMTR
//     5  Preload    unused here, always 0              "None"
//
// Slot 1 is `AB_T0`, NOT `AB_FFTIME`, and the difference is D-37. Cube step 49
// recomputes the free-flow time on every link and never sentinels it, while
// step 1's `time_1` -- which `_FFTIME` carries -- is 9999 on a dead link. Both
// exist in Cube at once. Binding `_FFTIME` here removed 6,480 link-directions
// from the network, 3,837 of them capacity class 7, which is in no Cube
// exclusion group and open to all fifteen classes.
//
// Slots 1 and 2 must be free-flow time and capacity in that order: the SDK's
// `VDF_GetFunctionBounds` force-sets both as required, and the ordering is not
// rearrangeable. `Fields` is POSITIONAL against the plugin's own parameter
// order, so whoever builds the plugin must order `fieldname[]` exactly as
// above, and `Args.HwyVDFFields` here is what has to match it.
//
// ===========================================================================
//
// THE ASSIGNMENT ITSELF: 15 DEMAND STREAMS, 12 PATHS, 15 CLASSES
// ---------------------------------------------------------------
// Cube loads 15 volume streams over 12 distinct paths, because two streams
// share a path wherever they share an impedance:
//
//     PATHLOAD PATH=lw.imped1_da EXCLUDEGRP=2,3  VOL[01]=mi.1.da1, VOL[02]=mi.1.c21
//
// Drive-alone and the two-axle commercial vehicle both pay `tollda` at the
// same value of time, so Cube builds one tree and loads two matrices down it.
// The conversion writes FIFTEEN `AddClass` calls, not twelve: two classes that
// agree on `VOI`, `LinkTollField` and `ExclusionFilter` build the same tree, so
// the result is identical and the PCE stays where it belongs (1.0 for the
// drive-alone stream, 1.5 for the commercial one) instead of being folded into
// a shared volume.
//
// COST IS CARRIED AS DOLLARS AND CONVERTED BY `VOI`, NOT PRECOMPUTED
// -------------------------------------------------------------------
// Cube's impedance is
//
//     time + (toll + AOcost) * ivot          ivot = 60 / VOT($/hr)
//
// and TransCAD's is `time + cost / VOI` with `VOI` in dollars per MINUTE. Since
// `VOI = VOT($/hr) / 60 = 1 / ivot`, the two are the same expression. The class
// therefore passes `VOI = Args.VOTBreak<n> / 60` and points `LinkTollField` at
// a field already carrying `AOCost + toll`, which `HighwaySkimming.rsc` builds
// per period (`AB_COSTDA` and friends). This file adds only `COSTCV`, which the
// skim has no use for.
//
// `Network.Settings.LinkTollFilter` is what makes `LinkTollField` bind at all
// -- without it the engine ignores every toll field silently. It is set here
// rather than in `Initialization.rsc`, which says so at its network build, and
// it selects EVERY link: the operating-cost half of the field applies
// everywhere, not only on priced facilities.
//
// THE ONE LEGACY CALL, AND WHY IT IS HERE
// ----------------------------------------
// `tier_check.py` reports `contains_legacy` on this file, deliberately, and on
// `OpenFile` only, at one site: `HA Convergence Stats` appends a line per
// period per feedback iteration to `convergencestats.txt`, and `OpenFile` is
// the only way to write delimited text. It stays a text file rather than
// becoming a table because it ACCUMULATES across iterations and scenarios and
// is read end to end by a modeller, not programmatically by anything.
//
// A NEW legacy call that is not that one is a defect.
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-19  Zero-speed and capclass-99 links are excluded from every class
//         EXCEPT the shared-ride-3 ones, which is not what the guard intends.
//   S-23  RETIRED. The volume-delay function is a plugin we built and
//         verified; see the block above and vdf\README.md.
//   S-25  A link whose capacity computes to zero is floored to 1, because the
//         plugin declares a capacity lower bound and preprocessing enforces it.
//   S-24  Cube's `ROWFIX` bucket rounding preserves row totals; the conversion
//         rounds each cell independently.
//   I-27  `HOV2Divisor` and `HOV3Divisor` are 1.00 and the deck says why.
//   U-12  Step 48 rebuilds a network by dropping 110 loaded-volume fields.
//         One layer with per-period fields has nothing to drop.
// ===========================================================================

Macro "HighwayAssignment" (Args, Result)
    RunMacro("HA Check Inputs", Args)

    // Cube runs all nine step 47 blocks, then all nine assignments, then all
    // nine convergence reports. Each block only touches its own period, so the
    // separation does not change a number -- it is kept because the middle
    // loop is the one Cube distributes across cluster nodes, and a reader
    // comparing the two should find the same three passes.
    for per in Args.periods do
        RunMacro("HA Vehicle Trips", Args, per)
    end
    for per in Args.periods do
        RunMacro("HA Assign Period", Args, per)
    end
    for per in Args.periods do
        RunMacro("HA Convergence Stats", Args, per)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// S-23 is checked FIRST and by itself, because it is the one input whose
// absence is a conversion gap rather than a data gap, and because a run that
// silently fell back to BPR would produce a complete, plausible, wrong answer.
// ---------------------------------------------------------------------------
Macro "HA Check Inputs" (Args)
    if Args.HwyVDF = null or GetFileInfo(Args.HwyVDF) = null
        then Throw("HighwayAssignment: the SACSIM volume-delay function is " +
                   "not present at " + Args.HwyVDF + ". Build it " +
                   "from converted_model\\vdf\\sacsim.c -- see S-23 and " +
                   "vdf\\README.md. Do NOT substitute bpr.vdf: no shipped " +
                   "curve reproduces this one, and swapping it would change " +
                   "every congested time on every link and make a validation " +
                   "difference unattributable.")

    for f in {Args.Links, Args.TollTable, Args.TollSegLength} do
        if GetFileInfo(f) = null
            then Throw("HighwayAssignment: required input not found: " +
                       f)
    end

    for per in Args.periods do
        sfx = RunMacro("Model Period Suffix", per)
        for f in {Args.("HwyNet" + sfx), Args.("AutoTrips" + sfx),
                  Args.("VehAux" + sfx)} do
            if GetFileInfo(f) = null
                then Throw("HighwayAssignment: period " + per +
                           " is missing an input: " + f)
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 47, lines 3470-3574. The demand actually assigned is a running
// average of this iteration's demand and the last one's.
//
//     nfac = 1/@iter.ssi@       ofac = 1 - nfac
//     mw[41] = (mi.3.01*ofac + mw[01]*nfac)*10000
//     m41 = rowfix(41)
//     m41 = rowfac(41,0.0001)
//
// `iter.ssi` is 1 on the first feedback iteration and 2 thereafter, so the
// weight on new demand is 1, then a FIXED half. That is not the 1/n successive
// average the name suggests; see "Feedback Iteration Params" in Utilities.rsc.
//
// THE FIFTEEN STREAMS
// --------------------
// `autotrips.<per>.mat` carries nine cores, DA/S2/S3 by three VOT bands, from
// DaySim. `veh.aux.<per>.mat` carries five, DA/S2/S3/C2/C3, from the external,
// airport and commercial vehicle models. The auxiliary demand has no value of
// time of its own, so the block SPLITS it across the bands with fixed shares:
//
//     DA, S2, S3   0.1 / 0.3 / 0.6      (Cube lines 3495-3505)
//     C2           0.08 / 0.31 / 0.61   (lines 3510-3512)
//     C3           0.07 / 0.29 / 0.64   (lines 3513-3515)
//
// The commercial split is gated on `if (@tolls.ntc@ = 3)` with the comment
// "the other segmentations do not work", and the deck sets `tolls.ntc = 3`, so
// it fires. With any other class count the two commercial streams would be
// left at zero and the model would silently lose every truck.
//
// S-24. `rowfix` is Cube's BUCKET rounding: it integerizes a row while
// preserving the row total, and it starts one column PAST the intrazonal, so
// the diagonal is left alone. Scaled by 10,000 either side, the net effect is
// a 4-decimal quantization that conserves each row's sum. `Matrix` has no
// bucket-rounding method, so each cell is rounded independently instead. The
// per-cell error is at most 5e-5 and the per-row error at most about 0.06
// trips on a 2,315-cell row, against rows carrying thousands.
// ---------------------------------------------------------------------------
Macro "HA Vehicle Trips" (Args, per)
    sfx = RunMacro("Model Period Suffix", per)
    fb = RunMacro("Feedback Iteration Params", Args)
    zone_ids = RunMacro("Model Zone IDs", Args)

    nfac = 1.0 / fb.StepDenominator
    ofac = 1 - nfac

    // The fifteen cores, in Cube's own `mato` order: five per VOT band.
    cores = {"da1", "s21", "s31", "c21", "c31",
             "da2", "s22", "s32", "c22", "c32",
             "da3", "s23", "s33", "c23", "c33"}

    // `autotrips` core order is fixed by DaySimOutputs and read positionally
    // by the source: DA_VOT1 S2_VOT1 S3_VOT1 DA_VOT2 ... DA_VOT3 S2_VOT3 S3_VOT3.
    auto_cores = {"DA_VOT1", "S2_VOT1", "S3_VOT1",
                  "DA_VOT2", "S2_VOT2", "S3_VOT2",
                  "DA_VOT3", "S2_VOT3", "S3_VOT3"}
    // `veh.aux` core order: DA S2 S3 C2 C3.
    aux_cores = {"DA", "S2", "S3", "C2", "C3"}

    shares = RunMacro("HA Auxiliary Shares", Args)

    veh_file = Args.("Veh" + sfx)
    if GetFileInfo(veh_file) <> null then DeleteFile(veh_file)
    veh = RunMacro("Model New Matrix", veh_file, zone_ids, cores,
                   "Vehicle trips " + per)

    auto = CreateObject("Matrix", Args.("AutoTrips" + sfx))
    aux = CreateObject("Matrix", Args.("VehAux" + sfx))
    RunMacro("HA Require Cores", auto, auto_cores,
             "the DaySim auto trip matrix for " + per)
    RunMacro("HA Require Cores", aux, aux_cores,
             "the auxiliary vehicle matrix for " + per)

    // Person-car streams: the band's own DaySim demand plus the band's share
    // of the auxiliary demand.
    for v = 1 to 3 do
        for k = 1 to 3 do
            veh.(cores[(v - 1) * 5 + k]) :=
                auto.(auto_cores[(v - 1) * 3 + k]) +
                aux.(aux_cores[k]) * shares.Auto[v]
        end
        // Commercial streams: auxiliary demand only, split on its own shares.
        veh.(cores[(v - 1) * 5 + 4]) := aux.C2 * shares.CV2[v]
        veh.(cores[(v - 1) * 5 + 5]) := aux.C3 * shares.CV3[v]
    end
    auto = null
    aux = null

    // The successive average against the previous iteration's own output.
    avg_file = Args.("VehAvg" + sfx)
    prev_file = Args.("VehAvg" + sfx + "Previous")
    // Cube's `*copy veh.avg.@per@.mat veh.avg.@per@.previous.mat`, run before
    // the block. Doing it here keeps the copy beside the only thing that reads
    // it, and the first iteration has a zero-seeded file from Initialization.
    if GetFileInfo(avg_file) = null
        then Throw("HA Vehicle Trips: " + String(avg_file) + " does not " +
                   "exist. Initialization step 2 seeds the nine MSA matrices " +
                   "with fifteen zero cores; run it first.")
    if GetFileInfo(prev_file) <> null then DeleteFile(prev_file)
    CopyFile(avg_file, prev_file)

    prev = CreateObject("Matrix", prev_file)
    RunMacro("HA Require Cores", prev, cores,
             "the previous-iteration MSA matrix for " + per)
    avg = CreateObject("Matrix", avg_file)

    for c in cores do
        // Cube's scale / integerize / rescale, with per-cell rounding standing
        // in for the row-conserving bucket round. S-24.
        avg.(c) := Round(prev.(c) * ofac + veh.(c) * nfac, 4)
    end

    total = avg.GetVector({Core: cores[1], Marginal: "Row Sum"}).Sum()
    prev = null
    avg = null
    veh = null

    AppendToLogFile(0, "HA Vehicle Trips " + per + ": new-demand weight " +
                       String(nfac) + ", drive-alone VOT1 total " +
                       String(total))
    Return(1)
endMacro


// The auxiliary demand's split across the three value-of-time bands, Cube
// lines 3495-3515. Person cars and the two commercial streams split
// differently, and the commercial split is gated on there being exactly three
// bands.
Macro "HA Auxiliary Shares" (Args)
    s = null
    s.Auto = {0.1, 0.3, 0.6}
    if Args.TollClasses <> 3
        then Throw("HA Auxiliary Shares: the commercial-vehicle split is " +
                   "coded for THREE value-of-time classes and this model " +
                   "declares " + String(Args.TollClasses) + ". Cube gates the " +
                   "same split on `if (tolls.ntc = 3)` with the comment 'the " +
                   "other segmentations do not work', and silently leaves " +
                   "both commercial streams at zero otherwise. Failing here " +
                   "rather than losing every truck.")
    s.CV2 = {0.08, 0.31, 0.61}
    s.CV3 = {0.07, 0.29, 0.64}
    Return(s)
endMacro


// ---------------------------------------------------------------------------
// The per-period toll optimization loop, Cube lines 3651-4157.
//
//     loop toop = 1,5
//         step 48   build the assignment input network
//         step 49   assign
//         optimize  compute the next toll per segment, report the max change
//         if (_maxTollChange < change_thresh) break
//         apportion spread the new segment tolls back onto the links
//     endloop
//
// Note where the break sits: AFTER the optimization and BEFORE the
// apportionment. So the pass that converges computes a new toll and does not
// apply it, and the assignment that stands is the one made with the previous
// tolls. Reproduced exactly, including that.
//
// `change_thresh` is 0.05 dollars, and the deck records that it was tightened
// from 0.50: "KS adjusted from 0.50 to 0.05".
// ---------------------------------------------------------------------------
Macro "HA Assign Period" (Args, per)
    max_loops = Args.TollLoops
    thresh = Args.TollChangeThreshold

    for loop_n = 1 to max_loops do
        RunMacro("HA Prepare Network", Args, per)
        RunMacro("HA Run Assignment", Args, per)

        change = RunMacro("HA Optimize Tolls", Args, per, loop_n)
        AppendToLogFile(0, "HA Assign Period " + per + " toll loop " +
                           String(loop_n) + ": max toll change " +
                           String(change))
        if change < thresh then do
            AppendToLogFile(0, "HA Assign Period " + per +
                               ": toll loop converged at pass " +
                               String(loop_n))
            break
        end

        RunMacro("HA Apportion Tolls", Args, per, loop_n)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 48, lines 3659-3680, plus the link fields the assignment needs.
//
//     prevvol  = v_1
//     prevtime = time_1
//     neto=vi.@per@.net, exclude=v_1,time_1,vc_1,cspd_1,...,v50t_1
//
// U-12. Cube writes a SECOND network file whose only difference is that 110
// loaded-volume columns have been dropped off it. That is file hygiene on a
// format where every assignment appends its own volume columns; the converted
// model keeps ONE geographic database with per-period fields (U-01) and has
// nothing to drop. What survives is the part that changes a number: this
// period's loaded volume and congested time are copied into `prevvol` and
// `prevtime` before the next assignment overwrites them, and step 50 reads
// both pairs.
//
// The three field families built here are assignment-only, which is why they
// are not in `Initialization.rsc`:
//
//   ASGNCAP   the period capacity: per-lane capacity from the SPDCAP table,
//             keyed on CAPCLASS, times lanes, times the period's CAPFAC.
//   RAMPMTR   1 where the link's DELCURV is in the period's metered list.
//   COSTCV    the commercial-vehicle cost, `AB_<per>_AOCOST + TOLLCV`. The
//             skim builds the other three (`COSTDA`, `COSTS2`, `COSTS3`) and
//             has no use for this one. The operating cost itself is READ, not
//             rebuilt, and it is period-suffixed because Cube recomputes
//             `lw.AOCost` inside every period's own run (D-38).
// ---------------------------------------------------------------------------
Macro "HA Prepare Network" (Args, per)
    sfx = RunMacro("Model Period Suffix", per)
    pp = RunMacro("HA Period Params", Args, per)

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // Carry this period's loaded state forward before anything overwrites it.
    // On the first pass of the first feedback iteration the loaded fields are
    // still at their free-flow seed, which is what Cube's own first pass sees.
    for d in {"AB", "BA"} do
        lyr.(d + "_" + per + "_PREVVOL") = nz(lyr.(d + "_" + per + "_VOL"))
        lyr.(d + "_" + per + "_PREVTIME") = nz(lyr.(d + "_" + per + "_TIME"))
    end

    // The SPDCAP table, capclass -> capacity per lane per hour.
    cap = RunMacro("HA Capacity Per Lane", Args)
    per_lane = cap.PerLane
    max_key = cap.MaxClass

    for d in {"AB", "BA"} do
        v_class = nz(lyr.(d + "_CAPCLASS"))
        v_lanes = nz(lyr.(d + "_" + per + "_LANES"))
        v_curv = nz(lyr.(d + "_SPDCURV"))
        v_delc = nz(lyr.(d + "_DELCURV"))

        n = v_class.length
        v_cap_lane = Vector(n, "Double", {{"Constant", 0}})
        v_ramp = Vector(n, "Double", {{"Constant", 0}})
        for i = 1 to n do
            k = r2i(v_class[i])
            if k >= 1 and k <= max_key then v_cap_lane[i] = nz(per_lane[k])
            // Cube's `IF (li.DELCURV=@rampmeter@)` is a LIST membership test,
            // not a range. `INCLUSIVE_RANGES.md` has the full inventory.
            if ArrayPosition(pp.RampCurves, {r2i(v_delc[i])}, ) > 0
                then v_ramp[i] = 1
        end

        // ZERO CAPACITY MEANS INFINITE CAPACITY. Bentley, HIGHWAY program,
        // phases: "Note: The program treats a link capacity of 0 (zero) as
        // infinite capacity." So a Cube link with `SPDCAP CAPACITY=0` never
        // congests -- v/c is 0 at every volume and the curve returns exactly
        // its free-flow time.
        //
        // The delay function declares a capacity LOWER BOUND of 1 and network
        // preprocessing enforces it, so a zero cannot be passed through. It is
        // replaced with a capacity so large that v/c is negligible, which is
        // the same thing arithmetically. Measured on curve 3, the steepest at
        // low v/c: at 1e9 a link carrying 50,000 vehicles comes out 1.0000066
        // times its free-flow time, so the substitution is bounded at seven
        // parts per million on a volume no connector approaches.
        //
        // FLOORING TO 1 INSTEAD IS THE OPPOSITE EXTREME AND IT IS RUINOUS.
        // This is what the code did until 2026-08-21 and what S-25 recorded as
        // harmless, on the reasoning that a zero-capacity link carries a
        // free-flow time of 9999 and no path uses it. That reasoning is wrong
        // and the network says so: Cube step 1 stamps 9999 on capacity classes
        // 0, 7, 61 and 99 ONLY, while `SPDCAP CAPACITY=0` also covers classes
        // 62 and 63 -- the park-and-ride dummy and THE CENTROID CONNECTOR --
        // which fall through step 1's `else` to `spdcurv=3` with a real
        // free-flow time. Measured on `mtp_2035` h07: of 9,471 AB and 13,148
        // BA links reaching this guard, 5,870 and 5,857 are live, and 5,744
        // and 5,736 of those are centroid connectors. Every trip in the model
        // uses two. At a capacity of 1 a connector carrying 1,000 vehicles
        // returns 505 times its free-flow time and one carrying 50,000
        // returns 25,005 times, because curve 3's ceiling is `5.3 + 0.5*(v/c)`
        // and grows without bound. See S-25, rewritten.
        v_asgncap = v_cap_lane * v_lanes * pp.CapFactor
        n_infinite = 0
        n_floored = 0
        for i = 1 to v_asgncap.length do
            c = nz(v_asgncap[i])
            if c <= 0 then do
                v_asgncap[i] = Args.HwyInfiniteCapacity
                n_infinite = n_infinite + 1
            end
            else if c < 1 then do
                // Cannot arise on this data -- every per-lane capacity is a
                // whole number of at least 500 and every factor is at least 1
                // -- but the plugin's lower bound is 1 and a fractional
                // capacity would be rejected by preprocessing rather than
                // rounded.
                v_asgncap[i] = 1
                n_floored = n_floored + 1
            end
        end
        AppendToLogFile(0, "HA Prepare Network " + per + " " + d + ": " +
                           String(n_infinite) + " links at zero capacity " +
                           "carried as INFINITE (S-25), " + String(n_floored) +
                           " fractional capacities floored to 1")
        lyr.(d + "_" + per + "_ASGNCAP") = v_asgncap
        lyr.(d + "_" + per + "_RAMPMTR") = v_ramp
        lyr.(d + "_COSTCV") = nz(lyr.(d + "_" + per + "_AOCOST")) +
                              nz(lyr.(d + "_" + per + "_TOLLCV"))
    end
    lyr = null

    // Refresh the compiled network from the fields just written. `Time` is the
    // period's own congested time, which the previous pass left there.
    net_file = Args.("HwyNet" + sfx)
    upd = CreateObject("Network.Update")
    upd.LayerDB = Args.Links
    upd.Network = net_file
    for nm in {"ASGNCAP", "RAMPMTR"} do
        upd.UpdateLinkField({Name: nm,
                             Field: {"AB_" + per + "_" + nm,
                                     "BA_" + per + "_" + nm}})
    end
    upd.UpdateLinkField({Name: "COSTCV", Field: {"AB_COSTCV", "BA_COSTCV"}})
    upd.UpdateLinkField({Name: "Time",
                         Field: {"AB_" + per + "_TIME", "BA_" + per + "_TIME"}})
    upd.Run()

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 49, lines 3684-3873. The multiclass equilibrium assignment.
//
//     COMBINE=EQUI, MAXITERS=300, RELATIVEGAP=@iter.relgap@
//
// `COMBINE=EQUI` is Frank-Wolfe user equilibrium. `Method = "CUE"` is
// TransCAD's conjugate variant of the same equilibrium: it solves the SAME
// problem and converges faster, and at the gaps this model targets
// (0.0006 down to 0.0002) both land on the same equilibrium to well inside
// the tolerance. Link flows are NOT unique at UE where equal-cost parallel
// paths exist, so a link-for-link comparison against a Cube run will show a
// small residual by construction; the conserved quantities (VMT, VHT, total
// flow) are what to compare.
//
// `RELATIVEGAP` maps directly onto `o.Convergence`, and it TIGHTENS across
// feedback iterations: 0.0006, 0.0003, 0.0002.
// ---------------------------------------------------------------------------
Macro "HA Run Assignment" (Args, per)
    sfx = RunMacro("Model Period Suffix", per)
    fb = RunMacro("Feedback Iteration Params", Args)

    net_file = Args.("HwyNet" + sfx)
    flow_file = Args.("HwyFlow" + sfx)
    log_file = Args.("HwyIterLog" + sfx)

    // `LinkTollField` is ignored outright unless the network designates which
    // links may be tolled. The cost fields carry an operating cost on every
    // link, not only on priced ones, so every link qualifies.
    //
    // The centroid filter is re-stated here even though `Initialization.rsc`
    // already set it. `Network.Settings` configures the whole settings block,
    // and a pass that names only the toll filter risks clearing the centroid
    // designation that the path builder needs. Losing it does not error: the
    // assignment converges, the gap looks healthy, and paths route THROUGH
    // zones using connectors as shortcuts. Both filters, one pass.
    ns = CreateObject("Network.Settings")
    ns.LayerDB = Args.Links
    ns.LoadNetwork(net_file)
    ns.CentroidFilter = "[Zone Centroid] = 'Y'"
    ns.LinkTollFilter = "ID > 0"
    ns.Run()
    ns = null

    SetDefaultOutputPath(Args.OutputFolder)

    o = CreateObject("Network.Assignment")
    o.Network = net_file
    o.LayerDB = Args.Links
    // ResetClasses BEFORE the demand: it clears the demand too, and the
    // failure surfaces as "Invalid demand matrix" on the next AddClass.
    o.ResetClasses()
    o.Method = "CUE"
    o.Conjugates = 3
    o.Iterations = Args.AssignIterations
    o.Convergence = fb.RelativeGap
    o.DelayFunction = {Function: Args.HwyVDF,
                       Fields: Args.HwyVDFFields,
                       Defaults: Args.HwyVDFDefaults}
    // THE INDEX NAMES ARE ASSERTED. Until 2026-08-28 this model wrote
    // matrices under TWO conventions that disagreed: `Model New Matrix` in
    // Utilities.rsc named its indices `Origin` / `Destination` and sixteen
    // call sites across five step files used it, while three explicit
    // `CreateFromArrays` calls -- `Init MSA Matrices` and two in
    // `HighwaySkimming.rsc` -- named theirs `RowZoneIndex` /
    // `ColumnZoneIndex`. The three were renamed to match the sixteen, so
    // there is now ONE convention.
    //
    // The assertion stays anyway, and is now a REGRESSION GUARD rather than a
    // reconciliation between two conventions. It is cheap, and the failure it
    // catches is the one below: silent and badly reported.
    //
    // NOTE FOR A BOUNDED RE-ENTRY. Matrices written before that rename carry
    // the old index names, so running a bounded span such as
    // `run_iteration.rsc` against a PRE-2026-08-28 output tree will fire this
    // assertion. That is the intended behaviour -- the alternative is a
    // currency that fails to resolve -- and the fix is a full re-run of the
    // scenario, not a name change here.
    //
    // Naming an index that does not exist is not a missing-name error. The
    // currency simply fails to resolve and TransCAD answers
    // `MMA: Incorrect Definition for option Value 'OD Matrix Currency'`, which
    // names the currency and not the part of it that is wrong -- a currency is
    // {file, core, row index, column index} and any of the four can be the
    // fault. The assertion below is what turns that into a sentence.
    // `GetIndexNames` TAKES A DIMENSION. Called bare it returns one array per
    // dimension, and a flat search over that finds nothing even when the name
    // is present -- written that way this assertion fired on a CORRECT matrix
    // and then died interpolating an array into its own message. Asking per
    // dimension is also the stronger check: it says the name is on the side it
    // is about to be used as.
    dm = CreateObject("Matrix", Args.("VehAvg" + sfx))
    checks = {{"Row", "Origin"}, {"Column", "Destination"}}
    for chk in checks do
        got = RunMacro("HA Flatten Names", dm.GetIndexNames(chk[1]))
        if ArrayPosition(got, {chk[2]}, ) = 0
            then Throw("HA Run Assignment: the " + per + " demand matrix has " +
                       "no '" + chk[2] + "' index on its " + chk[1] +
                       " dimension. That dimension carries " +
                       String(got.length) + ": " +
                       RunMacro("HA Join Names", got) + ". `Init MSA " +
                       "Matrices` names the indices it creates and this must " +
                       "match it. The model used two conventions until " +
                       "2026-08-28; a matrix written before that rename " +
                       "carries the old names and the scenario needs a full " +
                       "re-run.")
    end
    dm = null
    dm_row = checks[1][2]
    dm_col = checks[2][2]
    o.DemandMatrix({MatrixFile: Args.("VehAvg" + sfx),
                    RowIndex: dm_row,
                    ColumnIndex: dm_col})
    RunMacro("HA Assignment Classes", Args, o, per)
    o.FlowTable = flow_file
    o.IterationLog = log_file
    o.MSAFeedback({Flow: per + "MSAFlow", Time: per + "MSATime",
                   Iteration: Args.Iteration})

    if GetFileInfo(flow_file) <> null then DeleteFile(flow_file)
    ret = o.Run()
    if !ret
        then Throw("HA Run Assignment: the " + per + " assignment did not " +
                   "run. Check the network preprocessing log under " +
                   Args.OutputFolder + "; the delay function's own " +
                   "bounds are enforced there, before any iteration.")

    r = o.GetResults()
    AppendToLogFile(0, "HA Run Assignment " + per + ": gap " +
                       String(r.data.[Relative Gap]) + " after " +
                       String(r.data.Iterations) + " iterations, VMT " +
                       String(r.data.[Total VMT]))
    o = null

    RunMacro("HA Write Back", Args, per)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The fifteen classes, Cube lines 3826-3849.
//
// Four impedances per value-of-time band, each pairing a toll field with an
// exclusion set:
//
//     imped_da   tollda   EXCLUDEGRP=2,3     drive alone and the 2-axle truck
//     imped_c3   tollcv   EXCLUDEGRP=2,3,4   the 3+-axle truck
//     imped_s2   tolls2   EXCLUDEGRP=3       shared ride 2
//     imped_s3   tolls3   (none)             shared ride 3+
//
// The groups come from `USECLASS` at Cube lines 3736-3739: group 2 is
// USECLASS 2 (HOV2+), group 3 is USECLASS 3, group 4 is USECLASS 4. Group 1 is
// USECLASS 0 and no path ever excludes it, so its membership is decorative.
//
// `ExclusionFilter` selects RECORDS on the line layer, and a record carries
// both directions, so a link whose two directions disagree on USECLASS is
// removed for both. Reproduce that knowingly: naming both directions
// over-restricts and naming one wrongly opens a closed direction, and
// over-restriction is the defensible error.
//
// D-19. Cube also puts every link with `speed = 0` or `capclass = 99` into ALL
// FOUR groups, which excludes it from the drive-alone, commercial and
// shared-ride-2 classes -- and NOT from shared-ride-3, which excludes no group
// at all. A guard clearly meant to remove unusable links from the assignment
// therefore leaves them open to one class. Reproduced.
//
// I-27. `HOV2Divisor` and `HOV3Divisor` divide the money term at Cube lines
// 3829-3830 and both are set to 1.00 at lines 3705-3706, with the deck's own
// reason: "cost divisors no longer needed since shared-ride trips put into
// higher VOT bins". Carried as a divisor of 1 rather than dropped.
// ---------------------------------------------------------------------------
Macro "HA Assignment Classes" (Args, o, per)
    streams = RunMacro("HA Stream Table", Args)
    // Cube's `mato` core order is da, s2, s3, c2, c3 per band; the class list
    // below is written in Cube's PATHLOAD order instead, which is what decides
    // the flow table's column order and nothing else.
    order = {1, 2, 3, 4, 5}

    vot = {Args.VOTBreak1, Args.VOTBreak2, Args.VOTBreak3}
    // ONE ENTRY PER STREAM, in `streams` order -- da, c2, c3, s2, s3. Written
    // with four entries it read `div[3]` for the 3-axle truck (getting the
    // HOV2 divisor), `div[4]` for shared-ride 2 (getting the HOV3 divisor),
    // and ran off the end at shared-ride 3 with `Value 5 out of range 1 - 4`.
    // Both divisors are 1.00 on this delivery (I-27), so the misalignment
    // changed no number -- the run died on the overrun rather than on a wrong
    // impedance. It would have moved every shared-ride toll response the
    // moment either divisor left 1.00.
    div = {1.0, 1.0, 1.0, Args.HOV2Divisor, Args.HOV3Divisor}

    filters = RunMacro("HA Exclusion Filters", Args, per)

    for v = 1 to 3 do
        for k = 1 to order.length do
            s = streams[order[k]]
            core = s[1] + String(v)
            // Cube divides the money term by the shared-ride divisor, so the
            // divisor multiplies the value of impedance. Both are 1.00 (I-27).
            voi = vot[v] / 60.0 * div[order[k]]
            opts = {Demand: core,
                    PCE: s[2],
                    VOI: voi,
                    LinkTollField: s[3]}
            f = filters.(s[4])
            if f <> null then opts = opts + {ExclusionFilter: f}
            o.AddClass(opts)
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// THE FIVE DEMAND STREAMS, DEFINED ONCE.
//
// `{demand core prefix, PCE, cost field, exclusion filter key}`, in Cube's
// PATHLOAD order. Two things read this and they must agree: `HA Assignment
// Classes` adds the classes from it, and `HA Write Back` builds the flow
// table's per-class column names from it. TransCAD names those columns after
// the DEMAND CORE (`AB_Flow_da1`), so the two orders are the same list or the
// write-back silently lands class volumes in the wrong fields.
// ---------------------------------------------------------------------------
Macro "HA Stream Table" (Args)
    Return({{"da", 1.0, "COSTDA", "DA"},
            {"c2", Args.C2PCE, "COSTDA", "DA"},
            {"c3", Args.C3PCE, "COSTCV", "CV"},
            {"s2", 1.0, "COSTS2", "S2"},
            {"s3", 1.0, "COSTS3", "S3"}})
endMacro


// The fifteen demand cores in the order the classes are added, which is the
// order Cube's `VOL[01]` through `VOL[15]` are loaded and therefore the order
// `V1_1` through `V15_1` are written.
Macro "HA Class Cores" (Args)
    streams = RunMacro("HA Stream Table", Args)
    out = null
    for v = 1 to 3 do
        for k = 1 to streams.length do
            out = out + {streams[k][1] + String(v)}
        end
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// The four exclusion sets, as line-layer queries.
//
// Cube's groups are built from `USECLASS` plus the unusable-link guard, and a
// class excludes a set of groups. A link is excluded from a class when it is
// in ANY excluded group, so each filter below is the disjunction of its
// class's excluded groups.
//
//   group 2  USECLASS = 2, or speed = 0, or capclass = 99
//   group 3  USECLASS = 3, or speed = 0, or capclass = 99
//   group 4  USECLASS = 4, or speed = 0, or capclass = 99
//
// D-19 is visible here: the S3 filter is null because its path excludes
// nothing, so the unusable-link guard never reaches it.
// ---------------------------------------------------------------------------
Macro "HA Exclusion Filters" (Args, per)
    bad = "([AB_SPEED] = 0 or [BA_SPEED] = 0 or " +
          "[AB_CAPCLASS] = 99 or [BA_CAPCLASS] = 99)"
    u = "[AB_" + per + "_USECLASS]"
    v = "[BA_" + per + "_USECLASS]"

    g2 = "(" + u + " = 2 or " + v + " = 2)"
    g3 = "(" + u + " = 3 or " + v + " = 3)"
    g4 = "(" + u + " = 4 or " + v + " = 4)"

    f = null
    f.DA = g2 + " or " + g3 + " or " + bad          // EXCLUDEGRP=2,3
    f.CV = g2 + " or " + g3 + " or " + g4 + " or " + bad   // EXCLUDEGRP=2,3,4
    f.S2 = g3 + " or " + bad                        // EXCLUDEGRP=3
    f.S3 = null                                     // no EXCLUDEGRP. D-19
    Return(f)
endMacro


// ---------------------------------------------------------------------------
// The flow table back onto the link layer.
//
// Cube's assignment writes its volumes and congested times INTO the output
// network, so everything downstream reads them off the links. The converted
// engine writes a flow table instead, and this is the join that puts the same
// numbers in the same place: the period's own volume and time fields, which
// the next skim, the next assignment's `prevvol` / `prevtime`, and step 50 all
// read.
//
// The fifteen per-class volume columns are carried across too, because the
// toll optimizer reads them one by one (`V1_1` through `V15_1`) to record the
// class split on the segment's worst link.
//
// `AB_Flow` IS THE WRONG COLUMN AND IT IS THE ONE THAT LOOKS RIGHT.
// ------------------------------------------------------------------
// The flow table carries BOTH `AB_Flow` and `AB_Flow_PCE`, and what belongs in
// `AB_<per>_VOL` is the PCE-weighted one. Bentley, HIGHWAY, on the variables
// appended to the output network:
//
//     V _ = Total volume calculated applying the V function
//
// and this deck's V function is PCE-weighted at lines 3829-3831:
//
//     V = VOL[01]+VOL[02]*C2PCE+VOL[03]*C3PCE+VOL[04]+VOL[05] + ...
//
// so Cube's `v_1` -- which step 48 copies to `prevvol` and step 50 multiplies
// by time -- already has the truck factors in it. `AddClass` carries the same
// factors (1.0 for the passenger streams, `C2PCE` and `C3PCE` for the two
// commercial ones), so `AB_Flow_PCE` is the same quantity.
//
// The per-class columns are the opposite: Bentley gives `Vn _ = Volume for
// class n`, unweighted, and TransCAD names them `AB_Flow_<demand core>` rather
// than by position. They are built from the same stream table the classes are
// added from, so the two orders cannot drift apart.
// ---------------------------------------------------------------------------
Macro "HA Write Back" (Args, per)
    sfx = RunMacro("Model Period Suffix", per)
    flow = CreateObject("Table", Args.("HwyFlow" + sfx))

    // THE COLUMN NAMES ARE ASSERTED, NOT ASSUMED, and the per-class ones are
    // why: they are named from the class list, and a name this file guessed
    // wrong would be read through `nz()` as zero on every link -- fifteen
    // all-zero volume fields, a toll optimizer reading zeros as a real class
    // split, and nothing raised anywhere. The assertion prints what the table
    // ACTUALLY carries, which is the one thing needed to fix it, and it is
    // what named `AB_Flow_da1` where this file had guessed `AB_Flow_1`.
    cores = RunMacro("HA Class Cores", Args)
    have = flow.GetFieldNames()
    want = {"ID1"}
    for d in {"AB", "BA"} do
        want = want + {d + "_Flow_PCE", d + "_Time", d + "_VOC"}
        for c = 1 to cores.length do
            want = want + {d + "_Flow_" + cores[c]}
        end
    end
    missing = null
    for f in want do
        if ArrayPosition(have, {f}, ) = 0 then missing = missing + {f}
    end
    if missing <> null then do
        // The first twelve names are enough to recognise the scheme, and the
        // whole list would not fit a GISDK string literal.
        shown = ""
        for i = 1 to Min(12, have.length) do
            shown = shown + (if i = 1 then "" else ", ") + have[i]
        end
        Throw("HA Write Back: the " + per + " flow table is missing " +
              String(missing.length) + " expected column(s), the first being " +
              missing[1] + ". It carries " + String(have.length) +
              " columns beginning: " + shown)
    end

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    jv = lyr.Join({Table: flow, LeftFields: "ID", RightFields: "ID1"})
    for d in {"AB", "BA"} do
        // PCE-weighted, because Cube's `v_1` is. See the block above.
        jv.(d + "_" + per + "_VOL") = nz(jv.(d + "_Flow_PCE"))
        jv.(d + "_" + per + "_TIME") = nz(jv.(d + "_Time"))
        jv.(d + "_" + per + "_VC") = nz(jv.(d + "_VOC"))
        // Unweighted per class, in Cube's PATHLOAD order, because Cube's
        // `V1_1` through `V15_1` are.
        for c = 1 to cores.length do
            jv.(d + "_" + per + "_V" + String(c)) =
                nz(jv.(d + "_Flow_" + cores[c]))
        end
    end
    jv = null
    flow = null
    lyr = null

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The toll optimizer, Cube lines 3881-4096.
//
// For each toll segment the block asks what the toll WOULD have to be to price
// the time the tolled facility saves against its free alternative, and moves
// halfway there:
//
//     tseg_time_saved = tseg_gp_time - tseg_toll_time      (summed over links)
//     tseg_vottoll    = tseg_time_saved/60 * avg_vot       (dollars)
//     if (iniDA > vottoll and maxvoc > 0.8)  nextDA = min(iniDA*2.0, maxDA)
//     else                                   nextDA = max(min(vottoll,maxDA), minDA)
//     avgTollDA = (iniDA + nextDA)/2
//
// Two things about this are easy to misread:
//
// **`tseg_lastda` is a SUM over the segment's links**, not the segment's toll.
// Cube accumulates `tseg_lastda[TOLLID] += TOLLDA` across every link carrying
// that TOLLID, and the apportionment step is what spreads a segment-level toll
// back down onto links in proportion to length. So the quantity being compared
// against `vottoll` is the whole-segment toll, which is what it should be.
//
// **The escalation branch fires when the CURRENT toll already exceeds the
// value of the time saved AND the segment is congested.** That reads
// backwards until you notice it is the case where pricing has not worked: the
// facility is over capacity despite already charging more than the time is
// worth, so the toll doubles rather than falling back to the value of time.
//
// The commercial toll is not optimized on its own: it is 1.5 times the
// drive-alone toll, capped. The block that would optimize it independently is
// commented out at lines 4064-4074.
//
// Returns the largest absolute change across every segment and toll type,
// which is what the loop's break test reads.
// ---------------------------------------------------------------------------
Macro "HA Optimize Tolls" (Args, per, loop_n)
    sfx = RunMacro("Model Period Suffix", per)
    p = RunMacro("HA Period Index", Args, per)

    tolls = RunMacro("HA Read Toll Table", Args, p)
    if tolls.Count = 0 then Return(0)

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    // PER DIRECTION. The layer holds one record per link with an AB and a BA
    // column for each Cube link attribute, so there is no bare `TOLLID` on it
    // -- `Init Apply Tolls` writes and reads `AB_TOLLID` / `BA_TOLLID` the
    // same way. Read once outside the direction loop, one direction's segment
    // ids would have been used for both.
    RunMacro("HA Require Fields", lyr,
             {"AB_TOLLID", "BA_TOLLID", "AB_GPID", "BA_GPID"},
             "the link layer's toll segment columns")

    nseg = tolls.MaxSegment
    dim toll_time[nseg]
    dim gp_time[nseg]
    dim last_da[nseg]
    dim last_s2[nseg]
    dim last_s3[nseg]
    dim last_cv[nseg]
    dim max_voc[nseg]

    // Cube's `phase = linkmerge` walks the network once. The link layer holds
    // both directions per record and Cube's network holds one per direction,
    // so both are accumulated here.
    for d in {"AB", "BA"} do
        v_tollid = nz(lyr.(d + "_TOLLID"))
        v_gpid = nz(lyr.(d + "_GPID"))
        n = v_tollid.length
        v_time = nz(lyr.(d + "_" + per + "_TIME"))
        v_vc = nz(lyr.(d + "_" + per + "_VC"))
        v_da = nz(lyr.(d + "_" + per + "_TOLLDA"))
        v_s2 = nz(lyr.(d + "_" + per + "_TOLLS2"))
        v_s3 = nz(lyr.(d + "_" + per + "_TOLLS3"))
        v_cv = nz(lyr.(d + "_" + per + "_TOLLCV"))
        for i = 1 to n do
            t = r2i(v_tollid[i])
            if t >= 1 and t <= nseg then do
                toll_time[t] = nz(toll_time[t]) + v_time[i]
                last_da[t] = nz(last_da[t]) + v_da[i]
                last_s2[t] = nz(last_s2[t]) + v_s2[i]
                last_s3[t] = nz(last_s3[t]) + v_s3[i]
                last_cv[t] = nz(last_cv[t]) + v_cv[i]
                if v_vc[i] > nz(max_voc[t]) then max_voc[t] = v_vc[i]
            end
            g = r2i(v_gpid[i])
            if g >= 1 and g <= nseg
                then gp_time[g] = nz(gp_time[g]) + v_time[i]
        end
    end
    lyr = null

    dim out_seg[nseg]
    dim out_da[nseg]
    dim out_s2[nseg]
    dim out_s3[nseg]
    dim out_cv[nseg]
    dim out_voc[nseg]
    dim out_vot[nseg]
    max_change = 0

    for seg = 1 to nseg do
        out_seg[seg] = seg
        out_voc[seg] = nz(max_voc[seg])
        if nz(tolls.Adjust[seg]) <> 1 then continue

        saved = nz(gp_time[seg]) - nz(toll_time[seg])
        vottoll = saved / 60 * Args.TollAvgVOT
        out_vot[seg] = vottoll

        spec = {{"DA", last_da, tolls.MinDA, tolls.MaxDA},
                {"S2", last_s2, tolls.MinS2, tolls.MaxS2},
                {"S3", last_s3, tolls.MinS3, tolls.MaxS3}}
        dim avg[3]
        for k = 1 to 3 do
            s = spec[k]
            ini = nz(s[2][seg])
            lo = nz(s[3][seg])
            hi = nz(s[4][seg])
            if hi > 0 then do
                if (ini > vottoll and nz(max_voc[seg]) > Args.TollMaxVOC)
                    then nxt = Min(ini * Args.TollIncrement, hi)
                    else nxt = Max(Min(vottoll, hi), lo)
            end
            else nxt = 0
            avg[k] = (ini + nxt) / 2
            max_change = Max(max_change, Abs(ini - avg[k]))
        end
        out_da[seg] = avg[1]
        out_s2[seg] = avg[2]
        out_s3[seg] = avg[3]

        // The commercial toll rides on the drive-alone toll, capped.
        hi_cv = nz(tolls.MaxCV[seg])
        ini_cv = nz(last_cv[seg])
        out_cv[seg] = Min(avg[1] * Args.TollDAtoCV, hi_cv)
        max_change = Max(max_change, Abs(ini_cv - out_cv[seg]))
    end

    // U-04 again: Cube writes a 27-column CSV that only the apportionment
    // block reads. A named table instead, carrying the columns that block
    // actually uses plus the diagnostics the report was for.
    out = CreateObject("Table", {Fields: {
        {FieldName: "SEG", Type: "Integer", Description: "toll segment id"},
        {FieldName: "TOLLTIME", Type: "Real", Decimals: 4,
         Description: "summed congested time on the tolled links"},
        {FieldName: "GPTIME", Type: "Real", Decimals: 4,
         Description: "summed congested time on the free alternative"},
        {FieldName: "VOTTOLL", Type: "Real", Decimals: 4,
         Description: "time saved priced at the average value of time"},
        {FieldName: "MAXVOC", Type: "Real", Decimals: 4,
         Description: "worst volume/capacity on the segment"},
        {FieldName: "TOLLDA", Type: "Real", Decimals: 4},
        {FieldName: "TOLLS2", Type: "Real", Decimals: 4},
        {FieldName: "TOLLS3", Type: "Real", Decimals: 4},
        {FieldName: "TOLLCV", Type: "Real", Decimals: 4}}})
    out.AddRows({EmptyRows: nseg})
    v = Vector(nseg, "Long", {{"Constant", 0}})
    for seg = 1 to nseg do
        v[seg] = seg
    end
    out.SEG = v
    out.TOLLTIME = RunMacro("HA Array To Vector", toll_time, nseg)
    out.GPTIME = RunMacro("HA Array To Vector", gp_time, nseg)
    out.VOTTOLL = RunMacro("HA Array To Vector", out_vot, nseg)
    out.MAXVOC = RunMacro("HA Array To Vector", out_voc, nseg)
    out.TOLLDA = RunMacro("HA Array To Vector", out_da, nseg)
    out.TOLLS2 = RunMacro("HA Array To Vector", out_s2, nseg)
    out.TOLLS3 = RunMacro("HA Array To Vector", out_s3, nseg)
    out.TOLLCV = RunMacro("HA Array To Vector", out_cv, nseg)
    out.Export({FileName: Args.("NextToll" + sfx)})

    Return(max_change)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 4115-4154. The segment-level toll spread back onto its links.
//
//     TOLLDA = nextToll(2,TOLLID) * DISTANCE / tollseg_length(2,TOLLID)
//
// A segment's toll is a whole-facility price, and a link's share of it is its
// share of the facility's length. `tollseg_length.csv` is built once by Cube
// step 0 and copied per period.
//
// Cube wraps the whole thing in `loop _segment=1,@network._numseg@` and then
// does not use `_segment` inside the loop at all -- the assignments are
// per-link and read `TOLLID` directly, so the loop body runs identically
// `_numseg` times and the last pass wins. The conversion runs it once.
// ---------------------------------------------------------------------------
Macro "HA Apportion Tolls" (Args, per, loop_n)
    sfx = RunMacro("Model Period Suffix", per)

    nt = CreateObject("Table", {FileName: Args.("NextToll" + sfx)})
    RunMacro("HA Require Fields", nt,
             {"SEG", "TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV"},
             "the next-toll table")
    len = CreateObject("Table", {FileName: Args.TollSegLength})
    RunMacro("HA Require Fields", len, {"TOLLSEG", "TOLL_LEN"},
             "the toll segment length table")

    v_seg = nt.SEG
    max_seg = 0
    for r = 1 to v_seg.length do
        if r2i(v_seg[r]) > max_seg then max_seg = r2i(v_seg[r])
    end
    dim t_da[max_seg]
    dim t_s2[max_seg]
    dim t_s3[max_seg]
    dim t_cv[max_seg]
    dim t_len[max_seg]
    v_da = nt.TOLLDA
    v_s2 = nt.TOLLS2
    v_s3 = nt.TOLLS3
    v_cv = nt.TOLLCV
    for r = 1 to v_seg.length do
        s = r2i(v_seg[r])
        if s < 1 or s > max_seg then continue
        t_da[s] = nz(v_da[r])
        t_s2[s] = nz(v_s2[r])
        t_s3[s] = nz(v_s3[r])
        t_cv[s] = nz(v_cv[r])
    end
    v_lid = len.TOLLSEG
    v_len = len.TOLL_LEN
    for r = 1 to v_lid.length do
        s = r2i(v_lid[r])
        if s >= 1 and s <= max_seg then t_len[s] = nz(v_len[r])
    end
    nt = null
    len = null

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})
    // Per direction, for the same reason `HA Optimize Tolls` reads it per
    // direction: the layer has `AB_TOLLID` and `BA_TOLLID`, not a bare one.
    RunMacro("HA Require Fields", lyr, {"AB_TOLLID", "BA_TOLLID"},
             "the link layer's toll segment columns")

    for d in {"AB", "BA"} do
        v_tollid = nz(lyr.(d + "_TOLLID"))
        n = v_tollid.length
        v_dist = nz(lyr.(d + "_DISTANCE"))
        o_da = Vector(n, "Double", {{"Constant", 0}})
        o_s2 = Vector(n, "Double", {{"Constant", 0}})
        o_s3 = Vector(n, "Double", {{"Constant", 0}})
        o_cv = Vector(n, "Double", {{"Constant", 0}})
        applied = 0
        for i = 1 to n do
            s = r2i(v_tollid[i])
            if s < 1 or s > max_seg then continue
            L = nz(t_len[s])
            // A segment with no coded length would divide by zero. Cube has no
            // guard; the conversion leaves the link's toll at zero and counts
            // it, because a silent infinity here would poison every path.
            if L <= 0 then continue
            share = v_dist[i] / L
            o_da[i] = nz(t_da[s]) * share
            o_s2[i] = nz(t_s2[s]) * share
            o_s3[i] = nz(t_s3[s]) * share
            o_cv[i] = nz(t_cv[s]) * share
            applied = applied + 1
        end
        lyr.(d + "_" + per + "_TOLLDA") = o_da
        lyr.(d + "_" + per + "_TOLLS2") = o_s2
        lyr.(d + "_" + per + "_TOLLS3") = o_s3
        lyr.(d + "_" + per + "_TOLLCV") = o_cv

        // The cost fields the classes read carry `AOCOST + toll`, so they have
        // to move with the tolls. Missing this is the silent half of a toll
        // update: the link's toll changes and the impedance does not.
        aoc = nz(lyr.(d + "_" + per + "_AOCOST"))
        lyr.(d + "_COSTDA") = aoc + o_da
        lyr.(d + "_COSTS2") = aoc + o_s2
        lyr.(d + "_COSTS3") = aoc + o_s3
        lyr.(d + "_COSTCV") = aoc + o_cv

        // PER DIRECTION. `applied` is reset each pass, so a single line after
        // the loop reports the BA count and silently discards the AB one --
        // and "0 repriced" then reads as a dead toll update when the AB
        // direction may have repriced every priced link. This model codes its
        // tolls in the AB direction, so the two counts are expected to differ
        // and BOTH are the evidence.
        AppendToLogFile(0, "HA Apportion Tolls " + per + " loop " +
                           String(loop_n) + " " + d + ": " + String(applied) +
                           " links repriced of " + String(n))
    end
    lyr = null

    net_file = Args.("HwyNet" + sfx)
    upd = CreateObject("Network.Update")
    upd.LayerDB = Args.Links
    upd.Network = net_file
    for nm in {"COSTDA", "COSTS2", "COSTS3", "COSTCV"} do
        upd.UpdateLinkField({Name: nm, Field: {"AB_" + nm, "BA_" + nm}})
    end
    for nm in {"TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV"} do
        upd.UpdateLinkField({Name: nm,
                             Field: {"AB_" + per + "_" + nm,
                                     "BA_" + per + "_" + nm}})
    end
    upd.Run()

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `tolls.csv` for one period, as the optimizer needs it.
//
// The table is keyed `TOLLSEG*100 + period`, which `tables2_lookup_tables.py`
// converts to a named `.bin` with an `IDX` column. D-09 records that the same
// file's RAD companion clamps; this one does not, because the optimizer looks
// up only keys it built from segments the network carries.
// ---------------------------------------------------------------------------
Macro "HA Read Toll Table" (Args, p)
    tbl = CreateObject("Table", {FileName: Args.TollTable})
    RunMacro("HA Require Fields", tbl,
             {"TOLLSEG", "PERIOD", "ADJUST",
              "MINTOLL_DA", "MINTOLL_S2", "MINTOLL_S3", "MINTOLL_CV",
              "MAXTOLL_DA", "MAXTOLL_S2", "MAXTOLL_S3", "MAXTOLL_CV"},
             "the toll table")

    n = tbl.SelectByQuery({SetName: "period", Filter: "PERIOD = " + String(p)})
    if n = 0 then do
        tbl.ChangeSet()
        out = null
        out.Count = 0
        out.MaxSegment = 0
        Return(out)
    end

    v_seg = tbl.TOLLSEG
    max_seg = 0
    for r = 1 to v_seg.length do
        if r2i(v_seg[r]) > max_seg then max_seg = r2i(v_seg[r])
    end

    names = {"ADJUST", "MINTOLL_DA", "MINTOLL_S2", "MINTOLL_S3", "MINTOLL_CV",
             "MAXTOLL_DA", "MAXTOLL_S2", "MAXTOLL_S3", "MAXTOLL_CV"}
    keys = {"Adjust", "MinDA", "MinS2", "MinS3", "MinCV",
            "MaxDA", "MaxS2", "MaxS3", "MaxCV"}
    out = null
    for c = 1 to names.length do
        src = tbl.(names[c])
        dim a[max_seg]
        for r = 1 to v_seg.length do
            s = r2i(v_seg[r])
            if s >= 1 and s <= max_seg then a[s] = nz(src[r])
        end
        out.(keys[c]) = CopyArray(a)
    end
    tbl.ChangeSet()

    out.Count = n
    out.MaxSegment = max_seg
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// Cube step 50, lines 4190-4216. The convergence report, one line per period
// per feedback iteration, appended.
//
//     _VXTold  += v_1 * prevtime          vehicle-minutes on the old times
//     _VXTnew  += v_1 * time_1            ... on the new ones
//     _maxdelv  = max over links of |v_1 - prevvol|
//     _maxdelt  = max |time_1 - prevtime|, on links carrying a vehicle
//     _SSq     += delv^2
//
// The guard on `_maxdelt` is `if (li.1.v_1 + li.1.prevvol >= 1)`, so a link
// that carried under one vehicle across both assignments cannot set the
// maximum time change. Without it an empty link swinging between free flow and
// a rounding artefact would dominate the statistic.
//
// The report is the outer feedback loop's evidence and nothing reads it
// programmatically, which is why it stays a text file rather than becoming a
// table: it accumulates across iterations and scenarios and a modeller reads
// it end to end.
// ---------------------------------------------------------------------------
Macro "HA Convergence Stats" (Args, per)
    fb = RunMacro("Feedback Iteration Params", Args)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    vxt_old = 0
    vxt_new = 0
    max_delv = 0
    max_delt = 0
    ssq = 0

    for d in {"AB", "BA"} do
        v_vol = nz(lyr.(d + "_" + per + "_VOL"))
        v_pvol = nz(lyr.(d + "_" + per + "_PREVVOL"))
        v_time = nz(lyr.(d + "_" + per + "_TIME"))
        v_ptime = nz(lyr.(d + "_" + per + "_PREVTIME"))

        v_old = v_vol * v_ptime
        v_new = v_vol * v_time
        vxt_old = vxt_old + v_old.Sum()
        vxt_new = vxt_new + v_new.Sum()

        v_delv = Abs(v_vol - v_pvol)
        v_sq = v_delv * v_delv
        ssq = ssq + v_sq.Sum()

        n = v_delv.length
        for i = 1 to n do
            if v_delv[i] > max_delv then max_delv = v_delv[i]
            if v_vol[i] + v_pvol[i] >= 1 then do
                dt = Abs(v_time[i] - v_ptime[i])
                if dt > max_delt then max_delt = dt
            end
        end
    end
    lyr = null

    fh = OpenFile(Args.ConvergenceStats, "a")
    WriteArraySeparated(fh,
        {Args.Iteration, fb.StepDenominator, per,
         vxt_old, vxt_new, max_delv, max_delt, ssq}, " ", )
    CloseFile(fh)

    AppendToLogFile(0, "HA Convergence Stats " + per + ": VXT " +
                       String(vxt_old) + " -> " + String(vxt_new) +
                       ", max dv " + String(max_delv) +
                       ", max dt " + String(max_delt))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube's `SPDCAP CAPACITY[n]=...` statements, lines 3697-3702, as a capacity
// per lane per hour keyed on the link's CAPCLASS.
//
//     CAPACITY[1]  = 2000,1000,850,800,700,1500,0,2000,1500   classes 1-9
//     CAPACITY[11] = 0,1500,0,0,0,2000,0,0,0                  11-19
//     CAPACITY[21] = 0,1000,0,750,0,500,0,0,0                 21-29
//     CAPACITY[51] = 2000,0,0,0,0,1500,0,0,0                  51-59
//     CAPACITY[62] = 0,0                                      62-63
//     CAPACITY[99] = 0                                        99
//
// The bracketed index is the STARTING class and the list runs from there, so
// `CAPACITY[11]=0,1500,...` sets class 11 to 0 and class 12 to 1500. The
// deck's own comments name the special ones: 12 is a high-capacity river
// crossing, 16 a high-capacity ramp, 22 a rural state highway, 24 a rural
// minor arterial, 26 a low-capacity ramp, 51 and 56 auxiliary lanes, 62 a
// park-and-ride dummy link, 63 a centroid connector.
//
// A class with capacity 0 -- 7, 62, 63, 99 and every unlisted one -- gets no
// capacity at all, which is what puts those links in front of the assignment's
// unusable-link guard. See D-19 for what that guard does and does not catch.
//
// These are the deck's numbers, kept here with their line numbers rather than
// in a table, on the same reasoning as `EM Trip Rates`: they are thirty values
// scattered across six statements with no block to parse, and the model has no
// `.parameters` file to move them into yet. That is a Phase 3 task.
// ---------------------------------------------------------------------------
Macro "HA Capacity Per Lane" (Args)
    // {starting class, capacities from there}
    rows = {{1,  {2000, 1000, 850, 800, 700, 1500, 0, 2000, 1500}},
            {11, {0, 1500, 0, 0, 0, 2000, 0, 0, 0}},
            {21, {0, 1000, 0, 750, 0, 500, 0, 0, 0}},
            {51, {2000, 0, 0, 0, 0, 1500, 0, 0, 0}},
            {62, {0, 0}},
            {99, {0}}}

    max_class = 0
    for r in rows do
        last = r[1] + r[2].length - 1
        if last > max_class then max_class = last
    end

    dim per_lane[max_class]
    for c = 1 to max_class do
        per_lane[c] = 0
    end
    for r in rows do
        start = r[1]
        vals = r[2]
        for k = 1 to vals.length do
            per_lane[start + k - 1] = vals[k]
        end
    end

    out = null
    out.PerLane = CopyArray(per_lane)
    out.MaxClass = max_class
    Return(out)
endMacro



// ---------------------------------------------------------------------------
// The two things that vary by period inside the assignment, Cube lines
// 3603-3620.
//
//     capfac = 1.0;  md5 -> 5.00,  ev2 -> 2.00,  n11 -> 5.30
//     rampmeter = '999'  (a value not in DELCURV, so nothing is metered)
//         h07/h08/h09 -> 1,3,4,5      md5 -> 4,5
//         h15/h16/h17 -> 2,3,4,5      ev2 -> 5        n11 -> 5
//
// `capfac` converts an hourly per-lane capacity into the period's capacity, so
// it is the period's length in hours. It matches `Args.periodCapFactor`, and
// `DOC_FINDINGS.md` records that n11 is 5.3 and NOT 11 despite the name.
//
// The ramp-meter sentinel is a Cube idiom worth recognising: rather than
// branching on whether metering applies, the deck sets the membership list to
// a value no link carries.
// ---------------------------------------------------------------------------
Macro "HA Period Params" (Args, per)
    idx = RunMacro("HA Period Index", Args, per)
    caps = Args.periodCapFactor

    o = null
    o.CapFactor = caps[idx]

    curves = null
    if per = "h07" or per = "h08" or per = "h09" then curves = {1, 3, 4, 5}
    else if per = "md5" then curves = {4, 5}
    else if per = "h15" or per = "h16" or per = "h17" then curves = {2, 3, 4, 5}
    else if per = "ev2" then curves = {5}
    else if per = "n11" then curves = {5}
    else curves = {999}
    o.RampCurves = curves

    Return(o)
endMacro


// The period's 1-based position, which is what Cube's `@p@` is and what the
// toll table's PERIOD column keys on.
Macro "HA Period Index" (Args, per)
    p = ArrayPosition(Args.periods, {per}, )
    if p = 0
        then Throw("HA Period Index: '" + String(per) + "' is not one of the " +
                   "nine highway periods.")
    Return(p)
endMacro


// A `dim` array to a Vector, sized to the count rather than the bound, because
// a `dim` tail is NULL and a table column will not take one.
// ---------------------------------------------------------------------------
// `GetIndexNames` and its relatives return ONE ARRAY PER DIMENSION, not a flat
// list of names. Both helpers below exist so an assertion can search and
// report that shape without assuming it.
// ---------------------------------------------------------------------------
Macro "HA Flatten Names" (nested)
    out = null
    for e in nested do
        if TypeOf(e) = "array" then do
            for x in e do
                out = out + {x}
            end
        end
        else out = out + {e}
    end
    Return(out)
endMacro


Macro "HA Join Names" (names)
    s = ""
    for i = 1 to names.length do
        // A name is a string and goes in bare: `String()` on a string throws
        // "Expected Real, found String", and this is an ERROR path.
        s = s + (if i = 1 then "" else ", ") + names[i]
    end
    Return(s)
endMacro


Macro "HA Array To Vector" (arr, n)
    v = Vector(n, "Double", {{"Constant", 0}})
    for i = 1 to n do
        v[i] = nz(arr[i])
    end
    Return(v)
endMacro


Macro "HA Require Cores" (m, cores, what)
    have = m.GetCoreNames()
    for c in cores do
        if ArrayPosition(have, {c}, ) = 0
            then Throw("HighwayAssignment: " + what + " has no '" + c +
                       "' core. It carries " + String(have.length) +
                       ", the first being " + have[1] + ".")
    end
    Return(1)
endMacro


Macro "HA Require Fields" (tbl, fields, what)
    have = tbl.GetFieldNames()
    for f in fields do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("HighwayAssignment: " + what + " has no '" + f +
                       "' column.")
    end
    Return(1)
endMacro
