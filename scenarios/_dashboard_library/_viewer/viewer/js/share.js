/* "Save a shareable copy": a dialog to choose what goes into a single-file copy of the dashboard
   (scenarios, reference, pages, level of detail), a live size estimate against email limits, then
   the file saved where the user picks (Save As dialog where the browser has one, otherwise the
   browser's download). The user sends or posts the file themselves.

   The file is the same format as viewer/build_report.py's single-file report: the viewer's CSS
   and scripts inlined, and the data in <script id="abmd-embed"> ({format: 1, current, viewer,
   files, omitted}; files over 32 KB gzip + base64). From a served library the parts are fetched;
   from a single-file report they are taken from the page itself. */
(function (A) {
  "use strict";

  const MB = 1024 * 1024;
  const WARN_MB = 20, MAX_MB = 25;
  const GZIP_OVER = 32 * 1024;
  const PEAKS = ["h07", "h08", "h17"];
  const LINK_VIEWS = new Set(["map_links", "link_histogram", "corridors", "corridor_sankey", "overloading", "validation_counts", "validation_rmse", "validation_screenlines"]);
  const ANIM_TABLES = new Set(["presence_by_hex_hour", "day_sample", "day_sample_100"]);
  // the page as delivered, before the viewer changes it (single-file reports re-pack from this);
  // this listener is registered before app.js's, so it runs before the viewer boots
  let PRISTINE = null;
  document.addEventListener("DOMContentLoaded", () => {
    if (document.getElementById("abmd-embed")) PRISTINE = "<!DOCTYPE html>\n" + document.documentElement.outerHTML;
  });

  // a "save to disk" arrow into a tray
  const SHARE_ICON = '<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path d="M12 3v11M7 9.5l5 5 5-5" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/><path d="M4 15v4.5h16V15" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  /** The sidebar's "Save a shareable copy" button. */
  A.shareButton = function (lib, state) {
    const b = A.el("button", { type: "button", class: "share-btn" });
    b.innerHTML = SHARE_ICON + "<span>Save a shareable copy</span>";
    b.addEventListener("click", () => openDialog(lib, state));
    return b;
  };

  // ---------------------------------------------------------------- what a package contains
  function packageFiles(pkg) {
    const man = pkg.manifest;
    const out = [];
    const seen = new Set();
    const add = (path, meta) => { if (!seen.has(path)) { seen.add(path); out.push(Object.assign({ path }, meta)); } };
    add("manifest.json", { kind: "manifest" });
    const day = (man.periods && man.periods.highway_daily && man.periods.highway_daily.id) || "day";
    for (const t of man.tables || []) {
      if (!t.file) continue;
      const lp = /^network\/links_(.+)\.csv$/.exec(t.file);
      add(t.file, lp ? { kind: "links", period: lp[1], isDay: lp[1] === day, id: t.id } : { kind: kindOf(t.file), id: t.id });
    }
    for (const [key, rel] of Object.entries(man.files || {})) {
      if (key === "links") {
        for (const p of (man.periods && man.periods.highway) || []) add(rel.replace("{period}", p.id), { kind: "links", period: p.id, isDay: false, id: "links_" + p.id });
        add(rel.replace("{period}", day), { kind: "links", period: day, isDay: true, id: "links_" + day });
      } else add(rel, { kind: kindOf(rel), id: key });
    }
    return out;
  }
  function kindOf(path) {
    if (path.startsWith("network/counts")) return "counts";
    if (path.startsWith("network/")) return "links";
    if (path.startsWith("transit/")) return "transit";
    if (path.startsWith("diagnostics/")) return "diagnostics";
    return "table";
  }

  /** Which tables each tab refers to (by id anywhere in its views), and whether it maps links. */
  function tabNeeds(views) {
    const out = new Map();
    for (const t of views.tabs || []) {
      const txt = JSON.stringify(t);
      out.set(t.id, { txt, links: (t.views || []).some((v) => LINK_VIEWS.has(v.type)), transit: /transit|"tr_|map_stops/.test(txt), diag: t.id === "diagnostics" || /run_status|convergence|feedback|steps|messages/.test(txt) });
    }
    return out;
  }

  // ---------------------------------------------------------------- encoding
  const encCache = new Map();
  async function encode(text) {
    const raw = new TextEncoder().encode(text);
    if (raw.length <= GZIP_OVER) return { v: text, n: raw.length };
    const gz = new Uint8Array(await new Response(new Blob([raw]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer());
    let bin = "";
    for (let i = 0; i < gz.length; i += 0x8000) bin += String.fromCharCode.apply(null, gz.subarray(i, i + 0x8000));
    const b64 = btoa(bin);
    return { v: { gz: b64 }, n: b64.length };
  }
  /** An embedded file, encoded; from a single-file report the stored form is reused as is. */
  async function fileEntry(lib, path, root, transform) {
    const key = (root || "") + "|" + path + (transform ? "|t" : "");
    if (encCache.has(key)) return encCache.get(key);
    let ent = null;
    const rd = lib.rd;
    if (rd.mode === "embedded" && !transform) {
      const v = rd.embed.files[path];
      if (v != null) ent = { v, n: typeof v === "string" ? v.length : v.gz.length };
    } else {
      const text = await rd.text(path, root);
      if (text != null) ent = await encode(transform ? transform(text) : text);
    }
    encCache.set(key, ent);
    return ent;
  }
  /** Link files for the share: rounded, zero-volume rows and vol_pce dropped (as build_report.py). */
  function trimLinks(text) {
    const lines = text.split("\n").filter((l) => l.length);
    const hdr = lines[0].split(",");
    const keep = hdr.map((k, i) => (k === "vol_pce" ? -1 : i)).filter((i) => i >= 0);
    const vi = hdr.indexOf("vol_total");
    const out = [keep.map((i) => hdr[i]).join(",")];
    for (const line of lines.slice(1)) {
      const r = line.split(",");
      if (vi >= 0 && r[vi] !== "" && +r[vi] === 0) continue;
      out.push(keep.map((i) => {
        const k = hdr[i], v = r[i];
        if (v === "" || v == null || k === "link_id" || k === "dir") return v || "";
        if (k.startsWith("vol_") || k === "capacity" || k === "vmt") return String(Math.round(+v));
        if (k === "vc") return (+v).toFixed(3);
        return (+v).toFixed(1);
      }).join(","));
    }
    return out.join("\n") + "\n";
  }

  // ---------------------------------------------------------------- the plan: files for a selection
  async function plan(lib, sel, onProgress) {
    const views = lib.viewerCfg ? lib.viewerCfg.views : lib.views;
    const needs = tabNeeds(views);
    const kept = new Set(sel.tabs);
    const keptTxt = [...needs].filter(([id]) => kept.has(id)).map(([, n]) => n.txt).join("\n");
    const allTxt = [...needs.values()].map((n) => n.txt).join("\n");
    const anyLinks = [...needs].some(([id, n]) => kept.has(id) && n.links);
    const anyTransit = [...needs].some(([id, n]) => kept.has(id) && n.transit);
    const pkgIds = [sel.scenario].concat(sel.extra, sel.reference ? [sel.reference] : [], sel.observed).filter((v, i, a) => v && a.indexOf(v) === i);
    const files = {}, omitted = {};
    const jobs = [];
    for (const sid of pkgIds) {
      const pkg = lib.packages[sid];
      for (const f of packageFiles(pkg)) {
        let skip = false;
        if (f.kind === "links") {
          if (!anyLinks) skip = true;
          else if (!sel.allPeriods || sid !== sel.scenario) skip = !(f.isDay || PEAKS.includes(f.period)) && !(sel.allPeriods && sid === sel.scenario);
        } else if (f.kind === "transit") skip = !anyTransit;
        else if (f.kind === "table" && f.id) {
          const quoted = '"' + f.id + '"';
          // drop a table only when the pages left out are the only ones that use it
          if (allTxt.includes(quoted) && !keptTxt.includes(quoted)) skip = true;
          if (ANIM_TABLES.has(f.id) && (!sel.animations || sid !== sel.scenario || f.id === "day_sample_100" || !kept.has("animation"))) skip = true;
        }
        if (skip) { if (f.id && f.kind !== "manifest") (omitted[sid] = omitted[sid] || []).push(f.id); continue; }
        jobs.push({ path: sid + "/" + f.path, root: pkg.root, transform: f.kind === "links" ? trimLinks : null });
      }
    }
    // geometry: networks of the packages, area levels, outlines
    const geo = new Map();
    for (const sid of pkgIds) { const g = lib.packages[sid].manifest.geometry_id; if (g && !geo.has(g)) geo.set(g, lib.packages[sid].root); }
    const proj = JSON.parse(JSON.stringify(lib.rawProject || {}));
    if (!sel.detailMaps && proj.geometry) for (const lv of ["zone", "hex"]) delete proj.geometry[lv];
    for (const lvl of Object.values(proj.geometry || {})) if (lvl && lvl.id && !geo.has(lvl.id)) geo.set(lvl.id, null);
    for (const b of Object.values(proj.boundaries || {})) if (b && b.id && !geo.has(b.id)) geo.set(b.id, null);
    for (const [gid, root] of geo) jobs.push({ path: "_geometry/" + gid + ".json", root });
    const nets = [...geo.keys()].filter((g) => lib.geometry[g] && lib.geometry[g].links);
    for (const g1 of nets) for (const g2 of nets) if (g1 !== g2) jobs.push({ path: "_geometry/match_" + g1 + "__" + g2 + ".csv", root: geo.get(g1), optional: true });
    let done = 0;
    await Promise.all(jobs.map(async (j) => {
      const e = await fileEntry(lib, j.path, j.root, j.transform);
      if (e) files[j.path] = e;
      done += 1;
      if (onProgress) onProgress(done, jobs.length);
    }));
    // library files
    proj.default_reference = sel.reference || proj.default_reference;
    if (lib.rd.mode === "served") await inlineLogo(lib, proj);
    files["project.json"] = await encode(JSON.stringify(proj));
    const index = pkgIds.map((sid) => { const p = lib.packages[sid], m = p.manifest; return { id: sid, label: p.label, kind: p.kind, year: m.scenario && m.scenario.year, contract_version: m.contract_version }; });
    files["index.json"] = await encode(JSON.stringify({ scenarios: index }));
    const viewer = JSON.parse(JSON.stringify(lib.viewerCfg || { views: lib.views, labels: {} }));
    viewer.views.tabs = (viewer.views.tabs || []).filter((t) => kept.has(t.id));
    return { files, omitted, viewer };
  }
  async function inlineLogo(lib, proj) {
    const logo = proj.branding && proj.branding.logo;
    if (!logo || /^(data:|http)/.test(logo)) return;
    try {
      const r = await fetch(lib.rd.base + logo);
      if (!r.ok) return;
      const blob = await r.blob();
      proj.branding.logo = await new Promise((res) => { const fr = new FileReader(); fr.onload = () => res(fr.result); fr.readAsDataURL(blob); });
    } catch (e) { /* keep the path */ }
  }

  // ---------------------------------------------------------------- the page shell (viewer + libraries)
  let shellCache = null;
  async function shell() {
    if (shellCache) return shellCache;
    if (PRISTINE) {
      const i = PRISTINE.indexOf('<script type="application/json" id="abmd-embed">');
      const j = PRISTINE.indexOf("</script>", i);
      shellCache = { before: PRISTINE.slice(0, i), after: PRISTINE.slice(j + "</script>".length) };
      return shellCache;
    }
    const base = location.href.replace(/[#?].*$/, "").replace(/[^/]*$/, "");
    const get = async (rel, bin) => { const r = await fetch(new URL(rel, base), { cache: "no-cache" }); if (!r.ok) throw new Error("could not read " + rel); return bin ? r.blob() : r.text(); };
    let html = await get("index.html");
    const cssTags = [...html.matchAll(/<link rel="stylesheet" href="([^"]+)">/g)];
    for (const m of cssTags) {
      let css = await get(m[1]);
      const cssBase = new URL(m[1], base);
      for (const u of [...css.matchAll(/url\((["']?)([^)"']+)\1\)/g)]) {
        if (/^(data:|http|#)/.test(u[2])) continue;
        const r = await fetch(new URL(u[2], cssBase));
        if (!r.ok) continue;
        const blob = await r.blob();
        const data = await new Promise((res) => { const fr = new FileReader(); fr.onload = () => res(fr.result); fr.readAsDataURL(blob); });
        css = css.split(u[0]).join(`url("${data}")`);
      }
      html = html.replace(m[0], () => "<style>\n" + css + "\n</style>");
    }
    const first = html.indexOf('<script src="js/');
    let before = html.slice(0, first), after = html.slice(first);
    const inline = async (part) => {
      for (const m of [...part.matchAll(/<script src="([^"]+)"><\/script>/g)]) {
        const js = (await get(m[1])).replace(/<\/(script)/gi, "<\\/$1");
        part = part.replace(m[0], () => "<script>\n" + js + "\n</script>");
      }
      return part;
    };
    before = await inline(before);
    after = await inline(after);
    shellCache = { before, after: "\n" + after };
    return shellCache;
  }

  async function buildHtml(lib, sel, P) {
    const sh = await shell();
    const files = {};
    for (const [k, e] of Object.entries(P.files)) files[k] = e.v;
    const embed = { format: 1, current: sel.scenario, viewer: P.viewer, files, omitted: P.omitted };
    const data = JSON.stringify(embed).replace(/</g, "\\u003c");
    return sh.before + '<script type="application/json" id="abmd-embed">' + data + "</script>" + sh.after;
  }

  // for tests and debugging: build the file for a selection without the dialog
  A.SHARE = { plan, buildHtml };

  // ---------------------------------------------------------------- the dialog
  function openDialog(lib, state) {
    const views = lib.viewerCfg ? lib.viewerCfg.views : lib.views;
    const models = lib.order.filter((id) => lib.packages[id].kind === "model");
    const observed = lib.order.filter((id) => lib.packages[id].kind === "observed");
    const sel = {
      scenario: state.scenario, extra: [], reference: state.reference && lib.packages[state.reference] && lib.packages[state.reference].kind === "model" ? state.reference : null,
      observed: observed.slice(), tabs: (views.tabs || []).map((t) => t.id), allPeriods: true, detailMaps: true, animations: true,
    };
    const back = A.el("div", { class: "share-back" });
    const dlg = A.el("div", { class: "share-dlg", role: "dialog", "aria-modal": "true", "aria-labelledby": "share-title" });
    back.append(dlg);
    const opener = document.activeElement;
    const close = () => { back.remove(); document.removeEventListener("keydown", onKey); if (opener && opener.focus) opener.focus(); };
    // Esc closes; Tab stays inside the dialog while it is open (WCAG 2.4.3)
    const onKey = (e) => {
      if (e.key === "Escape") { close(); return; }
      if (e.key !== "Tab") return;
      const f = [...dlg.querySelectorAll("button, select, input, textarea, a[href]")].filter((x) => !x.disabled && x.offsetParent !== null);
      if (!f.length) return;
      if (e.shiftKey && document.activeElement === f[0]) { e.preventDefault(); f[f.length - 1].focus(); }
      else if (!e.shiftKey && document.activeElement === f[f.length - 1]) { e.preventDefault(); f[0].focus(); }
    };
    document.addEventListener("keydown", onKey);
    back.addEventListener("click", (e) => { if (e.target === back) close(); });

    const head = A.el("div", { class: "share-head" }, [A.el("h3", { id: "share-title", text: "Save a shareable copy" }), A.el("button", { type: "button", class: "close", "aria-label": "Close", text: "×", onclick: close })]);
    const body = A.el("div", { class: "share-body" });
    const foot = A.el("div", { class: "share-foot" });
    dlg.append(head, body, foot);

    const cb = (label, checked, onChange, disabled, title) => {
      const i = A.el("input", { type: "checkbox" });
      i.checked = checked; i.disabled = !!disabled;
      i.addEventListener("change", () => { onChange(i.checked); refresh(); });
      return A.el("label", { class: "share-cb", title: title || null }, [i, A.el("span", { text: label })]);
    };
    const section = (title, ...kids) => A.el("fieldset", { class: "share-sec" }, [A.el("legend", { text: title })].concat(kids));

    // scenarios
    const scenSel = A.select(models.map((id) => ({ value: id, label: lib.packages[id].label })), sel.scenario, (v) => { sel.scenario = v; sel.extra = sel.extra.filter((x) => x !== v); if (sel.reference === v) sel.reference = null; redrawScen(); refresh(); }, "Scenario");
    const scenBox = A.el("div");
    const redrawScen = () => {
      scenBox.innerHTML = "";
      const refOpts = [{ value: "", label: "No reference" }].concat(models.filter((id) => id !== sel.scenario).map((id) => ({ value: id, label: lib.packages[id].label })));
      scenBox.append(A.select(refOpts, sel.reference || "", (v) => { sel.reference = v || null; sel.extra = sel.extra.filter((x) => x !== v); redrawScen(); refresh(); }, "Reference"));
      const others = models.filter((id) => id !== sel.scenario && id !== sel.reference);
      if (others.length) scenBox.append(A.el("div", { class: "share-sub", text: "Also include" }), ...others.map((id) => cb(lib.packages[id].label, sel.extra.includes(id), (c) => { sel.extra = c ? sel.extra.concat(id) : sel.extra.filter((x) => x !== id); })));
      if (observed.length) scenBox.append(A.el("div", { class: "share-sub", text: "Observed data (validation pages)" }), ...observed.map((id) => cb(lib.packages[id].label, sel.observed.includes(id), (c) => { sel.observed = c ? sel.observed.concat(id) : sel.observed.filter((x) => x !== id); })));
    };
    redrawScen();
    body.append(section("Scenarios", scenSel, scenBox));

    // pages
    const groups = views.groups || [{ id: null, label: null }];
    const pageBox = A.el("div", { class: "share-pages" });
    const allPages = A.el("div", { class: "share-links" }, [
      A.el("button", { type: "button", class: "link-btn", text: "All pages", onclick: () => { sel.tabs = (views.tabs || []).map((t) => t.id); redrawPages(); refresh(); } }),
      A.el("button", { type: "button", class: "link-btn", text: "None", onclick: () => { sel.tabs = []; redrawPages(); refresh(); } }),
    ]);
    const redrawPages = () => {
      pageBox.innerHTML = "";
      for (const g of groups) {
        const tabs = (views.tabs || []).filter((t) => (t.group || null) === (g.id || null) || (!g.id && !groups.some((x) => x.id === t.group)));
        if (!tabs.length) continue;
        pageBox.append(A.el("fieldset", { class: "share-group share-sec" }, [A.el("legend", { class: "share-sub", text: g.label || "Summary" })].concat(tabs.map((t) => cb(t.label, sel.tabs.includes(t.id), (c) => { sel.tabs = c ? sel.tabs.concat(t.id) : sel.tabs.filter((x) => x !== t.id); })))));
      }
    };
    redrawPages();
    body.append(section("Pages", allPages, pageBox));

    // detail
    body.append(section("Detail",
      cb("Every highway period for the scenario (otherwise daily and the 7–9 AM and 5–6 PM hours)", sel.allPeriods, (c) => { sel.allPeriods = c; }),
      cb("TAZ and hexagon maps", sel.detailMaps, (c) => { sel.detailMaps = c; }),
      cb("Animation data for the scenario (The day in motion)", sel.animations, (c) => { sel.animations = c; })));

    const proj = lib.project;
    body.append(A.el("p", { class: "share-sub", text: "The copy is one HTML file that opens in any web browser (Chrome, Edge or Firefox) and works offline. Email it, put it on a shared drive, or post it." }));

    // size bar and save
    const bar = A.el("div", { class: "share-bar" }, A.el("i"));
    const sizeTxt = A.el("div", { class: "share-size", role: "status" });
    const warn = A.el("div", { class: "share-warn", role: "alert" });
    const send = A.el("button", { type: "button", class: "share-send", text: "Save…" });
    const cancel = A.el("button", { type: "button", class: "link-btn", text: "Cancel", onclick: close });
    foot.append(A.el("div", { class: "share-meter" }, [bar, sizeTxt, warn]), A.el("div", { class: "share-actions" }, [cancel, send]));

    let seq = 0, lastPlan = null, shellSize = null;
    async function refresh() {
      const my = ++seq;
      send.disabled = true;
      sizeTxt.textContent = "Estimating size…";
      try {
        if (shellSize == null) { const sh = await shell(); shellSize = new TextEncoder().encode(sh.before + sh.after).length; }
        const P = await plan(lib, sel, (d, n) => { if (my === seq) sizeTxt.textContent = `Estimating size… ${d} of ${n} files`; });
        if (my !== seq) return;
        lastPlan = P;
        const bytes = shellSize + d3.sum(Object.values(P.files), (e) => e.n) + JSON.stringify(P.viewer).length + 200;
        paintSize(bytes);
      } catch (e) {
        if (my !== seq) return;
        sizeTxt.textContent = "Could not estimate the size: " + e.message;
      }
    }
    function paintSize(bytes) {
      const mb = bytes / MB;
      const t = Math.min(1, mb / MAX_MB);
      // cool to hot: blue up to the warning size, orange at 20 MB, red at the 25 MB cap
      const color = mb < WARN_MB ? d3.interpolateRgb("#3a7bd5", "#e0a030")(mb / WARN_MB) : mb < MAX_MB ? d3.interpolateRgb("#e0a030", "#d23b2a")((mb - WARN_MB) / (MAX_MB - WARN_MB)) : "#c0221a";
      bar.firstChild.style.width = (100 * t).toFixed(1) + "%";
      bar.firstChild.style.background = color;
      sizeTxt.textContent = `${mb.toFixed(1)} MB (most email accepts up to about ${MAX_MB} MB)`;
      warn.className = "share-warn";
      warn.textContent = "";
      if (mb > MAX_MB) { warn.classList.add("bad"); warn.textContent = `Over ${MAX_MB} MB: too large for most email. Share it another way, or leave out pages, scenarios or detail.`; }
      else if (mb >= WARN_MB) { warn.classList.add("warn"); warn.textContent = `Over ${WARN_MB} MB: some email systems may not accept a file this large.`; }
      send.disabled = !sel.tabs.length;
    }
    send.addEventListener("click", async () => {
      if (!lastPlan) return;
      send.disabled = true;
      send.textContent = "Preparing…";
      try {
        const html = await buildHtml(lib, sel, lastPlan);
        const name = `${(proj.name || "dashboard").replace(/[^\w-]+/g, "_")}_${sel.scenario}${sel.reference ? "_vs_" + sel.reference : ""}.html`;
        const blob = new Blob([html], { type: "text/html" });
        if (window.showSaveFilePicker) {
          // Save As dialog (Edge, Chrome, and the TransCAD window's WebView2)
          let handle;
          try {
            handle = await window.showSaveFilePicker({ suggestedName: name, types: [{ description: "Web page", accept: { "text/html": [".html"] } }] });
          } catch (e) {
            if (e.name === "AbortError") { send.textContent = "Save…"; send.disabled = false; return; }
            throw e;
          }
          const w = await handle.createWritable();
          await w.write(blob);
          await w.close();
        } else {
          // no Save As in this browser: the browser's own download
          const url = URL.createObjectURL(blob);
          const a = A.el("a", { href: url, download: name });
          document.body.append(a); a.click(); a.remove();
          setTimeout(() => URL.revokeObjectURL(url), 60000);
        }
        close();
      } catch (e) {
        send.textContent = "Save…";
        send.disabled = false;
        warn.className = "share-warn bad";
        warn.textContent = "Could not save the file: " + e.message;
      }
    });
    document.body.append(back);
    const first = dlg.querySelector(".share-body select, .share-body input") || dlg.querySelector("button.close");
    if (first) first.focus();
    refresh();
  }
})(window.ABMD || (window.ABMD = {}));
