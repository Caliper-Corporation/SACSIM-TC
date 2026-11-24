/* Chart renderers (Observable Plot). Each takes compared rows plus a context and
   returns a DOM node. Modes: scenario | reference | delta | pct. */
(function (A) {
  "use strict";
  const C = () => A.colors();

  function baseStyle() {
    return { fontFamily: A.css("--font"), fontSize: "12px", color: A.css("--ink-2"), overflow: "visible" };
  }

  /** Attach the shared HTML tooltip to marks rendered with ariaLabel = name. */
  function bindTips(svg, name, data, html) {
    const g = svg.querySelector(`g[aria-label="${name}"], g[data-mark="${name}"]`);
    if (!g) return;
    for (const node of g.children) {
      const i = node.__data__;
      if (i == null || !data[i]) continue;
      node.style.cursor = "default";
      node.addEventListener("mousemove", (e) => A.showTip(html(data[i]), e.clientX, e.clientY));
      node.addEventListener("mouseleave", A.hideTip);
    }
  }

  function modeLabel(ctx) {
    return { scenario: ctx.scenLabel, reference: ctx.refLabel, delta: "Change (Δ)", pct: "Percent change (%Δ)" }[ctx.mode];
  }

  function legendScenRef(ctx, extra) {
    const c = C();
    const box = A.el("div", { class: "legend" });
    const item = (cls, col, text) => A.el("span", null, [A.el("i", { class: "sw " + cls, style: `background:${col}` }), text]);
    if (ctx.mode === "scenario" || ctx.mode === "reference") {
      const main = ctx.mode === "scenario";
      box.append(item("", main ? c.scen : c.ref, main ? ctx.scenLabel : ctx.refLabel));
      if (ctx.hasRef && ctx.ghost !== false) box.append(item("tick", main ? c.ink : c.scen, (main ? ctx.refLabel : ctx.scenLabel) + " (marker)"));
    } else {
      box.append(item("", c.pos, "Higher than " + ctx.refLabel));
      box.append(item("", c.neg, "Lower than " + ctx.refLabel));
    }
    if (extra) box.append(extra);
    return box;
  }

  function hatchChip(text) {
    return A.el("span", { class: "chip-hatch" }, [A.el("i"), text || "Small sample"]);
  }

  // ------------------------------------------------------------------ bar (horizontal)
  A.chartBar = function (rows, spec, ctx) {
    const c = C();
    const kind = spec.format;
    const mode = ctx.mode;
    const label = (r) => ctx.label(spec.y, r.keys[spec.y]);
    let data = rows.map((r) => Object.assign({}, r, { _label: label(r), _v: A.valueIn(r, mode), _low: A.lowIn(r, mode) }));
    if (mode === "scenario") data = data.filter((r) => r.status !== "ref_only");
    if (mode === "reference") data = data.filter((r) => r.status !== "scen_only");
    data = ctx.order(spec.y, data, spec.sort, (r) => (mode === "reference" ? r.ref : r.scen));
    if (spec.limit) data = data.slice(0, spec.limit);
    const domain = data.map((r) => r._label);
    const height = Math.max(80, domain.length * (spec.barStep || 24) + 36);
    const isDelta = mode === "delta" || mode === "pct";
    const marks = [];
    const tickFmt = (v) => (mode === "pct" ? A.fmtPct(v) : isDelta ? A.fmtDelta(v, kind) : A.fmt(v, kind === "share" ? "share" : kind === "int" ? "compact" : kind));
    let x;
    if (isDelta) {
      const b = A.symBound(data.map((r) => r._v));
      x = { domain: [-b, b], tickFormat: tickFmt, ticks: 5, grid: true, label: null };
      marks.push(Plot.barX(data.filter((r) => r._v != null), {
        x: "_v", y: "_label", fill: (r) => (r._v >= 0 ? c.pos : c.neg), insetTop: 3, insetBottom: 3, rx: 2, ariaLabel: "main",
      }));
      marks.push(Plot.barX(data.filter((r) => r._v != null && r._low), { x: "_v", y: "_label", insetTop: 3, insetBottom: 3, fill: "#000", ariaLabel: "low", className: "lowN" }));
      marks.push(Plot.text(data.filter((r) => r._v == null), { x: 0, y: "_label", text: (r) => (r.status === "both" ? "n/a" : r.status === "scen_only" ? "new" : "removed"), dx: 6, textAnchor: "start", fill: c.muted }));
      marks.push(Plot.ruleX([0], { stroke: c.ink, strokeOpacity: 0.6 }));
    } else {
      const max = d3.max(data, (r) => Math.max(r.scen || 0, ctx.hasRef ? r.ref || 0 : 0)) || 1;
      x = { domain: [0, max * 1.04], tickFormat: tickFmt, ticks: 5, grid: true, label: null, nice: true };
      const col = mode === "scenario" ? c.scen : c.ref;
      marks.push(Plot.barX(data, { x: "_v", y: "_label", fill: col, insetTop: 3, insetBottom: 3, rx: 2, ariaLabel: "main" }));
      marks.push(Plot.barX(data.filter((r) => r._low), { x: "_v", y: "_label", insetTop: 3, insetBottom: 3, fill: "#000", ariaLabel: "low", className: "lowN" }));
      if (ctx.hasRef) {
        const other = mode === "scenario" ? "ref" : "scen";
        marks.push(Plot.tickX(data.filter((r) => r[other] != null), { x: other, y: "_label", stroke: mode === "scenario" ? c.ink : c.scen, strokeWidth: 2, insetTop: 1, insetBottom: 1 }));
      }
      marks.push(Plot.ruleX([0], { stroke: c.axis }));
    }
    const plot = Plot.plot({
      width: ctx.width, height, marginLeft: spec.marginLeft || 150, marginRight: 24, marginTop: 4, marginBottom: 28,
      style: baseStyle(),
      x, y: { domain, label: null, tickSize: 0 },
      marks,
    });
    plot.classList.add("plot");
    bindTips(plot, "main", data.filter((r) => r._v != null), (r) => `<h5>${A.esc(r._label)}</h5>${A.tipRows(r, kind, ctx)}`);
    const wrap = A.el("div");
    const hasLow = data.some((r) => r._low);
    wrap.append(legendScenRef(ctx, hasLow ? hatchChip() : null), plot);
    return wrap;
  };

  // ------------------------------------------------------------------ line (quantitative x)
  /** Bin widths: from the manifest's bin edges when the table has them, else a constant step.
   *  The open-ended last bin (edge >= 1e8) takes the previous bin's width. */
  function binWidths(data, spec) {
    const edges = spec.edges;
    for (let i = 0; i < data.length; i++) {
      const x = data[i]._x;
      let w = spec.xStep || 1;
      if (edges) {
        const k = edges.findIndex((e) => Math.abs(e - x) < 1e-9);
        if (k >= 0 && k + 1 < edges.length) {
          w = edges[k + 1] - x;
          if (edges[k + 1] >= 1e8) { w = k > 0 ? x - edges[k - 1] : 1; data[i]._open = true; } // open top bin, e.g. "50+"
        }
      } else if (i + 1 < data.length && !spec.xStep) w = data[i + 1]._x - x;
      data[i]._w = w;
    }
  }

  /** Colors for the categories of a segment (mode, purpose, person type), consistent across views. */
  const MODE_COLORS = { drive_alone: "#2c5785", shared_2: "#4f86c0", shared_3p: "#86b0dc", tnc: "#d27aa1", walk_transit: "#c47d1a",
    drive_transit: "#efb766", walk: "#2f7d6f", bike: "#6bbba7", school_bus: "#a9a28a", other: "#c4c8c9" };
  A.segmentColor = function (dim, value, i) {
    if (/mode$/.test(dim) && MODE_COLORS[value]) return MODE_COLORS[value];
    if (/purpose/.test(dim) && A.TIME_USE) { const c = A.TIME_USE.ACTIVITY.find((a) => a.id === value); if (c) return c.color; }
    return d3.schemeTableau10[i % 10];
  };

  /** A distribution split by a segment (spec.stackDim): stacked areas of each category for the
   *  scenario or reference; lines of each category's change in Δ / %Δ. Smooth when spec.smooth. */
  A.chartStackedLine = function (rows, spec, ctx) {
    const c = C();
    const mode = ctx.mode, isDelta = mode === "delta" || mode === "pct";
    const dim = spec.stackDim;
    let xs = [...new Set(rows.map((r) => +r.keys[spec.x] * (spec.xScale || 1)))].sort((a, b) => a - b).map((x) => ({ _x: x }));
    binWidths(xs, spec);
    if (spec.xMax != null) xs = xs.filter((r) => r._x < spec.xMax);
    if (spec.density) xs = xs.filter((r) => !r._open);
    const wOf = new Map(xs.map((r) => [r._x, r._w]));
    let cats = ctx.domain(dim, rows.map((r) => r.keys[dim]));
    // a view's own category order (spec.stackOrder {dim: [codes]}); unlisted ones follow
    const so = spec.stackOrder && spec.stackOrder[dim];
    if (so) cats = cats.slice().sort((a, b) => (so.indexOf(String(a)) < 0 ? 999 : so.indexOf(String(a))) - (so.indexOf(String(b)) < 0 ? 999 : so.indexOf(String(b))));
    const colorOf = new Map(cats.map((v, i) => [String(v), A.segmentColor(dim, v, i)]));
    const data = [];
    for (const r of rows) {
      const x = +r.keys[spec.x] * (spec.xScale || 1);
      if (!wOf.has(x)) continue;
      const w = wOf.get(x), k = spec.density ? 1 / w : 1;
      const v = A.valueIn(r, mode);
      data.push({ x, m: spec.smooth ? x + w / 2 : x, w, cat: String(r.keys[dim]), label: ctx.label(dim, r.keys[dim]),
        v: v == null ? 0 : mode === "pct" ? v : v * k, raw: r });
    }
    // every category at every x, so the stack has no holes
    const have = new Set(data.map((d) => d.x + "" + d.cat));
    for (const xr of xs) for (const cat of cats) if (!have.has(xr._x + "" + cat))
      data.push({ x: xr._x, m: spec.smooth ? xr._x + xr._w / 2 : xr._x, w: xr._w, cat: String(cat), label: ctx.label(dim, cat), v: 0 });
    data.sort((a, b) => a.x - b.x);
    const curve = spec.smooth ? "monotone-x" : "step-after";
    const color = { domain: cats.map(String), range: cats.map((v) => colorOf.get(String(v))) };
    const xFormat = spec.xFormat === "clock" ? (m) => clock(m) : (v) => A.fmt(v, v < 10 && v % 1 ? "dec1" : "int");
    const marks = [];
    let y;
    if (isDelta) {
      const b = A.symBound(data.map((d) => d.v));
      y = { domain: [-b, b], grid: true, label: null, ticks: 5, tickFormat: (v) => (mode === "pct" ? A.fmtPct(v) : A.fmtDelta(v, "compact")) };
      marks.push(Plot.ruleY([0], { stroke: c.ink, strokeOpacity: 0.6 }));
      marks.push(Plot.line(data, { x: "m", y: "v", stroke: "cat", strokeWidth: 1.8, curve: spec.smooth ? "monotone-x" : "step-after" }));
    } else {
      y = { grid: true, label: null, ticks: 5, nice: true, tickFormat: (v) => A.fmt(v, "compact") };
      // a step chart's last bin needs its right edge
      const pts = spec.smooth ? data : data.concat(cats.map((cat) => { const L = xs[xs.length - 1]; const d = data.filter((q) => q.cat === String(cat) && q.x === L._x)[0]; return Object.assign({}, d, { m: L._x + L._w }); }));
      marks.push(Plot.areaY(pts, { x: "m", y: "v", fill: "cat", order: cats.map(String), curve, fillOpacity: 0.85 }));
      marks.push(Plot.ruleY([0], { stroke: c.axis }));
    }
    const last = xs[xs.length - 1];
    const plot = Plot.plot({
      width: ctx.width, height: spec.height || 280, marginLeft: 56, marginRight: 16, marginTop: 8, marginBottom: 30,
      style: baseStyle(), color,
      x: { domain: [xs.length ? xs[0]._x : 0, last ? last._x + last._w : 1], tickFormat: xFormat, ticks: spec.xFormat === "clock" ? d3.range(0, 1441, 180) : spec.xTicks || 8, label: spec.xLabel || null },
      y,
      marks: marks.concat([Plot.tip(data, Plot.pointer(isDelta ? { x: "m", y: "v", title: (d) => `${d.label}: ${mode === "pct" ? A.fmtPct(d.v) : A.fmtDelta(d.v, "compact")}` }
        : Plot.stackY({ x: "m", y: "v", fill: "cat", order: cats.map(String), title: (d) => `${xFormat(d.x)}  ${d.label}: ${A.fmt(d.v, "compact")}` })))]),
    });
    plot.classList.add("plot");
    const wrap = A.el("div");
    const lg = A.el("div", { class: "legend" }, cats.map((v) => A.el("span", null, [A.el("i", { class: "sw", style: `background:${colorOf.get(String(v))}` }), ctx.label(dim, v)])));
    wrap.append(lg, plot);
    if (isDelta) wrap.append(A.el("div", { class: "view-sub", text: `Lines: each category's change from ${ctx.refLabel}.` }));
    return wrap;
  };

  A.chartLine = function (rows, spec, ctx) {
    const c = C();
    const kind = spec.format;
    const mode = ctx.mode;
    let data = rows.map((r) => Object.assign({}, r, { _x: +r.keys[spec.x] * (spec.xScale || 1) })).sort((a, b) => a._x - b._x);
    binWidths(data, spec);
    if (spec.xMax != null) data = data.filter((r) => r._x < spec.xMax);
    if (spec.density) data = data.filter((r) => !r._open); // an open bin has no width, so no density
    if (spec.density) {
      // per unit of x, so uneven bins read correctly
      for (const r of data) for (const k of ["scen", "ref", "delta"]) if (r[k] != null) r[k] = r[k] / r._w;
    }
    for (const r of data) r._v = A.valueIn(r, mode);
    const xFormat = spec.xFormat === "clock" ? (m) => clock(m) : spec.xFormat === "miles" || spec.xFormat === "minutes" ? (m) => A.fmt(m, m < 10 && m % 1 ? "dec1" : "int") : (v) => v;
    const isDelta = mode === "delta" || mode === "pct";
    const marks = [];
    let y;
    const vkind = spec.density ? (kind === "int" ? "dec1" : kind) : kind;
    if (isDelta) {
      const b = A.symBound(data.map((r) => r._v));
      const tk = kind === "int" ? (b >= 100 ? "compact" : "dec1") : kind;
      y = { domain: [-b, b], grid: true, label: null, ticks: 5, tickFormat: (v) => (mode === "pct" ? A.fmtPct(v) : A.fmtDelta(v, tk)) };
      const d = data.filter((r) => r._v != null);
      if (spec.smooth) {
        // smooth change curve through bin midpoints, shaded above / below zero
        const m = d.map((r) => Object.assign({}, r, { _m: r._x + r._w / 2 }));
        marks.push(Plot.areaY(m, { x: "_m", y: (r) => Math.max(r._v, 0), fill: c.pos, fillOpacity: 0.35, curve: "monotone-x" }));
        marks.push(Plot.areaY(m, { x: "_m", y: (r) => Math.min(r._v, 0), fill: c.neg, fillOpacity: 0.35, curve: "monotone-x" }));
        marks.push(Plot.line(m, { x: "_m", y: "_v", stroke: c.ink, strokeWidth: 1.5, curve: "monotone-x" }));
      } else {
        marks.push(Plot.rectY(d, { x1: "_x", x2: (r) => r._x + r._w, y: "_v", fill: (r) => (r._v >= 0 ? c.pos : c.neg), insetLeft: 0.5, insetRight: 0.5, ariaLabel: "main" }));
        marks.push(Plot.rectY(d.filter((r) => r.lowN), { x1: "_x", x2: (r) => r._x + r._w, y: "_v", insetLeft: 0.5, insetRight: 0.5, fill: "#000", className: "lowN" }));
      }
      marks.push(Plot.ruleY([0], { stroke: c.ink, strokeOpacity: 0.6 }));
    } else {
      const max = d3.max(data, (r) => Math.max(r.scen || 0, ctx.hasRef ? r.ref || 0 : 0)) || 1;
      const tk = kind === "int" ? (max >= 100 ? "compact" : "dec1") : kind;
      y = { domain: [0, max * 1.05], grid: true, label: spec.yLabel || null, ticks: 5, nice: true, tickFormat: (v) => A.fmt(v, tk) };
      const main = mode === "scenario" ? "scen" : "ref";
      const other = main === "scen" ? "ref" : "scen";
      // step lines through bin starts, closed at the last bin's right edge
      const stepPts = (k) => {
        const d = data.filter((r) => r[k] != null);
        if (!d.length) return d;
        const last = d[d.length - 1];
        return d.concat([Object.assign({}, last, { _x: last._x + last._w })]);
      };
      // smooth: a monotone curve through each bin's midpoint (no overshoot below zero);
      // otherwise step lines through bin starts
      const midPts = (k) => data.filter((r) => r[k] != null).map((r) => Object.assign({}, r, { _m: r._x + r._w / 2 }));
      const pts = spec.smooth ? midPts : stepPts, xk = spec.smooth ? "_m" : "_x", curve = spec.smooth ? "monotone-x" : "step-after";
      if (ctx.hasRef) marks.push(Plot.line(pts(other), { x: xk, y: other, stroke: other === "scen" ? c.scen : c.ref, strokeWidth: 1.5, strokeOpacity: 0.6, curve }));
      if (spec.area !== false) marks.push(Plot.areaY(pts(main), { x: xk, y: main, fill: main === "scen" ? c.scen : c.ref, fillOpacity: 0.1, curve }));
      marks.push(Plot.line(pts(main), { x: xk, y: main, stroke: main === "scen" ? c.scen : c.ref, strokeWidth: 2, curve }));
      marks.push(Plot.ruleY([0], { stroke: c.axis }));
    }
    const last = data[data.length - 1];
    const xDomain = [d3.min(data, (r) => r._x), last ? last._x + last._w : 1];
    const plot = Plot.plot({
      width: ctx.width, height: spec.height || 260, marginLeft: 56, marginRight: 16, marginTop: 8, marginBottom: 30,
      style: baseStyle(),
      x: { domain: xDomain, tickFormat: xFormat, ticks: spec.xFormat === "clock" ? d3.range(0, 1441, 180) : spec.xTicks || 8, label: spec.xLabel || null, type: spec.xLog ? "symlog" : "linear" },
      y,
      marks,
    });
    plot.classList.add("plot");
    const unit = spec.xFormat === "miles" ? " mi" : spec.xFormat === "minutes" ? " min" : "";
    const binLabel = (r) => (spec.xFormat === "clock" ? clock(r._x) + "–" + clock(r._x + r._w) : r._open ? `${xFormat(r._x)}+${unit}` : `${xFormat(r._x)}–${xFormat(r._x + r._w)}${unit}`);
    crosshair(plot, data, (r) => `<h5>${A.esc(binLabel(r))}</h5>${A.tipRows(r, vkind, ctx)}${spec.density ? '<div class="warn">Per mile of trip length</div>' : ""}`);
    const wrap = A.el("div");
    const legend = A.el("div", { class: "legend" });
    const item = (cls, col, text) => A.el("span", null, [A.el("i", { class: "sw " + cls, style: `background:${col}` }), text]);
    if (isDelta) { legend.append(item("", c.pos, "Higher than " + ctx.refLabel), item("", c.neg, "Lower than " + ctx.refLabel)); if (data.some((r) => r.lowN)) legend.append(hatchChip()); }
    else {
      legend.append(item("line", mode === "scenario" ? c.scen : c.ref, mode === "scenario" ? ctx.scenLabel : ctx.refLabel));
      if (ctx.hasRef) legend.append(item("line", mode === "scenario" ? c.ref : c.scen, (mode === "scenario" ? ctx.refLabel : ctx.scenLabel)));
    }
    wrap.append(legend, plot);
    return wrap;
  };

  function clock(min) {
    const m = ((min % 1440) + 1440) % 1440;
    const h = Math.floor(m / 60), mm = m % 60;
    const h12 = h % 12 === 0 ? 12 : h % 12;
    return h12 + (mm ? ":" + String(mm).padStart(2, "0") : "") + (h < 12 ? " AM" : " PM");
  }
  A.clock = clock;

  /** Vertical crosshair + nearest-bin tooltip for line charts. */
  function crosshair(plot, data, html) {
    const xs = plot.scale("x");
    if (!xs || !xs.invert) return;
    const svg = plot.tagName === "svg" ? plot : plot.querySelector("svg");
    const ns = "http://www.w3.org/2000/svg";
    const line = document.createElementNS(ns, "line");
    line.setAttribute("stroke", A.css("--ink"));
    line.setAttribute("stroke-opacity", ".35");
    line.setAttribute("y1", 8);
    line.setAttribute("y2", +svg.getAttribute("height") - 30);
    line.style.display = "none";
    svg.append(line);
    svg.addEventListener("mousemove", (e) => {
      const rect = svg.getBoundingClientRect();
      const xv = xs.invert(e.clientX - rect.left);
      let best = null;
      for (const r of data) if (xv >= r._x && xv < r._x + r._w) best = r;
      if (!best) { line.style.display = "none"; A.hideTip(); return; }
      const cx = xs.apply(best._x + best._w / 2);
      line.setAttribute("x1", cx); line.setAttribute("x2", cx);
      line.style.display = "";
      A.showTip(html(best), e.clientX, e.clientY);
    });
    svg.addEventListener("mouseleave", () => { line.style.display = "none"; A.hideTip(); });
  }

  // ------------------------------------------------------------------ heatmap (two dims)
  A.chartHeatmap = function (rows, spec, ctx) {
    const c = C();
    const kind = spec.format;
    const mode = ctx.mode;
    const isDelta = mode === "delta" || mode === "pct";
    const data = rows.map((r) => Object.assign({}, r, {
      _x: ctx.label(spec.x, r.keys[spec.x]), _y: ctx.label(spec.y, r.keys[spec.y]),
      _v: A.valueIn(r, mode), _low: A.lowIn(r, mode),
    })).filter((r) => (mode === "scenario" ? r.status !== "ref_only" : mode === "reference" ? r.status !== "scen_only" : true));
    const xDomain = ctx.domain(spec.x, rows.map((r) => r.keys[spec.x])).map((v) => ctx.label(spec.x, v));
    const yDomain = ctx.domain(spec.y, rows.map((r) => r.keys[spec.y])).map((v) => ctx.label(spec.y, v));
    let fill, colorOpt;
    if (isDelta) {
      const b = A.symBound(data.map((r) => r._v));
      fill = (r) => (r._v == null ? "#f6f6f4" : A.divColor(r._v / b));
      colorOpt = { b };
    } else {
      const max = d3.max(rows, (r) => Math.max(r.scen || 0, ctx.hasRef ? r.ref || 0 : 0)) || 1;
      fill = (r) => (r._v == null ? "#f6f6f4" : A.seqColor(Math.sqrt(r._v / max)));
      colorOpt = { max };
    }
    const cellH = spec.cellHeight || 26;
    const height = yDomain.length * cellH + 70 + (spec.xTitle ? 18 : 0);
    const showText = spec.cellText !== false && xDomain.length * yDomain.length <= 160;
    const tf = (r) => (r._v == null ? "" : mode === "pct" ? A.fmtPct(r._v) : isDelta ? A.fmtDelta(r._v, kind) : A.fmt(r._v, kind === "int" ? "compact" : kind));
    const marks = [
      Plot.cell(data, { x: "_x", y: "_y", fill, inset: 1, rx: 2, ariaLabel: "main" }),
      Plot.cell(data.filter((r) => r._low), { x: "_x", y: "_y", inset: 1, fill: "#000", className: "lowN" }),
    ];
    if (showText) {
      marks.push(Plot.text(data, {
        x: "_x", y: "_y", text: tf, fontSize: 11,
        fill: (r) => (isDelta ? (Math.abs(r._v || 0) / colorOpt.b > 0.6 ? "#fff" : c.ink) : (r._v || 0) / colorOpt.max > 0.3 ? "#fff" : c.ink),
      }));
    }
    const plot = Plot.plot({
      width: ctx.width, height, marginLeft: spec.marginLeft || 130, marginBottom: 8, marginTop: spec.xTitle ? 74 : 56, marginRight: 8,
      style: baseStyle(), padding: 0,
      // axis titles name the two dimensions, e.g. "Work county →" across, "Home county ↓" down
      x: { domain: xDomain, axis: "top", label: spec.xTitle || null, labelAnchor: "left", labelOffset: 48, tickRotate: xDomain.length > 6 ? -35 : 0, tickSize: 0 },
      y: { domain: yDomain, label: spec.yTitle || null, labelAnchor: "top", tickSize: 0 },
      marks,
    });
    plot.classList.add("plot");
    const tipHead = (r) => (spec.xTitle && spec.yTitle
      ? `<h5>${A.esc(spec.yTitle.replace(/\s*[↓→]$/, ""))}: ${A.esc(r._y)}<br>${A.esc(spec.xTitle.replace(/\s*[↓→]$/, ""))}: ${A.esc(r._x)}</h5>`
      : `<h5>${A.esc(r._y)} · ${A.esc(r._x)}</h5>`);
    bindTips(plot, "main", data, (r) => tipHead(r) + A.tipRows(r, kind, ctx));
    const wrap = A.el("div");
    const lg = A.el("div", { class: "legend" });
    if (isDelta) {
      const lo = mode === "pct" ? A.fmtPct(-colorOpt.b) : A.fmtDelta(-colorOpt.b, kind);
      const hi = mode === "pct" ? A.fmtPct(colorOpt.b) : A.fmtDelta(colorOpt.b, kind);
      lg.append(A.el("span", null, [lo, A.el("i", { class: "ramp", style: `background:linear-gradient(90deg,${A.DIV.join(",")})` }), hi]));
    } else {
      lg.append(A.el("span", null, [modeLabel(ctx) + ": 0", A.el("i", { class: "ramp", style: `background:linear-gradient(90deg,${A.SEQ.join(",")})` }), A.fmt(colorOpt.max, kind === "int" ? "compact" : kind)]));
    }
    if (data.some((r) => r._low)) lg.append(hatchChip());
    wrap.append(lg, A.el("div", { class: "chart-scroll", tabindex: "0", role: "region", "aria-label": "Matrix (scrolls sideways on narrow screens)" }, plot));
    return wrap;
  };

  // ------------------------------------------------------------------ count validation scatter
  A.chartValidation = function (pts, spec, ctx) {
    const c = C();
    const max = d3.max(pts, (p) => Math.max(p.obs, p.model)) || 1;
    const cats = [...new Set(pts.map((p) => p.group))];
    const pal = [c.scen, "#eb6834", "#1baf7a"];
    const color = (g) => pal[cats.indexOf(g) % pal.length];
    const plot = Plot.plot({
      width: ctx.width, height: Math.min(420, ctx.width * 0.8), marginLeft: 60, marginBottom: 40, marginTop: 10,
      style: baseStyle(),
      x: { domain: [0, max * 1.05], label: spec.xLabel || "Observed", tickFormat: (v) => A.fmt(v, "compact"), grid: true },
      y: { domain: [0, max * 1.05], label: spec.yLabel || "Modeled", tickFormat: (v) => A.fmt(v, "compact"), grid: true },
      marks: [
        Plot.line([[0, 0], [max * 1.05, max * 1.05]], { stroke: c.ink, strokeOpacity: 0.5 }),
        Plot.dot(pts, { x: "obs", y: "model", r: 3.5, fill: (p) => color(p.group), fillOpacity: 0.75, stroke: "#fff", strokeWidth: 1, ariaLabel: "main" }),
      ],
    });
    plot.classList.add("plot");
    bindTips(plot, "main", pts, (p) => `<h5>${A.esc(p.label)}</h5><div class="meta">${A.esc(p.group)}</div><table>
      <tr><td class="k">Observed</td><td>${A.fmt(p.obs)}</td></tr><tr><td class="k">Modeled</td><td>${A.fmt(p.model)}</td></tr>
      <tr><td class="k">Difference</td><td>${A.fmtPct((p.model - p.obs) / p.obs)}</td></tr></table>`);
    const lg = A.el("div", { class: "legend" });
    for (const g of cats) lg.append(A.el("span", null, [A.el("i", { class: "sw", style: `background:${color(g)};border-radius:50%` }), g]));
    lg.append(A.el("span", null, [A.el("i", { class: "sw line", style: `background:${c.ink};opacity:.5` }), "Modeled = observed"]));
    const wrap = A.el("div");
    wrap.append(lg, plot);
    return wrap;
  };

  // ------------------------------------------------------------------ convergence
  A.chartConvergence = function (rows, spec, ctx, highlight) {
    const c = C();
    const groups = d3.group(rows, (r) => r.period);
    const marks = [Plot.ruleY([spec.target || 1e-4], { stroke: c.ink, strokeOpacity: 0.5 })];
    const per = [...groups.keys()];
    for (const p of per) {
      const d = groups.get(p);
      const hi = p === highlight;
      marks.push(Plot.line(d, { x: "iteration", y: "value", stroke: hi ? c.scen : "#b8c1c3", strokeWidth: hi ? 2.2 : 1.2 }));
    }
    const hd = groups.get(highlight) || [];
    marks.push(Plot.dot(hd.slice(-1), { x: "iteration", y: "value", r: 4, fill: c.scen, stroke: "#fff" }));
    marks.push(Plot.text([{ y: spec.target || 1e-4 }], { x: d3.max(rows, (r) => r.iteration), y: "y", text: () => "target " + A.fmt(spec.target || 1e-4, "sci"), textAnchor: "end", dy: -6, fill: c.ink2 }));
    const plot = Plot.plot({
      width: ctx.width, height: 280, marginLeft: 56, marginBottom: 34, marginTop: 10,
      style: baseStyle(),
      x: { label: "Iteration", grid: false },
      y: { type: "log", label: null, grid: true, tickFormat: (v) => A.fmt(v, "sci"), ticks: decades(rows.map((r) => r.value).concat([spec.target || 1e-4])) },
      marks,
    });
    plot.classList.add("plot");
    return plot;
  };

  /** Powers of ten spanning the values, for a quiet log axis. */
  function decades(values) {
    const v = values.filter((x) => x > 0);
    const lo = Math.floor(Math.log10(d3.min(v))), hi = Math.ceil(Math.log10(d3.max(v)));
    return d3.range(lo, hi + 1).map((e) => Math.pow(10, e));
  }

  // ------------------------------------------------------------------ run steps (gantt)
  A.chartSteps = function (steps, ctx, refSteps) {
    const c = C();
    const data = steps.map((s, i) => Object.assign({ i }, s));
    const marks = [Plot.barX(data, { x1: "start_min", x2: "end_min", y: "step", fill: c.scen, insetTop: 4, insetBottom: 4, rx: 2, ariaLabel: "main" })];
    if (refSteps) {
      const byStep = new Map(refSteps.map((s) => [s.step, s]));
      const rd = data.map((s) => byStep.get(s.step)).filter(Boolean);
      marks.push(Plot.tickX(rd, { x: "end_min", y: "step", stroke: c.ink, strokeWidth: 2, insetTop: 2, insetBottom: 2 }));
    }
    const plot = Plot.plot({
      width: ctx.width, height: data.length * 24 + 40, marginLeft: 220, marginBottom: 30, marginTop: 4,
      style: baseStyle(),
      x: { label: "Minutes from start", grid: true },
      y: { domain: data.map((d) => d.step), label: null, tickSize: 0 },
      marks,
    });
    plot.classList.add("plot");
    const refBy = refSteps ? new Map(refSteps.map((s) => [s.step, s])) : null;
    bindTips(plot, "main", data, (s) => {
      const r = refBy && refBy.get(s.step);
      return `<h5>${A.esc(s.step)}</h5><table><tr><td class="k">${A.esc(ctx.scenLabel)}</td><td>${A.fmt(s.minutes, "minutes")}</td></tr>${r ? `<tr><td class="k">${A.esc(ctx.refLabel)}</td><td>${A.fmt(r.minutes, "minutes")}</td></tr>` : ""}</table>`;
    });
    return plot;
  };
})(window.ABMD);
