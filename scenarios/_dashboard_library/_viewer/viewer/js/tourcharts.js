/* Tour timing and mode-switching views.
   - start_duration: when tours (or their main activity) start against how long they last, as a
     pair: a dot scatter (one dot per N tours, placed within its 30-minute cell) and a smoothed
     density. Δ shows where the scenario has more or fewer tours than the reference.
   - mode_switch_sankey: the mode of each trip on a tour (left) to the mode of the next trip on
     the same tour (right); band widths are trips. Filters by tour purpose, tour mode and person type.
   Both read aggregate tables (30-minute cells, mode pairs), never individual records. */
(function (A) {
  "use strict";

  const BIN = 30;                 // minutes per cell in the producer's tables
  const Y_MAX_H = 18;             // duration axis, hours

  function filterSelect(p, ctx, vstate, rows, dim, label, all, rerender, allowed) {
    let dom = ctx.domain(dim, rows.map((r) => r[dim]).filter((v) => v != null));
    if (allowed) dom = dom.filter((v) => allowed.includes(v));
    const opts = (all ? [{ value: "__all", label: all }] : []).concat(dom.map((v) => ({ value: v, label: ctx.label(dim, v) })));
    if (!opts.some((o) => o.value === vstate.filters[dim])) vstate.filters[dim] = opts[0] ? opts[0].value : "__all";
    p.ctrls.append(A.select(opts, vstate.filters[dim], (v) => { vstate.filters[dim] = v; rerender(); }, label));
  }
  const keep = (vstate, dims) => (r) => dims.every((d) => !vstate.filters[d] || vstate.filters[d] === "__all" || String(r[d]) === String(vstate.filters[d]));

  function viewSeg(p, ctx, vstate, rerender, withDelta) {
    const hasRef = ctx.ref && ctx.ref.kind === "model";
    const opts = [{ value: "scenario", label: "Scenario" }, { value: "reference", label: "Reference", disabled: !hasRef }];
    if (withDelta) opts.push({ value: "delta", label: "Δ", disabled: !hasRef });
    if (!hasRef || !opts.some((o) => o.value === vstate.show)) vstate.show = "scenario";
    p.ctrls.append(A.seg(opts, vstate.show, (v) => { vstate.show = v; rerender(); }, "small"));
    return hasRef;
  }

  // deterministic jitter, so dots do not move between redraws
  function rand(seed) {
    let s = seed >>> 0 || 1;
    return () => { s ^= s << 13; s ^= s >>> 17; s ^= s << 5; return ((s >>> 0) % 100000) / 100000; };
  }

  // ---------------------------------------------------------------- start time x duration
  A.renderStartDuration = function (p, spec, ctx, vstate, rerender) {
    vstate.filters = vstate.filters || {};
    const kinds = [{ value: "tour", label: "Whole tour", src: spec.sources.tour, x: "Tour start (leaving home)", y: "Tour duration (hours)" },
                   { value: "activity", label: "Main activity", src: spec.sources.activity, x: "Arrival at the main activity", y: "Time at the activity (hours)" }];
    if (!kinds.some((k) => k.value === vstate.kind)) vstate.kind = spec.defaultKind || "tour";
    const K = kinds.find((k) => k.value === vstate.kind);
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Duration of" }), A.seg(kinds.map(({ value, label }) => ({ value, label })), vstate.kind, (v) => { vstate.kind = v; rerender(); }, "small")]));
    const t = ctx.scen.tables[K.src];
    if (!t) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no tour timing table." })); return; }
    if (vstate.filters.purpose == null && spec.defaultPurpose) vstate.filters.purpose = spec.defaultPurpose;
    filterSelect(p, ctx, vstate, t.rows, "purpose", "Tour purpose", spec.purposes ? null : "All purposes", rerender, spec.purposes);
    filterSelect(p, ctx, vstate, t.rows, "person_type", "People", "Everyone", rerender);
    const hasRef = viewSeg(p, ctx, vstate, rerender, true);
    const asTable = A.displaySeg(p, vstate, rerender);

    const grid = (pkg) => {
      const tt = pkg && pkg.tables[K.src];
      if (!tt) return null;
      const g = new Map();
      let tot = 0;
      for (const r of tt.rows) {
        if (!keep(vstate, ["purpose", "person_type"])(r)) continue;
        const k = r.start_bin + "|" + r.duration_bin;
        g.set(k, (g.get(k) || 0) + (r.tours || 0));
        tot += r.tours || 0;
      }
      return { g, tot };
    };
    const S = grid(ctx.scen), R = hasRef ? grid(ctx.ref) : null;
    const main = vstate.show === "reference" ? R : S;
    if (!main || !main.tot) { p.body.append(A.el("div", { class: "empty-state", text: "No tours for this selection." })); return; }
    if (asTable) {
      // start hour x duration band; Δ in percentage points of all tours
      const BANDS = [[0, 1], [1, 2], [2, 4], [4, 6], [6, 8], [8, 10], [10, 12], [12, 99]];
      const bandOf = (dmin) => BANDS.findIndex(([lo, hi]) => dmin / 60 >= lo && dmin / 60 < hi);
      const grid = (G) => { const m = d3.range(24).map(() => new Float64Array(BANDS.length)); for (const [k, w] of G.g) { const [sb, db] = k.split("|").map(Number); const b = bandOf(db + BIN / 2); if (b >= 0) m[Math.floor(sb / 60) % 24][b] += w; } return m; };
      const delta = vstate.show === "delta" && R;
      const gs = grid(main), gr = delta ? grid(R) : null, gS = delta ? grid(S) : null;
      const head = [K.x.replace(/ \(.*\)$/, "") + " (hour)"].concat(BANDS.map(([lo, hi]) => (hi === 99 ? `${lo}+ h` : `${lo}–${hi} h`)), [delta ? "All (points)" : "All tours"]);
      const rows = d3.range(24).map((h) => {
        const lbl = clock(h) + "–" + clock(h + 1);
        if (delta) {
          const v = BANDS.map((_, b) => gS[h][b] / S.tot - gr[h][b] / R.tot);
          return [lbl].concat(v.map((x) => [A.fmtDelta(x * 100, "dec2"), (x * 100).toFixed(3)]), [[A.fmtDelta(d3.sum(v) * 100, "dec2"), (d3.sum(v) * 100).toFixed(3)]]);
        }
        return [lbl].concat([...gs[h]].map((x) => [A.fmt(x, "int"), Math.round(x)]), [[A.fmt(d3.sum(gs[h]), "int"), Math.round(d3.sum(gs[h]))]]);
      });
      A.dataTable(p, head, rows, { file: spec.id || "start_duration", caption: spec.title + (delta ? ": change in share of tours" : ": tours") });
      return;
    }

    const W = Math.max(260, (p.body.clientWidth || 900) < 600 ? (p.body.clientWidth || 300) - 8 : Math.floor(((p.body.clientWidth || 900) - 24) / 2)), H = 300;
    const m = { l: 46, r: 12, t: 10, b: 38 };
    const x = d3.scaleLinear([0, 24], [m.l, W - m.r]), y = d3.scaleLinear([0, Y_MAX_H], [H - m.b, m.t]);
    const frame = (title) => {
      const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart");
      svg.append("g").attr("transform", `translate(0,${H - m.b})`).call(d3.axisBottom(x).tickValues(d3.range(0, 25, 3)).tickFormat((h) => clock(h)));
      svg.append("g").attr("transform", `translate(${m.l},0)`).call(d3.axisLeft(y).ticks(6));
      svg.append("text").attr("x", (m.l + W - m.r) / 2).attr("y", H - 4).attr("text-anchor", "middle").attr("class", "axis-title").text(K.x);
      svg.append("text").attr("transform", `translate(12,${(H - m.b + m.t) / 2}) rotate(-90)`).attr("text-anchor", "middle").attr("class", "axis-title").text(K.y);
      const fig = A.el("figure", { class: "pair-fig" }, [A.el("figcaption", { text: title })]);
      fig.prepend(svg.node());
      return { svg, fig };
    };
    const cells = (G) => [...G.g].map(([k, w]) => { const [sb, db] = k.split("|").map(Number); return { sb, db, w }; });
    const px = (c) => [x((c.sb + BIN / 2) / 60), y(Math.min(Y_MAX_H, (c.db + BIN / 2) / 60))];
    // contour levels as shares of the peak density, spaced so the lightest band reaches out to the
    // thinly populated edge (about the outline of the dots) and the darker ones resolve the peak
    const LEVELS = [0.003, 0.01, 0.025, 0.05, 0.1, 0.18, 0.28, 0.4, 0.55, 0.7, 0.85];
    const density = (G, bw) => d3.contourDensity().x((c) => px(c)[0]).y((c) => px(c)[1]).weight((c) => c.w).size([W, H]).bandwidth(bw || 12)
      .thresholds((vals) => { const mx = d3.max(vals) || 1; return LEVELS.map((f) => f * mx); })(cells(G));
    const clip = (svg) => { const id = "clip" + Math.random().toString(36).slice(2); svg.append("clipPath").attr("id", id).append("rect").attr("x", m.l).attr("y", m.t).attr("width", W - m.l - m.r).attr("height", H - m.t - m.b); return `url(#${id})`; };
    const wrap = A.el("div", { class: "pair-wrap" });

    if (vstate.show !== "delta") {
      // scatter: one dot per `per` tours, spread over its cell
      const target = 2500;
      const per = niceStep(main.tot / target);
      const a = frame(`One dot per ${A.fmt(per, "int")} tours`);
      const gd = a.svg.append("g").attr("clip-path", clip(a.svg));
      const rnd = rand(97);
      const dx = x(BIN / 60) - x(0), dy = y(0) - y(BIN / 60);
      for (const c of cells(main)) {
        const n = Math.floor(c.w / per + rnd());
        const [cx, cy] = px(c);
        for (let i = 0; i < n; i++) gd.append("circle").attr("cx", cx + (rnd() - 0.5) * dx).attr("cy", cy + (rnd() - 0.5) * dy).attr("r", 1.8).attr("fill", "#4f6fa8").attr("fill-opacity", 0.28);
      }
      const b = frame("Density");
      const cs = density(main);
      const col = d3.scaleSequential(d3.interpolateBlues).domain([-cs.length * 0.35, cs.length]);
      b.svg.append("g").attr("clip-path", clip(b.svg)).selectAll("path").data(cs).join("path").attr("d", d3.geoPath()).attr("fill", (d, i) => col(i)).attr("fill-opacity", 0.85);
      wrap.append(a.fig, b.fig);
    } else {
      // Δ: share of tours in each area, scenario minus reference (percentage points), and both outlines
      const a = frame(`Change in share of tours, ${ctx.scenLabel} minus ${ctx.refLabel}`);
      const all = new Set([...S.g.keys(), ...R.g.keys()]);
      const diff = [...all].map((k) => { const [sb, db] = k.split("|").map(Number); return { sb, db, v: (S.g.get(k) || 0) / S.tot - (R.g.get(k) || 0) / R.tot }; });
      const mx = d3.max(diff, (d) => Math.abs(d.v)) || 1e-9;
      const col = d3.scaleDiverging(d3.interpolateRdBu).domain([mx, 0, -mx]);
      const dx = x(BIN / 60) - x(0), dy = y(0) - y(BIN / 60);
      a.svg.append("g").attr("clip-path", clip(a.svg)).selectAll("rect").data(diff).join("rect")
        .attr("x", (d) => px(d)[0] - dx / 2).attr("y", (d) => px(d)[1] - dy / 2).attr("width", dx).attr("height", dy).attr("fill", (d) => col(d.v))
        .append("title").text((d) => `${clock(d.sb / 60)}, ${A.fmt(d.db / 60, "dec1")} h: ${d.v >= 0 ? "+" : ""}${A.fmt(d.v * 100, "dec2")} points`);
      const b = frame("Density outlines: scenario (solid), reference (dashed)");
      const g = b.svg.append("g").attr("clip-path", clip(b.svg));
      const lines = (cs, dash, color) => g.append("g").selectAll("path").data(cs.filter((d, i) => i % 2 === 1)).join("path").attr("d", d3.geoPath()).attr("fill", "none").attr("stroke", color).attr("stroke-width", 1.2).attr("stroke-dasharray", dash);
      lines(density(R), "4 3", "#c0504d");
      lines(density(S), null, "#2c5785");
      wrap.append(a.fig, b.fig);
    }
    p.body.append(wrap);
    const lbl = vstate.show === "reference" ? ctx.refLabel : ctx.scenLabel;
    p.foot.append(A.el("span", { text: `${A.fmt(main.tot, "int")} tours (${lbl}). Times are clock times; tours that end after midnight wrap. Durations over ${Y_MAX_H} hours sit on the top edge.` }));
  };

  /** Label positions at least `gap` apart, as close as possible to the wanted ones (in order). */
  A.spreadLabels = function (want, gap, top, bottom) {
    const y = want.slice();
    for (let i = 0; i < y.length; i++) y[i] = Math.max(y[i], i ? y[i - 1] + gap : top);
    if (y.length && y[y.length - 1] > bottom) {
      y[y.length - 1] = bottom;
      for (let i = y.length - 2; i >= 0; i--) y[i] = Math.min(y[i], y[i + 1] - gap);
    }
    return y;
  };

  function clock(h) { const hh = ((Math.round(h) % 24) + 24) % 24; return hh === 0 ? "12a" : hh < 12 ? hh + "a" : hh === 12 ? "12p" : (hh - 12) + "p"; }
  function niceStep(v) {
    if (v <= 1) return 1;
    const e = Math.pow(10, Math.floor(Math.log10(v)));
    return [1, 2, 5, 10].map((k) => k * e).find((s) => s >= v);
  }

  // ---------------------------------------------------------------- mode switching sankey
  A.renderModeSwitch = function (p, spec, ctx, vstate, rerender) {
    vstate.filters = vstate.filters || {};
    const t = ctx.scen.tables[spec.source];
    if (!t) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no mode-switching table." })); return; }
    filterSelect(p, ctx, vstate, t.rows, "tour_purpose", "Tour purpose", "All tours", rerender);
    filterSelect(p, ctx, vstate, t.rows, "tour_mode", "Tour mode", "All tour modes", rerender);
    filterSelect(p, ctx, vstate, t.rows, "person_type", "People", "Everyone", rerender);
    viewSeg(p, ctx, vstate, rerender, false);
    p.ctrls.append(A.seg([{ value: "chart", label: "Chart" }, { value: "table", label: "Table" }], vstate.display || "chart", (v) => { vstate.display = v; rerender(); }, "small"));
    const pairs = (pkg) => {
      const tt = pkg && pkg.tables[spec.source];
      const out = new Map();
      if (!tt) return out;
      for (const r of tt.rows) if (keep(vstate, ["tour_purpose", "tour_mode", "person_type"])(r)) {
        const k = r.mode + "|" + r.next_mode;
        out.set(k, (out.get(k) || 0) + (r.trips || 0));
      }
      return out;
    };
    const hasRef = ctx.ref && ctx.ref.kind === "model";
    const S = pairs(ctx.scen), R = hasRef ? pairs(ctx.ref) : null;
    const main = vstate.show === "reference" && R ? R : S;
    const total = d3.sum([...main.values()]);
    if (!total) { p.body.append(A.el("div", { class: "empty-state", text: "No trip pairs for this selection." })); return; }
    const modes = ctx.domain("mode", [...new Set([...S.keys(), ...(R ? R.keys() : [])].flatMap((k) => k.split("|")))]);

    if (vstate.display === "table") {
      const tbl = A.el("table", { class: "tbl" });
      const head = ["Trip mode", "Next trip mode", ctx.scenLabel].concat(R ? [ctx.refLabel, "Δ", "Share of pairs (scenario)", "Share of pairs (reference)"] : ["Share of pairs"]);
      tbl.append(A.el("thead", null, A.el("tr", null, head.map((h) => A.el("th", { text: h })))));
      const tb = A.el("tbody");
      const sT = d3.sum([...S.values()]), rT = R ? d3.sum([...R.values()]) : 0;
      const csv = [head];
      for (const a of modes) for (const b of modes) {
        const k = a + "|" + b, s = S.get(k) || 0, r = R ? R.get(k) || 0 : 0;
        if (!s && !r) continue;
        const cells = [ctx.label("mode", a), ctx.label("mode", b), A.fmt(s, "int")].concat(R ? [A.fmt(r, "int"), A.fmt(s - r, "int"), A.fmt(sT ? (100 * s) / sT : 0, "dec1") + "%", A.fmt(rT ? (100 * r) / rT : 0, "dec1") + "%"] : [A.fmt((100 * s) / sT, "dec1") + "%"]);
        csv.push(cells);
        tb.append(A.el("tr", null, cells.map((c, i) => A.el("td", { class: i < 2 ? "dim" : null, text: c }))));
      }
      tbl.append(tb);
      p.body.append(A.el("div", { class: "tbl-wrap" }, tbl));
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download("mode_switching.csv", csv.map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(",")).join("\n")) }));
      return;
    }

    // layout: modes stacked on each side in the standard mode order, a gap between nodes
    const W = Math.max(300, p.body.clientWidth || 800), H = 440, labW = W < 500 ? 110 : 150, nodeW = 12, gap = 6;
    const outT = new Map(), inT = new Map();
    for (const [k, v] of main) { const [a, b] = k.split("|"); outT.set(a, (outT.get(a) || 0) + v); inT.set(b, (inT.get(b) || 0) + v); }
    const left = modes.filter((m) => outT.get(m)), right = modes.filter((m) => inT.get(m));
    const scale = (H - 36 - gap * (Math.max(left.length, right.length) - 1)) / total;
    const place = (list, tot) => { let y0 = 26; const pos = new Map(); for (const mname of list) { const h = tot.get(mname) * scale; pos.set(mname, { y0, h }); y0 += h + gap; } return pos; };
    const L = place(left, outT), Rp = place(right, inT);
    const x0 = labW, x1 = W - labW;
    const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart sankey");
    const color = (mname) => A.segmentColor("mode", mname, modes.indexOf(mname));
    const offL = new Map(left.map((mname) => [mname, 0])), offR = new Map(right.map((mname) => [mname, 0]));
    const links = [];
    for (const a of left) for (const b of right) {
      const v = main.get(a + "|" + b);
      if (!v) continue;
      const h = v * scale;
      const ya = L.get(a).y0 + offL.get(a), yb = Rp.get(b).y0 + offR.get(b);
      offL.set(a, offL.get(a) + h); offR.set(b, offR.get(b) + h);
      links.push({ a, b, v, h, ya, yb });
    }
    const band = (d) => {
      const xa = x0 + nodeW, xb = x1, xm = (xa + xb) / 2;
      return `M${xa},${d.ya}C${xm},${d.ya} ${xm},${d.yb} ${xb},${d.yb}L${xb},${d.yb + d.h}C${xm},${d.yb + d.h} ${xm},${d.ya + d.h} ${xa},${d.ya + d.h}Z`;
    };
    const share = (v) => A.fmt((100 * v) / total, "dec1") + "%";
    svg.append("g").selectAll("path").data(links).join("path").attr("d", band).attr("fill", (d) => color(d.a)).attr("fill-opacity", 0.45)
      .on("mousemove", (e, d) => A.showTip(`<h5>${A.esc(ctx.label("mode", d.a))} → ${A.esc(ctx.label("mode", d.b))}</h5><div>${A.fmt(d.v, "int")} trip pairs · ${share(d.v)}</div>`, e.clientX, e.clientY))
      .on("mouseleave", A.hideTip)
      .on("mouseenter", function () { d3.select(this).attr("fill-opacity", 0.75); })
      .on("mouseout", function () { d3.select(this).attr("fill-opacity", 0.45); });
    const nodes = (list, pos, x, anchor, tx, tot) => {
      const g = svg.append("g");
      g.selectAll("rect").data(list).join("rect").attr("x", x).attr("y", (mname) => pos.get(mname).y0).attr("width", nodeW).attr("height", (mname) => Math.max(1, pos.get(mname).h)).attr("fill", color);
      const ys = A.spreadLabels(list.map((mname) => pos.get(mname).y0 + pos.get(mname).h / 2), 14, 26, H - 6);
      g.selectAll("text").data(list).join("text").attr("x", tx).attr("y", (mname, i) => ys[i]).attr("dy", "0.35em").attr("text-anchor", anchor).attr("class", "sankey-label")
        .text((mname) => A.fitText(`${ctx.label("mode", mname)} ${share(tot.get(mname))}`, labW - 8, 12));
    };
    nodes(left, L, x0, "end", x0 - 6, outT);
    nodes(right, Rp, x1, "start", x1 + nodeW + 6, inT);
    svg.append("text").attr("x", x0 + nodeW).attr("y", 12).attr("text-anchor", "end").attr("class", "axis-title").text("Trip");
    svg.append("text").attr("x", x1).attr("y", 12).attr("text-anchor", "start").attr("class", "axis-title").text("Next trip on the tour");
    p.body.append(svg.node());
    const same = d3.sum(links.filter((d) => d.a === d.b), (d) => d.v);
    p.foot.append(A.el("span", { text: `${A.fmt(total, "int")} pairs of consecutive trips (${vstate.show === "reference" ? ctx.refLabel : ctx.scenLabel}); ${share(same)} keep the same mode. Each tour's last trip has no next trip.` }));
  };
})(window.ABMD || (window.ABMD = {}));
