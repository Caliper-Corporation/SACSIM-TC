/* Time use and share donuts.
   - time_use_donut: three concentric rings for a group's day. Location (at home / traveling / at a
     destination) and activity nest; companionship (with family / in public / alone) is its own
     100% ring outside them.
   - time_use_area: share of the group in each category through the day (stacked), ActivityViz style.
   - mode_donut: general modes around detailed modes.
   With a reference loaded, the reference donut sits beside the scenario's and a table gives the
   change in percentage points. */
(function (A) {
  "use strict";

  // ---------------------------------------------------------------- categories and colors
  const LOCATION = [
    { id: "home", label: "At home", color: "#5b84b1" },
    { id: "traveling", label: "Traveling", color: "#d9952e" },
    { id: "destination", label: "At a destination", color: "#3d9484" },
  ];
  const ACTIVITY = [
    { id: "home_with_others", parent: "home", label: "At home with others", color: "#5f8cbc" },
    { id: "home_alone", parent: "home", label: "At home alone", color: "#9dbbd9" },
    { id: "work_at_home", parent: "home", label: "Working at home", color: "#2f5f8f" },
    { id: "commuting", parent: "traveling", label: "Commuting", color: "#b9721f" },
    { id: "other_travel", parent: "traveling", label: "Other traveling", color: "#efc27c" },
    { id: "work", parent: "destination", label: "Work", color: "#24695d" },
    { id: "school", parent: "destination", label: "School", color: "#3f9b84" },
    { id: "univ", parent: "destination", label: "University", color: "#79c2a6" },
    { id: "escort", parent: "destination", label: "Escort", color: "#a8d29c" },
    { id: "pers_bus", parent: "destination", label: "Personal business", color: "#7d6bb6" },
    { id: "shop", parent: "destination", label: "Shopping", color: "#a987cf" },
    { id: "meal", parent: "destination", label: "Meal", color: "#cf7598" },
    { id: "social_rec", parent: "destination", label: "Social and recreation", color: "#e4927f" },
    { id: "other", parent: "destination", label: "Other", color: "#b9b8ae" },
  ];
  const COMPANION = [
    { id: "family", label: "With family", color: "#4f9a5f" },
    { id: "public", label: "In public", color: "#8768b4" },
    { id: "alone", label: "Alone", color: "#9ca4a7" },
  ];
  // ring order differs from the legend's: Alone before In public, so the In public arc lines up
  // with the At a destination arc of the inner ring
  const COMPANION_RING = ["family", "alone", "public"].map((id) => COMPANION.find((c) => c.id === id));
  const SETS = { activity: ACTIVITY, location: LOCATION, companion: COMPANION };
  A.TIME_USE = { LOCATION, ACTIVITY, COMPANION };
  const pp = (v) => (v == null ? "–" : (v > 0 ? "+" : v < 0 ? "−" : "") + A.fmt(Math.abs(v) * 100, "dec1") + " pts");
  const pct = (v) => (v == null ? "–" : A.fmt(v * 100, "dec1") + "%");
  const hm = (minutes) => (minutes >= 60 ? Math.floor(minutes / 60) + " h " + String(Math.round(minutes % 60)).padStart(2, "0") + " min" : Math.round(minutes) + " min");

  // ---------------------------------------------------------------- groups (everyone / person type / county)
  /** Options for "Everyone / Person type: X / County: Y" from a table's rows. */
  function groupOptions(ctx, rows, dims) {
    const opts = [{ value: "all", label: "Everyone" }];
    for (const [dim, word] of dims) {
      const vals = ctx.domain(dim, rows.map((r) => r[dim]).filter((v) => v != null && v !== "External"));
      for (const v of vals) opts.push({ value: dim + "=" + v, label: word + ": " + ctx.label(dim, v) });
    }
    return opts;
  }
  function inGroup(r, g) {
    if (!g || g === "all") return true;
    const i = g.indexOf("=");
    return String(r[g.slice(0, i)]) === g.slice(i + 1);
  }

  // ---------------------------------------------------------------- time-use shares
  /** {location: Map, activity: Map, companion: Map, persons, minutesPerPerson} for one package and group. */
  function timeShares(pkg, source, group) {
    const t = pkg && pkg.tables[source];
    if (!t) return null;
    const rows = t.rows.filter((r) => inGroup(r, group));
    const persons = new Map();
    for (const r of rows) persons.set(r.person_type + "\u0001" + r.home_county, r.persons || 0);
    const P = d3.sum([...persons.values()]);
    const tot = d3.sum(rows, (r) => r.person_minutes || 0);
    const out = { persons: P, total: tot, location: new Map(), activity: new Map(), companion: new Map() };
    for (const r of rows) {
      const m = r.person_minutes || 0;
      for (const k of ["location", "activity", "companion"]) out[k].set(r[k], (out[k].get(r[k]) || 0) + m);
    }
    for (const k of ["location", "activity", "companion"]) for (const [c, m] of out[k]) out[k].set(c, tot ? m / tot : null);
    out.minutesPerPerson = P ? tot / P : null;
    return out;
  }

  function arcPath(r0, r1, a0, a1) {
    return d3.arc().innerRadius(r0).outerRadius(r1).padAngle(0.004).cornerRadius(1.5)({ startAngle: a0, endAngle: a1 });
  }

  /** SVG donut. rings: [{r0, r1, items: [{id, label, color, value, parentAngles?}]}]; items in each
   *  ring are laid out in order from 12 o'clock; values are shares summing to 1. */
  function donutSvg(rings, size, centerLines, tipFor) {
    const R = size / 2;
    const svg = d3.create("svg").attr("viewBox", [-R, -R, size, size]).attr("width", size).attr("height", size).attr("class", "donut");
    for (const ring of rings) {
      let a = 0;
      for (const it of ring.items) {
        const v = it.value || 0;
        if (v <= 0) continue;
        const a1 = a + v * 2 * Math.PI;
        // every arc gets an edge in a darker shade of its own color (pale ones: dark enough for 3:1
        // on white), so all segments look the same width
        const edge = A.edgeFor(it.color) || d3.color(it.color).darker(0.55).formatHex();
        const path = svg.append("path").attr("d", arcPath(ring.r0, ring.r1, a, a1)).attr("fill", it.color).attr("stroke", edge).attr("stroke-width", 0.8);
        path.on("mousemove", (e) => A.showTip(tipFor(it, ring), e.clientX, e.clientY)).on("mouseleave", A.hideTip);
        if (v > 0.045 && ring.labels !== false) {
          const mid = (a + a1) / 2, rr = (ring.r0 + ring.r1) / 2;
          svg.append("text").attr("x", Math.sin(mid) * rr).attr("y", -Math.cos(mid) * rr).attr("dy", "0.35em")
            .attr("text-anchor", "middle").attr("class", "donut-lbl").attr("fill", it.ink || A.inkOn(it.color))
              // a thin halo in the opposite tone keeps the label readable on mid-tone arcs
              .attr("stroke", (it.ink || A.inkOn(it.color)) === "#fff" ? "rgba(0,0,0,.55)" : "rgba(255,255,255,.85)").attr("stroke-width", 2.4).attr("paint-order", "stroke")
              .text(pct(v).replace(".0%", "%"));
        }
        a = a1;
      }
    }
    centerLines.forEach((t, i) => svg.append("text").attr("x", 0).attr("y", (i - (centerLines.length - 1) / 2) * 16).attr("dy", "0.35em")
      .attr("text-anchor", "middle").attr("class", i === 0 ? "donut-c1" : "donut-c2").text(t));
    return svg.node();
  }

  function ringItems(cats, shares) {
    return cats.map((c) => Object.assign({}, c, { value: shares.get(c.id) || 0 }));
  }

  function legendBlock(title, cats, scen, ref) {
    const box = A.el("div", { class: "donut-legend" }, [A.el("h4", { text: title })]);
    for (const c of cats) {
      const s = scen.get(c.id), r = ref ? ref.get(c.id) : null;
      if (!s && !r) continue;
      box.append(A.el("div", { class: "dl-row" }, [
        A.el("i", { style: `background:${c.color}` }), A.el("span", { class: "dl-name", text: c.label }),
        A.el("span", { class: "dl-val", text: pct(s) }),
        ref ? A.el("span", { class: "dl-delta " + ((s || 0) - (r || 0) >= 0 ? "pos" : "neg"), text: pp((s || 0) - (r || 0)) }) : null,
      ]));
    }
    return box;
  }

  // ---------------------------------------------------------------- time-use donut
  A.renderTimeUseDonut = function (p, spec, ctx, vstate, rerender) {
    const src = spec.source || "time_use_minutes";
    const t = ctx.scen.tables[src];
    if (!t) { p.body.append(A.el("div", { class: "empty-state", text: `${ctx.scenLabel} has no time-use table.` })); return; }
    const opts = groupOptions(ctx, t.rows, [["person_type", "Person type"], ["home_county", "Home county"]]);
    if (!opts.some((o) => o.value === vstate.group)) vstate.group = "all";
    p.ctrls.append(A.select(opts, vstate.group, (v) => { vstate.group = v; rerender(); }, "People"));
    const S = timeShares(ctx.scen, src, vstate.group);
    const Rf = ctx.ref && ctx.ref.kind === "model" ? timeShares(ctx.ref, src, vstate.group) : null;
    const gLabel = opts.find((o) => o.value === vstate.group).label.replace(/^.*?: /, "");
    if (A.displaySeg(p, vstate, rerender)) {
      const rows = [];
      for (const [ring, cats, key] of [["Where", LOCATION, "location"], ["Doing what", ACTIVITY, "activity"], ["With whom", COMPANION, "companion"]]) {
        for (const c of cats) {
          const s = S[key].get(c.id), r = Rf ? Rf[key].get(c.id) : null;
          if (!s && !r) continue;
          const row = [ring, c.label, [pct(s), s], [hm((s || 0) * 1440), Math.round((s || 0) * 1440)]];
          if (Rf) row.push([pct(r), r], [pp((s || 0) - (r || 0)), (s || 0) - (r || 0)]);
          rows.push(row);
        }
      }
      A.dataTable(p, ["Ring", "Category", `Share of the day, ${ctx.scenLabel}`, "Time per person"].concat(Rf ? [`Share, ${ctx.refLabel}`, "Change"] : []), rows, { dims: 2, file: "time_use", caption: spec.title + ", " + gLabel });
      return;
    }
    const size = Math.min(spec.size || 340, Math.max(220, (p.body.clientWidth || 600) * (Rf ? 0.36 : 0.5)));
    const k = size / 340;
    const rings = (sh) => [
      { r0: 52 * k, r1: 91 * k, items: ringItems(LOCATION, sh.location), name: "Where" },
      { r0: 96 * k, r1: 135 * k, items: ringItems(ACTIVITY, sh.activity), name: "Doing what", labels: true },
      { r0: 140 * k, r1: 168 * k, items: ringItems(COMPANION_RING, sh.companion), name: "With whom" },
    ];
    const tip = (sh) => (it, ring) => `<h5>${A.esc(it.label)}</h5><div class="meta">${A.esc(ring.name)} · ${A.esc(gLabel)}</div>`
      + `<div>${pct(it.value)} of the day · ${hm((it.value || 0) * 1440)} per person</div>`;
    const wrap = A.el("div", { class: "donut-wrap" });
    const fig = (sh, label) => A.el("figure", { class: "donut-fig" }, [
      donutSvg(rings(sh), size, [label, A.fmt(sh.persons, "compact") + " people"], tip(sh)),
      A.el("figcaption", { text: label }),
    ]);
    wrap.append(fig(S, ctx.scenLabel));
    if (Rf) wrap.append(fig(Rf, ctx.refLabel));
    const leg = A.el("div", { class: "donut-legends" }, [
      legendBlock("With whom (outer ring)", COMPANION, S.companion, Rf && Rf.companion),
      legendBlock("Doing what / activity (middle ring)", ACTIVITY, S.activity, Rf && Rf.activity),
      legendBlock("Where (inner ring)", LOCATION, S.location, Rf && Rf.location),
    ]);
    wrap.append(leg);
    p.body.append(wrap);
    if (Rf) p.foot.append(A.el("span", { text: `Changes are in percentage points of the day, ${ctx.scenLabel} minus ${ctx.refLabel}.` }));
  };

  // ---------------------------------------------------------------- time-use stacked area
  const clock = (m) => { const h = Math.floor((m % 1440) / 60); return (h % 12 || 12) + (h < 12 ? " AM" : " PM"); };

  A.renderTimeUseArea = function (p, spec, ctx, vstate, rerender) {
    const sources = spec.sources || { person_type: "time_use_by_slot_person_type", home_county: "time_use_by_slot_county" };
    const base = ctx.scen.tables[sources.person_type] || ctx.scen.tables[sources.home_county];
    if (!base) { p.body.append(A.el("div", { class: "empty-state", text: `${ctx.scenLabel} has no time-of-day activity table.` })); return; }
    const pt = ctx.scen.tables[sources.person_type], cy = ctx.scen.tables[sources.home_county];
    const opts = [{ value: "all", label: "Everyone" }]
      .concat(pt ? groupOptions(ctx, pt.rows, [["person_type", "Person type"]]).slice(1) : [])
      .concat(cy ? groupOptions(ctx, cy.rows, [["home_county", "Home county"]]).slice(1) : []);
    if (!opts.some((o) => o.value === vstate.group)) vstate.group = "all";
    if (!SETS[vstate.set]) vstate.set = spec.defaultSet || "activity";
    p.ctrls.append(A.select(opts, vstate.group, (v) => { vstate.group = v; rerender(); }, "People"));
    p.ctrls.append(A.select([{ value: "activity", label: "Activity" }, { value: "location", label: "Where" }, { value: "companion", label: "With whom" }],
      vstate.set, (v) => { vstate.set = v; rerender(); }, "Show"));
    const hasRef = !!(ctx.ref && ctx.ref.kind === "model" && (ctx.ref.tables[sources.person_type] || ctx.ref.tables[sources.home_county]));
    const modes = [{ value: "scenario", label: "Scenario" }, { value: "reference", label: "Reference", disabled: !hasRef }, { value: "delta", label: "Δ", disabled: !hasRef }];
    if (!hasRef || !modes.some((m) => m.value === vstate.tmode)) vstate.tmode = "scenario";
    p.ctrls.append(A.seg(modes, vstate.tmode, (v) => { vstate.tmode = v; rerender(); }, "small"));
    const cats = SETS[vstate.set];
    const catOf = (r) => (vstate.set === "activity" ? r.activity : vstate.set === "companion" ? r.companion : (ACTIVITY.find((a) => a.id === r.activity) || {}).parent || "destination");
    const series = (pkg) => {
      const tab = vstate.group.startsWith("home_county=") ? pkg.tables[sources.home_county] : pkg.tables[sources.person_type] || pkg.tables[sources.home_county];
      if (!tab) return null;
      const by = new Map(), tot = new Map();
      for (const r of tab.rows) {
        if (!inGroup(r, vstate.group)) continue;
        const c = catOf(r), key = r.slot + "\u0001" + c;
        by.set(key, (by.get(key) || 0) + (r.persons || 0));
        tot.set(r.slot, (tot.get(r.slot) || 0) + (r.persons || 0));
      }
      const out = [];
      // each slot's share is plotted at the slot's midpoint, so the smooth curve passes through it
      for (const slot of [...tot.keys()].sort((a, b) => a - b)) for (const c of cats) out.push({ slot: +slot, x: +slot + 7.5, cat: c.id, share: tot.get(slot) ? (by.get(slot + "\u0001" + c.id) || 0) / tot.get(slot) : 0 });
      return out;
    };
    const S = series(ctx.scen), R = hasRef ? series(ctx.ref) : null;
    if (A.displaySeg(p, vstate, rerender)) {
      const data = vstate.tmode === "reference" ? R : S;
      const rb = vstate.tmode === "delta" ? new Map(R.map((d) => [d.slot + "\u0001" + d.cat, d.share])) : null;
      const bySlot = d3.group(data, (d) => d.slot);
      const hhmm = (m) => { const h = Math.floor((m % 1440) / 60); return `${h % 12 || 12}:${String(m % 60).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`; };
      const rows = [...bySlot.keys()].sort((a, b) => a - b).map((slot) => [hhmm(slot)].concat(cats.map((c) => {
        const d = bySlot.get(slot).find((x) => x.cat === c.id), v = d ? d.share : 0;
        if (rb) { const x = v - (rb.get(slot + "\u0001" + c.id) || 0); return [pp(x), x.toFixed(5)]; }
        return [pct(v), v.toFixed(5)];
      })));
      A.dataTable(p, ["Time (15 minutes from)"].concat(cats.map((c) => c.label)), rows, { file: "time_use_by_time", caption: spec.title });
      return;
    }
    const width = Math.max(320, p.body.clientWidth || 700);
    const color = { domain: cats.map((c) => c.id), range: cats.map((c) => c.color) };
    const xTicks = d3.range(180, 1621, 180);
    const common = { width, height: spec.height || 320, marginLeft: 46, marginBottom: 30, style: { fontFamily: A.css("--font"), fontSize: "12px", overflow: "visible" },
      x: { domain: [180, 1620], ticks: xTicks, tickFormat: clock, label: null } };
    let plot;
    const name = (id) => (cats.find((c) => c.id === id) || {}).label || id;
    if (vstate.tmode === "delta") {
      const rb = new Map(R.map((d) => [d.slot + "\u0001" + d.cat, d.share]));
      const D = S.map((d) => ({ slot: d.slot, x: d.x, cat: d.cat, delta: d.share - (rb.get(d.slot + "\u0001" + d.cat) || 0) }));
      plot = Plot.plot(Object.assign({}, common, {
        y: { label: "Change in share (points)", tickFormat: (v) => (v * 100).toFixed(1), grid: true },
        color,
        marks: [Plot.ruleY([0], { stroke: "#9aa3a6" }), Plot.lineY(D, { x: "x", y: "delta", stroke: "cat", strokeWidth: 1.8, curve: "basis" }),
          Plot.tip(D, Plot.pointer({ x: "x", y: "delta", title: (d) => `${clock(d.slot)}  ${name(d.cat)}: ${pp(d.delta)}` }))],
      }));
    } else {
      const data = vstate.tmode === "reference" ? R : S;
      plot = Plot.plot(Object.assign({}, common, {
        y: { label: "Share of people", domain: [0, 1], tickFormat: (v) => Math.round(v * 100) + "%", grid: true },
        color,
        marks: [Plot.areaY(data, { x: "x", y: "share", fill: "cat", order: cats.map((c) => c.id), curve: "basis" }),
          Plot.tip(data, Plot.pointer(Plot.stackY({ x: "x", y: "share", fill: "cat", order: cats.map((c) => c.id),
            title: (d) => `${clock(d.slot)}–${clock(d.slot + 15).replace(/ [AP]M$/, "")}:${String((d.slot + 15) % 60).padStart(2, "0")}\n${name(d.cat)}: ${pct(d.share)}` })))],
      }));
    }
    plot.classList.add("plot");
    p.body.append(A.el("div", { class: "legend" }, cats.map((c) => A.el("span", null, [A.el("i", { class: "sw", style: `background:${c.color}` }), c.label]))));
    p.body.append(plot);
  };

  // ---------------------------------------------------------------- mode donut
  A.renderModeDonut = function (p, spec, ctx, vstate, rerender) {
    const groups = spec.groups;     // [{id, label, color, modes: [..], colors: {mode: color}}]
    const choices = [{ value: "all", label: "All trips", source: spec.source }];
    for (const g of spec.by || []) {
      const t = ctx.scen.tables[g.source];
      if (!t) continue;
      for (const v of ctx.domain(g.dim, t.rows.map((r) => r[g.dim]))) choices.push({ value: g.dim + "=" + v, label: g.label + ": " + ctx.label(g.dim, v), source: g.source });
    }
    if (!choices.some((c) => c.value === vstate.group)) vstate.group = "all";
    p.ctrls.append(A.select(choices.map(({ value, label }) => ({ value, label })), vstate.group, (v) => { vstate.group = v; rerender(); }, "Trips"));
    const ch = choices.find((c) => c.value === vstate.group);
    const shares = (pkg) => {
      const t = pkg && pkg.tables[ch.source];
      if (!t) return null;
      const by = new Map();
      for (const r of t.rows) if (inGroup(r, vstate.group)) by.set(r.mode, (by.get(r.mode) || 0) + (r[spec.measure || "trips"] || 0));
      const tot = d3.sum([...by.values()]);
      const detail = new Map([...by].map(([m, v]) => [m, tot ? v / tot : 0]));
      const general = new Map(groups.map((g) => [g.id, d3.sum(g.modes, (m) => detail.get(m) || 0)]));
      return { detail, general, total: tot };
    };
    const S = shares(ctx.scen), Rf = ctx.ref && ctx.ref.kind === "model" ? shares(ctx.ref) : null;
    if (!S) { p.body.append(A.el("div", { class: "empty-state", text: "No trips by mode in this package." })); return; }
    const det = [];
    for (const g of groups) for (const m of g.modes) det.push({ id: m, parent: g.id, label: ctx.label("mode", m), color: (g.colors || {})[m] || g.color });
    const gen = groups.map((g) => ({ id: g.id, label: g.label, color: g.color }));
    if (A.displaySeg(p, vstate, rerender)) {
      const rows = [];
      for (const g of gen) {
        const add = (lvl, id, label, key) => {
          const s = S[key].get(id) || 0, r = Rf ? Rf[key].get(id) || 0 : null;
          const row = [lvl, label, [pct(s), s], [A.fmt(s * S.total, "int"), Math.round(s * S.total)]];
          if (Rf) row.push([pct(r), r], [pp(s - r), s - r]);
          rows.push(row);
        };
        add("General mode", g.id, g.label, "general");
        for (const d of det.filter((x) => x.parent === g.id)) add("Mode", d.id, "  " + d.label, "detail");
      }
      A.dataTable(p, ["Level", "Mode", `Share, ${ctx.scenLabel}`, "Trips"].concat(Rf ? [`Share, ${ctx.refLabel}`, "Change"] : []), rows, { dims: 2, file: "mode_shares", caption: spec.title });
      return;
    }
    const size = Math.min(spec.size || 320, Math.max(220, (p.body.clientWidth || 600) * (Rf ? 0.36 : 0.5)));
    const k = size / 320;
    const rings = (sh) => [
      { r0: 56 * k, r1: 99 * k, items: ringItems(gen, sh.general), name: "General mode" },
      { r0: 104 * k, r1: 156 * k, items: ringItems(det, sh.detail), name: "Mode" },
    ];
    const tip = (sh) => (it, ring) => `<h5>${A.esc(it.label)}</h5><div class="meta">${A.esc(ring.name)}</div><div>${pct(it.value)} of trips · ${A.fmt((it.value || 0) * sh.total, "compact")} trips</div>`;
    const wrap = A.el("div", { class: "donut-wrap" });
    const fig = (sh, label) => A.el("figure", { class: "donut-fig" }, [donutSvg(rings(sh), size, [label, A.fmt(sh.total, "compact") + " trips"], tip(sh)), A.el("figcaption", { text: label })]);
    wrap.append(fig(S, ctx.scenLabel));
    if (Rf) wrap.append(fig(Rf, ctx.refLabel));
    wrap.append(A.el("div", { class: "donut-legends" }, [
      legendBlock("General mode (inner ring)", gen, S.general, Rf && Rf.general),
      legendBlock("Mode (outer ring)", det, S.detail, Rf && Rf.detail),
    ]));
    p.body.append(wrap);
    if (Rf) p.foot.append(A.el("span", { text: `Changes are in percentage points of trips, ${ctx.scenLabel} minus ${ctx.refLabel}.` }));
  };
})(window.ABMD || (window.ABMD = {}));
