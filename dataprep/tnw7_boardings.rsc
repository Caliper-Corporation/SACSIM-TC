// SACSIM23 conversion -- Cube's boarding cores: brds, rabrds, cobrds
//
// SIDE-EFFECTFUL, IN PLACE, on every skim matrix. Runs AFTER tnw6_mask.rsc.
//
// RUN ORDER
//   tnw5_skim.rsc      (with tnw4, via the .lst -- see that file)
//   tnw6_mask.rsc      railt / commt, and the must-use-mode mask
//   tnw7_boardings.rsc <- this file, and it runs standalone
//
// IT IS IDEMPOTENT, WHICH tnw6 IS NOT. Every core it writes is recomputed
// from cores it does NOT consume (Number of Transfers, In-Vehicle Time,
// railt, commt), so running it twice produces the same answer. That is worth
// stating because its immediate predecessor is the opposite: tnw6 destroys
// the per-mode cores it reads and blanks the matrix if run twice.
//
// WHY THESE CORES CANNOT SIMPLY BE SKIMMED
// Cube reports boardings per path; TransCAD's pathfinder has no boarding-count
// skim variable at all. So they are RECONSTRUCTED, and the honest part of this
// file is which cells it refuses to fill.
//
// brds -- TOTAL BOARDINGS = transfers + 1, and this is EXACT
// ----------------------------------------------------------
// It is Cube's own identity, not an approximation: a path with n transfers
// boarded n+1 times, by definition of a transfer.
//
// **BUT ONLY WHERE THERE IS A PATH.** On an unconnected or masked pair the
// transfer count is 0, and `0 + 1` would declare one boarding on a pair with
// no service at all --
// silently, on every such cell, in a core that otherwise looks right. The
// connectivity test is In-Vehicle Time > 0, which is exact here because
// PermitWalkOnly is false on every class: a path that exists must ride
// something.
//
// rabrds / cobrds -- BY MODE, and mostly KNOWN
// ---------------------------------------------
// Cube splits boardings by its own mode 1 (Guideway/rail) and mode 2
// (Commuter). We have no per-mode boarding count, only per-mode in-vehicle
// TIME, aggregated by tnw6 into railt and commt. From those, three cases are
// CERTAIN and one is not:
//
//   In-Vehicle Time = 0   -> 0.  No path, so no boardings of any kind.
//   railt = 0             -> 0.  The path rides no rail at all, so it boarded
//                                rail zero times. Certain, and it is the case
//                                the original note missed by describing only
//                                the "carries ALL the time" case.
//   railt = In-Vehicle Time -> brds.  Every minute ridden was rail, so every
//                                boarding was a rail boarding.
//   0 < railt < IVT       -> UNKNOWN. A mixed path boarded rail at least once
//                                and fewer than brds times, and nothing in the
//                                skim says how many. LEFT NULL.
//
// **THE UNKNOWN CELLS ARE NOT FILLED BY ALLOCATION.** Splitting brds in
// proportion to time would produce a full, plausible, fractional core that
// nobody could distinguish from a measured one. A null says "not known"; a
// number says "this many", and only one of those is true. Coverage is printed
// per cell so a partly-filled core is never read as complete.
//
// The comparison uses a tolerance rather than equality because railt is a SUM
// of per-mode cores while In-Vehicle Time comes from the engine, so the two
// agree mathematically and can differ in the last bits.

Macro "SACSIM TNW 7 Boardings"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    periods = {{1, "am4"}, {2, "md6"}, {3, "pm3"}, {4, "ev2"}, {5, "ni9"}}
    classes = {"onlyloc", "mustlrt", "mustcom", "walk"}

    // THE COVERAGE GOES TO A FILE, NOT ONLY TO THE DIALOG. Sixty lines do not
    // survive a ShowMessage capture -- measured, it truncated at seven -- and
    // the coverage is the whole point of the exercise: a partly-filled core
    // read as complete is the failure this stage exists to prevent.
    path = RunMacro("SACSIM TNW 7 Report Path")
    if GetFileInfo(path) <> null
        then Throw("report exists: " + path + "\nReports are KEPT, not " +
                   "overwritten. Move or rename the earlier one.")

    lines = {"Boarding cores: coverage per scenario / period / class",
             "Written by tnw7_boardings.rsc at " + GetDateAndTime(),
             "",
             "brds = Number of Transfers + 1 on served pairs, 0 elsewhere.",
             "rabrds / cobrds are filled ONLY where certain: no path, or the",
             "group rides nothing, or the group rides everything. Mixed paths",
             "are left NULL and are NOT allocated. 'unknown' counts those.",
             ""}

    for i = 1 to n_scen do
        for p = 1 to periods.length do
            for c = 1 to classes.length do
                lines = lines + {RunMacro("SACSIM TNW 7 One", v_name[i],
                                          v_dir[i], periods[p][1],
                                          periods[p][2], classes[c])}
            end
        end
    end

    // OpenFile / WriteLine / CloseFile are Tier-2 legacy and the tier check
    // flags them. DELIBERATE ESCAPE HATCH: there is no Tier-1 API for writing
    // a plain text file -- the Table class writes tables, not prose -- and
    // `validation/pf_readback.rsc` already takes the same route for the same
    // reason. The alternative would be to emit the coverage as a .bin, which
    // makes a human-readable log unreadable to gain nothing.
    f = OpenFile(path, "w")
    for L in lines do
        WriteLine(f, L)
    end
    CloseFile(f)

    ShowMessage("PROBE SACSIM tnw boardings\n" + String(lines.length - 8) +
                " cells done\nreport -> " + path, ,
                {Caption: "Debug: SACSIM tnw boardings"})

endMacro


// validation\boarding_cores_<yyyy-mm-dd>.txt. GetDateAndTime returns the
// fixed-width form "Wed Oct 19 10:48:42 1994", so the parts are sliced by
// position and the month name mapped; there is no ISO date function.
Macro "SACSIM TNW 7 Report Path"

    t = GetDateAndTime()
    mons = {"Jan", "Feb", "Mar", "Apr", "May", "Jun",
            "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}
    mn = Substring(t, 5, 3)
    mnum = 0
    for i = 1 to 12 do
        if mons[i] = mn then mnum = i
    end
    mm = String(mnum)
    if mnum < 10 then mm = "0" + mm

    dd = Substring(t, 9, 2)
    if Substring(dd, 1, 1) = " " then dd = "0" + Substring(dd, 2, 1)
    yy = Substring(t, 21, 4)

    Return("C:\\projects\\SACOG\\converted_model\\validation\\" +
           "boarding_cores_" + yy + "-" + mm + "-" + dd + ".txt")

endMacro


Macro "SACSIM TNW 7 One" (label, scen, period, pname, class)

    mtx = scen + "\\output\\transit\\skims\\skim_" + pname + "_" + class +
          ".mtx"
    Return(RunMacro("SACSIM TNW 7 Core", label + " " + pname + " " + class,
                    mtx))

endMacro


// `mtx` is named rather than derived so this can be pointed at a COPY while
// it is being developed or checked, without touching a production skim.
Macro "SACSIM TNW 7 Core" (label, mtx)

    if GetFileInfo(mtx) = null then Return(label + ": MISSING " + mtx)

    m = CreateObject("Matrix", mtx)
    have = m.GetCoreNames()

    need = {"Number of Transfers", "In-Vehicle Time", "railt", "commt"}
    for n in need do
        if ArrayPosition(have, {n}, ) = 0 then do
            m = null
            Return(label + ": missing core '" + n + "' -- run tnw6 first")
        end
    end

    tol = 0.000001

    // ---- brds: exact on connected pairs, 0 where there is no path ----------
    if ArrayPosition(m.GetCoreNames(), {"brds"}, ) = 0
        then m.AddCores({"brds"})
    m.("brds") := if m.("In-Vehicle Time") > 0
                  then m.("Number of Transfers") + 1
                  else 0

    // ---- rabrds / cobrds: filled only where the answer is certain ----------
    // A fresh core's fill value is not documented, so the unknown region is
    // set EXPLICITLY to null rather than relied on to arrive that way.
    n_rail_known = RunMacro("SACSIM TNW 7 ByMode", m, "railt", "rabrds", tol)
    n_comm_known = RunMacro("SACSIM TNW 7 ByMode", m, "commt", "cobrds", tol)

    n_cells = RunMacro("SACSIM TNW 7 Count", m, "brds", "> -1")

    m = null

    Return(label + ": cells " + String(n_cells) +
           "  rabrds known " + String(n_rail_known) +
           "  cobrds known " + String(n_comm_known) +
           "  unknown " + String(n_cells - n_rail_known) + " / " +
           String(n_cells - n_comm_known))

endMacro


// One mode group's boarding core. Returns the number of cells it could fill.
Macro "SACSIM TNW 7 ByMode" (m, timecore, outcore, tol)

    if ArrayPosition(m.GetCoreNames(), {outcore}, ) = 0
        then m.AddCores({outcore})

    // TEST FOR THE GROUP POSITIVELY (`> 0`), NEVER WITH `<= 0`. An earlier
    // version wrote the certain-zero branch as `timecore <= 0` and it did not
    // fire: 3,512,967 of 3,571,637 served pairs came back UNKNOWN, when most
    // paths in a bus-dominated network ride no rail at all and are the easiest
    // cells to be certain about. Rewriting the same rule as `> 0` with the
    // branches swapped fixed it, and the counts then reconciled exactly
    // (measured, 2020 am4 walk).
    //
    // Two facts behind it, both measured rather than assumed, because the
    // obvious explanation is the wrong one:
    //   * railt / commt are NULL only where there is NO PATH. On a served pair
    //     that rides no rail they are a genuine 0 -- non-null cells 3,571,637
    //     equalled the served-pair count exactly, while positive cells were
    //     1,881,066.
    //   * so this was NOT null propagation through tnw6's addition. It is the
    //     `<=` comparison itself failing to classify those cells on a matrix
    //     currency. Do not write `<= 0` against a core here.
    //
    // `_grp` collapses null and 0 into the same honest answer: this group
    // carries no ride time on this pair. That covers the no-path case too,
    // where these cores really are null.
    grp = "_tnw7_grp"
    alls = "_tnw7_all"
    for c in {grp, alls} do
        if ArrayPosition(m.GetCoreNames(), {c}, ) = 0 then m.AddCores({c})
    end
    m.(grp)  := if m.(timecore) > 0 then 1 else 0
    m.(alls) := if m.(grp) = 1 and m.("In-Vehicle Time") - m.(timecore) < tol
                then 1 else 0

    // Start from "not known", so any cell the rules below do not reach stays
    // a null rather than inheriting whatever AddCores happened to leave.
    m.(outcore) := null
    // Certain zero: no path at all, or a path that never rides this group.
    m.(outcore) := if m.("In-Vehicle Time") > 0 and m.(grp) = 1
                   then m.(outcore) else 0
    // Certain full: every ridden minute belongs to this group.
    m.(outcore) := if m.(alls) = 1 then m.("brds") else m.(outcore)

    m.DropCores({grp, alls})
    Return(RunMacro("SACSIM TNW 7 Count", m, outcore, "> -1"))

endMacro


// Count the cells of a core satisfying a comparison, via a scratch indicator
// core summed over its row marginal. A null fails every comparison, which is
// what makes "> -1" a count of the NON-NULL cells.
Macro "SACSIM TNW 7 Count" (m, core, cmp)

    tmp = "_tnw7_count"
    if ArrayPosition(m.GetCoreNames(), {tmp}, ) = 0 then m.AddCores({tmp})
    m.(tmp) := 0
    m.(tmp) := if m.(core) > -1 then 1 else 0

    a = v2a(m.GetVector({Core: tmp, Marginal: "Row Sum"}))
    n = 0
    for x in a do
        n = n + nz(x)
    end
    m.DropCores({tmp})
    Return(r2i(n))

endMacro
