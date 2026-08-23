// ===========================================================================
// PostProcess.rsc -- SACSIM23, Cube steps 41 and 66, plus the daily VMT
// script
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 4817-5127, and
//         `sacsim23 DayNet vmt_new.s` in full.
// Block map: converted_model\analysis\BLOCK_MAP.md, "PostProcess.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "PostProcess.rsc".
//
// WHAT IS HERE
// -------------
//   4817-4821  token network run for _zones     folded away, U-06's case
//   4824-4996  the transit roll-up              "PP Transit Roll Up"
//   5002-5127  line and station summaries       "PP Line Summary"
//   DayNet     daily volume, VMT and county     "PP Daily VMT"
//
// Everything here is a REPORT. Nothing in the deck reads any of it, which is
// why the defects below carry priority 2 and 3 rather than 1: they are real,
// they are reproduced, and no number that reaches an assignment or a choice
// model moves because of them.
//
// TWO OF THE THREE COMPANION SCRIPTS ARE NOT CONVERTED, AND THAT IS SCOPED
// -------------------------------------------------------------------------
// `ARGS_REGISTRY.md` folds three standalone `.S` scripts into this step.
// **None of the three is invoked by the master deck** -- there is no shell
// escape naming any of them -- and none is among the deck's 64 `RUN PGM`
// blocks. They are post-processing a modeller runs by hand.
//
// `sacsim23 DayNet vmt_new.s` IS converted, below. The other two are not:
//
//   `sacsim23 attach skims to trips_MTP_181.s` re-skims all nine highway
//   periods into a NINE-CORE skim this model does not otherwise produce
//   (drive-alone, shared-2 and shared-3 time, distance and CONGESTED
//   distance, the last being link distance on links at a volume-capacity
//   ratio of 1.0 or more), on its own hard-coded cost per mile of 0.181 in
//   the peaks and 0.16 off peak, and then attaches a period-weighted average
//   of them to every one of the 9.5 million trip records.
//
//   `sacsim23_ixxi_cveh_taz.s` reads that skim plus the external and
//   commercial matrices and writes two zonal indicator tables.
//
// Both are registered as S-34, with what their absence costs and the exact
// fix, and projected into `errors_left_unfixed.md` as stated limits rather
// than left to be discovered. `Args.TripsWithSkims` stays declared and
// unwritten for the first; the second has no Args at all.
//
// DEFECTS REPRODUCED DELIBERATELY
// --------------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-01  The RAD-to-county mapping has unassigned gaps, and they FIRE. 399
//         of 39,882 link directions carry 4,341,396 daily vehicle miles, 6.21
//         per cent of the region's, under 'NA'. Almost all carry `rad = 0`.
//         The entry read RETIRED until 2026-08-23 on evidence from a lookup
//         file this script does not read; see the register.
//   D-25  The line summary's end-of-file flush writes `board_am4` through
//         `board_ni9`, which are not declared columns, where the five
//         declared ones are `board_am` through `board_ni`. The LAST route in
//         the sort order therefore has a daily boarding total and five EMPTY
//         period columns. Reproduced exactly, on the last row only.
//   D-26  `duration[5] = 4` for `ni9`, under the comment "8pm-12am", where
//         the period spans 20:00 to 05:00 and is nine hours. The five
//         durations sum to 19 rather than 24. It divides into both
//         `revenuhrs` and `peakload`, so night revenue hours are understated
//         by more than half and night peak load is overstated by 2.25 times.
//   D-27  The line summary reads `VOL`, `ONA` and `OFFB` and never the
//         `REV_*` columns beside them, and Bentley's `LINKO ... ONOFFS`
//         documentation says the `REV_*` values "are only nonzero ... for
//         lines that have ONEWAY set to F". So a two-way line's reverse
//         direction is absent from the summary. 25 of this scenario's 376
//         lines are ONEWAY=F. Reproduced by excluding the reverse routes --
//         see "The reverse routes" below.
//   D-28  `sacsim23 DayNet vmt_new.s` excludes `tollse` from its network
//         output and `tolls2` from its table output. `tollse` is not a field,
//         so the two outputs differ by one column. INERT here, because the
//         network output is not produced (S-33).
//   I-32  The roll-up declares `SHORTNAME` and `LINECODE` as output columns,
//         assigns neither, and its input carries neither: Bentley's ONOFFS
//         field list has `NAME` and `LONGNAME` and no third or fourth name.
//         Both columns are written EMPTY by Cube itself.
//   S-29  The per-link loading table is a per-segment one, and `LONGNAME`,
//         `SHORTNAME`, `LINECODE` and the `REV_*` columns do not carry.
//   S-31  Segment distance is a geometric milepost difference, so
//         `personmil` is not Cube's coded-distance figure.
//   S-33  Cube's `?day_ghg.net` is not produced. See "The daily network".
//   S-34  Two of the three companion scripts are not converted, above.
//   U-19  Cube writes the same daily link content TWICE, as a network and as
//         a table, under all but one column of the same exclusion list. One
//         table carries it.
//   U-20  `sta_summary.txt`, a fixed-width text file, becomes a named table.
//
// THE REVERSE ROUTES, AND WHY EXCLUDING THEM IS THE FAITHFUL CHOICE
// ------------------------------------------------------------------
// Cube's `LINKO` under `ONOFFS=Y` writes ONE row per LINE per link and puts
// the reverse direction of a `ONEWAY=F` line into the `REV_VOL`, `REV_ONA`,
// `REV_OFFA`, `REV_ONB` and `REV_OFFB` columns of that same row. The line
// summary reads `VOL`, `ONA`, `OFFA` and `OFFB` and never touches a `REV_`
// column, so the reverse direction contributes nothing to boardings, person
// minutes, person miles, revenue hours or peak load. That is D-27.
//
// `dataprep\rts2_build_tables.py` expands a `ONEWAY=F` record into a SECOND
// route named with a `_R` suffix, which is how 376 Cube lines become 401
// TransCAD routes. Those 25 routes carry exactly the data Cube puts in its
// `REV_` columns. Reproducing Cube therefore means LEAVING THEM OUT of the
// summary, which this file does, and saying so in the log.
//
// The suffix test is safe on this deck and was checked rather than assumed:
// no `LINE NAME=` in either delivered `.lin` ends in `_R`, and the count of
// `_R` routes is exactly the count of `ONEWAY=F` records. `Args` carries the
// suffix so the two sides cannot drift apart silently.
//
// THE DAILY NETWORK (S-33)
// -------------------------
// `sacsim23 DayNet vmt_new.s` writes its computed link fields twice, as
// `?day_ghg.net` and as `?daynet_vmt.dbf`, under the same exclusion list bar
// the `tollse` typo. A Cube `.net` is a data file that a GIS reads; a
// TransCAD `.net` is a compiled ROUTING network that carries no readable link
// attributes at all, so it is not the same object and producing one would not
// give a reader the daily volumes. The table carries the whole of the
// content, so it is produced and the network is not. `Args.DailyNet` was
// retired rather than left declared and unwritten.
//
// ONE ROW PER LINK DIRECTION, WHICH IS CUBE'S OWN SHAPE
// ------------------------------------------------------
// Cube's network holds a record per direction of travel, so every quantity in
// that script is single-valued. This model holds one record per link with
// `AB_` and `BA_` field pairs (U-01). `PP Daily VMT` therefore UNFOLDS back
// to one row per direction with a `DIR` column, rather than doubling
// sixty-five columns into a hundred and thirty. A direction exists where its
// `DISTANCE` is not null, which is the same test `HighwaySkimming` uses.
//
// LEGACY CALLS IN THIS FILE
//   CreateDirectory   the only way to make a folder from GISDK
// ===========================================================================

Macro "PostProcess" (Args, Result)
    RunMacro("PP Require Inputs", Args)
    RunMacro("PP Transit Roll Up", Args)
    RunMacro("PP Line Summary", Args)
    RunMacro("PP Daily VMT", Args)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything this step reads. All of it comes from `TransitAssignment` and
// `HighwayAssignment`, so a missing file means one of those did not finish
// rather than that an input was never delivered.
// ---------------------------------------------------------------------------
Macro "PP Require Inputs" (Args)
    need = {{"the working highway network", Args.Links},
            {"the working route system", Args.Routes}}
    for tper in Args.transitPeriods do
        suffix = RunMacro("Model Period Suffix", tper)
        need = need + {{"the " + tper + " transit link flows",
                        Args.("TransitLinkFlow" + suffix)}}
        need = need + {{"the " + tper + " boardings and alightings",
                        Args.("TransitOnOff" + suffix)}}
    end

    for item in need do
        if item[2] = null or GetFileInfo(item[2]) = null
            then Throw("PostProcess: " + item[1] + " is missing: " +
                       (if item[2] = null then "(the Args entry is null)"
                                          else item[2]) +
                       ". Transit Assignment must have run before this step.")
    end

    if GetDirectoryInfo(Args.SummaryFolder, "All") = null
        then CreateDirectory(Args.SummaryFolder)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 65, lines 4824-4996: the five periods' loading tables into one.
//
// Cube writes it as five explicit `LOOP k=1,dbi.n.NUMRECORDS` blocks, one per
// period, each copying the same twenty-four columns and stamping `ro.period`.
// `TransitAssignment` already stamps the period, so this is `BindRows`.
//
// The block also computes `maxnode`, the highest node number seen, because
// Cube's next block sizes seven arrays with it (`array n_ons=@matrix.maxnode@`
// and its six siblings). It is reported for the same reason it exists, and
// `PP Line Summary` derives its own from the same column.
// ---------------------------------------------------------------------------
Macro "PP Transit Roll Up" (Args)
    tpers = Args.transitPeriods

    all = null
    n_by_per = null
    for tper in tpers do
        suffix = RunMacro("Model Period Suffix", tper)
        t = CreateObject("Table",
                         {FileName: Args.("TransitLinkFlow" + suffix)})
        n_by_per = n_by_per + {t.GetRecordCount()}
        if all = null then all = t
        else all = all.BindRows({Tables: t})
    end

    n = all.GetRecordCount()
    if n = 0
        then Throw("PP Transit Roll Up: the five period tables hold no rows " +
                   "between them.")

    maxa = all.Statistics({FieldName: "A", Method: "Max"})
    maxb = all.Statistics({FieldName: "B", Method: "Max"})
    maxnode = r2i(if maxa > maxb then maxa else maxb)

    if GetFileInfo(Args.TransitLinkFlowAll) <> null
        then DeleteFile(Args.TransitLinkFlowAll)
    all.Export({FileName: Args.TransitLinkFlowAll})
    all = null

    line = "PostProcess transit roll-up: " + String(n) + " rows ("
    for i = 1 to tpers.length do
        line = line + tpers[i] + " " + String(n_by_per[i]) + " "
    end
    line = line + "), maxnode " + String(maxnode)
    AppendToLogFile(0, line)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube step 66, lines 5002-5127: one summary row per transit line, plus the
// light-rail station summary.
//
// This is the one genuinely SEQUENTIAL block in the file. Cube accumulates
// while `ri.name` is unchanged and flushes when it changes, so the whole
// computation depends on the sort order and on state carried between records.
// It is reproduced as a single ordered pass, not vectorized, for the same
// reason `DSO Park And Ride Trips` is not: the state is the algorithm.
//
// Thirty-three thousand rows, so the loop costs nothing.
//
// WHAT EACH SUMMARY COLUMN IS
//   board_day    the day's boardings, `arraysum` of the five periods
//   board_am..ni boardings in each period, from `ONA` at the A end
//   revenuhrs    sum over rows of `TIME / HEADWAY * duration[period]`, which
//                is vehicle running hours: services per hour times the
//                period's hours times the minutes per service
//   peakload     the largest `VOL / duration[period] * HEADWAY / 60` on any
//                row, which is riders per vehicle at the busiest point
//   pkloadper    which period that was
//   personmin    sum of `VOL * TIME`
//   personmil    sum of `VOL * DIST`   -- see S-31
//
// Cube's guard is `if (ri.mode = 1-4)`. This model's PT system declares
// transit modes 1, 2 and 3 only (Guideway, Commuter, Local), so nothing falls
// outside it; mode 4 is a bound Cube left room for.
//
// THE STATION SUMMARY READS THE ON-OFF TABLE, NOT THE WALK FLOWS
// ---------------------------------------------------------------
// Cube's `mode=12` and `mode=13` branches accumulate nontransit LEG volumes
// onto their end nodes. TransCAD reports the same quantities as a boarding
// SPLIT at the stop, and `TA On Offs` writes that split out:
//
//   Cube's n_acc      WalkAccessOn
//   Cube's n_egr      EgressOff
//   Cube's n_bd_busx  WalkTransferOn + DirectTransferOn
//   Cube's n_al_busx  WalkTransferOff + DirectTransferOff
//
// Reading the walk-flow tables instead would be wrong rather than merely
// different: a TransCAD walk flow is per LINK where a Cube nontransit leg is
// per LEG, so a walk path crossing three links would credit two intermediate
// nodes with an access boarding that never happened.
// ---------------------------------------------------------------------------
Macro "PP Line Summary" (Args)
    tpers = Args.transitPeriods
    n_per = tpers.length

    // D-26. Cube's own array, its own values, and its own comment on the
    // fifth: `duration[5] = 4 ;8pm-12am`, on a period that runs 20:00 to
    // 05:00. The five sum to 19 hours and not 24.
    duration = Args.TransitPeriodDuration
    if duration.length <> n_per
        then Throw("PP Line Summary: Args.TransitPeriodDuration has " +
                   String(duration.length) + " entries for " + String(n_per) +
                   " transit periods.")

    per_index = null
    for i = 1 to n_per do
        per_index.(Upper(tpers[i])) = i
    end

    tbl = CreateObject("Table", {FileName: Args.TransitLinkFlowAll})
    tbl.Sort({FieldArray: {{"NAME", "Ascending"},
                           {"LINKSEQ", "Ascending"},
                           {"period", "Ascending"}}})

    d = tbl.GetDataVectors({FieldNames: {"NAME", "period", "MODE", "OPERATOR",
                                         "HEADWAY", "TIME", "DIST", "VOL",
                                         "ONA", "OFFB", "A", "B"}})
    n = tbl.GetRecordCount()
    tbl = null

    v_nm = d.NAME
    v_pd = d.period
    v_md = nz(d.MODE)
    v_op = nz(d.OPERATOR)
    v_hw = nz(d.HEADWAY)
    v_tm = nz(d.TIME)
    v_di = nz(d.DIST)
    v_vo = nz(d.VOL)
    v_on = nz(d.ONA)
    v_of = nz(d.OFFB)
    v_a = nz(d.A)
    v_b = nz(d.B)

    maxnode = 0
    for i = 1 to n do
        if v_a[i] > maxnode then maxnode = r2i(v_a[i])
        if v_b[i] > maxnode then maxnode = r2i(v_b[i])
    end
    if maxnode < 1
        then Throw("PP Line Summary: every A and B node in " +
                   Args.TransitLinkFlowAll + " is zero.")

    dim n_ons[maxnode], n_offs[maxnode], n_lrt[maxnode]
    for k = 1 to maxnode do
        n_ons[k] = 0
        n_offs[k] = 0
        n_lrt[k] = 0
    end

    // D-27. The reverse routes carry what Cube parks in its REV_ columns and
    // never reads.
    rev = Args.TransitReverseSuffix
    n_rev = StringLength(rev)

    // At most one row per route, so 401 on this scenario. Sized off the row
    // count, which is a safe upper bound.
    dim o_name[n], o_mode[n], o_oper[n], o_rev[n], o_pkl[n], o_pkp[n]
    dim o_pmin[n], o_pmil[n], o_day[n]
    dim o_brd[n, n_per]
    n_out = 0
    n_skipped = 0

    cur = ""
    dim brd[n_per]
    pmin = 0
    pmil = 0
    revh = 0
    pkl = 0
    pkp = 0
    cmode = 0
    coper = 0

    for i = 1 to n do
        // Cube's `if (ri.mode = 1-4)`, an inclusive range.
        if v_md[i] < 1 or v_md[i] > 4 then continue

        nm = Trim(v_nm[i])
        if n_rev > 0 and StringLength(nm) > n_rev then do
            if Right(nm, n_rev) = rev then do
                n_skipped = n_skipped + 1
                continue
            end
        end

        p = per_index.(Trim(v_pd[i]))
        if p = null
            then Throw("PP Line Summary: row " + String(i) + " carries " +
                       "period '" + Trim(v_pd[i]) + "', which is none of " +
                       "the five.")

        if nm <> cur then do
            // Flush the group that just ended. Cube's own guard is
            // `strlen(_name) > 0`, which is how the very first record avoids
            // writing an empty row.
            if cur <> "" then do
                n_out = n_out + 1
                o_name[n_out] = cur
                o_mode[n_out] = cmode
                o_oper[n_out] = coper
                o_rev[n_out] = revh
                o_pkl[n_out] = pkl
                o_pkp[n_out] = pkp
                o_pmin[n_out] = pmin
                o_pmil[n_out] = pmil
                t = 0
                for k = 1 to n_per do
                    o_brd[n_out][k] = brd[k]
                    t = t + brd[k]
                end
                o_day[n_out] = t
            end
            cur = nm
            cmode = r2i(v_md[i])
            coper = r2i(v_op[i])
            for k = 1 to n_per do
                brd[k] = 0
            end
            pmin = 0
            pmil = 0
            revh = 0
            pkl = 0
            // CUBE SEEDS THE PEAK PERIOD UNCONDITIONALLY when a group begins
            // (`_pkloadper = per`, deck line 5081), not only when a later row
            // beats it. This seeded 0 and relied on the strict `cpk > pkl`
            // below to set it, so a route whose peak load is zero on EVERY row
            // kept the seed and reported period 0, which is not one of the
            // five. Measured before the fix: 5 of 376 rows, where Cube writes
            // 1, 1, 4, 1 and 3. Corrected 2026-08-23 by the Phase 6 semantic
            // review.
            pkp = p
        end

        brd[p] = brd[p] + v_on[i]
        pmin = pmin + v_vo[i] * v_tm[i]
        pmil = pmil + v_vo[i] * v_di[i]
        if v_hw[i] > 0
            then revh = revh + v_tm[i] / v_hw[i] * duration[p]
        cpk = v_vo[i] / duration[p] * v_hw[i] / 60
        if cpk > pkl then do
            pkl = cpk
            pkp = p
        end

        ia = r2i(v_a[i])
        ib = r2i(v_b[i])
        if ia >= 1 and ia <= maxnode then n_ons[ia] = n_ons[ia] + v_on[i]
        if ib >= 1 and ib <= maxnode then n_offs[ib] = n_offs[ib] + v_of[i]
        if v_md[i] = 1 then do
            if ia >= 1 and ia <= maxnode then n_lrt[ia] = 1
            if ib >= 1 and ib <= maxnode then n_lrt[ib] = 1
        end
    end

    // Cube's `if (i=0)` end-of-file flush -- and D-25 lives here.
    last_is_broken = 0
    if cur <> "" then do
        n_out = n_out + 1
        o_name[n_out] = cur
        o_mode[n_out] = cmode
        o_oper[n_out] = coper
        o_rev[n_out] = revh
        o_pkl[n_out] = pkl
        o_pkp[n_out] = pkp
        o_pmin[n_out] = pmin
        o_pmil[n_out] = pmil
        t = 0
        for k = 1 to n_per do
            t = t + brd[k]
        end
        o_day[n_out] = t
        // D-25: the five per-period columns are NOT written on this record.
        // Cube's flush names `ro.board_am4` through `ro.board_ni9`, and the
        // declared columns are `board_am` through `board_ni`, so the five
        // land nowhere and the row keeps the empty values it was created
        // with. `board_day` above is written and is correct.
        for k = 1 to n_per do
            o_brd[n_out][k] = null
        end
        last_is_broken = 1
    end

    if n_out = 0
        then Throw("PP Line Summary: no transit line survived the mode and " +
                   "reverse-route filters.")

    // Bundled into one options array: RunMacro takes at most NINE arguments
    // and there are twelve columns to hand over.
    RunMacro("PP Write Line Summary", Args, tpers, n_out,
             {name: o_name, mode: o_mode, operator: o_oper, revenuhrs: o_rev,
              board_day: o_day, board: o_brd, peakload: o_pkl,
              pkloadper: o_pkp, personmin: o_pmin, personmil: o_pmil})

    RunMacro("PP Station Summary", Args, maxnode, n_ons, n_offs, n_lrt)

    line = "PostProcess line summary: " + String(n_out) + " lines from " +
           String(n) + " rows, " + String(n_skipped) + " reverse-route rows " +
           "excluded (D-27)"
    if last_is_broken = 1
        then line = line + ", last line '" + o_name[n_out] + "' has EMPTY " +
                    "period boardings (D-25)"
    AppendToLogFile(0, line)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `line_summary.dbf`, Cube's own column list and column order.
//
// Cube declares `name(c12)`, twelve characters. This model's route names run
// to 32 (`dataprep` keeps the Cube LINE name whole and adds the reverse
// suffix), so the column is 32 wide here rather than silently truncating a
// name to something that is no longer unique. U-20's sibling case.
// ---------------------------------------------------------------------------
Macro "PP Write Line Summary" (Args, tpers, n_out, col)
    short = {"am", "md", "pm", "ev", "ni"}

    fields = {{FieldName: "name", Type: "String", Width: 32,
               Description: "The Cube LINE name. Cube declares c12 and this " +
                            "model's names run to 32"},
              {FieldName: "mode", Type: "Integer",
               Description: "Cube mode: 1 Guideway, 2 Commuter, 3 Local"},
              {FieldName: "operator", Type: "Integer"},
              {FieldName: "revenuhrs", Type: "Real", Decimals: 2,
               Description: "Vehicle revenue hours. Understated on ni9 -- " +
                            "D-26"},
              {FieldName: "board_day", Type: "Real", Decimals: 4,
               Description: "Boardings, all five periods"}}
    for i = 1 to tpers.length do
        fields = fields + {{FieldName: "board_" + short[i], Type: "Real",
                            Decimals: 4,
                            Description: "Boardings in " + tpers[i] +
                                         ". EMPTY on the LAST row -- D-25"}}
    end
    fields = fields +
             {{FieldName: "peakload", Type: "Real", Decimals: 4,
               Description: "Riders per vehicle at the busiest point. " +
                            "Overstated on ni9 -- D-26"},
              {FieldName: "pkloadper", Type: "Integer",
               Description: "Which of the five periods that was"},
              {FieldName: "personmin", Type: "Real", Decimals: 4},
              {FieldName: "personmil", Type: "Real", Decimals: 4,
               Description: "Riders times segment distance. The distance is " +
                            "a geometric milepost difference -- S-31"}}

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n_out})

    dim c[n_out]
    for nm in {"name", "mode", "operator", "revenuhrs", "board_day",
               "peakload", "pkloadper", "personmin", "personmil"} do
        src = col.(nm)
        for j = 1 to n_out do
            c[j] = src[j]
        end
        out.(nm) = a2v(c)
    end
    brd = col.board
    for i = 1 to tpers.length do
        for j = 1 to n_out do
            c[j] = brd[j][i]
        end
        out.("board_" + short[i]) = a2v(c)
    end

    if GetFileInfo(Args.LineSummary) <> null then DeleteFile(Args.LineSummary)
    out.Export({FileName: Args.LineSummary})
    out = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube's `sta_summary.txt`, as a table (U-20).
//
// One row per node Cube flags as a light-rail station, which is any node at
// either end of a mode-1 route segment. Its six columns are Cube's own, in
// Cube's own order:
//
//     s, n_ons[s], n_offs[s], n_acc[s], n_egr[s], n_bd_busx[s], n_al_busx[s]
//
// The first two come from the route rows the caller already walked; the last
// four come from the on-off tables, for the reason `PP Line Summary`'s header
// gives.
// ---------------------------------------------------------------------------
Macro "PP Station Summary" (Args, maxnode, n_ons, n_offs, n_lrt)
    dim n_acc[maxnode], n_egr[maxnode], n_bdx[maxnode], n_alx[maxnode]
    for k = 1 to maxnode do
        n_acc[k] = 0
        n_egr[k] = 0
        n_bdx[k] = 0
        n_alx[k] = 0
    end

    for tper in Args.transitPeriods do
        suffix = RunMacro("Model Period Suffix", tper)
        t = CreateObject("Table",
                         {FileName: Args.("TransitOnOff" + suffix)})
        d = t.GetDataVectors({FieldNames: {"NODE", "WalkAccessOn", "EgressOff",
                                           "DirectTransferOn",
                                           "WalkTransferOn",
                                           "DirectTransferOff",
                                           "WalkTransferOff"}})
        n = t.GetRecordCount()
        t = null

        v_nd = nz(d.NODE)
        v_ac = nz(d.WalkAccessOn)
        v_eg = nz(d.EgressOff)
        v_d1 = nz(d.DirectTransferOn)
        v_w1 = nz(d.WalkTransferOn)
        v_d2 = nz(d.DirectTransferOff)
        v_w2 = nz(d.WalkTransferOff)

        for i = 1 to n do
            k = r2i(v_nd[i])
            if k < 1 or k > maxnode then continue
            n_acc[k] = n_acc[k] + v_ac[i]
            n_egr[k] = n_egr[k] + v_eg[i]
            // WALK TRANSFERS ONLY. Cube's `elseif (ri.mode=12)` accumulates
            // rows of `trans.link.all`, and a Cube DIRECT transfer -- rider
            // stays at the stop, boards another route -- is a NOTIONAL
            // zero-length nontransit leg carrying mode -1. It traverses no
            // link, so `LINKO` writes no row for it and it can never appear
            // under mode 12.
            //
            // This added `DirectTransferOn` and `DirectTransferOff` as well.
            // Measured over the 63 reported light-rail nodes before the fix:
            // n_bd_busx 15,660.7 against Cube's 13,365.8, +17.2 per cent, and
            // n_al_busx 17,981.3 against 15,686.5, +14.6 per cent. Corrected
            // 2026-08-23 by the Phase 6 semantic review.
            n_bdx[k] = n_bdx[k] + v_w1[i]
            n_alx[k] = n_alx[k] + v_w2[i]
        end
    end

    n_sta = 0
    for k = 1 to maxnode do
        if n_lrt[k] >= 1 then n_sta = n_sta + 1
    end
    if n_sta = 0 then do
        AppendToLogFile(0, "PostProcess station summary: no mode-1 route " +
                       "segment in the whole roll-up, so no station rows.")
        Return(0)
    end

    out = CreateObject("Table", {Fields:
        {{FieldName: "node", Type: "Integer",
          Description: "A network node at either end of a mode-1 segment"},
         {FieldName: "n_ons", Type: "Real", Decimals: 4,
          Description: "Boardings at this node, all routes, all periods"},
         {FieldName: "n_offs", Type: "Real", Decimals: 4},
         {FieldName: "n_acc", Type: "Real", Decimals: 4,
          Description: "Boardings reached by walk access from a zone"},
         {FieldName: "n_egr", Type: "Real", Decimals: 4,
          Description: "Alightings that walk on to a zone"},
         {FieldName: "n_bd_busx", Type: "Real", Decimals: 4,
          Description: "Boardings that are a transfer"},
         {FieldName: "n_al_busx", Type: "Real", Decimals: 4,
          Description: "Alightings that go on to a transfer"}}})
    out.AddRows({EmptyRows: n_sta})

    dim c_nd[n_sta], c_on[n_sta], c_of[n_sta], c_ac[n_sta], c_eg[n_sta]
    dim c_bd[n_sta], c_al[n_sta]
    j = 0
    for k = 1 to maxnode do
        if n_lrt[k] < 1 then continue
        j = j + 1
        c_nd[j] = k
        c_on[j] = n_ons[k]
        c_of[j] = n_offs[k]
        c_ac[j] = n_acc[k]
        c_eg[j] = n_egr[k]
        c_bd[j] = n_bdx[k]
        c_al[j] = n_alx[k]
    end
    out.node = a2v(c_nd)
    out.n_ons = a2v(c_on)
    out.n_offs = a2v(c_of)
    out.n_acc = a2v(c_ac)
    out.n_egr = a2v(c_eg)
    out.n_bd_busx = a2v(c_bd)
    out.n_al_busx = a2v(c_al)

    if GetFileInfo(Args.StationSummary) <> null
        then DeleteFile(Args.StationSummary)
    out.Export({FileName: Args.StationSummary})
    out = null

    AppendToLogFile(0, "PostProcess station summary: " + String(n_sta) +
                   " light-rail station nodes")
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// `sacsim23 DayNet vmt_new.s`, the whole script.
//
// One `RUN PGM=NETWORK` reading the base network plus all nine loaded
// networks, computing daily and period volumes, volume-capacity ratios,
// vehicle miles, the congested subsets of both, lane miles and a county name,
// and writing them twice.
//
// THE COUNTY MAPPING HAS HOLES AND THEY FIRE (D-01)
//
//     rad 1-29   Sacramento     rad 70-82  Placer
//     rad 30-36  Sutter         rad 85-96  El Dorado
//     rad 40-47  Yuba           rad 97     External
//     rad 50-57  Yolo
//
// 0, 37-39, 48-49, 58-69, 83-84 and 98 and above fall through and keep the
// initial 'NA'. Note that 97 is a SINGLE VALUE and not a range: the script's
// last mapping line is `if (rad=97) county='External'`.
//
// `rad` HERE IS A LINK ATTRIBUTE, not a zone lookup. The script has no
// `LOOKUP` statement, and `TAZ21RAD07.txt` -- the zone-keyed district file
// sitting in the same run folder -- is read by nothing at all. That
// distinction is what re-opened D-01: measured on the link attribute, 399 of
// 39,882 link directions carry no county and 6.21 per cent of daily vehicle
// miles with them, where the zone file would have said the gap could not
// fire.
//
// `if (capclass=7,99) delete` is COMMENTED OUT in the source, so no link is
// dropped and centroid connectors are in the totals.
//
// THE CONGESTED SUBSET IS A STRICT `> 1.0`, NOT `>= 1.0`
// A link at exactly a volume-capacity ratio of 1.0 contributes to `dayvmt`
// and not to `daycvmt`. That differs from the companion skim script's own
// `if (li.vc_1>=1.0)` test for its congested-distance skim, and both are
// carried as written.
//
// `int()` on the five volume aggregates: Cube truncates toward zero, and
// every volume here is non-negative, so `Floor` is the same function on this
// data. The vehicle-mile columns are computed from the UNTRUNCATED volumes,
// which is Cube's order and not an accident -- `a3vmt` sums three period
// `vmt` values rather than multiplying `a3v` by distance.
// ---------------------------------------------------------------------------
Macro "PP Daily VMT" (Args)
    periods = Args.periods
    scratch = Args.OutputFolder + "\\_work_daynet"

    parts = null
    counts = null
    for dir in {"AB", "BA"} do
        f = scratch + "_" + dir + ".bin"
        RunMacro("PP Drop Table", f)
        n = RunMacro("PP Daily VMT Direction", Args, periods, dir, f)
        counts = counts + {n}
        if n > 0 then parts = parts + {f}
    end

    if parts = null
        then Throw("PP Daily VMT: neither direction of the working network " +
                   "has a link with a coded distance.")

    t = CreateObject("Table", {FileName: parts[1]})
    if parts.length > 1 then do
        t2 = CreateObject("Table", {FileName: parts[2]})
        t = t.BindRows({Tables: t2})
        t2 = null
    end
    n_all = t.GetRecordCount()
    day = t.Statistics({FieldName: "dayvmt", Method: "Sum"})
    cday = t.Statistics({FieldName: "daycvmt", Method: "Sum"})
    lane = t.Statistics({FieldName: "lanemi", Method: "Sum"})

    if GetFileInfo(Args.DailyVMTTable) <> null
        then DeleteFile(Args.DailyVMTTable)
    t.Export({FileName: Args.DailyVMTTable})
    t = null

    for f in {scratch + "_AB.bin", scratch + "_BA.bin"} do
        RunMacro("PP Drop Table", f)
    end

    share = 0
    if day > 0 then share = Round(100 * cday / day, 2)
    AppendToLogFile(0, "PostProcess daily VMT: " + String(n_all) +
                   " link directions (AB " + String(counts[1]) + ", BA " +
                   String(counts[2]) + "), daily VMT " +
                   String(Round(day, 1)) + ", of which congested " +
                   String(Round(cday, 1)) + " (" + String(share) +
                   " percent), lane miles " + String(Round(lane, 2)))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// One direction of the working network, as Cube's own directional record.
//
// Returns the number of rows written. Zero means that direction has no link
// with a coded distance, which is true of `BA` on a wholly one-way network
// and is not an error.
// ---------------------------------------------------------------------------
Macro "PP Daily VMT Direction" (Args, periods, dir, out_file)
    lyr = CreateObject("Table", {FileName: Args.Links, LayerType: "Line"})

    // The endpoint node ids, which a line layer does not carry as ordinary
    // fields. Created, read, and dropped again so the working database keeps
    // the schema it had.
    lyr.CreateNodeFields({NodeFields: {"ID"}})

    n = lyr.SelectByQuery({SetName: "hasdir",
                           Filter: "[" + dir + "_DISTANCE] <> null"})
    if n = 0 then do
        lyr.ChangeSet()
        lyr.DropFields({FieldNames: {"FromNodeID", "ToNodeID"},
                        NotFoundError: false})
        lyr = null
        Return(0)
    end

    // THE VOLUME IS THE SUM OF THE FIFTEEN PER-CLASS COLUMNS, NOT `_VOL`.
    // Cube's script writes `h07v = li.2.V1_1 + li.2.V2_1 + ... + li.2.V15_1`,
    // and Bentley gives `Vn _ = Volume for class n`, UNWEIGHTED, against
    // `V _ = Total volume calculated applying the V function` -- which in this
    // deck is PCE-weighted (see `HA Write Back`). `AB_<per>_VOL` is the
    // second, so reading it would inflate every commercial-vehicle mile by its
    // PCE.
    //
    // Measured on this scenario's iteration-3 network: the per-class sum gives
    // a daily 69,912,127 vehicle miles against 78,698,459 from `_VOL`, and the
    // first agrees to five significant figures with the nine assignment runs'
    // own reported VMT. The 12.6 percent gap between them is the truck
    // factors.
    cores = RunMacro("HA Class Cores", Args)
    n_cls = cores.length
    if n_cls <> 15
        then Throw("PP Daily VMT Direction: the assignment carries " +
                   String(n_cls) + " classes where the DayNet script sums " +
                   "V1_1 through V15_1. Check which one moved before " +
                   "trusting either.")

    want = {"ID", "FromNodeID", "ToNodeID", dir + "_DISTANCE",
            dir + "_LANES", dir + "_RAD", dir + "_CAPCLASS"}
    for per in periods do
        want = want + {dir + "_" + per + "_VC"}
        for c = 1 to n_cls do
            want = want + {dir + "_" + per + "_V" + String(c)}
        end
    end
    d = lyr.GetDataVectors({FieldNames: want})

    v_id = d.ID
    v_fn = d.FromNodeID
    v_tn = d.ToNodeID
    v_di = nz(d.(dir + "_DISTANCE"))
    v_ln = nz(d.(dir + "_LANES"))
    v_rd = nz(d.(dir + "_RAD"))
    v_cc = nz(d.(dir + "_CAPCLASS"))

    lyr.ChangeSet()
    lyr.DropFields({FieldNames: {"FromNodeID", "ToNodeID"},
                    NotFoundError: false})
    lyr = null

    // Cube's four period groupings, by position in Args.periods.
    // a3 = h07 h08 h09, md = md5, p3 = h15 h16 h17, ev = ev2 n11.
    groups = {{"a3", {1, 2, 3}}, {"md", {4}}, {"p3", {5, 6, 7}},
              {"ev", {8, 9}}}

    fields = {{FieldName: "ID", Type: "Integer",
               Description: "Working network link id"},
              {FieldName: "A", Type: "Integer"},
              {FieldName: "B", Type: "Integer"},
              {FieldName: "DIR", Type: "String", Width: 2,
               Description: "AB or BA. Cube's network holds a record per " +
                            "direction and this unfolds back to that shape"},
              {FieldName: "county", Type: "String", Width: 12,
               Description: "From the RAD link attribute. RADs 37-39, 48-49, " +
                            "58-69, 83-84 and 98 and above map to no county " +
                            "and stay 'NA' -- D-01"},
              {FieldName: "rad", Type: "Integer"},
              {FieldName: "capclass", Type: "Integer"},
              {FieldName: "lanes", Type: "Real", Decimals: 2},
              {FieldName: "distance", Type: "Real", Decimals: 6},
              {FieldName: "lanemi", Type: "Real", Decimals: 6}}
    for per in periods do
        fields = fields +
                 {{FieldName: per + "v", Type: "Real", Decimals: 4},
                  {FieldName: per + "vc", Type: "Real", Decimals: 6},
                  {FieldName: per + "vmt", Type: "Real", Decimals: 6},
                  {FieldName: per + "cv", Type: "Real", Decimals: 4},
                  {FieldName: per + "cvmt", Type: "Real", Decimals: 6}}
    end
    for g in groups do
        fields = fields +
                 {{FieldName: g[1] + "v", Type: "Real", Decimals: 4},
                  {FieldName: g[1] + "vmt", Type: "Real", Decimals: 6},
                  {FieldName: g[1] + "cv", Type: "Real", Decimals: 4},
                  {FieldName: g[1] + "cvmt", Type: "Real", Decimals: 6}}
    end
    fields = fields +
             {{FieldName: "dyv", Type: "Real", Decimals: 4},
              {FieldName: "dayvmt", Type: "Real", Decimals: 6},
              {FieldName: "daycv", Type: "Real", Decimals: 4},
              {FieldName: "daycvmt", Type: "Real", Decimals: 6}}

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n})

    out.ID = v_id
    out.A = v_fn
    out.B = v_tn
    out.DIR = dir
    out.rad = v_rd
    out.capclass = v_cc
    out.lanes = v_ln
    out.distance = v_di
    out.lanemi = v_ln * v_di

    // Cube's county chain, in Cube's order. Every test is an INCLUSIVE range
    // except the last, which is a single value.
    cty = Vector(n, "String", {{"Constant", "NA"}})
    for spec in {{1, 29, "Sacramento"}, {30, 36, "Sutter"},
                 {40, 47, "Yuba"}, {50, 57, "Yolo"},
                 {70, 82, "Placer"}, {85, 96, "El Dorado"}} do
        cty = if v_rd >= spec[1] and v_rd <= spec[2] then spec[3] else cty
    end
    cty = if v_rd = 97 then "External" else cty
    out.county = cty

    // Per period, then the groups, then the day.
    vols = null
    vmts = null
    cvols = null
    cvmts = null
    for i = 1 to periods.length do
        per = periods[i]
        v = nz(d.(dir + "_" + per + "_V1"))
        for c = 2 to n_cls do
            v = v + nz(d.(dir + "_" + per + "_V" + String(c)))
        end
        vc = nz(d.(dir + "_" + per + "_VC"))
        vmt = v * v_di
        cv = if vc > 1.0 then v else 0
        cvmt = if vc > 1.0 then vmt else 0
        out.(per + "v") = v
        out.(per + "vc") = vc
        out.(per + "vmt") = vmt
        out.(per + "cv") = cv
        out.(per + "cvmt") = cvmt
        vols = vols + {v}
        vmts = vmts + {vmt}
        cvols = cvols + {cv}
        cvmts = cvmts + {cvmt}
    end

    // THE FIRST-TIME FLAGS ARE SCALARS ON PURPOSE. `if gv = null` reads as a
    // null test and is not one when `gv` holds a VECTOR: it is an ELEMENTWISE
    // comparison yielding a vector of flags, which `if` then takes as true. So
    // written that way, every pass through the inner loop REPLACES the
    // accumulator instead of adding to it, and a three-period group comes out
    // holding its LAST period alone. Measured before it was fixed: the daily
    // total read 15,368,663 vehicle miles, which is n11 by itself, against
    // 69,912,127. The trap is in the gisdk skill's syntax primer.
    day_first = 1
    for g in groups do
        first = 1
        for k in g[2] do
            if first = 1 then do
                gv = vols[k]
                gvmt = vmts[k]
                gcv = cvols[k]
                gcvmt = cvmts[k]
                first = 0
            end
            else do
                gv = gv + vols[k]
                gvmt = gvmt + vmts[k]
                gcv = gcv + cvols[k]
                gcvmt = gcvmt + cvmts[k]
            end
        end
        // Cube's `int()`. Truncation, on non-negative values, is Floor.
        gv = Floor(gv)
        out.(g[1] + "v") = gv
        out.(g[1] + "vmt") = gvmt
        out.(g[1] + "cv") = gcv
        out.(g[1] + "cvmt") = gcvmt
        if day_first = 1 then do
            dyv = gv
            dayvmt = gvmt
            daycv = gcv
            daycvmt = gcvmt
            day_first = 0
        end
        else do
            dyv = dyv + gv
            dayvmt = dayvmt + gvmt
            daycv = daycv + gcv
            daycvmt = daycvmt + gcvmt
        end
    end

    // Cube: `dyv=int(a3v+mdv+p3v+evv)`, a second truncation over four already
    // truncated values, which changes nothing and is kept because it is what
    // the source says.
    out.dyv = Floor(dyv)
    out.dayvmt = dayvmt
    out.daycv = daycv
    out.daycvmt = daycvmt

    out.Export({FileName: out_file})
    out = null
    Return(n)
endMacro


// ---------------------------------------------------------------------------
// Delete a `.bin` and the `.DCB` beside it. A dictionary outliving its data
// file is read on the next open of the same name and supplies a schema the
// new data does not have.
// ---------------------------------------------------------------------------
Macro "PP Drop Table" (path)
    if path = null then Return(0)
    if GetFileInfo(path) <> null then DeleteFile(path)
    dcb = GetFilenamePart(path, "Path") + GetFilenamePart(path, "Title") +
          ".DCB"
    if GetFileInfo(dcb) <> null then DeleteFile(dcb)
    Return(1)
endMacro
