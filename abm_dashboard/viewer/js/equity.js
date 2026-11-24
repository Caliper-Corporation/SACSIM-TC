/* Equity views: travel by population group (EJ and other populations of interest).
   Tables (specs/std/equity.json): equity_persons (pop_group -> persons) and equity_travel
   (pop_group x tour_purpose x mode -> trips, minutes, cost, miles). Groups overlap; "all" is
   everyone, "any" those in at least one group, "none" the rest.
   - equity_compare: a measure per person by tour purpose for a group and a comparison group
     (another group, or everyone), each bar split by mode.
   - equity_mode_share: mode shares of trips (or travel time, or miles) for every group.
   - equity_summary: one row per group: population and per-person travel. */
(function (A) {
  "use strict";

  const MEASURES = [
    { value: "minutes", label: "Travel time (minutes per person per day)", fmt: "dec1", unit: "min" },
    { value: "cost", label: "Travel cost (dollars per person per day, 2000 $)", fmt: "dec2", unit: "$" },
    { value: "trips", label: "Trips per person per day", fmt: "dec2", unit: "trips" },
    { value: "miles", label: "Miles traveled per person per day", fmt: "dec1", unit: "mi" },
  ];

  function groupsOf(ctx, pkg, spec) {
    const t = pkg && pkg.tables[spec.persons || "equity_persons"];
    if (!t) return null;
    const persons = new Map(t.rows.map((r) => [String(r.pop_group), r.persons || 0]));
    const order = (spec.groupOrder || []).filter((g) => persons.has(g)).concat([...persons.keys()].filter((g) => !(spec.groupOrder || []).includes(g)));
    return { persons, order };
  }
  /** {group: {purpose: {mode: value}}} for one package and measure (totals, not per person). */
  function cube(pkg, spec, measure, by) {
    const t = pkg && pkg.tables[spec.source || "equity_travel"];
    const out = new Map();
    if (!t) return out;
    for (const r of t.rows) {
      const g = String(r.pop_group), k = by ? String(r[by]) : "all", m = String(r.mode);
      if (!out.has(g)) out.set(g, new Map());
      const G = out.get(g);
      if (!G.has(k)) G.set(k, new Map());
      G.get(k).set(m, (G.get(k).get(m) || 0) + (r[measure] || 0));
    }
    return out;
  }
  function whichPkg(p, ctx, vstate, rerender) {
    const hasRef = ctx.ref && ctx.ref.kind === "model" && ctx.ref.tables.equity_travel;
    if (!hasRef) { vstate.which = "scenario"; return ctx.scen; }
    p.ctrls.append(A.seg([{ value: "scenario", label: ctx.scenLabel }, { value: "reference", label: ctx.refLabel }], vstate.which || "scenario", (v) => { vstate.which = v; rerender(); }, "small"));
    return vstate.which === "reference" ? ctx.ref : ctx.scen;
  }
  const modeColor = (m, i) => A.segmentColor("mode", m, i);

  // ---------------------------------------------------------------- group vs group by purpose
  A.renderEquityCompare = function (p, spec, ctx, vstate, rerender) {
    const pkg = whichPkg(p, ctx, vstate, rerender);
    const G = groupsOf(ctx, pkg, spec);
    if (!G) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no population-group tables." })); return; }
    const gl = (g) => ctx.label("pop_group", g);
    const own = G.order.filter((g) => g !== "all");
    if (!own.includes(vstate.group)) vstate.group = own[0];
    if (vstate.vs == null || (vstate.vs !== "" && !G.persons.has(vstate.vs))) vstate.vs = G.persons.has("all") ? "all" : "";
    p.ctrls.append(A.select(own.map((g) => ({ value: g, label: gl(g) })), vstate.group, (v) => { vstate.group = v; rerender(); }, "Group"));
    p.ctrls.append(A.select([{ value: "", label: "Nothing" }].concat(G.order.filter((g) => g !== vstate.group).map((g) => ({ value: g, label: gl(g) }))), vstate.vs, (v) => { vstate.vs = v; rerender(); }, "Compare with"));
    const M = MEASURES.find((m) => m.value === vstate.measure) || MEASURES[0];
    vstate.measure = M.value;
    p.ctrls.append(A.select(MEASURES.map(({ value, label }) => ({ value, label })), M.value, (v) => { vstate.measure = v; rerender(); }, "Show"));
    const byMode = vstate.byMode !== false;
    const cb = A.el("input", { type: "checkbox" });
    cb.checked = byMode;
    cb.addEventListener("change", () => { vstate.byMode = cb.checked; rerender(); });
    p.ctrls.append(A.el("label", { class: "ctl" }, [cb, A.el("span", { text: "Color by mode" })]));
    const asTable = A.displaySeg(p, vstate, rerender);

    const C = cube(pkg, spec, M.value, "tour_purpose");
    const groups = [vstate.group].concat(vstate.vs ? [vstate.vs] : []);
    const purposes = ctx.domain("purpose", [...new Set(groups.flatMap((g) => [...(C.get(g) || new Map()).keys()]))]);
    const modes = ctx.domain("mode", [...new Set(groups.flatMap((g) => [...(C.get(g) || new Map()).values()].flatMap((x) => [...x.keys()])))]);
    const per = (g, k, m) => { const P = G.persons.get(g) || 0; const row = (C.get(g) || new Map()).get(k); if (!P || !row) return 0; return (m ? row.get(m) || 0 : d3.sum([...row.values()])) / P; };
    const rowsK = ["__total"].concat(purposes);
    const val = (g, k, m) => (k === "__total" ? d3.sum(purposes, (q) => per(g, q, m)) : per(g, k, m));
    const kLabel = (k) => (k === "__total" ? "All purposes" : ctx.label("purpose", k));

    if (asTable) {
      const head = ["Tour purpose", "Mode"].concat(groups.map(gl), vstate.vs ? ["Difference"] : []);
      const rows = [];
      for (const k of rowsK) for (const m of [null].concat(byMode ? modes : [])) {
        const a = val(vstate.group, k, m), b = vstate.vs ? val(vstate.vs, k, m) : null;
        if (!a && !b) continue;
        rows.push([kLabel(k), m ? ctx.label("mode", m) : "All modes", [A.fmt(a, M.fmt), +a.toFixed(4)]].concat(vstate.vs ? [[A.fmt(b, M.fmt), +b.toFixed(4)], [A.fmtDelta(a - b, M.fmt), +(a - b).toFixed(4)]] : []));
      }
      A.dataTable(p, head, rows, { dims: 2, file: "equity_" + M.value, caption: spec.title + ": " + M.label });
      return;
    }
    // grouped horizontal bars: one row per purpose, one bar per group, stacked by mode
    const W = Math.max(300, p.body.clientWidth || 800), labW = W < 500 ? 110 : 150, barH = 14, gap = 3, rowGap = 12;
    const rowH = groups.length * (barH + gap) + rowGap;
    const H = rowsK.length * rowH + 34;
    const max = d3.max(rowsK, (k) => d3.max(groups, (g) => val(g, k))) || 1;
    const x = d3.scaleLinear([0, max * 1.08], [labW, W - 16]).nice();
    const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart");
    svg.append("g").attr("transform", `translate(0,${H - 22})`).call(d3.axisBottom(x).ticks(Math.max(2, Math.floor(W / 110))).tickFormat((v) => A.fmt(v, M.fmt)));
    const gFill = [A.colors().scen, "#6e6d66"];
    rowsK.forEach((k, i) => {
      const y0 = 6 + i * rowH;
      svg.append("text").attr("x", labW - 8).attr("y", y0 + (groups.length * (barH + gap)) / 2).attr("dy", "0.35em").attr("text-anchor", "end").attr("class", "sankey-label")
        .attr("font-weight", k === "__total" ? 650 : 400).text(A.fitText(kLabel(k), labW - 12, 12));
      groups.forEach((g, j) => {
        const y = y0 + j * (barH + gap);
        let x0 = 0;
        const segs = byMode ? modes.map((m, mi) => ({ m, mi, v: val(g, k, m) })).filter((s) => s.v > 0) : [{ m: null, v: val(g, k) }];
        for (const s of segs) {
          svg.append("rect").attr("x", x(x0)).attr("y", y).attr("height", barH).attr("width", Math.max(0, x(x0 + s.v) - x(x0)))
            .attr("fill", s.m ? modeColor(s.m, s.mi) : gFill[j]).attr("stroke", "#fff").attr("stroke-width", s.m ? 0.6 : 0)
            .on("mousemove", (e) => A.showTip(`<h5>${A.esc(gl(g))}</h5><div class="meta">${A.esc(kLabel(k))}${s.m ? " · " + A.esc(ctx.label("mode", s.m)) : ""}</div><div>${A.fmt(s.v, M.fmt)} ${A.esc(M.unit)} per person</div>`, e.clientX, e.clientY))
            .on("mouseleave", A.hideTip);
          x0 += s.v;
        }
        // which group the bar is: a short tag at its end (also readable without color)
        svg.append("text").attr("x", x(x0) + 4).attr("y", y + barH / 2).attr("dy", "0.35em").attr("class", "axis-title")
          .text(`${groups.length > 1 ? (j === 0 ? "A " : "B ") : ""}${A.fmt(val(g, k), M.fmt)}`);
      });
    });
    p.body.append(svg.node());
    const leg = [A.el("span", null, [A.el("b", { text: "A: " }), gl(vstate.group)])];
    if (vstate.vs) leg.push(A.el("span", null, [A.el("b", { text: "B: " }), gl(vstate.vs)]));
    if (byMode) for (const [mi, m] of modes.entries()) leg.push(A.el("span", { class: "lg" }, [A.el("i", { style: `background:${modeColor(m, mi)}` }), ctx.label("mode", m)]));
    else groups.forEach((g, j) => leg.push(A.el("span", { class: "lg" }, [A.el("i", { style: `background:${gFill[j]}` }), gl(g)])));
    p.body.append(A.el("div", { class: "legend-row" }, leg));
    const P = (g) => A.fmt(G.persons.get(g) || 0, "int");
    p.foot.append(A.el("span", { text: `${gl(vstate.group)}: ${P(vstate.group)} people${vstate.vs ? `; ${gl(vstate.vs)}: ${P(vstate.vs)} people` : ""}. Per person per day, all residents of the group (including those who did not travel). Bars by tour purpose; "A" is the first bar, "B" the second.` }));
  };

  // ---------------------------------------------------------------- mode shares by group
  A.renderEquityModeShare = function (p, spec, ctx, vstate, rerender) {
    const pkg = whichPkg(p, ctx, vstate, rerender);
    const G = groupsOf(ctx, pkg, spec);
    if (!G) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no population-group tables." })); return; }
    const opts = [{ value: "trips", label: "Trips" }, { value: "minutes", label: "Travel time" }, { value: "miles", label: "Miles" }];
    if (!opts.some((o) => o.value === vstate.of)) vstate.of = "trips";
    p.ctrls.append(A.select(opts, vstate.of, (v) => { vstate.of = v; rerender(); }, "Share of"));
    const asTable = A.displaySeg(p, vstate, rerender);
    const C = cube(pkg, spec, vstate.of, null);
    const modes = ctx.domain("mode", [...new Set([...C.values()].flatMap((x) => [...x.get("all").keys()]))]);
    const share = (g) => { const row = (C.get(g) || new Map()).get("all") || new Map(); const tot = d3.sum([...row.values()]) || 1; return new Map(modes.map((m) => [m, (row.get(m) || 0) / tot])); };
    const gl = (g) => ctx.label("pop_group", g);
    if (asTable) {
      const rows = G.order.map((g) => { const s = share(g); return [gl(g)].concat(modes.map((m) => [A.fmt(100 * s.get(m), "dec1") + "%", +s.get(m).toFixed(5)])); });
      A.dataTable(p, ["Group"].concat(modes.map((m) => ctx.label("mode", m))), rows, { file: "equity_mode_shares", caption: spec.title });
      return;
    }
    const W = Math.max(300, p.body.clientWidth || 800), labW = W < 500 ? 120 : 190, barH = 20, H = G.order.length * (barH + 8) + 30;
    const x = d3.scaleLinear([0, 1], [labW, W - 12]);
    const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart");
    svg.append("g").attr("transform", `translate(0,${H - 22})`).call(d3.axisBottom(x).ticks(5).tickFormat((v) => Math.round(v * 100) + "%"));
    G.order.forEach((g, i) => {
      const y = 4 + i * (barH + 8);
      const s = share(g);
      svg.append("text").attr("x", labW - 8).attr("y", y + barH / 2).attr("dy", "0.35em").attr("text-anchor", "end").attr("class", "sankey-label")
        .attr("font-weight", g === "all" ? 650 : 400).text(A.fitText(gl(g), labW - 12, 12));
      let x0 = 0;
      modes.forEach((m, mi) => {
        const v = s.get(m);
        if (!(v > 0)) return;
        svg.append("rect").attr("x", x(x0)).attr("y", y).attr("height", barH).attr("width", x(x0 + v) - x(x0)).attr("fill", modeColor(m, mi)).attr("stroke", "#fff").attr("stroke-width", 0.6)
          .on("mousemove", (e) => A.showTip(`<h5>${A.esc(gl(g))}</h5><div>${A.esc(ctx.label("mode", m))}: ${A.fmt(100 * v, "dec1")}%</div>`, e.clientX, e.clientY)).on("mouseleave", A.hideTip);
        if (x(x0 + v) - x(x0) > 34) svg.append("text").attr("x", (x(x0) + x(x0 + v)) / 2).attr("y", y + barH / 2).attr("dy", "0.35em").attr("text-anchor", "middle").attr("class", "donut-lbl")
          .attr("fill", A.inkOn(modeColor(m, mi))).text(Math.round(100 * v) + "%");
        x0 += v;
      });
    });
    p.body.append(svg.node());
    p.body.append(A.el("div", { class: "legend-row" }, modes.map((m, mi) => A.el("span", { class: "lg" }, [A.el("i", { style: `background:${modeColor(m, mi)}` }), ctx.label("mode", m)]))));
  };

  // ---------------------------------------------------------------- summary by group
  A.renderEquitySummary = function (p, spec, ctx, vstate, rerender) {
    const pkg = whichPkg(p, ctx, vstate, rerender);
    const G = groupsOf(ctx, pkg, spec);
    if (!G) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no population-group tables." })); return; }
    const tot = (m) => { const C = cube(pkg, spec, m, null); return (g) => d3.sum([...(((C.get(g) || new Map()).get("all")) || new Map()).values()]); };
    const T = tot("trips"), Mi = tot("minutes"), Co = tot("cost"), Ml = tot("miles");
    const tr = cube(pkg, spec, "trips", null);
    const modeShare = (g, ms) => { const row = (tr.get(g) || new Map()).get("all") || new Map(); const t = d3.sum([...row.values()]) || 1; return d3.sum(ms, (m) => row.get(m) || 0) / t; };
    const all = G.persons.get("all") || 0;
    const rows = G.order.map((g) => {
      const P = G.persons.get(g) || 0;
      const f = (v, k) => [A.fmt(P ? v / P : null, k), P ? +(v / P).toFixed(4) : ""];
      return [ctx.label("pop_group", g), [A.fmt(P, "int"), Math.round(P)], [all ? A.fmt((100 * P) / all, "dec1") + "%" : "–", all ? +(P / all).toFixed(4) : ""],
        f(T(g), "dec2"), f(Mi(g), "dec1"), f(Co(g), "dec2"), f(Ml(g), "dec1"),
        [A.fmt(100 * modeShare(g, ["walk_transit", "drive_transit"]), "dec1") + "%", +modeShare(g, ["walk_transit", "drive_transit"]).toFixed(4)],
        [A.fmt(100 * modeShare(g, ["walk", "bike"]), "dec1") + "%", +modeShare(g, ["walk", "bike"]).toFixed(4)]];
    });
    A.dataTable(p, ["Group", "Persons", "Share of residents", "Trips per person", "Minutes per person", "Cost per person ($2000)", "Miles per person", "Transit share of trips", "Walk and bike share"], rows,
      { file: "equity_summary", caption: spec.title });
    const pend = (ctx.lib.project.population_groups || {}).pending;
    if (pend && pend.length) p.foot.append(A.el("span", { text: "Not yet available from the model's population (to add when SACOG supplies them): " + pend.join(", ") + "." }));
  };
})(window.ABMD || (window.ABMD = {}));
