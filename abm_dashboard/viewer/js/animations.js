/* "The day in motion" tab.
   - anim_population_3d: people present in each half-mile hex, hour by hour, as 3D columns (ActivityViz style).
   - anim_day_in_life ("Time use"): dots, each 0.1% of the selected group, gathering at activity bubbles
     every 15 minutes, from the aggregate time-use tables (after "A Day in the Life of Americans",
     flowingdata.com 2015).
   - anim_dots_map: the same sampled people moving on the map, colored by current activity; travel is a
     straight line between the two places.
   All share one clock: play / pause, speed, and a slider over the model's day (DaySim 3 AM to 3 AM). */
(function (A) {
  "use strict";

  const clock = (m) => {
    const t = ((Math.round(m) % 1440) + 1440) % 1440, h = Math.floor(t / 60), mm = t % 60;
    return (h % 12 || 12) + ":" + String(mm).padStart(2, "0") + (h < 12 ? " AM" : " PM");
  };
  const actCats = () => A.TIME_USE.ACTIVITY;
  const actColor = new Map();
  function colorOf(activity) {
    if (!actColor.size) for (const c of actCats()) actColor.set(c.id, c.color);
    return actColor.get(activity) || "#b9b8ae";
  }

  /** Play / pause, speed and time slider. onTime(minute) is called on every change.
   *  opts.step: if set, the clock moves in discrete steps of that many minutes and holds at each
   *  (like "A Day in the Life"); speed is then seconds per step. Otherwise it runs continuously,
   *  speed in simulated minutes per second. */
  function timeControl(box, opts, onTime) {
    const from = opts.from, to = opts.to, step = opts.step || 0;
    let t = opts.start != null ? opts.start : from, playing = false, last = null, acc = 0;
    let speed = step ? (opts.hold || 0.6) : (opts.speed || 60);
    const btn = A.el("button", { type: "button", class: "anim-play", text: "▶ Play" });
    const range = A.el("input", { type: "range", min: from, max: to - (step || 1), step: step || 1, value: t, class: "anim-range", "aria-label": "Time of day" });
    const label = A.el("span", { class: "anim-clock", text: clock(t) });
    const speeds = step
      ? [{ value: 1.2, label: "Slow" }, { value: 0.6, label: "Medium" }, { value: 0.3, label: "Fast" }]
      : [{ value: 30, label: "½ hour / s" }, { value: 60, label: "1 hour / s" }, { value: 120, label: "2 hours / s" }];
    const sp = A.select(speeds, speed, (v) => { speed = +v; }, "Speed");
    box.append(A.el("div", { class: "anim-ctrl" }, [btn, label, range, sp]));
    const set = (v) => { t = v; range.value = String(Math.floor(t)); label.textContent = clock(t) + (step ? "–" + clock(t + step) : ""); range.setAttribute("aria-valuetext", label.textContent); onTime(t); };
    // a text summary of the current step for screen readers, when the user steps or pauses (WCAG 1.1.1)
    const say = () => { if (opts.describe) A.announce(label.textContent + ": " + opts.describe(t)); };
    const frame = (ts) => {
      if (!playing) return;
      if (last != null) {
        const dt = (ts - last) / 1000;
        if (step) {
          acc += dt;
          if (acc >= speed) { acc = 0; set(t + step >= to ? from : t + step); }
        } else {
          let v = t + dt * speed;
          if (v >= to) v = from;
          set(v);
        }
      }
      last = ts;
      requestAnimationFrame(frame);
    };
    btn.addEventListener("click", () => {
      playing = !playing;
      btn.textContent = playing ? "❚❚ Pause" : "▶ Play";
      if (!playing) say();
      last = null; acc = 0;
      if (playing) requestAnimationFrame(frame);
    });
    range.addEventListener("input", () => set(step ? from + Math.floor((+range.value - from) / step) * step : +range.value));
    range.addEventListener("change", say);
    set(step ? from + Math.floor((t - from) / step) * step : t);
    return { stop: () => { playing = false; }, get t() { return t; } };
  }

  /** Sampled days -> [{id, type, ep: [{s, e, loc, act, lon, lat}]}] with travel legs given the two ends. */
  function samplePeople(pkg, limit, table) {
    const t = pkg && pkg.tables[table || "day_sample"];
    if (!t) return null;
    const by = new Map();
    for (const r of t.rows) {
      let p = by.get(r.person_id);
      if (!p) { p = { id: r.person_id, type: r.person_type, ep: [] }; by.set(r.person_id, p); }
      p.ep.push({ s: +r.start_min, e: +r.end_min, loc: r.location, act: r.activity, lon: r.lon == null ? null : +r.lon, lat: r.lat == null ? null : +r.lat });
    }
    let people = [...by.values()];
    for (const p of people) {
      p.ep.sort((a, b) => a.s - b.s);
      // merge pieces split only by companionship changes
      const m = [];
      for (const e of p.ep) {
        const q = m[m.length - 1];
        if (q && q.act === e.act && q.loc === e.loc && q.lon === e.lon && q.lat === e.lat && Math.abs(q.e - e.s) < 0.01) q.e = e.e;
        else m.push(Object.assign({}, e));
      }
      // travel legs move between the stay before and the stay after
      for (let i = 0; i < m.length; i++) {
        if (m[i].lon != null) continue;
        let a = i - 1, b = i + 1;
        while (a >= 0 && m[a].lon == null) a--;
        while (b < m.length && m[b].lon == null) b++;
        m[i].from = a >= 0 ? [m[a].lon, m[a].lat] : null;
        m[i].to = b < m.length ? [m[b].lon, m[b].lat] : null;
      }
      p.ep = m;
    }
    people.sort((a, b) => (a.id < b.id ? -1 : 1));
    if (limit && people.length > limit) people = people.filter((_, i) => i % Math.ceil(people.length / limit) === 0);
    return people;
  }

  function episodeAt(p, t) {
    let lo = 0, hi = p.ep.length - 1;
    while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (p.ep[mid].s <= t) lo = mid; else hi = mid - 1; }
    return p.ep[lo];
  }

  function pkgFor(ctx, vstate) {
    return vstate.which === "reference" && ctx.ref && ctx.ref.kind === "model" ? ctx.ref : ctx.scen;
  }
  /** Scenario / reference switch; the reference is offered only when it carries the table
   *  (a single-file report may embed animation tables for the current run only). */
  function whichControl(p, ctx, vstate, rerender, table) {
    if (!(ctx.ref && ctx.ref.kind === "model")) return;
    const ok = !table || !!ctx.ref.tables[table];
    if (!ok) vstate.which = "scenario";
    p.ctrls.append(A.seg([{ value: "scenario", label: ctx.scenLabel },
      { value: "reference", label: ctx.refLabel, disabled: !ok, title: ok ? null : "Not embedded in this report: open the folder version" }],
      vstate.which || "scenario", (v) => { vstate.which = v; rerender(); }, "small"));
  }

  // ---------------------------------------------------------------- 3D daytime population
  A.renderPopulation3D = function (p, spec, ctx, vstate, rerender) {
    whichControl(p, ctx, vstate, rerender, spec.source || "presence_by_hex_hour");
    const pkg = pkgFor(ctx, vstate);
    const t = pkg.tables[spec.source || "presence_by_hex_hour"];
    const lvl = (ctx.lib.project.area_geometry || {}).hex;
    const geo = lvl && ctx.lib.geometry[lvl.id];
    if (!t || !geo) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no hex presence table or the library has no hex grid." })); return; }
    const slots = [...new Set(t.rows.map((r) => +r.slot))].sort((a, b) => a - b);
    const byHex = new Map();
    for (const r of t.rows) {
      let h = byHex.get(String(r.hex));
      if (!h) { h = new Array(slots.length).fill(0); byHex.set(String(r.hex), h); }
      h[slots.indexOf(+r.slot)] = r.persons || 0;
    }
    const max = d3.max([...byHex.values()], (h) => d3.max(h)) || 1;
    if (A.displaySeg(p, vstate, rerender, "Map")) {
      const rows = [...byHex].sort((a, b) => d3.max(b[1]) - d3.max(a[1])).map(([hx, h]) => [hx].concat(h.map((v) => [A.fmt(v, "int"), Math.round(v)]), [[A.fmt(d3.max(h), "int"), Math.round(d3.max(h))]]));
      A.dataTable(p, [(lvl && lvl.label) || "Hexagon"].concat(slots.map((s) => clock(s)), ["Peak"]), rows, { file: "population_by_hex_hour", limit: 200, caption: spec.title + ": people present by hour" });
      p.foot.append(A.el("span", { text: "Hexagons with the most people at their busiest hour first." }));
      return;
    }
    // height scale: logarithmic by default (a few downtown hexes would otherwise flatten the rest)
    // height scales: share of the busiest hex-hour under each transform. "Blended" averages the linear
    // and log shares, so big centres still stand out while small places stay visible.
    const SCALES = { blend: "Blended (linear + log)", sqrt: "Square root", log: "Logarithmic", linear: "Linear" };
    if (!SCALES[vstate.hscale]) vstate.hscale = SCALES[spec.scale] ? spec.scale : "blend";
    // metres for the busiest hex-hour (lower on the log scale, where most hexes reach half of it),
    // times the user's height factor
    const hx = vstate.hfactor || 1;
    const scaleH = hx * (spec.maxHeight || { linear: 14000, sqrt: 12000, blend: 12000, log: 6000 }[vstate.hscale]);
    const frac = (v) => {
      const lin = v / max, lg = Math.log1p(v) / Math.log1p(max);
      return vstate.hscale === "linear" ? lin : vstate.hscale === "log" ? lg : vstate.hscale === "sqrt" ? Math.sqrt(lin) : 0.5 * (lin + lg);
    };
    const lmax = Math.log1p(max);
    const feats = [];
    for (const f of geo.features) {
      const h = byHex.get(String(f.properties.id));
      if (!h) continue;
      const props = { id: f.properties.id };
      h.forEach((v, i) => {
        props["h" + i] = Math.round(frac(v) * scaleH);
        props["c" + i] = A.seqColor(0.12 + 0.88 * frac(v));
        props["v" + i] = Math.round(v);
      });
      feats.push({ type: "Feature", properties: props, geometry: f.geometry });
    }
    const wrap = A.el("div", { class: "map-wrap tall" });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    wrap.append(mapDiv, legend);
    const ctlBox = A.el("div");
    p.body.append(ctlBox, wrap);
    p.ctrls.append(A.select(Object.entries(SCALES).map(([value, label]) => ({ value, label })), vstate.hscale,
      (v) => { vstate.hscale = v; rerender(); }, "Height scale"));
    const hsl = A.el("input", { type: "range", min: "0.25", max: "4", step: "0.25", value: String(hx), "aria-label": "Height", style: "width:100px" });
    const hval = A.el("span", { class: "dim", text: "×" + hx });
    hsl.addEventListener("input", () => { hval.textContent = "×" + hsl.value; });
    hsl.addEventListener("change", () => { vstate.hfactor = +hsl.value; rerender(); });
    p.ctrls.append(A.el("label", { class: "ctl" }, [A.el("span", { text: "Height" }), hsl, hval]));
    legend.innerHTML = `<h4>People present</h4><div class="ramp" style="background:linear-gradient(90deg,${A.SEQ.join(",")})"></div>
      <div class="ticks"><span>0</span><span>${A.fmt(max, "compact")} per hex</span></div><div class="row" style="color:var(--muted)">${SCALES[vstate.hscale]} height and color scale</div><div class="row" style="color:var(--muted)">${A.esc((lvl && lvl.label) || (ctx.lib.project.labels || {}).hex || "Hexagons")}; height and color by people at home or at an activity (not traveling)</div>`;
    const mp = ctx.lib.project.map || {};
    const home = { center: mp.center || [-121.35, 38.62], zoom: 9.2, pitch: 52, bearing: -18 };
    const vs = Object.assign({}, vstate, { camera: vstate.camera3d || null });
    A.makeMap(mapDiv, ctx.lib, vs, null, { tilt: true, home }).then((map) => {
      ctx.onCleanup(() => { map.remove(); ctl && ctl.stop(); });
      map.on("moveend", () => { vstate.camera3d = { center: map.getCenter().toArray(), zoom: map.getZoom(), pitch: map.getPitch(), bearing: map.getBearing() }; });
      map.addSource("hex3d", { type: "geojson", data: { type: "FeatureCollection", features: feats } });
      map.addLayer({ id: "hex3d", type: "fill-extrusion", source: "hex3d",
        paint: { "fill-extrusion-height": ["get", "h0"], "fill-extrusion-color": ["get", "c0"], "fill-extrusion-opacity": 0.9,
                 "fill-extrusion-height-transition": { duration: 450 } } });
      A.addBoundaries(map, ctx.lib);
      let k = -1;
      ctl = timeControl(ctlBox, { from: slots[0], to: slots[slots.length - 1] + 60, start: 720, step: 60, hold: 0.6 }, (tm) => {
        const i = Math.max(0, Math.min(slots.length - 1, Math.floor((tm - slots[0]) / 60)));
        if (i === k) return;
        k = i;
        map.setPaintProperty("hex3d", "fill-extrusion-height", ["get", "h" + i]);
        map.setPaintProperty("hex3d", "fill-extrusion-color", ["get", "c" + i]);
      });
      map.on("mousemove", "hex3d", (e) => A.showTip(`<h5>Hex ${A.esc(e.features[0].properties.id)}</h5><div>${A.fmt(e.features[0].properties["v" + Math.max(k, 0)], "int")} people at ${clock(slots[Math.max(k, 0)] + 30)}</div>`, e.originalEvent.clientX, e.originalEvent.clientY));
      map.on("mouseleave", "hex3d", A.hideTip);
    });
    let ctl = null;
    p.foot.append(A.el("span", { text: "Tilt and turn the view with the buttons on the map, by dragging with the right mouse button (or Ctrl + drag), or with Shift + arrow keys when the map has focus." }));
  };

  // ---------------------------------------------------------------- time use (dots)
  // Activities clockwise from the top; the two traveling activities sit in the middle. "Other" is left out.
  const RING = ["home_with_others", "home_alone", "work_at_home", "work", "school", "univ", "escort", "pers_bus", "shop", "meal", "social_rec"];
  const MIDDLE = ["commuting", "other_travel"];

  /** Dot counts per activity for every 15-minute slot: one dot per 0.1% of the group (largest
   *  remainder, so each slot has exactly N dots), from the aggregate time-use tables. */
  function slotCounts(pkg, group, N) {
    const src = group.startsWith("home_county=") ? "time_use_by_slot_county" : "time_use_by_slot_person_type";
    const t = pkg && (pkg.tables[src] || pkg.tables.time_use_by_slot_person_type || pkg.tables.time_use_by_slot_county);
    if (!t) return null;
    const by = new Map();
    for (const r of t.rows) {
      if (group !== "all") { const i = group.indexOf("="); if (String(r[group.slice(0, i)]) !== group.slice(i + 1)) continue; }
      let m = by.get(+r.slot);
      if (!m) { m = new Map(); by.set(+r.slot, m); }
      m.set(r.activity, (m.get(r.activity) || 0) + (r.persons || 0));
    }
    const out = new Map();
    for (const [slot, m] of by) {
      const tot = d3.sum([...m.values()]) || 1;
      const raw = [...m].map(([a, v]) => ({ a, x: (v / tot) * N }));
      const base = raw.map((d) => ({ a: d.a, n: Math.floor(d.x), f: d.x - Math.floor(d.x) }));
      let left = N - d3.sum(base, (d) => d.n);
      for (const d of base.slice().sort((p, q) => q.f - p.f)) { if (left <= 0) break; d.n += 1; left -= 1; }
      out.set(slot, new Map(base.map((d) => [d.a, d.n])));
    }
    return out;
  }

  A.renderDayInLife = function (p, spec, ctx, vstate, rerender) {
    whichControl(p, ctx, vstate, rerender, "time_use_by_slot_person_type");
    const pkg = pkgFor(ctx, vstate);
    const pt = pkg.tables.time_use_by_slot_person_type, cy = pkg.tables.time_use_by_slot_county;
    if (!pt && !cy) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no time-of-day activity tables." })); return; }
    // the same "People" choices as the time-use donut
    const opts = [{ value: "all", label: "Everyone" }];
    if (pt) for (const v of ctx.domain("person_type", pt.rows.map((r) => r.person_type))) opts.push({ value: "person_type=" + v, label: "Person type: " + ctx.label("person_type", v) });
    if (cy) for (const v of ctx.domain("home_county", cy.rows.map((r) => r.home_county)).filter((v) => v !== "External")) opts.push({ value: "home_county=" + v, label: "Home county: " + ctx.label("home_county", v) });
    if (!opts.some((o) => o.value === vstate.group)) vstate.group = "all";
    p.ctrls.append(A.select(opts, vstate.group, (v) => { vstate.group = v; rerender(); }, "People"));
    const N = spec.dots || 1000;
    const counts = slotCounts(pkg, vstate.group, N);
    const slots = [...counts.keys()].sort((a, b) => a - b);
    const cats = new Map(actCats().map((c) => [c.id, c]));
    if (A.displaySeg(p, vstate, rerender)) {
      const fine = slotCounts(pkg, vstate.group, 100000);
      const ids = RING.concat(MIDDLE).filter((id) => cats.has(id));
      const rows = slots.map((s) => [clock(s)].concat(ids.map((id) => { const v = (fine.get(s).get(id) || 0) / 1000; return [A.fmt(v, "dec1") + "%", v.toFixed(3)]; })));
      A.dataTable(p, ["Time (15 minutes from)"].concat(ids.map((id) => cats.get(id).label)), rows, { file: "day_in_the_life", caption: spec.title });
      return;
    }
    const W = Math.max(560, Math.min(1000, p.body.clientWidth || 900)), H = Math.round(W * 0.64);
    const cv = A.el("canvas", { class: "dil-canvas", width: W * 2, height: H * 2, style: `width:${W}px;height:${H}px` });
    const ctlBox = A.el("div");
    p.body.append(ctlBox, cv);
    const g = cv.getContext("2d");
    g.scale(2, 2);
    // room above for the top bubble (at home with others holds most dots at night) and its label
    const C = { x: W / 2, y: H / 2 + 34 }, R = { x: W * 0.4, y: H * 0.34 };
    const nodes = new Map();
    RING.forEach((id, i) => {
      const a = -Math.PI / 2 + (i / RING.length) * 2 * Math.PI;
      nodes.set(id, { id, c: cats.get(id), x: C.x + R.x * Math.cos(a), y: C.y + R.y * Math.sin(a) });
    });
    MIDDLE.forEach((id, i) => nodes.set(id, { id, c: cats.get(id), x: C.x + (i ? 1 : -1) * W * 0.09, y: C.y }));
    // Dots keep their activity from one step to the next where they can; only the change moves.
    const rand = d3.randomLcg(7);
    const dots = d3.range(N).map(() => ({ act: null, x: C.x, y: C.y, ang: rand() * 2 * Math.PI, rad: Math.sqrt(rand()) }));
    const assign = (cm) => {
      const need = new Map(cm);
      const free = [];
      for (const d of dots) {
        const k = need.get(d.act) || 0;
        if (d.act != null && k > 0) need.set(d.act, k - 1); else free.push(d);
      }
      for (const [a, k] of need) for (let j = 0; j < k && free.length; j++) free.pop().act = a;
    };
    let shown = -1;
    const at = (tm) => {
      const i = Math.max(0, d3.bisectRight(slots, tm) - 1);
      if (i === shown) return;
      // replay from the start so a jump with the slider gives the same state as playing to it
      if (i < shown || shown < 0) { for (const d of dots) d.act = null; shown = -1; }
      for (let j = shown + 1; j <= i; j++) assign(counts.get(slots[j]));
      shown = i;
    };
    const draw = () => {
      const cnt = new Map();
      for (const d of dots) cnt.set(d.act, (cnt.get(d.act) || 0) + 1);
      g.clearRect(0, 0, W, H);
      const rOf = (k) => 5 + 1.15 * Math.sqrt(k) * 2.8;
      for (const n of nodes.values()) { g.fillStyle = "#f1f3f2"; g.beginPath(); g.arc(n.x, n.y, rOf(cnt.get(n.id) || 0), 0, 2 * Math.PI); g.fill(); }
      for (const d of dots) {
        const n = nodes.get(d.act);
        if (!n) continue;                                   // "Other": not drawn
        const r = 1.15 * Math.sqrt(cnt.get(d.act) || 1) * 2.8 * d.rad;
        const tx = n.x + r * Math.cos(d.ang), ty = n.y + r * Math.sin(d.ang);
        d.x += (tx - d.x) * 0.1; d.y += (ty - d.y) * 0.1;
        g.fillStyle = n.c.color; g.beginPath(); g.arc(d.x, d.y, 2.3, 0, 2 * Math.PI); g.fill();
      }
      g.textAlign = "center";
      for (const n of nodes.values()) {
        const k = cnt.get(n.id) || 0, rr = rOf(k);
        const below = n.y >= C.y - 2 || MIDDLE.includes(n.id);
        const y0 = below ? Math.min(n.y + rr + 14, H - 16) : Math.max(n.y - rr - 18, 13);
        g.fillStyle = "#17252b"; g.font = `600 12px ${A.css("--font")}`; g.fillText(n.c.label, n.x, y0);
        g.fillStyle = "#4a585e"; g.font = `11px ${A.css("--font")}`; g.fillText(A.fmt((100 * k) / N, "dec1") + "%", n.x, y0 + 13);
      }
    };
    let raf = null;
    const loop = () => { draw(); raf = requestAnimationFrame(loop); };
    const describe = (tm) => {
      const i = Math.max(0, d3.bisectRight(slots, tm) - 1);
      return [...counts.get(slots[i])].filter(([a]) => cats.has(a)).sort((x, y) => y[1] - x[1]).slice(0, 4)
        .map(([a, n]) => `${cats.get(a).label} ${A.fmt((100 * n) / N, "dec1")}%`).join(", ");
    };
    const ctl = timeControl(ctlBox, { from: slots[0], to: slots[slots.length - 1] + 15, start: 420, step: 15, hold: 0.6, describe }, at);
    loop();
    ctx.onCleanup(() => { cancelAnimationFrame(raf); ctl.stop(); });
    p.foot.append(A.el("span", { text: `Each dot is 0.1% of ${(opts.find((o) => o.value === vstate.group) || opts[0]).label.replace(/^.*?: /, "").toLowerCase()}, from the whole simulated population (not a sample). Between steps, only the dots whose activity changes move; "Other" activities are not shown.` }));
  };

  // ---------------------------------------------------------------- moving dots on a map
  A.renderDotsMap = function (p, spec, ctx, vstate, rerender) {
    whichControl(p, ctx, vstate, rerender, "day_sample");
    // sample rate: a sample table (day_sample is about 1 in 500, day_sample_100 about 1 in 100) and every
    // k-th person in it; rates whose table is not in this package are listed but unavailable
    const pk = pkgFor(ctx, vstate);
    const rates = (spec.samples || [{ label: "1 in 500 residents", every: 1 }, { label: "1 in 1,000", every: 2 }, { label: "1 in 2,500", every: 5 }])
      .map((r, i) => Object.assign({ key: String(i), source: "day_sample" }, r));
    const ok = (r) => !!pk.tables[r.source];
    if (!rates.some((r) => r.key === vstate.rate && ok(r))) vstate.rate = (rates.find((r) => ok(r) && r.source === "day_sample") || rates.find(ok) || rates[0]).key;
    const sel = A.select(rates.map((r) => ({ value: r.key, label: r.label + (ok(r) ? "" : " (folder version only)") })), vstate.rate, (v) => { vstate.rate = v; rerender(); }, "Sample");
    for (const o of sel.querySelectorAll("option")) o.disabled = !ok(rates.find((r) => r.key === o.value));
    p.ctrls.append(sel);
    const rate = rates.find((r) => r.key === vstate.rate);
    const all = samplePeople(pk, 0, rate.source);
    if (!all) { p.body.append(A.el("div", { class: "empty-state", text: "This package has no sampled days." })); return; }
    const people = all.filter((_, i) => i % rate.every === 0);
    const cats0 = actCats();
    const shareAt = (t) => { const c = new Map(); for (const pp of people) { const e = episodeAt(pp, t); c.set(e.act, (c.get(e.act) || 0) + 1); } return c; };
    if (A.displaySeg(p, vstate, rerender, "Map")) {
      const rows = d3.range(180, 1620, 60).map((t) => { const c = shareAt(t); return [clock(t)].concat(cats0.map((k) => { const v = (100 * (c.get(k.id) || 0)) / people.length; return [A.fmt(v, "dec1") + "%", v.toFixed(2)]; })); });
      A.dataTable(p, ["Time"].concat(cats0.map((k) => k.label)), rows, { file: "sampled_activity_by_hour", caption: spec.title + ": share of sampled residents by current activity" });
      p.foot.append(A.el("span", { text: `${A.fmt(people.length)} sampled residents, on the hour.` }));
      return;
    }
    const wrap = A.el("div", { class: "map-wrap tall" });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    const cv = A.el("canvas", { class: "dots-overlay" });
    wrap.append(mapDiv, cv, legend);
    const ctlBox = A.el("div");
    p.body.append(ctlBox, wrap);
    const cats = actCats();
    legend.innerHTML = `<h4>Current activity</h4>` + cats.map((c) => `<div class="row"><i class="sw" style="background:${c.color};width:10px;height:10px;border-radius:50%"></i>${A.esc(c.label)}</div>`).join("");
    const pos = (pp, t) => {
      const e = episodeAt(pp, t);
      if (e.lon != null) return [e.lon, e.lat, e.act];
      if (e.from && e.to) { const f = (t - e.s) / Math.max(1, e.e - e.s); return [e.from[0] + (e.to[0] - e.from[0]) * f, e.from[1] + (e.to[1] - e.from[1]) * f, e.act]; }
      const q = e.from || e.to;
      return q ? [q[0], q[1], e.act] : null;
    };
    let tNow = 480, map = null, raf = null;
    const draw = () => {
      if (!map) return;
      const r = mapDiv.getBoundingClientRect(), dpr = window.devicePixelRatio || 1;
      if (cv.width !== Math.round(r.width * dpr)) { cv.width = Math.round(r.width * dpr); cv.height = Math.round(r.height * dpr); cv.style.width = r.width + "px"; cv.style.height = r.height + "px"; }
      const g = cv.getContext("2d");
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, r.width, r.height);
      const rad = Math.max(1.3, Math.min(3.2, (map.getZoom() - 7) * 0.7));
      for (const pp of people) {
        const q = pos(pp, tNow);
        if (!q) continue;
        const s = map.project([q[0], q[1]]);
        if (s.x < -4 || s.y < -4 || s.x > r.width + 4 || s.y > r.height + 4) continue;
        g.fillStyle = colorOf(q[2]);
        g.globalAlpha = q[2] === "commuting" || q[2] === "other_travel" ? 1 : 0.75;
        g.beginPath(); g.arc(s.x, s.y, rad, 0, 2 * Math.PI); g.fill();
      }
      g.globalAlpha = 1;
    };
    const loop = () => { draw(); raf = requestAnimationFrame(loop); };
    const describe = (tm) => { const c = shareAt(tm); return cats0.map((k) => [k.label, c.get(k.id) || 0]).sort((x, y) => y[1] - x[1]).slice(0, 4).map(([l, n]) => `${l} ${A.fmt((100 * n) / people.length, "int")}%`).join(", "); };
    const ctl = timeControl(ctlBox, { from: 180, to: 1620, start: 420, speed: 60, describe }, (tm) => { tNow = tm; });
    A.makeMap(mapDiv, ctx.lib, vstate, null).then((m) => {
      map = m;
      A.addBoundaries(map, ctx.lib);
      loop();
    });
    ctx.onCleanup(() => { cancelAnimationFrame(raf); ctl.stop(); if (map) map.remove(); });
    p.foot.append(A.el("span", { text: `${A.fmt(people.length)} sampled residents. Dots travel in straight lines between places; home and activity locations are parcels.` }));
  };
})(window.ABMD || (window.ABMD = {}));
