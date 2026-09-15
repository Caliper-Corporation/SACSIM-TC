// ===========================================================================
// DaySim.rsc -- SACSIM23, Cube step 23: the DaySim shell-out
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 1777-1842.
// Args:   converted_model\ARGS_REGISTRY.md, "DaySim.rsc".
//
// There is no `RUN PGM` block here. Step 23 is a run of shell commands, and
// what it does is: build two config files by APPENDING lines to the delivered
// ones, launch `daysim -c <config>` five times on the first feedback
// iteration and once on the others, and shuffle shadow-price files between
// the runs. The order is load-bearing and is reproduced exactly.
//
// WHAT RUNS, AND HOW OFTEN
// -----------------------
//   feedback iteration 1 only, "DaySim Shadow Prices":
//     1  work / school location, with ShouldRunRawConversion=TRUE
//        -> this is the run that converts the raw population files
//     2  save shadow_prices.txt as shadow_prices_0.txt
//     3  four more work / school runs, ShouldRunRawConversion=FALSE,
//        saving shadow_prices_<n>.txt and last-run.wkscloc<n>.<iter>.log
//     4  save shadow_prices.txt and park_and_ride_shadow_prices.txt as
//        their _save copies
//   every feedback iteration, "DaySim Trips":
//     5  the full demand model, with three sampling lines appended
//     6  restore the saved shadow prices IF the sampling rate is 2 or more
//     7  keep this iteration's park-and-ride shadow prices under an
//        iteration-stamped name
//
// So DaySim is launched FIVE times on iteration 1, not four: the deck's
// comment says "run one iteration only" above a `loop spiter=1,4`, and the
// raw-conversion run happens before the loop starts.
//
// THE CONFIG FILES ARE BUILT BY OVERRIDING KEYS, NOT BY APPENDING LINES
// ---------------------------------------------------------------------
// Cube copies a delivered `.properties` file and echoes extra lines onto the
// end of the copy:
//
//     *copy config.sacsim.wkscloc.properties .\config.run1.properties
//     *echo ShouldRunRawConversion=true>>config.run1.properties
//
// **That works only while the appended key is ABSENT from the file, because
// DaySim REJECTS a duplicated key rather than resolving it.** Measured
// 2026-08-18 by appending one that was present:
//
//     Unhandled Exception: System.Exception: Error reading configuration file
//     on line 355. The file contains a duplicate entry for
//     "HouseholdSamplingRateOneInX".
//
// It takes neither the last value nor the first. So Cube's append is safe by
// coincidence -- none of the three keys it appends to the trips config are in
// that file -- and it is not a mechanism to build on. `DaySim Write Config`
// REPLACES a key the source already carries and appends only what is new,
// which is correct for both configs and survives a change to the override
// set. The delivered configs are never edited.
//
// WHY THE RAW CONVERSION MATTERS HERE
// -----------------------------------
// `ShouldRunRawConversion=true` on that first run is what makes DaySim read
// the raw population files -- the parcel file step 3 writes, the household
// and person files, `p_r_Nodes.dat` -- and convert them into the binary form
// every later run reads. So D-08 and S-16 are exercised exactly once per
// model run, by run 1 of feedback iteration 1, and a failure there surfaces
// as a DaySim exception rather than as a bad number.
//
// It also explains how the delivered 2020 run can have worked despite D-08:
// `Engine.InitializeWorkingImports` SKIPS the import when the working file
// already exists and `ShouldRunRawConversion` is false, so a run folder whose
// `working\` was already populated would never re-read the broken file.
//
// THE WORKING DIRECTORY IS PART OF THE CONTRACT
// ---------------------------------------------
// Every path in the delivered configs is RELATIVE: `.\p_r_Nodes.dat`,
// `.\working\shadow_prices.txt`, `..\daysim\coefficients\...`. Cube satisfies
// them by running from its own run folder with a sibling `daysim\` folder, so
// the converted model reproduces that shape rather than rewriting the configs:
//
//     Args.DaySimRunFolder     the current directory for the run. Holds the
//                              configs, the raw files step 3 writes, the
//                              roster, working\, and DaySim's outputs
//     Args.DaySimSupportFolder its SIBLING `daysim` folder. Holds software\,
//                              coefficients\, sacog_taz_indexes.dat and
//                              sacog_roster.combinations.csv
//
// `RunProgram` has no working-directory option, so the launch goes through
// `cmd /c cd /d <dir> && ...`, which is the documented way to reach a DOS
// command from GISDK.
//
// "DaySim Stage Layout" builds that shape: it creates the run folder and its
// `working\` subfolder, and MIRRORS the model's `daysim\` home into
// `Args.DaySimSupportFolder` so the sibling exists. The home itself is staged
// out of the delivery once, by `dataprep\daysim1_stage_engine.py`.
//
// **A copy, not a directory junction.** A junction (`mklink /J`) would avoid
// the mirror, and it is the right tool for a large payload. This one is 11.4
// MB, so the copy costs nothing and avoids three complications: a junction
// confuses backup and archive tools, it needs its target to outlive every run
// pointing at it, and DaySim WRITES `last-run.log` into that folder -- so one
// junction shared by three scenarios would give them one log to fight over,
// where a copy gives each its own. Revisit if the engine folder grows by an
// order of magnitude.
// ===========================================================================

Macro "DaySim" (Args, Result)
    RunMacro("DaySim Stage Layout", Args)
    RunMacro("DaySim Check Layout", Args)

    // Cube line 1785: the roster is copied local because the config names it
    // as `.\sacsim_roster_mat.csv`.
    RunMacro("DaySim Stage Roster", Args)

    // Must precede the first launch: the raw conversion reads it and there is
    // no config key that skips that read.
    RunMacro("DaySim Stage IXXI", Args)

    if Args.Iteration = 1 then RunMacro("DaySim Shadow Prices", Args)
    RunMacro("DaySim Trips", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Build the folder shape the delivered configs assume: a run folder with a
// `working\` subfolder, and a SIBLING `daysim` folder holding the engine.
//
// The engine is mirrored from the model's own `daysim\` home rather than from
// the delivery, so the delivery is read exactly once, by
// `dataprep\daysim1_stage_engine.py`. If the home is missing this fails naming
// it, because launching DaySim against a half-populated folder produces a .NET
// exception in a console window and nothing else.
//
// `CreateDirectory` is a Tier-2 call and the tier check flags it. It is the
// only way to make a folder from GISDK, and the alternative (shelling out to
// `mkdir`) is not an improvement.
// ---------------------------------------------------------------------------
Macro "DaySim Stage Layout" (Args)
    home = Args.DaySimFolder
    sup = Args.DaySimSupportFolder
    run_dir = Args.DaySimRunFolder

    if GetDirectoryInfo(home, "All") = null
        then Throw("DaySim Stage Layout: the model's DaySim home is missing: " +
                   home + ". Run dataprep\\daysim1_stage_engine.py once.")
    if GetFileInfo(home + "\\software\\DaySim.exe") = null
        then Throw("DaySim Stage Layout: no DaySim.exe under " + home +
                   "\\software. Run dataprep\\daysim1_stage_engine.py.")

    for d in {run_dir, run_dir + "\\working"} do
        if GetDirectoryInfo(d, "All") = null then CreateDirectory(d)
        if GetDirectoryInfo(d, "All") = null
            then Throw("DaySim Stage Layout: could not create " + d)
    end

    // Mirror the engine beside the run folder. `xcopy /D` copies only what is
    // newer, so a re-run costs a directory scan rather than 11.4 MB.
    if GetDirectoryInfo(sup, "All") = null then CreateDirectory(sup)
    cmd = "cmd /c xcopy \"" + home + "\" \"" + sup + "\" /E /I /Y /Q /D"
    status = RunProgram(cmd, {{"Display", "Minimized"}})
    if status <> 0
        then Throw("DaySim Stage Layout: mirroring " + home + " to " + sup +
                   " exited with " + String(status))

    if GetFileInfo(Args.DaySimExe) = null
        then Throw("DaySim Stage Layout: the mirror finished but " +
                   Args.DaySimExe + " is not there. Args.DaySimExe must " +
                   "point INTO the support folder, not into the model home.")

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything the delivered configs reference by a relative path. Checked
// before the first launch, because DaySim's own failure for a missing input is
// a .NET exception in a console window that TransCAD does not surface.
// ---------------------------------------------------------------------------
Macro "DaySim Check Layout" (Args)
    run_dir = Args.DaySimRunFolder
    sup_dir = Args.DaySimSupportFolder

    for d in {run_dir, sup_dir, run_dir + "\\working"} do
        if GetDirectoryInfo(d, "All") = null
            then Throw("DaySim: this folder must exist before the run: " + d)
    end

    // The sibling must really be a sibling: the configs say `..\daysim\`.
    //
    // BUILD THE PARENT, DO NOT CONCATENATE `\..\`. This compared
    // `Args.DaySimRunFolder + "\\..\\daysim"` against
    // `Args.DaySimSupportFolder` as raw STRINGS, and the parameter system
    // expands the second with no `..` in it, so the two could never be equal
    // for ANY correct layout. It fired on all fourteen DaySim launches of the
    // completed 2035 run, every time naming two paths that are the same
    // directory. `Lower()` handles a case difference; it does not normalise a
    // path. Corrected 2026-08-23 by the Phase 6 semantic review.
    //
    // A guard that always fires is worse than no guard, because it teaches a
    // reader to stop reading the log. That is the same argument I-29 makes
    // about the per-run log copy, and it was applied inconsistently inside
    // this one file.
    //
    // Checked both ways before landing: it stays silent on the real layout and
    // on a case-different one, and warns when the support folder is genuinely
    // somewhere else.
    parts = ParseString(run_dir, "\\")
    parent = ""
    for i = 1 to parts.length - 1 do
        parent = parent + parts[i] + "\\"
    end
    expected = parent + "daysim"
    if Lower(sup_dir) <> Lower(expected)
        then AppendToLogFile(0, "DaySim: the support folder is " + sup_dir +
                                " where the configs will look in " + expected +
                                ". Every `..\\daysim\\` path in the delivered " +
                                "configs depends on that being the same place.")

    for f in {Args.DaySimExe, Args.DaySimConfigWksLoc, Args.DaySimConfigTrips,
              Args.SkimRoster, Args.RosterCombinations, Args.TAZIndexes,
              Args.RawParcelPNR, Args.PNRNodes} do
        if GetFileInfo(f) = null
            then Throw("DaySim: required input not found: " + f)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 1787-1813. Work and school location choice, run repeatedly to
// converge the job and school shadow prices, on the FULL population.
// ---------------------------------------------------------------------------
Macro "DaySim Shadow Prices" (Args)
    run_dir = Args.DaySimRunFolder
    config = run_dir + "\\config.run1.properties"
    sp = Args.ShadowPrices
    pnr_sp = Args.PNRShadowPrices

    // Cube lines 1789-1793: seed from the delivered start file if there is
    // one, and otherwise DELETE the shadow prices so DaySim starts cold. The
    // delete is not housekeeping -- a stale file would seed the run.
    if GetFileInfo(Args.ShadowPricesStart) <> null
        then CopyFile(Args.ShadowPricesStart, sp)
        else if GetFileInfo(sp) <> null then DeleteFile(sp)

    // Cube line 638, at the top of the feedback loop: iteration 1 clears the
    // park-and-ride shadow prices too.
    if GetFileInfo(pnr_sp) <> null then DeleteFile(pnr_sp)

    // The sampling rate is appended to the work/school-location config TOO,
    // which Cube does not do -- it appends the sampling keys only to the trips
    // config, and the delivered wkscloc config carries its own
    // `HouseholdSamplingRateOneInX=1`.
    //
    // At the DEFAULT rate of 1 this is a no-op: the appended line is identical
    // to the delivered one, so the run is unchanged. It exists because five of
    // the six DaySim runs on iteration 1 are wkscloc runs, so a sample that
    // reached only the trips run would barely shorten a pipeline test. U-15.
    fb = RunMacro("Feedback Iteration Params", Args)
    sample = RunMacro("DaySim Raw Paths", Args) +
             {"HouseholdSamplingRateOneInX=" + String(fb.SampleRate),
              "HouseholdSamplingStartWithY=" + String(fb.SampleStart)}

    // Run 1 of 5. This is the one that converts the raw population files.
    RunMacro("DaySim Write Config", Args, Args.DaySimConfigWksLoc, config,
             {"ShouldRunRawConversion=true"} + sample)
    RunMacro("DaySim Launch", Args, config, "wkscloc0")
    CopyFile(sp, Args.ShadowPricesIter0)

    // Runs 2 to 5, on the converted files.
    RunMacro("DaySim Write Config", Args, Args.DaySimConfigWksLoc, config,
             {"ShouldRunRawConversion=false"} + sample)
    for spiter = 1 to Args.ShadowPriceIters do
        RunMacro("DaySim Launch", Args, config, "wkscloc" + String(spiter))
        CopyFile(sp, Args.("ShadowPricesIter" + String(spiter)))
    end

    CopyFile(sp, Args.ShadowPricesSave)
    CopyFile(pnr_sp, Args.PNRShadowPricesSave)

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 1823-1839. The full demand model on this iteration's household
// sample.
//
// Three values are appended, and all three come from the feedback loop's own
// per-iteration parameters (Cube lines 629-648):
//
//     HouseholdSamplingRateOneInX   iter.s      1 on every iteration
//     HouseholdSamplingStartWithY   iter.m      1 on every iteration
//     ParkAndRideShadowPriceStepSize  iter.pnrss  1, then 2/(i+1)
// ---------------------------------------------------------------------------
Macro "DaySim Trips" (Args)
    run_dir = Args.DaySimRunFolder
    config = run_dir + "\\config.run2.properties"
    fb = RunMacro("Feedback Iteration Params", Args)

    RunMacro("DaySim Write Config", Args, Args.DaySimConfigTrips, config,
             RunMacro("DaySim Raw Paths", Args) +
             {"HouseholdSamplingRateOneInX=" + String(fb.SampleRate),
              "HouseholdSamplingStartWithY=" + String(fb.SampleStart),
              "ParkAndRideShadowPriceStepSize=" + String(fb.PNRStepSize)})
    RunMacro("DaySim Launch", Args, config, "trips")

    // I-15. `iter.s` is 1 on every iteration of the delivered deck, so this
    // restore never fires. Carried because the branch is the deck's, and a
    // scenario that sampled below 100% would need it.
    if fb.SampleRate >= 2 then do
        CopyFile(Args.ShadowPricesSave, Args.ShadowPrices)
        AppendToLogFile(0, "DaySim Trips: restored the saved shadow prices, " +
                           "sampling rate " + String(fb.SampleRate))
    end

    // Cube line 1839: keep this iteration's park-and-ride shadow prices.
    CopyFile(Args.PNRShadowPrices,
             run_dir + "\\park_and_ride_shadow_prices" + String(Args.Iteration) + ".txt")

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Copy a delivered config and append the overriding lines, which is Cube's
// `*copy` plus `*echo >>`. The delivered file is never modified.
//
// **DaySim REJECTS a duplicated key. It does not take the last value, or the
// first.** Measured 2026-08-18 by doing it:
//
//     Unhandled Exception: System.Exception: Error reading configuration file
//     on line 355. The file contains a duplicate entry for
//     "HouseholdSamplingRateOneInX". Please ensure that there are no duplicate
//     entries inside of the configuration file.
//        at DaySim.Framework.Core.ConfigurationManagerRSG.Deserialize(...)
//
// So an override CANNOT be a second line appended after the first. Two
// earlier versions of this comment claimed otherwise, in opposite directions,
// and both were wrong.
//
// Why Cube's `*echo >>` gets away with appending: it appends only keys the
// target config does not already contain. `config.sacsim.trips.properties`
// carries none of the three keys the deck appends to it. That is not a
// property anyone chose, it is a coincidence of which keys are in which file,
// and it stops being true the moment a new override is added --
// `config.sacsim.wkscloc.properties` DOES carry
// `HouseholdSamplingRateOneInX` and `HouseholdSamplingStartWithY` at lines
// 350-351, and appending to it is what produced the exception above.
//
// This macro therefore REPLACES a key in place where the source already has
// it and appends only what is genuinely new. That is correct for both files
// and stays correct when the override set changes, which the append-only form
// did not.
// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// The three raw population paths, overridden to where the converted model
// actually puts them.
//
// The delivered configs name them with the CATALOG YEAR PREFIX and expect
// them beside the run folder: `.5_raw_parcel_pnr.txt`,
// `.5_raw_household.txt`, `.5_raw_person.txt`. That is Cube's `?`
// convention, and the converted model drops the prefix on purpose -- the year
// is `Args.ScenarioYear` and every file is addressed through `Args`, so
// reproducing `?` would mean string surgery on filenames model-wide.
//
// So the PATHS are overridden rather than the files renamed, which is what
// the config-override mechanism is for and is the same thing already done for
// `ShouldRunRawConversion` and the sampling keys. Absolute paths replace the
// relative ones; DaySim runs with the run folder as its working directory, so
// either resolves and absolute cannot be confused by it.
//
// `Args.RawPersons` exists only for this. No converted step reads the person
// file -- DaySim is its only consumer -- so it had no registry entry until
// the first real DaySim run asked for it by name.
// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// Stage the skim roster into the run folder, repointing every skim file at
// the SkimFolder.
//
// The roster's `name` column carries a bare filename plus an HDF5 group and
// dataset -- `skim.auto.h07.2.omx/data/datih07_2` -- and DaySim resolves that
// filename against the RUN FOLDER. Cube satisfies it by writing the .omx
// files into the run folder itself; the converted model keeps skims in
// `Args.SkimFolder`, so a straight copy of the roster sends DaySim looking in
// the wrong directory:
//
//     System.IO.FileNotFoundException: The skim file
//     ...daysim_run\skim.auto.ev2.1.omx could not be found.
//
// There is no config key for a skim base directory -- every `*Path` key in
// the delivered configs names a single file -- so the roster is the only
// place this can be fixed. Each filename is made ABSOLUTE on the way in. The
// DELIVERED roster is not modified; the rewrite lands on the run folder's
// copy, which is a run output.
//
// `null` in that column is a real value (a blend entry with no file) and
// passes through untouched, as does the header.
// ---------------------------------------------------------------------------
Macro "DaySim Stage Roster" (Args)
    src = Args.SkimRoster
    dst = Args.DaySimRunFolder + "\\sacsim_roster_mat.csv"
    skims = Args.SkimFolder + "\\"

    if GetFileInfo(src) = null
        then Throw("DaySim Stage Roster: the skim roster is missing: " + src)
    if GetFileInfo(dst) <> null then DeleteFile(dst)

    in_fh = OpenFile(src, "r")
    out_fh = OpenFile(dst, "w")
    n_repointed = 0
    while not FileAtEOF(in_fh) do
        line = ReadLine(in_fh)
        parts = ParseString(line, ",")
        // Column 9 is `name`. The header and any short line copy verbatim.
        if parts.length >= 9 and Position(parts[9], ".omx/") > 0 then do
            parts[9] = skims + parts[9]
            n_repointed = n_repointed + 1
            out = parts[1]
            for k = 2 to parts.length do
                out = out + "," + parts[k]
            end
            WriteLine(out_fh, out)
        end
        else WriteLine(out_fh, line)
    end
    CloseFile(in_fh)
    CloseFile(out_fh)

    if n_repointed = 0
        then Throw("DaySim Stage Roster: no roster row named a .omx file, so " +
                   "nothing was repointed. The roster format has changed.")
    AppendToLogFile(0, "DaySim Stage Roster: repointed " +
                       String(n_repointed) + " rows at " + skims)
    Return(1)
endMacro


Macro "DaySim Raw Paths" (Args)
    for f in {Args.RawParcelPNR, Args.RawHouseholds, Args.RawPersons} do
        if f = null
            then Throw("DaySim Raw Paths: one of RawParcelPNR, RawHouseholds " +
                       "or RawPersons is not declared in the .parameters, so " +
                       "the override would name no file.")
    end
    Return({"RawParcelPath=" + Args.RawParcelPNR,
            "RawHouseholdPath=" + Args.RawHouseholds,
            "RawPersonPath=" + Args.RawPersons})
endMacro


Macro "DaySim Write Config" (Args, src, dst, extra)
    if GetFileInfo(src) = null
        then Throw("DaySim Write Config: source config not found: " + src)
    if GetFileInfo(dst) <> null then DeleteFile(dst)

    // Split each override into its key and its whole line, so a key already
    // in the source can be REPLACED in place instead of duplicated.
    keys = null
    for line in extra do
        pos_eq = Position(line, "=")
        if pos_eq = 0
            then Throw("DaySim Write Config: override '" + line + "' has no " +
                       "'=' and so names no key.")
        keys = keys + {Left(line, pos_eq - 1)}
    end

    used = null
    for k = 1 to keys.length do
        used = used + {0}
    end

    in_fh = OpenFile(src, "r")
    out_fh = OpenFile(dst, "w")
    while not FileAtEOF(in_fh) do
        line = ReadLine(in_fh)
        pos_eq = Position(line, "=")
        hit = 0
        if pos_eq > 0 then do
            key = Left(line, pos_eq - 1)
            hit = ArrayPosition(keys, {key}, )
        end
        if hit > 0 then do
            WriteLine(out_fh, extra[hit])
            used[hit] = 1
        end
        else WriteLine(out_fh, line)
    end
    CloseFile(in_fh)

    // Anything the source did not already carry is appended.
    for k = 1 to keys.length do
        if used[k] = 0 then WriteLine(out_fh, extra[k])
    end
    CloseFile(out_fh)

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One DaySim run. Waits for it, checks the exit code, and keeps the log.
//
// `RunProgram` has no working-directory option and every path in the config is
// relative, so the launch goes through `cmd /c cd /d`. Standard output and
// standard error are captured per run, because DaySim reports a bad input as a
// .NET exception on the console and nothing else would record it.
// ---------------------------------------------------------------------------
Macro "DaySim Launch" (Args, config, tag)
    run_dir = Args.DaySimRunFolder
    stamp = tag + "." + String(Args.Iteration)
    out_log = run_dir + "\\daysim." + stamp + ".out.txt"
    err_log = run_dir + "\\daysim." + stamp + ".err.txt"

    cmd = "cmd /c cd /d \"" + run_dir + "\" && \"" + Args.DaySimExe +
          "\" -c \"" + config + "\""

    AppendToLogFile(0, "DaySim: launching " + stamp)
    status = RunProgram(cmd, {{"Display", "Minimized"},
                              {"Output", out_log},
                              {"Error", err_log}})

    // RunProgram returns the program's exit code, or a Windows error code if
    // the launch itself failed. 2 is "not found", which on this call means
    // either the executable or one of its DLLs.
    if status <> 0
        then Throw("DaySim: the " + stamp + " run exited with " + String(status) +
                   ". Read " + err_log + " and " + out_log + ". A status of 2 " +
                   "means the executable or one of its DLLs was not found.")

    // Cube keeps the engine's own log per run (line 1807), by copying
    // `last-run.log` to a per-run name because the engine overwrites it.
    //
    // **THIS BRANCH NEVER FIRES ON THE DELIVERED ENGINE, AND IT DOES NOT NEED
    // TO.** I-29: the DaySim build in the delivery writes
    // `run_<yyyy-mm-dd>_<HH>h<MM>m.log` into the RUN FOLDER, already
    // timestamped per invocation, and never writes `last-run.log` at all. So
    // Cube's archival intent is satisfied natively and the copy is redundant.
    //
    // Kept rather than deleted, and the message now says "expected" rather
    // than reading like a failure -- a warning that fires on every one of six
    // invocations of a healthy run is noise that teaches a reader to ignore
    // the log.
    if GetFileInfo(Args.DaySimLog) <> null
        then CopyFile(Args.DaySimLog, run_dir + "\\last-run." + stamp + ".log")
        else AppendToLogFile(0, "DaySim: " + stamp + " wrote no last-run.log, " +
                             "which is expected -- this engine timestamps its " +
                             "own log per run in the run folder (I-29)")

    Return(1)
endMacro




// ---------------------------------------------------------------------------
// The IX/XI worker fractions, which DaySim will not start without.
//
// `RawConverter.ImportIxxi()` is called UNCONDITIONALLY from
// `RawConverter.Run()` -- there is no config key that skips it -- so a missing
// `worker_ixxifractions.dat` is a `FileNotFoundException` before any choice
// model runs. It is named by the delivered configs as `IxxiPath`, relative to
// the run folder.
//
// TWO WAYS IT CAN GET THERE, AND THE LOG SAYS WHICH
//
//   COMPUTED   `ExternalModel.rsc` step 19 writes it into the run folder,
//              from that scenario's `ixxi.dbf`.
//   STAGED     copied from the scenario input tree. 2020 only, and it is
//              2020's OWN recovered step-19 output. S-27.
//
// **WHICH ONE RAN IS LOGGED, EVERY TIME.** A staged file and a computed file
// are the same eleven characters on disk and mean entirely different things:
// one is this scenario's own arithmetic, the other is a recovered input. A run
// whose provenance is not in the log is a run whose results cannot be
// attributed later.
//
// SUPERSEDED 2026-09-15: S-21 closed on real data, so nothing is staged for
// 2020 any longer and this precedence question does not arise in practice.
// Kept below as the record of why the reversal was necessary while the
// borrow stood.
//
// **THE STAGED FILE WINS, AND THAT PRECEDENCE WAS REVERSED ON 2026-08-24.**
// It used to be the other way round, on the reasoning that a scenario able to
// compute its own fractions should use them. S-21 made that reasoning wrong.
// 2020 now has an `ixxi.dbf` -- BORROWED FROM 2035 -- so step 19 can compute
// a fractions file for it, and that file would be derived from 2035's gateway
// volumes. The staged file is 2020's own, verified against SACOG's production
// run on 2,105 of 2,105 zones. Letting the computed file win would have
// replaced proven data with an approximation, and the log would have said
// "COMPUTED", which is the correct message on 2035 and 2050 and so reads as
// normal.
//
// The rule that survives both cases: **a staged file is only ever present
// when it has been PROVED to be that scenario's own** -- `daysim2_recover_ixxi.py`
// refuses to stage anything that fails the check -- so it is always the
// better of the two. Nothing is staged for 2035 or 2050, so nothing changes
// there.
//
// WHY THE STAGED FILE IS NOT A BORROW. It is not 2035's data standing in for
// 2020's. It is 2020's OWN step-19 output, recovered from the delivery and
// verified against SACOG's own 2020 production run: the run's
// `_household.tsv` stamps each household with the `ix` fraction DaySim was
// handed, and that value matches the staged file on 2,105 of 2,105 zones, to
// the digit. `dataprep\daysim2_recover_ixxi.py` re-proves it on every
// invocation and refuses to stage anything if the match fails. S-27.
// ---------------------------------------------------------------------------
Macro "DaySim Stage IXXI" (Args)
    target = Args.WorkerIXXIFractions
    staged = Args.InputWorkerIXXIFractions

    if staged <> null and GetFileInfo(staged) <> null then do
        // Whether it is REPLACING a computed file is the part worth logging.
        // Nothing stages anything for 2020 any longer (S-21 CLOSED,
        // 2026-09-15: real `ixxi.dbf` delivered, step 19 computes this file
        // for 2020 the same as every other scenario), so this branch should
        // not fire at all unless a scenario input tree stages one by hand.
        overrode = (GetFileInfo(target) <> null)
        CopyFile(staged, target)
        if GetFileInfo(target) = null
            then Throw("DaySim Stage IXXI: the staged ixxi fractions did not " +
                       "copy to " + target)
        AppendToLogFile(0, "DaySim: ixxi fractions STAGED from the scenario " +
                        "input tree" +
                        (if overrode then ", REPLACING the file the External " +
                                          "Model step computed from a BORROWED " +
                                          "gateway table (S-21)"
                                     else "") +
                        ". Source " + staged + " -- see S-27 for the evidence " +
                        "that it is this scenario's own file")
        Return("staged")
    end

    if GetFileInfo(target) <> null then do
        AppendToLogFile(0, "DaySim: ixxi fractions COMPUTED by the External " +
                        "Model step -- " + target)
        Return("computed")
    end

    Throw("DaySim Stage IXXI: no ixxi worker fractions at " + target +
          ", and none staged at " +
          (if staged = null then "(no Args entry)" else staged) +
          ".\n\nDaySim's RawConverter.ImportIxxi is called unconditionally " +
          "and will throw FileNotFoundException without this file. It is " +
          "normally written by the External Model step, which needs this " +
          "scenario's ixxi.dbf. If the External Model step ran and this is " +
          "still missing, look there first.")
endMacro
