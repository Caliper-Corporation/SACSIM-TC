// SACSIM23 conversion -- the skim grid: one line per scenario x period x class
//
// READ-ONLY on the matrices: it opens each one, summarizes it, and writes a
// dated report. It adds no core and changes no cell, so it is safe to run at
// any point after tnw5 and safe to re-run.

//
// WHAT IT IS FOR. 2035 and 2050 have NO reference to score against -- the
// DaySim trip file that `score3_score.py` scores 2020 on is a 2020 run. So the
// horizon years cannot be scored, only DESCRIBED, and this is the description:
// coverage (how many zones the class reaches), the level-of-service totals,
// and the file size. It is what makes a claim like "2035's night commuter deck
// is thin" checkable instead of anecdotal.
//
// **THE POINT IS THAT ALL THREE SCENARIOS COME FROM ONE RUN.** Comparing a
// 2020 figure taken today against a 2050 figure taken three weeks and two
// parameter changes ago is how a conversion talks itself into a false finding.
//
// WHY THIS FILE EXISTS AT ALL, rather than a scratchpad macro: the previous
// grid (`skim_grid_2026-08-14.txt`) was produced by a probe that lived in a
// session scratchpad and did not survive it, so the numbers could be read and
// not reproduced. That is the same failure that got `pf_readback.rsc`
// promoted. A summary nobody can regenerate is an assertion, not a
// measurement.
//
// ORIGINS AND DESTS ARE COVERAGE, NOT MATRIX SIZE. Every matrix is 2315 x 2315.
// What varies is how many zones the class actually reaches, so a row counts as
// an origin when its in-vehicle time marginal is positive -- i.e. it can reach
// something by transit. A class that reaches fewer zones is not broken; the
// submode classes are restricted on purpose, and `onlyloc` deletes two Cube
// modes outright.
//
// Reports are KEPT, not overwritten -- an overwritten report is
// indistinguishable from one that was never run. Same rule as
// `report_out.py` on the Python side.

Macro "SACSIM Skim Grid"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    periods = {"am4", "md6", "pm3", "ev2", "ni9"}
    classes = {"onlyloc", "mustlrt", "mustcom", "walk"}

    path = RunMacro("SACSIM Grid Report Path")
    if GetFileInfo(path) <> null
        then Throw("report exists: " + path + "\nReports are KEPT, not " +
                   "overwritten. Move or rename the earlier one.")

    lines = {"PROBE skim grid summary",
             "written " + GetDateAndTime(),
             "",
             "origins / dests are ZONES REACHED (positive in-vehicle time " +
             "marginal), not matrix size -- every matrix is 2315 x 2315.",
             "brds is the reconstructed total-boardings core (S-13); it is " +
             "absent if tnw7 has not run.",
             "pairs is SERVED O-D pairs. It prints '-' on a MASKED class " +
             "(mustlrt, mustcom): tnw6 writes 0 into masked cells, which " +
             "destroys the nulls the count depends on.",
             "Use pairs, not origins, to compare service levels -- origins " +
             "saturate (a zone counts if it reaches ANYTHING).",
             "",
             "scen period class    origins dests       pairs      ivt_sum" +
             "     fare_sum     xfer_sum     brds_sum   MB"}

    n_done = 0
    for i = 1 to n_scen do
        for p = 1 to periods.length do
            for c = 1 to classes.length do
                L = RunMacro("SACSIM Grid One", v_name[i], v_dir[i],
                             periods[p], classes[c])
                lines = lines + {L}
                n_done = n_done + 1
            end
        end
    end

    f = OpenFile(path, "w")
    for L in lines do
        WriteLine(f, L)
    end
    CloseFile(f)

    ShowMessage("PROBE skim grid\n" + String(n_done) +
                " cells summarized\nreport -> " + path, ,
                {Caption: "Debug: SACSIM skim grid"})

endMacro


Macro "SACSIM Grid One" (label, scen, pname, class)

    mtx = scen + "\\output\\transit\\skims\\skim_" + pname + "_" + class +
          ".mtx"
    if GetFileInfo(mtx) = null
        then Return(label + " " + pname + " " + class + "  MISSING")

    // GetFileInfo returns EIGHT items and the size is item 6. Item 2 is the
    // file TYPE, a string, so reading it as the size fails at runtime with
    // "Wrong types to binary operator /" rather than a wrong number -- which
    // is the good outcome. tnw3 and tnw6 already use [6].
    info = GetFileInfo(mtx)
    mb = r2i(info[6] / 1048576)

    m = CreateObject("Matrix", mtx)
    have = m.GetCoreNames()

    // Coverage off the in-vehicle marginals: a zone counts when it can reach
    // (or be reached by) something on this class.
    origins = RunMacro("SACSIM Grid Count Positive", m, "In-Vehicle Time",
                       "Row Sum")
    dests   = RunMacro("SACSIM Grid Count Positive", m, "In-Vehicle Time",
                       "Column Sum")

    // SERVED PAIRS, and it is the column that actually answers "how much
    // service is there". ORIGINS AND DESTS SATURATE: a zone counts as an
    // origin if it can reach ANYTHING, so a network with twice the service
    // reports almost the same origin count. That is what made the onlyloc
    // jump between 2020 and the horizon years look unexplained -- coverage
    // read as flat (1933 -> 1993 origins) while the served-pair count and the
    // in-vehicle total both nearly doubled.
    //
    // "Row Count" counts NON-NULL cells, which equals the served pairs only
    // because In-Vehicle Time is null (not 0) on a pair with no path. That
    // was confirmed against an independently measured figure rather than
    // assumed -- 2020 am4 walk has 3,571,637 pairs with positive in-vehicle
    // time, counted cell by cell while the boarding cores were built.
    // THE COUNT IS NOT MEANINGFUL ON A MASKED CLASS, and it says so rather
    // than printing a number that looks like service. tnw6's mask writes a
    // literal 0 into every masked cell (`if testcore > 0 then core else 0`),
    // which DESTROYS the nulls that made the count a service measure -- so on
    // mustlrt and mustcom the count comes back as the whole matrix. That is
    // detected rather than hardcoded by class name: a count equal to every
    // cell means the nulls are gone, and the column prints "-".
    pairs = RunMacro("SACSIM Grid Sum", m, have, "In-Vehicle Time", "Row Count")
    nrows = m.GetVector({Core: "In-Vehicle Time", Marginal: "Row Sum"}).length
    ncols = m.GetVector({Core: "In-Vehicle Time",
                         Marginal: "Column Sum"}).length
    pairtxt = String(r2i(pairs))
    if pairs >= nrows * ncols then pairtxt = "-"

    ivt  = RunMacro("SACSIM Grid Sum", m, have, "In-Vehicle Time", )
    fare = RunMacro("SACSIM Grid Sum", m, have, "Fare", )
    xfer = RunMacro("SACSIM Grid Sum", m, have, "Number of Transfers", )
    brds = RunMacro("SACSIM Grid Sum", m, have, "brds", )
    m = null

    Return(label + " " + pname + " " + class + "  " +
           String(origins) + " " + String(dests) + "  " +
           pairtxt + "  " +
           String(Round(ivt, 1)) + "  " + String(Round(fare, 1)) + "  " +
           String(Round(xfer, 1)) + "  " + String(Round(brds, 1)) + "  " +
           String(mb))

endMacro


// Sum a core over its row marginal. Returns 0 when the core is absent, so a
// matrix that predates a core does not abort the whole grid.
Macro "SACSIM Grid Sum" (m, have, core, marginal)

    if ArrayPosition(have, {core}, ) = 0 then Return(0)
    if marginal = null then marginal = "Row Sum"
    a = v2a(m.GetVector({Core: core, Marginal: marginal}))
    n = 0
    for x in a do
        n = n + nz(x)
    end
    Return(n)

endMacro


Macro "SACSIM Grid Count Positive" (m, core, marginal)

    a = v2a(m.GetVector({Core: core, Marginal: marginal}))
    n = 0
    for x in a do
        if nz(x) > 0 then n = n + 1
    end
    Return(n)

endMacro


// validation\skim_grid_<yyyy-mm-dd>.txt. GetDateAndTime returns the
// fixed-width "Wed Oct 19 10:48:42 1994", so the parts are sliced by position
// and the month name mapped; GISDK has no ISO date function.
Macro "SACSIM Grid Report Path"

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
           "skim_grid_" + yy + "-" + mm + "-" + dd + ".txt")

endMacro
