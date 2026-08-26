// SACSIM23 validation -- read our skim values for the DaySim reference pairs
//
// Step 2 of the scoring chain (ROADMAP 4.8):
//     score1_pairs.py      the pairs to look up, one table per cell
//     score2_extract.rsc   <- this file
//     score3_score.py      join, stratify, report
//     diag_decompose.py    the additive-vs-proportional diagnostic
//
// READ-ONLY on the skims. Writes one table per cell into
// working\analysis\score\.
//
// Matrices are read BY ROW, not by cell: the class has no cell accessor, and
// 65,954 individual reads would be the slow way round. Each pair table arrives
// sorted by origin, so a row vector is fetched once per ORIGIN and every
// destination on that origin is served from it. Origins run to about 1,500 per
// cell against 13,254 pairs, so that is roughly a ninefold saving.
//
// THE COLUMN ORDER OF A ROW VECTOR IS THE MATRIX'S COLUMN ID ORDER, NOT the
// zone number, and the two only coincide when the zone set is a dense 1..N.
// It is not: the skim is over every zone node 1..2999 and the internal zones
// start at 31. So the id-to-position map is read from the matrix itself with
// GetVector({Index: "Column"}) rather than assumed.
//
// WHY THE WALK AND DISTANCE CORES ARE EXTRACTED TOO, when the comparison does
// not use them. The DaySim reference substitutes its OWN walk terms for Cube's,
// so the compared sum `ivtt + iwait + xwait` excludes walk entirely. That makes
// walk time INVISIBLE to the score -- and a path that walks a long way to a
// faster ride scores as a short trip rather than as a long one. The access and
// egress walk cores are the only way to see that from outside, so they are
// carried here and read by diag_decompose.py. In-vehicle DISTANCE is carried
// for the same reason: distance over time is a speed, and a speed is the check
// on whether a short in-vehicle time means a short ride or a fast one.

Macro "SACSIM Score 2 Extract"

    scen = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020"
    dir  = "C:\\projects\\SACOG\\working\\analysis\\score\\"

    periods = {"am4", "md6", "pm3", "ev2", "ni9"}
    classes = {"onlyloc", "mustlrt", "mustcom"}

    report = "PROBE SACSIM score extract"
    for p = 1 to periods.length do
        for c = 1 to classes.length do
            report = report + "\n" +
                     RunMacro("SACSIM Score 2 One", scen, dir,
                              periods[p], classes[c])
        end
    end

    ShowMessage(report, , {Caption: "Debug: SACSIM score extract"})

endMacro


// The cores read, and the field each is written to. Kept in ONE place because
// the two lists are positional and must stay parallel: a core inserted into one
// and not the other silently relabels every column after it.
//
// ivtt + iwait + xwait is what the DaySim residual equals; fare is compared on
// its own; the transfer count is the STRATIFIER. The rest are diagnostic, and
// are here because the compared sum cannot see them -- see the header.
Macro "SACSIM Score 2 Cores"
    Return({{"In-Vehicle Time",       "IVTT"},
            {"Initial Wait Time",     "IWAIT"},
            {"Transfer Wait Time",    "XWAIT"},
            {"Fare",                  "FARE"},
            {"Number of Transfers",   "XFERS"},
            {"Access Walk Time",      "AWALK"},
            {"Egress Walk Time",      "EWALK"},
            {"Transfer Walk Time",    "XWALK"},
            {"Transfer Penalty Time", "TPEN"},
            {"In-Vehicle Distance",   "IVDIST"},
            {"Total Time",            "TOTTIME"}})
endMacro


// THE ENTRY POINT, AND IT READS A PROXY. D-40.
//
// This reads the DATAPREP chain's transit skims,
// `<scen>\output\transit\skims\skim_<per>_<class>.mtx`, and NOT the ones
// `TransitSkimming.rsc` delivers to DaySim. That is deliberate and it is also
// a trap, so both halves are written down.
//
// WHY THE PROXY. The model step DROPS the cores this diagnosis needs. It
// folds access, egress and transfer walk into one `walk` core, folds the
// transfer count into `brds`, and renames the rest to Cube's names for the
// OMX seam -- DaySim reads seven cores and none of the discarded ones. The
// dataprep chain keeps all eleven, including the access/egress walk split and
// the in-vehicle distance, which are what separate "a short ride" from "a
// fast one". Scored against the model's own output, this chain cannot ask the
// question it exists to ask.
//
// WHY IT IS A TRAP. Both producers call `Model Transit Pathfinder`, so the
// proxy is faithful ONLY while the two configurations agree AND the proxy has
// been rebuilt since the last change. **Nothing rebuilds it automatically and
// nothing in the report said which build it read.** Between 2026-08-15 and
// 2026-08-25 the walk weight changed, the model was re-run, the mode share
// moved by 35,000 trips -- and this chain returned byte-identical numbers
// three times, because it was still reading August. That is D-40.
//
// SO: RE-RUN `tnw5_skim.rsc` BEFORE SCORING, whenever the pathfinder
// configuration has moved. The source file's size is now printed on every
// cell line; if it has not changed since the last report, neither has the
// answer.
Macro "SACSIM Score 2 One" (scen, dir, pname, class)

    pairs = dir + "refpairs_" + pname + "_" + class + ".bin"
    out   = dir + "refskim_"  + pname + "_" + class + ".bin"
    mtx   = scen + "\\output\\transit\\skims\\skim_" + pname + "_" +
            class + ".mtx"

    Return(RunMacro("SACSIM Score 2 Cell", pairs, out, mtx,
                    pname + " " + class))

endMacro


// The reference and the MODEL STEP name two classes differently -- dataprep
// writes `mustlrt` / `mustcom`, the model writes `mustrail` / `mustcomm`.
// Kept for whoever points this chain at the model's own skims.
Macro "SACSIM Score 2 Skim Class" (class)
    if class = "mustlrt" then Return("mustrail")
    if class = "mustcom" then Return("mustcomm")
    Return(class)
endMacro


// Explicit paths, so a calibration sweep can extract its own matrices into its
// own tables without a second copy of the read loop.
Macro "SACSIM Score 2 Cell" (pairs, out, mtx, tag)

    for f in {pairs, mtx} do
        if GetFileInfo(f) = null then Throw(tag + ": missing " + f)
    end

    spec = RunMacro("SACSIM Score 2 Cores")
    nc = spec.length

    pt = CreateObject("Table", {FileName: pairs, ReadOnly: true})
    n = pt.GetRecordCount()
    v_o = pt.OTAZ
    v_d = pt.DTAZ
    pt = null

    m = CreateObject("Matrix", mtx)

    // Every core is checked BEFORE any reading starts. A core requested by a
    // name the matrix does not carry raises from deep inside the read loop,
    // where the message names the core but not which of the fifteen cells was
    // being read; naming the whole missing set up front is the difference
    // between one run and fifteen.
    have = m.GetCoreNames()
    missing = null
    for k = 1 to nc do
        row = spec[k]
        if ArrayPosition(have, {row[1]}, ) = 0 then missing = missing + {row[1]}
    end
    if missing <> null
        then Throw(tag + ": the matrix has no core named " +
                   missing[1] + " (and possibly others). Cores present: " +
                   String(have.length))

    // Column ids, and the inverse map from zone number to vector position.
    // `Core` is REQUIRED even for the index form -- omitting it raises
    // "GetVector: 'core' is null" from clsmatrices, which reads as though the
    // CORE argument were the problem rather than the missing one.
    colv = m.GetVector({Core: "In-Vehicle Time", Index: "Column"})
    cols = v2a(colv)
    maxid = 0
    for x in cols do
        if x > maxid then maxid = r2i(x)
    end
    dim pos[maxid]
    for i = 1 to cols.length do
        pos[r2i(cols[i])] = i
    end

    // vals[k] is the output column for core k. Declared two-dimensionally and
    // read back with CHAINED brackets: `dim` takes the comma form and the
    // ACCESS does not (a comma in a subscript parses as a boolean list).
    dim vals[nc, n]

    cur = -1
    dim rv[nc]
    n_miss = 0
    n_unconn = 0
    for i = 1 to n do
        o = r2i(v_o[i])
        if o <> cur then do
            // New origin: fetch every core's row once.
            for k = 1 to nc do
                row = spec[k]
                rv[k] = v2a(m.GetVector({Core: row[1], Row: o}))
            end
            cur = o
        end
        d = r2i(v_d[i])
        j = 0
        if d <= maxid then j = pos[d]
        if j = 0 then do
            // A destination the matrix has no column for. Should not happen --
            // the reference zones come from the same zone system -- so it is
            // counted rather than silently zero-filled. The transfer count is
            // set to -1 rather than 0, since 0 is a legitimate value there and
            // would make an unreadable pair look like a direct trip.
            n_miss = n_miss + 1
            for k = 1 to nc do
                vals[k][i] = 0
            end
            vals[5][i] = -1
            continue
        end
        for k = 1 to nc do
            a = rv[k]
            vals[k][i] = a[j]
        end
        if nz(vals[1][i]) = 0 then n_unconn = n_unconn + 1
    end
    m = null

    // Declare the whole schema at creation, fill by WHOLE-VECTOR assignment,
    // then Export. `FileName` and `Fields` are mutually exclusive on the
    // constructor -- passing both raises "Provide either 'FileName' or
    // 'Fields' but not both" -- so the table is built in memory and written
    // at the end.
    flds = {{FieldName: "OTAZ", Type: "Integer"},
            {FieldName: "DTAZ", Type: "Integer"}}
    for k = 1 to nc do
        row = spec[k]
        flds = flds + {{FieldName: row[2], Type: "Real",
                        Width: 12, Decimals: 4}}
    end

    ot = CreateObject("Table", {Fields: flds})
    ot.AddRows({EmptyRows: n})
    ot.OTAZ = v_o
    ot.DTAZ = v_d
    for k = 1 to nc do
        row = spec[k]
        ot.(row[2]) = a2v(vals[k])
    end
    ot.Export({FileName: out})
    ot = null

    // THE SOURCE FILE IS NAMED IN THE LINE ON PURPOSE. D-40 was a score
    // report that never changed because nothing had rewritten the matrix it
    // read since August, and no report said which file that was. A size that
    // moves when the model runs is what tells a stale extract from a stable
    // result.
    // Every STRING field of the directory entry, which is name / date / time
    // on this build. Typed defensively rather than by index: `GetFileInfo`'s
    // element 2 is the file TYPE, not the size, and `String()` on it throws
    // "Parameter 1 has wrong type" -- which is how this line first failed.
    stamp = ""
    di = GetDirectoryInfo(mtx, "File")
    if di <> null then do
        e = di[1]
        for k = 1 to e.length do
            if TypeOf(e[k]) = "string" then stamp = stamp + " " + e[k]
        end
    end
    line = tag + ": pairs " + String(n) +
           "   cores " + String(nc) +
           "   unconnected in our skim " + String(n_unconn) +
           "   src" + stamp
    if n_miss > 0 then line = line + "   *** " + String(n_miss) +
                              " DESTINATIONS NOT IN THE MATRIX ***"

    Return(line)

endMacro
