// TransCAD supply export for the model-output dashboard (workstream W2).
//
// Reads a TransCAD line layer (and, optionally, per-period flow tables) and
// writes the data-package pieces only TransCAD can read natively:
//   <PackageDir>\network\geometry.json      link geometry (WGS84, quantized)
//   <PackageDir>\network\links_<period>.csv per-period link results (optional)
//
// Every model-specific name comes from the JSON config
// (adapters\transcad\<model>.json). Nothing here knows about SACSIM23, so a
// trip-based model reuses it with its own config.
//
// Entry points:
//   RunMacro("Dashboard Supply Export", Args)   model step / end-of-run hook
//     Args.OutputDir   run output folder; config paths are relative to it
//     Args.ConfigFile  the model's JSON config
//     Args.PackageDir  <library>\<scenario_id>
//     Args.WriteLinks  1 to also write links_<period>.csv (default 0)
//   Returns a one-line summary string.

Macro "Dashboard Supply Export" (Args)
    out_dir = RunMacro("DSE Slash", Args.OutputDir)
    pkg_dir = RunMacro("DSE Slash", Args.PackageDir)
    write_links = Args.WriteLinks
    cfg = RunMacro("DSE Read Config", Args.ConfigFile)
    hw = cfg.highway

    RunMacro("DSE Ensure Dir", pkg_dir + "network")

    map = CreateObject("Map", {FileName: out_dir + hw.line_db})
    layers = map.GetLayerNames()
    nlyr = layers[1]
    llyr = layers[2]                    // a line .dbd is {node, line}
    tbl = CreateObject("Table", llyr)

    ids = tbl.(hw.link_id_field)
    n = ids.length
    keep = RunMacro("DSE Eval Filter", tbl, hw.show_filter, n)

    t_start = GetDateAndTime()
    geo = RunMacro("DSE Write Geometry", tbl, llyr, nlyr, hw, ids, keep, pkg_dir + "network\\geometry.json", out_dir + hw.line_db)
    summary = "links=" + i2s(n) + " shown=" + i2s(geo.n_links) + " nodes=" + i2s(geo.n_nodes) + " shape_links=" + i2s(geo.n_shaped)

    if write_links = 1 then do
        rows = RunMacro("DSE Write Link Results", tbl, hw, ids, keep, out_dir, pkg_dir + "network\\")
        summary = summary + " link_rows=" + i2s(rows)
    end
    Return(summary + " started=" + t_start + " finished=" + GetDateAndTime())
endMacro


// ---------------------------------------------------------------- geometry

// Writes columnar JSON:
//   nodes: {id, x, y}     quantized lon/lat as integers (value * quantization = degrees)
//   links: {id, a, b, fclass, fclass_native, name}
//   shapes: {"<link id>": [dx1, dy1, dx2, dy2, ...]} interior shape points only,
//           deltas chained from the a-node; absent for straight links.
Macro "DSE Write Geometry" (tbl, llyr, nlyr, hw, ids, keep, out_file, src_file)
    n = ids.length
    gf = hw.geometry_fields
    fclass_v = tbl.(gf.fclass)
    name_v = null
    if gf.name <> null then name_v = tbl.(gf.name)
    fm = hw.fclass_map
    // TransCAD stores coordinates as integer millionths of a degree.
    qdiv = hw.quantization * 1000000

    ntbl = CreateObject("Table", nlyr)

    max_node = r2i(ntbl.Statistics({FieldName: "ID", Method: "Max"}))
    if max_node > 50000000 then Throw("node IDs too large for a dense index: " + i2s(max_node))
    dim nx[max_node]
    dim ny[max_node]

    nk = 0
    for i = 1 to n do
        if keep[i] = 1 then nk = nk + 1
    end
    dim k_id[nk]
    dim k_a[nk]
    dim k_b[nk]
    dim k_fc[nk]
    dim k_fn[nk]
    dim k_nm[nk]
    dim k_shape[nk]

    SetLayer(llyr)                      // GetLine / GetEndpoints read the global current layer
    k = 0
    n_shaped = 0
    for i = 1 to n do
        if keep[i] = 1 then do
            k = k + 1
            id = r2i(ids[i])
            ends = GetEndpoints(id)
            pts = GetLine(id)
            np = pts.length
            a = ends[1]
            b = ends[2]
            ax = r2i(Round(pts[1].lon / qdiv, 0))
            ay = r2i(Round(pts[1].lat / qdiv, 0))
            nx[a] = ax
            ny[a] = ay
            nx[b] = r2i(Round(pts[np].lon / qdiv, 0))
            ny[b] = r2i(Round(pts[np].lat / qdiv, 0))
            if np > 2 then do
                s = ""
                px = ax
                py = ay
                for j = 2 to np - 1 do
                    qx = r2i(Round(pts[j].lon / qdiv, 0))
                    qy = r2i(Round(pts[j].lat / qdiv, 0))
                    s = s + (if j > 2 then "," else "") + i2s(qx - px) + "," + i2s(qy - py)
                    px = qx
                    py = qy
                end
                k_shape[k] = s
                n_shaped = n_shaped + 1
            end
            k_id[k] = id
            k_a[k] = a
            k_b[k] = b
            native = fclass_v[i]
            k_fn[k] = native
            fc = "other"
            if native <> null then do
                entry = fm.(i2s(r2i(native)))
                if entry <> null then fc = entry.fclass
            end
            k_fc[k] = fc
            if name_v <> null then k_nm[k] = name_v[i]
        end
    end

    // distinct nodes, in ascending ID order
    nn = 0
    for i = 1 to max_node do
        if nx[i] <> null then nn = nn + 1
    end
    dim n_id[nn]
    m = 0
    for i = 1 to max_node do
        if nx[i] <> null then do
            m = m + 1
            n_id[m] = i
        end
    end

    f = OpenFile(out_file, "w")         // plain text output; no Table writer emits JSON
    WriteLine(f, "{")
    WriteLine(f, "\"schema\": \"dashboard_geometry/0.1\",")
    WriteLine(f, "\"crs\": \"EPSG:4326\",")
    WriteLine(f, "\"quantization\": " + String(hw.quantization) + ",")
    WriteLine(f, "\"source\": " + RunMacro("DSE Json Str", src_file) + ",")
    WriteLine(f, "\"nodes\": {")
    RunMacro("DSE Write Int Array", f, "id", n_id, nn, ",")
    dim tmp[nn]
    for i = 1 to nn do tmp[i] = nx[n_id[i]] end
    RunMacro("DSE Write Int Array", f, "x", tmp, nn, ",")
    for i = 1 to nn do tmp[i] = ny[n_id[i]] end
    RunMacro("DSE Write Int Array", f, "y", tmp, nn, "")
    WriteLine(f, "},")
    WriteLine(f, "\"links\": {")
    RunMacro("DSE Write Int Array", f, "id", k_id, nk, ",")
    RunMacro("DSE Write Int Array", f, "a", k_a, nk, ",")
    RunMacro("DSE Write Int Array", f, "b", k_b, nk, ",")
    RunMacro("DSE Write Str Array", f, "fclass", k_fc, nk, ",")
    RunMacro("DSE Write Int Array", f, "fclass_native", k_fn, nk, ",")
    RunMacro("DSE Write Str Array", f, "name", k_nm, nk, "")
    WriteLine(f, "},")
    WriteLine(f, "\"shapes\": {")
    w = 0
    for k = 1 to nk do
        if k_shape[k] <> null then do
            w = w + 1
            WriteLine(f, (if w > 1 then "," else "") + "\"" + i2s(k_id[k]) + "\": [" + k_shape[k] + "]")
        end
    end
    WriteLine(f, "}")
    WriteLine(f, "}")
    CloseFile(f)
    Return({n_links: nk, n_nodes: nn, n_shaped: n_shaped})
endMacro


// ---------------------------------------------------------------- link results

// One CSV per highway period plus a daily file. One row per shown link and
// existing direction. Columns follow DATA_CONTRACT section 5.
Macro "DSE Write Link Results" (tbl, hw, ids, keep, out_dir, net_dir)
    n = ids.length
    max_id = r2i(tbl.Statistics({FieldName: hw.link_id_field, Method: "Max"}))
    if max_id > 50000000 then Throw("link IDs too large for a dense index: " + i2s(max_id))
    groups = hw.class_groups
    ng = groups.length
    dirs = hw.directions
    nd = dirs.length
    ff = hw.flow_fields
    lf = hw.link_fields
    cap_null = hw.capacity_null_at_or_above
    fft_null = hw.ff_time_null_at_or_above

    header = "link_id,dir,vol_total"
    for g = 1 to ng do header = header + ",vol_" + groups[g].id end
    header = header + ",vol_pce,capacity,vc,ff_speed,cong_speed,vmt,vht,vhd"

    // daily accumulators, one slot per (link, direction)
    slots = n * nd
    dim d_seen[slots]
    dim d_vol[slots]
    dim d_pce[slots]
    dim d_vmt[slots]
    dim d_vht[slots]
    dim d_vhd[slots]
    dim d_vc[slots]
    dim d_ffs[slots]
    dim d_grp[slots, ng]
    for s = 1 to slots do
        d_vol[s] = 0
        d_pce[s] = 0
        d_vmt[s] = 0
        d_vht[s] = 0
        d_vhd[s] = 0
        for g = 1 to ng do d_grp[s][g] = 0 end
    end

    rows = 0
    for p in hw.periods do
        pid = p.id
        flow = CreateObject("Table", {FileName: out_dir + Substitute(hw.flow_table, "{period}", pid, )})
        fid = flow.(hw.flow_id_field)
        dim fpos[max_id]
        for j = 1 to fid.length do
            x = r2i(fid[j])
            if x >= 1 and x <= max_id then fpos[x] = j
        end

        f = OpenFile(net_dir + "links_" + pid + ".csv", "w")
        WriteLine(f, header)
        for di = 1 to nd do
            dr = dirs[di]
            fp = dr.flow_prefix
            lp = dr.link_prefix
            exists_v = flow.(RunMacro("DSE Tpl", hw.direction_exists_field, fp, pid, null))
            vol_v = flow.(RunMacro("DSE Tpl", ff.volume, fp, pid, null))
            pce_v = flow.(RunMacro("DSE Tpl", ff.volume_pce, fp, pid, null))
            vc_v = flow.(RunMacro("DSE Tpl", ff.vc, fp, pid, null))
            vmt_v = flow.(RunMacro("DSE Tpl", ff.vmt, fp, pid, null))
            vht_v = flow.(RunMacro("DSE Tpl", ff.vht, fp, pid, null))
            spd_v = flow.(RunMacro("DSE Tpl", ff.speed, fp, pid, null))
            dim grp_v[ng]
            for g = 1 to ng do
                acc = null
                for c in groups[g].classes do
                    cv = flow.(RunMacro("DSE Tpl", hw.class_field, fp, pid, c))
                    acc = if acc = null then cv else acc + cv
                end
                grp_v[g] = acc
            end
            cap_v = tbl.(RunMacro("DSE Tpl", lf.capacity, lp, pid, null))
            ffs_v = tbl.(RunMacro("DSE Tpl", lf.ff_speed, lp, pid, null))
            fft_v = tbl.(RunMacro("DSE Tpl", lf.ff_time, lp, pid, null))

            for i = 1 to n do
                if keep[i] = 1 then do
                    j = fpos[r2i(ids[i])]
                    if j <> null then do
                        if exists_v[j] <> null then do
                            vol = nz(vol_v[j])
                            vht = nz(vht_v[j])
                            vmt = nz(vmt_v[j])
                            cap = cap_v[i]
                            if cap <> null then do
                                if cap >= cap_null then cap = null
                            end
                            fft = fft_v[i]
                            if fft <> null then do
                                if fft >= fft_null then fft = null
                            end
                            vhd = null
                            if fft <> null then vhd = Max(0, vht - vol * fft / 60)
                            line = i2s(r2i(ids[i])) + "," + dr.id + "," + Format(vol, "*0.0")
                            s = (i - 1) * nd + di
                            for g = 1 to ng do
                                gv = nz(grp_v[g][j])
                                line = line + "," + Format(gv, "*0.0")
                                d_grp[s][g] = d_grp[s][g] + gv
                            end
                            line = line + "," + Format(nz(pce_v[j]), "*0.0")
                            line = line + "," + (if cap = null then "" else Format(cap, "*0"))
                            line = line + "," + (if vc_v[j] = null then "" else Format(vc_v[j], "*0.0000"))
                            line = line + "," + (if ffs_v[i] = null then "" else Format(ffs_v[i], "*0.0"))
                            line = line + "," + (if spd_v[j] = null then "" else Format(spd_v[j], "*0.0"))
                            line = line + "," + Format(vmt, "*0.00") + "," + Format(vht, "*0.000")
                            line = line + "," + (if vhd = null then "" else Format(vhd, "*0.000"))
                            WriteLine(f, line)
                            rows = rows + 1

                            d_seen[s] = 1
                            d_vol[s] = d_vol[s] + vol
                            d_pce[s] = d_pce[s] + nz(pce_v[j])
                            d_vmt[s] = d_vmt[s] + vmt
                            d_vht[s] = d_vht[s] + vht
                            if vhd <> null then d_vhd[s] = d_vhd[s] + vhd
                            if vc_v[j] <> null then do
                                if d_vc[s] = null then d_vc[s] = vc_v[j]
                                else if vc_v[j] > d_vc[s] then d_vc[s] = vc_v[j]
                            end
                            d_ffs[s] = ffs_v[i]
                        end
                    end
                end
            end
        end
        CloseFile(f)
        flow = null                     // release the period's flow table before opening the next
    end

    // daily: sums over periods; vc is the peak period V/C; capacity is not
    // meaningful across periods and is left blank
    f = OpenFile(net_dir + "links_" + hw.daily_period.id + ".csv", "w")
    WriteLine(f, header)
    for di = 1 to nd do
        for i = 1 to n do
            s = (i - 1) * nd + di
            if d_seen[s] = 1 then do
                line = i2s(r2i(ids[i])) + "," + dirs[di].id + "," + Format(d_vol[s], "*0.0")
                for g = 1 to ng do line = line + "," + Format(d_grp[s][g], "*0.0") end
                line = line + "," + Format(d_pce[s], "*0.0") + ","
                line = line + "," + (if d_vc[s] = null then "" else Format(d_vc[s], "*0.0000"))
                line = line + "," + (if d_ffs[s] = null then "" else Format(d_ffs[s], "*0.0"))
                line = line + "," + (if d_vht[s] > 0 then Format(d_vmt[s] / d_vht[s], "*0.0") else "")
                line = line + "," + Format(d_vmt[s], "*0.00") + "," + Format(d_vht[s], "*0.000")
                line = line + "," + Format(d_vhd[s], "*0.000")
                WriteLine(f, line)
                rows = rows + 1
            end
        end
    end
    CloseFile(f)
    Return(rows)
endMacro


// ---------------------------------------------------------------- helpers

Macro "DSE Read Config" (cfg_file)
    if GetFileInfo(cfg_file) = null then Throw("config not found: " + cfg_file)
    f = OpenFile(cfg_file, "r")         // a JSON text file; no table opener applies
    lines = ReadArray(f)
    CloseFile(f)
    txt = ""
    for ln in lines do
        if ln <> null then txt = txt + ln + " "
    end
    Return(JsonToArray(txt))
endMacro

// {dir}, {period}, {class} substitution in a field-name template
Macro "DSE Tpl" (tpl, dir_prefix, period, cls)
    s = Substitute(tpl, "{dir}", dir_prefix, )
    if period <> null then s = Substitute(s, "{period}", period, )
    if cls <> null then s = Substitute(s, "{class}", cls, )
    Return(s)
endMacro

// Evaluates the config filter ([[field, op, value], ...], AND-ed) to a 1/0 array.
// A null field value fails every clause.
Macro "DSE Eval Filter" (tbl, filter, n)
    dim keep[n]
    for i = 1 to n do keep[i] = 1 end
    if filter = null then Return(keep)
    for clause in filter do
        v = tbl.(clause[1])
        op = Lower(clause[2])
        rhs = clause[3]
        for i = 1 to n do
            if keep[i] = 1 then do
                if RunMacro("DSE Test", v[i], op, rhs) = 0 then keep[i] = 0
            end
        end
    end
    Return(keep)
endMacro

Macro "DSE Test" (x, op, rhs)
    if x = null then Return(0)
    if op = "in" or op = "not in" then do
        hit = 0
        for r in rhs do
            if x = r then hit = 1
        end
        if op = "in" then Return(hit)
        Return(1 - hit)
    end
    if op = "=" then Return(if x = rhs then 1 else 0)
    if op = "!=" then Return(if x <> rhs then 1 else 0)
    if op = "<" then Return(if x < rhs then 1 else 0)
    if op = "<=" then Return(if x <= rhs then 1 else 0)
    if op = ">" then Return(if x > rhs then 1 else 0)
    if op = ">=" then Return(if x >= rhs then 1 else 0)
    Throw("unknown filter operator: " + op)
endMacro

// Writes  "name": [v1, v2, ...]  in lines of 1000 values; nulls become null.
Macro "DSE Write Int Array" (f, name, arr, n, trailer)
    WriteLine(f, "\"" + name + "\": [")
    line = ""
    for i = 1 to n do
        v = arr[i]
        line = line + (if v = null then "null" else i2s(r2i(v)))
        if i < n then line = line + ","
        if Mod(i, 1000) = 0 or i = n then do
            WriteLine(f, line)
            line = ""
        end
    end
    WriteLine(f, "]" + trailer)
endMacro

Macro "DSE Write Str Array" (f, name, arr, n, trailer)
    WriteLine(f, "\"" + name + "\": [")
    line = ""
    for i = 1 to n do
        v = arr[i]
        line = line + (if v = null then "null" else RunMacro("DSE Json Str", v))
        if i < n then line = line + ","
        if Mod(i, 1000) = 0 or i = n then do
            WriteLine(f, line)
            line = ""
        end
    end
    WriteLine(f, "]" + trailer)
endMacro

Macro "DSE Json Str" (s)
    s = Substitute(s, "\\", "\\\\", )
    s = Substitute(s, "\"", "\\\"", )
    Return("\"" + s + "\"")
endMacro

Macro "DSE Slash" (path)
    if Right(path, 1) <> "\\" then path = path + "\\"
    Return(path)
endMacro

// Creates a folder and any missing parents. Accepts an absolute path with a drive letter.
Macro "DSE Ensure Dir" (path)
    parts = ParseString(path, "\\")
    cur = parts[1]
    for i = 2 to parts.length do
        cur = cur + "\\" + parts[i]
        if GetDirectoryInfo(cur, "Directory") = null then CreateDirectory(cur)
    end
endMacro
