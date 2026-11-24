/* Validation views (DESIGN §3a). The tab pairs the scenario with the observed package
   for its year, so here ctx.ref is that observed package. Targets are configurable:
   viewer defaults in config/views.json "validation_targets", project values in
   project.json "validation.targets". */
(function (A) {
  "use strict";
  const V = (A.VALIDATION = {});

  /** The observed package that validates a scenario: same year, else the nearest within 3 years. */
  A.pairedObserved = function (lib, scen) {
    const year = scen.manifest.scenario && scen.manifest.scenario.year;
    let best = null, bestD = Infinity;
    for (const id of lib.order) {
      const p = lib.packages[id];
      if (p.kind !== "observed") continue;
      const y = (p.manifest.observed && p.manifest.observed.data_year) || (p.manifest.scenario && p.manifest.scenario.year);
      const d = Math.abs((y || 0) - (year || 0));
      if (d < bestD) { best = p; bestD = d; }
    }
    return best && bestD <= 3 ? best : null;
  };

  function verdict(pass, text) {
    return A.el("span", { class: pass ? "ok" : "bad", text: (pass ? "✓ " : "✕ ") + text });
  }

  function periodSeg(p, ctx, vstate, rerender, allowDaily) {
    const day = ctx.scen.dayId;
    const opts = (allowDaily ? [{ value: day, label: "Daily" }] : []).concat(ctx.scen.manifest.periods.highway.map((x) => ({ value: x.id, label: x.id.toUpperCase(), title: x.label })));
    if (!opts.some((o) => o.value === vstate.period)) vstate.period = opts[0].value;
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Period" }), A.seg(opts, vstate.period, (v) => { vstate.period = v; rerender(); }, "small")]));
  }

  /** Period length in hours; a period whose end is not after its start wraps midnight. */
  function periodHours(pkg, period) {
    if (period === pkg.dayId) return 24;
    const m = (pkg.manifest.periods.highway || []).find((x) => x.id === period);
    if (!m) return 1;
    const d = (m.end_min - m.start_min + 1440) % 1440;
    return (d || 1440) / 60;
  }
  A.periodHours = periodHours;

  /** Observed counts paired with modeled directional volumes for one period. Stations carry
   *  link_id and a/b node numbers for the observed package's network; node numbers survive
   *  link renumbering, so a different scenario network is matched on the A/B pair. */
  A.countPairs = function (lib, scen, obs, period) {
    const sg = lib.geometry[scen.manifest.geometry_id];
    const model = new Map();
    const day = period === scen.dayId;
    const files = [(day ? scen.linksDay : scen.links[period]) || []];
    for (const rows of files) for (const r of rows) {
      const k = r.link_id + "|" + r.dir;
      model.set(k, (model.get(k) || 0) + ((r.vol_total != null ? r.vol_total : r.volume_total) || 0));
    }
    const out = [];
    const push = (station, lid, dir, count, screenline) => {
      const m = model.get(lid + "|" + dir);
      if (m == null) return;
      const l = sg && sg.byId.get(lid);
      out.push({ station, link_id: lid, dir, obs: count, model: m, screenline, fclass: l ? l.fclass : "", name: (l && l.name) || "Link " + lid });
    };
    if (obs && obs.counts) {
      const sameNet = obs.manifest.geometry_id === scen.manifest.geometry_id;
      const rows = obs.counts.filter((r) => r.period === period);
      for (const r of rows) {
        if (r.count == null) continue;
        if (sameNet || r.a == null || !sg) { push(r.station_id, r.link_id, r.dir, r.count, r.screenline); continue; }
        const l = sg.byNodes.get(Math.min(r.a, r.b) + "-" + Math.max(r.a, r.b));
        if (!l) continue;
        // the station's AB runs a->b; flip when the scenario link is drawn b->a
        const flip = l.a !== r.a;
        push(r.station_id, l.id, flip ? (r.dir === "AB" ? "BA" : "AB") : r.dir, r.count, r.screenline);
      }
    } else {
      // contract v0.1 fallback: counts carried on the model's own link files
      const cnt = new Map();
      for (const rows of files) for (const r of rows) if (r.count != null) cnt.set(r.link_id + "|" + r.dir, (cnt.get(r.link_id + "|" + r.dir) || 0) + r.count);
      for (const [k, c] of cnt) { const [id, dir] = k.split("|"); push(k, +id, dir, c, null); }
    }
    return out;
  };

  function noObserved(p, ctx, what) {
    p.body.append(A.el("div", { class: "empty-state", text: `${ctx.ref ? ctx.ref.label : "The observed data"} has no ${what}.` }));
  }

  function stats(d) {
    const so = d3.sum(d, (x) => x.obs), sm = d3.sum(d, (x) => x.model);
    const mo = d3.mean(d, (x) => x.obs);
    const rmse = Math.sqrt(d3.mean(d, (x) => (x.model - x.obs) ** 2));
    const ssr = d3.sum(d, (x) => (x.model - x.obs) ** 2), sst = d3.sum(d, (x) => (x.obs - mo) ** 2);
    return { n: d.length, ratio: so ? sm / so : null, prmse: mo ? (100 * rmse) / mo : null, r2: sst ? 1 - ssr / sst : null };
  }

  // ------------------------------------------------------------------ count scatter
  V.validation_counts = function (p, spec, ctx, vstate, rerender) {
    periodSeg(p, ctx, vstate, rerender, true);
    const pts = A.countPairs(ctx.lib, ctx.scen, ctx.ref, vstate.period);
    if (!pts.length) return noObserved(p, ctx, "traffic counts for this period");
    if (A.displaySeg(p, vstate, rerender)) {
      const rows = pts.slice().sort((a, b) => b.obs - a.obs).map((x) => [String(x.station), x.name, x.dir, ctx.label("fclass", x.fclass), [A.fmt(x.obs, "int"), Math.round(x.obs)], [A.fmt(x.model, "int"), Math.round(x.model)], [A.fmtDelta(x.model - x.obs, "int"), Math.round(x.model - x.obs)], x.obs ? [A.fmtPct((x.model - x.obs) / x.obs), ((x.model - x.obs) / x.obs).toFixed(4)] : "–"]);
      A.dataTable(p, ["Station", "Road", "Dir", "Facility type", "Observed count", "Modeled volume", "Difference", "% difference"], rows, { dims: 2, limit: 300, file: "count_comparison_" + vstate.period, caption: spec.title });
      const s = stats(pts);
      p.foot.append(A.el("span", { text: `${A.fmt(s.n)} count stations by direction. Model/count ${A.fmt(s.ratio, "dec2")}, %RMSE ${A.fmt(s.prmse, "dec1")}%, R² ${A.fmt(s.r2, "dec2")}.` }));
      return;
    }
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600) });
    p.body.append(A.chartValidation(pts.map((x) => Object.assign({}, x, { group: ctx.label("fclass", x.fclass), label: `${x.name}, ${x.dir} (link ${x.link_id})` })),
      { xLabel: "Observed count", yLabel: "Modeled volume" }, cctx));
    const s = stats(pts);
    p.foot.append(A.el("span", { text: `${A.fmt(s.n)} count stations by direction. Model/count ${A.fmt(s.ratio, "dec2")}, %RMSE ${A.fmt(s.prmse, "dec1")}%, R² ${A.fmt(s.r2, "dec2")}.` }));
  };

  // ------------------------------------------------------------------ %RMSE tables and GEH
  V.validation_rmse = function (p, spec, ctx, vstate, rerender) {
    periodSeg(p, ctx, vstate, rerender, true);
    const pts = A.countPairs(ctx.lib, ctx.scen, ctx.ref, vstate.period);
    if (!pts.length) return noObserved(p, ctx, "traffic counts for this period");
    const T = ctx.targets;
    const hours = periodHours(ctx.scen, vstate.period);
    // volume groups are defined on daily directional volumes; scale bands to the period
    const scale = vstate.period === ctx.scen.dayId ? 1 : hours / 24 * 1.6;
    const groups = T.rmse_by_volume.map((g, i, arr) => ({ lo: i ? arr[i - 1].max : 0, hi: g.max, target: g.target }));
    const tbl = A.el("table", { class: "tbl" });
    tbl.append(A.el("thead", null, A.el("tr", null, ["Volume group", "Stations", "Model / count", "%RMSE", "Target", ""].map((h) => A.el("th", { text: h })))));
    const tb = A.el("tbody");
    for (const g of groups) {
      const d = pts.filter((x) => x.obs >= g.lo * scale && (g.hi == null || x.obs < g.hi * scale));
      if (!d.length) continue;
      const s = stats(d);
      const label = g.hi == null ? `${A.fmt(g.lo * scale, "compact")} and over` : `${A.fmt(g.lo * scale, "compact")}–${A.fmt(g.hi * scale, "compact")}`;
      tb.append(A.el("tr", null, [A.el("td", { class: "dim", text: label }), A.el("td", { text: s.n }), A.el("td", { text: A.fmt(s.ratio, "dec2") }), A.el("td", { text: A.fmt(s.prmse, "dec1") + "%" }), A.el("td", { text: "≤ " + g.target + "%" }), A.el("td", { class: "dim" }, verdict(s.prmse <= g.target, s.prmse <= g.target ? "Meets" : "Misses"))]));
    }
    const all = stats(pts);
    tb.append(A.el("tr", null, [A.el("td", { class: "dim", text: "All stations" }), A.el("td", { text: all.n }), A.el("td", { text: A.fmt(all.ratio, "dec2") }), A.el("td", { text: A.fmt(all.prmse, "dec1") + "%" }), A.el("td", { text: "≤ " + T.rmse_all + "%" }), A.el("td", { class: "dim" }, verdict(all.prmse <= T.rmse_all, all.prmse <= T.rmse_all ? "Meets" : "Misses"))]));
    tbl.append(tb);
    p.body.append(A.el("div", { class: "tbl-wrap" }, tbl));

    // by facility type
    const ft = A.el("table", { class: "tbl", style: "margin-top:14px" });
    ft.append(A.el("thead", null, A.el("tr", null, ["Facility type", "Stations", "Model / count", "%RMSE", "R²"].map((h) => A.el("th", { text: h })))));
    const fb = A.el("tbody");
    for (const [fc, d] of d3.groups(pts, (x) => x.fclass)) {
      const s = stats(d);
      fb.append(A.el("tr", null, [A.el("td", { class: "dim", text: ctx.label("fclass", fc) }), A.el("td", { text: s.n }), A.el("td", { text: A.fmt(s.ratio, "dec2") }), A.el("td", { text: A.fmt(s.prmse, "dec1") + "%" }), A.el("td", { text: A.fmt(s.r2, "dec2") })]));
    }
    ft.append(fb);
    p.body.append(A.el("div", { class: "tbl-wrap" }, ft));

    // GEH on hourly-average flows
    const geh = pts.map((x) => { const m = x.model / hours, c = x.obs / hours; return m + c > 0 ? Math.sqrt((2 * (m - c) ** 2) / (m + c)) : 0; });
    const share = geh.filter((g) => g < T.geh.threshold).length / geh.length;
    const line = A.el("div", { class: "status-line", style: "margin-top:12px" }, [
      A.el("span", { text: `GEH under ${T.geh.threshold} (hourly-average flows): ${A.fmt(share, "share")} of stations` }),
      verdict(share >= T.geh.share, `target ${A.fmt(T.geh.share, "share")}`),
    ]);
    p.body.append(line);
  };

  // ------------------------------------------------------------------ screenlines
  V.validation_screenlines = function (p, spec, ctx, vstate, rerender) {
    periodSeg(p, ctx, vstate, rerender, true);
    const pts = A.countPairs(ctx.lib, ctx.scen, ctx.ref, vstate.period).filter((x) => x.screenline);
    if (!pts.length) return noObserved(p, ctx, "screenline counts");
    const T = ctx.targets;
    const rows = d3.groups(pts, (x) => x.screenline).map(([sl, d]) => ({ sl, n: d.length, obs: d3.sum(d, (x) => x.obs), model: d3.sum(d, (x) => x.model) }));
    const c = A.colors();
    const data = rows.map((r) => ({ key: r.sl, keys: { screenline: r.sl }, scen: r.model, ref: r.obs, delta: r.model - r.obs, pct: (r.model - r.obs) / r.obs, status: "both" }));
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600), mode: "pct", label: (d, v) => v });
    p.body.append(A.chartBar(data, { y: "screenline", format: "int", sort: "value", marginLeft: 170 }, cctx));
    const tbl = A.el("table", { class: "tbl", style: "margin-top:8px" });
    tbl.append(A.el("thead", null, A.el("tr", null, ["Screenline", "Stations", "Observed", "Modeled", "Difference", ""].map((h) => A.el("th", { text: h })))));
    const tb = A.el("tbody");
    for (const r of rows) {
      const pct = (100 * (r.model - r.obs)) / r.obs;
      const ok = Math.abs(pct) <= T.screenline_pct;
      tb.append(A.el("tr", null, [A.el("td", { class: "dim", text: r.sl }), A.el("td", { text: r.n }), A.el("td", { text: A.fmt(r.obs) }), A.el("td", { text: A.fmt(r.model) }), A.el("td", { text: A.fmtPct(pct / 100) }), A.el("td", { class: "dim" }, verdict(ok, `within ±${T.screenline_pct}%`))]));
    }
    tbl.append(tb);
    p.body.append(tbl);
    void c;
  };

  // ------------------------------------------------------------------ transit boardings
  V.validation_transit = function (p, spec, ctx, vstate, rerender) {
    const by = spec.by || "line";
    const src = by === "station" ? "transit_stops" : "transit_lines";
    const st = ctx.scen.tables[src], ot = ctx.ref && ctx.ref.tables[src];
    if (!st || !ot) return noObserved(p, ctx, by === "station" ? "station boardings" : "route boardings");
    const key = by === "station" ? "stop_id" : "line_id";
    const measure = by === "station" ? "ons" : "boardings";
    const dayRows = st.rows.some((r) => r.period === "day");
    const rows = A.compare(ctx.scen, ctx.ref, { source: src, by: [key], measure, noise: ctx.noise, filter: dayRows ? [["period", "=", "day"]] : null });
    const names = new Map(st.rows.map((r) => [r[key], by === "station" ? r.name || "Stop " + r.stop_id : r.line_name]));
    const ops = new Map(st.rows.map((r) => [r[key], by === "station" ? "Stations" : ctx.label("operator", r.operator)]));
    const pts = rows.filter((r) => r.status === "both" && r.ref).map((r) => ({ obs: r.ref, model: r.scen, group: ops.get(r.keys[key]) || "", label: names.get(r.keys[key]) || r.keys[key] }));
    if (A.displaySeg(p, vstate, rerender)) {
      const trs = pts.slice().sort((a, b) => b.obs - a.obs).map((x) => [x.label, x.group, [A.fmt(x.obs, "int"), Math.round(x.obs)], [A.fmt(x.model, "int"), Math.round(x.model)], [A.fmtDelta(x.model - x.obs, "int"), Math.round(x.model - x.obs)], [A.fmtPct((x.model - x.obs) / x.obs), ((x.model - x.obs) / x.obs).toFixed(4)]]);
      A.dataTable(p, [by === "station" ? "Station" : "Route", by === "station" ? "" : "Operator", "Observed boardings", "Modeled boardings", "Difference", "% difference"], trs, { dims: 2, file: "transit_" + by + "_comparison", caption: spec.title });
      return;
    }
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600) });
    p.body.append(A.chartValidation(pts, { xLabel: "Observed boardings", yLabel: "Modeled boardings" }, cctx));
    const s = stats(pts);
    const T = ctx.targets;
    const big = pts.filter((x) => x.obs >= T.transit.min_boardings);
    const within = big.filter((x) => Math.abs(x.model - x.obs) / x.obs <= T.transit.route_pct / 100).length;
    p.body.append(A.el("div", { class: "status-line", style: "margin-top:8px" }, [
      A.el("span", { text: `Total model/observed ${A.fmt(s.ratio, "dec2")}` }),
      verdict(Math.abs(s.ratio - 1) * 100 <= T.transit.total_pct, `total within ±${T.transit.total_pct}%`),
      big.length ? A.el("span", { text: `${within} of ${big.length} ${by === "station" ? "stations" : "routes"} with ${A.fmt(T.transit.min_boardings)}+ boardings within ±${T.transit.route_pct}%` }) : null,
    ]));
  };

  // ------------------------------------------------------------------ survey shares with CIs
  V.survey_shares = function (p, spec, ctx, vstate, rerender) {
    const ot = ctx.ref && ctx.ref.tables[spec.source];
    if (!ot) return noObserved(p, ctx, "survey table " + spec.source);
    for (const f of spec.filters || []) {
      const dom = ctx.domain(f.dim, ot.rows.map((r) => r[f.dim]));
      p.ctrls.append(A.select([{ value: "__all", label: f.all || "All" }].concat(dom.map((v) => ({ value: v, label: ctx.label(f.dim, v) }))), vstate.filters[f.dim] || "__all", (v) => { vstate.filters[f.dim] = v; rerender(); }, f.label));
    }
    const filter = (spec.filters || []).filter((f) => vstate.filters[f.dim] && vstate.filters[f.dim] !== "__all").map((f) => [f.dim, "=", vstate.filters[f.dim]]);
    const rows = A.compare(ctx.scen, ctx.ref, { source: spec.source, by: [spec.y], measure: spec.measure, filter, normalize: [], noise: ctx.noise });
    // standard error of the observed share, approximated as se(count) / total
    const se = A.rollup(ot, [spec.y], spec.measure + "_se", filter);
    const tot = d3.sum(A.rollup(ot, [spec.y], spec.measure, filter).values(), (s) => s.value);
    const data = ctx.order(spec.y, rows.filter((r) => r.ref != null), "order").map((r) => {
      const s = se.get(r.key);
      const e = s && tot ? (1.96 * s.value) / tot : null;
      return Object.assign({}, r, { _label: ctx.label(spec.y, r.keys[spec.y]), lo: e != null ? Math.max(0, r.ref - e) : null, hi: e != null ? r.ref + e : null, inCI: e != null && r.scen != null ? r.scen >= r.ref - e && r.scen <= r.ref + e : null });
    });
    const c = A.colors();
    if (A.displaySeg(p, vstate, rerender)) {
      const trs = data.map((r) => [r._label, [A.fmt(r.scen, "share"), r.scen], [A.fmt(r.ref, "share"), r.ref], r.lo != null ? `${A.fmt(r.lo, "share")}–${A.fmt(r.hi, "share")}` : "–", r.inCI == null ? "–" : r.inCI ? "Yes" : "No"]);
      A.dataTable(p, ["Category", ctx.scenLabel, ctx.refLabel, "Survey 95% CI", "Model inside CI"], trs, { file: "survey_comparison", caption: spec.title });
      return;
    }
    const width = Math.max(260, p.body.clientWidth || 600);
    const max = d3.max(data, (r) => Math.max(r.hi || 0, r.scen || 0)) || 1;
    const plot = Plot.plot({
      width, height: data.length * 26 + 36, marginLeft: 140, marginRight: 30, marginTop: 4, marginBottom: 28,
      style: { fontFamily: A.css("--font"), fontSize: "12px", color: A.css("--ink-2") },
      x: { domain: [0, max * 1.05], tickFormat: (v) => A.fmt(v, "share"), grid: true, label: null },
      y: { domain: data.map((r) => r._label), label: null, tickSize: 0 },
      marks: [
        Plot.ruleY(data.filter((r) => r.lo != null), { x1: "lo", x2: "hi", y: "_label", stroke: "#c9d1d1", strokeWidth: 9, strokeLinecap: "round" }),
        Plot.dot(data, { x: "ref", y: "_label", r: 4.5, fill: "#fff", stroke: c.ink, strokeWidth: 1.6 }),
        Plot.dot(data.filter((r) => r.scen != null), { x: "scen", y: "_label", r: 4.5, fill: c.scen, stroke: "#fff", strokeWidth: 1, ariaLabel: "main" }),
        Plot.text(data.filter((r) => r.inCI === false), { x: "scen", y: "_label", text: () => "✕", dx: 12, fill: A.css("--critical"), fontWeight: 700 }),
      ],
    });
    plot.classList.add("plot");
    const g = plot.querySelector('g[aria-label="main"], g[data-mark="main"]');
    const withScen = data.filter((r) => r.scen != null);
    if (g) [...g.children].forEach((node) => {
      const r = withScen[node.__data__];
      if (!r) return;
      node.addEventListener("mousemove", (e) => A.showTip(`<h5>${A.esc(r._label)}</h5><table><tr><td class="k">${A.esc(ctx.scenLabel)}</td><td>${A.fmt(r.scen, "share")}</td></tr><tr><td class="k">${A.esc(ctx.refLabel)}</td><td>${A.fmt(r.ref, "share")}</td></tr>${r.lo != null ? `<tr><td class="k">95% CI</td><td>${A.fmt(r.lo, "share")}–${A.fmt(r.hi, "share")}</td></tr>` : ""}<tr><td class="k">Survey records</td><td>${A.fmt(r.nRef)}</td></tr></table>`, e.clientX, e.clientY));
      node.addEventListener("mouseleave", A.hideTip);
    });
    const lg = A.el("div", { class: "legend" }, [
      A.el("span", null, [A.el("i", { class: "sw", style: `background:${c.scen};border-radius:50%` }), ctx.scenLabel]),
      A.el("span", null, [A.el("i", { class: "sw", style: `background:#fff;border:1.6px solid ${c.ink};border-radius:50%` }), ctx.refLabel]),
      A.el("span", null, [A.el("i", { class: "sw", style: "background:#c9d1d1;width:22px" }), "Survey 95% confidence interval"]),
    ]);
    p.body.append(lg, plot);
    const nIn = data.filter((r) => r.inCI).length, nTot = data.filter((r) => r.inCI != null).length;
    p.foot.append(A.el("span", { class: "status-line" }, [verdict(nIn === nTot, `${nIn} of ${nTot} model shares inside the survey CI`)]));
  };

  // ------------------------------------------------------------------ TLFD coincidence
  V.tlfd_coincidence = function (p, spec, ctx, vstate, rerender) {
    const ot = ctx.ref && ctx.ref.tables[spec.source];
    if (!ot) return noObserved(p, ctx, "survey table " + spec.source);
    for (const f of spec.filters || []) {
      const dom = ctx.domain(f.dim, ot.rows.map((r) => r[f.dim]));
      if (!vstate.filters[f.dim]) vstate.filters[f.dim] = f.default || "__all";
      p.ctrls.append(A.select([{ value: "__all", label: f.all || "All" }].concat(dom.map((v) => ({ value: v, label: ctx.label(f.dim, v) }))), vstate.filters[f.dim], (v) => { vstate.filters[f.dim] = v; rerender(); }, f.label));
    }
    const filter = (spec.filters || []).filter((f) => vstate.filters[f.dim] !== "__all").map((f) => [f.dim, "=", vstate.filters[f.dim]]);
    const rows = A.compare(ctx.scen, ctx.ref, { source: spec.source, by: [spec.x], measure: spec.measure, filter, normalize: [], noise: ctx.noise });
    const both = rows.filter((r) => r.scen != null && r.ref != null);
    const coin = d3.sum(both, (r) => Math.min(r.scen, r.ref)) / d3.sum(both, (r) => Math.max(r.scen, r.ref));
    const mid = (x) => {
      const e = (ctx.scen.tables[spec.source] || ot).bins;
      const edges = e && e[spec.x] && e[spec.x].edges;
      const k = edges ? edges.findIndex((v) => Math.abs(v - x) < 1e-9) : -1;
      return k >= 0 && k + 1 < edges.length && edges[k + 1] < 1e8 ? (x + edges[k + 1]) / 2 : x + 0.5;
    };
    const mean = (k) => d3.sum(both, (r) => mid(+r.keys[spec.x]) * r[k]) / d3.sum(both, (r) => r[k]);
    const cctx = Object.assign({}, ctx, { width: Math.max(260, p.body.clientWidth || 600), mode: "scenario" });
    const tm = ctx.scen.tables[spec.source] || ot;
    const edges = tm.bins && tm.bins[spec.x] && tm.bins[spec.x].edges;
    if (A.displaySeg(p, vstate, rerender)) {
      const trs = rows.slice().sort((a, b) => +a.keys[spec.x] - +b.keys[spec.x]).map((r) => [String(r.keys[spec.x]), [A.fmt(r.scen, "share"), r.scen], [A.fmt(r.ref, "share"), r.ref]]);
      A.dataTable(p, [(spec.xLabel || "Bin") + " (from)", ctx.scenLabel, ctx.refLabel], trs, { file: "tlfd_comparison", caption: spec.title });
    } else p.body.append(A.chartLine(rows, Object.assign({}, spec, { format: "share", edges: edges || null }), cctx));
    const T = ctx.targets;
    p.body.append(A.el("div", { class: "status-line", style: "margin-top:6px" }, [
      A.el("span", { text: `Coincidence ratio ${A.fmt(coin, "dec2")}` }),
      verdict(coin >= T.tlfd_coincidence, `target ${A.fmt(T.tlfd_coincidence, "dec2")}`),
      A.el("span", { text: `Mean length: model ${A.fmt(mean("scen"), "dec1")} mi, survey ${A.fmt(mean("ref"), "dec1")} mi (bin midpoints)` }),
    ]));
  };

  /** Which packages a validation view needs. */
  A.validationAvailable = function (spec, pkg) {
    if (!pkg) return false;
    switch (spec.type) {
      case "validation_counts": case "validation_rmse": case "validation_screenlines": return pkg.hasLinks || !!pkg.counts;
      case "validation_transit": return !!(pkg.transit.lines || pkg.transit.stops);
      default: return !!pkg.tables[spec.source];
    }
  };
})(window.ABMD);
