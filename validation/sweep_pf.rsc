// SACSIM23 calibration -- one-cell pathfinder sweep against the reference
//
// TEMPORARY MEASUREMENT CODE. When it settles the question, the answer is
// written into tnw4_pathfinder.rsc as a literal with its reasoning, this file
// is deleted, and the sweep directory is removed. Do not let it become a
// second configuration.
//
// COMPILE IT WITH ITS DEPENDENCIES, never on its own -- it calls into three
// other files and owns no settings of its own:
//
//     rscc.exe -c -u <scratch>\sweep.dbd @<scratch>\sweep.lst
//     gisdk_native.py run "SACSIM Sweep Walk" --db <scratch>\sweep.dbd
//
// where sweep.lst names, in order:
//     dataprep\tnw4_pathfinder.rsc
//     dataprep\tnw5_skim.rsc
//     validation\score2_extract.rsc
//     validation\sweep_pf.rsc
//     src\Utilities.rsc      <- REQUIRED since 2026-08-19, see below
//
// COMPILING THIS FILE NOW ALSO REQUIRES `src\Utilities.rsc` IN THE `.lst`.
// On 2026-08-19 the pathfinder configuration moved out of tnw4 and into
// `Model Transit Pathfinder` there, so that `src\TransitSkimming.rsc` and
// this chain share one copy of the calibrated set. `rscc` cannot see through
// `RunMacro`, and a missing macro returns NULL rather than erroring, so
// omitting it produces a pathfinder that silently did nothing.
//
// THE QUESTION
//
// Our transit skim is short against the Cube reference, and the shortfall is
// not a wait shortfall: it grows as a FRACTION of the trip rather than sitting
// flat in minutes, which no wait parameter can produce. Stratified by our own
// access-plus-egress walk it lines up exactly -- the median ratio runs 0.918 at
// under five minutes of walking and 0.459 above forty, while our transit time
// stays flat near fourteen minutes and the reference climbs to forty-five. We
// are buying a short ride with a long walk.
//
// The compared sum is `ivtt + iwait + xwait`. It contains NO walk term, because
// the reference substitutes DaySim's own walk for Cube's. So a path that walks
// far and rides briefly is scored as a short trip, and nothing in the score
// report can see it.
//
// Cube weights walk time at 2.0 -- `runfactor[12]=4*2.0`, modes 12-15, the
// non-transit leg modes -- and caps access at forty minutes of walking, which
// is `COST=li.distance*15` (four miles an hour) against `MAXCOST[1]=10*40`. So
// the CAP converts as forty and matches what we set. The WEIGHT is the open
// question: we bind it twice, once through the mode table
// (`ModeWeights({Time: "RUNFACTOR"})`, which carries 2.0 on the walk rows) and
// once globally (`GlobalWeights({WalkTimeFactor: 1.0})`, which exists to
// cancel a platform default of 3). Reading the built network back confirms both
// are STORED. It cannot say whether the mode weight reaches a walk link at all,
// and if it does not, our effective walk weight is 1.0 against Cube's 2.0 --
// which is exactly the way to make walking too cheap.
//
// THE PROBE THAT SETTLES IT is case B. RUNFACTOR is 1.0 on every transit mode
// in this model and 2.0 only on the walk modes, so dropping ModeWeights
// entirely can change NOTHING except walk. If B comes back identical to the
// baseline, the mode weight never reached a walk link and the effective weight
// is 1.0. If B differs, it binds and the effective weight is already 2.0.
//
// ONE CELL, NOT SIXTY. md6 / onlyloc carries 13,254 of the reference pairs, the
// most of any cell, and onlyloc is the weakest path type in the score. A
// question about a global weight does not need five periods to answer, and a
// full pass costs about ten minutes against about forty seconds here.

Macro "SACSIM Sweep PF"

    scen  = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020"
    swp   = "C:\\projects\\SACOG\\working\\analysis\\sweep\\"
    pairs = "C:\\projects\\SACOG\\working\\analysis\\score\\" +
            "refpairs_md6_onlyloc.bin"

    pname  = "md6"
    period = 2                  // md6 is the second period, and the period
                                // INDEX picks the IMP_FLD / TN_IWAIT column
    class  = "onlyloc"

    if GetDirectoryInfo(swp, "Directory") = null then CreateDirectory(swp)
    if GetFileInfo(pairs) = null
        then Throw("run score1_pairs.py first: " + pairs)

    // Each case is {tag, override array}. The baseline passes null, so it runs
    // the production configuration through exactly the production path -- a
    // baseline reconstructed from overrides would be testing the overrides.
    // ROUND 1, run 2026-08-15, kept here because a case that has been ANSWERED
    // is what stops it being asked again:
    //   base   the production configuration                  median 0.828
    //   nomw   ModeWeights dropped                           median 0.532
    //   wtf2   WalkTimeFactor 2.0                            median 0.828
    //   wtf3   WalkTimeFactor 3.0                            median 0.828
    // nomw moved walk from 14.20 to 20.30 minutes and in-vehicle time from
    // 7.22 to 3.86, so the MODE weight binds on walk and does real work. wtf2
    // and wtf3 were IDENTICAL to base to the byte, so the GLOBAL walk weight
    // does not bind at all on this model. Both are in DEFECT_REGISTER.md.
    //
    // ROUND 2 asks the two questions round 1 raised. The access cap is 40
    // minutes because Cube codes 40 -- but Cube also generates only the five
    // NEAREST access legs per target mode, so in a dense area its effective cap
    // is far tighter than 40 and TransCAD has no per-mode equivalent. Tightening
    // the global cap is the only lever on that, and whether it is worth pulling
    // is a measurement. The combination-factor cases are here so the question
    // this session inherited gets a measured answer rather than being dropped
    // on an argument.
    // ROUND 2 IS ANSWERED and its cases are kept above as the record.
    //   base   cap 40   median 0.828   walk 14.20   p90 28.13   n 20547
    //   mw20   cap 20   median 0.893   walk 13.46   p90 23.38   n 20247
    //   mw10   cap 10   median 0.936   walk  9.25   p90 13.70   n 14967
    //   mw05   cap  5   median 0.983   walk  6.35   p90  8.35   n  9521
    // The cap does what the diagnosis says it should -- less walk, higher
    // ratio -- and it BUYS THAT BY LOSING PAIRS: 27% of the cell is
    // unreachable at cap 10 and 54% at cap 5. A pair we cannot serve makes no
    // transit trip at all, which flatters the mode share for the wrong reason.
    //
    // ROUND 3, 2026-08-25. Two changes of framing.
    //
    // FIRST, THE UNITS. Our walk is 15 minutes a mile (4 mph, Cube's
    // GENERATE cost) and DaySim's is 20 (3 mph, WALK_MINUTES_PER_MILE). The
    // same walk is a THIRD shorter in our minutes than in DaySim's, so
    // comparing the two in minutes understates how much further we walk.
    // In MILES, both ends: ours 0.95 median against DaySim's 0.48. **We walk
    // about twice as far.** Score in miles.
    //
    // SECOND, THE CAP HAS A PRINCIPLED VALUE and it is not 40. DaySim's
    // `WALK_ACCESS_DISTANCE_LIMIT` is 2.0 miles: beyond it DaySim marks the
    // path UNAVAILABLE. Two miles is 30 of our minutes. A path built on a
    // longer access walk is one the consuming model would refuse, so 30 is
    // the largest cap that keeps the skim and the demand model consistent,
    // and it is a tighter statement than "Cube codes 40".
    //
    // The weight is the shape lever and the cap is the ceiling. Round 1 proved
    // the mode weight binds (dropping it moved walk 14.20 -> 20.30), so the
    // walk rows' RUNFACTOR is the knob. It is 2.0, Cube's own value, and the
    // variants below raise it. They are separate mode TABLES because the
    // pathfinder spec exposes no weight override -- `WalkTimeFactor` is inert
    // on this build (I-10) and `SkipModeWeights` is all or nothing.
    swp_mt = swp + "mode_table_w"
    // ROUND 3 IS ANSWERED. md6 / onlyloc unless the tag starts c2, which is
    // am4 / mustlrt -- a SECOND CELL, run because a weight fitted on one cell
    // and applied to all sixty is a guess. `walk` is access plus egress out of
    // our own skim, in our minutes, 15 to the mile.
    //
    //   case      n      median  med walk  p90 walk
    //   base    20547     0.828    14.20     28.13   cap 40, weight 2
    //   mw30    20547     0.847    14.15     26.41   cap 30 alone: nearly free
    //   w3      20547     0.920    12.20     23.69
    //   w4      20547     0.949    11.17     22.77
    //   w6      20547     0.967    10.10     21.82
    //   mw30w4  20547     0.949    11.17     22.77   cap adds nothing at w4
    //   c2base   5507     0.941    19.33     37.47
    //   c2mw30   5441     0.949    18.48     33.47
    //   c2w4c40  5433     0.985    14.69     29.20
    //   c2w4     5327     0.990    14.24     26.71
    //   c2w6     5230     1.034    12.17     24.61   OVERSHOOTS on rail
    //
    // WEIGHT 4 IS THE FITTED VALUE. It moves both cells toward 1.0 and
    // overshoots neither; 6 overshoots `mustlrt` at 1.034 and 3 undershoots.
    // It costs no coverage on `onlyloc` and 1.3% of pairs on `mustlrt`. The
    // CAP at 30 is nearly free on local bus, costs 1.2% on rail, and adds
    // nothing once the weight is right -- mw30w4 equals w4 to three decimals.
    // Its case is the TAIL rather than the median: p90 walk 28.13 to 26.41.
    //
    // WHAT THE WEIGHT CANNOT DO. DaySim walks 0.48 miles at the median and
    // 0.93 at p90, both ends. We walk 0.95 and 1.88 at weight 2, and 0.75 and
    // 1.52 at weight 4 -- better, and still half again as far. Pushing the
    // weight until the walk DISTRIBUTION matches drives the time ratio past
    // 1.0, so this knob cannot meet both targets. The ratio is the one DaySim
    // consumes; the walk it computes for itself.
    // 2026-08-27: LOGITSCALE. Every case carries the CALIBRATED production
    // config (S-37: walk weight 4 via the mode table, access cap 30) so the
    // only thing varying is LogitScale, and `ls_base` reproduces production
    // exactly as the control. A sweep whose baseline is not production
    // measures two changes at once.
    //
    // The question is what this parameter moves, not what value is best.
    // pf_readback surfaced it as THETA=0.1, a platform default nothing set.
    // The class data calls it "used to determine which offsets between stops
    // and end-nodes" -- access-link selection -- but it sits in Parameters()
    // beside InterArrival and a logit scale is a dispersion parameter, and
    // dispersion is the shape of the long-trip onlyloc residual. The two
    // readings predict different things:
    //
    //   ACCESS reading      the walk terms move, the ride terms do not
    //   DISPERSION reading  iwait and ivtt move, and more on long pairs
    //
    // 0.02 is included deliberately: a parameter that moves nothing in EITHER
    // direction is inert on this build, which is a third possible answer and
    // the one I-10 already found once for WalkTimeFactor.
    cases = {
        {"ls_base", {MaxAccessWalk: 30, ModeTable: swp_mt + "4.bin"}},
        {"ls002",   {MaxAccessWalk: 30, ModeTable: swp_mt + "4.bin", LogitScale: 0.02}},
        {"ls05",    {MaxAccessWalk: 30, ModeTable: swp_mt + "4.bin", LogitScale: 0.5}},
        {"ls10",    {MaxAccessWalk: 30, ModeTable: swp_mt + "4.bin", LogitScale: 1.0}}
    }

    report = "PROBE SACSIM sweep pf"
    for i = 1 to cases.length do
        c   = cases[i]
        tag = c[1]
        mtx = swp + "sweep_" + tag + ".mtx"
        out = swp + "refskim_" + tag + ".bin"

        line = RunMacro("SACSIM TNW 5 Core", "sweep " + tag, scen, period,
                        pname, class, mtx, c[2])
        report = report + "\n" + line
        report = report + "\n" + RunMacro("SACSIM Score 2 Cell", pairs, out,
                                          mtx, tag)

        // The extract is the deliverable of a case; the matrix is scratch, and
        // at about 145 MB a case a ten-case sweep would otherwise leave a
        // gigabyte and a half behind.
        DeleteFile(mtx)
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM sweep pf"})

endMacro
