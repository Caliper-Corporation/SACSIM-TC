/* VMT components and change (VMT tab): one view, type "vmt_change".
   - Table (always): daily VMT split into commercial, non-resident and resident VMT, and resident
     VMT into its factors, for the scenario and, when a model reference is picked, the reference,
     the change, the % change and each row's effect on VMT.
   - Chart (only with a reference): a waterfall from the reference's daily VMT to the scenario's
     through the commercial and non-resident changes and the leaf resident factors.
   Data: vmt_by_source_period (demand handed to assignment, period "day"; sources abm / cv /
   external / airport) and vmt_resident_factors (DaySim: residents, person trips, person miles,
   auto person miles).
   The resident identities, exact by construction (miles-based shares):
     resident VMT    = population x VMT per capita
     VMT per capita  = PMT per capita x auto mode share / auto occupancy
     PMT per capita  = trip length x trip rate
   with auto mode share = auto person miles / person miles and auto occupancy = auto person miles
   / resident vehicle miles. Effects are the additive log-mean Divisia index (LMDI-I): a factor's
   effect is L(V1, V0) * ln(x1 / x0), L the logarithmic mean of resident VMT, so the effects nest
   (trip length + trip rate = PMT per capita; share + occupancy + PMT = VMT per capita;
   population + VMT per capita = resident VMT) with no residual. */
(function (A) {
  "use strict";

  const GROUPS = [
    { id: "cv", label: "Commercial VMT", short: "Commercial", sources: ["cv"] },
    { id: "ext", label: "Non-Resident VMT", short: "Non-resident", sources: ["external", "airport"] },
    { id: "res", label: "Resident VMT", short: "Residents", sources: ["abm"] },
  ];
  // table rows, in order. level: indent. factor rows carry an id into inputs()
  const ROWS = [
    { id: "total", label: "Total VMT", level: 0, fmt: "int", strong: true },
    { id: "cv", label: "Commercial VMT", level: 0, fmt: "int" },
    { id: "ext", label: "Non-Resident VMT", level: 0, fmt: "int" },
    { id: "res", label: "Resident VMT", level: 0, fmt: "int" },
    { id: "pop", label: "Population", level: 1, fmt: "int", factor: true, leaf: true, short: "Population" },
    { id: "vmtpc", label: "VMT per Capita", level: 1, fmt: "dec2", factor: true },
    { id: "share", label: "Auto Mode Share", level: 2, fmt: "share", factor: true, leaf: true, short: "Auto share",
      help: "Share of residents' person miles traveled by car (drive alone, shared ride, TNC)." },
    { id: "occ", label: "Auto Occupancy", level: 2, fmt: "dec2", factor: true, leaf: true, inverse: true, short: "Occupancy",
      help: "Auto person miles per vehicle mile. Higher occupancy means fewer vehicle miles." },
    { id: "pmtpc", label: "PMT per Capita", level: 2, fmt: "dec2", factor: true },
    { id: "len", label: "Trip Length (miles)", level: 3, fmt: "dec2", factor: true, leaf: true, short: "Trip length",
      help: "Person miles per person trip, all modes." },
    { id: "rate", label: "Trip Rate (per person)", level: 3, fmt: "dec2", factor: true, leaf: true, short: "Trip rate",
      help: "Person trips per resident per day, all modes." },
  ];

  /** Logarithmic mean; L(a, a) = a. */
  function logMean(a, b) {
    if (!(a > 0) || !(b > 0)) return null;
    return Math.abs(a - b) < 1e-9 * Math.max(a, b) ? a : (a - b) / (Math.log(a) - Math.log(b));
  }

  /** Daily VMT by group and the resident factors for one package, or null. */
  function inputs(pkg, spec) {
    const src = pkg && pkg.tables[spec.sources.vmt], fac = pkg && pkg.tables[spec.sources.factors];
    if (!src || !fac || !fac.rows.length) return null;
    const bySource = new Map();
    for (const r of src.rows) if (String(r.period) === "day") bySource.set(String(r.source), r.vmt || 0);
    const v = {};
    for (const g of GROUPS) v[g.id] = d3.sum(g.sources, (s) => bySource.get(s) || 0);
    v.total = d3.sum(GROUPS, (g) => v[g.id]);
    const f = fac.rows[0];
    if (!(v.res > 0) || !(f.residents > 0) || !(f.person_trips > 0) || !(f.person_miles > 0) || !(f.auto_person_miles > 0)) return null;
    v.pop = f.residents;
    v.vmtpc = v.res / f.residents;
    v.share = f.auto_person_miles / f.person_miles;
    v.occ = f.auto_person_miles / v.res;
    v.pmtpc = f.person_miles / f.residents;
    v.len = f.person_miles / f.person_trips;
    v.rate = f.person_trips / f.residents;
    return v;
  }

  /** Scenario values, and with a model reference: reference values, changes and effects. */
  function compute(ctx, spec) {
    const S = inputs(ctx.scen, spec);
    if (!S) return null;
    const R = ctx.hasRef && ctx.ref.kind === "model" ? inputs(ctx.ref, spec) : null;
    const L = R ? logMean(S.res, R.res) : null;
    const rows = ROWS.map((row) => {
      const out = Object.assign({}, row, { scen: S[row.id] });
      if (R) {
        out.ref = R[row.id];
        out.delta = out.scen - out.ref;
        out.pct = out.ref ? out.scen / out.ref - 1 : null;
        out.effect = row.factor ? (row.inverse ? -1 : 1) * L * Math.log(out.scen / out.ref) : out.delta;
      }
      return out;
    });
    return { S, R, rows, by: new Map(rows.map((r) => [r.id, r])) };
  }

  /** The view's computed subtitle. Panels keep their titles across redraws (only controls, body
   *  and foot are cleared), so replace the line rather than append another copy. */
  function setSub(p, text) {
    let el = p.titles.querySelector(".view-sub.computed");
    if (!el) { el = A.el("p", { class: "view-sub computed" }); p.titles.append(el); }
    el.textContent = text;
  }

  const signed = (v) => A.fmtDelta(v, "compact");
  /** What a resident factor's effect is: population change is growth; a per-capita change that
   *  adds VMT is induced demand, one that removes VMT suppressed demand. Null for other rows. */
  const kindOf = (r) => (!r.factor || r.effect == null ? null : r.id === "pop" ? "growth" : r.effect >= 0 ? "induced" : "suppressed");

  function table(p, spec, ctx, D) {
    const withRef = !!D.R;
    // VMT Change: the change in daily VMT the row accounts for (its own change for the VMT rows,
    // the LMDI effect for the resident factors); % Change: the row's own change
    const head = ["Daily VMT", ctx.scenLabel].concat(withRef ? [ctx.refLabel, "VMT Change", "% Change", "Effect"] : []);
    const rows = D.rows.map((r) => [[r.label, r.label], [A.fmt(r.scen, r.fmt), +r.scen.toFixed(6)]].concat(withRef ? [
      [A.fmt(r.ref, r.fmt), +r.ref.toFixed(6)],
      [A.fmtDelta(r.effect, "int"), Math.round(r.effect)],
      [A.fmtPct(r.pct), r.pct == null ? "" : +r.pct.toFixed(5)],
      [kindOf(r) || "", kindOf(r) || ""],
    ] : []));
    const tbl = A.dataTable(p, head, rows, { dims: 1, file: "vmt_components", caption: spec.title });
    tbl.classList.add("hier");
    [...tbl.tBodies[0].rows].forEach((tr, i) => {
      tr.classList.add("lvl-" + D.rows[i].level);
      if (D.rows[i].strong) tr.classList.add("strong");
    });
    if (withRef) p.foot.append(A.el("span", { text: "VMT Change: the change in daily VMT each row accounts for. Commercial, non-resident and resident add up to the total change. Within residents the changes nest and add up exactly (log-mean Divisia index): population + VMT per capita = resident VMT; auto mode share + auto occupancy + PMT per capita = VMT per capita; trip length + trip rate = PMT per capita. % Change is the row's own change. Effect: population change is growth; a per-capita change that adds VMT is induced demand, one that removes VMT suppressed demand." }));
  }

  function waterfall(p, spec, ctx, D) {
    const c = A.colors();
    const g = (id) => D.by.get(id);
    const steps = [{ kind: "total", label: ctx.refLabel + ": total VMT", short: ctx.refLabel, v: g("total").ref, who: "ref" }]
      .concat(["cv", "ext"].map((id) => ({ kind: "delta", label: g(id).label, short: GROUPS.find((x) => x.id === id).short, v: g(id).effect })))
      .concat(D.rows.filter((r) => r.leaf).map((r) => ({ kind: "delta", label: "Resident VMT: " + r.label.toLowerCase(), short: r.short, v: r.effect, factor: r })))
      .concat([{ kind: "total", label: ctx.scenLabel + ": total VMT", short: ctx.scenLabel, v: g("total").scen, who: "scen" }]);
    const W = Math.max(320, p.body.clientWidth || 900), H = 330, mL = 64, mR = 12, mT = 26, mB = 92;
    const x = d3.scaleBand(steps.map((_, i) => i), [mL, W - mR]).paddingInner(0.28).paddingOuter(0.1);
    let run = 0;
    for (const s of steps) {
      if (s.kind === "total") { s.y0 = 0; s.y1 = s.v; run = s.v; } else { s.y0 = run; s.y1 = run + s.v; run = s.y1; }
    }
    const lo = d3.min(steps, (s) => (s.kind === "total" ? s.v : Math.min(s.y0, s.y1))), hi = d3.max(steps, (s) => Math.max(s.y0, s.y1));
    // the totals dwarf the steps, so the axis starts near the smallest running value (stated below)
    const floor = Math.max(0, lo - (hi - lo) * 0.6);
    const y = d3.scaleLinear([floor, hi + (hi - lo) * 0.12], [H - mB, mT]).nice();
    const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart").attr("role", "img")
      .attr("aria-label", `Waterfall of daily VMT from ${ctx.refLabel} to ${ctx.scenLabel}; the Table view has the same values.`);
    svg.append("g").selectAll("line").data(y.ticks(5)).join("line").attr("x1", mL).attr("x2", W - mR).attr("y1", y).attr("y2", y).attr("stroke", c.hair);
    svg.append("g").attr("transform", `translate(${mL},0)`).attr("class", "axis").call(d3.axisLeft(y).ticks(5).tickFormat((v) => A.fmt(v, "compact")))
      .call((a) => a.select(".domain").remove());
    const fill = (s) => (s.kind === "total" ? (s.who === "ref" ? c.ref : c.scen) : s.v >= 0 ? c.pos : c.neg);
    steps.forEach((s, i) => {
      const top = y(Math.max(s.y0, s.y1)), bot = y(s.kind === "total" ? y.domain()[0] : Math.min(s.y0, s.y1));
      const f = s.factor;
      svg.append("rect").attr("x", x(i)).attr("width", x.bandwidth()).attr("y", top).attr("height", Math.max(1, bot - top)).attr("fill", fill(s)).attr("rx", 2)
        .on("mousemove", (ev) => A.showTip(`<h5>${A.esc(s.label)}</h5><div>${s.kind === "total" ? A.fmt(s.v, "int") : signed(s.v)} vehicle miles${f ? ", " + kindOf(f) : ""}</div>${f ? `<div class="meta">${A.esc(f.label)}: ${A.fmt(f.ref, f.fmt)} to ${A.fmt(f.scen, f.fmt)} (${A.fmtPct(f.pct)})</div>${f.help ? `<div class="meta">${A.esc(f.help)}</div>` : ""}` : ""}`, ev.clientX, ev.clientY))
        .on("mouseleave", A.hideTip);
      if (i < steps.length - 1) svg.append("line").attr("x1", x(i) + x.bandwidth()).attr("x2", x(i + 1)).attr("y1", y(s.y1)).attr("y2", y(s.y1)).attr("stroke", c.axis).attr("stroke-dasharray", "2,2");
      svg.append("text").attr("x", x(i) + x.bandwidth() / 2).attr("y", top - 5).attr("text-anchor", "middle").attr("class", "axis-title")
        .text(s.kind === "total" ? A.fmt(s.v, "compact") : signed(s.v));
      // bar label: one line if it fits, else two (split after a hyphen or at a space)
      const room = x.bandwidth() + 18;
      let lines = [s.short];
      if (A.fitText(s.short, room, 11.5) !== s.short) {
        const m = s.short.match(/^(.+?-)(.+)$/) || s.short.match(/^(.+?) (.+)$/);
        if (m) lines = [m[1], m[2]];
      }
      const lab = svg.append("text").attr("x", x(i) + x.bandwidth() / 2).attr("y", H - mB + 14).attr("text-anchor", "middle").attr("class", "axis-title");
      lines.forEach((ln, k) => lab.append("tspan").attr("x", x(i) + x.bandwidth() / 2).attr("dy", k ? "1.15em" : 0).text(A.fitText(ln, room, 11.5)));
    });
    // brackets: VMT per capita (its four leaves) inside resident VMT (population + the four)
    const idx = (id) => steps.findIndex((s) => s.factor && s.factor.id === id);
    const bracket = (i0, i1, yb, text) => {
      svg.append("path").attr("d", `M${x(i0)},${yb - 5}V${yb}H${x(i1) + x.bandwidth()}V${yb - 5}`).attr("fill", "none").attr("stroke", c.axis);
      svg.append("text").attr("x", (x(i0) + x(i1) + x.bandwidth()) / 2).attr("y", yb + 14).attr("text-anchor", "middle").attr("class", "axis-title").text(text);
    };
    bracket(idx("share"), idx("rate"), H - mB + 30, `VMT per capita ${signed(g("vmtpc").effect)}`);
    bracket(idx("pop"), idx("rate"), H - mB + 62, `Resident VMT ${signed(g("res").effect)}`);
    p.body.append(svg.node());
    p.body.append(A.el("div", { class: "legend-row" }, [
      A.el("span", { class: "lg" }, [A.el("i", { style: `background:${c.pos}` }), "Adds VMT"]),
      A.el("span", { class: "lg" }, [A.el("i", { style: `background:${c.neg}` }), "Removes VMT"]),
      A.el("span", { class: "lg" }, [A.el("i", { style: `background:${c.ref}` }), ctx.refLabel + " total"]),
      A.el("span", { class: "lg" }, [A.el("i", { style: `background:${c.scen}` }), ctx.scenLabel + " total"]),
    ]));
    if (floor > 0) p.foot.append(A.el("span", { text: `The vertical axis starts at ${A.fmt(y.domain()[0], "compact")}, not zero, so the changes are visible.` }));
  }

  A.renderVmtChange = function (p, spec, ctx, vstate, rerender) {
    const D = compute(ctx, spec);
    if (!D) {
      setSub(p, "");
      p.body.append(A.el("div", { class: "empty-state", text: "This package lacks the resident VMT factors (rebuild it with this dashboard version)." }));
      return;
    }
    const t = D.by.get("total");
    if (D.R) {
      setSub(p, `Daily vehicle miles, ${ctx.refLabel} to ${ctx.scenLabel}: ${A.fmt(t.ref, "compact")} to ${A.fmt(t.scen, "compact")} (${A.fmtPct(t.pct)}).`);
      const asTable = A.displaySeg(p, vstate, rerender);
      if (asTable) table(p, spec, ctx, D); else waterfall(p, spec, ctx, D);
    } else {
      setSub(p, `Daily vehicle miles, ${ctx.scenLabel}: ${A.fmt(t.scen, "compact")}. Pick a reference scenario to see the change and the waterfall.`);
      table(p, spec, ctx, D);
    }
    p.foot.append(A.el("span", { text: "Vehicle miles from the trip tables handed to assignment (skim distances), all day. Resident = DaySim; commercial = the commercial vehicle model; non-resident = external, through and airport-model trips. Person miles, trips and auto shares are DaySim's. Auto mode share and occupancy are measured on miles: VMT per capita = PMT per capita × auto mode share ÷ auto occupancy." }));
  };

  A.vmtChangeAvailable = (spec, pkg) => !!(pkg && pkg.tables[spec.sources.vmt] && pkg.tables[spec.sources.factors]);
})(window.ABMD);
