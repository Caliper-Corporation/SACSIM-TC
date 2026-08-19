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
    cases = {
        {"mw20",   {MaxAccessWalk: 20}},
        {"mw10",   {MaxAccessWalk: 10}},
        {"mw05",   {MaxAccessWalk: 5}},
        {"comb01", {CombinationFactor: 0.1}},
        {"comb05", {CombinationFactor: 0.5}},
        {"noiw",   {SkipInitialWaitOverride: 1}}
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
