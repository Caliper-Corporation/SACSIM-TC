// ===========================================================================
// TransitAssignment.rsc -- SACSIM23, Cube steps 61, 62 and 63
//
// Source: RUN_sacsim23_2035_AO181_pricing.s, lines 4547-4779.
// Block map: converted_model\analysis\BLOCK_MAP.md, "TransitAssignment.rsc".
// Args:      converted_model\ARGS_REGISTRY.md, "TransitAssignment.rsc".
//
// THE THREE BLOCKS
// -----------------
//   step 61  templink, the reverse-direction table    folded away, see below
//   step 62  the transit background network           "TS Link Times" +
//                                                     "TS Build Network"
//   step 63  PGM=PUBLIC TRANSPORT, five periods       "TA Assign Class" and
//                                                     "TA Link Flows"
//
// This is the riskiest block in the model and the last one converted.
//
// STEPS 61 AND 62 ARE BYTE-IDENTICAL TO STEPS 10 AND 11
// ------------------------------------------------------
// Diffed in full: the two pairs differ by their `MSG=` string and by nothing
// else. Same `neti[1..5]`, same `linki[6..10]`, same free-flow chain, same
// John Gibb blend, same reverse-direction factors, same distance chain, same
// 15 mph floor, same `transit_links.csv` override, same `neto` exclusion
// list.
//
// So this file CALLS `TS Link Times` and `TS Build Network` rather than
// carrying a second copy. That is deliberate and it is the point: a copy
// would drift, and the two Cube blocks being identical is a fact the code
// should express structurally rather than in a comment. The `TS` prefix stays
// on the macro names -- renaming them would say the fact less clearly, not
// more, since `TransitSkimming.rsc` is where the whole chain is documented.
//
// WHAT THE REBUILD IS FOR, GIVEN THE SKIM ALREADY BUILT ONE
// ----------------------------------------------------------
// `TransitSkimming` builds the same five networks INSIDE the feedback loop,
// off the loaded highway as it stood when that iteration's skimming began.
// This step runs AFTER the loop, so the same read now returns the FINAL
// assignment's congested times. Cube rebuilds `transitbackground.net` here
// for exactly that reason, and the deck's own comment on `neti[1..5]` says
// the inputs "are result of an assignment-only model run following main model
// run".
//
// A side effect worth knowing: this overwrites the five `.tnw` files and the
// per-period time fields on the working transit geography. The skims in
// `SkimFolder` were built on the PREVIOUS network and are not rebuilt, which
// is Cube's situation too.
//
// FOUR USER CLASSES, FOUR ASSIGNMENT RUNS
// ----------------------------------------
// Cube runs ONE `PGM=PUBLIC TRANSPORT` per period carrying four user classes
// at once: `FACTORI[1..4]` are the four path-type factor files and
// `tripsij[1..4]` their four demand cores.
//
//     tripsij[1] = mi.1.loc      FACTORI[1] = PTfactor.onlyloc.txt
//     tripsij[2] = mi.1.lrt      FACTORI[2] = PTfactor.mustlrt.txt
//     tripsij[3] = mi.1.prem     FACTORI[3] = PTfactor.mustcom.txt
//     tripsij[4] = mi.1.allpath  FACTORI[4] = PTfactor.txt
//
// **TransCAD's `PF` method accepts exactly ONE demand matrix per run** -- a
// second `AddDemandMatrix` answers "Only one demand matrix allowed". Only
// `PFE`, the equilibrium pathfinder, takes several. So one Cube run becomes
// FOUR PF runs whose flows are summed, twenty in all.
//
// **PFE was rejected, and not on effort.** It is a different algorithm:
// capacity-constrained, with an Alpha/Beta discomfort function and an
// iteration-to-convergence loop. Cube's run codes no capacity restraint at
// all, so PFE would converge on a different answer and the difference would
// be a modelling change made silently to save four `Run()` calls. Summing
// four independent pathfinder loads reproduces what Cube does: each class
// finds its own best path over an uncongested network, and the flows add.
// S-32.
//
// The class order is `Model Transit Class`'s, which is Cube's own
// `FACTORI[1..4]` order, and the demand core per class comes from
// `TD Path Class Cores` in `TransitDemand.rsc`.
//
// WHAT COMES BACK, AND WHAT CUBE WANTED
// --------------------------------------
// Cube's `FILEO LINKO = trans.link.<trper>.dbf, onoffs=Y, BYCLASS=Y` is one
// row per route per LINK. TransCAD's pathfinder assignment writes one row per
// route per STOP-TO-STOP SEGMENT, plus a separate boarding-and-alighting
// table keyed by stop, plus two link-level flow tables for the walk legs.
//
//   Cube linko column     here
//   -------------------   -----------------------------------------------
//   A, B                  the segment's end stops, through the stop
//                         layer's Node_ID
//   MODE, OPERATOR, NAME  the route layer's own columns
//   LONGNAME, SHORTNAME,  NOT CARRIED. See S-29
//   LINECODE
//   DIST                  To_MP - From_MP, a GEOMETRIC milepost difference
//                         where Cube's is the coded link distance. S-31
//   TIME                  BaseIVTT
//   LINKSEQ               StopSequence
//   HEADWAY               the route layer's Headway<p>
//   STOPA, STOPB          1 and 1: in a stop-to-stop table both ends are
//                         stops by construction
//   VOL                   TransitFlow, summed over the four classes
//   ONA/OFFA/ONB/OFFB     On and Off at the segment's two stops, out of the
//                         on-off table, summed over the four classes. That
//                         table is ALSO kept whole, because TransCAD splits
//                         a boarding by how the rider reached the stop and
//                         PostProcess's station summary needs the split
//   REV_*                 0. See S-29
//
// A segment table and a link table give the SAME route-level aggregates,
// which is what `PostProcess` computes from it: person-minutes and
// person-miles sum the same either way, boardings sum the same because a
// link carrying no stop contributes zero, and the peak volume is the same
// number because volume is constant within a segment.
//
// DEFECTS AND SUBSTITUTIONS
// --------------------------
// Full entries in converted_model\DEFECT_REGISTER.md.
//   D-02  Cube's four `FILEO routeo[1..4]` all name ONE file, so three of the
//         four enumerated route sets overwrite each other. Nothing reads any
//         of them (I-05), so no route-set output is produced here at all.
//   I-04  The source loops `p=1,6`. The sixth pass is a Cube Cluster dummy
//         thread carrying `Wait4Files` and has no modelling content.
//   S-11  Cube's PT evaluates a route SET; a pathfinder assignment loads a
//         single best path. Standing and unresolved, and it bites the
//         assignment harder than the skim: Cube spreads a class's demand
//         across the enumerated set while this loads all of it onto one path.
//   S-29  The per-link loading table becomes a per-segment one, and four Cube
//         columns do not carry.
//   S-30  `trans.load.<per>.net`, `trans.load.<per>.prn` and
//         `lineload.<per>.txt` have no TransCAD counterpart in that form.
//   S-31  Segment distance is a geometric milepost difference.
//   S-32  One four-class Cube run becomes four PF runs, summed.
//   U-16  One background network becomes five, one per period.
//   U-18  Cube's formatted `.prn` report becomes a native summary table.
//
// LEGACY CALLS IN THIS FILE
//   CreateDirectory   the only way to make a folder from GISDK
// ===========================================================================

Macro "TransitAssignment" (Args, Result)
    RunMacro("TA Require Inputs", Args)

    // Cube's step 61 templink table has no counterpart: `dataprep\geo2_build`
    // already made every transit link two-way as `Dir = 0`, so there is no
    // reverse-direction table to flip. `TS Link Times` carries the rest.
    tt_fields = RunMacro("TS TimeFac Fields", Args)

    for p = 1 to Args.transitPeriods.length do
        tper = Args.transitPeriods[p]
        RunMacro("TS Link Times", Args, p, tper, tt_fields)
        RunMacro("TS Build Network", Args, p, tper, tt_fields)

        for c = 1 to Args.transitClasses.length do
            RunMacro("TA Assign Class", Args, p, tper, c)
        end

        RunMacro("TA Link Flows", Args, p, tper)
    end

    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Everything this step reads that it does not produce.
//
// The five demand matrices come from `TransitDemand`, the supply from the
// dataprep chain, and the congested times from the working highway network,
// which is why all three are named here rather than checked twenty
// assignments in.
// ---------------------------------------------------------------------------
Macro "TA Require Inputs" (Args)
    need = {{"the working highway network", Args.Links},
            {"the working transit geography", Args.TransitGeo},
            {"the working route system", Args.Routes},
            {"the mode table", Args.TransitModeTable},
            {"the mode-transfer table", Args.TransitModeTransfer},
            {"the TIMEFAC field list", Args.TransitTimeFacFields}}
    for tper in Args.transitPeriods do
        suffix = RunMacro("Model Period Suffix", tper)
        need = need + {{"the " + tper + " transit demand matrix",
                        Args.("TransitTrips" + suffix)}}
        need = need + {{"the " + tper + " transfer-wait table",
                        Args.("TransitXferWait" + suffix)}}
    end

    for item in need do
        if item[2] = null or GetFileInfo(item[2]) = null
            then Throw("TransitAssignment: " + item[1] + " is missing: " +
                       (if item[2] = null then "(the Args entry is null)"
                                          else item[2]) +
                       ". Transit Demand must have run before this step.")
    end

    for d in {Args.NetworkFolder, Args.SummaryFolder} do
        if GetDirectoryInfo(d, "All") = null then CreateDirectory(d)
    end
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// The demand core one path class loads, by the class's Args suffix.
//
// Keyed off `TD Path Class Cores`, which is the same table `TransitDemand`
// built the matrix with, so a change to the pathtype mapping cannot leave the
// producer and the consumer disagreeing.
// ---------------------------------------------------------------------------
Macro "TA Class Core" (cls)
    for row in RunMacro("TD Path Class Cores") do
        if row[3] = cls.ArgsSuffix then Return(row[2])
    end
    Throw("TA Class Core: no demand core for path class '" + cls.ArgsSuffix +
          "'. TD Path Class Cores and Model Transit Class have gone out of " +
          "step.")
endMacro


// ---------------------------------------------------------------------------
// The four scratch output paths for one period and class. Named rather than
// left to the platform: an unset FlowTable / WalkFlowTable / OnOffTable gets
// a RANDOM temp name (`PTFlow*.bin`, `PTWalkF*.bin`, `OnOff*.bin`) in the
// temp folder, which is a silent way to lose an assignment's results.
//
// Only the walk-flow table survives the period, because `PostProcess` needs
// the mode-12 and mode-13 leg volumes for the station summary and no other
// output carries them.
// ---------------------------------------------------------------------------
Macro "TA Class Files" (Args, tper, cls)
    stem = Args.OutputFolder + "\\_work_ta_" + tper + "_" + cls.PFName
    Return({Flow: stem + "_flow.bin",
            Walk: stem + "_walk.bin",
            OnOff: stem + "_onoff.bin",
            Agg: stem + "_agg.bin"})
endMacro


// ---------------------------------------------------------------------------
// Cube step 63 for one period and one path class: point the network at the
// class, then load that class's demand core onto it.
//
// The pathfinder re-runs for every class for the same reason `TS Skim Class`
// re-runs it: a transit network carries ONE current user class, and an object
// created to set nothing but `CurrentClass` starts from PLATFORM DEFAULTS and
// writes them over every calibrated setting while reporting success.
//
// `AddDemandMatrix` would switch the network's current class by itself, which
// is not enough: it moves the pointer without re-establishing what the class
// points AT.
//
// `Method` is left at its default `"PF"` and stated anyway. Under `PFE` the
// Alpha, Beta and capacity properties become live and the run becomes a
// capacity-constrained equilibrium Cube never asked for. S-32.
// ---------------------------------------------------------------------------
Macro "TA Assign Class" (Args, p, tper, c)
    cls = RunMacro("Model Transit Class", c)
    suffix = RunMacro("Model Period Suffix", tper)
    tnw = Args.("TransitNet" + suffix)
    label = tper + " " + cls.PFName
    core = RunMacro("TA Class Core", cls)

    RunMacro("Model Transit Pathfinder", {
        Label: label,
        RS: Args.Routes,
        Network: tnw,
        ModeTable: Args.TransitModeTable,
        ModeTransfer: Args.TransitModeTransfer,
        XferWaitTable: Args.("TransitXferWait" + suffix),
        Period: p,
        Class: cls.PFName,
        MinZone: Args.ExternalZoneMax + 1,
        MaxZone: Args.MaxTransitZone,
        VOT: Args.TransitVOT,
        MaxTransfers: Args.TransitMaxTransfers,
        InterArrival: Args.TransitInterArrival,
        MaxWalkAccessPaths: Args.TransitMaxWalkAccessPaths,
        MaxAccessWalk: Args.TransitMaxAccessWalk,
        MaxTransferWalk: Args.TransitMaxTransferWalk,
        CombinationFactor: Args.TransitCombinationFactor,
        InitialWaitWeight: Args.TransitInitialWaitWeight,
        TransferWaitWeight: Args.TransitTransferWaitWeight,
        WalkTimeFactor: Args.TransitWalkTimeFactor})

    // Through `TA Drop Table`, not a bare DeleteFile: a `.DCB` outliving its
    // `.bin` is read on the next open and supplies a schema the new data does
    // not have. A run that dies between here and `TA Link Flows` leaves four
    // dictionaries behind, and this is the delete that would otherwise keep
    // them.
    f = RunMacro("TA Class Files", Args, tper, cls)
    for k in {f.Flow, f.Walk, f.OnOff, f.Agg} do
        RunMacro("TA Drop Table", k)
    end

    dem = Args.("TransitTrips" + suffix)
    m = CreateObject("Matrix", dem)
    if ArrayPosition(m.GetCoreNames(), {core}, ) = 0
        then Throw("TA Assign Class: " + dem + " has no '" + core +
                   "' core. TransitDemand writes allpath, loc, lrt and prem.")
    m = null

    obj = CreateObject("Network.PublicTransportAssignment",
                       {RS: Args.Routes, NetworkName: tnw})
    // "Node", singular. The tier-1 data entry says the default is "Nodes";
    // every shipped model writes "Node", and the demand matrix here is
    // indexed by zone-centroid NODE ids.
    obj.ODLayerType = "Node"
    obj.Method = "PF"
    obj.FlowTable = f.Flow
    obj.WalkFlowTable = f.Walk
    obj.OnOffTable = f.OnOff
    obj.TransitLinkFlowsTable = f.Agg
    obj.AddDemandMatrix({Class: cls.PFName,
                         Matrix: {MatrixFile: dem, Matrix: core}})

    // Cube's REPORTO, as a table. The first class of the period replaces the
    // file and the other three append, so one report per period carries all
    // four classes. U-18.
    //
    // That is NOT the same arrangement as Cube's. `USERCLASSES=4` on the
    // `REPORT LINES` statement is the `LINEVOLS` subkeyword and takes a LIST
    // of classes wanting an individual loadings report, defaulting to none
    // and a single summed report -- so Cube writes one summed report plus one
    // breakout for class 4, where this writes four per-class rows and no
    // summed row. Neither is read by anything. Corrected 2026-08-23; the
    // comment here and U-18 both had it as "four user classes".
    obj.OutputSummary({FileName: Args.("TransitReport" + suffix),
                       Description: "SACSIM transit assignment " + label,
                       DeleteExisting: (if c = 1 then true else false)})

    ok = obj.Run()
    if !ok
        then Throw("TA Assign Class: " + label + ": the assignment failed " +
                   "on " + tnw + ".")
    res = obj.GetResults()
    obj = null

    msg = ""
    if res <> null then do
        if TypeOf(res.Message) = "string" then msg = ", " + res.Message
    end
    AppendToLogFile(0, "TransitAssignment " + label + " loaded core '" +
                   core + "'" + msg)
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube's `FILEO LINKO = trans.link.<trper>.dbf, onoffs=Y, BYCLASS=Y`, built
// out of the four classes' segment flow tables and on-off tables.
//
// The four classes ran on the SAME network, so they see the same route
// segments; the tables are nonetheless combined through a KEY rather than
// positionally, because a class that serves no pair on a route would leave
// that route's rows out and every later class would then be misaligned by a
// silent row offset.
//
// The key is `Route * (maxseq + 1) + StopSequence`, both integers off the
// flow table itself. `maxseq` is measured rather than assumed, so a route
// system with more stops per route than expected widens the key instead of
// colliding.
//
// The aggregate link-flow table and the walk-flow table are kept as
// `Args.TransitLoaded<Per>` and `Args.TransitWalkFlow<Per>`, from the LAST
// class only for the aggregate (it is a diagnostic) and SUMMED for the walk
// legs, which `PostProcess` reads. S-30.
// ---------------------------------------------------------------------------
Macro "TA Link Flows" (Args, p, tper)
    suffix = RunMacro("Model Period Suffix", tper)
    n_cls = Args.transitClasses.length

    // ---- route attributes, by Route_ID -------------------------------------
    rt = CreateObject("Table", {FileName: Args.Routes, LayerType: "Route"})
    v_rid = rt.Route_ID
    v_rnm = rt.Route_Name
    v_rmd = nz(rt.Mode)
    v_rop = nz(rt.Operator)
    v_rhw = nz(rt.("Headway" + String(p)))
    n_rt = rt.GetRecordCount()
    rt = null
    if n_rt = 0
        then Throw("TA Link Flows: " + Args.Routes + " has no routes.")

    max_rid = r2i(ArrayMax(v2a(v_rid)))
    dim r_name[max_rid], r_mode[max_rid], r_oper[max_rid], r_hdwy[max_rid]
    for i = 1 to n_rt do
        k = r2i(v_rid[i])
        r_name[k] = v_rnm[i]
        r_mode[k] = v_rmd[i]
        r_oper[k] = v_rop[i]
        r_hdwy[k] = v_rhw[i]
    end

    // ---- stop id -> network node, off the route-stop layer ------------------
    st = CreateObject("Table", {FileName: Args.Routes, LayerType: "Stop"})
    v_sid = st.ID
    v_snd = nz(st.Node_ID)
    n_st = st.GetRecordCount()
    st = null

    max_sid = r2i(ArrayMax(v2a(v_sid)))
    dim s_node[max_sid]
    for i = 1 to n_st do
        s_node[r2i(v_sid[i])] = r2i(v_snd[i])
    end

    // ---- pass one: the segment spine and the per-class volumes -------------
    // maxseq first, so the key cannot collide.
    maxseq = 0
    for c = 1 to n_cls do
        f = RunMacro("TA Class Files", Args,
                     tper, RunMacro("Model Transit Class", c))
        if GetFileInfo(f.Flow) = null
            then Throw("TA Link Flows: " + f.Flow + " was not written. " +
                       "The assignment reported success without producing a " +
                       "flow table.")
        t = CreateObject("Table", {FileName: f.Flow})
        if t.GetRecordCount() > 0 then do
            m = r2i(t.Statistics({FieldName: "StopSequence", Method: "Max"}))
            if m > maxseq then maxseq = m
        end
        t = null
    end
    if maxseq = 0
        then Throw("TA Link Flows: every class's flow table for " + tper +
                   " is empty.")
    span = maxseq + 1
    max_key = max_rid * span + maxseq

    dim idx[max_key]
    dim sp_route[n_rt * span], sp_seq[n_rt * span], sp_from[n_rt * span]
    dim sp_to[n_rt * span], sp_mp1[n_rt * span], sp_mp2[n_rt * span]
    dim sp_ivt[n_rt * span]
    dim vol[n_rt * span, n_cls]
    n_seg = 0

    // ---- on and off per stop, summed over the classes ----------------------
    // Written out as well as used here: the boarding split by access kind is
    // what `PostProcess`'s station summary needs, and no other output carries
    // it.
    oo = RunMacro("TA On Offs", Args, tper, n_cls, max_sid, s_node)
    s_on = oo.On
    s_off = oo.Off

    for c = 1 to n_cls do
        cls = RunMacro("Model Transit Class", c)
        f = RunMacro("TA Class Files", Args, tper, cls)

        t = CreateObject("Table", {FileName: f.Flow})
        d = t.GetDataVectors({FieldNames: {"Route", "StopSequence",
                                           "From_Stop", "To_Stop", "From_MP",
                                           "To_MP", "TransitFlow",
                                           "BaseIVTT"}})
        n = t.GetRecordCount()
        t = null

        f_rt = nz(d.Route)
        f_sq = nz(d.StopSequence)
        f_fs = nz(d.From_Stop)
        f_ts = nz(d.To_Stop)
        f_m1 = nz(d.From_MP)
        f_m2 = nz(d.To_MP)
        f_fl = nz(d.TransitFlow)
        f_iv = nz(d.BaseIVTT)

        for i = 1 to n do
            rid = r2i(f_rt[i])
            seq = r2i(f_sq[i])
            if rid < 1 or rid > max_rid then continue
            key = rid * span + seq
            j = idx[key]
            if j = null then do
                n_seg = n_seg + 1
                j = n_seg
                idx[key] = j
                sp_route[j] = rid
                sp_seq[j] = seq
                sp_from[j] = r2i(f_fs[i])
                sp_to[j] = r2i(f_ts[i])
                sp_mp1[j] = f_m1[i]
                sp_mp2[j] = f_m2[i]
                sp_ivt[j] = f_iv[i]
            end
            vol[j][c] = nz(vol[j][c]) + f_fl[i]
        end
    end

    // ---- the walk legs, summed over the classes ----------------------------
    RunMacro("TA Walk Flows", Args, tper, n_cls)

    // ---- Cube's linko columns ---------------------------------------------
    fields = {{FieldName: "period", Type: "String", Width: 4,
               Description: "The transit period, upper case, as Cube writes " +
                            "it into trans.link.all"},
              {FieldName: "A", Type: "Integer",
               Description: "Network node at the segment's first stop"},
              {FieldName: "B", Type: "Integer",
               Description: "Network node at the segment's second stop"},
              {FieldName: "MODE", Type: "Integer",
               Description: "The route's CUBE mode, 1 Guideway 2 Commuter " +
                            "3 Local. Not the TransCAD mode id"},
              {FieldName: "OPERATOR", Type: "Integer"},
              {FieldName: "NAME", Type: "String", Width: 32,
               Description: "The Cube LINE name. LONGNAME, SHORTNAME and " +
                            "LINECODE do not carry -- S-29"},
              {FieldName: "DIST", Type: "Real", Decimals: 4,
               Description: "Milepost difference, a GEOMETRIC length where " +
                            "Cube's DIST is the coded link distance. S-31"},
              {FieldName: "TIME", Type: "Real", Decimals: 4,
               Description: "Segment in-vehicle minutes"},
              {FieldName: "LINKSEQ", Type: "Integer",
               Description: "Cube's LINKSEQ, here the stop sequence"},
              {FieldName: "HEADWAY", Type: "Real", Decimals: 2},
              {FieldName: "STOPA", Type: "Integer",
               Description: "1 by construction: a stop-to-stop segment has a " +
                            "stop at each end"},
              {FieldName: "STOPB", Type: "Integer"},
              {FieldName: "VOL", Type: "Real", Decimals: 4,
               Description: "Riders on the segment, summed over the four " +
                            "path classes"},
              {FieldName: "ONA", Type: "Real", Decimals: 4},
              {FieldName: "OFFA", Type: "Real", Decimals: 4},
              {FieldName: "ONB", Type: "Real", Decimals: 4},
              {FieldName: "OFFB", Type: "Real", Decimals: 4},
              {FieldName: "REV_VOL", Type: "Real", Decimals: 4,
               Description: "0. A two-way Cube LINE is expanded into two " +
                            "routes by dataprep, so the reverse direction " +
                            "has its own rows. S-29"},
              {FieldName: "REV_ONA", Type: "Real", Decimals: 4},
              {FieldName: "REV_OFFA", Type: "Real", Decimals: 4},
              {FieldName: "REV_ONB", Type: "Real", Decimals: 4},
              {FieldName: "REV_OFFB", Type: "Real", Decimals: 4}}
    for c = 1 to n_cls do
        cls = RunMacro("Model Transit Class", c)
        fields = fields + {{FieldName: "VOL_" + cls.PFName, Type: "Real",
                            Decimals: 4,
                            Description: "Cube's BYCLASS=Y: riders of the " +
                                         cls.PFName + " path class"}}
    end

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n_seg})

    dim v_a[n_seg], v_b[n_seg], v_md[n_seg], v_op[n_seg], v_nm[n_seg]
    dim v_di[n_seg], v_ti[n_seg], v_sq[n_seg], v_hw[n_seg]
    dim v_vo[n_seg], v_na[n_seg], v_fa[n_seg], v_nb[n_seg], v_fb[n_seg]
    dim v_cl[n_seg, n_cls]

    total = 0
    for j = 1 to n_seg do
        rid = sp_route[j]
        sa = sp_from[j]
        sb = sp_to[j]
        v_a[j] = if sa >= 1 and sa <= max_sid then nz(s_node[sa]) else 0
        v_b[j] = if sb >= 1 and sb <= max_sid then nz(s_node[sb]) else 0
        v_md[j] = nz(r_mode[rid])
        v_op[j] = nz(r_oper[rid])
        v_nm[j] = r_name[rid]
        v_di[j] = sp_mp2[j] - sp_mp1[j]
        v_ti[j] = sp_ivt[j]
        v_sq[j] = sp_seq[j]
        v_hw[j] = nz(r_hdwy[rid])
        s = 0
        for c = 1 to n_cls do
            x = nz(vol[j][c])
            v_cl[j][c] = x
            s = s + x
        end
        v_vo[j] = s
        total = total + s
        v_na[j] = if sa >= 1 and sa <= max_sid then nz(s_on[sa]) else 0
        v_fa[j] = if sa >= 1 and sa <= max_sid then nz(s_off[sa]) else 0
        v_nb[j] = if sb >= 1 and sb <= max_sid then nz(s_on[sb]) else 0
        v_fb[j] = if sb >= 1 and sb <= max_sid then nz(s_off[sb]) else 0
    end

    out.period = Upper(tper)
    out.A = a2v(v_a)
    out.B = a2v(v_b)
    out.MODE = a2v(v_md)
    out.OPERATOR = a2v(v_op)
    out.NAME = a2v(v_nm)
    out.DIST = a2v(v_di)
    out.TIME = a2v(v_ti)
    out.LINKSEQ = a2v(v_sq)
    out.HEADWAY = a2v(v_hw)
    out.STOPA = 1
    out.STOPB = 1
    out.VOL = a2v(v_vo)
    out.ONA = a2v(v_na)
    out.OFFA = a2v(v_fa)
    out.ONB = a2v(v_nb)
    out.OFFB = a2v(v_fb)
    for nm in {"REV_VOL", "REV_ONA", "REV_OFFA", "REV_ONB", "REV_OFFB"} do
        out.(nm) = 0
    end
    for c = 1 to n_cls do
        cls = RunMacro("Model Transit Class", c)
        dim col[n_seg]
        for j = 1 to n_seg do
            col[j] = v_cl[j][c]
        end
        out.("VOL_" + cls.PFName) = a2v(col)
    end

    target = Args.("TransitLinkFlow" + suffix)
    if target = null
        then Throw("TA Link Flows: Args.TransitLinkFlow" + suffix +
                   " is not declared.")
    if GetFileInfo(target) <> null then DeleteFile(target)
    out.Export({FileName: target})
    out = null

    // The aggregate link flows, from the LAST class run. A diagnostic: the
    // per-class tables are not summable here without a second key pass, and
    // the same information in summed form is the VOL column above.
    lastf = RunMacro("TA Class Files", Args, tper,
                     RunMacro("Model Transit Class", n_cls))
    agg_target = Args.("TransitLoaded" + suffix)
    if agg_target <> null and GetFileInfo(lastf.Agg) <> null then do
        if GetFileInfo(agg_target) <> null then DeleteFile(agg_target)
        agg = CreateObject("Table", {FileName: lastf.Agg})
        agg.Export({FileName: agg_target})
        agg = null
    end

    // The per-class scratch, gone. `.DCB` as well as `.bin`: a dictionary
    // left beside a deleted table is read on the next open and supplies a
    // schema that no longer matches.
    for c = 1 to n_cls do
        f = RunMacro("TA Class Files", Args,
                     tper, RunMacro("Model Transit Class", c))
        for k in {f.Flow, f.Walk, f.OnOff, f.Agg} do
            RunMacro("TA Drop Table", k)
        end
    end

    AppendToLogFile(0, "TransitAssignment " + tper + " link flows: " +
                   String(n_seg) + " route segments, boarded person-" +
                   "segments " + String(Round(total, 2)))
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Cube's `onoffs=Y`: boardings and alightings at every route stop, summed
// over the four path classes.
//
// Cube folds these into `trans.link.<trper>.dbf` as the `ONA` / `OFFA` /
// `ONB` / `OFFB` columns, and this file does that too. It ALSO writes them
// out on their own, because TransCAD splits a boarding by how the rider got
// there and Cube does not -- and that split is exactly what Cube's station
// summary reconstructs from its mode-12 and mode-13 leg rows:
//
//   Cube's n_acc      WalkAccessOn
//   Cube's n_egr      EgressOff
//   Cube's n_bd_busx  WalkTransferOn + DirectTransferOn
//   Cube's n_al_busx  WalkTransferOff + DirectTransferOff
//
// Reading it here rather than off the walk-leg link flows is the correct
// source and not a shortcut. Cube's mode-13 record is a generated LEG from a
// zone to a stop, one record per leg; TransCAD's walk-flow table is per LINK,
// so a walk path crossing three links would credit two intermediate nodes
// with an access boarding that never happened.
//
// The key is the STOP id alone. A route stop belongs to exactly one route, so
// (STOP, ROUTE) and STOP identify the same row.
//
// Returns the summed On and Off arrays indexed by stop id, which is what the
// caller's ONA/OFFA/ONB/OFFB columns are built from.
// ---------------------------------------------------------------------------
Macro "TA On Offs" (Args, tper, n_cls, max_sid, s_node)
    suffix = RunMacro("Model Period Suffix", tper)
    target = Args.("TransitOnOff" + suffix)
    if target = null
        then Throw("TA On Offs: Args.TransitOnOff" + suffix +
                   " is not declared.")

    cols = {"On", "Off", "WalkAccessOn", "DirectTransferOn",
            "WalkTransferOn", "DirectTransferOff", "WalkTransferOff",
            "EgressOff"}

    dim seen[max_sid], route[max_sid], slot[max_sid]
    for k = 1 to max_sid do
        slot[k] = 0
    end
    // CopyArray, not a bare assignment: an array assigned by name would leave
    // all eight keys aliasing one accumulator.
    acc = null
    for nm in cols do
        acc.(nm) = CopyArray(slot)
    end

    for c = 1 to n_cls do
        f = RunMacro("TA Class Files", Args,
                     tper, RunMacro("Model Transit Class", c))
        if GetFileInfo(f.OnOff) = null
            then Throw("TA On Offs: " + f.OnOff + " was not written.")
        t = CreateObject("Table", {FileName: f.OnOff})
        d = t.GetDataVectors({FieldNames: {"STOP", "ROUTE"} + cols})
        n = t.GetRecordCount()
        t = null

        v_st = nz(d.STOP)
        v_rt = nz(d.ROUTE)
        for nm in cols do
            v = nz(d.(nm))
            a = acc.(nm)
            for i = 1 to n do
                k = r2i(v_st[i])
                if k < 1 or k > max_sid then continue
                a[k] = nz(a[k]) + v[i]
            end
            acc.(nm) = a
        end
        for i = 1 to n do
            k = r2i(v_st[i])
            if k < 1 or k > max_sid then continue
            seen[k] = 1
            route[k] = r2i(v_rt[i])
        end
    end

    n_stop = 0
    for k = 1 to max_sid do
        if seen[k] = 1 then n_stop = n_stop + 1
    end
    if n_stop = 0
        then Throw("TA On Offs: " + tper + " produced no boarding or " +
                   "alighting rows at all.")

    fields = {{FieldName: "STOP", Type: "Integer",
               Description: "Route stop id"},
              {FieldName: "ROUTE", Type: "Integer"},
              {FieldName: "NODE", Type: "Integer",
               Description: "The network node the stop is tagged to"}}
    for nm in cols do
        fields = fields + {{FieldName: nm, Type: "Real", Decimals: 4,
                            Description: "Summed over the four path classes"}}
    end

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n_stop})

    dim v_s[n_stop], v_r[n_stop], v_n[n_stop]
    j = 0
    for k = 1 to max_sid do
        if seen[k] <> 1 then continue
        j = j + 1
        v_s[j] = k
        v_r[j] = route[k]
        v_n[j] = nz(s_node[k])
    end
    out.STOP = a2v(v_s)
    out.ROUTE = a2v(v_r)
    out.NODE = a2v(v_n)
    for nm in cols do
        a = acc.(nm)
        dim col[n_stop]
        j = 0
        for k = 1 to max_sid do
            if seen[k] <> 1 then continue
            j = j + 1
            col[j] = nz(a[k])
        end
        out.(nm) = a2v(col)
    end

    if GetFileInfo(target) <> null then DeleteFile(target)
    out.Export({FileName: target})
    out = null

    Return({On: acc.On, Off: acc.Off})
endMacro


// ---------------------------------------------------------------------------
// The walk-leg flows, summed over the four classes onto one table per period.
//
// This is the only place Cube's mode-12 and mode-13 rows survive. Cube writes
// them into `trans.link.<trper>.dbf` alongside the route rows, because its
// `linko` is a LINK table and a nontransit leg is a link; TransCAD keeps them
// in a separate link-keyed table with a column per leg kind and per
// direction.
//
// NOTHING IN THIS MODEL READS THEM. The station summary that would have is
// served by the on-off table instead, for the reason `TA On Offs` gives: a
// TransCAD walk flow is per LINK where a Cube nontransit leg is per LEG, so a
// walk path crossing three links would credit two nodes that are not stops.
// They are written because Cube writes them (`NTLEGS` defaults to Y) and
// because link-level walk volumes are worth having.
//
//   Cube mode 12  XFER  stop to stop      AB/BA_Xfer_Walk_Flow
//   Cube mode 13  WACC  zone to stop      AB/BA_Access_Walk_Flow
//                       and stop to zone  AB/BA_Egress_Walk_Flow
//
// Cube's own GENERATE codes ONE block for access and egress, `DIRECTION=3`,
// with `NTLEGMODE=13`, which is why its mode-13 rows carry both and why mode
// 14 is declared and never emitted (I-03).
//
// Summed POSITIONALLY, after checking that the four tables agree on their
// ROW COUNT. They are four runs over the same network, so a disagreement means
// the network changed under them and a positional add would be wrong rather
// than merely misaligned.
//
// The count is a weaker test than comparing `ID1` itself, and the comment here
// claimed the stronger one until 2026-08-23. Two tables with the same row
// count in a different order would pass it and be summed onto the wrong links.
// It is left as a count because the four runs share one `.tnw` built once per
// period, so a reordering would mean the engine emitted the same link set in
// two orders within one period, which nothing suggests it does.
// ---------------------------------------------------------------------------
Macro "TA Walk Flows" (Args, tper, n_cls)
    suffix = RunMacro("Model Period Suffix", tper)
    target = Args.("TransitWalkFlow" + suffix)
    if target = null
        then Throw("TA Walk Flows: Args.TransitWalkFlow" + suffix +
                   " is not declared.")

    cols = {"AB_NonTransitFlow", "BA_NonTransitFlow",
            "AB_Access_Walk_Flow", "BA_Access_Walk_Flow",
            "AB_Xfer_Walk_Flow", "BA_Xfer_Walk_Flow",
            "AB_Egress_Walk_Flow", "BA_Egress_Walk_Flow"}

    base = null
    v_id = null
    n = 0
    sums = null

    for c = 1 to n_cls do
        f = RunMacro("TA Class Files", Args,
                     tper, RunMacro("Model Transit Class", c))
        if GetFileInfo(f.Walk) = null
            then Throw("TA Walk Flows: " + f.Walk + " was not written.")
        t = CreateObject("Table", {FileName: f.Walk})
        d = t.GetDataVectors({FieldNames: {"ID1"} + cols})
        m = t.GetRecordCount()
        t = null

        if c = 1 then do
            n = m
            v_id = d.ID1
            sums = null
            for nm in cols do
                sums.(nm) = nz(d.(nm))
            end
        end
        else do
            if m <> n
                then Throw("TA Walk Flows: " + tper + " class " + String(c) +
                           " wrote " + String(m) + " walk rows where class " +
                           "1 wrote " + String(n) + ". The four runs are on " +
                           "the same network and must agree.")
            // `nz()` on both sides, as every other accumulator in this
            // file does: GISDK vector arithmetic propagates a null, so one
            // null in one class's column would null that link in the output.
            for nm in cols do
                sums.(nm) = nz(sums.(nm)) + nz(d.(nm))
            end
        end
    end

    fields = {{FieldName: "ID1", Type: "Integer",
               Description: "Transit geography link id"}}
    for nm in cols do
        fields = fields + {{FieldName: nm, Type: "Real", Decimals: 4,
                            Description: "Summed over the four path classes"}}
    end

    out = CreateObject("Table", {Fields: fields})
    out.AddRows({EmptyRows: n})
    out.ID1 = v_id
    for nm in cols do
        out.(nm) = sums.(nm)
    end

    if GetFileInfo(target) <> null then DeleteFile(target)
    out.Export({FileName: target})
    out = null
    Return(1)
endMacro


// ---------------------------------------------------------------------------
// Delete a `.bin` and the `.DCB` beside it. A dictionary outliving its data
// file is read on the next open of the same name and supplies a schema the
// new data does not have.
// ---------------------------------------------------------------------------
Macro "TA Drop Table" (path)
    if path = null then Return(0)
    if GetFileInfo(path) <> null then DeleteFile(path)
    dcb = GetFilenamePart(path, "Path") + GetFilenamePart(path, "Title") +
          ".DCB"
    if GetFileInfo(dcb) <> null then DeleteFile(dcb)
    Return(1)
endMacro
