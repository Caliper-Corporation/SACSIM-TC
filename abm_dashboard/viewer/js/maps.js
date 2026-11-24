/* Map views (MapLibre GL). No glyphs or sprites are needed, so maps work offline;
   a raster basemap is optional (project.json map.basemap) and used only when reachable. */
(function (A) {
  "use strict";

  // ------------------------------------------------------------------ base map
  function styleFor(lib, withBasemap) {
    const bm = lib.project.map && lib.project.map.basemap;
    const style = { version: 8, sources: {}, layers: [{ id: "bg", type: "background", paint: { "background-color": "#e8edec" } }] };
    if (withBasemap && bm && bm.tiles) {
      style.sources.basemap = { type: "raster", tiles: bm.tiles, tileSize: bm.tile_size || 256, attribution: bm.attribution || "", maxzoom: bm.maxzoom || 19 };
      style.layers.push({ id: "basemap", type: "raster", source: "basemap", paint: { "raster-opacity": bm.opacity || 0.85, "raster-saturation": -0.6 } });
    }
    return style;
  }

  A.basemapAvailable = function (lib) {
    const bm = lib.project.map && lib.project.map.basemap;
    return !!(bm && bm.tiles);
  };

  function hatchImage() {
    const n = 8;
    const cv = document.createElement("canvas");
    cv.width = cv.height = n;
    const g = cv.getContext("2d");
    g.strokeStyle = "rgba(27,42,48,0.55)";
    g.lineWidth = 1.3;
    g.beginPath();
    g.moveTo(0, n); g.lineTo(n, 0);
    g.moveTo(-n / 2, n / 2); g.lineTo(n / 2, -n / 2);
    g.moveTo(n / 2, n * 1.5); g.lineTo(n * 1.5, n / 2);
    g.stroke();
    return g.getImageData(0, 0, n, n);
  }

  /** Map button that returns to the default view. The icon is a stand-in (extent corners around
   *  a dot) until TransCAD 11's own zoom-to-default icon is supplied. */
  class ZoomHomeControl {
    constructor(onClick) { this.onClick = onClick; }
    onAdd() {
      this.el = A.el("div", { class: "maplibregl-ctrl maplibregl-ctrl-group" });
      const b = A.el("button", { type: "button", class: "map-home", title: "Zoom to the default view", "aria-label": "Zoom to the default view" });
      b.innerHTML = '<svg viewBox="0 0 20 20" width="20" height="20" aria-hidden="true"><path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4" fill="none" stroke="currentColor" stroke-width="1.8"/><circle cx="10" cy="10" r="2.2" fill="currentColor"/></svg>';
      b.addEventListener("click", () => this.onClick());
      this.el.append(b);
      return this.el;
    }
    onRemove() { this.el.remove(); }
  }

  /** Tilt and turn buttons for 3D maps, so the view can be changed without a mouse drag (WCAG 2.1.1, 2.5.1). */
  class TiltControl {
    onAdd(map) {
      this.el = A.el("div", { class: "maplibregl-ctrl maplibregl-ctrl-group" });
      const b = (label, glyph, fn) => { const x = A.el("button", { type: "button", class: "map-tilt", title: label, "aria-label": label, text: glyph }); x.addEventListener("click", fn); return x; };
      this.el.append(
        b("Tilt more", "⤒", () => map.easeTo({ pitch: Math.min(80, map.getPitch() + 10), duration: 250 })),
        b("Tilt less", "⤓", () => map.easeTo({ pitch: Math.max(0, map.getPitch() - 10), duration: 250 })),
        b("Turn left", "↺", () => map.easeTo({ bearing: map.getBearing() - 15, duration: 250 })),
        b("Turn right", "↻", () => map.easeTo({ bearing: map.getBearing() + 15, duration: 250 })));
      return this.el;
    }
    onRemove() { this.el.remove(); }
  }

  /** Create a map in `container`; resolves once the style has loaded.
   *  opts.tilt: allow tilting and rotating (right mouse button or Ctrl + drag);
   *  opts.home: the default view {center, zoom, pitch, bearing} the home button returns to
   *  (else the `bounds`, seen from straight above). */
  A.makeMap = function (container, lib, vstate, bounds, opts) {
    opts = opts || {};
    const useBm = vstate.basemap !== false && A.basemapAvailable(lib) && navigator.onLine !== false;
    const mp = lib.project.map || {};
    const H = opts.home || null;
    const cam = vstate.camera;
    const map = new maplibregl.Map({
      container,
      style: styleFor(lib, useBm),
      center: cam ? cam.center : H && H.center ? H.center : mp.center || [-121.4, 38.6],
      zoom: cam ? cam.zoom : H && H.zoom ? H.zoom : mp.zoom || 9,
      pitch: cam && cam.pitch != null ? cam.pitch : H ? H.pitch || 0 : 0,
      bearing: cam && cam.bearing != null ? cam.bearing : H ? H.bearing || 0 : 0,
      maxPitch: 80,
      attributionControl: { compact: true },
      dragRotate: !!opts.tilt,
      pitchWithRotate: !!opts.tilt,
      fadeDuration: 0,
    });
    if (!opts.tilt) map.touchZoomRotate.disableRotation();
    map.addControl(new maplibregl.NavigationControl({ showCompass: !!opts.tilt, visualizePitch: !!opts.tilt }), "top-left");
    map.on("moveend", () => { vstate.camera = { center: map.getCenter().toArray(), zoom: map.getZoom(), pitch: map.getPitch(), bearing: map.getBearing() }; });
    // "Zoom to default": back to the view's own extent and angle, whatever the user panned or tilted to
    const home = () => {
      if (H) map.easeTo({ center: H.center || mp.center || [-121.4, 38.6], zoom: H.zoom || mp.zoom || 9, pitch: H.pitch || 0, bearing: H.bearing || 0, duration: 500 });
      else if (bounds) map.fitBounds(bounds, { padding: 30, pitch: 0, bearing: 0, duration: 400 });
      else map.easeTo({ center: mp.center || [-121.4, 38.6], zoom: mp.zoom || 9, pitch: 0, bearing: 0, duration: 400 });
    };
    map.addControl(new ZoomHomeControl(home), "top-left");
    if (opts.tilt) map.addControl(new TiltControl(), "top-left");
    return new Promise((resolve) => {
      map.on("load", () => {
        map.addImage("hatch", hatchImage());
        if (!cam && bounds && !H) map.fitBounds(bounds, { padding: 30, duration: 0 });
        resolve(map);
      });
    });
  };

  /** Context outlines under a map: county boundaries if the library has them, else district outlines. */
  function addDistricts(map, lib, opts) {
    const b = (lib.project.boundaries || {}).county;
    const lvl = b && lib.geometry[b.id] ? b : ["district", "superdistrict", "county"].map((k) => (lib.project.area_geometry || {})[k]).find((l) => l && lib.geometry[l.id]);
    if (!lvl) return null;
    map.addSource("districts", { type: "geojson", data: lib.geometry[lvl.id] });
    map.addLayer({ id: "districts-line", type: "line", source: "districts", paint: { "line-color": "#8f9ea1", "line-width": 0.8, "line-opacity": opts && opts.strong ? 0.9 : 0.6 } });
    return lvl;
  }

  /** County (or other) boundary outlines drawn on top of an area map. */
  A.addBoundaries = function (map, lib, beforeId) {
    for (const [k, b] of Object.entries(lib.project.boundaries || {})) {
      const g = b && lib.geometry[b.id];
      if (!g) continue;
      map.addSource("bnd-" + k, { type: "geojson", data: g });
      map.addLayer({ id: "bnd-" + k, type: "line", source: "bnd-" + k, paint: { "line-color": "#3a4a50", "line-width": 1.4, "line-opacity": 0.8 } }, beforeId);
    }
  };

  /** [[minx, miny], [maxx, maxy]] of a FeatureCollection of Polygons and MultiPolygons. */
  A.featureBounds = function (fc) {
    let b = [[Infinity, Infinity], [-Infinity, -Infinity]];
    const eat = (ring) => { for (const [x, y] of ring) b = [[Math.min(b[0][0], x), Math.min(b[0][1], y)], [Math.max(b[1][0], x), Math.max(b[1][1], y)]]; };
    for (const f of fc.features) {
      const g = f.geometry;
      if (!g) continue;
      if (g.type === "Polygon") g.coordinates.forEach(eat);
      else if (g.type === "MultiPolygon") g.coordinates.forEach((poly) => poly.forEach(eat));
    }
    return b;
  }

  function geomBounds(g) {
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    for (const l of g.links) for (const [x, y] of l.lonlat) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y); }
    return [[x0, y0], [x1, y1]];
  }

  // ------------------------------------------------------------------ link results
  /** Per-link values for a period, both directions combined. Daily values come from
   *  links_day, whose V/C is the peak-period V/C. */
  A.linkValues = function (pkg, period, volField) {
    const out = new Map();
    if (!pkg || !pkg.hasLinks) return out;
    // the daily period is links_day; periods are never summed (contract v0.6)
    const files = [(period === pkg.dayId ? pkg.linksDay : pkg.links[period]) || []];
    const vf = volField || "vol_total";
    for (const rows of files) {
      for (const r of rows) {
        let s = out.get(r.link_id);
        if (!s) { s = { vol: 0, vc: 0, vmt: 0, vht: 0, vhd: 0, cap: 0, ff: r.ff_speed }; out.set(r.link_id, s); }
        s.vol += (vf === "vol_total" ? (r.vol_total != null ? r.vol_total : r.volume_total) : r[vf]) || 0;
        s.vc = Math.max(s.vc, r.vc || 0);
        s.vmt += r.vmt || 0;
        s.vht += r.vht || 0;
        s.vhd += r.vhd || 0;
        s.cap += r.capacity || 0;
      }
    }
    for (const s of out.values()) s.speed = s.vht ? s.vmt / s.vht : null;
    return out;
  };

  /** Volume columns (assignment streams) a package's link files carry. */
  A.linkVolumeFields = function (pkg) {
    const rows = pkg && (pkg.linksDay || Object.values(pkg.links)[0]);
    return rows && rows.length ? Object.keys(rows[0]).filter((k) => /^vol_/.test(k) && k !== "vol_total") : [];
  };

  const pairCache = new Map();
  /** Pair scenario links with reference links. Uses the producer's match crosswalk
   *  (_geometry/match_<scen>__<ref>.csv, or the reverse file inverted) when present; otherwise
   *  the contract rule: an ID counts only if both endpoint nodes agree, else a unique A/B pair. */
  A.pairLinks = function (sg, rg) {
    const key = sg.id + "|" + (rg ? rg.id : "");
    if (pairCache.has(key)) return pairCache.get(key);
    const res = { toRef: new Map(), removed: [], byAB: 0, source: "none" };
    if (!rg) { pairCache.set(key, res); return res; }
    if (sg === rg) {
      for (const l of sg.links) res.toRef.set(l.id, l.id);
      res.source = "same";
      pairCache.set(key, res);
      return res;
    }
    const M = A.lib && A.lib.matches;
    const fwd = M && M[sg.id + "__" + rg.id], rev = M && M[rg.id + "__" + sg.id];
    // Crosswalk rows for links on one side only (method new/removed) carry an empty id on the
    // other side; pair only rows with both ids, and derive new/removed from the pairing below.
    const has = (v) => v !== null && v !== undefined && v !== "" && !Number.isNaN(v);
    if (fwd) {
      for (const r of fwd) if (has(r.link_id) && has(r.ref_link_id)) { res.toRef.set(r.link_id, r.ref_link_id); if (r.method !== "id") res.byAB += 1; }
      res.source = "crosswalk";
    } else if (rev) {
      for (const r of rev) if (has(r.link_id) && has(r.ref_link_id)) { res.toRef.set(r.ref_link_id, r.link_id); if (r.method !== "id") res.byAB += 1; }
      res.source = "crosswalk";
    } else {
      const used = new Set();
      for (const l of sg.links) {
        let r = rg.byId.get(l.id);
        if (r && !(Math.min(r.a, r.b) === Math.min(l.a, l.b) && Math.max(r.a, r.b) === Math.max(l.a, l.b))) r = null;
        if (!r) { r = rg.byNodes.get(Math.min(l.a, l.b) + "-" + Math.max(l.a, l.b)) || null; if (r) res.byAB += 1; }
        if (r && !used.has(r.id)) { res.toRef.set(l.id, r.id); used.add(r.id); }
      }
      res.source = "computed";
    }
    const usedRef = new Set(res.toRef.values());
    for (const l of rg.links) if (!usedRef.has(l.id)) res.removed.push(l);
    pairCache.set(key, res);
    return res;
  };

  function finalGap(pkg, period) {
    const conv = pkg && pkg.diag.convergence;
    if (!conv) return null;
    let rows = conv.filter((r) => r.stage === "assignment" && r.metric === "relative_gap" && (period === pkg.dayId || r.period === period));
    if (!rows.length) return null;
    const fb = d3.max(rows, (r) => r.feedback_iteration || 0);
    rows = rows.filter((r) => (r.feedback_iteration || 0) === fb);
    const last = d3.rollup(rows, (v) => v.reduce((a, b) => (b.iteration > a.iteration ? b : a)).value, (r) => r.period);
    return d3.max([...last.values()]);
  }

  /** The value a link is colored by. */
  function linkMeasure(v, colorBy) {
    if (!v) return null;
    switch (colorBy) {
      case "vc": return v.vc;
      case "speed": return v.speed;
      case "delay": return v.vmt ? (v.vhd * 60) / v.vmt : null;
      case "si": return v.speed != null && v.ff ? Math.min(1.2, v.speed / v.ff) : null;
      default: return null;
    }
  }
  A.linkMeasure = linkMeasure;

  /** Road-name labels drawn over a map (the library has no map fonts, so MapLibre cannot draw
   *  text itself): on each move, the visible links are grouped by name, the longest on-screen
   *  piece of each road gets a label along its direction, and labels that would overlap are
   *  dropped. Freeways and expressways first, then arterials as you zoom in. */
  A.roadLabels = function (map, wrap, sg) {
    const layer = A.el("div", { class: "road-labels" });
    wrap.append(layer);
    const RANK = { freeway: 0, expressway: 1, hov: 9, arterial_major: 2, ramp: 9, connector: 9, arterial_minor: 3, collector: 4, other: 5 };
    const minZoom = [0, 9.2, 10.4, 11.6, 12.8, 13.6];
    let on = false, raf = 0;
    const draw = () => {
      raf = 0;
      layer.innerHTML = "";
      if (!on) return;
      const z = map.getZoom(), W = map.getContainer().clientWidth, H = map.getContainer().clientHeight;
      // visible links of each road (directions together), in screen space
      const roads = new Map();
      for (const l of sg.links) {
        const rank = RANK[l.fclass] != null ? RANK[l.fclass] : 6;
        if (!l.name || rank >= minZoom.length || z < minZoom[rank]) continue;
        const pts = l.lonlat;
        const a = map.project(pts[0]), b = map.project(pts[pts.length - 1]);
        const mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2;
        if (mx < 8 || my < 8 || mx > W - 8 || my > H - 8) continue;
        const key = roadKey(l.name);
        if (!roads.has(key)) roads.set(key, { rank, text: roadText(l.name), segs: [] });
        const R = roads.get(key);
        R.rank = Math.min(R.rank, rank);
        R.segs.push({ a, b, mx, my, len: Math.hypot(b.x - a.x, b.y - a.y) });
      }
      // label anchors: a stretch of road around a link midpoint (its neighbours within 40 px);
      // the stretch gives the direction, its length the priority
      const cands = [];
      for (const R of roads.values()) {
        const segs = R.segs;
        if (d3.sum(segs, (q) => q.len) < 40) continue;
        for (const sgm of segs) {
          const near = segs.filter((q) => Math.abs(q.mx - sgm.mx) < 40 && Math.abs(q.my - sgm.my) < 40);
          const pts = near.flatMap((q) => [q.a, q.b]);
          let best = 0, p1 = sgm.a, p2 = sgm.b;
          for (let i = 0; i < pts.length; i++) for (let j = i + 1; j < pts.length; j++) {
            const d = (pts[i].x - pts[j].x) ** 2 + (pts[i].y - pts[j].y) ** 2;
            if (d > best) { best = d; p1 = pts[i]; p2 = pts[j]; }
          }
          if (best < 24 * 24) continue;
          cands.push({ R, x: sgm.mx, y: sgm.my, p1, p2, q: Math.sqrt(best) });
        }
      }
      cands.sort((p, q) => p.R.rank - q.R.rank || q.q - p.q);
      const placed = [], perRoad = new Map();
      for (const c of cands) {
        if (placed.length >= 140) break;
        const prev = perRoad.get(c.R) || [];
        if (prev.some((q) => Math.hypot(q.x - c.x, q.y - c.y) < 300)) continue;       // one label per ~300 px of a road
        const wpx = c.R.text.length * 6.4 + 8, hpx = 15;
        const box = [c.x - wpx / 2, c.y - hpx / 2, c.x + wpx / 2, c.y + hpx / 2];
        if (placed.some((q) => !(box[2] < q[0] || box[0] > q[2] || box[3] < q[1] || box[1] > q[3]))) continue;
        placed.push(box);
        prev.push(c);
        perRoad.set(c.R, prev);
        let ang = (Math.atan2(c.p2.y - c.p1.y, c.p2.x - c.p1.x) * 180) / Math.PI;
        if (ang > 90) ang -= 180;
        if (ang < -90) ang += 180;
        const el = A.el("span", { class: "road-label" + (c.R.rank <= 1 ? " major" : ""), text: c.R.text });
        el.style.left = c.x + "px";
        el.style.top = c.y + "px";
        el.style.transform = `translate(-50%, -50%) rotate(${ang.toFixed(1)}deg)`;
        layer.append(el);
      }
    };
    const schedule = () => { if (!raf) raf = requestAnimationFrame(draw); };
    map.on("move", schedule);
    map.on("resize", schedule);
    return { set(v) { on = !!v; schedule(); } };
  };
  /** A road name without its direction suffix ("I 80 EB:EB" -> "I-80"), for grouping and labels. */
  function roadText(name) {
    let n = String(name).replace(/:[A-Z]{1,2}$/, "").replace(/\s+(NB|SB|EB|WB|N|S|E|W)$/, "").trim();
    n = n.replace(/^I\s*-?\s*(\d+)/, "I-$1").replace(/^US\s+HWY\s+(\d+)/, "US-$1").replace(/^US\s+(\d+)/, "US-$1").replace(/^(HWY|SR)\s+(\d+)/, "SR-$2");
    return n;
  }
  function roadKey(name) { return roadText(name).toUpperCase(); }
  A.roadText = roadText;

  /** Width in px at zoom 10. Square-root scaling keeps arterials legible next to freeways. */
  function linkWidth(vol, volMax) { return 0.8 + 11 * Math.sqrt(Math.max(0, vol) / volMax); }

  // zoom must be the top-level input, so the per-feature width is scaled inside each stop
  const ZW = ["interpolate", ["exponential", 1.5], ["zoom"], 7, ["*", ["get", "w"], 0.3], 10, ["get", "w"], 14, ["*", ["get", "w"], 3]];

  A.mapLinks = function (body, spec, ctx, vstate) {
    const lib = ctx.lib;
    const sg = lib.geometry[ctx.scen.manifest.geometry_id];
    if (!sg || !ctx.scen.hasLinks) { body.append(A.el("div", { class: "empty-state", text: "This package has no highway network results." })); return; }
    const rg = ctx.ref && ctx.ref.hasLinks ? lib.geometry[ctx.ref.manifest.geometry_id] : null;
    const pairing = A.pairLinks(sg, rg);
    const wrap = A.el("div", { class: "map-wrap" + (spec.height === "short" ? " short" : "") });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    const note = A.el("div", { class: "map-note" });
    wrap.append(mapDiv, legend, note);
    body.append(wrap);
    let map = null, side = null;
    const c = A.colors();

    function compute() {
      const period = vstate.period || ctx.scen.dayId;
      const S = A.linkValues(ctx.scen, period, vstate.volField);
      const refHas = !!ctx.ref && !!(period === ctx.ref.dayId ? ctx.ref.linksDay : ctx.ref.links[period]);
      const R = refHas ? A.linkValues(ctx.ref, period, vstate.volField) : new Map();
      const mode = refHas ? ctx.mode : "scenario";
      const items = [];
      // a link without a result row carried no volume (zero-volume rows may be trimmed)
      const ZERO = { vol: 0, vc: 0, vmt: 0, vht: 0, vhd: 0, cap: 0, speed: null };
      for (const l of sg.links) {
        const s = S.get(l.id) || ZERO;
        const rid = pairing.toRef.get(l.id);
        const r = rid != null ? R.get(rid) || ZERO : null;
        const st = !refHas ? "scen" : r ? "both" : "new";
        items.push({ l, s, r, st });
      }
      if (refHas && rg) for (const l of pairing.removed) items.push({ l, s: null, r: R.get(l.id) || ZERO, st: "removed" });
      const volMax = d3.max(items, (it) => Math.max(it.s ? it.s.vol : 0, it.r ? it.r.vol : 0)) || 1;
      const minBase = period === ctx.scen.dayId ? (spec.pctMinBase && spec.pctMinBase.daily) || 2000 : (spec.pctMinBase && spec.pctMinBase.period) || 200;
      const deltas = items.filter((it) => it.st === "both").map((it) => (mode === "pct" ? (it.r.vol >= minBase ? (it.s.vol - it.r.vol) / it.r.vol : null) : it.s.vol - it.r.vol));
      const absq = d3.quantile(deltas.filter((v) => v != null).map(Math.abs).sort(d3.ascending), 0.98) || 1;
      const bound = mode === "pct" ? Math.min(1, A.symBound([absq])) : A.symBound([absq]);
      const colorBy = vstate.colorBy || "vc";
      const classes = A.linkClasses(colorBy, vstate.palette);
      const ws = vstate.widthScale || 1;
      // link color for one side: V/C, congested speed (VMT / VHT), speed index, delay per vehicle-mile, or plain
      const sideColor = (v) => !v ? "#c9d1d1" : classes ? A.classColor(classes, linkMeasure(v, colorBy)) : "#55656b";
      const feats = [];
      for (const it of items) {
        const sv = it.s ? it.s.vol : 0, rv = it.r ? it.r.vol : 0;
        let vol, color;
        if (mode === "reference") {
          if (it.st === "new") continue;
          vol = rv;
          color = sideColor(it.r);
        } else if (mode === "scenario" || !refHas) {
          if (it.st === "removed") continue;
          vol = sv;
          color = sideColor(it.s);
        } else {
          vol = Math.max(sv, rv);
          if (it.st === "new") color = c.newc;
          else if (it.st === "removed") color = "#8b8a83";
          else if (mode === "pct") color = rv < minBase ? "#d5dbdb" : A.divColorMap(((sv - rv) / rv) / bound);
          else color = A.divColorMap((sv - rv) / bound);
        }
        feats.push({
          type: "Feature", id: it.l.id,
          properties: { id: it.l.id, w: linkWidth(vol, volMax) * ws, c: color, e: A.edgeFor(color) || color, st: it.st },
          geometry: { type: "LineString", coordinates: it.l.lonlat },
        });
      }
      return { items: new Map(items.map((it) => [it.l.id + (it.st === "removed" ? "r" : ""), it])), fc: { type: "FeatureCollection", features: feats }, volMax, bound, minBase, period, mode, refHas };
    }

    let cur = compute();

    function paintLegend() {
      const mode = cur.mode;
      const colorBy = vstate.colorBy || "vc";
      let html = "";
      const plabel = periodLabel(ctx, cur.period);
      const cname = { vc: " and V/C", speed: " and congested speed", delay: " and delay", si: " and speed index" }[colorBy] || "";
      html += `<h4>${A.esc(plabel)}: ${mode === "delta" ? "change in volume" : mode === "pct" ? "percent change in volume" : "volume" + cname}</h4>`;
      const wv = [0.25, 0.5, 1].map((f) => f * cur.volMax);
      const ws = vstate.widthScale || 1;
      html += `<div class="widths">${wv.map((v) => `<span><b style="height:${Math.min(24, linkWidth(v, cur.volMax) * ws).toFixed(1)}px"></b>${A.fmt(v, "compact")}</span>`).join("")}<span style="color:var(--muted)">vehicles${mode === "delta" || mode === "pct" ? " (larger of the two)" : ""}</span></div>`;
      const cls = A.linkClasses(colorBy, vstate.palette);
      if ((mode === "scenario" || mode === "reference" || !ctx.ref) && cls) {
        const pre = colorBy === "vc" ? "V/C " : colorBy === "si" ? "Speed index " : "";
        html += `<div style="margin-top:6px">${cls.map((k) => `<div class="row"><span class="sw" style="background:${k.color}"></span>${pre}${k.label}</div>`).join("")}</div>`;
        const what = { vc: "Daily V/C is the highest period V/C", speed: "Average congested speed (VMT / VHT)", delay: "Vehicle-hours of delay per vehicle-mile, in minutes",
                       si: "Average congested speed / free-flow speed" }[colorBy];
        if (colorBy !== "vc" || cur.period === ctx.scen.dayId) html += `<div style="margin-top:3px">${what}${colorBy !== "vc" && cur.period === ctx.scen.dayId ? ", over the day" : ""}</div>`;
      } else if (mode === "delta" || mode === "pct") {
        const lo = mode === "pct" ? A.fmtPct(-cur.bound) : A.fmtDelta(-cur.bound, "compact");
        const hi = mode === "pct" ? A.fmtPct(cur.bound) : A.fmtDelta(cur.bound, "compact");
        html += `<div style="margin-top:6px"><div class="ramp" style="background:linear-gradient(90deg,${A.DIV_MAP.join(",")})"></div><div class="ticks"><span>${lo}</span><span>0</span><span>${hi}</span></div></div>`;
        html += `<div class="row" style="margin-top:4px"><span class="sw" style="background:${c.newc}"></span>New in ${A.esc(ctx.scenLabel)}</div>`;
        html += `<div class="row"><span class="sw dash"></span>Not in ${A.esc(ctx.scenLabel)}</div>`;
        if (mode === "pct") html += `<div class="row"><span class="sw" style="background:#c9d1d1"></span>Base under ${A.fmt(cur.minBase)} vehicles: not shown</div>`;
      }
      if (ctx.ref && !cur.refHas) html += `<div style="margin-top:4px">${A.esc(ctx.refLabel)} has no results for this period here, so no comparison is shown.</div>`;
      legend.innerHTML = html;
      const gS = finalGap(ctx.scen, cur.period), gR = ctx.ref ? finalGap(ctx.ref, cur.period) : null;
      note.textContent = gS == null ? "" : `Final relative gap: ${A.fmt(gS, "sci")}${gR != null ? ` (reference ${A.fmt(gR, "sci")})` : ""}`;
      note.hidden = gS == null;
    }

    function tipHtml(it) {
      const k = it.l;
      const row = (lbl, a, b, f) => {
        const d = a != null && b != null ? a - b : null;
        return `<tr><td class="k">${lbl}</td><td>${a == null ? "–" : f(a)}</td>${ctx.ref ? `<td>${b == null ? "–" : f(b)}</td><td>${d == null ? "–" : A.fmtDelta(d, f === fmtVC ? "dec2" : "int")}</td>` : ""}</tr>`;
      };
      const fmtVol = (v) => A.fmt(v);
      const s = it.s || {}, r = it.r || {};
      let status = "";
      if (it.st === "new") status = `<div class="warn">New link: not in ${A.esc(ctx.refLabel)}</div>`;
      if (it.st === "removed") status = `<div class="warn">Not in ${A.esc(ctx.scenLabel)}</div>`;
      const pct = it.s && it.r && it.r.vol >= cur.minBase ? A.fmtPct((it.s.vol - it.r.vol) / it.r.vol) : "n/a";
      return `<h5>${A.esc(k.name || "Link " + k.id)}</h5><div class="meta">${A.esc(ctx.label("fclass", k.fclass))}, link ${k.id}${it.s && it.s.cap ? `, capacity ${A.fmt(it.s.cap)} per period` : ""}</div>
        <table>${ctx.ref ? `<tr><td></td><td class="k">Scen.</td><td class="k">Ref.</td><td class="k">Δ</td></tr>` : ""}
        ${row("Volume", it.s ? s.vol : null, it.r ? r.vol : null, fmtVol)}
        ${row("V/C", it.s ? s.vc : null, it.r ? r.vc : null, fmtVC)}
        ${row("Speed (mph)", it.s ? s.speed : null, it.r ? r.speed : null, (v) => A.fmt(v, "dec1"))}
        ${row("Speed index", it.s ? linkMeasure(s, "si") : null, it.r ? linkMeasure(r, "si") : null, fmtVC)}
        </table>${ctx.ref && it.st === "both" ? `<div class="warn">Volume %Δ ${pct}</div>` : ""}${status}`;
    }
    function fmtVC(v) { return A.fmt(v, "dec2"); }

    const sideMemo = new Map();
    function sideCache(pkg, period) {
      const k = pkg.id + "|" + period + "|" + (vstate.volField || "");
      if (!sideMemo.has(k)) sideMemo.set(k, A.linkValues(pkg, period, vstate.volField));
      return sideMemo.get(k);
    }

    function openSide(it) {
      if (side) side.remove();
      side = A.el("div", { class: "map-side" });
      const close = A.el("button", { class: "close", type: "button", "aria-label": "Close", text: "×", onclick: () => { side.remove(); side = null; map.setFilter("links-sel", ["==", ["get", "id"], -1]); } });
      side.append(close, A.el("h4", { text: it.l.name || "Link " + it.l.id }), A.el("div", { class: "meta", text: `${ctx.label("fclass", it.l.fclass)}, link ${it.l.id}, ${A.fmt(it.l.length_mi, "dec2")} mi` }));
      const periods = ctx.scen.manifest.periods.highway;
      const rid = pairing.toRef.get(it.l.id);
      const rows = periods.map((p) => {
        const sv = it.st !== "removed" ? (sideCache(ctx.scen, p.id).get(it.l.id) || {}).vol : null;
        const rv = ctx.ref ? (sideCache(ctx.ref, p.id).get(it.st === "removed" ? it.l.id : rid) || {}).vol : null;
        return { keys: { period: p.id }, scen: sv, ref: rv, delta: sv != null && rv != null ? sv - rv : null, pct: sv != null && rv ? (sv - rv) / rv : null, status: "both" };
      });
      const sub = Object.assign({}, ctx, { width: 272, mode: ctx.mode === "reference" ? "reference" : "scenario", ghost: true });
      const chart = A.chartBar(rows, { y: "period", format: "int", sort: "order", marginLeft: 92, barStep: 20 }, sub);
      side.append(A.el("div", { class: "meta", style: "margin-top:6px", text: "Volume by period, both directions" }), chart);
      wrap.append(side);
    }

    const bounds = geomBounds(sg);
    A.makeMap(mapDiv, lib, vstate, bounds).then((m) => {
      map = m;
      ctx.onCleanup(() => map.remove());
      addDistricts(map, lib);
      map.addSource("links", { type: "geojson", data: cur.fc, promoteId: "id" });
      map.addLayer({
        id: "links-removed", type: "line", source: "links", filter: ["==", ["get", "st"], "removed"],
        layout: { "line-cap": "butt" },
        paint: { "line-color": "#8b8a83", "line-width": ZW, "line-dasharray": [1.2, 1] },
      });
      // casing: pale link colors get a darker edge so they stand out from the background (WCAG 1.4.11)
      map.addLayer({
        id: "links-edge", type: "line", source: "links", filter: ["!=", ["get", "st"], "removed"],
        layout: { "line-cap": "round", "line-join": "round", "line-sort-key": ["get", "w"] },
        paint: { "line-color": ["get", "e"], "line-gap-width": ZW, "line-width": 0.9 },
      });
      map.addLayer({
        id: "links", type: "line", source: "links", filter: ["!=", ["get", "st"], "removed"],
        layout: { "line-cap": "round", "line-join": "round", "line-sort-key": ["get", "w"] },
        paint: {
          "line-color": ["get", "c"],
          "line-width": ZW,
        },
      });
      map.addLayer({
        id: "links-sel", type: "line", source: "links", filter: ["==", ["get", "id"], -1],
        paint: { "line-color": "#17252b", "line-gap-width": ZW, "line-width": 1.6 },
      });
      const pick = (e) => {
        const f = e.features && e.features[0];
        if (!f) return null;
        return cur.items.get(f.properties.id + (f.properties.st === "removed" ? "r" : ""));
      };
      for (const layer of ["links", "links-removed"]) {
        map.on("mousemove", layer, (e) => {
          const it = pick(e);
          if (!it) return;
          map.getCanvas().style.cursor = "pointer";
          A.showTip(tipHtml(it), e.originalEvent.clientX, e.originalEvent.clientY);
        });
        map.on("mouseleave", layer, () => { map.getCanvas().style.cursor = ""; A.hideTip(); });
        map.on("click", layer, (e) => {
          const it = pick(e);
          if (!it) return;
          map.setFilter("links-sel", ["==", ["get", "id"], it.l.id]);
          openSide(it);
        });
      }
      labels = A.roadLabels(map, wrap, sg);
      labels.set(vstate.roadLabels);
      paintLegend();
    });
    let labels = null;
    paintLegend();

    return {
      update() {
        cur = compute();
        if (map && map.getSource("links")) map.getSource("links").setData(cur.fc);
        if (labels) labels.set(vstate.roadLabels);
        paintLegend();
      },
    };
  };

  function periodLabel(ctx, p) {
    if (p === ctx.scen.dayId) return "Daily";
    const m = (ctx.scen.manifest.periods.highway || []).find((x) => x.id === p);
    return m ? m.label : p;
  }

  // ------------------------------------------------------------------ area choropleth
  A.mapAreas = function (body, spec, ctx, vstate, rows) {
    const lib = ctx.lib;
    const lvl = (lib.project.area_geometry || {})[spec.level || "district"];
    const geo = lvl && lib.geometry[lvl.id];
    if (!geo) { body.append(A.el("div", { class: "empty-state", text: "No geometry for this geography level in the library." })); return; }
    const wrap = A.el("div", { class: "map-wrap short" });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    wrap.append(mapDiv, legend);
    body.append(wrap);
    const key = lvl.key || "id";
    const kind = spec.format;
    const mode = ctx.mode;
    const isDelta = mode === "delta" || mode === "pct";
    const byKey = new Map(rows.map((r) => [String(r.keys[spec.key]), r]));
    // small-sample flags are for simulated choices; inputs such as households and jobs set spec.noise: false
    const noisy = spec.noise !== false;
    let bound = 1, max = 1, capped = false;
    if (isDelta) bound = A.symBound(rows.map((r) => A.valueIn(r, mode)));
    else {
      // top of the color scale: the largest area, or with many small areas (hexagons, zones) the
      // 99th percentile, so a few hot spots do not wash out the rest; those show the top color
      const vals = rows.map((r) => Math.max(r.scen || 0, ctx.hasRef ? r.ref || 0 : 0)).filter((v) => v > 0).sort(d3.ascending);
      max = (vals.length > 200 ? d3.quantile(vals, 0.99) : vals[vals.length - 1]) || 1;
      capped = vals.length > 200 && vals[vals.length - 1] > max * 1.05;
    }
    const fc = {
      type: "FeatureCollection",
      features: geo.features.map((f) => {
        const r = byKey.get(String(f.properties[key]));
        const v = r ? A.valueIn(r, mode) : null;
        // square-root ramp: area counts are skewed, a few dense areas would wash out the rest
        const color = v == null ? "#f2f3f1" : isDelta ? A.divColor(Math.sign(v) * Math.sqrt(Math.abs(v) / bound)) : A.seqColor(Math.sqrt(Math.min(1, Math.max(v, 0) / max)));
        const edge = spec.level === "hex" ? null : A.edgeFor(color, 0.86);
        return { type: "Feature", properties: Object.assign({}, f.properties, { c: color, e: edge || "#ffffff", low: !!(r && noisy && A.lowIn(r, mode)) }), geometry: f.geometry };
      }),
    };
    const b = A.featureBounds(geo);
    const fmtV = (v) => (mode === "pct" ? A.fmtPct(v) : isDelta ? A.fmtDelta(v, kind) : A.fmt(v, kind === "int" ? "compact" : kind));
    legend.innerHTML = `<h4>${A.esc(spec.legendTitle || spec.title)}</h4><div class="ramp" style="background:linear-gradient(90deg,${(isDelta ? A.DIV : A.SEQ).join(",")})"></div>
      <div class="ticks"><span>${isDelta ? fmtV(-bound) : "0"}</span>${isDelta ? "<span>0</span>" : ""}<span>${isDelta ? fmtV(bound) : fmtV(max) + (capped ? " or more" : "")}</span></div>
      ${noisy && rows.some((r) => A.lowIn(r, mode)) ? `<div class="row" style="margin-top:4px"><span class="chip-hatch"><i></i>Small sample</span></div>` : ""}
      <div class="row" style="margin-top:2px;color:var(--muted)">Square-root color scale</div>`;
    A.makeMap(mapDiv, lib, vstate, b).then((map) => {
      ctx.onCleanup(() => map.remove());
      map.addSource("areas", { type: "geojson", data: fc });
      map.addLayer({ id: "areas", type: "fill", source: "areas", paint: { "fill-color": ["get", "c"], "fill-opacity": 0.86 } });
      map.addLayer({ id: "areas-hatch", type: "fill", source: "areas", filter: ["get", "low"], paint: { "fill-pattern": "hatch" } });
      map.addLayer({ id: "areas-line", type: "line", source: "areas", paint: { "line-color": ["get", "e"], "line-width": spec.level === "hex" ? 0.3 : 1 } });
      A.addBoundaries(map, lib);
      map.on("mousemove", "areas", (e) => {
        const f = e.features[0];
        const r = byKey.get(String(f.properties[key]));
        const name = f.properties[lvl.label_field || "label"] || f.properties[key];
        A.showTip(`<h5>${A.esc(name)}</h5><div class="meta">${A.esc(f.properties.county || "")}</div>${r ? A.tipRows(r, kind, ctx) : "No data"}`, e.originalEvent.clientX, e.originalEvent.clientY);
      });
      map.on("mouseleave", "areas", A.hideTip);
    });
  };

  // ------------------------------------------------------------------ desire lines
  /** Stable colors per area, shared by the desire-line map and the chord diagram. Counties get
   *  distinct hues; areas whose geometry names their county (properties.county) or that are
   *  named "<County> <n>" (super-districts) get shades of their county's hue; other levels cycle
   *  a categorical palette. */
  const COUNTY_HUES = ["#3a6ea5", "#c0504d", "#4f9a5f", "#d9952e", "#8768b4", "#2f9fa8", "#b6758f", "#7f7f3f"];
  A.areaColors = function (level, geo, ids) {
    const all = [...new Set((geo ? geo.features.map((f) => String(f.properties.id)) : []).concat((ids || []).map(String)))].sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
    const out = new Map();
    const parent = new Map((geo ? geo.features : []).filter((f) => f.properties.county != null).map((f) => [String(f.properties.id), String(f.properties.county)]));
    const countyOf = (id) => parent.get(id) || id.replace(/\s+\d+$/, "");
    const counties = [...new Set(all.map(countyOf))].sort();
    if (level === "county" || level === "superdistrict" || parent.size) {
      for (const c of counties) {
        const members = all.filter((id) => countyOf(id) === c);
        const base = d3.color(COUNTY_HUES[counties.indexOf(c) % COUNTY_HUES.length]);
        members.forEach((id, i) => {
          const t = members.length > 1 ? i / (members.length - 1) : 0.5;
          out.set(id, d3.interpolateLab(base.darker(0.7), base.brighter(0.9))(t));
        });
      }
    } else {
      const pal = d3.schemeTableau10;
      all.forEach((id, i) => out.set(id, pal[i % pal.length]));
    }
    return out;
  };

  /** Origin-destination desire lines between area centers (feature properties cx, cy).
   *  Width = flow volume (`vol` rows); color = the origin area's color for volumes, a sequential
   *  ramp for averages, diverging for Δ / %Δ. Lines bow to the right of their direction, so A→B and
   *  B→A stay apart; flows within an area are circles. Hovering an area fades every line that does
   *  not start or end there and shades all areas by their share of the hovered area's trips. */
  A.mapFlows = function (body, spec, ctx, vstate, rows, vol, geo) {
    const lib = ctx.lib;
    const mode = ctx.mode, isDelta = mode === "delta" || mode === "pct";
    const side = mode === "reference" ? "ref" : "scen";
    const centers = new Map(geo.features.filter((f) => f.properties.cx != null).map((f) => [String(f.properties.id), [f.properties.cx, f.properties.cy]]));
    const pk = (r) => String(r.keys[spec.o]) + "\u0001" + String(r.keys[spec.d]);
    const volBy = new Map(vol.map((r) => [pk(r), r]));
    const sameMeasure = rows === vol;
    const wOf = (v) => (v ? (v[side] != null ? v[side] : v.scen || v.ref || 0) : 0);
    const items = rows.map((r) => {
      const v = volBy.get(pk(r));
      return { r, o: String(r.keys[spec.o]), d: String(r.keys[spec.d]), w: wOf(v), val: A.valueIn(r, mode), low: A.lowIn(r, mode) };
    }).filter((it) => centers.has(it.o) && centers.has(it.d) && it.w > 0);
    const lines = items.filter((it) => it.o !== it.d).sort((a, b) => b.w - a.w);
    const intra = items.filter((it) => it.o === it.d);
    const topOpts = [25, 50, 100, 250, 0];
    // the pair limit is kept per geography (5 counties need none; 17 super-districts do)
    vstate.tops = vstate.tops || {};
    if (vstate.tops[spec.level] == null) vstate.tops[spec.level] = lines.length > 60 ? 50 : 0;
    vstate.top = vstate.tops[spec.level];
    if (!vstate.hoverDir) vstate.hoverDir = "from";
    const shown = vstate.top ? lines.slice(0, vstate.top) : lines;
    const maxW = d3.max(items, (it) => it.w) || 1;
    const width = (w) => 1 + 13 * Math.sqrt(w / maxW);
    const vals = shown.concat(intra).map((it) => it.val).filter((v) => v != null);
    const bound = isDelta ? A.symBound(vals) : 1;
    const max = isDelta ? 1 : d3.max(vals) || 1, min = isDelta ? 0 : sameMeasure ? 0 : d3.min(vals) || 0;
    const areaColor = spec.colors || new Map();
    const color = (it) => (it.val == null ? "#b8c1c3" : isDelta ? A.divColor(it.val / bound) : sameMeasure ? areaColor.get(it.o) || A.colors().scen
      : A.seqColor(0.15 + 0.85 * (it.val - min) / ((max - min) || 1)));
    const arc = (a, b) => {
      const [x1, y1] = a, [x2, y2] = b;
      const k = Math.cos((((y1 + y2) / 2) * Math.PI) / 180);      // degrees of lon are shorter than lat
      const dx = (x2 - x1) * k, dy = y2 - y1, Ln = Math.hypot(dx, dy) || 1e-9;
      const mx = (x1 + x2) / 2 + (dy / Ln) * 0.18 * Ln / k, my = (y1 + y2) / 2 - (dx / Ln) * 0.18 * Ln;
      const pts = [];
      for (let i = 0; i <= 20; i++) {
        const t = i / 20, u = 1 - t;
        pts.push([u * u * x1 + 2 * u * t * mx + t * t * x2, u * u * y1 + 2 * u * t * my + t * t * y2]);
      }
      return pts;
    };
    const fcLines = { type: "FeatureCollection", features: shown.map((it, i) => ({ type: "Feature", properties: { i, o: it.o, d: it.d, w: width(it.w), c: color(it) },
      geometry: { type: "LineString", coordinates: arc(centers.get(it.o), centers.get(it.d)) } })) };
    const fcIntra = { type: "FeatureCollection", features: intra.map((it, i) => ({ type: "Feature", properties: { i, o: it.o, d: it.d, r: 3 + 16 * Math.sqrt(it.w / maxW), c: color(it) },
      geometry: { type: "Point", coordinates: centers.get(it.o) } })) };
    const baseAreas = () => ({ type: "FeatureCollection", features: geo.features.map((f) => ({ type: "Feature", geometry: f.geometry,
      properties: Object.assign({}, f.properties, { fc: areaColor.get(String(f.properties.id)) || "#eef1f0", fo: 0.16 }) })) });

    const wrap = A.el("div", { class: "map-wrap" });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    wrap.append(mapDiv, legend);
    body.append(wrap);
    const fmtV = (v) => (mode === "pct" ? A.fmtPct(v) : isDelta ? A.fmtDelta(v, spec.format) : A.fmt(v, spec.format === "int" ? "compact" : spec.format));
    const ramp = isDelta ? `<div class="ramp" style="background:linear-gradient(90deg,${A.DIV.join(",")})"></div><div class="ticks"><span>${fmtV(-bound)}</span><span>0</span><span>${fmtV(bound)}</span></div>`
      : sameMeasure ? `<div class="row" style="color:var(--ink-2)">Line color: origin area</div>` : `<div class="ramp" style="background:linear-gradient(90deg,${A.SEQ.slice(1).join(",")})"></div><div class="ticks"><span>${fmtV(min)}</span><span>${fmtV(max)}</span></div>`;
    const wl = [maxW, maxW / 4, maxW / 16].map((w) => `<span class="wl"><i style="height:${width(w).toFixed(1)}px"></i>${A.fmt(w, "compact")}</span>`).join("");
    legend.innerHTML = `<h4>${A.esc(spec.measureLabel)}${isDelta ? (mode === "pct" ? " (%Δ)" : " (Δ)") : ""}</h4>${ramp}
      <div class="row wls">${wl}</div><div class="row" style="margin-top:2px">Line width: ${A.esc(spec.volumeLabel.toLowerCase())}; circles: within the same area</div>
      <div class="row hover-hint" style="margin-top:4px;color:var(--ink-2)">Hover an area to preview it; click to pin</div>`;
    const ctl = A.el("div", { class: "row", style: "margin-top:6px;gap:6px;flex-wrap:wrap" });
    let refocus = () => {};
    ctl.append(A.select(topOpts.map((n) => ({ value: n, label: n ? "Top " + n + " pairs" : "All pairs" })), vstate.top,
      (v) => { vstate.tops[spec.level] = +v; if (spec.rerender) spec.rerender(); }));
    ctl.lastChild.setAttribute("aria-label", "Pairs shown");
    ctl.append(A.seg([{ value: "from", label: "Trips from" }, { value: "to", label: "Trips to" }], vstate.hoverDir,
      (v) => { vstate.hoverDir = v; refocus(); }, "small"));
    legend.append(ctl);
    const hint = legend.querySelector(".hover-hint");

    A.makeMap(mapDiv, lib, vstate, A.featureBounds(geo)).then((map) => {
      ctx.onCleanup(() => map.remove());
      // area colors live in feature state, so focusing recolors without re-sending the geometry
      map.addSource("areas", { type: "geojson", data: baseAreas(), promoteId: "id" });
      map.addLayer({ id: "areas-fill", type: "fill", source: "areas",
        paint: { "fill-color": ["coalesce", ["feature-state", "fc"], ["get", "fc"]], "fill-opacity": ["coalesce", ["feature-state", "fo"], ["get", "fo"]] } });
      map.addLayer({ id: "areas-line", type: "line", source: "areas", paint: { "line-color": "#c3cccb", "line-width": 0.8 } });
      map.addLayer({ id: "areas-focus", type: "line", source: "areas", filter: ["==", ["get", "id"], "__none"], paint: { "line-color": "#17252b", "line-width": 2.2 } });
      A.addBoundaries(map, lib);
      map.addSource("flows", { type: "geojson", data: fcLines });
      map.addLayer({ id: "flows", type: "line", source: "flows", layout: { "line-cap": "round" },
        paint: { "line-color": ["get", "c"], "line-width": ["get", "w"], "line-opacity": 0.78 } });
      map.addSource("intra", { type: "geojson", data: fcIntra });
      map.addLayer({ id: "intra", type: "circle", source: "intra",
        paint: { "circle-radius": ["get", "r"], "circle-color": ["get", "c"], "circle-opacity": 0.6, "circle-stroke-color": "#fff", "circle-stroke-width": 1 } });
      const tip = (it) => {
        const v = volBy.get(pk(it.r));
        return `<h5>${A.esc(spec.oTitle)}: ${A.esc(ctx.label(spec.o, it.r.keys[spec.o]))}<br>${A.esc(spec.dTitle)}: ${A.esc(ctx.label(spec.d, it.r.keys[spec.d]))}</h5>`
          + `<div class="meta">${A.esc(spec.measureLabel)}</div>${A.tipRows(it.r, spec.format, ctx)}`
          + (sameMeasure || !v ? "" : `<div class="meta" style="margin-top:4px">${A.esc(spec.volumeLabel)}</div>${A.tipRows(v, "int", ctx)}`);
      };
      for (const [layer, list] of [["flows", shown], ["intra", intra]]) {
        map.on("mousemove", layer, (e) => A.showTip(tip(list[e.features[0].properties.i]), e.originalEvent.clientX, e.originalEvent.clientY));
        map.on("mouseleave", layer, A.hideTip);
      }
      // focus on an area: fade unrelated lines, shade areas by share of its trips (from or to it).
      // Hover previews; a click pins the focus so the legend controls can be used.
      let focus = null, pinned = null;
      const ids = geo.features.map((f) => String(f.properties.id));
      const setFocus = (id, force) => {
        if (id === focus && !force) return;
        focus = id;
        if (id == null) {
          map.setPaintProperty("flows", "line-opacity", 0.78);
          map.setPaintProperty("intra", "circle-opacity", 0.6);
          map.setFilter("areas-focus", ["==", ["get", "id"], "__none"]);
          map.removeFeatureState({ source: "areas" });
          hint.textContent = "Hover an area to preview it; click to pin";
          return;
        }
        const rel = ["any", ["==", ["get", "o"], id], ["==", ["get", "d"], id]];
        map.setPaintProperty("flows", "line-opacity", ["case", rel, 0.9, 0.05]);
        map.setPaintProperty("intra", "circle-opacity", ["case", rel, 0.75, 0.08]);
        map.setFilter("areas-focus", ["==", ["to-string", ["get", "id"]], id]);
        const from = vstate.hoverDir !== "to";
        const mine = items.filter((it) => (from ? it.o === id : it.d === id));
        const tot = d3.sum(mine, (it) => it.w) || 1;
        const share = new Map(mine.map((it) => [from ? it.d : it.o, it.w / tot]));
        const smax = d3.max([...share.values()]) || 1;
        for (const a of ids) {
          const s = share.get(a) || 0;
          map.setFeatureState({ source: "areas", id: a }, { fc: s ? A.seqColor(0.12 + 0.88 * Math.sqrt(s / smax)) : "#f4f5f3", fo: s ? 0.75 : 0.4 });
        }
        hint.innerHTML = `<b>${A.esc(ctx.label(spec.o, id))}</b>${pinned ? " (pinned)" : ""}: areas shaded by share of trips ${from ? "from" : "to"} it (${A.fmt(tot, "compact")})`;
      };
      refocus = () => { if (focus != null) setFocus(focus, true); };
      map.on("mousemove", "areas-fill", (e) => {
        if (pinned) return;
        if (!map.queryRenderedFeatures(e.point, { layers: ["flows", "intra"] }).length) setFocus(String(e.features[0].properties.id));
      });
      map.on("mouseleave", "areas-fill", () => { if (!pinned) setFocus(null); });
      map.on("click", (e) => {
        const f = map.queryRenderedFeatures(e.point, { layers: ["areas-fill"] })[0];
        const id = f ? String(f.properties.id) : null;
        pinned = id && id !== pinned ? id : null;
        setFocus(pinned || id, true);
        if (!pinned && !id) setFocus(null, true);
      });
    });
  };

  /** Chord diagram of the same flows, areas in the shared colors; ribbons take the origin's color.
   *  Hovering an area fades ribbons that do not touch it. */
  A.chordFlows = function (body, spec, ctx, vstate, vol) {
    const side = ctx.mode === "reference" ? "ref" : "scen";
    const ids = [...new Set(vol.flatMap((r) => [String(r.keys[spec.o]), String(r.keys[spec.d])]))]
      .filter((id) => id !== "External" && id !== "null").sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
    const idx = new Map(ids.map((id, i) => [id, i]));
    const M = ids.map(() => ids.map(() => 0));
    for (const r of vol) {
      const o = idx.get(String(r.keys[spec.o])), d = idx.get(String(r.keys[spec.d]));
      const v = r[side] != null ? r[side] : 0;
      if (o != null && d != null && v > 0) M[o][d] += v;
    }
    const size = Math.min(620, Math.max(320, (body.clientWidth || 700) * 0.62));
    const R = size / 2 - 70, r0 = R - 14;
    const chords = d3.chord().padAngle(0.02).sortSubgroups(d3.descending)(M);
    const svg = d3.create("svg").attr("viewBox", [-size / 2, -size / 2, size, size]).attr("width", size).attr("height", size).attr("class", "chord");
    const col = (i) => (spec.colors && spec.colors.get(ids[i])) || d3.schemeTableau10[i % 10];
    const ribbons = svg.append("g").attr("fill-opacity", 0.72).selectAll("path").data(chords).join("path")
      .attr("d", d3.ribbon().radius(r0)).attr("fill", (d) => col(d.source.index)).attr("stroke", "#fff").attr("stroke-width", 0.4)
      .on("mousemove", (e, d) => A.showTip(`<h5>${A.esc(spec.oTitle)}: ${A.esc(ctx.label(spec.o, ids[d.source.index]))}<br>${A.esc(spec.dTitle)}: ${A.esc(ctx.label(spec.d, ids[d.target.index]))}</h5>`
        + `<div>${A.fmt(M[d.source.index][d.target.index], "int")} ${A.esc(spec.volumeLabel.toLowerCase())}</div>`
        + (d.source.index !== d.target.index ? `<div class="meta">Reverse: ${A.fmt(M[d.target.index][d.source.index], "int")}</div>` : ""), e.clientX, e.clientY))
      .on("mouseleave", A.hideTip);
    const total = d3.sum(M.flat()) || 1;
    const g = svg.append("g").selectAll("g").data(chords.groups).join("g");
    g.append("path").attr("d", d3.arc().innerRadius(r0 + 2).outerRadius(R)).attr("fill", (d) => col(d.index)).attr("stroke", "#fff")
      .on("mouseenter", (e, d) => ribbons.attr("fill-opacity", (c) => (c.source.index === d.index || c.target.index === d.index ? 0.85 : 0.06)))
      .on("mousemove", (e, d) => A.showTip(`<h5>${A.esc(ctx.label(spec.o, ids[d.index]))}</h5><div>From: ${A.fmt(d3.sum(M[d.index]), "int")}</div><div>To: ${A.fmt(d3.sum(M, (row) => row[d.index]), "int")}</div>`, e.clientX, e.clientY))
      .on("mouseleave", () => { ribbons.attr("fill-opacity", 0.72); A.hideTip(); });
    g.filter((d) => (d.endAngle - d.startAngle) > 0.06).append("text").each(function (d) { d.angle = (d.startAngle + d.endAngle) / 2; })
      .attr("dy", "0.35em").attr("class", "chord-lbl")
      .attr("transform", (d) => `rotate(${(d.angle * 180) / Math.PI - 90}) translate(${R + 6}) ${d.angle > Math.PI ? "rotate(180)" : ""}`)
      .attr("text-anchor", (d) => (d.angle > Math.PI ? "end" : null))
      .text((d) => ctx.label(spec.o, ids[d.index]) + "  " + A.fmt((100 * d.value) / total, "dec1") + "%");
    const wrap = A.el("div", { class: "chord-wrap" }, [svg.node(), A.el("div", { class: "chord-note", text:
      `Arcs: ${spec.volumeLabel.toLowerCase()} by area (share of all). Ribbons: flows between two areas, colored by ${spec.oTitle.toLowerCase()}; a ribbon's width at each end is the flow in that direction. ${ctx.mode === "delta" || ctx.mode === "pct" ? "Chords show the scenario; switch to the map or matrix for changes." : ""}` })]);
    body.append(wrap);
  };

  // ------------------------------------------------------------------ transit stops
  A.mapStops = function (body, spec, ctx, vstate, rows) {
    const lib = ctx.lib;
    const wrap = A.el("div", { class: "map-wrap short" });
    const mapDiv = A.el("div", { class: "map" });
    const legend = A.el("div", { class: "map-legend" });
    wrap.append(mapDiv, legend);
    body.append(wrap);
    const c = A.colors();
    const mode = ctx.mode;
    const isDelta = mode === "delta" || mode === "pct";
    // stop coordinates from whichever package has the stop
    const where = new Map();
    for (const p of [ctx.ref, ctx.scen]) if (p && p.transit.stops) for (const s of p.transit.stops) if (s.x != null) where.set(String(s.stop_id), [s.x, s.y, s.name || "Stop " + s.stop_id]);
    const vmax = d3.max(rows, (r) => Math.max(r.scen || 0, r.ref || 0)) || 1;
    const bound = isDelta ? A.symBound(rows.map((r) => A.valueIn(r, mode))) : 1;
    const feats = [];
    for (const r of rows) {
      const loc = where.get(String(r.keys.stop_id));
      if (!loc) continue;
      if (mode === "scenario" && r.status === "ref_only") continue;
      if (mode === "reference" && r.status === "scen_only") continue;
      const base = mode === "reference" ? r.ref : isDelta ? Math.max(r.scen || 0, r.ref || 0) : r.scen;
      const v = A.valueIn(r, mode);
      let color = mode === "reference" ? c.ref : c.scen;
      if (isDelta) color = r.status === "scen_only" ? c.newc : r.status === "ref_only" ? "#8b8a83" : v == null ? "#c9d1d1" : A.divColorMap(v / bound);
      feats.push({ type: "Feature", properties: { k: r.key, rad: 3 + 17 * Math.sqrt((base || 0) / vmax), c: color, st: r.status }, geometry: { type: "Point", coordinates: [loc[0], loc[1]] } });
    }
    const byKey = new Map(rows.map((r) => [r.key, r]));
    const fc = { type: "FeatureCollection", features: feats.sort((a, b) => b.properties.rad - a.properties.rad) };
    let bb = [[Infinity, Infinity], [-Infinity, -Infinity]];
    for (const f of feats) { const [x, y] = f.geometry.coordinates; bb = [[Math.min(bb[0][0], x), Math.min(bb[0][1], y)], [Math.max(bb[1][0], x), Math.max(bb[1][1], y)]]; }
    const fmtV = (v) => (mode === "pct" ? A.fmtPct(v) : A.fmtDelta(v, "int"));
    legend.innerHTML = `<h4>${A.esc(spec.legendTitle || "Boardings")}</h4>
      <div class="widths">${[0.1, 0.4, 1].map((f) => `<span><b style="width:${(2 * (3 + 17 * Math.sqrt(f))).toFixed(0)}px;height:${(2 * (3 + 17 * Math.sqrt(f))).toFixed(0)}px;border-radius:50%;background:${isDelta ? "#c9d1d1" : mode === "reference" ? c.ref : c.scen};opacity:.8"></b>${A.fmt(f * vmax, "compact")}</span>`).join("")}</div>
      ${isDelta ? `<div style="margin-top:6px"><div class="ramp" style="background:linear-gradient(90deg,${A.DIV_MAP.join(",")})"></div><div class="ticks"><span>${fmtV(-bound)}</span><span>0</span><span>${fmtV(bound)}</span></div></div>
      <div class="row" style="margin-top:4px"><span class="sw" style="background:${c.newc};height:10px;width:10px;border-radius:50%"></span>New station</div>` : ""}`;
    const sg = lib.geometry[ctx.scen.manifest.geometry_id];
    A.makeMap(mapDiv, lib, vstate, feats.length ? bb : sg ? geomBounds(sg) : null).then((map) => {
      ctx.onCleanup(() => map.remove());
      if (sg) {
        map.addSource("net", { type: "geojson", data: { type: "FeatureCollection", features: sg.links.map((l) => ({ type: "Feature", properties: { f: l.fclass }, geometry: { type: "LineString", coordinates: l.lonlat } })) } });
        map.addLayer({ id: "net", type: "line", source: "net", paint: { "line-color": "#b5c0c2", "line-width": ["match", ["get", "f"], "freeway", 1.6, "expressway", 1.4, 0.7] } });
      }
      map.addSource("stops", { type: "geojson", data: fc });
      map.addLayer({
        id: "stops", type: "circle", source: "stops",
        paint: {
          "circle-radius": ["interpolate", ["linear"], ["zoom"], 8, ["*", ["get", "rad"], 0.6], 12, ["*", ["get", "rad"], 1.2]],
          "circle-color": ["get", "c"], "circle-opacity": 0.82,
          "circle-stroke-color": "#ffffff", "circle-stroke-width": 1,
        },
      });
      map.on("mousemove", "stops", (e) => {
        const r = byKey.get(e.features[0].properties.k);
        const loc = where.get(String(r.keys.stop_id));
        A.showTip(`<h5>${A.esc(loc ? loc[2] : r.keys.stop_id)}</h5>${A.tipRows(r, "int", ctx)}`, e.originalEvent.clientX, e.originalEvent.clientY);
      });
      map.on("mouseleave", "stops", A.hideTip);
    });
  };
})(window.ABMD);
