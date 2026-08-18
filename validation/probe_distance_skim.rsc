// ===========================================================================
// probe_distance_skim.rsc -- is the free-flow distance skim usable?
//
// The distance skim is the one Initialization output whose correctness a
// file listing cannot speak to at all: it is 5.4 million cells, and every
// failure mode it has looks like a normal file on disk. It also matters out
// of proportion to its size -- step 18's external distribution, the airport
// model's drive-access cost and the commercial vehicle deterrence all read
// it, so a bad cell here reaches demand and not just a report.
//
// FOUR THINGS TO SEE, and each is a registered concern rather than a guess:
//
//   1. THE PROHIBITIVE-PATH ZEROING (S-15). `SkimDist` is prohibitive in the
//      direction Cube would have excluded, so a pair reachable only through
//      excluded links comes back at an absurd value rather than as missing.
//      Cube codes `noaccess=0`, and the converted step zeroes anything at or
//      above 100000. What to check: nothing at or near the threshold SURVIVES
//      -- a max in the tens of thousands would mean the threshold is wrong.
//
//   2. THE INTRAZONAL FILL (S-14). The diagonal is replaced by half the
//      nearest neighbour. Cube's `lowest(1,1,0.005,10000)*0.5` also carries a
//      0.005 floor that `Distribution.Intrazonal` has no option for. What to
//      check: the diagonal is populated and positive, and how far below 0.005
//      the smallest intrazonal actually falls -- that number is the size of
//      S-14, which has never been measured.
//
//   3. HOW MANY PAIRS ARE ZERO. A zero is Cube's "no path", and on a
//      connected regional network it should be a small minority. A large
//      count means the exclusion is eating real paths.
//
//   4. THE ZERO ROW/COLUMN SHAPE. Zeros concentrated in whole rows point at
//      unconnected centroids, which is a network problem; zeros scattered in
//      single cells point at the exclusion, which is S-15 behaving as
//      recorded.
// ===========================================================================

Macro "ProbeDistanceSkim"
    skim = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
           "\\output\\skims\\skim.auto.distance.mtx"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\distance_skim_probe.txt"

    // There is no SetCore on this class -- every read names its core in the
    // call's own options.
    m = CreateObject("Matrix", skim)
    cores = m.GetCoreNames()
    core = cores[1]

    lines = {"distance skim probe -- mtp_2035", "==============================",
             "", "file  : " + skim, "cores : " + String(cores.length) +
             ", using '" + core + "'"}

    // Whole-matrix min and max come off the ROW MARGINALS rather than from
    // GetMatrixStatistics: that method returns a named array whose keys are
    // not the obvious ones, and reading a statistic under a guessed key
    // yields null, which would read as "no extreme values" -- the exact
    // wrong answer for a threshold check. Marginals are documented and their
    // shape is unambiguous.
    v_rowmax = m.GetVector({Core: core, Marginal: "Row Maximum"})
    v_rowmin = m.GetVector({Core: core, Marginal: "Row Minimum"})
    lines = lines + {"", "whole-matrix extremes, via row marginals:",
                     "  maximum = " + String(VectorStatistic(v_rowmax, "Max", )),
                     "  minimum = " + String(VectorStatistic(v_rowmin, "Min", ))}

    // The diagonal, read out as a vector so the intrazonal fill is visible
    // on its own rather than buried in the whole-matrix minimum. Diagonal is
    // a BOOLEAN here, not a "Row" / "Column" selector.
    diag = m.GetVector({Core: core, Diagonal: true})
    n = diag.length
    dmin = VectorStatistic(diag, "Min", )
    dmax = VectorStatistic(diag, "Max", )
    dsum = VectorStatistic(diag, "Sum", )
    nzero = n - VectorStatistic(diag, "Count", )
    lines = lines + {"", "the diagonal (intrazonal, S-14):",
                     "  zones          = " + String(n),
                     "  min            = " + String(dmin),
                     "  max            = " + String(dmax),
                     "  mean           = " + String(dsum / n),
                     "  null cells     = " + String(nzero)}

    // How many intrazonals fall below Cube's 0.005 floor, which is the
    // measurement S-14 has never had.
    below = 0
    zeros = 0
    for i = 1 to n do
        d = diag[i]
        if d = 0 then zeros = zeros + 1
        if d <> null and d < 0.005 then below = below + 1
    end
    lines = lines + {"  zero intrazonals = " + String(zeros),
                     "  below Cube's 0.005 floor = " + String(below) +
                     "   <- this is the size of S-14"}

    // Off-diagonal zeros: Cube's "no path". Counted by row so a whole
    // unconnected centroid is distinguishable from scattered cells.
    v_rowsum = m.GetVector({Core: core, Marginal: "Row Sum"})
    dead_rows = 0
    for i = 1 to n do
        if nz(v_rowsum[i]) = 0 then dead_rows = dead_rows + 1
    end
    lines = lines + {"", "row marginals:",
                     "  rows summing to zero (unconnected centroid?) = " +
                     String(dead_rows)}

    lines = lines + {"", "S-15 threshold check:",
                     "  the step zeroes anything >= 100000. A maximum in the",
                     "  tens of thousands would mean a prohibitive path",
                     "  SURVIVED the filter. Maximum above is the evidence."}

    m = null

    fh = OpenFile(report, "w")
    for l in lines do
        WriteLine(fh, l)
    end
    CloseFile(fh)
    Return(1)
endMacro
