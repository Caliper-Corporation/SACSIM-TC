/* Highway analysis views computed in the viewer from the link results (network/links_<period>.csv
   and the network geometry), so they need no extra producer tables:
   - link_histogram: distribution of links by speed index, V/C or average speed, weighted by VMT,
     VHT, road miles or lane miles; filter or color by facility type or district.
   - corridors: the main facilities grouped by name (directions together; split where a name
     breaks into pieces more than half a mile apart), top 10 by VMT or delay.
   - corridor_sankey: corridors ranked by delay in the reference (left) and the scenario (right);
     band widths are vehicle-hours of delay on each side.
   - overloading: links over capacity (V/C > 1) by severity, with a caution note.
   Link districts come from the district polygons (link midpoint). */
(function (A) {
  "use strict";

  const SKIP_FCLASS = new Set(["connector"]);
  const CLASS_OPTS = [{ value: "total", label: "All vehicles" }, { value: "auto", label: "Autos" }, { value: "truck", label: "Trucks" }];
  const CLASS_COLS = { auto: ["vol_da", "vol_sr2", "vol_sr3"], truck: ["vol_truck_2ax", "vol_truck_3ax"] };

  // ---------------------------------------------------------------- shared helpers
  function periodOptions(ctx) {
    const day = ctx.scen.dayId;
    return [{ value: day, label: "Daily", disabled: !ctx.scen.linksDay }]
      .concat(ctx.scen.manifest.periods.highway.map((x) => ({ value: x.id, label: x.id.toUpperCase(), title: x.label, disabled: !ctx.scen.links[x.id] })));
  }
  function periodCtl(p, ctx, vstate, rerender) {
    const opts = periodOptions(ctx);
    if (!opts.some((o) => o.value === vstate.period && !o.disabled)) vstate.period = (opts.find((o) => !o.disabled) || opts[0]).value;
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Period" }), A.seg(opts, vstate.period, (v) => { vstate.period = v; rerender(); }, "small")]));
  }
  function linkRows(pkg, period) {
    if (!pkg || !pkg.hasLinks) return null;
    return (period === pkg.dayId ? pkg.linksDay : pkg.links[period]) || null;
  }
  function geomOf(ctx, pkg) { return pkg && ctx.lib.geometry[pkg.manifest.geometry_id]; }
  function classShare(r, cls) {
    if (cls === "total" || !CLASS_COLS[cls]) return 1;
    const tot = r.vol_total || 0;
    return tot > 0 ? d3.sum(CLASS_COLS[cls], (c) => r[c] || 0) / tot : 0;
  }
  function hasRefLinks(ctx) { return !!(ctx.ref && ctx.ref.kind === "model" && ctx.ref.hasLinks); }
  function showSeg(p, ctx, vstate, rerender) {
    const hr = hasRefLinks(ctx);
    const opts = [{ value: "scenario", label: "Scenario" }, { value: "reference", label: "Reference", disabled: !hr }];
    if (!hr || !opts.some((o) => o.value === vstate.show)) vstate.show = "scenario";
    p.ctrls.append(A.seg(opts, vstate.show, (v) => { vstate.show = v; rerender(); }, "small"));
    return hr;
  }

  // link -> district (midpoint in the district polygons), cached per geometry
  const districtCache = new Map();
  function linkDistricts(ctx, sg) {
    if (districtCache.has(sg.id)) return districtCache.get(sg.id);
    const lvl = (ctx.lib.project.area_geometry || {}).district;
    const geo = lvl && ctx.lib.geometry[lvl.id];
    const out = new Map();
    if (geo) {
      const polys = geo.features.map((f) => {
        const coords = f.geometry.type === "Polygon" ? [f.geometry.coordinates] : f.geometry.coordinates;
        let b = [Infinity, Infinity, -Infinity, -Infinity];
        for (const poly of coords) for (const [x, y] of poly[0]) b = [Math.min(b[0], x), Math.min(b[1], y), Math.max(b[2], x), Math.max(b[3], y)];
        return { id: String(f.properties[lvl.key || "id"]), coords, b };
      });
      for (const l of sg.links) {
        const pts = l.lonlat;
        if (!pts || !pts.length) continue;
        const m = pts[Math.floor(pts.length / 2)];
        const hit = polys.find((P) => m[0] >= P.b[0] && m[0] <= P.b[2] && m[1] >= P.b[1] && m[1] <= P.b[3] && inMulti(m[0], m[1], P.coords));
        if (hit) out.set(l.id, hit.id);
      }
    }
    districtCache.set(sg.id, out);
    return out;
  }
  function inMulti(x, y, coords) {
    let inside = false;
    for (const poly of coords) for (const ring of poly) {
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        const [xi, yi] = ring[i], [xj, yj] = ring[j];
        if ((yi > y) !== (yj > y) && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
      }
    }
    return inside;
  }

  // ---------------------------------------------------------------- histogram
  const VARS = {
    si: { label: "Speed index", axis: "Speed index (congested / free-flow speed)", edges: d3.range(0, 1.0001, 0.05), top: "1.00+", fmt: (v) => v.toFixed(2),
          value: (r) => (r.ff_speed && speedOf(r) != null ? speedOf(r) / r.ff_speed : null) },
    vc: { label: "V/C ratio", axis: "Volume / capacity", edges: d3.range(0, 1.5001, 0.1), top: "1.5+", fmt: (v) => v.toFixed(1), value: (r) => (r.vc != null ? r.vc : null) },
    speed: { label: "Average speed", axis: "Average congested speed (mph)", edges: d3.range(0, 70.001, 5), top: "70+", fmt: (v) => String(Math.round(v)), value: (r) => speedOf(r) },
  };
  function speedOf(r) { return r.vht > 0 ? r.vmt / r.vht : r.cong_speed != null ? r.cong_speed : null; }
  const METRICS = {
    vmt: { label: "VMT", value: (r, l) => r.vmt || 0 },
    vht: { label: "VHT", value: (r, l) => r.vht || 0 },
    road_mi: { label: "Road miles", value: (r, l, nd) => (l && l.length_mi ? l.length_mi / nd : 0) },
    lane_mi: { label: "Lane miles", value: (r, l) => (l && l.length_mi && r.lanes ? r.lanes * l.length_mi : 0) },
  };

  function histogram(ctx, pkg, period, vkey, mkey, by, filt) {
    const rows = linkRows(pkg, period);
    const sg = geomOf(ctx, pkg);
    if (!rows || !sg) return null;
    const V = VARS[vkey], M = METRICS[mkey];
    const dist = by === "district" || (filt && filt.dim === "district") ? linkDistricts(ctx, sg) : null;
    const ndirs = d3.rollup(rows, (v) => v.length, (r) => r.link_id);
    const nb = V.edges.length - 1;
    const out = new Map();               // group -> Float64Array(nb + 1): the last bin is "and over"
    let total = 0;
    for (const r of rows) {
      const l = sg.byId.get(r.link_id);
      if (!l || SKIP_FCLASS.has(l.fclass)) continue;
      const v = V.value(r);
      if (v == null || !isFinite(v)) continue;
      const grp = by === "fclass" ? l.fclass : by === "district" ? (dist.get(l.id) || "Outside") : "all";
      if (filt && filt.value !== "__all") {
        const fv = filt.dim === "fclass" ? l.fclass : dist.get(l.id) || "Outside";
        if (String(fv) !== String(filt.value)) continue;
      }
      let k = Math.floor((v - V.edges[0]) / (V.edges[1] - V.edges[0]));
      k = Math.max(0, Math.min(nb, k));
      const w = M.value(r, l, ndirs.get(r.link_id) || 1);
      if (!out.has(grp)) out.set(grp, new Float64Array(nb + 1));
      out.get(grp)[k] += w;
      total += w;
    }
    return { out, total, nb };
  }

  A.renderLinkHistogram = function (p, spec, ctx, vstate, rerender) {
    vstate.filters = vstate.filters || {};
    if (!ctx.scen.hasLinks) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    const vkey = VARS[vstate.var] ? vstate.var : (vstate.var = "si");
    const mkey = METRICS[vstate.metric] ? vstate.metric : (vstate.metric = "vmt");
    p.ctrls.append(A.select(Object.entries(VARS).map(([k, v]) => ({ value: k, label: v.label })), vkey, (v) => { vstate.var = v; rerender(); }, "Variable"));
    p.ctrls.append(A.select(Object.entries(METRICS).map(([k, v]) => ({ value: k, label: v.label })), mkey, (v) => { vstate.metric = v; rerender(); }, "Measure"));
    periodCtl(p, ctx, vstate, rerender);
    const sg = geomOf(ctx, ctx.scen);
    const fcs = ctx.domain("fclass", [...new Set(sg.links.map((l) => l.fclass))].filter((f) => !SKIP_FCLASS.has(f)));
    const dists = (() => { const lvl = (ctx.lib.project.area_geometry || {}).district; const g = lvl && ctx.lib.geometry[lvl.id]; return g ? ctx.domain("district", g.features.map((f) => String(f.properties[lvl.key || "id"]))) : []; })();
    const fdim = vstate.filterDim || "fclass";
    p.ctrls.append(A.select([{ value: "fclass", label: "Facility type" }].concat(dists.length ? [{ value: "district", label: "District" }] : []), fdim, (v) => { vstate.filterDim = v; vstate.filterVal = "__all"; rerender(); }, "Filter by"));
    const fopts = [{ value: "__all", label: fdim === "fclass" ? "All facility types" : "All districts" }].concat((fdim === "fclass" ? fcs : dists).map((v) => ({ value: v, label: ctx.label(fdim, v) })));
    if (!fopts.some((o) => o.value === vstate.filterVal)) vstate.filterVal = "__all";
    p.ctrls.append(A.select(fopts, vstate.filterVal, (v) => { vstate.filterVal = v; rerender(); }, fdim === "fclass" ? "Facility type" : "District"));
    const by = vstate.colorBy || spec.colorBy || "none";
    p.ctrls.append(A.select([{ value: "none", label: "Nothing" }, { value: "fclass", label: "Facility type" }].concat(dists.length ? [{ value: "district", label: "District" }] : []), by, (v) => { vstate.colorBy = v; rerender(); }, "Color by"));
    const hr = showSeg(p, ctx, vstate, rerender);
    p.ctrls.append(A.seg([{ value: "chart", label: "Chart" }, { value: "table", label: "Table" }], vstate.display || "chart", (v) => { vstate.display = v; rerender(); }, "small"));

    const filt = { dim: fdim, value: vstate.filterVal };
    const pkg = vstate.show === "reference" && hr ? ctx.ref : ctx.scen;
    const H = histogram(ctx, pkg, vstate.period, vkey, mkey, by === "none" ? null : by, filt);
    const Href = hr ? histogram(ctx, vstate.show === "reference" ? ctx.scen : ctx.ref, vstate.period, vkey, mkey, null, filt) : null;
    if (!H || !H.total) { p.body.append(A.el("div", { class: "empty-state", text: "No links for this selection." })); return; }
    const V = VARS[vkey], M = METRICS[mkey];
    const binLabel = (k) => (k === H.nb ? V.top : `${V.fmt(V.edges[k])}–${V.fmt(V.edges[k + 1])}`);
    const groups = by === "none" ? ["all"] : ctx.domain(by, [...H.out.keys()]);
    const otherLabel = vstate.show === "reference" ? ctx.scenLabel : ctx.refLabel;

    if ((vstate.display || "chart") === "table") {
      const head = [V.label].concat(groups.map((g) => (g === "all" ? M.label : ctx.label(by, g))), ["Share"]).concat(Href ? [otherLabel, "Δ"] : []);
      const tbl = A.el("table", { class: "tbl" });
      tbl.append(A.el("thead", null, A.el("tr", null, head.map((h) => A.el("th", { text: h })))));
      const tb = A.el("tbody");
      const csv = [head];
      const refAll = Href ? Href.out.get("all") : null;
      for (let k = 0; k <= H.nb; k++) {
        const vals = groups.map((g) => (H.out.get(g) ? H.out.get(g)[k] : 0));
        const sum = d3.sum(vals);
        const cells = [binLabel(k)].concat(vals.map((v) => A.fmt(v, "int")), [A.fmt((100 * sum) / H.total, "dec1") + "%"])
          .concat(refAll ? [A.fmt(refAll[k], "int"), A.fmtDelta(sum - refAll[k], "int")] : []);
        csv.push(cells);
        tb.append(A.el("tr", null, cells.map((c, i) => A.el("td", { class: i === 0 ? "dim" : null, text: c }))));
      }
      tbl.append(tb);
      p.body.append(A.el("div", { class: "tbl-wrap" }, tbl));
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download("highway_histogram.csv", csv.map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(",")).join("\n")) }));
    } else {
      const W = Math.max(280, p.body.clientWidth || 900), Hh = 300, m = { l: 64, r: 12, t: 10, b: 42 };
      const x = d3.scaleBand(d3.range(H.nb + 1), [m.l, W - m.r]).padding(0.08);
      const stacks = [];
      for (let k = 0; k <= H.nb; k++) { let y0 = 0; for (const g of groups) { const v = H.out.get(g) ? H.out.get(g)[k] : 0; stacks.push({ k, g, y0, y1: y0 + v, v }); y0 += v; } }
      const refAll = Href ? Href.out.get("all") : null;
      const ymax = d3.max([d3.max(stacks, (s) => s.y1) || 0, refAll ? d3.max(refAll) : 0]) || 1;
      const y = d3.scaleLinear([0, ymax * 1.05], [Hh - m.b, m.t]).nice();
      const svg = d3.create("svg").attr("width", W).attr("height", Hh).attr("class", "chart");
      svg.append("g").attr("transform", `translate(0,${Hh - m.b})`).call(d3.axisBottom(x).tickFormat((k) => (k === H.nb ? V.top : V.fmt(V.edges[k]))).tickValues(d3.range(0, H.nb + 1, H.nb > 16 ? 2 : 1)));
      svg.append("g").attr("transform", `translate(${m.l},0)`).call(d3.axisLeft(y).ticks(5).tickFormat((v) => A.fmt(v, "compact")));
      svg.append("text").attr("x", (m.l + W) / 2).attr("y", Hh - 4).attr("text-anchor", "middle").attr("class", "axis-title").text(V.axis);
      svg.append("text").attr("transform", `translate(14,${(Hh - m.b) / 2}) rotate(-90)`).attr("text-anchor", "middle").attr("class", "axis-title").text(M.label);
      const color = (g, i) => (g === "all" ? A.colors().scen : A.segmentColor(by, g, groups.indexOf(g)));
      svg.append("g").selectAll("rect").data(stacks.filter((s) => s.v > 0)).join("rect")
        .attr("x", (s) => x(s.k)).attr("width", x.bandwidth()).attr("y", (s) => y(s.y1)).attr("height", (s) => y(s.y0) - y(s.y1)).attr("fill", (s) => color(s.g))
        .on("mousemove", (e, s) => A.showTip(`<h5>${A.esc(V.label)} ${A.esc(binLabel(s.k))}</h5>${s.g !== "all" ? `<div class="meta">${A.esc(ctx.label(by, s.g))}</div>` : ""}<div>${A.fmt(s.v, "int")} ${A.esc(M.label)} · ${A.fmt((100 * s.v) / H.total, "dec1")}%</div>`, e.clientX, e.clientY))
        .on("mouseleave", A.hideTip);
      if (refAll) {
        const line = d3.line().curve(d3.curveStepAfter);
        const pts = [];
        for (let k = 0; k <= H.nb; k++) { pts.push([x(k), y(refAll[k])], [x(k) + x.step(), y(refAll[k])]); }
        svg.append("path").attr("d", d3.line()(pts)).attr("fill", "none").attr("stroke", "#17252b").attr("stroke-width", 1.4).attr("stroke-dasharray", "3 2");
      }
      p.body.append(svg.node());
      if (by !== "none") p.body.append(A.el("div", { class: "legend-row" }, groups.map((g) => A.el("span", { class: "lg" }, [A.el("i", { style: `background:${color(g)}` }), A.el("span", { text: ctx.label(by, g) })]))));
      if (refAll) p.foot.append(A.el("span", { text: `Dashed line: ${otherLabel}.` }));
    }
    p.foot.append(A.el("span", { text: `Link directions, centroid connectors excluded${vkey === "vc" ? "; daily V/C is the highest period V/C" : ""}. Total ${A.fmt(H.total, "int")} ${M.label}.` }));
  };

  // ---------------------------------------------------------------- corridors
  /** Normalized facility name: no direction, standard route prefixes ("I 80 EB:EB" -> "I-80"). */
  function corridorName(name) {
    if (!name) return null;
    let n = A.roadText(String(name).toUpperCase()).replace(/\s+HOV$/, "").replace(/\s+(NB|SB|EB|WB)$/, "").trim();
    n = n.replace(/^STATE\s+HWY\s+(\d+)/, "SR-$1").replace(/^SR-?(\d+)/, "SR-$1").replace(/^SR(\d+)/, "SR-$1");
    if (/^\d+$/.test(n) || n.length < 2) return null;
    return n;
  }
  const GAP_MI = 0.5;
  const BRIDGE_MI_TXT = 5;
  const corridorCache = new Map();
  /** Corridors of one network: [{id, label, links: Set(link ids), length_mi}] */
  function corridors(ctx, sg) {
    if (corridorCache.has(sg.id)) return corridorCache.get(sg.id);
    const dist = linkDistricts(ctx, sg);
    // a bare route number on a freeway ("80 EB:EB") is that freeway route: the most common
    // named route on freeways ending in the number (I-80, US-50)
    const routeOf = new Map(), votes = new Map();
    for (const l of sg.links) {
      if (l.fclass !== "freeway" && l.fclass !== "expressway") continue;
      const n = corridorName(l.name), m = n && /(\d+)$/.exec(n);
      if (!m || !/^(I|US|SR)-/.test(n)) continue;
      const k = m[1] + "|" + n;
      votes.set(k, (votes.get(k) || 0) + 1);
    }
    for (const [k, v] of votes) { const [num, n] = k.split("|"); const cur = routeOf.get(num); if (!cur || v > cur.v) routeOf.set(num, { n, v }); }
    const nameOf = (l) => {
      const n = corridorName(l.name);
      if (n) return n;
      const bare = l.name && /^\s*(\d+)\b/.exec(String(l.name));
      return bare && (l.fclass === "freeway" || l.fclass === "expressway") && routeOf.has(bare[1]) ? routeOf.get(bare[1]).n : null;
    };
    const byName = new Map();
    for (const l of sg.links) {
      if (SKIP_FCLASS.has(l.fclass) || l.fclass === "ramp") continue;
      const n = nameOf(l);
      if (!n) continue;
      if (!byName.has(n)) byName.set(n, []);
      byName.get(n).push(l);
    }
    // unnamed links (coding gaps in names): a named road continues through them
    const unnamed = new Map();
    for (const l of sg.links) {
      if (SKIP_FCLASS.has(l.fclass) || nameOf(l)) continue;
      for (const [x, y] of [[l.a, l.b], [l.b, l.a]]) { if (!unnamed.has(x)) unnamed.set(x, []); unnamed.get(x).push([y, l.length_mi || 0]); }
    }
    const BRIDGE_MI = BRIDGE_MI_TXT;
    const out = [];
    for (const [n, links] of byName) {
      // pieces connected through shared nodes, then pieces within GAP_MI of each other
      const parent = new Map();
      const find = (k) => { while (parent.get(k) !== k) { parent.set(k, parent.get(parent.get(k))); k = parent.get(k); } return k; };
      const union = (a, b) => { const ra = find(a), rb = find(b); if (ra !== rb) parent.set(ra, rb); };
      for (const l of links) { for (const nd of [l.a, l.b]) if (!parent.has(nd)) parent.set(nd, nd); union(l.a, l.b); }
      const ends = new Map();
      for (const l of links) { const pts = l.lonlat; ends.set(l.a, pts[0]); ends.set(l.b, pts[pts.length - 1]); }
      const nodes = [...ends.keys()];
      const miles = (p, q) => Math.hypot((p[0] - q[0]) * 54.6, (p[1] - q[1]) * 69.0);
      if (nodes.length < 4000) {
        for (let i = 0; i < nodes.length; i++) for (let j = i + 1; j < nodes.length; j++) {
          if (find(nodes[i]) !== find(nodes[j]) && miles(ends.get(nodes[i]), ends.get(nodes[j])) <= GAP_MI) union(nodes[i], nodes[j]);
        }
      }
      // pieces joined by a run of unnamed links up to BRIDGE_MI long are one road
      const own = new Set(nodes);
      const deg = new Map();
      for (const l of links) for (const nd of [l.a, l.b]) deg.set(nd, (deg.get(nd) || 0) + 1);
      for (const start of nodes) {
        // only from the dead ends of a piece
        if (!unnamed.has(start) || deg.get(start) !== 1) continue;
        const dist0 = new Map([[start, 0]]);
        const queue = [start];
        while (queue.length) {
          const u = queue.shift();
          for (const [v, len] of unnamed.get(u) || []) {
            const d = dist0.get(u) + len;
            if (d > BRIDGE_MI || (dist0.has(v) && dist0.get(v) <= d)) continue;
            dist0.set(v, d);
            if (own.has(v)) { union(start, v); continue; }
            queue.push(v);
          }
        }
      }
      const comps = d3.groups(links, (l) => find(l.a));
      const pieces = comps.map(([, ls]) => {
        const len = d3.sum(ls, (l) => l.length_mi || 0);
        const dl = d3.rollups(ls, (v) => d3.sum(v, (l) => l.length_mi || 0), (l) => dist.get(l.id) || "");
        const main = dl.sort((a, b) => b[1] - a[1])[0];
        return { links: new Set(ls.map((l) => l.id)), length_mi: len, district: main ? main[0] : "", fclass: d3.rollups(ls, (v) => d3.sum(v, (l) => l.length_mi || 0), (l) => l.fclass).sort((a, b) => b[1] - a[1])[0][0] };
      }).filter((pc) => pc.length_mi >= 0.5);
      const title = titleCase(n);
      for (const pc of pieces) {
        const label = pieces.length > 1 && pc.district ? `${title}, ${ctx.label("district", pc.district)}` : title;
        out.push(Object.assign(pc, { id: label, label }));
      }
    }
    // keep labels unique when two pieces of a name sit in the same district
    const seen = new Map();
    for (const c of out) { const k = seen.get(c.label) || 0; seen.set(c.label, k + 1); if (k) { c.label += " " + (k + 1); c.id = c.label; } }
    corridorCache.set(sg.id, out);
    return out;
  }
  function titleCase(n) {
    return n.split(" ").map((w) => (/^(I|US|SR)-\d+/.test(w) || /^\d/.test(w) ? w : w.charAt(0) + w.slice(1).toLowerCase())).join(" ");
  }
  function corridorMeasures(ctx, pkg, period, cls) {
    const rows = linkRows(pkg, period), sg = geomOf(ctx, pkg);
    if (!rows || !sg) return null;
    const cs = corridors(ctx, sg);
    const of = new Map();
    for (const c of cs) for (const id of c.links) of.set(id, c);
    const out = new Map(cs.map((c) => [c.id, { c, vmt: 0, vht: 0, vhd: 0 }]));
    for (const r of rows) {
      const c = of.get(r.link_id);
      if (!c) continue;
      const sh = classShare(r, cls), m = out.get(c.id);
      m.vmt += (r.vmt || 0) * sh; m.vht += (r.vht || 0) * sh; m.vhd += (r.vhd || 0) * sh;
    }
    for (const m of out.values()) m.speed = m.vht ? m.vmt / m.vht : null;
    return out;
  }
  const CMEAS = [{ value: "vmt", label: "VMT", format: "int" }, { value: "vht", label: "VHT", format: "int" }, { value: "vhd", label: "Vehicle hours of delay", format: "int" }, { value: "speed", label: "Average speed (mph)", format: "dec1" }];

  A.renderCorridors = function (p, spec, ctx, vstate, rerender) {
    if (!ctx.scen.hasLinks) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    const rank = vstate.rank || "vmt";
    p.ctrls.append(A.select([{ value: "vmt", label: "VMT" }, { value: "vhd", label: "Delay" }], rank, (v) => { vstate.rank = v; rerender(); }, "Top 10 by"));
    const meas = CMEAS.find((m) => m.value === vstate.measure) || CMEAS[0];
    p.ctrls.append(A.select(CMEAS.map(({ value, label }) => ({ value, label })), meas.value, (v) => { vstate.measure = v; rerender(); }, "Show"));
    const cls = vstate.cls || "total";
    p.ctrls.append(A.select(CLASS_OPTS, cls, (v) => { vstate.cls = v; rerender(); }, "Vehicle class"));
    periodCtl(p, ctx, vstate, rerender);
    const hr = hasRefLinks(ctx);
    const mode = hr ? vstate.mode || ctx.mode || "scenario" : "scenario";
    p.ctrls.append(A.seg(A.MODES.map((m) => Object.assign({}, m, { disabled: m.value !== "scenario" && !hr })), mode, (v) => { vstate.mode = v; rerender(); }, "small"));
    p.ctrls.append(A.seg([{ value: "chart", label: "Chart" }, { value: "table", label: "Table" }], vstate.display || "chart", (v) => { vstate.display = v; rerender(); }, "small"));
    const S = corridorMeasures(ctx, ctx.scen, vstate.period, cls);
    const R = hr ? corridorMeasures(ctx, ctx.ref, vstate.period, cls) : null;
    if (!S) { p.body.append(A.el("div", { class: "empty-state", text: "No link results for this period." })); return; }
    const top = [...S.values()].sort((a, b) => b[rank] - a[rank]).slice(0, 10);
    const rows = top.map((m) => {
      const r = R && R.get(m.c.id);
      const sv = m[meas.value], rv = r ? r[meas.value] : null;
      return { keys: { corridor: m.c.label }, scen: sv, ref: rv, delta: sv != null && rv != null ? sv - rv : null, pct: sv != null && rv ? (sv - rv) / rv : null, status: r ? "both" : hr ? "scen_only" : "both", n: null };
    });
    const cctx = Object.assign({}, ctx, { mode, hasRef: hr, width: Math.max(320, p.body.clientWidth || 600), order: (dim, data) => data });
    if ((vstate.display || "chart") === "table") {
      const head = ["Corridor", "Main facility type", "Length (mi)", ctx.scenLabel].concat(hr ? [ctx.refLabel, "Δ", "%Δ"] : []);
      const tbl = A.el("table", { class: "tbl" });
      tbl.append(A.el("thead", null, A.el("tr", null, head.map((h) => A.el("th", { text: h })))));
      const tb = A.el("tbody");
      const csv = [head];
      top.forEach((m, i) => {
        const r = rows[i];
        const cells = [m.c.label, ctx.label("fclass", m.c.fclass), A.fmt(m.c.length_mi, "dec1"), A.fmt(r.scen, meas.format)].concat(hr ? [A.fmt(r.ref, meas.format), r.delta == null ? "–" : A.fmtDelta(r.delta, meas.format), r.pct == null ? "–" : A.fmtPct(r.pct)] : []);
        csv.push(cells);
        tb.append(A.el("tr", null, cells.map((c, k) => A.el("td", { class: k === 0 ? "dim" : null, text: c }))));
      });
      tbl.append(tb);
      p.body.append(A.el("div", { class: "tbl-wrap" }, tbl));
      p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download("key_corridors.csv", csv.map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(",")).join("\n")) }));
    } else {
      p.body.append(A.chartBar(rows, { y: "corridor", format: meas.format, sort: "order", marginLeft: 210 }, cctx));
    }
    p.foot.append(A.el("span", { text: `Corridors group links by road name, both directions together (managed lanes join their freeway when named). A road continues through unnamed links (up to ${BRIDGE_MI_TXT} miles) and gaps under ${GAP_MI} mile; it splits only where it is discontinuous, and the pieces are named by district. Unnamed links are not in any corridor. Ranked in ${ctx.scenLabel}.` }));
  };

  A.renderCorridorSankey = function (p, spec, ctx, vstate, rerender) {
    if (!ctx.scen.hasLinks) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    const cls = vstate.cls || "total";
    p.ctrls.append(A.select(CLASS_OPTS, cls, (v) => { vstate.cls = v; rerender(); }, "Vehicle class"));
    periodCtl(p, ctx, vstate, rerender);
    const N = vstate.n || 10;
    p.ctrls.append(A.select([10, 15].map((v) => ({ value: v, label: "Top " + v })), N, (v) => { vstate.n = +v; rerender(); }, "Corridors"));
    if (!hasRefLinks(ctx)) { p.body.append(A.el("div", { class: "empty-state", text: "Pick a reference scenario with highway results to compare corridor delay." })); return; }
    const S = corridorMeasures(ctx, ctx.scen, vstate.period, cls), R = corridorMeasures(ctx, ctx.ref, vstate.period, cls);
    if (!S || !R) { p.body.append(A.el("div", { class: "empty-state", text: "No link results for this period in both runs." })); return; }
    const topIds = (M) => [...M.values()].sort((a, b) => b.vhd - a.vhd).slice(0, N).map((m) => m.c.id);
    const ids = [...new Set(topIds(R).concat(topIds(S)))];
    const val = (M, id) => (M.get(id) ? M.get(id).vhd : 0);
    const left = ids.slice().sort((a, b) => val(R, b) - val(R, a)), right = ids.slice().sort((a, b) => val(S, b) - val(S, a));
    if (A.displaySeg(p, vstate, rerender)) {
      const lab = (id) => (S.get(id) || R.get(id)).c.label;
      const rows = right.map((id) => { const s = val(S, id), r = val(R, id); return [lab(id), [A.fmt(r, "int"), Math.round(r)], left.indexOf(id) + 1, [A.fmt(s, "int"), Math.round(s)], right.indexOf(id) + 1, [A.fmtDelta(s - r, "int"), Math.round(s - r)], r ? [A.fmtPct((s - r) / r), ((s - r) / r).toFixed(4)] : "–"]; });
      A.dataTable(p, ["Corridor", `Delay, ${ctx.refLabel} (veh-h)`, `Rank, ${ctx.refLabel}`, `Delay, ${ctx.scenLabel} (veh-h)`, `Rank, ${ctx.scenLabel}`, "Change", "% change"], rows, { file: "corridor_delay", caption: spec.title });
      return;
    }
    const W = Math.max(300, p.body.clientWidth || 900), labW = W < 640 ? 120 : 230, nodeW = 10, gap = 5;
    const totL = d3.sum(left, (id) => val(R, id)), totR = d3.sum(right, (id) => val(S, id));
    const H = Math.max(320, ids.length * 26 + 30);
    const scale = (H - 30 - gap * (ids.length - 1)) / Math.max(totL, totR, 1);
    const place = (list, M) => { let y = 10; const pos = new Map(); for (const id of list) { const h = Math.max(1.5, val(M, id) * scale); pos.set(id, { y, h }); y += h + gap; } return pos; };
    const PL = place(left, R), PR = place(right, S);
    const x0 = labW, x1 = W - labW;
    const color = d3.scaleOrdinal(ids, d3.schemeTableau10.concat(d3.schemeSet3));
    const svg = d3.create("svg").attr("width", W).attr("height", H).attr("class", "chart sankey");
    const xa = x0 + nodeW, xb = x1, xm = (xa + xb) / 2;
    const band = (id) => {
      const a = PL.get(id), b = PR.get(id);
      return `M${xa},${a.y}C${xm},${a.y} ${xm},${b.y} ${xb},${b.y}L${xb},${b.y + b.h}C${xm},${b.y + b.h} ${xm},${a.y + a.h} ${xa},${a.y + a.h}Z`;
    };
    const label = (id) => (S.get(id) || R.get(id)).c.label;
    const tip = (id) => {
      const s = val(S, id), r = val(R, id);
      return `<h5>${A.esc(label(id))}</h5><table><tr><td class="k">${A.esc(ctx.refLabel)}</td><td>${A.fmt(r, "int")} veh-h · rank ${left.indexOf(id) + 1}</td></tr><tr><td class="k">${A.esc(ctx.scenLabel)}</td><td>${A.fmt(s, "int")} veh-h · rank ${right.indexOf(id) + 1}</td></tr><tr><td class="k">Change</td><td>${A.fmtDelta(s - r, "int")}${r ? " (" + A.fmtPct((s - r) / r) + ")" : ""}</td></tr></table>`;
    };
    svg.append("g").selectAll("path").data(ids).join("path").attr("d", band).attr("fill", color).attr("fill-opacity", 0.5)
      .on("mousemove", (e, id) => A.showTip(tip(id), e.clientX, e.clientY)).on("mouseleave", A.hideTip)
      .on("mouseenter", function () { d3.select(this).attr("fill-opacity", 0.8); }).on("mouseout", function () { d3.select(this).attr("fill-opacity", 0.5); });
    const side = (list, pos, M, x, anchor, tx) => {
      const g = svg.append("g");
      g.selectAll("rect").data(list).join("rect").attr("x", x).attr("y", (id) => pos.get(id).y).attr("width", nodeW).attr("height", (id) => pos.get(id).h).attr("fill", color);
      const ys = A.spreadLabels(list.map((id) => pos.get(id).y + pos.get(id).h / 2), 13, 10, H - 18);
      g.selectAll("text").data(list).join("text").attr("x", tx).attr("y", (id, i) => ys[i]).attr("dy", "0.35em").attr("text-anchor", anchor).attr("class", "sankey-label")
        .text((id, i) => `${i + 1}. ${A.fitText(label(id), labW - 60, 12)} ${A.fmt(val(M, id), "compact")}`);
    };
    side(left, PL, R, x0, "end", x0 - 6);
    side(right, PR, S, x1, "start", x1 + nodeW + 6);
    svg.append("text").attr("x", x0 + nodeW / 2).attr("y", H - 2).attr("text-anchor", "middle").attr("class", "axis-title").text(ctx.refLabel);
    svg.append("text").attr("x", x1 + nodeW / 2).attr("y", H - 2).attr("text-anchor", "middle").attr("class", "axis-title").text(ctx.scenLabel);
    p.body.append(svg.node());
    p.foot.append(A.el("span", { text: `The top ${N} corridors by vehicle-hours of delay in either run, most congested at the top on each side; band ends are each run's delay (one scale for both sides).` }));
  };

  // ---------------------------------------------------------------- overloading diagnostics
  const OVER = [{ lo: 1.0, hi: 1.1, label: "1.00–1.10" }, { lo: 1.1, hi: 1.25, label: "1.10–1.25" }, { lo: 1.25, hi: 1.5, label: "1.25–1.50" }, { lo: 1.5, hi: Infinity, label: "over 1.50" }];
  function overload(ctx, pkg, period) {
    const rows = linkRows(pkg, period), sg = geomOf(ctx, pkg);
    if (!rows || !sg) return null;
    const bands = OVER.map((b) => ({ b, n: 0, lane_mi: 0, vmt: 0 }));
    const byF = new Map(), worst = [];
    let vmtAll = 0, laneAll = 0;
    for (const r of rows) {
      const l = sg.byId.get(r.link_id);
      if (!l || SKIP_FCLASS.has(l.fclass)) continue;
      vmtAll += r.vmt || 0;
      laneAll += r.lanes && l.length_mi ? r.lanes * l.length_mi : 0;
      if (!(r.vc > 1)) continue;
      const k = OVER.findIndex((b) => r.vc >= b.lo && r.vc < b.hi);
      const B = bands[k];
      B.n += 1; B.vmt += r.vmt || 0; B.lane_mi += r.lanes && l.length_mi ? r.lanes * l.length_mi : 0;
      if (!byF.has(l.fclass)) byF.set(l.fclass, OVER.map(() => 0));
      byF.get(l.fclass)[k] += 1;
      worst.push({ r, l });
    }
    worst.sort((a, b) => b.r.vc - a.r.vc);
    return { bands, byF, worst: worst.slice(0, 15), vmtAll, laneAll };
  }
  A.renderOverloading = function (p, spec, ctx, vstate, rerender) {
    if (!ctx.scen.hasLinks) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    if (vstate.period == null && ctx.scen.links.h17) vstate.period = "h17";      // the busiest hour, not the daily maximum
    periodCtl(p, ctx, vstate, rerender);
    const hr = hasRefLinks(ctx);
    const S = overload(ctx, ctx.scen, vstate.period), R = hr ? overload(ctx, ctx.ref, vstate.period) : null;
    if (!S) { p.body.append(A.el("div", { class: "empty-state", text: "No link results for this period." })); return; }
    const grid = A.el("div", { class: "over-grid" });
    // severity table
    const t1 = A.el("table", { class: "tbl" });
    t1.append(A.el("thead", null, A.el("tr", null, ["V/C", "Link directions", "Lane miles", "VMT", "Share of VMT"].concat(R ? [`Link directions (${ctx.refLabel})`] : []).map((h) => A.el("th", { text: h })))));
    const tb1 = A.el("tbody");
    S.bands.forEach((B, i) => {
      tb1.append(A.el("tr", null, [B.b.label, A.fmt(B.n, "int"), A.fmt(B.lane_mi, "dec1"), A.fmt(B.vmt, "int"), A.fmt(S.vmtAll ? (100 * B.vmt) / S.vmtAll : 0, "dec2") + "%"].concat(R ? [A.fmt(R.bands[i].n, "int")] : []).map((c, k) => A.el("td", { class: k === 0 ? "dim" : null, text: c }))));
    });
    const tot = { n: d3.sum(S.bands, (b) => b.n), lane: d3.sum(S.bands, (b) => b.lane_mi), vmt: d3.sum(S.bands, (b) => b.vmt) };
    tb1.append(A.el("tr", { class: "total" }, ["Over capacity", A.fmt(tot.n, "int"), A.fmt(tot.lane, "dec1"), A.fmt(tot.vmt, "int"), A.fmt(S.vmtAll ? (100 * tot.vmt) / S.vmtAll : 0, "dec2") + "%"].concat(R ? [A.fmt(d3.sum(R.bands, (b) => b.n), "int")] : []).map((c, k) => A.el("td", { class: k === 0 ? "dim" : null, text: c }))));
    t1.append(tb1);
    // by facility type
    const t2 = A.el("table", { class: "tbl" });
    t2.append(A.el("thead", null, A.el("tr", null, ["Facility type"].concat(OVER.map((b) => b.label)).map((h) => A.el("th", { text: h })))));
    const tb2 = A.el("tbody");
    for (const f of ctx.domain("fclass", [...S.byF.keys()])) tb2.append(A.el("tr", null, [ctx.label("fclass", f)].concat(S.byF.get(f).map((v) => A.fmt(v, "int"))).map((c, k) => A.el("td", { class: k === 0 ? "dim" : null, text: c }))));
    t2.append(tb2);
    grid.append(A.el("div", null, [A.el("h4", { text: `Links over capacity by severity (${ctx.scenLabel})` }), A.el("div", { class: "tbl-wrap" }, t1)]),
                A.el("div", null, [A.el("h4", { text: "Link directions over capacity by facility type" }), A.el("div", { class: "tbl-wrap" }, S.byF.size ? t2 : A.el("div", { class: "empty-state", text: "None." }))]));
    p.body.append(grid);
    // the most overloaded links
    if (S.worst.length) {
      const dist = linkDistricts(ctx, geomOf(ctx, ctx.scen));
      const t3 = A.el("table", { class: "tbl" });
      t3.append(A.el("thead", null, A.el("tr", null, ["Link", "Name", "Facility type", "District", "Dir", "V/C", "Volume", "Capacity"].map((h) => A.el("th", { text: h })))));
      const tb3 = A.el("tbody");
      for (const { r, l } of S.worst) tb3.append(A.el("tr", null, [String(l.id), l.name || "–", ctx.label("fclass", l.fclass), dist.get(l.id) ? ctx.label("district", dist.get(l.id)) : "–", r.dir, A.fmt(r.vc, "dec2"), A.fmt(r.vol_total, "int"), r.capacity ? A.fmt(r.capacity, "int") : "–"].map((c, k) => A.el("td", { class: k < 2 ? "dim" : null, text: c }))));
      t3.append(tb3);
      p.body.append(A.el("h4", { text: "Most overloaded link directions", style: "margin-top:14px" }), A.el("div", { class: "tbl-wrap" }, t3));
    }
    const severe = S.bands[3].n, share = S.vmtAll ? tot.vmt / S.vmtAll : 0;
    const level = severe === 0 && share < 0.01 ? "ok" : share >= 0.05 ? "bad" : "warn";
    const msg = level === "ok" ? "Little overloading in this period."
      : level === "bad" ? `${A.fmt(100 * share, "dec1")}% of VMT is on links over capacity: widespread overloading can mean the scenario's demand is not feasible on this network.`
      : `${A.fmt(severe, "int")} link directions are over 1.5 V/C.`;
    p.body.append(A.el("div", { class: "over-note " + level }, [
      A.el("b", { text: msg + " " }),
      A.el("span", { text: "Isolated, severe overloading often points to network design or coding issues (missing lanes, capacity, connections). Significant, widespread overloading can indicate the scenario is infeasible. Use caution interpreting results in these cases, and consider dynamic traffic assignment (DTA), which holds queues and does not load more traffic onto a link than it can carry." }),
    ]));
    p.foot.append(A.el("span", { text: "Static assignment lets V/C exceed 1. Daily V/C is the highest period V/C. Centroid connectors excluded." }));
  };
})(window.ABMD || (window.ABMD = {}));
