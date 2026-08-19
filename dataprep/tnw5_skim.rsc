// SACSIM23 conversion -- the transit skims
//
// SIDE-EFFECTFUL, FOR EVERY SCENARIO x PERIOD x PATH TYPE: writes one .mtx
// under <scen>\output\transit\skims\.
//
// Reproduces Cube step 12, which fans one PT run across four factor files and
// writes four matrices per period:
//
//     mato[1]  skim.tran.<prd>.onlyloc.mat     PTfactor.onlyloc.txt
//     mato[2]  skim.tran.<prd>.mustrail.mat    PTfactor.mustlrt.txt
//     mato[3]  skim.tran.<prd>.mustcomm.mat    PTfactor.mustcom.txt
//     mato[4]  skim.tran.<prd>.mat             PTfactor.txt
//
// THIS FILE MUST BE COMPILED ALONGSIDE tnw4_pathfinder.rsc, not on its own.
// It calls "SACSIM TNW 4 One" to point each network at one user class before
// skimming it, and that macro is the single owner of the pathfinder settings.
// Duplicating the configuration here so the file could stand alone is exactly
// the drift this avoids: two copies of a calibrated parameter set diverge
// silently, and the run succeeds against whichever one it read.
//
//     rscc.exe -c -u <scratch>\tnw.dbd @<scratch>\tnw.lst
//     gisdk_native.py run "SACSIM TNW 5 Skim" --db <scratch>\tnw.dbd
//
// where tnw.lst names tnw4_pathfinder.rsc then this file.
//
// COMPILING THIS FILE NOW ALSO REQUIRES `src\Utilities.rsc` IN THE `.lst`.
// On 2026-08-19 the pathfinder configuration moved out of tnw4 and into
// `Model Transit Pathfinder` there, so that `src\TransitSkimming.rsc` and
// this chain share one copy of the calibrated set. `rscc` cannot see through
// `RunMacro`, and a missing macro returns NULL rather than erroring, so
// omitting it produces a pathfinder that silently did nothing.
//
// WHY THE PATHFINDER RE-RUNS ONCE PER CLASS. A transit network carries ONE
// current user class and the skimmer follows it, so each of Cube's four path
// types needs its own pass.
//
// THERE IS A ONE-CALL REPLACEMENT FOR THIS WHOLE LOOP AND WE CANNOT USE IT
// YET. Network.PublicTransportSkims.AddSkimClass takes a ClassName per skim
// and emits one matrix per class from a single run. It is fully documented,
// and it is NOT AVAILABLE IN TRANSCAD BUILD 10.0.40755 OR EARLIER (tested
// 2026-08-14, which answers `Object macro "AddSkimClass" not found`). It is
// present in a development build dated 2026-08-12.
//
// The conversion deliberately targets the RELEASED build SACOG can run, so the
// loop stays. Do not read the dev observation as "10.x will never have it":
// development work feeds into specific released builds, so a released 10.x
// newer than the one tested may already carry it. Check with
// `GetProgram()[4]`, which returns the build number, before assuming either
// way -- and if it IS available, collapse this macro into one AddSkimClass
// call per period. That also makes this file standalone again, since the only
// reason it needs tnw4 compiled alongside it is the per-class re-run below.
//
// THE O-D SET IS EVERY ZONE NODE, 1..2999, and deliberately NOT the 31..2999
// the pathfinder designates as centroids. Cube writes its skim over the whole
// zone system, and zones 1-30 -- the external stations -- come out EMPTY
// because its access GENERATE starts at node 31. Filtering them here would
// produce a 2,285-row matrix against a 2,315-zone system, and every downstream
// join would have to know about the difference.
//
// WHAT CUBE SKIMS AND WHAT COMES BACK
//
//   Cube                       here
//   mw01 timea(0,tmodes)       In-Vehicle Time
//   mw02 timea(0,1)            -- per-mode, see below
//   mw03 timea(0,2)            -- per-mode, see below
//   mw04 timea(0,12,-17)       Access + Egress + Transfer Walk Time, summed
//   mw05 iwaita(0)             Initial Wait Time
//   mw06 xwaita(0)             Transfer Wait Time
//   mw07 farea(0,tmodes)       Fare
//   mw08 brdings(0,tmodes)     NOTHING -- reconstruct as transfers + 1
//   mw09 brdings(0,1)          NOTHING
//   mw10 brdings(0,2)          NOTHING
//   mw11 compcost(0)           Generalized Cost
//
// A pathfinder skim has NO boarding variable at all, per mode or in total.
// Total boardings is Cube's own identity `transfers + 1`, exact to stored
// precision, and the per-mode split is recoverable only where one mode group
// carries all the in-vehicle time. Both are downstream of this file.
//
// mw02 and mw03 need per-mode in-vehicle time, which comes from the QUALIFIED
// skim variable "<MODE_NAME>.TransitTime" -- not from the SkimModes property,
// a different mechanism that has been measured never to decompose. Because a
// TransCAD mode here is a (Cube mode, fare system) pair, Cube's mode 1 core is
// the SUM over every mode whose CUBE_MODE is 1. That is a second pass and is
// not in this file yet.

Macro "SACSIM TNW 5 Skim"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    periods = {"am4", "md6", "pm3", "ev2", "ni9"}
    // Cube's FACTORI[1..4] order, so class i corresponds to its mato[i].
    classes = {"onlyloc", "mustlrt", "mustcom", "walk"}

    report = "PROBE SACSIM tnw skim"
    for i = 1 to n_scen do
        for p = 1 to periods.length do
            for c = 1 to classes.length do
                report = report + "\n" +
                         RunMacro("SACSIM TNW 5 One", v_name[i], v_dir[i],
                                  p, periods[p], classes[c])
            end
        end
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM tnw skim"})

endMacro


// THE PRODUCTION ENTRY POINT: the scenario's own skims directory, and the
// calibrated pathfinder with no overrides.
Macro "SACSIM TNW 5 One" (label, scen, period, pname, class)

    out_dir = scen + "\\output\\transit\\skims\\"
    mtx     = out_dir + "skim_" + pname + "_" + class + ".mtx"

    Return(RunMacro("SACSIM TNW 5 Core", label, scen, period, pname, class,
                    mtx, null))

endMacro


// `mtx` names the output matrix and `over` is the pathfinder override array
// documented in tnw4_pathfinder.rsc. A CALIBRATION SWEEP writes to its own
// directory so a measurement can never leave the production skims in a swept
// state -- and so it need not run tnw6_mask.rsc, which is destructive on a
// second pass.
Macro "SACSIM TNW 5 Core" (label, scen, period, pname, class, mtx, over)

    rts     = scen + "\\input\\transit\\rts\\TransitRoutes.rts"
    mtbl    = scen + "\\input\\transit\\mode_table.bin"
    tnw     = scen + "\\output\\transit\\transit_" + pname + ".tnw"
    out_dir = SplitPath(mtx)
    out_dir = out_dir[1] + out_dir[2]

    if GetDirectoryInfo(out_dir, "Directory") = null then CreateDirectory(out_dir)

    // Point the network at this class. This RE-APPLIES the whole pathfinder
    // configuration, which is the point: the object starts from platform
    // defaults, so anything less would write those defaults over every setting
    // and report success doing it.
    pf = RunMacro("SACSIM TNW 4 Core", label, scen, period, pname, class, over)

    obj = CreateObject("Network.PublicTransportSkims")
    obj.Method            = "PF"
    obj.LayerRS           = rts
    obj.Network           = tnw
    obj.SkimByNodes       = true
    obj.OriginFilter      = "ID <= 2999"
    obj.DestinationFilter = "ID <= 2999"

    skimvars = {"Generalized Cost",
                "Total Time",
                "In-Vehicle Time",
                "Initial Wait Time",
                "Transfer Wait Time",
                "Transfer Penalty Time",
                "Access Walk Time",
                "Egress Walk Time",
                "Transfer Walk Time",
                "Dwelling Time",
                "In-Vehicle Distance",
                "Number of Transfers",
                "Fare"}

    // ---- per-mode in-vehicle time, for Cube's railt and commt -------------
    // Cube skims timea(0,1) and timea(0,2) in EVERY path type, so both are
    // needed on all four classes and not only where a mode is required.
    //
    // The mechanism is the QUALIFIED skim variable "<MODE_NAME>.<link field>",
    // NOT the SkimModes property, which is a different mechanism that has been
    // measured never to decompose. It keys on the ROUTE's mode, so it
    // separates modes that share links, which a per-mode link field cannot.
    //
    // A TransCAD mode here is a (Cube mode, fare system) pair, so a Cube-mode
    // core is the SUM over a GROUP of these. The group members are read off
    // the mode table rather than listed, because the ids and the membership
    // differ per scenario -- 2035 and 2050 carry an L_RTLRT that 2020 has not.
    // tnw6_mask.rsc does the summing and then drops these.
    // THE QUALIFIER NAMES THE MODE'S OWN LINK FIELD, not "TransitTime". Since
    // S-09 each mode reads its in-vehicle time from a TT_<n> field carrying
    // Cube's TIMEFAC, so asking for "<mode>.TransitTime" would return the
    // UNFACTORED time -- the exact error S-09 exists to fix, reintroduced in
    // the one place it would look right.
    mt = CreateObject("Table", {FileName: mtbl, ReadOnly: true})
    v_nm  = mt.Mode_Name
    v_cm  = mt.CUBE_MODE
    v_tp  = mt.TYPE
    v_if  = mt.("IMP_FLD" + String(period))
    mt = null
    n_permode = 0
    for i = 1 to v_nm.length do
        if Trim(v_tp[i]) <> "T" then continue
        // Cube's own two: mode 1 Guideway (railt), mode 2 Commuter (commt).
        if v_cm[i] = 1 or v_cm[i] = 2 then do
            skimvars = skimvars + {Trim(v_nm[i]) + "." + Trim(v_if[i])}
            n_permode = n_permode + 1
        end
    end

    obj.SkimVariables = skimvars

    obj.OutputMatrix({MatrixFile: mtx,
                      MatrixLabel: "SACSIM " + label + " " + pname + " " + class,
                      Compression: true})

    ok = obj.Run()
    if !ok then Throw(label + " " + pname + " " + class + ": skim Run failed")

    // CONNECTIVITY IS THE NUMBER THAT MATTERS HERE, and it is read off the
    // in-vehicle core rather than off any total: a pair with zero in-vehicle
    // time was not served by transit, whatever else its vector says. Counting
    // ORIGINS rather than pairs is deliberate -- a pair count cannot say which
    // END is failing, and an access cap that binds one way produces zones with
    // hundreds of inbound connections and exactly zero outbound.
    m = obj.GetTaskResults().MatrixObj
    if m = null then Throw(label + " " + pname + " " + class + ": no matrix")

    v_ivt = m.GetVector({Core: "In-Vehicle Time", Marginal: "Row Sum"})
    a = v2a(v_ivt)
    n_o = 0
    for x in a do
        if x <> null and x > 0 then n_o = n_o + 1
    end

    v_col = m.GetVector({Core: "In-Vehicle Time", Marginal: "Column Sum"})
    a = v2a(v_col)
    n_d = 0
    for x in a do
        if x <> null and x > 0 then n_d = n_d + 1
    end

    obj = null
    sz = GetFileInfo(mtx)

    line = label + " " + pname + " " + class +
           ": zones as origin " + String(n_o) +
           ", as destination " + String(n_d) +
           "   per-mode cores " + String(n_permode) +
           "   .mtx " + String(sz[6]) + " bytes"
    // Symmetry is the cheap tell. The supply is undirected here, so a gap
    // between the two counts is an access-or-egress asymmetry, not a shortage
    // of paths, and it is worth seeing before anything else is diagnosed.
    if n_o <> n_d then line = line + "   *** ASYMMETRIC ***"

    Return(line)

endMacro
