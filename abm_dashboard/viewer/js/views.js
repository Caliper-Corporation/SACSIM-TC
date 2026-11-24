/* View-spec interpreter. A tab is a list of view specs (config/views.json); each spec
   names a source (summary table or package file), the dims and the measure, and a
   view type. This file builds the panel chrome and dispatches to charts.js / maps.js. */
(function (A) {
  "use strict";

  const MODES = [
    { value: "scenario", label: "Scenario" },
    { value: "reference", label: "Reference" },
    { value: "delta", label: "Δ" },
    { value: "pct", label: "%Δ" },
  ];
  A.MODES = MODES;

  // ------------------------------------------------------------------ availability
  /** Does a package carry what this view needs? */
  A.viewAvailable = function (spec, pkg) {
    if (!pkg) return false;
    switch (spec.type) {
      case "scenarios": case "notes": return true;
      case "section": return true;
      case "vmt_change": return A.vmtChangeAvailable(spec, pkg);
      case "run_status": return !!pkg.manifest.run;
      case "map_links": return pkg.hasLinks;
      case "map_areas":
        if (spec.geographies) return geographyLevels(spec).some((g) => { const s2 = withLevel(spec, g.level); return sourceHas(pkg, (s2.measures && s2.measures[0].source) || s2.source, (s2.measures && s2.measures[0].measure) || s2.measure); });
        return !!(A.lib && (A.lib.project.area_geometry || {})[spec.level || "district"] && A.lib.geometry[A.lib.project.area_geometry[spec.level || "district"].id]) && sourceHas(pkg, spec.source, (spec.measures && spec.measures[0].measure) || spec.measure);
      case "flows": return (spec.levels || []).some((l) => sourceHas(pkg, l.source, "workers") || sourceHas(pkg, l.source, (spec.measures || [{}])[0].measure));
      case "not_modeled": return true;
      case "time_use_donut": return !!pkg.tables[spec.source || "time_use_minutes"];
      case "time_use_area": return !!(pkg.tables["time_use_by_slot_person_type"] || pkg.tables["time_use_by_slot_county"]);
      case "mode_donut": return !!pkg.tables[spec.source];
      case "start_duration": return !!(pkg.tables[spec.sources.tour] || pkg.tables[spec.sources.activity]);
      case "mode_switch_sankey": return !!pkg.tables[spec.source];
      case "link_histogram": case "corridors": case "corridor_sankey": case "overloading": return pkg.hasLinks;
      case "equity_compare": case "equity_mode_share": case "equity_summary": return !!(pkg.tables.equity_travel && pkg.tables.equity_persons);
      case "anim_population_3d": return !!pkg.tables[spec.source || "presence_by_hex_hour"];
      case "anim_day_in_life": return !!(pkg.tables.time_use_by_slot_person_type || pkg.tables.time_use_by_slot_county);
      case "anim_dots_map": return !!pkg.tables.day_sample;
      case "validation_counts": case "validation_rmse": case "validation_screenlines": case "validation_transit":
      case "survey_shares": case "tlfd_coincidence": return A.validationAvailable(spec, pkg);
      case "convergence": case "feedback": return !!(pkg.diag.convergence && pkg.diag.convergence.length);
      case "steps": return !!(pkg.diag.steps && pkg.diag.steps.length);
      case "messages": return !!pkg.diag.messages;
      case "kpis": return spec.items.some((it) => sourceHas(pkg, it.source, it.measure));
      default:
        if (spec.measures) return spec.measures.some((m) => sourceHas(pkg, m.source || spec.source, m.measure));
        return sourceHas(pkg, spec.source, spec.measure);
    }
  };
  function sourceHas(pkg, source, measure) {
    const t = pkg.tables[source];
    if (!t) return false;
    if (!measure) return true;
    return A.specMeasures(measure).every((m) => t.measureByName.has(m));
  }

  // ------------------------------------------------------------------ context helpers
  A.makeLabeler = function (lib, scen) {
    const L = lib.labels || {};
    const alias = L._aliases || {};
    const districtLabels = new Map();
    for (const [level, lvl] of Object.entries(lib.project.area_geometry || {})) {
      const g = lib.geometry[lvl.id];
      if (g && g.features) for (const f of g.features) districtLabels.set(level + ":" + f.properties[lvl.key || "id"], f.properties[lvl.label_field || "label"]);
    }
    const prefix = L._prefix || {};
    const periods = new Map();
    for (const p of lib.order.map((id) => lib.packages[id])) {
      for (const x of (p.manifest.periods && p.manifest.periods.highway) || []) if (!periods.has(x.id)) periods.set(x.id, x.label);
      for (const x of (p.manifest.periods && p.manifest.periods.transit) || []) if (!periods.has(x.id)) periods.set(x.id, x.label);
    }
    if (!periods.has("day")) periods.set("day", "Daily");
    const dimOf = (d) => alias[d] || d;
    function label(dim, v) {
      const d = dimOf(dim);
      if (v == null) return "–";
      if (d === "period") return periods.get(v) || v;
      const g = districtLabels.get(d + ":" + v);
      if (g) return g;
      const m = L[d];
      if (m && m[v] != null) return m[v];
      if (prefix[d] && String(v).trim() !== "" && !isNaN(+v)) return prefix[d] + v;
      return String(v);
    }
    function domain(dim, values) {
      const d = dimOf(dim);
      const uniq = [...new Set(values.map(String))];
      let order = [];
      if (d === "period") order = [...periods.keys()];
      else if (L[d]) order = Object.keys(L[d]);
      const known = order.filter((k) => uniq.includes(k));
      const rest = uniq.filter((k) => !order.includes(k));
      const numeric = rest.every((k) => k !== "" && !isNaN(+k));
      rest.sort(numeric ? (a, b) => a - b : (a, b) => label(dim, a).localeCompare(label(dim, b)));
      return known.concat(rest);
    }
    function order(dim, rows, sort, valFn) {
      if (sort === "value") return rows.slice().sort((a, b) => (valFn(b) || 0) - (valFn(a) || 0));
      const dom = domain(dim, rows.map((r) => r.keys[dim]));
      const pos = new Map(dom.map((k, i) => [k, i]));
      return rows.slice().sort((a, b) => pos.get(String(a.keys[dim])) - pos.get(String(b.keys[dim])));
    }
    return { label, domain, order };
  };

  // ------------------------------------------------------------------ panel chrome
  function panel(spec) {
    const titles = A.el("div", { class: "view-titles" }, [
      A.el("h3", { class: "view-title", text: spec.title }),
      spec.subtitle ? A.el("p", { class: "view-sub", text: spec.subtitle }) : null,
    ]);
    const ctrls = A.el("div", { class: "view-ctrls" });
    const head = A.el("div", { class: "view-head" }, [titles, ctrls]);
    const body = A.el("div", { class: "view-body" });
    const foot = A.el("div", { class: "view-foot" });
    const el = A.el("section", { class: "view w-" + (spec.width || "half"), "aria-label": spec.title }, [head, body, foot]);
    return { el, ctrls, body, foot, titles };
  }

  function modeControl(vstate, ctx, onChange) {
    return A.seg(MODES.map((m) => Object.assign({}, m, { disabled: m.value !== "scenario" && !ctx.hasRef, title: !ctx.hasRef && m.value !== "scenario" ? "Pick a reference scenario to compare" : null })),
      vstate.mode, (v) => { vstate.mode = v; onChange(); }, "small");
  }

  /** Mode for a view: its own choice, constrained by whether a reference exists. */
  function effectiveMode(vstate, ctx) {
    if (!ctx.hasRef) return "scenario";
    return vstate.mode || "scenario";
  }

  // ------------------------------------------------------------------ comparison table
  function compareTable(rows, dims, kind, ctx, total, spec) {
    const cols = dims.map((d) => ({ key: "dim:" + d, label: spec.dimLabels && spec.dimLabels[d] ? spec.dimLabels[d] : ctx.dimTitle(d), dim: d }));
    cols.push({ key: "scen", label: ctx.scenLabel });
    if (ctx.hasRef) cols.push({ key: "ref", label: ctx.refLabel }, { key: "delta", label: "Δ" }, { key: "pct", label: "%Δ" });
    const st = { by: null, dir: 1 };
    const wrap = A.el("div", { class: "tbl-wrap" });
    function val(r, c) {
      if (c.dim) return ctx.label(c.dim, r.keys[c.dim]);
      if (c.key === "pct") return r.pctSuppressed ? null : r.pct;
      return r[c.key];
    }
    function cell(r, c) {
      const v = val(r, c);
      if (c.dim) return A.el("td", { class: "dim", text: v });
      const low = (c.key === "scen" && r.lowNScen) || (c.key === "ref" && r.lowNRef) || ((c.key === "delta" || c.key === "pct") && r.lowN);
      let text, cls = low ? "low" : "";
      if (c.key === "delta") { text = A.fmtDelta(v, kind); if (v) cls += v > 0 ? " pos" : " neg"; }
      else if (c.key === "pct") { text = r.pctSuppressed ? "n/a" : A.fmtPct(v); if (r.pctSuppressed) cls += " na"; else if (v) cls += v > 0 ? " pos" : " neg"; }
      else text = A.fmt(v, kind);
      return A.el("td", { class: cls.trim() || null, text, title: low ? "Small sample: fewer than " + ctx.noise.min_records + " records" : null });
    }
    function draw() {
      wrap.innerHTML = "";
      let data = rows.slice();
      if (st.by) {
        const c = cols.find((x) => x.key === st.by);
        data.sort((a, b) => {
          const va = val(a, c), vb = val(b, c);
          if (va == null) return 1;
          if (vb == null) return -1;
          return (typeof va === "string" ? va.localeCompare(vb) : va - vb) * st.dir;
        });
      }
      const thead = A.el("thead", null, A.el("tr", null, cols.map((c) => {
        const th = A.el("th", { scope: "col", text: c.label, "aria-sort": st.by === c.key ? (st.dir > 0 ? "ascending" : "descending") : null });
        th.addEventListener("click", () => { st.dir = st.by === c.key ? -st.dir : c.dim ? 1 : -1; st.by = c.key; draw(); });
        return th;
      })));
      const tbody = A.el("tbody", null, data.map((r) => {
        const tr = A.el("tr", { class: r.status === "scen_only" || r.status === "ref_only" ? "only" : null, "data-only": r.status === "scen_only" ? "new" : r.status === "ref_only" ? "removed" : null }, cols.map((c) => cell(r, c)));
        return tr;
      }));
      const t = A.el("table", { class: "tbl" }, [thead, tbody]);
      if (total) {
        const tf = A.el("tfoot", null, A.el("tr", null, cols.map((c, i) => (c.dim ? A.el("td", { class: "dim", text: i === 0 ? "Total" : "" }) : cell(total, c)))));
        t.append(tf);
      }
      wrap.append(t);
    }
    draw();
    wrap.csv = function () {
      const head = cols.map((c) => (c.dim ? c.dim : c.key === "scen" ? "scenario" : c.key === "ref" ? "reference" : c.key));
      const lines = [head.join(",")];
      for (const r of rows) lines.push(cols.map((c) => { const v = c.dim ? r.keys[c.dim] : val(r, c); return v == null ? "" : typeof v === "string" && /[",]/.test(v) ? `"${v.replace(/"/g, '""')}"` : v; }).join(","));
      return lines.join("\n");
    };
    return wrap;
  }

  // ------------------------------------------------------------------ comparison views
  /** The active measure option. An option may switch the table and its dims too
   *  (source, x, y, key), so one view can show measures from sibling tables. */
  /** spec.suffixes {label, options: [{value, label}]}: a choice that appends a suffix to the
   *  measure columns (e.g. vehicle class: vmt -> vmt_truck). Measures marked noSuffix keep theirs. */
  function withSuffix(measure, suf) {
    if (!suf || measure == null) return measure;
    if (typeof measure === "string") return measure + suf;
    if (measure.ratio) return Object.assign({}, measure, { ratio: measure.ratio.map((x) => (typeof x === "string" ? x + suf : Object.assign({}, x, { measure: x.measure + suf }))) });
    if (measure.measure) return Object.assign({}, measure, { measure: measure.measure + suf });
    return measure;
  }
  function measureChoice(spec, vstate) {
    const suf = spec.suffixes ? vstate.suffix || "" : "";
    if (spec.measures) {
      const i = Math.min(vstate.measure || 0, spec.measures.length - 1);
      const m = spec.measures[i];
      return { measure: m.noSuffix ? m.measure : withSuffix(m.measure, suf), format: m.format || spec.format || "int", label: m.label, minBase: m.minBase, filter: m.filter,
        over: Object.assign({ source: m.source || spec.source, x: m.x || spec.x, y: m.y || spec.y, key: m.key || spec.key, normalize: m.normalize || spec.normalize },
          // an option may also re-label or re-scale the axis (e.g. miles vs minutes)
          ...["xLabel", "xMax", "xFormat", "subtitle", "density", "sources"].filter((k) => m[k] !== undefined).map((k) => ({ [k]: m[k] }))) };
    }
    return { measure: withSuffix(spec.measure, suf), format: spec.format || "int", label: null, minBase: spec.minBase, filter: null, over: {} };
  }

  /** Geography choice for views with spec.geographies [{level, label}]: "{level}" in the view's
   *  source / key (and its measure options) resolves to the chosen level. Only levels with map
   *  geometry are offered for maps. */
  function geographyLevels(spec) {
    const ag = (A.lib && A.lib.project.area_geometry) || {};
    return (spec.geographies || []).filter((g) => spec.type !== "map_areas" || (ag[g.level] && A.lib.geometry[ag[g.level].id])).map(withLevelLabel);
  }
  /** A level's label: the project's own name for it (e.g. "District", "SACOG hexagon") over the view's generic one. */
  function withLevelLabel(g) {
    const pl = (A.lib && A.lib.project.labels) || {};
    return pl[g.level] ? Object.assign({}, g, { label: pl[g.level] }) : g;
  }
  function withLevel(spec, level) {
    const sub = (v) => (typeof v === "string" ? v.replace(/\{level\}/g, level) : v);
    const out = Object.assign({}, spec, { level, source: sub(spec.source), key: sub(spec.key), x: sub(spec.x), y: sub(spec.y) });
    if (spec.measures) out.measures = spec.measures.map((m) => Object.assign({}, m, { source: sub(m.source), key: sub(m.key) }));
    return out;
  }
  A.geographyLevels = geographyLevels;

  function byDims(spec) {
    switch (spec.type) {
      case "bar": return [spec.y];
      case "line": return [spec.x];
      case "heatmap": return [spec.y, spec.x];
      case "map_areas": return [spec.key];
      case "map_stops": return ["stop_id"];
      case "table": return spec.dims;
      default: return [];
    }
  }

  function renderCompared(p, spec00, ctx0, vstate, rerender) {
    let spec0 = spec00;
    if (spec00.geographies) {
      const levels = geographyLevels(spec00);
      if (!levels.length) { p.body.append(A.el("div", { class: "empty-state", text: "No map geometry for any of this view's geographies in the library." })); return; }
      if (!levels.some((g) => g.level === vstate.level)) vstate.level = levels[0].level;
      spec0 = withLevel(spec00, vstate.level);
      if (levels.length > 1) p.ctrls.append(A.select(levels.map((g) => ({ value: g.level, label: g.label })), vstate.level, (v) => { vstate.level = v; rerender(); }, "Geography"));
    }
    const m0 = measureChoice(spec0, vstate);
    const spec = Object.assign({}, spec0, m0.over);
    if (spec.normalizeOptions) {
      // how cell shares are computed: within rows, within columns, or of the grand total
      const no = spec.normalizeOptions;
      if (vstate.norm == null || vstate.norm >= no.length) vstate.norm = 0;
      spec.normalize = no[vstate.norm].normalize;
      spec.subtitle = no[vstate.norm].subtitle || spec.subtitle;
      p.ctrls.append(A.select(no.map((o, i) => ({ value: i, label: o.label })), vstate.norm, (v) => { vstate.norm = +v; rerender(); }, "Shares of"));
      const sub = p.titles.querySelector(".view-sub");
      if (sub && no[vstate.norm].subtitle) sub.textContent = no[vstate.norm].subtitle;
    }
    // a default "Color by" (spec.stackDefault) until the user picks one
    if (spec.stackBy && vstate.stack === undefined && spec.stackDefault) vstate.stack = spec.stackDefault;
    // several candidate tables (spec.sources: [{source, dims}]): use the smallest that has every dim
    // the user has chosen to filter or color by; if none has them all, keep only the latest choice
    let stackDim = spec.stackBy && vstate.stack && vstate.stack !== "none" ? vstate.stack : null;
    let note = null;
    if (spec.sources) {
      const srcs = spec.sources.filter((x) => ctx0.scen.tables[x.source]);
      const chosen = () => (spec.filters || []).map((f) => f.dim).filter((d) => vstate.filters[d] != null && vstate.filters[d] !== "__all" && vstate.filters[d] !== String((spec.filters.find((f) => f.dim === d) || {}).default))
        .concat(stackDim ? [stackDim] : []);
      const pick = (dims) => srcs.filter((x) => dims.every((d) => x.dims.includes(d))).sort((a, b) => a.dims.length - b.dims.length)[0];
      if (!pick(chosen())) {
        for (const d of chosen()) if (d !== vstate.lastFilter && d !== stackDim) vstate.filters[d] = "__all";
        if (!pick(chosen()) && stackDim) vstate.stack = "none";
        note = "These choices are not available together; only the latest one is applied.";
      }
      const S = pick(chosen()) || srcs[0];
      if (S) spec.source = S.source;
      spec._hostOf = (dim) => (srcs.find((x) => x.dims.includes(dim)) || {}).source;
    }
    stackDim = spec.stackBy && vstate.stack && vstate.stack !== "none" ? vstate.stack : null;
    let ctx = ctx0;
    const refMissing = ctx.ref && !ctx.ref.tables[spec.source];
    if (refMissing) {
      ctx = Object.assign({}, ctx0, { ref: null, hasRef: false });
      p.foot.append(A.el("span", { text: `${ctx0.refLabel} does not include this table, so only ${ctx0.scenLabel} is shown.` }));
    }
    const m = measureChoice(spec, vstate);
    // filters from the spec plus the user's selections
    const filter = (spec.filter || []).concat(m.filter || []);
    for (const f of spec.filters || []) {
      if (vstate.filters[f.dim] == null) vstate.filters[f.dim] = f.default != null ? String(f.default) : "__all";
      const v = vstate.filters[f.dim];
      if (v !== "__all") filter.push([f.dim, "=", v]);
    }
    // a range of a binned dim (spec.rangeFilter), e.g. departure hours: two sliders
    const rf = spec.rangeFilter;
    if (rf) {
      if (!vstate.range) vstate.range = [rf.min, rf.max];
      const [lo, hi] = vstate.range;
      if (lo > rf.min) filter.push([rf.dim, ">=", lo * (rf.scale || 1)]);
      if (hi < rf.max) filter.push([rf.dim, "<", hi * (rf.scale || 1)]);
    }
    const by = byDims(spec).concat(stackDim ? [stackDim] : []);
    const opts = { source: spec.source, by, measure: m.measure, filter, noise: ctx.noise, minBase: m.minBase, normalize: spec.normalize };
    if (!ctx.scen.tables[spec.source]) { p.body.append(A.el("div", { class: "empty-state", text: `${ctx.scenLabel} does not include ${spec.source}.` })); return; }
    const rows = A.compare(ctx.scen, ctx.ref, opts);
    let total = null;
    if (!spec.normalize && spec.total !== false) total = A.compare(ctx.scen, ctx.ref, Object.assign({}, opts, { by: [] }))[0] || null;
    const kind = spec.normalize ? "share" : m.format;
    const tmeta = ctx.scen.tables[spec.source] || (ctx.ref && ctx.ref.tables[spec.source]);
    const edges = spec.x && tmeta && tmeta.bins && tmeta.bins[spec.x] && tmeta.bins[spec.x].edges;
    const vspec = Object.assign({}, spec, { format: kind, edges: edges || null });
    const cctx = Object.assign({}, ctx, { mode: effectiveMode(vstate, ctx), width: Math.max(260, p.body.clientWidth || 600) });

    // controls
    for (const f of spec.filters || []) {
      const host = (spec._hostOf && spec._hostOf(f.dim)) || spec.source;
      const t1 = ctx.scen.tables[host], t2 = ctx.ref && ctx.ref.tables[host];
      const vals = [].concat(t1 ? t1.rows.map((r) => r[f.dim]) : [], t2 ? t2.rows.map((r) => r[f.dim]) : []);
      const dom = ctx.domain(f.dim, vals);
      const options = (f.all === false ? [] : [{ value: "__all", label: f.all || "All" }]).concat(dom.map((v) => ({ value: v, label: ctx.label(f.dim, v) })));
      p.ctrls.append(A.select(options, vstate.filters[f.dim], (v) => { vstate.filters[f.dim] = v; vstate.lastFilter = f.dim; rerender(); }, f.label));
    }
    if (spec.stackBy) {
      // striate the distribution by a segment: stacked areas, one color per category
      const opts2 = [{ value: "none", label: "Nothing" }].concat(spec.stackBy.map((sb) => ({ value: sb.dim, label: sb.label })));
      p.ctrls.append(A.select(opts2, vstate.stack || "none", (v) => { vstate.stack = v; rerender(); }, "Color by"));
    }
    if (note) p.foot.append(A.el("span", { text: note }));
    if (spec.measures && spec.measures.length > 1) {
      const mopts = spec.measures.map((mm, i) => ({ value: i, label: mm.label }));
      const onM = (v) => { vstate.measure = +v; rerender(); };
      // a short pair of choices reads better as a toggle ("measureStyle": "seg")
      if (spec.measureStyle === "seg") p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: spec.measureLabel || "Show" }), A.seg(mopts, vstate.measure || 0, onM, "small")]));
      else p.ctrls.append(A.select(mopts, vstate.measure || 0, onM, spec.measureLabel || "Show"));
    }
    if (rf) p.ctrls.append(A.rangeSlider(rf, vstate.range, (r) => { vstate.range = r; rerender(); }));
    if (spec.suffixes) {
      const cur = spec.measures ? spec.measures[Math.min(vstate.measure || 0, spec.measures.length - 1)] : null;
      if (!(cur && cur.noSuffix)) p.ctrls.append(A.select(spec.suffixes.options.map((o) => ({ value: o.value, label: o.label })), vstate.suffix || "", (v) => { vstate.suffix = v; rerender(); }, spec.suffixes.label));
    }
    p.ctrls.append(modeControl(vstate, ctx, rerender));
    const isMap = spec.type === "map_areas" || spec.type === "map_stops";
    if (spec.type !== "table") {
      p.ctrls.append(A.seg([{ value: "chart", label: isMap ? "Map" : "Chart" }, { value: "table", label: "Table" }], vstate.display || "chart", (v) => { vstate.display = v; rerender(); }, "small"));
    }

    if (!rows.length) { p.body.append(A.el("div", { class: "empty-state", text: "No rows for this selection." })); return; }
    const display = spec.type === "table" ? "table" : vstate.display || "chart";
    if (display === "table") {
      const tbl = compareTable(spec.type === "heatmap" || spec.type === "table" ? rows : ctx.order(by[0], rows, spec.sort, (r) => r.scen), by, kind, cctx, total, spec);
      p.body.append(tbl);
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download((spec.id || "table") + ".csv", tbl.csv()) }));
    } else if (spec.type === "bar") p.body.append(A.chartBar(rows, vspec, cctx));
    else if (spec.type === "line" && stackDim) p.body.append(A.chartStackedLine(rows, Object.assign({}, vspec, { stackDim }), cctx));
    else if (spec.type === "line") p.body.append(A.chartLine(rows, vspec, cctx));
    else if (spec.type === "heatmap") p.body.append(A.chartHeatmap(rows, vspec, cctx));
    else if (spec.type === "map_areas") A.mapAreas(p.body, Object.assign({}, vspec, { legendTitle: m.label || vspec.legendTitle }), cctx, vstate, rows);
    else if (spec.type === "map_stops") A.mapStops(p.body, vspec, cctx, vstate, rows);
  }

  // ------------------------------------------------------------------ KPI tiles
  function renderKpis(p, spec, ctx, vstate, rerender) {
    p.ctrls.append(modeControl(vstate, ctx, rerender));
    const mode = effectiveMode(vstate, ctx);
    const box = A.el("div", { class: "kpis" });
    for (const it of spec.items) {
      if (!sourceHas(ctx.scen, it.source, it.measure) && !(ctx.ref && sourceHas(ctx.ref, it.source, it.measure))) continue;
      const r = A.compareScalar(ctx.scen, ctx.ref, it, ctx.noise);
      if (!r) continue;
      const kind = it.format || "int";
      const main = A.valueIn(r, mode);
      const big = mode === "pct" ? (r.pctSuppressed ? "n/a" : A.fmtPct(main)) : mode === "delta" ? A.fmtDelta(main, kind) : A.fmt(main, kind === "int" ? "compact" : kind);
      const tile = A.el("div", { class: "kpi" });
      tile.append(A.el("div", { class: "kpi-label", text: it.label }));
      const v = A.el("div", { class: "kpi-value" }, [big]);
      if (it.unit && (mode === "scenario" || mode === "reference")) v.append(A.el("small", { text: it.unit }));
      tile.append(v);
      if (ctx.hasRef && r.status === "both") {
        const cmp = A.el("div", { class: "kpi-cmp" });
        const d = r.delta;
        const arrow = d > 0 ? "up" : d < 0 ? "down" : "";
        if (mode === "scenario") {
          cmp.innerHTML = `${arrow ? `<i class="arrow ${arrow}" aria-hidden="true"></i>` : ""}<span class="d">${r.pctSuppressed ? A.fmtDelta(d, kind) : A.fmtPct(r.pct)}</span> vs ${A.esc(ctx.refLabel)} (${A.esc(A.fmt(r.ref, kind === "int" ? "compact" : kind))})`;
        } else if (mode === "reference") {
          cmp.innerHTML = `${A.esc(ctx.scenLabel)}: ${A.esc(A.fmt(r.scen, kind === "int" ? "compact" : kind))}`;
        } else {
          cmp.innerHTML = `${A.esc(A.fmt(r.ref, kind === "int" ? "compact" : kind))} to ${A.esc(A.fmt(r.scen, kind === "int" ? "compact" : kind))}`;
        }
        tile.append(cmp);
      } else if (ctx.hasRef) {
        tile.append(A.el("div", { class: "kpi-cmp", text: "Not available in " + (r.status === "scen_only" ? ctx.refLabel : ctx.scenLabel) }));
      }
      if (it.note) tile.title = it.note;
      box.append(tile);
    }
    p.body.append(box);
  }

  // ------------------------------------------------------------------ library list
  function renderScenarios(p, spec, ctx) {
    const box = A.el("div", { class: "scen-list" });
    for (const id of ctx.lib.order) {
      const pkg = ctx.lib.packages[id];
      const m = pkg.manifest;
      const isS = pkg === ctx.scen, isR = pkg === ctx.ref;
      const h = A.el("h4", null, [pkg.label]);
      if (isS) h.append(A.el("span", { class: "role s", text: "Scenario" }));
      if (isR) h.append(A.el("span", { class: "role r", text: "Reference" }));
      if (id === ctx.lib.project.default_reference) h.append(A.el("span", { class: "role", text: "Project base" }));
      const acts = A.el("div", { class: "acts" });
      if (!isS && pkg.kind === "model") acts.append(A.el("button", { class: "link-btn", type: "button", text: "Show as scenario", onclick: () => ctx.setScenario(id) }));
      if (!isR) acts.append(A.el("button", { class: "link-btn", type: "button", text: "Use as reference", onclick: () => ctx.setReference(id) }));
      const meta = [m.model && [m.model.name, m.model.demand_model].filter(Boolean).join(" with "), m.platform && `${m.platform.software} ${m.platform.version}`, m.scenario && m.scenario.year]
        .filter(Boolean).join(", ");
      box.append(A.el("div", { class: "scen-item" }, [h, A.el("div", { class: "meta", text: meta }), m.scenario && m.scenario.description ? A.el("p", { text: m.scenario.description }) : null, acts]));
    }
    p.body.append(box);
  }

  // ------------------------------------------------------------------ diagnostics
  /** Final relative gap per period: last iteration of the last feedback loop. */
  function lastGapByPeriod(pkg) {
    const rows = ((pkg && pkg.diag.convergence) || []).filter((r) => r.stage === "assignment" && r.metric === "relative_gap");
    const fb = d3.max(rows, (r) => r.feedback_iteration || 0) || 0;
    const out = new Map();
    for (const r of rows) {
      if ((r.feedback_iteration || 0) !== fb) continue;
      const o = out.get(r.period);
      if (!o || r.iteration > o.iteration) out.set(r.period, r);
    }
    return out;
  }
  A.lastGapByPeriod = lastGapByPeriod;

  /** Value of another assignment metric at each period's final iteration (same feedback loop). */
  function finalMetricByPeriod(pkg, metric, gaps) {
    const conv = (pkg && pkg.diag.convergence) || [];
    const out = new Map();
    for (const [per, g] of gaps) {
      const r = conv.find((x) => x.stage === "assignment" && x.metric === metric && x.period === per && x.iteration === g.iteration && (x.feedback_iteration || 0) === (g.feedback_iteration || 0));
      if (r) out.set(per, r.value);
    }
    return out;
  }

  /** Run length in minutes: the run report's total, else the manifest's start and finish. */
  function runMinutes(pkg) {
    const steps = pkg.diag.steps || [];
    const tot = steps.find((s) => /total running time/i.test(s.step));
    if (tot && tot.duration_s) return tot.duration_s / 60;
    const run = pkg.manifest.run || {};
    if (run.duration_min) return run.duration_min;
    if (run.started && run.finished) return (new Date(run.finished) - new Date(run.started)) / 60000;
    return null;
  }

  /** Messages by level: number of distinct message types and the lines they cover. */
  function messageCounts(pkg) {
    const out = { error: { types: 0, lines: 0 }, warning: { types: 0, lines: 0 } };
    for (const m of (pkg && pkg.diag.messages) || []) {
      if (!out[m.level]) continue;
      out[m.level].types += 1;
      out[m.level].lines += m.count || 1;
    }
    return out;
  }

  /** "Fixed-seed Monte Carlo, seed 1234" and "100% (1 in 1 households)" from manifest.model.simulation. */
  function simulationText(pkg) {
    const sim = (pkg.manifest.model || {}).simulation;
    if (!sim) return { method: "–", sample: "–", title: "" };
    const method = (sim.method ? sim.method.charAt(0).toUpperCase() + sim.method.slice(1) : "Monte Carlo") + (sim.seed != null ? ", seed " + sim.seed : "");
    const rate = sim.household_sample_rate;
    const sample = rate != null ? A.fmt(rate * 100, "dec1").replace(/\.0$/, "") + "% (1 in " + A.fmt(sim.household_sample_one_in) + " households)" : "–";
    const title = sim.synchronized_seeds
      ? "Synchronized seeds: each household draws from its own reproducible random stream" + (sim.n_seed_streams ? " (" + A.fmt(sim.n_seed_streams) + " streams)" : "") + ", so a rerun with the same inputs reproduces its choices." + (sim.source ? " From " + sim.source + "." : "")
      : (sim.source ? "From " + sim.source + "." : "");
    return { method, sample, title };
  }

  function renderRunStatus(p, spec, ctx) {
    const pkgs = [ctx.scen].concat(ctx.ref && ctx.ref.kind === "model" ? [ctx.ref] : []);
    const target = spec.target || 1e-4;
    const head = ["Scenario", "Status", "Feedback iterations", "Worst final relative gap", "Run time", "Simulation", "Household sample", "Errors", "Warnings"];
    const t = A.el("table", { class: "tbl fit status-tbl" });
    t.append(A.el("thead", null, A.el("tr", null, head.map((h, i) => A.el("th", { text: h, class: i ? null : "dim" })))));
    const tb = A.el("tbody");
    for (const pkg of pkgs) {
      const run = pkg.manifest.run || {};
      const worst = d3.max([...lastGapByPeriod(pkg).values()], (r) => r.value);
      const mins = runMinutes(pkg);
      const mc = messageCounts(pkg);
      const sim = simulationText(pkg);
      const cnt = (c, cls) => A.el("td", { class: c.lines ? cls : "zero", text: c.lines ? `${A.fmt(c.lines)} (${c.types} ${c.types === 1 ? "type" : "types"})` : "0" });
      tb.append(A.el("tr", null, [
        A.el("td", { class: "dim" }, A.el("strong", { text: pkg.label })),
        A.el("td", { class: run.converged ? "ok" : "bad", text: run.converged ? "✓ Converged" : "✕ Not converged" }),
        A.el("td", { text: run.feedback_iterations || "–" }),
        A.el("td", { class: worst != null && worst > target ? "bad" : null, text: worst != null ? A.fmt(worst, "sci") : "–" }),
        A.el("td", { text: mins ? A.fmt(mins, "minutes") : "–" }),
        A.el("td", { class: "wrap", text: sim.method, title: sim.title || null }),
        A.el("td", { class: "wrap", text: sim.sample }),
        cnt(mc.error, "bad"),
        cnt(mc.warning, null),
      ]));
    }
    t.append(tb);
    p.body.append(A.el("div", { class: "tbl-wrap" }, t));
  }

  function renderConvergence(p, spec, ctx, vstate, rerender) {
    const pkg = vstate.which === "reference" && ctx.ref && ctx.ref.diag.convergence ? ctx.ref : ctx.scen;
    const all = pkg.diag.convergence.filter((r) => r.stage === "assignment" && r.metric === "relative_gap");
    const fbs = [...new Set(all.map((r) => r.feedback_iteration || 0))].sort((a, b) => a - b);
    if (vstate.fb == null || !fbs.includes(vstate.fb)) vstate.fb = fbs[fbs.length - 1];
    const rows = all.filter((r) => (r.feedback_iteration || 0) === vstate.fb);
    const gaps = lastGapByPeriod(pkg);
    const periods = ctx.scen.manifest.periods.highway.map((x) => x.id).filter((id) => rows.some((r) => r.period === id));
    if (!vstate.period || !periods.includes(vstate.period)) vstate.period = [...gaps.entries()].sort((a, b) => b[1].value - a[1].value)[0][0];
    if (ctx.hasRef && ctx.ref.diag.convergence) p.ctrls.append(A.seg([{ value: "scenario", label: "Scenario" }, { value: "reference", label: "Reference" }], vstate.which || "scenario", (v) => { vstate.which = v; rerender(); }, "small"));
    if (fbs.length > 1) p.ctrls.append(A.select(fbs.map((f) => ({ value: f, label: "Feedback " + f })), vstate.fb, (v) => { vstate.fb = +v; rerender(); }, "Loop"));
    p.ctrls.append(A.select(periods.map((id) => ({ value: id, label: ctx.label("period", id) })), vstate.period, (v) => { vstate.period = v; rerender(); }, "Highlight"));
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600) });
    p.body.append(A.el("div", { class: "legend" }, [
      A.el("span", null, [A.el("i", { class: "sw line", style: `background:${A.colors().scen}` }), ctx.label("period", vstate.period)]),
      A.el("span", null, [A.el("i", { class: "sw line", style: "background:#b8c1c3" }), "Other periods"]),
    ]));
    p.body.append(A.chartConvergence(rows, spec, cctx, vstate.period));
    // final gaps, scenario vs reference
    const rg = ctx.ref && ctx.ref.diag.convergence ? lastGapByPeriod(ctx.ref) : null;
    const sg = lastGapByPeriod(ctx.scen);
    // max flow change at the final iteration, when the run reports it
    const sf = finalMetricByPeriod(ctx.scen, "max_flow_change", sg), rf = rg ? finalMetricByPeriod(ctx.ref, "max_flow_change", rg) : new Map();
    const hasF = sf.size > 0 || rf.size > 0;
    const side = (label) => [A.el("th", { text: label + " final gap" }), A.el("th", { text: "Iterations" })].concat(hasF ? [A.el("th", { text: "Max flow change", title: "Largest link flow change between the last two assignment iterations (vehicles)" })] : []);
    const t = A.el("table", { class: "tbl fit", style: "margin-top:10px" });
    t.append(A.el("thead", null, A.el("tr", null, [A.el("th", { text: "Period" })].concat(side(ctx.scenLabel), rg ? side(ctx.refLabel) : []))));
    const tb = A.el("tbody");
    const target = spec.target || 1e-4;
    const cells = (r, f) => [A.el("td", { class: r && r.value > target ? "pos" : null, text: r ? A.fmt(r.value, "sci") : "–" }), A.el("td", { text: r ? r.iteration : "–" })]
      .concat(hasF ? [A.el("td", { text: f != null ? A.fmt(f, f < 10 ? "dec2" : "int") : "–" })] : []);
    for (const id of periods) {
      const tds = [A.el("td", { class: "dim", text: ctx.label("period", id) })].concat(cells(sg.get(id), sf.get(id)), rg ? cells(rg.get(id), rf.get(id)) : []);
      tb.append(A.el("tr", null, tds));
    }
    t.append(tb);
    p.body.append(A.el("div", { class: "tbl-wrap" }, t));
  }

  /** Feedback-loop convergence summaries, by feedback iteration. Each is computed only
   *  from rows the package has, so producers can report what their model logs. */
  const FEEDBACK_METRICS = [
    { id: "skim_avg_abs_delta", label: "Skim change, average absolute (trip-weighted)", format: "dec2",
      f: (rows) => weighted(rows.filter((r) => r.stage === "skim"), "avg_abs_delta") },
    { id: "skim_rms_delta", label: "Skim change, RMS (trip-weighted)", format: "dec2",
      f: (rows) => weighted(rows.filter((r) => r.stage === "skim"), "rms_delta") },
    { id: "max_abs_dvol", label: "Largest link volume change", format: "int",
      f: (rows) => maxBy(rows.filter((r) => r.stage === "feedback" && r.metric === "max_abs_dvol")) },
    { id: "pct_rmse", label: "Skim %RMSE", format: "dec2", f: (rows) => maxBy(rows.filter((r) => r.stage === "feedback" && r.metric === "pct_rmse")) },
    { id: "rmse", label: "Skim RMSE", format: "dec2", f: (rows) => maxBy(rows.filter((r) => r.stage === "feedback" && r.metric === "rmse")) },
  ];
  function weighted(rows, metric) {
    // pair each metric row with the trips row of the same period, segment and iteration
    const key = (r) => [r.period, r.segment, r.feedback_iteration, r.iteration].join("|");
    const trips = new Map(rows.filter((r) => r.metric === "trips").map((r) => [key(r), r.value]));
    const acc = new Map();
    for (const r of rows) {
      if (r.metric !== metric) continue;
      const w = trips.get(key(r)) || 1;
      const a = acc.get(r.feedback_iteration) || [0, 0];
      a[0] += r.value * w; a[1] += w;
      acc.set(r.feedback_iteration, a);
    }
    return new Map([...acc].map(([k, a]) => [String(k), a[0] / a[1]]));
  }
  function maxBy(rows) {
    const out = new Map();
    for (const r of rows) out.set(String(r.feedback_iteration), Math.max(out.get(String(r.feedback_iteration)) || -Infinity, r.value));
    return out;
  }

  function renderFeedback(p, spec, ctx, vstate, rerender) {
    const conv = (pkg) => (pkg && pkg.diag.convergence) || [];
    const have = FEEDBACK_METRICS.filter((m) => m.f(conv(ctx.scen)).size > 0);
    if (!have.length) { p.body.append(A.el("div", { class: "empty-state", text: "The run reports no feedback convergence metrics." })); return; }
    if (!vstate.metric || !have.find((m) => m.id === vstate.metric)) vstate.metric = have[0].id;
    const M = have.find((m) => m.id === vstate.metric);
    const S = M.f(conv(ctx.scen)), R = ctx.ref ? M.f(conv(ctx.ref)) : new Map();
    const refOk = ctx.ref && R.size > 0;
    const keys = [...new Set([...S.keys(), ...R.keys()])].sort((a, b) => a - b);
    const rows = keys.map((k) => {
      const sv = S.has(k) ? S.get(k) : null, rv = refOk ? (R.has(k) ? R.get(k) : null) : null;
      return { key: k, keys: { iteration: k }, scen: sv, ref: rv, delta: sv != null && rv != null ? sv - rv : null, pct: sv != null && rv ? (sv - rv) / rv : null, pctSuppressed: !(sv != null && rv), status: !refOk ? "scen" : sv != null && rv != null ? "both" : sv != null ? "scen_only" : "ref_only" };
    });
    if (have.length > 1) p.ctrls.append(A.select(have.map((m) => ({ value: m.id, label: m.label })), vstate.metric, (v) => { vstate.metric = v; rerender(); }, "Metric"));
    const c2 = Object.assign({}, ctx, { ref: refOk ? ctx.ref : null, hasRef: !!refOk });
    p.ctrls.append(modeControl(vstate, c2, rerender));
    const cctx = Object.assign({}, c2, { mode: effectiveMode(vstate, c2), width: Math.max(260, p.body.clientWidth || 600), label: (d, v) => (d === "iteration" ? "Feedback " + v : ctx.label(d, v)) });
    p.body.append(A.chartBar(rows, { y: "iteration", format: M.format, sort: "order", marginLeft: 90 }, cctx));

    // Every reported metric by feedback iteration, following the panel's Scenario / Reference / Δ / %Δ switch.
    const mode = cctx.mode;
    const SA = have.map((m) => m.f(conv(ctx.scen))), RA = have.map((m) => (refOk ? m.f(conv(ctx.ref)) : new Map()));
    const iters = [...new Set(SA.concat(RA).flatMap((mp) => [...mp.keys()]))].sort((a, b) => a - b);
    const val = (i, k) => {
      const s = SA[i].has(k) ? SA[i].get(k) : null, r = RA[i].has(k) ? RA[i].get(k) : null;
      if (mode === "reference") return r;
      if (mode === "delta") return s != null && r != null ? s - r : null;
      if (mode === "pct") return s != null && r ? (s - r) / r : null;
      return s;
    };
    const fmtv = (v, i) => (v == null ? "–" : mode === "pct" ? (v > 0 ? "+" : "") + A.fmt(v, "share") : (mode === "delta" && v > 0 ? "+" : "") + A.fmt(v, have[i].format));
    const t = A.el("table", { class: "tbl fit", style: "margin-top:10px" });
    t.append(A.el("thead", null, A.el("tr", null, [A.el("th", { text: { reference: ctx.refLabel, delta: "Δ", pct: "%Δ" }[mode] || ctx.scenLabel })].concat(iters.map((k) => A.el("th", { text: "Feedback " + k }))))));
    const tb = A.el("tbody");
    have.forEach((m, i) => tb.append(A.el("tr", { class: m.id === vstate.metric ? "hl" : null }, [A.el("td", { class: "dim", text: m.label })].concat(iters.map((k) => A.el("td", { text: fmtv(val(i, k), i) }))))));
    t.append(tb);
    p.body.append(A.el("div", { class: "tbl-wrap" }, t));
  }

  /** Run steps as a gantt: run_steps (v0.4) or the earlier steps.csv. */
  function stepRows(pkg) {
    const raw = (pkg && pkg.diag.steps) || [];
    if (!raw.length) return [];
    if (raw[0].duration_s != null || raw[0].start_elapsed_s != null) {
      const many = new Set(raw.map((r) => r.iteration)).size > 1;
      return raw.filter((r) => !/total running time/i.test(r.step)).map((r) => ({
        step: many && r.iteration != null ? `${r.step} (${r.iteration})` : r.step,
        start_min: (r.start_elapsed_s || 0) / 60, end_min: ((r.start_elapsed_s || 0) + (r.duration_s || 0)) / 60, minutes: (r.duration_s || 0) / 60,
      }));
    }
    return raw;
  }

  function renderSteps(p, spec, ctx, vstate, rerender) {
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600) });
    const refSteps = ctx.ref && ctx.ref.kind === "model" ? stepRows(ctx.ref) : [];
    if (A.displaySeg(p, vstate, rerender)) {
      const rs = new Map(refSteps.map((r) => [r.step, r]));
      const rows = stepRows(ctx.scen).map((r) => { const q = rs.get(r.step); return [r.step, [A.fmt(r.start_min, "dec1"), +(r.start_min || 0).toFixed(2)], [A.fmt(r.minutes, "dec1"), +(r.minutes || 0).toFixed(2)]].concat(refSteps.length ? [q ? [A.fmt(q.minutes, "dec1"), +(q.minutes || 0).toFixed(2)] : "–"] : []); });
      A.dataTable(p, ["Step", "Starts (min)", `Minutes, ${ctx.scenLabel}`].concat(refSteps.length ? [`Minutes, ${ctx.refLabel}`] : []), rows, { file: "run_steps", caption: spec.title });
      return;
    }
    if (refSteps.length) {
      const c = A.colors();
      p.body.append(A.el("div", { class: "legend" }, [
        A.el("span", null, [A.el("i", { class: "sw", style: `background:${c.scen}` }), ctx.scenLabel]),
        A.el("span", null, [A.el("i", { class: "sw tick", style: `background:${c.ink}` }), ctx.refLabel + " finish (marker)"]),
      ]));
    }
    p.body.append(A.chartSteps(stepRows(ctx.scen), cctx, refSteps.length ? refSteps : null));
    // The computer each run used (manifest run.machine) and the demand model's own thread setting.
    const pkgs = [ctx.scen].concat(refSteps.length ? [ctx.ref] : []);
    const lines = pkgs.map((pkg) => {
      const m = (pkg.manifest.run || {}).machine;
      if (!m) return null;
      const parts = [m.cpu, m.logical_processors ? m.logical_processors + " logical processors" : null, m.ram_gb ? A.fmt(m.ram_gb, "dec1").replace(/\.0$/, "") + " GB RAM" : null, m.os].filter(Boolean);
      const sim = (pkg.manifest.model || {}).simulation || {};
      const dm = (pkg.manifest.model || {}).demand_model || "The demand model";
      return A.el("div", null, [A.el("b", { text: pkg.label + ": " }), "run on " + (m.name || "an unnamed computer") + (parts.length ? " (" + parts.join(", ") + ")" : "") + "." +
        (sim.processors ? ` ${dm} set to ${sim.processors} threads.` : "") +
        (m.source === "build host" ? " Recorded when the dashboard package was built." : "")]);
    }).filter(Boolean);
    if (lines.length) p.body.append(A.el("div", { class: "machine-note" }, lines));
  }

  function renderMessages(p, spec, ctx, vstate, rerender) {
    const pkg = vstate.which === "reference" && ctx.ref && ctx.ref.diag.messages ? ctx.ref : ctx.scen;
    if (ctx.hasRef && ctx.ref.diag.messages) p.ctrls.append(A.seg([{ value: "scenario", label: "Scenario" }, { value: "reference", label: "Reference" }], vstate.which || "scenario", (v) => { vstate.which = v; rerender(); }, "small"));
    const msgs = pkg.diag.messages || [];
    if (!msgs.length) { p.body.append(A.el("div", { class: "empty-state", text: "The run reported no messages." })); return; }
    const order = { error: 0, warning: 1, info: 2 };
    const mc = messageCounts(pkg);
    const part = (c, w) => `${A.fmt(c.lines)} ${w}${c.lines === 1 ? "" : "s"}` + (c.lines ? ` (${c.types} ${c.types === 1 ? "type" : "types"})` : "");
    p.body.append(A.el("div", { class: "msgs-summary", text: part(mc.error, "error") + " · " + part(mc.warning, "warning") }));
    const ul = A.el("ul", { class: "msgs" });
    for (const m of msgs.slice().sort((a, b) => (order[a.level] ?? 3) - (order[b.level] ?? 3) || (b.count || 0) - (a.count || 0))) {
      const sym = m.level === "error" ? "✕" : m.level === "warning" ? "!" : "i";
      // "#" stands for the numbers that vary between occurrences (node ids, counts)
      const text = String(m.message || "").replace(/#/g, "N");
      const ctxLines = [];
      const where = m.procedure ? `${m.procedure} (TransCAD)` : m.source === "model_log" ? "the model's own log" : (m.source || "");
      if (m.sections != null) {
        ctxLines.push([A.el("b", { text: A.fmt(m.count) + "×" }), ` in ${A.fmt(m.sections)} ${m.sections === 1 ? "run" : "runs"} of ${where}`]);
      } else if (m.count > 1) {
        ctxLines.push([A.el("b", { text: A.fmt(m.count) + "×" }), where ? " in " + where : ""]);
      }
      if (m.truncated_sections) {
        const per = m.sections ? Math.round(m.count / m.sections) : null;
        ctxLines.push([`TransCAD stopped listing ${per ? "after about " + per + " " : ""}in ${A.fmt(m.truncated_sections)} of those runs ("too numerous to list"), so the true number is higher.`]);
      }
      if (m.steps) ctxLines.push(["Steps: " + m.steps]);
      if (m.examples) ctxLines.push(["e.g. " + String(m.examples).split(/\s+/).join(", ") + (/node/i.test(text) ? " (node ids)" : "")]);
      ul.append(A.el("li", null, [
        A.el("span", null, A.el("span", { class: "lvl " + m.level, text: sym, title: m.level })),
        A.el("div", null, [A.el("div", { class: "msg-text", text })].concat(ctxLines.map((c) => A.el("div", { class: "msg-ctx" }, c)))),
      ]));
    }
    p.body.append(ul);
  }

  // ------------------------------------------------------------------ origin-destination flows
  /** Desire-line map plus origin x destination matrix. spec.levels: [{level, label, source, o, d}];
   *  spec.measures: [{label, measure, format}], the first being the flow volume (line width);
   *  spec.oTitle / spec.dTitle name the two ends ("Home", "Work"). */
  function renderFlows(p, spec, ctx, vstate, rerender) {
    const ag = ctx.lib.project.area_geometry || {};
    // a level's tables: [{source, dims: [filter dims it can be split by]}]; the plain "source" has none
    const sourcesOf = (l) => [{ source: l.source, dims: [] }].concat(l.sources || []).filter((x) => ctx.scen.tables[x.source]);
    const levels = (spec.levels || []).filter((l) => sourcesOf(l).length).map(withLevelLabel);
    if (!levels.length) { p.body.append(A.el("div", { class: "empty-state", text: "This run has no flow tables for this view." })); return; }
    if (!levels.some((l) => l.level === vstate.level)) vstate.level = levels[0].level;
    const L = levels.find((l) => l.level === vstate.level);
    const srcs = sourcesOf(L);
    const ms = spec.measures;
    if (vstate.measure == null || vstate.measure >= ms.length) vstate.measure = 0;
    const M = ms[vstate.measure], V = ms[0];
    if (levels.length > 1) p.ctrls.append(A.select(levels.map((l) => ({ value: l.level, label: l.label })), vstate.level, (v) => { vstate.level = v; rerender(); }, "Geography"));
    // filters (person type, tour purpose, mode, period): any combination one table supports
    vstate.ff = vstate.ff || {};
    const filters = (spec.filters || []).filter((f) => srcs.some((x) => x.dims.includes(f.dim)));
    const chosen = () => filters.map((f) => f.dim).filter((d) => vstate.ff[d] != null && vstate.ff[d] !== "__all");
    const pick = (dims) => srcs.filter((x) => dims.every((d) => x.dims.includes(d))).sort((a, b) => a.dims.length - b.dims.length)[0];
    let note = null;
    if (!pick(chosen())) {     // e.g. super-districts: one filter at a time; keep the latest choice only
      const keep = vstate.lastFilter;
      for (const d of chosen()) if (d !== keep) vstate.ff[d] = "__all";
      note = `At this geography the filters apply one at a time.`;
    }
    const S0 = pick(chosen()) || srcs[0];
    for (const f of filters) {
      const host = srcs.find((x) => x.dims.includes(f.dim));
      const vals = ctx.domain(f.dim, ctx.scen.tables[host.source].rows.map((r) => r[f.dim]));
      p.ctrls.append(A.select([{ value: "__all", label: f.all || "All" }].concat(vals.map((v) => ({ value: v, label: ctx.label(f.dim, v) }))),
        vstate.ff[f.dim] || "__all", (v) => { vstate.ff[f.dim] = v; vstate.lastFilter = f.dim; rerender(); }, f.label));
    }
    p.ctrls.append(A.select(ms.map((m, i) => ({ value: i, label: m.label })), vstate.measure, (v) => { vstate.measure = +v; rerender(); }, "Show"));
    p.ctrls.append(modeControl(vstate, ctx, rerender));
    const geo = ag[L.level] && ctx.lib.geometry[ag[L.level].id];
    const hasMap = !!(geo && geo.features.some((f) => f.properties.cx != null));
    const displays = [{ value: "map", label: "Map", disabled: !hasMap, title: hasMap ? null : "No area centers for this geography" },
      { value: "chord", label: "Chord" }, { value: "matrix", label: "Matrix" }, { value: "table", label: "Table" }];
    if (!vstate.display || (vstate.display === "map" && !hasMap)) vstate.display = hasMap ? "map" : "chord";
    p.ctrls.append(A.seg(displays, vstate.display, (v) => { vstate.display = v; rerender(); }, "small"));
    const filter = chosen().map((d) => [d, "=", vstate.ff[d]]);
    const opts = (m) => ({ source: S0.source, by: [L.o, L.d], measure: m.measure, noise: ctx.noise, filter });
    const rows = A.compare(ctx.scen, ctx.ref && ctx.ref.tables[S0.source] ? ctx.ref : null, opts(M));
    const vol = M === V ? rows : A.compare(ctx.scen, ctx.ref && ctx.ref.tables[S0.source] ? ctx.ref : null, opts(V));
    const mode = effectiveMode(vstate, ctx);
    const cctx = Object.assign({}, ctx, { mode, width: Math.max(260, p.body.clientWidth || 600) });
    const kind = M.format || "int";
    const oT = (spec.oTitle || "Origin") + " " + L.label.toLowerCase(), dT = (spec.dTitle || "Destination") + " " + L.label.toLowerCase();
    const colors = A.areaColors(L.level, geo, rows.flatMap((r) => [r.keys[L.o], r.keys[L.d]]));
    const fs = Object.assign({}, spec, { level: L.level, o: L.o, d: L.d, format: kind, measureLabel: M.label, volumeLabel: V.label, oTitle: oT, dTitle: dT, colors, rerender });
    if (vstate.display === "map") A.mapFlows(p.body, fs, cctx, vstate, rows, vol, geo);
    else if (vstate.display === "chord") A.chordFlows(p.body, fs, cctx, vstate, vol);
    else if (vstate.display === "table") {
      const tbl = compareTable(ctx.order(L.o, rows.slice().sort((a, b) => (b.scen || 0) - (a.scen || 0)), "value", (r) => r.scen), [L.o, L.d], kind, cctx, null, { dimLabels: { [L.o]: oT, [L.d]: dT } });
      p.body.append(A.el("div", { class: "tbl-wrap", tabindex: "0", role: "region", "aria-label": spec.title + " (scrollable table)" }, tbl));
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download((spec.id || "flows") + ".csv", tbl.csv()) }));
    }
    else {
      p.body.append(A.chartHeatmap(rows, { x: L.d, y: L.o, format: kind, xTitle: dT + " →", yTitle: oT + " ↓", marginLeft: spec.marginLeft || 120, cellText: rows.length <= 160 }, cctx));
      const tbl = compareTable(rows, [L.o, L.d], kind, cctx, null, { dimLabels: { [L.o]: oT, [L.d]: dT } });
      p.body.append(A.el("details", { class: "flows-table" }, [A.el("summary", { text: "All pairs as a table" }), tbl]));
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download((spec.id || "flows") + ".csv", tbl.csv()) }));
    }
    if (note) p.foot.append(A.el("span", { text: note }));
  }

  /** A slot for a choice the model does not represent (e.g. EV ownership in SACSIM23), so the
   *  standard layout shows the gap instead of silently dropping the panel. */
  function renderNotModeled(p, spec, ctx) {
    const why = (spec.reasons && spec.reasons[(ctx.scen.manifest.model || {}).name]) || spec.reason || "This choice is not represented in this model run.";
    p.body.append(A.el("div", { class: "not-modeled" }, [A.el("span", { class: "nm-badge", text: "Not modeled" }), A.el("p", { text: why })]));
  }

  // ------------------------------------------------------------------ highway map
  function renderLinkMap(p, spec, ctx, vstate, rerender) {
    const day = ctx.scen.dayId;
    const periods = [{ value: day, label: "Daily", disabled: !ctx.scen.linksDay, title: ctx.scen.linksDay ? null : "This package has no links_day file" }]
      .concat(ctx.scen.manifest.periods.highway.map((x) => ({ value: x.id, label: x.id.toUpperCase(), disabled: !ctx.scen.links[x.id],
        title: ctx.scen.omitted.has("links_" + x.id) ? x.label + ": not embedded in this report (open the folder version)" : x.label })));
    if (vstate.period === day && !ctx.scen.linksDay) vstate.period = (periods.find((x) => !x.disabled) || periods[0]).value;
    if (!periods.some((x) => x.value === vstate.period)) vstate.period = day;
    let handle = null;
    const update = () => { if (vstate.display === "table") rerender(); else if (handle) handle.update(); };
    const pseg = A.seg(periods, vstate.period, (v) => { vstate.period = v; update(); }, "small");
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Period" }), pseg]));
    const streams = A.linkVolumeFields(ctx.scen).filter((f) => f !== "vol_pce");
    if (streams.length) {
      p.ctrls.append(A.select([{ value: "vol_total", label: "All vehicles" }].concat(streams.map((f) => ({ value: f, label: ctx.label("stream", f.replace(/^vol_/, "")) }))),
        vstate.volField || "vol_total", (v) => { vstate.volField = v; update(); }, "Volume"));
    }
    p.ctrls.append(A.select([{ value: "vc", label: "V/C" }, { value: "speed", label: "Congested speed" }, { value: "si", label: "Speed index" }, { value: "delay", label: "Delay per mile" }, { value: "none", label: "Volume only" }],
      vstate.colorBy || "vc", (v) => { vstate.colorBy = v; update(); }, "Color"));
    p.ctrls.append(A.select(A.LINK_PALETTES.map((x) => ({ value: x.id, label: x.label })), vstate.palette || A.LINK_PALETTES[0].id, (v) => { vstate.palette = v; update(); }, "Palette"));
    const wsl = A.el("input", { type: "range", min: "0.25", max: "3", step: "0.25", value: String(vstate.widthScale || 1), "aria-label": "Line width", style: "width:90px" });
    wsl.addEventListener("input", () => { vstate.widthScale = +wsl.value; update(); });
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Line width" }), wsl]));
    const rl = A.el("input", { type: "checkbox" });
    rl.checked = !!vstate.roadLabels;
    rl.addEventListener("change", () => { vstate.roadLabels = rl.checked; update(); });
    p.ctrls.append(A.el("label", { class: "ctl" }, [rl, A.el("span", { text: "Road names" })]));
    const linkRef = ctx.ref && ctx.ref.hasLinks ? ctx.ref : null;
    const lctx = Object.assign({}, ctx, { ref: linkRef, hasRef: !!linkRef, refLabel: linkRef ? ctx.refLabel : "" });
    p.ctrls.append(modeControl(vstate, lctx, () => { cctx.mode = effectiveMode(vstate, lctx); update(); }));
    if (A.basemapAvailable(ctx.lib)) {
      const cb = A.el("input", { type: "checkbox" });
      cb.checked = vstate.basemap !== false;
      cb.addEventListener("change", () => { vstate.basemap = cb.checked; rerender(); });
      p.ctrls.append(A.el("label", { class: "ctl" }, [cb, A.el("span", { text: "Basemap" })]));
    }
    const cctx = Object.assign({}, lctx, { mode: effectiveMode(vstate, lctx) });
    if (A.displaySeg(p, vstate, rerender, "Map")) linkTable(p, spec, cctx, vstate);
    else handle = A.mapLinks(p.body, spec, cctx, vstate);
    const sg = ctx.lib.geometry[ctx.scen.manifest.geometry_id];
    const rg = linkRef && ctx.lib.geometry[linkRef.manifest.geometry_id];
    if (ctx.ref && !linkRef) p.foot.append(A.el("span", { text: `${ctx.refLabel} has no link results, so the map shows ${ctx.scenLabel} only.` }));
    const notEmb = [ctx.scen, linkRef].filter((k) => k && k.omitted.size).map((k) => k.label);
    if (notEmb.length) p.foot.append(A.el("span", { text: `Some periods of ${notEmb.join(" and ")} are not embedded in this report; open the folder version for every period.` }));
    if (sg && rg && sg !== rg) {
      const pr = A.pairLinks(sg, rg);
      const nNew = sg.links.length - pr.toRef.size;
      const how = pr.source === "crosswalk" ? "the producer's match file" : "endpoint nodes (no match file in the library)";
      p.foot.append(A.el("span", { text: `Networks differ: ${A.fmt(nNew)} new and ${A.fmt(pr.removed.length)} removed links. Links paired using ${how}; ${A.fmt(pr.byAB)} matched by A/B node.` }));
    }
  }

  /** Text names for a view's charts and maps (WCAG 1.1.1, 4.1.2): an SVG chart becomes one image
   *  named by the view title (its marks are not read one by one), pointing to the Table view
   *  where the view has one; a map's region is named too. */
  function nameGraphics(p, spec) {
    const hasTable = [...p.ctrls.querySelectorAll("button")].some((b) => b.textContent.trim() === "Table");
    const name = spec.title + (hasTable ? " (chart; choose Table for the values)" : " (chart)");
    for (const w of p.body.querySelectorAll(".tbl-wrap")) if (!w.hasAttribute("tabindex")) { w.setAttribute("tabindex", "0"); w.setAttribute("role", "region"); w.setAttribute("aria-label", spec.title + " (scrollable table)"); }
    for (const svg of p.body.querySelectorAll("svg")) {
      if (svg.closest("button") || svg.getAttribute("aria-hidden") === "true" || svg.hasAttribute("aria-label")) continue;
      const r = svg.getBoundingClientRect();
      if (r.width && r.width < 40) continue;      // icons
      svg.setAttribute("role", "img");
      svg.setAttribute("aria-label", name);
    }
    for (const m of p.body.querySelectorAll(".maplibregl-map")) if (!m.hasAttribute("aria-label")) { m.setAttribute("role", "region"); m.setAttribute("aria-label", spec.title + " (map)"); }
    for (const svg of p.body.querySelectorAll("svg")) {
      A.outlineLightMarks(svg);
      if (svg.getAttribute("role") !== "img") continue;
      for (const el of svg.querySelectorAll("[aria-label], [aria-description], [aria-hidden]")) {
        for (const at of ["aria-label", "aria-description"]) if (el.hasAttribute(at)) { el.setAttribute("data-mark", el.getAttribute(at)); el.removeAttribute(at); }
      }
      const w = +svg.getAttribute("width"), h = +svg.getAttribute("height");
      if (!svg.hasAttribute("viewBox") && w && h) svg.setAttribute("viewBox", `0 0 ${w} ${h}`);
      if (svg.hasAttribute("viewBox")) { svg.style.maxWidth = "100%"; svg.style.height = "auto"; }
    }
    for (const cv of p.body.querySelectorAll("canvas")) {
      if (cv.closest(".maplibregl-map")) continue;                    // MapLibre names and focuses its own canvas
      if (cv.classList.contains("dots-overlay")) { cv.setAttribute("aria-hidden", "true"); continue; }
      if (!cv.hasAttribute("aria-label")) { cv.setAttribute("role", "img"); cv.setAttribute("aria-label", name); }
    }
  }

  /** The highway map as a table: one row per link (both directions together), busiest first. */
  function linkTable(p, spec, ctx, vstate) {
    const sg = ctx.lib.geometry[ctx.scen.manifest.geometry_id];
    if (!sg) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    const period = vstate.period || ctx.scen.dayId;
    const S = A.linkValues(ctx.scen, period, vstate.volField);
    const rg = ctx.ref && ctx.ref.hasLinks ? ctx.lib.geometry[ctx.ref.manifest.geometry_id] : null;
    const R = rg ? A.linkValues(ctx.ref, period, vstate.volField) : null;
    const toRef = rg ? A.pairLinks(sg, rg).toRef : null;
    const n = (v, f) => [v == null ? "–" : A.fmt(v, f), v == null ? "" : f === "int" ? Math.round(v) : +v.toFixed(4)];
    const rows = [];
    for (const l of sg.links) {
      const s = S.get(l.id);
      if (!s || !(s.vol > 0)) continue;
      const r = R ? R.get(toRef.get(l.id)) : null;
      const row = [String(l.id), l.name || "–", ctx.label("fclass", l.fclass), n(l.length_mi, "dec2"), n(s.vol, "int"), n(s.vc, "dec2"), n(s.speed, "dec1"), n(A.linkMeasure(s, "si"), "dec2"), n(s.vht ? A.linkMeasure(s, "delay") : null, "dec2")];
      if (R) row.push(n(r ? r.vol : null, "int"), n(r ? s.vol - r.vol : null, "int"));
      row._v = s.vol;
      rows.push(row);
    }
    rows.sort((a, b) => b._v - a._v);
    const head = ["Link", "Name", "Facility type", "Miles", "Volume", "V/C", "Speed (mph)", "Speed index", "Delay (min/mi)"].concat(R ? [`Volume, ${ctx.refLabel}`, "Change"] : []);
    A.dataTable(p, head, rows, { dims: 2, limit: 300, file: "highway_links_" + period, caption: spec.title + ", " + ctx.label("period", period) });
    p.foot.append(A.el("span", { text: "Links with volume, busiest first; both directions together; daily V/C is the highest period V/C." }));
  }
  A.compareTable = (rows, dims, kind, ctx, total, spec) => compareTable(rows, dims, kind, ctx, total, spec || {});

  // ------------------------------------------------------------------ dispatch
  A.renderView = function (spec, ctx, vstate) {
    const p = panel(spec);
    const rerender = () => {
      ctx.runCleanups(spec.id);
      p.ctrls.innerHTML = "";
      p.body.innerHTML = "";
      p.foot.innerHTML = "";
      draw();
    };
    const vctx = Object.assign({}, ctx, { onCleanup: (fn) => ctx.addCleanup(spec.id, fn) });
    function draw() {
      try {
        switch (spec.type) {
          case "kpis": renderKpis(p, spec, vctx, vstate, rerender); break;
          case "scenarios": renderScenarios(p, spec, vctx); break;
          case "run_status": renderRunStatus(p, spec, vctx); break;
          case "convergence": renderConvergence(p, spec, vctx, vstate, rerender); break;
          case "feedback": renderFeedback(p, spec, vctx, vstate, rerender); break;
          case "steps": renderSteps(p, spec, vctx, vstate, rerender); break;
          case "messages": renderMessages(p, spec, vctx, vstate, rerender); break;
          case "map_links": renderLinkMap(p, spec, vctx, vstate, rerender); break;
          case "flows": renderFlows(p, spec, vctx, vstate, rerender); break;
          case "time_use_donut": A.renderTimeUseDonut(p, spec, vctx, vstate, rerender); break;
          case "time_use_area": A.renderTimeUseArea(p, spec, vctx, vstate, rerender); break;
          case "mode_donut": A.renderModeDonut(p, spec, vctx, vstate, rerender); break;
          case "start_duration": A.renderStartDuration(p, spec, vctx, vstate, rerender); break;
          case "mode_switch_sankey": A.renderModeSwitch(p, spec, vctx, vstate, rerender); break;
          case "link_histogram": A.renderLinkHistogram(p, spec, vctx, vstate, rerender); break;
          case "corridors": A.renderCorridors(p, spec, vctx, vstate, rerender); break;
          case "corridor_sankey": A.renderCorridorSankey(p, spec, vctx, vstate, rerender); break;
          case "overloading": A.renderOverloading(p, spec, vctx, vstate, rerender); break;
          case "equity_compare": A.renderEquityCompare(p, spec, vctx, vstate, rerender); break;
          case "equity_mode_share": A.renderEquityModeShare(p, spec, vctx, vstate, rerender); break;
          case "equity_summary": A.renderEquitySummary(p, spec, vctx, vstate, rerender); break;
          case "vmt_change": A.renderVmtChange(p, spec, vctx, vstate, rerender); break;
          case "anim_population_3d": A.renderPopulation3D(p, spec, vctx, vstate, rerender); break;
          case "anim_day_in_life": A.renderDayInLife(p, spec, vctx, vstate, rerender); break;
          case "anim_dots_map": A.renderDotsMap(p, spec, vctx, vstate, rerender); break;
          case "not_modeled": renderNotModeled(p, spec, vctx); break;
          case "notes": p.body.append(A.el("div", { class: "view-sub", html: spec.html || "" })); break;
          default:
            if (A.VALIDATION && A.VALIDATION[spec.type]) A.VALIDATION[spec.type](p, spec, vctx, vstate, rerender);
            else renderCompared(p, spec, vctx, vstate, rerender);
        }
      } catch (err) {
        console.error(err);
        p.body.append(A.el("div", { class: "empty-state", text: "This view could not be drawn: " + err.message }));
      }
      // No "Source: <table id>" caption: table ids mean nothing to readers. Keep the id as a
      // hover title on the panel for analysts, and keep the small-sample note.
      if (spec.source && !/^map_|^kpis$/.test(spec.type)) {
        p.titles.querySelector("h3").title = "Table: " + spec.source;
        if (p.body.querySelector(".lowN, td.low"))
          p.foot.prepend(A.el("span", { class: "src", text: `Hatched or ◌ cells have fewer than ${ctx.noise.min_records} records.` }));
      }
      if (spec.note) p.foot.append(A.el("span", { text: spec.note }));
      nameGraphics(p, spec);
    }
    p.redraw = rerender;
    p.draw = draw;
    return p;
  };
})(window.ABMD);
