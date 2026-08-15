// SACSIM23 conversion -- Cube's railt / commt cores, and the must-use-mode mask
//
// SIDE-EFFECTFUL, IN PLACE, on every skim matrix tnw5_skim.rsc wrote. Run it
// once after tnw5, and re-run tnw5 before re-running it: it is NOT idempotent
// in the sense that matters, because it DROPS the per-mode cores it consumes.
//
// RUN ORDER
//   tnw5_skim.rsc      (with tnw4, via the .lst -- see that file)
//   tnw6_mask.rsc      <- this file, and it runs standalone
//
// TWO JOBS, and the second is the one that needs justifying.
//
// 1. AGGREGATE the per-mode in-vehicle cores into Cube's `railt` and `commt`.
//    Cube skims mw[02]=timea(0,1) and mw[03]=timea(0,2), one number per CUBE
//    mode. A TransCAD mode here is a (Cube mode, fare system) PAIR, so each of
//    Cube's numbers is the SUM over a group of our modes. The per-mode cores
//    are dropped afterwards: they are a means, not an output, and keeping them
//    would inflate every matrix by about half again.
//
// 2. APPLY THE ZERO-IVT MASK on the two path types that carry a MUSTUSEMODE.
//    Where the required mode group has no in-vehicle time, every core for that
//    O-D pair is set to zero.
//
// WHY THE MASK IS A REPRODUCTION AND NOT AN IMPROVEMENT
//
// This was checked against Bentley's own PT reference rather than inferred,
// because the conversion's whole value rests on matching Cube even where Cube
// is wrong. Two statements settle it, and they agree:
//
//   "The route-enumeration process only outputs routes that use a specified
//    must-use mode at some point in the trip. The process enumerates routes if
//    at least one line in the bundle uses the specified mode. THE
//    ROUTE-EVALUATION PROCESS ELIMINATES ROUTES THAT DO NOT USE THE SPECIFIED
//    TRANSIT MODE."
//
//   "If routes have a must-use mode, the route-evaluation process CHECKS TO
//    ENSURE THAT ALL ROUTES SATISFY THE CONDITION. (The route-enumeration
//    process only ensures that at least one line in a transit-leg bundle
//    satisfies the condition.)"
//
// So every route Cube reports on a must-use path type USES the required mode.
// A pair with no such route has NO routes, and Cube writes zero -- which is
// also Cube's own no-service signal, since a zero in-vehicle time zeroes the
// whole vector for that pair.
//
// **Cube does NOT fall back to a bus-only path on a rail skim.** The fallback
// is real but it lives BETWEEN Cube's two stages: enumeration keeps a bundle
// if ANY line in it uses the mode, and evaluation then deletes the routes that
// do not. TransCAD's mode priority reproduces stage one and has no stage two,
// which is exactly the hole this file fills. Priority alone would report a
// bus path in a matrix labelled rail; Cube never does.
//
// WHAT IS STILL NOT REPRODUCED, and it is not small. Cube bounds must-use
// enumeration by a COST CUTOFF of min(SPREAD, GCost(min) + MUMEXTRACOST),
// where GCost(min) is the cost of the best route over ALL modes. SACSIM codes
// SPREADFACT 1.10 and SPREADCONST 10 and no MUMEXTRACOST, so the cutoff is
// max(GCost*1.10, GCost+10) -- a rail route more than ten percent or ten
// minutes worse than the best all-mode route is never enumerated at all.
// Nothing here expresses that, so our must-use skims will carry rail paths
// Cube would have rejected as too expensive, on pairs where Cube writes zero.
// That is ROADMAP 4.4's cost-band-versus-wait-fraction gap, and the mask does
// not close it: the mask removes pairs with NO service on the mode, not pairs
// whose service is too slow to qualify.
//
// WHICH CLASSES GET MASKED IS READ OFF THE MODE TABLE, not listed here. A
// net-definition column marks a required mode with a PRIORITY of 2, so a class
// whose column contains a 2 has a MUSTUSEMODE and one whose column does not
// has none. `onlyloc` is built by DELETION and takes no mask; `walk` restricts
// nothing. That keeps this file correct if a future deck changes the path
// types.

Macro "SACSIM TNW 6 Mask"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    periods = {"am4", "md6", "pm3", "ev2", "ni9"}
    classes = {"onlyloc", "mustlrt", "mustcom", "walk"}

    report = "PROBE SACSIM tnw mask"
    for i = 1 to n_scen do
        for p = 1 to periods.length do
            for c = 1 to classes.length do
                report = report + "\n" +
                         RunMacro("SACSIM TNW 6 One", v_name[i], v_dir[i],
                                  p, periods[p], classes[c])
            end
        end
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM tnw mask"})

endMacro


Macro "SACSIM TNW 6 One" (label, scen, period, pname, class)

    mtbl = scen + "\\input\\transit\\mode_table.bin"
    mtx  = scen + "\\output\\transit\\skims\\skim_" + pname + "_" + class + ".mtx"

    for f in {mtbl, mtx} do
        if GetFileInfo(f) = null then Throw(label + " " + pname + " " + class +
                                            ": missing " + f)
    end

    // ---- read the mode table -----------------------------------------------
    mt = CreateObject("Table", {FileName: mtbl, ReadOnly: true})
    v_nm = mt.Mode_Name
    v_cm = mt.CUBE_MODE
    v_tp = mt.TYPE
    v_use = mt.("MODEUSED_" + RunMacro("SACSIM TNW 6 Suffix", class))
    v_if  = mt.("IMP_FLD" + String(period))
    mt = null

    // Cube's two per-mode skims, by CUBE mode number: 1 Guideway, 2 Commuter.
    rail_cores = null
    comm_cores = null
    required   = null
    for i = 1 to v_nm.length do
        if Trim(v_tp[i]) <> "T" then continue
        nm = Trim(v_nm[i])
        // The core comes back named "<field> (<MODE_NAME>)", NOT the
        // "<MODE_NAME>.<field>" spelling used to request it. The field is the
        // mode's OWN IMP_FLD for this period, since S-09 gave each mode a
        // TIMEFAC-scaled link time rather than a shared "TransitTime".
        core = Trim(v_if[i]) + " (" + nm + ")"
        if v_cm[i] = 1 then rail_cores = rail_cores + {core}
        if v_cm[i] = 2 then comm_cores = comm_cores + {core}
        // A priority of 2 in this class's column IS the MUSTUSEMODE.
        if v_use[i] = 2 then required = required + {core}
    end

    m = CreateObject("Matrix", mtx)
    have = m.GetCoreNames()

    // ---- railt and commt ---------------------------------------------------
    n_rail = RunMacro("SACSIM TNW 6 Sum", m, have, rail_cores, "railt")
    n_comm = RunMacro("SACSIM TNW 6 Sum", m, have, comm_cores, "commt")

    // ---- the mask ----------------------------------------------------------
    // Cube's required mode is a CUBE mode, so the test is against that mode's
    // aggregate rather than against any single TransCAD mode: a path using any
    // fare system within the required Cube mode satisfies the condition, which
    // is what makes several priority modes disjunctive in the first place.
    // RUNNING THIS TWICE ON THE SAME MATRIX WOULD DESTROY IT, so it refuses.
    // The second pass finds no per-mode cores (the first pass dropped them),
    // rebuilds the required-mode aggregate as ALL ZEROS, and then masks every
    // pair against a core that is zero everywhere -- blanking the entire
    // matrix, with `Run()` reporting success. Re-run tnw5 for a cell before
    // re-running this on it.
    if required <> null and n_rail = 0 and n_comm = 0
        then Throw(label + " " + pname + " " + class +
                   ": the per-mode cores are absent, so the required-mode " +
                   "aggregate is all zeros and masking would blank the whole " +
                   "matrix. Re-run tnw5_skim.rsc for this cell first.")

    n_masked = 0
    if required <> null then do
        // Every required core belongs to one Cube mode by construction, so the
        // aggregate to test is whichever of railt / commt that mode built.
        testcore = "railt"
        for i = 1 to v_nm.length do
            if Trim(v_tp[i]) = "T" and v_use[i] = 2 and v_cm[i] = 2
                then testcore = "commt"
        end

        cores = m.GetCoreNames()
        for nm in cores do
            if nm = testcore then continue
            m.(nm) := if m.(testcore) > 0 then m.(nm) else 0
        end

        // Count the pairs the mask removed, read off in-vehicle time: a pair
        // that had transit service and now has none is one the mask blanked.
        v = m.GetVector({Core: "In-Vehicle Time", Marginal: "Row Sum"})
        a = v2a(v)
        n_masked = 0
        for x in a do
            if x = null or x = 0 then n_masked = n_masked + 1
        end
    end

    // The per-mode cores are consumed, not delivered. Cube reports railt and
    // commt; the (Cube mode, fare system) decomposition is our own device.
    // "TransitTime (" is THIRTEEN characters. Counting it wrong costs nothing
    // visible: the match simply never fires and the cores stay, so the matrix
    // is merely fat rather than wrong.
    // Anything of the form "TT_<n> (<mode>)" is a per-mode core consumed into
    // railt / commt. Matching on the "TT_" prefix rather than a single field
    // name is what makes this survive the S-09 split, where the field differs
    // per mode and per period.
    drop = null
    for nm in m.GetCoreNames() do
        if Left(nm, 3) = "TT_" then drop = drop + {nm}
    end
    if drop <> null then m.DropCores(drop)

    m = null
    sz = GetFileInfo(mtx)

    line = label + " " + pname + " " + class +
           ": railt from " + String(n_rail) + " modes" +
           ", commt from " + String(n_comm)
    if required = null
        then line = line + "   no MUSTUSEMODE, unmasked"
        else line = line + "   MASKED, empty origin rows now " + String(n_masked)
    line = line + "   .mtx " + String(sz[6]) + " bytes"

    Return(line)

endMacro


// The mode table's net-def column suffix for a path type. Kept in one place so
// the naming lives beside tnw1d_mode_table.py's PATH_TYPES and nowhere else.
Macro "SACSIM TNW 6 Suffix" (class)
    if class = "onlyloc" then Return("LOC")
    if class = "mustlrt" then Return("LRT")
    if class = "mustcom" then Return("COM")
    if class = "walk"    then Return("ALL")
    Throw("no net-def column known for path type '" + class + "'")
endMacro


// Sum a group of per-mode cores into one named core. Returns how many members
// were actually present, which is the number to watch: a group that comes back
// EMPTY means the skim did not carry the per-mode variables, and the resulting
// all-zero core would then mask everything.
Macro "SACSIM TNW 6 Sum" (m, have, group, outname)

    present = null
    for c in group do
        for h in have do
            if h = c then present = present + {c}
        end
    end

    if ArrayPosition(have, {outname}, ) = 0 then m.AddCores({outname})
    m.(outname) := 0
    for c in present do
        m.(outname) := m.(outname) + m.(c)
    end

    if present = null then Return(0)
    Return(present.length)

endMacro
