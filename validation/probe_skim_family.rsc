// ===========================================================================
// probe_skim_family.rsc -- are the 27 auto skims actually DIFFERENT?
//
// Twenty-seven files of identical size is exactly what a correct run and a
// silently parameterless one both look like on disk. This reads a whole-core
// total out of every core of every skim, so the families can be compared
// against what SHOULD vary and what should not.
//
// WHAT SHOULD VARY, ON FEEDBACK ITERATION 1
// -----------------------------------------
// Read this before reading the output, because the naive expectation is
// wrong in a way that would make a correct run look broken.
//
// **The nine periods should have IDENTICAL time cores on iteration 1.**
// `Init Network Fields` seeds every period's time from the same free-flow
// value (`AB_<per>_TIME = AB_FFTIME`), and nothing has assigned yet, so
// there is no congestion to tell the periods apart. The periods diverge only
// after the first `Highway Assignment` writes flows back. A difference HERE
// would mean something period-varying leaked into the network build.
//
// **The periods SHOULD differ in the money cores, peak against off-peak.**
// `Hwy Skim Cost Fields` applies the off-peak user-fee adjustment to md5,
// ev2 and n11 (Cube's `p=4|8|9`) and the peak one to the other six. So the
// cost and operating-cost cores should fall into exactly two groups.
//
// **The three VOT classes SHOULD differ within a period.** This is the real
// check. Each class minimizes a different impedance (`ivot = 60 / VOTBreak`),
// so on a network with 598 tolled links the classes should choose different
// paths for at least some pairs. If the three classes come back IDENTICAL,
// the value of time never reached the pathfinder and the run is
// parameterless -- which is invisible in a file listing and invisible in the
// run log.
// ===========================================================================

Macro "ProbeSkimFamily"
    folder = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
             "\\output\\skims\\"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\skim_family_probe.txt"

    periods = {"h07", "h08", "h09", "md5", "h15", "h16", "h17", "ev2", "n11"}
    offpeak = {"md5", "ev2", "n11"}

    lines = {"auto skim family probe -- mtp_2035",
             "==================================", "",
             "Core totals. Read against the expectations in the file header:",
             "  time cores  IDENTICAL across periods on iteration 1",
             "  cost cores  TWO groups, peak and off-peak",
             "  classes     DIFFERENT within a period, or the VOT never",
             "              reached the pathfinder",
             ""}

    // dati / tollda / dadi are the drive-alone time, cost and distance.
    // Three of the twelve is enough to see all three questions.
    probe_cores = {"dati", "tollda", "dadi"}

    for base in probe_cores do
        lines = lines + {"", "core '" + base + "<per>_<v>'",
                         "  period     class 1           class 2           class 3"}
        for per in periods do
            row = "  " + per + (if ArrayPosition(offpeak, {per}, ) > 0
                                then " OFF " else " pk  ")
            for v = 1 to 3 do
                f = folder + "skim.auto." + per + "." + String(v) + ".mtx"
                if GetFileInfo(f) = null then do
                    row = row + "  MISSING         "
                end
                else do
                    m = CreateObject("Matrix", f)
                    core = base + per + "_" + String(v)
                    names = m.GetCoreNames()
                    if ArrayPosition(names, {core}, ) = 0 then do
                        row = row + "  NO CORE         "
                    end
                    else do
                        rs = m.GetVector({Core: core, Marginal: "Row Sum"})
                        tot = VectorStatistic(rs, "Sum", )
                        row = row + "  " + Format(tot, "*.000")
                    end
                    m = null
                end
            end
            lines = lines + {row}
        end
    end

    lines = lines + {"", "Verdicts are for the reader, not computed here: this",
                     "prints the totals and the header says what they should do.",
                     "A total is a coarse instrument -- two different matrices",
                     "CAN share a sum -- so treat equal totals as a prompt to",
                     "compare cells, not as proof of a fault."}

    fh = OpenFile(report, "w")
    for l in lines do
        WriteLine(fh, l)
    end
    CloseFile(fh)
    Return(1)
endMacro
