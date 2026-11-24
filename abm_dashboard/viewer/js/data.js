/* Library loader. Reads only data packages (contract v0.4): project.json, each package's
   manifest and the files its tables list, shared geometry and link-match crosswalks.
   Two sources, one code path:
   - embedded: <script type="application/json" id="abmd-embed"> written by build_report.py
     (file texts, optionally gzip+base64, decompressed with DecompressionStream)
   - served:   fetch() relative to the library URL (?library=..., default "./");
     extra packages can be added with ?pkg=<url of a package folder> (repeatable). */
(function (A) {
  "use strict";

  // Tables whose rows the viewer also keeps as package files.
  const SUPPLY = { transit_lines: "lines", transit_stops: "stops", transit_pnr_lots: "pnr" };
  const DIAG = { diagnostics_convergence: "convergence", diagnostics_run_steps: "steps", diagnostics_messages: "messages" };
  const LINK_TEXT = new Set(["dir"]);
  // Measures that cannot be summed across rows unless the manifest or a view spec says how.
  const NON_ADDITIVE = /^(share|avg_|max_|min_|pct_)|_per_|^persons_per/;

  function embedded() {
    const tag = document.getElementById("abmd-embed");
    return tag ? JSON.parse(tag.textContent) : null;
  }

  async function gunzipB64(b64) {
    const bin = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    const stream = new Blob([bin]).stream().pipeThrough(new DecompressionStream("gzip"));
    return await new Response(stream).text();
  }

  function makeReader() {
    const emb = embedded();
    if (emb) {
      return {
        mode: "embedded", embed: emb, extra: [],
        async text(path) {
          if (!Object.prototype.hasOwnProperty.call(emb.files, path)) return null;
          const v = emb.files[path];
          return typeof v === "string" ? v : await gunzipB64(v.gz);
        },
      };
    }
    const q = new URLSearchParams(location.search);
    let base = q.get("library") || "./";
    if (!base.endsWith("/")) base += "/";
    const fetchText = async (url) => {
      try { const r = await fetch(url, { cache: "no-cache" }); return r.ok ? await r.text() : null; } catch (e) { return null; }
    };
    return {
      mode: "served", base,
      // explicit packages: ?pkg=/some/library/base_2020 (geometry is read from that library's _geometry)
      extra: q.getAll("pkg").map((u) => { const t = u.replace(/\/+$/, ""); const i = t.lastIndexOf("/"); return { root: t.slice(0, i + 1), id: t.slice(i + 1) }; }),
      text(path, root) { return fetchText((root || base) + path); },
    };
  }

  async function json(reader, path, root) {
    const t = await reader.text(path, root);
    return t == null ? null : JSON.parse(t);
  }

  /** Parse CSV text. Listed columns become numbers when the cell is numeric (string
   *  attributes such as line_name stay strings); empty cells become null. */
  function parseCsv(text, numeric, allNumericExcept) {
    if (text == null) return null;
    const num = new Set(numeric || []);
    return d3.csvParse(text, (r) => {
      for (const k in r) {
        const v = r[k];
        if (v === "" || v == null) r[k] = null;
        else if (allNumericExcept ? !allNumericExcept.has(k) : num.has(k) || k.startsWith("vol_")) {
          const n = +v;
          if (!isNaN(n)) r[k] = n;
        }
      }
      return r;
    });
  }

  /** Measures may be names or objects {name, agg, weight}. <measure>_se rolls up as
   *  root-sum-of-squares; ratio-like names are non-additive unless an agg is given. */
  function normMeasures(list) {
    return (list || []).map((m) => {
      const o = typeof m === "string" ? { name: m } : Object.assign({}, m);
      if (!o.agg) o.agg = /_se$/.test(o.name) ? "se" : NON_ADDITIVE.test(o.name) ? "none" : "sum";
      return o;
    });
  }

  /** Decode geometry to {links:[{id,a,b,fclass,name,lonlat,length_mi}], byId, byNodes}. Accepts the
   *  v0.4 columnar form (nodes + links + shapes chained from node a) and the earlier per-link form. */
  function decodeGeometry(g) {
    if (!g || g._decoded) return g;
    const q = g.quantization || 1;
    if (g.nodes && !Array.isArray(g.links)) {
      const nx = new Map();
      g.nodes.id.forEach((id, i) => nx.set(id, [g.nodes.x[i], g.nodes.y[i]]));
      const L = g.links;
      const links = [];
      for (let i = 0; i < L.id.length; i++) {
        const a = nx.get(L.a[i]), b = nx.get(L.b[i]);
        if (!a || !b) continue;
        const pts = [[a[0] * q, a[1] * q]];
        const sh = g.shapes && g.shapes[String(L.id[i])];
        if (sh) {
          let x = a[0], y = a[1];
          for (let k = 0; k + 1 < sh.length; k += 2) { x += sh[k]; y += sh[k + 1]; pts.push([x * q, y * q]); }
        }
        pts.push([b[0] * q, b[1] * q]);
        links.push({ id: L.id[i], a: L.a[i], b: L.b[i], fclass: L.fclass[i], fclass_native: L.fclass_native ? L.fclass_native[i] : null,
          name: L.name ? L.name[i] : null, lonlat: pts });
      }
      g.links = links;
    } else {
      for (const l of g.links) {
        const out = [];
        let x = 0, y = 0;
        l.coords.forEach((c, i) => { x = i === 0 ? c[0] : x + c[0]; y = i === 0 ? c[1] : y + c[1]; out.push([x * q, y * q]); });
        l.lonlat = out;
      }
    }
    for (const l of g.links) {
      if (l.length_mi != null) continue;
      let mi = 0;
      for (let k = 1; k < l.lonlat.length; k++) {
        const [x0, y0] = l.lonlat[k - 1], [x1, y1] = l.lonlat[k];
        mi += Math.hypot((x1 - x0) * 54.0, (y1 - y0) * 69.0); // miles per degree near 38.6 N
      }
      l.length_mi = mi;
    }
    g.byId = new Map(g.links.map((l) => [l.id, l]));
    g.byNodes = new Map();
    for (const l of g.links) {
      const k = Math.min(l.a, l.b) + "-" + Math.max(l.a, l.b);
      g.byNodes.set(k, g.byNodes.has(k) ? null : l); // null marks an ambiguous pair
    }
    g._decoded = true;
    return g;
  }

  async function loadPackage(reader, sid, root) {
    const manifest = await json(reader, sid + "/manifest.json", root);
    if (!manifest) return null;
    const pkg = {
      id: sid, root, manifest,
      label: (manifest.scenario && manifest.scenario.label) || sid,
      kind: manifest.kind || "model",
      tables: {}, links: {}, linksDay: null, transit: {}, diag: {}, counts: null,
    };
    const dayId = (manifest.periods && manifest.periods.highway_daily && manifest.periods.highway_daily.id) || "day";
    const jobs = [];
    for (const t of manifest.tables || []) {
      const measures = normMeasures(t.measures);
      const path = sid + "/" + t.file;
      if (/^links_/.test(t.id) || (t.file || "").startsWith("network/links_")) {
        const period = t.period || t.id.replace(/^links_/, "");
        jobs.push(reader.text(path, root).then((txt) => {
          const rows = parseCsv(txt, null, LINK_TEXT);
          if (!rows) return;
          if (period === dayId) pkg.linksDay = rows;
          else pkg.links[period] = rows;
        }));
        continue;
      }
      if (t.id === "counts" || t.file === "network/counts.csv") {
        jobs.push(reader.text(path, root).then((txt) => { pkg.counts = parseCsv(txt, ["link_id", "a", "b", "count"]); }));
        continue;
      }
      const numeric = measures.map((m) => m.name);
      if (DIAG[t.id]) numeric.push("iteration", "feedback_iteration"); // ordered dims in diagnostics
      jobs.push(reader.text(path, root).then((txt) => {
        const rows = parseCsv(txt, numeric);
        if (!rows) return;
        if (DIAG[t.id]) pkg.diag[DIAG[t.id]] = rows;
        if (SUPPLY[t.id]) pkg.transit[SUPPLY[t.id]] = rows;
        pkg.tables[t.id] = { id: t.id, dims: t.dims || [], measures, measureByName: new Map(measures.map((m) => [m.name, m])), rows, bins: t.bins || null, meta: t };
      }));
    }
    await Promise.all(jobs);

    // Observed packages keep their values in observed_* columns; expose them under the
    // model measure names so an observed package can serve as a reference.
    if (pkg.kind === "observed") {
      for (const [tid, col, obs] of [["transit_lines", "boardings", "observed_boardings"], ["transit_stops", "ons", "observed_ons"]]) {
        const t = pkg.tables[tid];
        if (!t) continue;
        for (const r of t.rows) if (r[col] == null) r[col] = r[obs];
        t.rows = t.rows.filter((r) => r[col] != null);
        pkg.transit[SUPPLY[tid]] = t.rows;
      }
    }
    pkg.hasLinks = Object.keys(pkg.links).length > 0 || !!pkg.linksDay;
    pkg.omitted = new Set((reader.embed && reader.embed.omitted && reader.embed.omitted[sid]) || []);
    pkg.dayId = dayId;
    return pkg;
  }

  async function loadViewerConfig(reader) {
    if (reader.mode === "embedded") return reader.embed.viewer;
    const get = async (u) => { try { const r = await fetch(u, { cache: "no-cache" }); return r.ok ? r.json() : null; } catch (e) { return null; } };
    const base = window.ABMD_CONFIG_BASE || "";
    return { views: await get(base + "config/views.json"), labels: await get(base + "config/labels.json") };
  }

  /** Normalize project.json variants into one shape the viewer uses. */
  function normProject(p) {
    const out = Object.assign({}, p);
    out.id = (p.project && p.project.id) || p.project_id || "default";
    out.name = (p.project && p.project.name) || p.name || "";
    out.agency = (p.project && p.project.agency) || p.agency || "";
    out.agency_short = (p.project && p.project.agency_short) || p.agency_short || "";
    // code labels: {dim: {code: label}}; project "labels" may instead hold geography level names
    out.code_labels = Object.assign({}, p.code_labels || {});
    for (const k in p.labels || {}) if (p.labels[k] && typeof p.labels[k] === "object") out.code_labels[k] = p.labels[k];
    // area geometry by level: {district: {id, key, label_field}}
    out.area_geometry = Object.assign({}, p.geometry || {});
    // outline layers drawn over maps for context: {county: {id, label, source}}
    out.boundaries = Object.assign({}, p.boundaries || {});
    for (const lvl of (p.geography && p.geography.levels) || []) {
      if (lvl && typeof lvl === "object" && lvl.geometry) out.area_geometry[lvl.id] = { id: lvl.geometry, key: lvl.key || "id", label_field: lvl.label_field || "label" };
    }
    return out;
  }

  A.loadLibrary = async function (progress) {
    const reader = makeReader();
    const raw = await json(reader, "project.json");
    if (!raw && !reader.extra.length) throw new Error(reader.mode === "served"
      ? `No project.json at ${reader.base}. Point the viewer at a library folder with ?library=<path>.`
      : "The embedded report has no project.json.");
    const project = normProject(raw || {});
    const cfg = await loadViewerConfig(reader);
    const libViews = await json(reader, "views.json"); // optional project override
    // index.json (written by the build driver) lists the packages; a static viewer cannot list folders
    const index = await json(reader, "index.json");
    const listed = index && index.scenarios ? index.scenarios.map((x) => (typeof x === "string" ? x : x.id)) : project.scenarios || [];
    const wanted = listed.map((id) => ({ id, root: null }));
    for (const x of reader.extra) {
      const i = wanted.findIndex((w) => w.id === x.id);
      if (i >= 0) wanted[i] = x; else wanted.push(x); // an explicit package replaces a library one with the same id
    }
    if (!wanted.length) throw new Error("This library has no index.json listing its scenarios, and none were given with ?pkg=. The build driver writes index.json; a static viewer cannot list folders.");
    const packages = {};
    let done = 0;
    await Promise.all(wanted.map(async (w) => {
      const p = await loadPackage(reader, w.id, w.root);
      if (p) packages[w.id] = p;
      done += 1;
      if (progress) progress(done, wanted.length);
    }));
    const order = wanted.map((w) => w.id).filter((id) => packages[id]);
    // geometry: one file per distinct network, read from the library the package came from
    const geometry = {};
    const want = new Map();
    for (const id of order) {
      const p = packages[id];
      if (p.manifest.geometry_id && !want.has(p.manifest.geometry_id)) want.set(p.manifest.geometry_id, p.root);
    }
    for (const lvl of Object.values(project.area_geometry)) if (!want.has(lvl.id)) want.set(lvl.id, null);
    for (const b of Object.values(project.boundaries || {})) if (b && b.id && !want.has(b.id)) want.set(b.id, null);
    await Promise.all([...want].map(([gid, root]) => json(reader, "_geometry/" + gid + ".json", root).then((g) => {
      if (g) geometry[gid] = g.type === "FeatureCollection" ? g : decodeGeometry(g);
    })));
    // link-match crosswalks between distinct networks (either direction may exist)
    const matches = {};
    const nets = [...want].filter(([g]) => geometry[g] && geometry[g].links);
    const mJobs = [];
    for (const [g1, r1] of nets) for (const [g2] of nets) {
      if (g1 === g2) continue;
      mJobs.push(reader.text("_geometry/match_" + g1 + "__" + g2 + ".csv", r1).then((t) => {
        if (t) matches[g1 + "__" + g2] = parseCsv(t, ["link_id", "ref_link_id", "flip"]);
      }));
    }
    await Promise.all(mJobs);
    return {
      reader: reader.mode, rd: reader, viewerCfg: cfg, rawProject: raw, project, views: libViews || (cfg && cfg.views), labels: mergeLabels(cfg && cfg.labels, project.code_labels),
      packages, order, geometry, matches,
      current: reader.mode === "embedded" ? reader.embed.current : null,
    };
  };

  function mergeLabels(base, over) {
    const out = JSON.parse(JSON.stringify(base || {}));
    for (const dim in over || {}) if (over[dim] && typeof over[dim] === "object") out[dim] = Object.assign(out[dim] || {}, over[dim]);
    return out;
  }

  A.parseCsv = parseCsv;
})(window.ABMD);
