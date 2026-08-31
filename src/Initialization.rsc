// ===========================================================================
// Initialization.rsc -- SACSIM23, Cube steps 0 through 7
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 100-620.
// Block map: converted_model\analysis\BLOCK_MAP.md, "Initialization.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "Initialization.rsc".
//
// ALL EIGHT BLOCKS, in the order the flowchart node runs them
// -----------------------------------------------------------
//   step 0  Calculate toll segment length     "Init Toll Segment Length"
//   step 1  Initialize network                "Init Network Fields"
//                                             "Init Highway Networks"
//   step 2  Initialize MSA vehicle matrices   "Init MSA Matrices"
//   step 3  Prepare park-and-ride data        "Init Park And Ride Data"
//   step 4  Highway distance skim             "Init Distance Skim"
//   step 5  Get zones from network            "Init Zone IDs" (helper, folded in)
//   step 6  Compile zonal housing             "Init Zonal Households"
//   step 7  Compile zonal employment          "Init Zonal Employment"
//
// THE SIX LEGACY CALLS, AND WHY THEY ARE HERE
// --------------------------------------------
// `tier_check.py` reports `contains_legacy` on this file, deliberately:
// three `OpenFile`
// (writing the three step-3 text files, which have no Tier-1 writer -- a
// `Table.Export` cannot append to a copied file, and cannot write a
// space-delimited file with no header), and two `CreateDirectory` (making
// the output tree in "Init Check Folders" and the route-system folder in
// "Init Copy Transit", which is the only way to make a folder from GISDK).
// Everything else is Tier 1, and the legacy surface stops at the open:
// `OpenTable`'s view is handed straight to the Table class.
//
// READING THE DELIVERED DaySim POPULATION FILES
// ---------------------------------------------
// `?_raw_parcel` and `?_raw_household` are delimited text with a header row,
// staged under the names DaySim's own config expects. The Table class does
// not open a `.txt` by inference, so one legacy call opens the view and the
// Table class does everything after that:
//
//     vw = OpenTable(name, "CSV", {file, null}, {{"Delimiter", ","}})
//     tbl = CreateObject("Table", {View: vw})
//
// The table TYPE decides the parse, not the extension, so "CSV" reads a
// `.txt` and a `.dat` alike. Verified live 2026-08-16 against copies of all
// four delivered shapes: the header row supplies the field names, types are
// inferred (`parcelid` comes back Integer), and TransCAD writes a `.DCC`
// dictionary beside the data file the first time it opens it. That last
// point is why these steps read from the SCENARIO INPUT tree and write only
// into the output tree: the `.DCC` is the one thing they leave behind, and
// it is a dictionary rather than data.
//
// THE TWO PARCEL SCHEMAS ARE NOT THE SAME SCHEMA
// -----------------------------------------------
// The 2035 and 2050 parcel files carry 102 columns beginning at `parcelid`.
// The delivered 2020 file carries 104: a leading row-number column `ID`, and
// a trailing `Geocoding Precision`. Cube's step 3 reads field 1 as the
// parcel id (`pno = max(pno, dbi.1.nfield[1])`) and writes its appended rows
// against the 102-column layout, so running it on the 2020 file as coded
// would take a row number for a parcel id and misalign every appended value.
// Everything here reads and writes BY FIELD NAME. S-16.
//
// (The `raw_parcel_pnr.dat` and `p_r_Nodes.dat` that ship in the 2035
// delivery are NOT references for this step's output. Both are earlier
// vintages: the parcel file has 78 columns and 49,283 rows against the
// current 102 and 830,281, and its sixth column is a census block id where
// the current schema has `lutype_p`; the node file has 46 lots keyed by
// network node id where the current script writes 76 keyed by record number.
// Checked 2026-08-16, and the current `config.sacsim.trips.properties` names
// neither of them.)
//
// DEFECTS REPRODUCED DELIBERATELY, AND SUBSTITUTIONS MADE
// -------------------------------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   I-11  `AllLaneToll` is hard-coded 0 in the deck, so the branch that
//         replaces a toll segment's length with its general-purpose twin
//         never fires. Carried as Args.AllLaneToll, defaulting to 0.
//   I-12  tolls.csv codes ZERO in every reversible-lane column (R_AM, R_PM,
//         S_AM, S_PM) on all 711 rows of both delivered scenarios, so the
//         reversible-lane arithmetic is inert. The auxiliary-lane columns
//         (A_AM, A_PM) ARE coded and do fire. Measured 2026-08-16.
//   I-13  TOLL_S3 / MINTOLL_S3 / MAXTOLL_S3 are zero on every row: HOV3 is
//         never charged on a priced segment. Carried as coded.
//   S-14  Cube's intrazonal distance is `lowest(1,1,0.005,10000)*0.5`, which
//         ignores neighbour distances below 0.005 miles.
//         `Distribution.Intrazonal` has no minimum-value option, so our
//         diagonal is the nearest neighbour halved with no floor.
//   S-15  Cube excludes links from the distance skim with EXCLUDEGRP, which
//         acts per DIRECTION; TransCAD's link disable acts on the whole
//         link. Reproduced with a directional prohibitive impedance instead
//         (see "Init Network Fields"), which is exact. 99 / 57 / 46 links
//         in 2020 / 2035 / 2050 qualify in one direction only, so a whole
//         link disable would NOT have been exact.
//
// TWO THINGS THE SOURCE DOES THAT DO NOT SURVIVE AS CODE
// ------------------------------------------------------
//   Cube writes NINE networks, vo.<per>.net, that differ only in the
//   per-period link attributes. This file writes ONE working `.dbd` with
//   per-period FIELDS and builds nine `.net` from it. Same numbers, and it
//   is what lets the later steps write nine periods of loaded volume onto
//   one layer. Recorded in UPGRADES.md.
//
//   `v_1 = 0` and `vt_1 = 0` at Cube lines 185-186 initialise the assignment
//   program's own volume and time work arrays on the output network. They
//   are not link attributes and have no TransCAD analogue at build time;
//   the converted assignment step owns its own accumulators.
//
// THE FIELD NAMES WITH SPACES
// ---------------------------
// `ImportTPPlus` names every Cube attribute `AB <NAME>` / `BA <NAME>`.
// `Network.Create` cannot resolve a field name containing a space -- it
// fails with "Cannot create column X, field name X not found in view" even
// though the Table class reads it happily. "Init Base Fields" copies every
// column the rest of this file needs to a space-free twin, once.
// Note also that the import creates its own `AB_Speed` / `AB_Capacity`
// columns and leaves them EMPTY. They are not Cube data. Cube's values are
// in `AB SPEED` and `AB DISTANCE`.
// ===========================================================================

Macro "Initialization" (Args, Result)
    RunMacro("Init Check Folders", Args)
    RunMacro("Init Stamp Parameters", Args)
    RunMacro("Init Copy Network", Args)
    RunMacro("Init Copy Transit", Args)
    RunMacro("Init Base Fields", Args)
    RunMacro("Init Toll Segment Length", Args)
    RunMacro("Init Network Fields", Args)
    RunMacro("Init Highway Networks", Args)
    RunMacro("Init MSA Matrices", Args)
    RunMacro("Init Park And Ride Data", Args)
    RunMacro("Init Distance Skim", Args)
    RunMacro("Init Zonal Households", Args)
    RunMacro("Init Zonal Employment", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The output tree must exist before anything writes into it. The model
// framework does not create it, and a write into a missing folder fails far
// from its cause.
//
// This MAKES the tree rather than demanding it, and the difference matters
// for a reason outside the model: the whole output tree is gitignored,
// because it is run output and holds large binaries. So a fresh clone has no
// output folders at all, and a version that only checked would fail every
// first run with an error whose fix is `mkdir`. The house pattern agrees --
// in the standard three-tier model it is the run-start step that builds the
// output subtree, exactly here.
//
// `CreateDirectory` is a Tier-2 call and the tier check flags it. It is the
// only way to make a folder from GISDK; the alternative is shelling out to
// `mkdir`, which is not an improvement. It is one of the five legacy calls
// this file's header names.
//
// The parent is created before its children, which is why the list is in
// that order and not sorted.
// ---------------------------------------------------------------------------
Macro "Init Check Folders" (Args)
    // `DaySimRunFolder` is in this list because THIS STEP WRITES INTO IT:
    // step 3 puts `raw_parcel_pnr.txt`, `p_r_Nodes.dat` and `p_r_lookup.dat`
    // there, long before the DaySim step runs and creates the rest of the
    // DaySim layout.
    //
    // It was missing until 2026-08-19 and nothing caught it, because every
    // scenario that had been run already had the folder left over from an
    // earlier DaySim attempt. The first run of a CLEAN scenario -- 2020 --
    // failed in step 3 with a bare "SetView returned an error", which names
    // neither the folder nor the file. U-14 is the upgrade that says the
    // run-start step MAKES the output tree; this is that list being one entry
    // short of the tree the run actually uses.
    // `output\transit\rts` holds the working route system (Args.Routes), and
    // BOTH levels are listed because `CreateDirectory` does not create
    // intermediate directories -- asking for the child alone fails with
    // "Cannot create directory" and names the child, not the missing parent.
    //
    // Neither level appeared here until 2026-08-31, and the reason it never
    // failed is the reason a deployment test exists: on a tree where dataprep
    // has run, `output\transit\skims` already exists, so `output\transit`
    // does too and the child could always be created. A FRESH UNZIP has
    // neither, and `Init Copy Transit` was the first step to fall over. The
    // model was depending on a directory nothing in the model had made.
    folders = {Args.OutputFolder, Args.NetworkFolder, Args.SkimFolder,
               Args.DemandFolder, Args.SummaryFolder, Args.DaySimRunFolder,
               Args.OutputFolder + "\\transit",
               Args.OutputFolder + "\\transit\\rts"}
    for f in folders do
        if GetDirectoryInfo(f, "All") = null then do
            CreateDirectory(f)
            if GetDirectoryInfo(f, "All") = null
                then Throw("Initialization: could not create the output " +
                           "folder " + f + ". Check that " +
                           Args.ScenarioFolder + " exists and is writable.")
        end
    end
    Return(1)
endMacro



// ---------------------------------------------------------------------------
// THE ESTIMATED-PARAMETER STAMP.
//
// `Args.ParametersFolder` holds the tier that must not vary by scenario:
// friction factors fitted on a 2000 survey, the airport mode-choice
// coefficients, the observed time-of-day shares, the transit path weights and
// the wait curves. They live under `%Base Folder%` and not under a scenario
// precisely so that two scenarios cannot disagree about a relationship
// neither is entitled to change. If they could, the model would stop
// measuring the policy and start measuring the analyst.
//
// Storing them once is the weak half of that guarantee. This is the other
// half: every run records WHICH set it used, in its own `_summaries` folder,
// beside the numbers that set produced. So a result can always answer the
// question "what coefficients made this", without anyone having to trust
// that nothing was touched between two runs.
//
// It stamps NAME, SIZE IN BYTES and MODIFIED TIME, and not a hash, and the
// limit is stated rather than hidden: an edit that preserves both the byte
// count and the timestamp would pass. Nothing in GISDK computes a digest, and
// shelling out to a Windows binary to get one would break the standing rule
// that this model runs on GISDK and DaySim alone. Size plus mtime catches
// every edit that happens by accident, which is the failure this is for --
// D-40 was a stale file read silently for ten days, and this line in the
// summary is what would have shown it on day one.
//
// GetFileInfo returns NINE positional items on TransCAD 10.0 build 40755,
// measured 2026-08-26: [1] name, [2] "file", [3] permissions, [4] hidden,
// [5] system, [6] size as a double, [7] date as a string, [8] time as a
// string, [9] the modified time as a DateTime. The published description
// says eight.
//
// A MISSING file here is fatal, not a warning. Every one of these is read
// either by a model step or by the dataprep that builds a scenario table
// from it, and a model that runs without its coefficients is worse than one
// that stops.
// ---------------------------------------------------------------------------
Macro "Init Stamp Parameters" (Args)
    files = {{"FrictionFactors",  Args.FrictionFactors},
             {"TODFactors",       Args.TODFactors},
             {"AirportSurvey",    Args.AirportSurvey},
             {"AirportMCCoef",    Args.AirportMCCoef},
             {"PTSystem",         Args.PTSystem},
             {"PTFactorAll",      Args.PTFactorAll},
             {"PTFactorOnlyLoc",  Args.PTFactorOnlyLoc},
             {"PTFactorMustRail", Args.PTFactorMustRail},
             {"PTFactorMustComm", Args.PTFactorMustComm}}

    missing = null
    for f in files do
        if f[2] = null or GetFileInfo(f[2]) = null then missing = missing + {f}
    end
    if missing <> null then do
        msg = "Initialization: the estimated-parameter tier is incomplete. " +
              "These are model-level files under " + Args.ParametersFolder +
              " and are staged by dataprep/tables1_stage_inputs.py and " +
              "dataprep/airport1_coefficients.py:"
        for m in missing do
            msg = msg + "  " + m[1] + " -> " +
                  (if m[2] = null then "(the Args entry is null)" else m[2])
        end
        Throw(msg)
    end

    // Forward slash on purpose: Windows and GISDK both accept it, and it
    // keeps this file free of a backslash escape that has to survive every
    // tool that reads the source.
    out = Args.SummaryFolder + "/parameter_stamp.txt"
    fp = OpenFile(out, "w")
    WriteLine(fp, "ESTIMATED PARAMETERS USED BY THIS RUN")
    WriteLine(fp, "scenario   : " + String(Args.ScenarioYear) + "  " +
                  Args.ScenarioFolder)
    WriteLine(fp, "iteration  : " + String(Args.Iteration))
    WriteLine(fp, "folder     : " + Args.ParametersFolder)
    WriteLine(fp, "")
    WriteLine(fp, "Size and modified time, not a digest -- see the comment " +
                  "above Init Stamp Parameters for why, and for what that " +
                  "does not catch.")
    WriteLine(fp, "")
    WriteLine(fp, "Args name | bytes | modified | file")
    for f in files do
        info = GetFileInfo(f[2])
        // Tab separated rather than column aligned, so the stamp can be
        // diffed between two runs and read by a script without parsing
        // whitespace. GISDK has no string-length primitive that is safe to
        // reach through dot notation -- `name.length` compiles as a VIEW
        // FIELD reference and fails at run time with "cannot find view".
        WriteLine(fp, f[1] + " | " + String(r2i(info[6])) + " | " +
                      FormatDateTime(info[9], "yyyy-MM-dd HH:mm:ss") +
                      " | " + info[1])
    end
    CloseFile(fp)

    AppendToLogFile(0, "Init Stamp Parameters: " + String(files.length) +
                       " estimated-parameter files stamped into " + out)
    Return(1)
endMacro

// ---------------------------------------------------------------------------
// The scenario input tree is never written during a run, so every step works
// on a copy. This is the copy.
// ---------------------------------------------------------------------------
Macro "Init Copy Network" (Args)
    CopyDatabase(Args.InputLinks, Args.Links)
    if GetFileInfo(Args.Links) = null
        then Throw("Initialization: the working network was not written: " + Args.Links)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The transit supply's own copy, for the same reason and with one extra step.
//
// `TransitSkimming` rewrites the per-period transit link times on every
// feedback iteration, which is a mutation, so the geography it writes has to
// be an output copy. The route system rides on that geography, so it has to
// move with it.
//
// THREE THINGS MAKE THIS MORE THAN A `CopyDatabase`.
//
// 1. **An `.rts` is a POINTER FILE with a large companion family.** Route
//    geometry lives in `<rs>.rtg`, stops in `<rs>.st1`, and the route, stop
//    and physical-stop tables in `<rs>R.*`, `<rs>S.*`, `<rs>C.*` and `<rs>L.*`
//    with their own index companions. A partial copy opens and then fails with
//    "AddRouteSystemLayer returned an error", or silently loses attributes. So
//    the whole SOURCE DIRECTORY is copied rather than a name list: the route
//    system is the only thing in it, and a directory copy cannot miss a
//    companion a name list has not heard of.
//
// 2. **The copy must not overwrite one companion in place.** Writing over a
//    single companion corrupts a route system even when the replacement is
//    byte-compatible, so the destination is CLEARED first and written whole.
//
// 3. **The copy still points at the INPUT geography until it is re-pointed.**
//    `ModifyRouteSystem` with `Geography` rewrites the stored line-layer
//    reference in place, preserving routes and stops. Its precondition holds
//    here by construction: `CopyDatabase` preserves link ids, and a route is
//    stored as an ordered sequence of them.
//
// Without step 3 the run silently writes its congested link times into the
// output geography and then skims the INPUT one, because an `.rts` whose
// stored path still resolves uses it. Nothing errors, and the skim comes back
// uncongested on every iteration.
// ---------------------------------------------------------------------------
Macro "Init Copy Transit" (Args)
    if GetFileInfo(Args.InputTransitGeo) = null
        then Throw("Init Copy Transit: no transit geography at " +
                   Args.InputTransitGeo + ". It is built by dataprep " +
                   "geo1_topology.rsc and geo2_build.rsc.")
    if GetFileInfo(Args.InputRoutes) = null
        then Throw("Init Copy Transit: no route system at " + Args.InputRoutes +
                   ". It is built by dataprep rts0..rts4.")

    CopyDatabase(Args.InputTransitGeo, Args.TransitGeo)
    if GetFileInfo(Args.TransitGeo) = null
        then Throw("Init Copy Transit: the working transit geography was not " +
                   "written: " + Args.TransitGeo)

    src_parts = SplitPath(Args.InputRoutes)
    dst_parts = SplitPath(Args.Routes)
    src_dir = src_parts[1] + src_parts[2]
    dst_dir = dst_parts[1] + dst_parts[2]

    // Clear and recreate, so a re-run cannot leave a companion from an
    // earlier build sitting beside a newer one.
    if GetDirectoryInfo(dst_dir, "All") <> null then do
        old = GetDirectoryInfo(dst_dir + "*.*", "File")
        for f in old do
            DeleteFile(dst_dir + f[1])
        end
    end
    else CreateDirectory(dst_dir)

    files = GetDirectoryInfo(src_dir + "*.*", "File")
    if files = null
        then Throw("Init Copy Transit: the route-system folder " + src_dir +
                   " is empty.")
    n = 0
    for f in files do
        CopyFile(src_dir + f[1], dst_dir + f[1])
        n = n + 1
    end

    if GetFileInfo(Args.Routes) = null
        then Throw("Init Copy Transit: copied " + String(n) + " files out of " +
                   src_dir + " and " + Args.Routes + " is not among them. The " +
                   "route system's own name must match Args.Routes.")

    // The line layer name is the one the Cube import set through
    // [Layer Name], and dataprep geo1 copied the database without renaming
    // it, so it is known rather than discovered.
    ModifyRouteSystem(Args.Routes, {{"Geography", Args.TransitGeo, "Highway"}})

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Space-free twins of the imported Cube columns, plus the two derived link
// attributes Cube computes in step 1 that do not vary by period.
//
// Cube, lines 189-204:
//     if (capclass=1,6,8,9,16,18,26,36,40,46,51,56)  spdcurv=1
//     elseif (capclass=2,22,24)                      spdcurv=2
//     else                                           spdcurv=3
//     if ((capclass=0,7,99,61) || speed=0)  spdcurv=0, time_1=9999
//     else                                  time_1 = 60*distance/li.1.speed
//
// `SKIMDIST` is the distance-skim impedance and carries S-15: it is the
// coded distance, or a prohibitive value on a link Cube's EXCLUDEGRP would
// have removed. Prohibitive rather than removed, because Cube's exclusion is
// per direction and a TransCAD link disable is not.
// ---------------------------------------------------------------------------
Macro "Init Base Fields" (Args)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // `RAD` is the district id the step-8 user-fee lookup is keyed on. It is
    // genuinely per direction: measured 2026-08-17, BA RAD is populated on
    // every two-way link and differs from AB on 23 of them.
    // `DELCURV` is the ramp-metering key: `HighwayAssignment` tests it against
    // the period's metered list (Cube line 3752). Nothing before assignment
    // reads it, but it is a plain imported column and belongs with its
    // siblings rather than in a second copy pass.
    src = {"TOLLID", "GPID", "DISTANCE", "CAPCLASS", "SPEED", "LANES",
           "USECLASS", "BUSLANE", "RAD", "DELCURV"}

    drops = null
    fields = null
    for nm in src do
        for d in {"AB", "BA"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 4,
                                Description: "Cube " + nm + ", copied from '" + d + " " + nm + "'"}}
        end
    end
    for nm in {"SPDCURV", "FFTIME", "SKIMDIST"} do
        for d in {"AB", "BA"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 4,
                                Description: "Cube step 1 " + nm}}
        end
    end

    // D-37. THE DELAY FUNCTION'S FREE-FLOW TIME IS NOT `_FFTIME`. Cube step 49
    // recomputes it fresh on every link at line 3721,
    //
    //     t0 = li.distance * 60 / CmpNumRetNum(li.speed,'=',0,1,li.speed)
    //
    // and never sentinels it. `_FFTIME` carries step 1's `time_1`, which IS
    // 9999 on a dead link. Cube holds both quantities at once on the same
    // link; this is the second one.
    for d in {"AB", "BA"} do
        drops = drops + {d + "_T0"}
        fields = fields + {{FieldName: d + "_T0", Type: "Real", Decimals: 4,
                            Description: "Cube step 49 t0, the delay function's " +
                                         "free-flow time. No dead-link sentinel"}}
    end

    // The skim's own working fields. Cube computes these as `lw.` link work
    // variables INSIDE each HIGHWAY run, so they are transient there and
    // transient here: `HighwaySkimming` overwrites them once per period and
    // VOT class. They are declared here because `Network.Create` is the only
    // thing that can put a field INTO a `.net`, and `Network.Update` can then
    // refresh it. Do not read them off the layer expecting a particular
    // period: whatever is there belongs to the last combination that ran.
    // AOCOST is NOT in this set: it is per period, and it is declared with the
    // rest of the per-period schema in `Init Network Fields`. D-38.
    for nm in {"COSTDA", "COSTS2", "COSTS3", "COSTCV",
               "IMPDA", "IMPS2", "IMPS3"} do
        for d in {"AB", "BA"} do
            drops = drops + {d + "_" + nm}
            fields = fields + {{FieldName: d + "_" + nm, Type: "Real", Decimals: 6,
                                Description: "HighwaySkimming working field, " +
                                             "transient (Cube lw." + nm + ")"}}
        end
    end

    // Drop first so a re-run re-declares the fields rather than inheriting
    // whatever types the first run happened to establish. Every name here is
    // underscore-separated and cannot collide case-insensitively with the
    // space-separated imported columns.
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: fields})

    for nm in src do
        lyr.("AB_" + nm) = lyr.("AB " + nm)
        lyr.("BA_" + nm) = lyr.("BA " + nm)
    end

    excluded_ab = "([AB_CAPCLASS] = 0 or [AB_CAPCLASS] = 7 or [AB_CAPCLASS] = 99 or " +
                  "[AB_CAPCLASS] = 61 or nz([AB_SPEED]) = 0 or nz([AB_DISTANCE]) = 0)"
    excluded_ba = "([BA_CAPCLASS] = 0 or [BA_CAPCLASS] = 7 or [BA_CAPCLASS] = 99 or " +
                  "[BA_CAPCLASS] = 61 or nz([BA_SPEED]) = 0 or nz([BA_DISTANCE]) = 0)"

    RunMacro("Init Derive Direction", lyr, "AB", excluded_ab, null)
    RunMacro("Init Derive Direction", lyr, "BA", excluded_ba,
             "[BA_DISTANCE] <> null or [BA_CAPCLASS] <> null")

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One direction's speed curve, free-flow time and skim impedance.
//
// `present` scopes the writes to the links that HAVE this direction. A
// direction that does not exist must stay NULL: the network build reads a
// null as "no such direction", and a zero as a real direction carrying zero,
// which fails preprocessing.
// ---------------------------------------------------------------------------
Macro "Init Derive Direction" (lyr, d, excluded, present)
    if present <> null then do
        n = lyr.SelectByQuery({SetName: "hasdir", Filter: present})
        if n = 0 then do
            lyr.ChangeSet()
            Return(1)
        end
    end

    cc = lyr.(d + "_CAPCLASS")
    spd = lyr.(d + "_SPEED")
    dist = lyr.(d + "_DISTANCE")

    dead = (cc = 0 or cc = 7 or cc = 99 or cc = 61 or nz(spd) = 0)

    lyr.(d + "_SPDCURV") =
        if dead then 0
        else if (cc = 1 or cc = 6 or cc = 8 or cc = 9 or cc = 16 or cc = 18 or
                 cc = 26 or cc = 36 or cc = 40 or cc = 46 or cc = 51 or cc = 56) then 1
        else if (cc = 2 or cc = 22 or cc = 24) then 2
        else 3

    // The guard keeps the division defined on the rows the conditional
    // discards; Cube never evaluates it there at all.
    safe_spd = if nz(spd) = 0 then 1 else spd
    lyr.(d + "_FFTIME") = if dead then 9999 else 60 * dist / safe_spd

    // D-37. Cube step 49's `t0`, with no dead-link branch. `nz(dist)` because
    // an uncoded Cube `li.distance` reads 0, and `safe_spd` is already Cube's
    // own `CmpNumRetNum(li.speed,'=',0,1,li.speed)` guard.
    lyr.(d + "_T0") = 60 * nz(dist) / safe_spd

    // S-15. 999999 is prohibitive against a region whose longest real path is
    // a few hundred miles, and the skim step zeroes any cell that reached it.
    lyr.(d + "_SKIMDIST") = if (dead or nz(dist) = 0) then 999999 else dist

    lyr.ChangeSet()
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 0, lines 100-150. Total length of each toll segment and of its
// general-purpose twin, so step 1 can apportion a segment toll onto links by
// length share.
//
// Cube accumulates in phase=linkmerge, one pass per link RECORD, and a Cube
// network stores one record per direction of travel. The import merged the
// two directions into one AB/BA link, so both directions are summed here.
// Measured 2026-08-16: no delivered scenario codes a TOLLID or GPID in the
// BA direction, so the BA sum contributes nothing today -- it is here so a
// network that does code one is not silently half counted.
//
// Cube exits the run when a toll segment and its general-purpose twin differ
// by more than a quarter mile. Reproduced as a Throw: it is a data check on
// the network, and continuing past it apportions tolls with the wrong
// denominator.
// ---------------------------------------------------------------------------
Macro "Init Toll Segment Length" (Args)
    max_seg = 200                       // Cube `array tseg_length = 200`
    all_lane_toll = nz(Args.AllLaneToll)

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // Cube's ARRAY is zero-filled; a GISDK dim array is NULL-filled, and the
    // sums below add into it.
    dim toll_len[max_seg]
    dim gp_len[max_seg]
    for s = 1 to max_seg do
        toll_len[s] = 0
        gp_len[s] = 0
    end

    num_seg = 0
    for spec in {{"AB_TOLLID", "AB_DISTANCE", "toll"}, {"BA_TOLLID", "BA_DISTANCE", "toll"},
                 {"AB_GPID", "AB_DISTANCE", "gp"}, {"BA_GPID", "BA_DISTANCE", "gp"}} do
        id_field = spec[1]
        len_field = spec[2]
        agg = lyr.Aggregate({GroupBy: id_field,
                             FieldStats: {(len_field): "sum"}})
        v_id = agg.(id_field)
        v_len = agg.("sum_" + len_field)
        for i = 1 to v_id.length do
            id = v_id[i]
            if id = null then continue
            id = r2i(id)
            if id < 1 or id > max_seg then continue
            if spec[3] = "toll" then do
                toll_len[id] = toll_len[id] + nz(v_len[i])
                if id > num_seg then num_seg = id
            end
            else gp_len[id] = gp_len[id] + nz(v_len[i])
        end
    end

    dim out_seg[max_seg]
    dim out_toll[max_seg]
    dim out_gp[max_seg]
    count = 0
    for s = 1 to max_seg do
        if toll_len[s] <= 0 then continue

        // I-11. AllLaneToll is 0 in the delivered deck, so this never fires.
        if all_lane_toll > 0 then toll_len[s] = gp_len[s]

        gap = abs(toll_len[s] - gp_len[s])
        if gap > 0.25
            then Throw("Init Toll Segment Length: toll segment " + String(s) +
                       " is " + String(toll_len[s]) + " miles against " +
                       String(gp_len[s]) + " for its general-purpose twin. " +
                       "Cube exits the run on a gap over 0.25 miles.")

        count = count + 1
        out_seg[count] = s
        out_toll[count] = toll_len[s]
        out_gp[count] = gp_len[s]
    end

    if count = 0
        then Throw("Init Toll Segment Length: no link carries a TOLLID. " +
                   "Either the network has no priced facilities or the TOLLID " +
                   "column did not survive the import.")

    v_seg = Vector(count, "Long", {Constant: 0})
    v_toll = Vector(count, "Double", {Constant: 0})
    v_gp = Vector(count, "Double", {Constant: 0})
    for i = 1 to count do
        v_seg[i] = out_seg[i]
        v_toll[i] = out_toll[i]
        v_gp[i] = out_gp[i]
    end

    out = CreateObject("Table", {Fields: {
        {FieldName: "TOLLSEG", Type: "Integer", Description: "Toll segment id, = TOLLID / GPID on the link"},
        {FieldName: "TOLL_LEN", Type: "Real", Decimals: 5, Description: "Total length of the tolled links, miles"},
        {FieldName: "GP_LEN", Type: "Real", Decimals: 5, Description: "Total length of the general-purpose twin, miles"}}})
    out.AddRows({EmptyRows: count})
    out.TOLLSEG = v_seg
    out.TOLL_LEN = v_toll
    out.GP_LEN = v_gp
    out.Export({FileName: Args.TollSegLength})

    AppendToLogFile(0, "Init Toll Segment Length: " + String(count) +
                       " segments, highest TOLLID " + String(num_seg))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 1, lines 170-345. The per-period link attributes.
//
// Per period and direction: USECLASS, LANES, BUSLANE, the four tolls, and
// the four minimum and four maximum tolls the toll optimization loop reads.
// Everything else step 1 computes is period-invariant and was done in
// "Init Base Fields".
//
// Order matters and follows Cube's, because the lane adjustments accumulate:
//   a. copy USECLASS, LANES, BUSLANE from the network
//   b. off-peak periods (md5, ev2, n11) turn HOV and HOV3 lanes into general
//      purpose, and tolled capclass-8 links with them
//   c. toll segments get their apportioned tolls and their added lanes
//   d. general-purpose twins lose the lanes the toll segment gained
//   e. bus lanes take general-purpose lanes away
//
// The lookups have no FAIL coded, so Cube CLAMPS at both ends of the key
// range and returns 0 for an in-range miss. Measured 2026-08-16 against the
// delivered data: all 711 keys the network can generate are present, so no
// clamp and no in-range miss can fire. The guard below turns a future
// network that breaks that into an error rather than a silent clamp.
// ---------------------------------------------------------------------------
Macro "Init Network Fields" (Args)
    periods = Args.periods
    toll_names = {"TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV",
                  "MINTOLLDA", "MINTOLLS2", "MINTOLLS3", "MINTOLLCV",
                  "MAXTOLLDA", "MAXTOLLS2", "MAXTOLLS3", "MAXTOLLCV"}
    toll_cols = {"TOLL_DA", "TOLL_S2", "TOLL_S3", "TOLL_CV",
                 "MINTOLL_DA", "MINTOLL_S2", "MINTOLL_S3", "MINTOLL_CV",
                 "MAXTOLL_DA", "MAXTOLL_S2", "MAXTOLL_S3", "MAXTOLL_CV"}

    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // One AddFields call for the whole per-period schema. Adding fields to a
    // populated table a second time can null what the first call wrote.
    drops = null
    fields = null
    for per in periods do
        for d in {"AB", "BA"} do
            for nm in {"USECLASS", "LANES", "BUSLANE"} do
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Integer",
                                    Description: "Cube step 1 " + nm + ", period " + per}}
            end
            // U-05. Cube's `time_1` is ONE field per period network: step 1
            // sets it to free-flow, assignment overwrites it with congested
            // time, and step 8's skim and step 11's transit background both
            // read whatever it currently holds. This is that field, per
            // period. `_FFTIME` stays as an immutable free-flow copy, which
            // Cube keeps only implicitly (it recomputes it from speed).
            drops = drops + {d + "_" + per + "_TIME"}
            fields = fields + {{FieldName: d + "_" + per + "_TIME",
                                Type: "Real", Decimals: 4,
                                Description: "Cube step 1 time_1, period " + per + ". " +
                                             "Free flow until assignment writes congested time"}}
            for nm in toll_names do
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Real", Decimals: 4,
                                    Description: "Cube step 1 " + nm + ", period " + per}}
            end
            // D-38. Cube computes `lw.AOCost = li.distance * (CostPerMile +
            // Link_UserFee)` INSIDE each period's own run -- line 745 in the
            // skim and line 3761 in the assignment -- and `Link_UserFee` takes
            // the off-peak adjustment on periods 4, 8 and 9. So the value is
            // per period. It was ONE unsuffixed field until 2026-08-23, which
            // left the assignment reading whichever period the skim ran last
            // and running the six peak periods $0.008 a mile short.
            drops = drops + {d + "_" + per + "_AOCOST"}
            fields = fields + {{FieldName: d + "_" + per + "_AOCOST",
                                Type: "Real", Decimals: 6,
                                Description: "Cube lw.AOCost, period " + per}}
            // What the ASSIGNMENT writes back. Cube keeps these as columns on
            // its own loaded output network (`v_1`, `vc_1`, `v1_1` .. `v15_1`,
            // `prevvol`, `prevtime`), and step 48 exists only to carry the
            // previous pass's pair forward before the next one overwrites
            // them. They are declared here because the whole per-period schema
            // has to land in ONE `AddFields` call. U-12.
            for nm in {"VOL", "VC", "PREVVOL", "PREVTIME", "ASGNCAP", "RAMPMTR"} do
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Real", Decimals: 4,
                                    Description: "HighwayAssignment " + nm +
                                                 ", period " + per}}
            end
            // The fifteen per-class volumes the toll optimizer reads one by
            // one, Cube's `V1_1` through `V15_1`.
            for c = 1 to 15 do
                nm = "V" + String(c)
                drops = drops + {d + "_" + per + "_" + nm}
                fields = fields + {{FieldName: d + "_" + per + "_" + nm,
                                    Type: "Real", Decimals: 4,
                                    Description: "HighwayAssignment class " +
                                                 String(c) + " volume, period " + per}}
            end
        end
    end
    lyr.DropFields({FieldNames: drops, NotFoundError: false})
    lyr.AddFields({Fields: fields})

    seg_len = RunMacro("Init Segment Lengths", Args)

    for p = 1 to periods.length do
        per = periods[p]

        for d in {"AB", "BA"} do
            // (a) and (b). A one-way link's BA columns stay null throughout,
            // because every write below is scoped to a query that a null
            // direction does not satisfy.
            n = lyr.SelectByQuery({SetName: "hasdir",
                                   Filter: "[" + d + "_DISTANCE] <> null"})
            if n > 0 then do
                uc = lyr.(d + "_USECLASS")
                lyr.(d + "_" + per + "_LANES") = lyr.(d + "_LANES")
                lyr.(d + "_" + per + "_BUSLANE") = lyr.(d + "_BUSLANE")
                lyr.(d + "_" + per + "_TIME") = lyr.(d + "_FFTIME")
                if p = 4 or p = 8 or p = 9 then do
                    tid = nz(lyr.(d + "_TOLLID"))
                    cc = nz(lyr.(d + "_CAPCLASS"))
                    lyr.(d + "_" + per + "_USECLASS") =
                        if (uc = 2 or uc = 3 or (tid > 0 and cc = 8)) then 4 else uc
                end
                else lyr.(d + "_" + per + "_USECLASS") = uc

                for nm in toll_names do
                    lyr.(d + "_" + per + "_" + nm) = 0
                end
            end
            lyr.ChangeSet()
        end

        RunMacro("Init Apply Tolls", Args, lyr, per, p, seg_len, toll_names, toll_cols)
        RunMacro("Init Apply Bus Lanes", Args, lyr, per, p)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Step 0's output, as an array keyed by segment id, for the apportionment
// denominator.
// ---------------------------------------------------------------------------
Macro "Init Segment Lengths" (Args)
    tbl = CreateObject("Table", {FileName: Args.TollSegLength})
    v_seg = tbl.TOLLSEG
    v_len = tbl.TOLL_LEN

    dim seg_len[200]
    for i = 1 to v_seg.length do
        seg_len[r2i(v_seg[i])] = v_len[i]
    end
    Return(seg_len)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 254-316. One period's toll apportionment and lane adjustments.
//
//     TOLLDA = tolls(4,idx) * DISTANCE / tollseg_length(2,TOLLID)
//
// so a segment toll is spread over its links by length share, while the
// minimum and maximum tolls are segment-level values copied onto every link
// of the segment unchanged.
//
// The toll branch is guarded `TOLLID > 0 && GPID = 0`, so a link that is both
// a toll segment and a general-purpose twin is priced by neither. Carried as
// coded.
// ---------------------------------------------------------------------------
Macro "Init Apply Tolls" (Args, lyr, per, p, seg_len, toll_names, toll_cols)
    if Args.TollTable = null or GetFileInfo(Args.TollTable) = null then do
        // 2020 has no tolls.csv anywhere in the delivery. Registered as a
        // delivery gap; a base year with no priced facilities is the only
        // reading available, and it must be visible in the log.
        AppendToLogFile(0, "Init Apply Tolls: no toll table for this scenario, " +
                           "period " + per + " left unpriced")
        Return(1)
    end

    tolls = CreateObject("Table", {FileName: Args.TollTable})
    key_min = tolls.Statistics({FieldName: "IDX", Method: "Min"})
    key_max = tolls.Statistics({FieldName: "IDX", Method: "Max"})

    n = tolls.SelectByQuery({SetName: "thisperiod", Filter: "PERIOD = " + String(p)})
    if n = 0
        then Throw("Init Apply Tolls: the toll table has no rows for period " +
                   String(p) + ". Cube would clamp to the nearest coded period.")

    v_seg = tolls.TOLLSEG
    v_a_am = tolls.A_AM
    v_a_pm = tolls.A_PM
    v_r_am = tolls.R_AM
    v_r_pm = tolls.R_PM
    v_s_am = tolls.S_AM
    v_s_pm = tolls.S_PM

    dim v_toll[toll_cols.length]
    for c = 1 to toll_cols.length do
        v_toll[c] = tolls.(toll_cols[c])
    end

    for i = 1 to v_seg.length do
        seg = r2i(v_seg[i])
        idx = seg * 100 + p
        if idx < key_min or idx > key_max
            then Throw("Init Apply Tolls: key " + String(idx) + " is outside the " +
                       "coded range of the toll table. Cube CLAMPS here rather " +
                       "than failing, which is silent; this network needs a toll " +
                       "table that covers it.")

        length_here = seg_len[seg]

        for d in {"AB", "BA"} do
            // (c) the tolled links of this segment
            n = lyr.SelectByQuery({SetName: "tolled",
                Filter: "[" + d + "_TOLLID] = " + String(seg) + " and nz([" + d + "_GPID]) = 0"})
            if n > 0 then do
                if nz(length_here) <= 0
                    then Throw("Init Apply Tolls: toll segment " + String(seg) +
                               " has no length, so the apportionment would divide " +
                               "by zero. Check step 0's output.")
                dist = lyr.(d + "_DISTANCE")
                for c = 1 to 4 do
                    lyr.(d + "_" + per + "_" + toll_names[c]) = v_toll[c][i] * dist / length_here
                end
                for c = 5 to toll_cols.length do
                    lyr.(d + "_" + per + "_" + toll_names[c]) = v_toll[c][i]
                end
                // I-12: R_AM / R_PM / S_AM / S_PM are zero on every delivered
                // row, so only the auxiliary-lane terms move a lane count.
                added = max(0, v_r_am[i]) + max(0, v_r_pm[i]) +
                        v_s_am[i] + v_s_pm[i] + v_a_am[i] + v_a_pm[i]
                if added <> 0
                    then lyr.(d + "_" + per + "_LANES") = lyr.(d + "_" + per + "_LANES") + added
            end
            lyr.ChangeSet()

            // (d) the general-purpose twin gives up what the toll gained
            n = lyr.SelectByQuery({SetName: "gptwin",
                Filter: "[" + d + "_GPID] = " + String(seg)})
            if n > 0 then do
                removed = min(0, v_r_am[i]) + min(0, v_r_pm[i]) -
                          max(0, v_a_am[i]) - max(0, v_a_pm[i])
                if removed <> 0
                    then lyr.(d + "_" + per + "_LANES") = lyr.(d + "_" + per + "_LANES") + removed
            end
            lyr.ChangeSet()
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube lines 320-340. Bus-only lanes take general-purpose lanes away, and a
// period with no transit lanes coded clears BUSLANE so the transit background
// speeds are set from an ordinary link.
// ---------------------------------------------------------------------------
Macro "Init Apply Bus Lanes" (Args, lyr, per, p)
    if Args.TransitLanes = null or GetFileInfo(Args.TransitLanes) = null
        then Throw("Init Apply Bus Lanes: transit_lanes table not found: " +
                   Args.TransitLanes)

    tbl = CreateObject("Table", {FileName: Args.TransitLanes})
    key_min = tbl.Statistics({FieldName: "IDX", Method: "Min"})
    key_max = tbl.Statistics({FieldName: "IDX", Method: "Max"})

    n = tbl.SelectByQuery({SetName: "thisperiod", Filter: "PERIOD = " + String(p)})
    if n = 0
        then Throw("Init Apply Bus Lanes: the transit lane table has no rows for " +
                   "period " + String(p) + ".")

    v_fac = tbl.FACTYPE
    v_trn = tbl.TRN_LANES
    v_taken = tbl.GP_TAKEN

    for i = 1 to v_fac.length do
        fac = r2i(v_fac[i])
        idx = fac * 100 + p
        if idx < key_min or idx > key_max
            then Throw("Init Apply Bus Lanes: key " + String(idx) + " is outside " +
                       "the coded range of the transit lane table.")

        for d in {"AB", "BA"} do
            n = lyr.SelectByQuery({SetName: "buslane",
                Filter: "[" + d + "_BUSLANE] = " + String(fac)})
            if n > 0 then do
                if v_taken[i] <> 0
                    then lyr.(d + "_" + per + "_LANES") =
                             lyr.(d + "_" + per + "_LANES") - v_taken[i]
                if v_trn[i] = 0 then lyr.(d + "_" + per + "_BUSLANE") = 0
            end
            lyr.ChangeSet()
        end
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 1's `neto=vo.@per@.net`, as nine compiled routing networks.
//
// The link fields registered here are what every later step can minimize or
// read. `Network.Settings` designates the centroids; without it the path
// finder routes traffic THROUGH zones.
//
// The toll MECHANISM is deliberately not configured here. SACSIM charges
// tolls inside the assignment's own generalized-cost FUNCTION (Cube line
// 3826, `time + (li.tollda + lw.AOcost) * ivot`), not through a platform toll
// field, so `LinkTollFilter` belongs to whichever step decides that, and
// setting it here would imply a decision this step does not make.
// ---------------------------------------------------------------------------
Macro "Init Highway Networks" (Args)
    periods = Args.periods

    for per in periods do
        net_file = Args.("HwyNet" + RunMacro("Model Period Suffix", per))

        o = CreateObject("Network.Create")
        o.LayerDB = Args.Links
        o.OutNetworkName = net_file
        o.TimeUnits = "Minutes"
        // "Time" is the period's own `time_1`, which the assignment step
        // overwrites with congested time and the skim then reads (U-05).
        o.AddLinkField({Name: "Time",
                        Field: {"AB_" + per + "_TIME", "BA_" + per + "_TIME"},
                        IsTimeField: true})
        // "T0" is the DELAY FUNCTION's free-flow slot, and it is NOT `_FFTIME`
        // -- D-37. `_FFTIME` carries step 1's 9999 sentinel and seeds each
        // period's starting `Time` below, which is Cube-faithful (S-25, D-19).
        // The delay function reads Cube step 49's recomputed `t0` instead.
        // `_FFTIME` is deliberately NOT registered on the network, so no later
        // step can bind the sentinel into an impedance again.
        o.AddLinkField({Name: "T0", Field: {"AB_T0", "BA_T0"}, IsTimeField: true})
        o.AddLinkField({Name: "Distance", Field: {"AB_DISTANCE", "BA_DISTANCE"}, IsTimeField: false})
        o.AddLinkField({Name: "SkimDist", Field: {"AB_SKIMDIST", "BA_SKIMDIST"}, IsTimeField: false})
        o.AddLinkField({Name: "CapClass", Field: {"AB_CAPCLASS", "BA_CAPCLASS"}, IsTimeField: false})
        o.AddLinkField({Name: "SpdCurv", Field: {"AB_SPDCURV", "BA_SPDCURV"}, IsTimeField: false})
        o.AddLinkField({Name: "Speed", Field: {"AB_SPEED", "BA_SPEED"}, IsTimeField: false})
        o.AddLinkField({Name: "UseClass",
                        Field: {"AB_" + per + "_USECLASS", "BA_" + per + "_USECLASS"},
                        IsTimeField: false})
        o.AddLinkField({Name: "Lanes",
                        Field: {"AB_" + per + "_LANES", "BA_" + per + "_LANES"},
                        IsTimeField: false})
        o.AddLinkField({Name: "BusLane",
                        Field: {"AB_" + per + "_BUSLANE", "BA_" + per + "_BUSLANE"},
                        IsTimeField: false})
        for nm in {"TOLLDA", "TOLLS2", "TOLLS3", "TOLLCV"} do
            o.AddLinkField({Name: nm,
                            Field: {"AB_" + per + "_" + nm, "BA_" + per + "_" + nm},
                            IsTimeField: false})
        end
        // The two the DELAY FUNCTION reads. `HighwayAssignment` recomputes
        // both per period and pushes them in with `Network.Update`.
        //
        // Registering them here is DELIBERATE BUT NOT REQUIRED, and the
        // difference was measured rather than assumed:
        // `validation\probe_network_update.rsc` built a network registering
        // one field and not a second, then updated the unregistered one --
        // it was absent from the `.net` before and present after, with no
        // error, and the positive control passed. So `Network.Update` DOES
        // add a field.
        //
        // They stay registered anyway, for one reason: it puts the whole
        // delay-function parameter set in ONE place that can be read against
        // `Args.HwyVDFFields`, rather than half here and half in whichever
        // step happens to run first.
        for nm in {"ASGNCAP", "RAMPMTR"} do
            o.AddLinkField({Name: nm,
                            Field: {"AB_" + per + "_" + nm, "BA_" + per + "_" + nm},
                            IsTimeField: false, DefaultValue: 0})
        end
        // The skim's working fields, registered so `Network.Update` can
        // refresh them per period and VOT class. See "Init Base Fields".
        for nm in {"COSTDA", "COSTS2", "COSTS3", "COSTCV",
               "IMPDA", "IMPS2", "IMPS3"} do
            o.AddLinkField({Name: nm, Field: {"AB_" + nm, "BA_" + nm},
                            IsTimeField: false, DefaultValue: 0})
        end
        // The network field keeps the bare name because the NETWORK is already
        // per period; the LAYER field it binds is period-suffixed. D-38.
        o.AddLinkField({Name: "AOCOST",
                        Field: {"AB_" + per + "_AOCOST", "BA_" + per + "_AOCOST"},
                        IsTimeField: false, DefaultValue: 0})
        o.Run()

        ns = CreateObject("Network.Settings")
        ns.LayerDB = Args.Links
        ns.LoadNetwork(net_file)
        ns.CentroidFilter = "[Zone Centroid] = 'Y'"
        ns.Run()
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 2, lines 348-396. Nine zero matrices to seed the method of
// successive averages on the first feedback iteration.
//
// Cube writes 24 cores and names none of them. Only the first 15 are ever
// read: step 47 reads `mi.3.01` through `mi.3.15` from this file and writes
// 15 NAMED cores back over it (line 3484, `da1,s21,s31,c21,c31, da2,...`).
// The nine dead cores are dropped and the 15 live ones carry step 47's own
// names from the start, so nothing downstream has to address a core by
// position. Recorded in UPGRADES.md; the numbers are unchanged.
// ---------------------------------------------------------------------------
Macro "Init MSA Matrices" (Args)
    cores = {"da1", "s21", "s31", "c21", "c31",
             "da2", "s22", "s32", "c22", "c32",
             "da3", "s23", "s33", "c23", "c33"}

    zone_ids = RunMacro("Model Zone IDs", Args)

    for per in Args.periods do
        out_file = Args.("VehAvg" + RunMacro("Model Period Suffix", per))

        obj = CreateObject("Matrix", {Empty: TRUE})
        obj.CreateFromArrays({
            // V2A, and it is not optional: CreateFromArrays takes ARRAYS and
            // rejects a vector with "Invalid inputs to method
            // 'CreateFromArray'". `Model Zone IDs` returns a VECTOR.
            RowIDs: V2A(zone_ids),
            ColIDs: V2A(zone_ids),
            MatrixNames: cores,
            RowIndexName: "Origin",
            ColIndexName: "Destination",
            NewMatrixInfo: {
                FileName: out_file,
                MatrixLabel: "MSA vehicle trips " + per,
                DataType: "Float",
                Compressed: 1,
                // Row major: an assignment demand matrix must be, and this
                // file becomes one on the first feedback iteration.
                ColumnMajor: 0
            }})

        m = CreateObject("Matrix", out_file)
        for c in cores do
            m.(c) := 0
        end
        m = null
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 4, lines 462-494. The free-flow highway distance skim.
//
// Cube skims `vo.md5.net`, described in its own comment as "any network with
// the exclusion groups worked out" -- the network choice is arbitrary and the
// result is period-independent, because the impedance is coded distance.
//
// The exclusion is S-15: `SkimDist` is prohibitive in the direction Cube
// would have excluded, so a pair reachable only through excluded links comes
// back at an absurd value rather than being merely unreachable. Cube codes
// `noaccess=0` for those, so they are zeroed, and the intrazonal fill then
// replaces the diagonal.
// ---------------------------------------------------------------------------
Macro "Init Distance Skim" (Args)
    net_file = Args.HwyNetMd5

    obj = CreateObject("Network.Skims")
    obj.Network = net_file
    obj.LayerDB = Args.Links
    obj.Origins = "[Zone Centroid] = 'Y'"
    obj.Destinations = "[Zone Centroid] = 'Y'"
    obj.Minimize = "SkimDist"
    obj.OutputMatrix({MatrixFile: Args.DistanceSkim, Matrix: "AutoDistance"})
    ok = obj.Run()
    if !ok then Throw("Init Distance Skim: the distance skim failed.")

    // Cube's `noaccess=0`. The threshold is far above any real path length
    // and far below one prohibitive link.
    m = CreateObject("Matrix", Args.DistanceSkim)
    m.SkimDist := if m.SkimDist >= 100000 then 0 else m.SkimDist
    m = null

    // Cube: iz1 = lowest(1,1,0.005,10000)*0.5 -- the single lowest value in
    // the row that is at least 0.005 and at most 10000, halved.
    //
    // EVERY ONE OF THESE FOUR OPTIONS IS LOAD-BEARING, and two of them were
    // wrong until 2026-08-19. The property is `Neighbors`, US spelling. This
    // file wrote `Neighbours`, which is not a property of the class, so the
    // assignment was SILENTLY IGNORED and the class kept its own default --
    // the mean over several neighbours rather than the single nearest one.
    // Nothing errored and the run completed. Verified against the installed
    // help, `<install>\Help\GISDK\api\distributionintrazonal.htm`, on this
    // build.
    //
    // `MinimumValue` and `MaximumValue` are Cube's own 0.005 and 10000 and
    // they exist on this class. S-14 recorded them as having no equivalent
    // and registered a substitution on that basis; the substitution was
    // never needed. The floor is what stops a near-zero interzonal distance
    // -- two centroids a few feet apart, or a zero left by an excluded link
    // -- from becoming a zone's own intrazonal distance.
    iz = CreateObject("Distribution.Intrazonal")
    iz.SetMatrix({MatrixFile: Args.DistanceSkim, Matrix: "SkimDist"})
    iz.OperationType = "Replace"
    iz.TreatMissingAsZero = false
    iz.Neighbors = 1
    iz.Factor = 0.5
    iz.MinimumValue = Args.IntrazonalFloor
    iz.MaximumValue = Args.IntrazonalCeiling
    ok = iz.Run()
    if !ok then Throw("Init Distance Skim: the intrazonal fill failed.")

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 3, lines 404-450. Park-and-ride data in the three shapes the rest
// of the model wants:
//
//   1. `?_raw_parcel_pnr.txt`  every parcel verbatim, plus one synthetic
//                              parcel per usable park-and-ride lot. DaySim
//                              reads this as its parcel file
//                              (`RawParcelPath`, `RawParcelDelimiter=44`).
//   2. `p_r_Nodes.dat`         DaySim's lot list, space delimited
//                              (`RawParkAndRideNodeDelimiter=32`), WITH the
//                              header DaySim requires and the two columns
//                              the deck does not write. D-08.
//   3. `p_r_lookup.dat`        the lot lookup step 29 reads back.
//
// A lot is usable when `pnr_node > 0 && zone > 0 && pnrcap > 0`. The record
// number, NOT the network node number, is the lot's DaySim id -- the source
// says so in a comment and then does it.
//
// The parcel block is COPIED rather than re-emitted. Cube prints each input
// record verbatim (`print list=dbi.1`), and 830,281 rows round-tripped
// through a parse and a re-format would differ from the delivered file in
// ways that stay invisible until something downstream is fussy about them.
//
// The appended row is built BY FIELD NAME (S-16). Cube writes it as five
// values plus a 97-value literal, which lines up with the 102-column 2035
// schema exactly: `lutype_p` 1, the six `dist_*` fields 0.01, the 24
// `Circ_*` fields 1, everything else 0. On the 104-column 2020 file that
// literal would land one column left from the start.
// ---------------------------------------------------------------------------
Macro "Init Park And Ride Data" (Args)
    parcels = RunMacro("Model Open Text Table", "rawparcel", Args.RawParcels, ",")
    names = parcels.GetFieldNames()
    if ArrayPosition(names, {"parcelid"}, ) = 0
        then Throw("Init Park And Ride Data: the parcel file has no 'parcelid' " +
                   "column. Its columns are read by NAME because the 2020 and " +
                   "2035 files do not share a schema.")

    // Cube: pno = max(pno, dbi.1.nfield[1]), the highest parcel id, which is
    // what the synthetic lot parcels are numbered above.
    pno = parcels.Statistics({FieldName: "parcelid", Method: "Max"})

    // S-16. DaySim reads the parcel file POSITIONALLY -- row[0] is the parcel
    // id, row[1] and row[2] the coordinates, row[4] the zone -- and its
    // header writer renames by POSITION too. The 2020 file's leading
    // row-number column `ID` therefore shifts every one of those, so it is
    // DROPPED on the way out rather than copied through. On 2035 and 2050,
    // where there is no such column, the parcel block is copied byte for
    // byte.
    //
    // TWO columns go, not one, and the count is the check. 2020 carries a
    // LEADING row-number `ID` and a TRAILING `Geocoding Precision`; dropping
    // both leaves exactly the 102-column schema 2035 and 2050 ship, which is
    // what makes the output positionally the file both readers expect. The
    // trailing one also has a SPACE in its name, and a field name with a
    // space in an `Export` FieldNames list fails with "ExportView returned an
    // error" followed by "SetView returned an error" -- measured on the first
    // 2020 run, 2026-08-19. Dropping it fixes the schema and the export at
    // once, which is a coincidence worth not relying on: the ASSERTION below
    // is what actually holds this together.
    // The names are matched NORMALIZED -- brackets stripped, lower case,
    // spaces as underscores -- and the bracket half is the one that matters.
    //
    // **`GetFieldNames` RETURNS A NAME CONTAINING A SPACE WRAPPED IN SQUARE
    // BRACKETS.** 2020's trailing column reads back as `[Geocoding Precision]`,
    // 21 characters, not as `Geocoding Precision`. That is TransCAD quoting
    // the name the way a query would have to write it, and it means a literal
    // comparison against the header's own text silently fails to match.
    // Measured by `validation\probe_parcel_header.rsc` after two runs guessed
    // at the spelling; the probe prints names with their LENGTHS for exactly
    // that reason.
    extra = {"id", "geocoding_precision"}
    has_id = ArrayPosition(names, {"ID"}, ) > 0
    out_names = null
    dropped = null
    for nm in names do
        key = Trim(nm)
        if Left(key, 1) = "[" and Right(key, 1) = "]"
            then key = Substring(key, 2, StringLength(key) - 2)
        key = Lower(Substitute(key, " ", "_", ))
        keep = 1
        for x in extra do
            if key = x then keep = 0
        end
        if keep = 1 then out_names = out_names + {nm}
                    else dropped = dropped + {nm}
    end

    // THE ASSERTION IS THE POINT. Both readers take this file POSITIONALLY,
    // so a column count that is right is the one property that matters and
    // the one nothing downstream checks. 102 is the delivered 2035 and 2050
    // schema, counted field for field.
    if out_names.length <> 102
        then Throw("Init Park And Ride Data: the parcel file resolves to " +
                   String(out_names.length) + " columns and both Cube and " +
                   "DaySim read it positionally against 102. Its own header " +
                   "has " + String(names.length) + " columns, of which " +
                   String(if dropped = null then 0 else dropped.length) +
                   " were dropped. A new column has to be named in `extra` " +
                   "above, or the schema changed.")

    lots = CreateObject("Table", {FileName: Args.PNRLots})
    lot_fields = lots.GetFieldNames()
    for f in {"PNR_NODE", "STA_NODE", "ZONE", "PNRCAP", "PRKCOST", "X", "Y"} do
        if ArrayPosition(lot_fields, {f}, ) = 0
            then Throw("Init Park And Ride Data: the PNR table has no '" + f +
                       "' column.")
    end
    n_usable = lots.SelectByQuery({SetName: "usable",
        Filter: "PNR_NODE > 0 and ZONE > 0 and PNRCAP > 0"})
    if n_usable = 0
        then Throw("Init Park And Ride Data: no usable park-and-ride lot " +
                   "(pnr_node > 0, zone > 0, pnrcap > 0).")

    v_zone = lots.ZONE
    v_cap = lots.PNRCAP
    v_cost = lots.PRKCOST
    v_x = lots.X
    v_y = lots.Y
    v_sta = lots.STA_NODE

    // 1. the parcel file, then the synthetic lot parcels appended to it
    if has_id then do
        // Re-emit without the leading row-number column. Export picks its
        // format from the extension, so it writes a `.csv` and the file is
        // renamed into place.
        tmp_csv = Args.RawParcelPNR + ".csv"
        if GetFileInfo(tmp_csv) <> null then DeleteFile(tmp_csv)
        ex = parcels.Export({FileName: tmp_csv, FieldNames: out_names})
        ex = null
        if GetFileInfo(Args.RawParcelPNR) <> null then DeleteFile(Args.RawParcelPNR)

        // ---- THE HEADER IS REWRITTEN, AND IT IS NOT COSMETIC --------------
        // `Table.Export` writes a CSV header with every name QUOTED and a
        // byte-order mark in front of the first one. The DATA rows are bare,
        // so the file looks right at a glance and is wrong in exactly one
        // line.
        //
        // DaySim's `RawConverter.WriteParcelHeader` renames the parcel
        // columns BY POSITION and inspects the names for one purpose only:
        // detecting the short-distance circuity block. `"Circ_NE1"` with
        // quotes does not match `Circ_NE1`, so the block is not found, and
        // the run dies with
        //
        //     MissingShortDistanceCircuityMeasuresException: The
        //     configuration file is set to use short distance circuity
        //     measures but the data is missing from the parcel input.
        //
        // -- naming the DATA, not the header, so it reads as a missing
        // column rather than a quoting artifact. Measured 2026-08-19 on the
        // first 2020 run.
        //
        // 2035 and 2050 never hit this, because their file has no extra
        // column to drop and is copied byte for byte. This whole branch is
        // 2020's.
        //
        // The body is copied LINE BY LINE rather than re-parsed: the
        // expensive per-field work already happened inside `Export`, and
        // this loop only moves whole lines.
        head = ""
        for i = 1 to out_names.length do
            if i > 1 then head = head + ","
            head = head + out_names[i]
        end

        fin = OpenFile(tmp_csv, "r")
        fout = OpenFile(Args.RawParcelPNR, "w")
        WriteLine(fout, head)
        junk = ReadLine(fin)              // Export's quoted header, discarded
        n_body = 0
        while not FileAtEOF(fin) do
            line = ReadLine(fin)
            if line <> null then do
                WriteLine(fout, line)
                n_body = n_body + 1
            end
        end
        CloseFile(fin)
        CloseFile(fout)
        DeleteFile(tmp_csv)

        AppendToLogFile(0, "Init Park And Ride Data: re-emitted the parcel " +
                        "file without " +
                        String(if dropped = null then 0 else dropped.length) +
                        " extra column(s), " + String(out_names.length) +
                        " columns and " + String(n_body) + " rows, with a " +
                        "plain header (S-16)")
    end
    else CopyFile(Args.RawParcels, Args.RawParcelPNR)

    fh_parcel = OpenFile(Args.RawParcelPNR, "a")
    fh_nodes = OpenFile(Args.PNRNodes, "w")
    fh_lookup = OpenFile(Args.PNRLookup, "w")

    // D-08. Every one of DaySim's RAW readers consumes line 1 before its
    // loop, so a headerless file silently loses its first record. The
    // CONTENT of this line is discarded without inspection
    // (`RawConverter.ImportParkAndRideNodes` calls a bare `reader.ReadLine()`),
    // so it carries the delivered file's own names rather than invented ones.
    WriteLine(fh_nodes, "NodeID ZoneID XCoord YCoord Capacity Cost")

    // Every field gets a value, never a blank: DaySim splits its raw lines
    // with `StringSplitOptions.RemoveEmptyEntries`, so ONE empty field would
    // shift every column after it left by one.
    dim row[out_names.length]
    for k = 1 to n_usable do
        pno = pno + 1

        for f = 1 to out_names.length do
            nm = out_names[f]
            // The four integer columns are ROUNDED TO INTEGERS, and that is
            // not cosmetic. DaySim parses `parcelid`, `xcoord_p`, `ycoord_p`,
            // `sqft_p`, `taz_p` and `lutype_p` with `ParseInt32`, and every
            // row of the delivered parcel file carries them as integers. The
            // park-and-ride table codes its coordinates to three decimals, so
            // writing them through raw appended a row DaySim could not read:
            //
            //   Format problem in file 'raw_parcel_pnr.txt' at line 830282
            //   ... 230400301,6856903.503,2167059.429,200,357,1,...
            //   ---> System.FormatException
            //
            // at the FIRST synthetic lot parcel, after all 830,281 real rows
            // had parsed. The `p_r_Nodes.dat` writer below already rounded for
            // the same reason; this one did not.
            if nm = "parcelid" then row[f] = r2i(pno)
            else if nm = "xcoord_p" then row[f] = r2i(Round(v_x[k], 0))
            else if nm = "ycoord_p" then row[f] = r2i(Round(v_y[k], 0))
            else if nm = "sqft_p" then row[f] = r2i(Round(20 * v_cap[k], 0))
            else if nm = "taz_p" then row[f] = r2i(v_zone[k])
            else if nm = "lutype_p" then row[f] = 1
            // Six dist_* and 24 Circ_* fields on both delivered schemas,
            // which is exactly what Cube's literal sets.
            else if Left(nm, 5) = "dist_" then row[f] = 0.01
            else if Left(nm, 5) = "Circ_" then row[f] = 1
            else row[f] = 0
        end
        WriteArraySeparated(fh_parcel, row, ",", )

        // 2. and 3. The lot's DaySim id is its RECORD NUMBER among the usable
        // lots, which is why these two files are written in the same pass.
        //
        // SIX columns, positionally: DaySim's raw reader takes row[0] through
        // row[5] and never looks at a name here. It derives `id`,
        // `nearest_parcel_id` and `nearest_stoparea_id` itself when it writes
        // the converted file the importer then reads, so those are NOT ours
        // to supply.
        //
        // Coordinates are rounded because Cube's `form='12L'` rounds them,
        // not because DaySim needs it: its raw reader parses them with
        // `double.Parse` and rounds afterwards, so it would accept the 11
        // decimal places the PNR table codes.
        WriteArraySeparated(fh_nodes,
            {k, r2i(v_zone[k]), r2i(Round(v_x[k], 0)), r2i(Round(v_y[k], 0)),
             r2i(v_cap[k]), r2i(v_cost[k])}, " ", )
        WriteArraySeparated(fh_lookup,
            {k, v_zone[k], v_cap[k], pno, v_sta[k]}, " ", )
    end

    CloseFile(fh_parcel)
    CloseFile(fh_nodes)
    CloseFile(fh_lookup)
    lots.ChangeSet()

    AppendToLogFile(0, "Init Park And Ride Data: " + String(n_usable) +
                       " lots, parcel ids " + String(pno - n_usable + 1) +
                       " to " + String(pno))
    RunMacro("Model Close Text Table", "rawparcel")   // D-39
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube steps 5 and 6, lines 500-540. Households, workers and population by
// zone, each weighted by the household expansion factor.
//
//     zhhs[hhtaz]  += hhexpfac
//     zwkrs[hhtaz] += hhexpfac * hhwkrs
//     zpop[hhtaz]  += hhexpfac * hhsize
//
// Cube writes every zone from 1 to `_zones`, so a zone with no households
// gets a row of zeros rather than no row. Reproduced: the output is one row
// per centroid, which is what step 5's `log var=_zones` counts.
//
// Cube writes a fixed-width text file that only step 7 reads back, by COLUMN
// POSITION. Both ends are ours, so this is a named table instead. U-04.
// ---------------------------------------------------------------------------
Macro "Init Zonal Households" (Args)
    hh = RunMacro("Model Open Text Table", "rawhh", Args.RawHouseholds, ",")
    hh_fields = hh.GetFieldNames()
    for f in {"hhtaz", "hhsize", "hhwkrs", "hhexpfac"} do
        if ArrayPosition(hh_fields, {f}, ) = 0
            then Throw("Init Zonal Households: the household file has no '" +
                       f + "' column.")
    end

    // A CSV-backed table refuses AddFields ("cannot change values of
    // protected column"), so the four columns that matter are exported to a
    // real table first and the weighting happens there.
    work = Args.OutputFolder + "\\_work_hhsums.bin"
    w = hh.Export({FileName: work,
                   FieldNames: {"hhtaz", "hhsize", "hhwkrs", "hhexpfac"}})
    w.AddFields({Fields: {
        {FieldName: "WHH", Type: "Real", Decimals: 6},
        {FieldName: "WWKRS", Type: "Real", Decimals: 6},
        {FieldName: "WPOP", Type: "Real", Decimals: 6}}})
    w.WHH = w.hhexpfac
    w.WWKRS = w.hhexpfac * w.hhwkrs
    w.WPOP = w.hhexpfac * w.hhsize

    agg = w.Aggregate({GroupBy: "hhtaz",
                       FieldStats: {WHH: "sum", WWKRS: "sum", WPOP: "sum"}})

    zone_ids = RunMacro("Model Zone IDs", Args)
    v_out = RunMacro("Model Frame By Zone", zone_ids, agg.hhtaz,
                     {agg.sum_WHH, agg.sum_WWKRS, agg.sum_WPOP})

    out = CreateObject("Table", {Fields: {
        {FieldName: "TAZ", Type: "Integer", Description: "Zone"},
        {FieldName: "TOTHH", Type: "Real", Decimals: 4, Description: "Households, expanded"},
        {FieldName: "WKRS", Type: "Real", Decimals: 4, Description: "Workers, expanded"},
        {FieldName: "POP", Type: "Real", Decimals: 4, Description: "Population, expanded"}}})
    out.AddRows({EmptyRows: zone_ids.length})
    out.TAZ = zone_ids
    out.TOTHH = v_out[1]
    out.WKRS = v_out[2]
    out.POP = v_out[3]
    out.Export({FileName: Args.ZonalHHSums})

    RunMacro("Model Close Text Table", "rawhh")   // D-39
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 7, lines 544-620. Students and employment by zone from the parcel
// file, with the household sums passed through from step 6.
// ---------------------------------------------------------------------------
Macro "Init Zonal Employment" (Args)
    parcel_fields = {"stugrd_p", "stuhgh_p", "stuuni_p", "empedu_p", "empfoo_p",
                     "empgov_p", "empind_p", "empmed_p", "empofc_p", "empret_p",
                     "empsvc_p", "empoth_p", "emptot_p"}

    parcels = RunMacro("Model Open Text Table", "rawparcel2", Args.RawParcels, ",")
    have = parcels.GetFieldNames()
    for f in parcel_fields + {"taz_p"} do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("Init Zonal Employment: the parcel file has no '" + f +
                       "' column.")
    end

    stats = null
    for f in parcel_fields do
        stats.(f) = "sum"
    end
    agg = parcels.Aggregate({GroupBy: "taz_p", FieldStats: stats})

    zone_ids = RunMacro("Model Zone IDs", Args)
    cols = null
    for f in parcel_fields do
        cols = cols + {agg.("sum_" + f)}
    end
    v_par = RunMacro("Model Frame By Zone", zone_ids, agg.taz_p, cols)

    hhsums = CreateObject("Table", {FileName: Args.ZonalHHSums})
    v_hh = RunMacro("Model Frame By Zone", zone_ids, hhsums.TAZ,
                    {hhsums.TOTHH, hhsums.WKRS, hhsums.POP})

    // Cube's column order at line 603: zone, tothh, wkrs, the 13 parcel sums,
    // then population last.
    fields = {{FieldName: "TAZ", Type: "Integer"},
              {FieldName: "TOTHH", Type: "Real", Decimals: 4},
              {FieldName: "WKRS", Type: "Real", Decimals: 4}}
    for f in parcel_fields do
        fields = fields + {{FieldName: RunMacro("Init Sum Field Name", f),
                            Type: "Real", Decimals: 4}}
    end
    fields = fields + {{FieldName: "POP", Type: "Real", Decimals: 4}}

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: zone_ids.length})
    out.TAZ = zone_ids
    out.TOTHH = v_hh[1]
    out.WKRS = v_hh[2]
    for i = 1 to parcel_fields.length do
        out.(RunMacro("Init Sum Field Name", parcel_fields[i])) = v_par[i]
    end
    out.POP = v_hh[3]
    out.Export({FileName: Args.ZonalSummary15})

    RunMacro("Model Close Text Table", "rawparcel2")   // D-39
    Return(1)
endMacro


// "stugrd_p" -> "STUGRD". The parcel file's `_p` suffix means "per parcel",
// which a zonal total is not.
Macro "Init Sum Field Name" (parcel_field)
    Return(Upper(Substring(parcel_field, 1, StringLength(parcel_field) - 2)))
endMacro


