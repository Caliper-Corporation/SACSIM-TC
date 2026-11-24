/* Shell: branding, scenario/reference pickers, tab rail, tab rendering, persistence. */
(function (A) {
  "use strict";
  const NONE = "__none";
  let lib = null;
  let viewCfg = null;
  const state = { scenario: null, reference: null, tab: null, mode: "scenario" };
  const vstates = {};
  let cleanups = {};
  let panels = [];
  let storeKey = "abmd";

  // ------------------------------------------------------------------ persistence
  function loadPrefs() {
    try { return JSON.parse(localStorage.getItem(storeKey) || "{}"); } catch (e) { return {}; }
  }
  function savePrefs() {
    try {
      localStorage.setItem(storeKey, JSON.stringify({ scenario: state.scenario, reference: state.reference == null ? NONE : state.reference, tab: state.tab, mode: state.mode }));
    } catch (e) { /* storage may be unavailable from file:// in some browsers */ }
  }

  function modelIds() { return lib.order.filter((id) => lib.packages[id].kind === "model"); }

  function resolveInitial() {
    const prefs = loadPrefs();
    const models = modelIds();
    const base = lib.project.default_reference;
    // scenario: ?scenario=<id> (set by a host such as TransCAD for its current
    // scenario) wins, then the viewer's stored choice
    const asked = new URLSearchParams(location.search).get("scenario");
    if (asked && models.includes(asked)) state.scenario = asked;
    else if (prefs.scenario && models.includes(prefs.scenario)) state.scenario = prefs.scenario;
    else if (lib.current && models.includes(lib.current)) state.scenario = lib.current;
    else state.scenario = models.filter((id) => id !== base).slice(-1)[0] || models[0];
    // reference: the viewer's stored choice, else the run's override, else the project base
    const scenMan = lib.packages[state.scenario].manifest;
    let ref;
    if (prefs.reference === NONE) ref = null;
    else if (prefs.reference && lib.packages[prefs.reference]) ref = prefs.reference;
    else if (scenMan.default_reference && lib.packages[scenMan.default_reference]) ref = scenMan.default_reference;
    else if (base && lib.packages[base]) ref = base;
    else ref = null;
    if (ref === state.scenario && !(prefs.reference === ref)) ref = null;
    state.reference = ref;
    state.mode = prefs.mode || "scenario";
    const hash = decodeURIComponent(location.hash.slice(1));
    state.tab = hash || prefs.tab || null;
  }

  // ------------------------------------------------------------------ branding
  function applyBranding() {
    const pr = lib.project;
    const b = pr.branding || {};
    const title = b.title || (pr.name ? pr.name + " model dashboard" : "Model dashboard");
    document.title = title;
    A.siteTitle = title;
    // Two-line title: the model name large, "model dashboard" beneath it. An explicit
    // branding.title stays a single line.
    const h1 = document.querySelector(".brand-title");
    if (!b.title && pr.name) {
      h1.replaceChildren(A.el("span", { class: "brand-name", text: pr.name }), A.el("span", { class: "brand-kind", text: "model dashboard" }));
    } else {
      h1.textContent = title;
    }
    document.querySelector(".brand-agency").textContent = pr.agency || "";
    const logo = document.querySelector(".brand-logo");
    if (b.logo) {
      logo.src = /^(data:|https?:|\/)/.test(b.logo) ? b.logo : (new URLSearchParams(location.search).get("library") || "./").replace(/\/?$/, "/") + b.logo;
      logo.alt = pr.agency_short || pr.agency || "";
      logo.hidden = false;
    }
    const cols = Object.assign({}, b.colors || {});
    // the masthead text must read on the brand color (WCAG 1.4.3): pick the ink with more contrast,
    // and if neither reaches 4.5:1, darken (or lighten) the band until it does
    if (cols.primary) {
      const ink = cols.primary_ink || (A.contrast(cols.primary, "#fff") >= A.contrast(cols.primary, "#17252b") ? "#ffffff" : "#17252b");
      let band = d3.hsl(cols.primary);
      const lighter = A.contrast(ink, "#fff") < 2;          // dark ink: lighten the band
      for (let k = 0; k < 40 && A.contrast(band.formatHex(), ink) < 4.5; k++) band.l = Math.max(0, Math.min(1, band.l + (lighter ? 0.02 : -0.02)));
      if (band.formatHex() !== d3.color(cols.primary).formatHex()) console.info("Brand color adjusted for contrast:", cols.primary, "->", band.formatHex());
      cols.primary = band.formatHex();
      cols.primary_ink = ink;
    }
    if (cols.primary) document.documentElement.style.setProperty("--brand", cols.primary);
    if (cols.primary_ink) document.documentElement.style.setProperty("--brand-ink", cols.primary_ink);
    if (cols.accent) document.documentElement.style.setProperty("--accent", cols.accent);
    // Masthead controls are drawn as white-on-dark; a light brand color needs the dark variant.
    const ink = (cols.primary_ink || "#ffffff").replace("#", "");
    const inkLum = parseInt(ink.slice(0, 2), 16) * 0.299 + parseInt(ink.slice(2, 4), 16) * 0.587 + parseInt(ink.slice(4, 6), 16) * 0.114;
    document.documentElement.dataset.brandInk = inkLum < 128 ? "dark" : "light";
    const notice = document.getElementById("notice");
    const isMock = lib.order.some((id) => lib.packages[id].manifest.mock);
    if (pr.notice || isMock) {
      notice.innerHTML = `<strong>${isMock ? "Mock data." : "Note."}</strong> ${A.esc(pr.notice || "Some packages in this library are mock data.")}`;
      notice.hidden = false;
    }
    storeKey = "abmd:" + (pr.id || "default");
  }

  // ------------------------------------------------------------------ pickers
  function buildPickers() {
    const ps = document.getElementById("pick-scenario");
    const pr = document.getElementById("pick-reference");
    ps.innerHTML = "";
    pr.innerHTML = "";
    for (const id of modelIds()) ps.append(A.el("option", { value: id, text: lib.packages[id].label }));
    ps.value = state.scenario;
    pr.append(A.el("option", { value: NONE, text: "No reference" }));
    const kinds = [["model", "Model runs"], ["observed", "Observed data"]];
    const present = kinds.filter(([k]) => lib.order.some((id) => lib.packages[id].kind === k));
    for (const [k, lbl] of present) {
      const parent = present.length > 1 ? A.el("optgroup", { label: lbl }) : pr;
      for (const id of lib.order.filter((x) => lib.packages[x].kind === k)) {
        const isBase = id === lib.project.default_reference;
        parent.append(A.el("option", { value: id, text: lib.packages[id].label + (isBase ? " (project base)" : "") }));
      }
      if (parent !== pr) pr.append(parent);
    }
    pr.value = state.reference == null ? NONE : state.reference;
    ps.onchange = () => setScenario(ps.value);
    pr.onchange = () => setReference(pr.value === NONE ? null : pr.value);
    const swap = document.getElementById("swap");
    swap.disabled = !state.reference || lib.packages[state.reference].kind !== "model";
    swap.onclick = () => {
      if (!state.reference) return;
      const s = state.scenario;
      state.scenario = state.reference;
      state.reference = s;
      afterSelection();
    };
    const gm = document.getElementById("global-mode");
    gm.innerHTML = "";
    const seg = A.seg(A.MODES.map((m) => Object.assign({}, m, { disabled: m.value !== "scenario" && !state.reference })), state.reference ? state.mode : "scenario", (v) => {
      state.mode = v;
      for (const k in vstates) vstates[k].mode = v;
      savePrefs();
      renderTab();
    });
    gm.append(seg);
  }

  function setScenario(id) {
    state.scenario = id;
    if (state.reference === id) state.reference = null;
    afterSelection();
  }
  function setReference(id) {
    state.reference = id;
    if (!id) { state.mode = "scenario"; for (const k in vstates) vstates[k].mode = "scenario"; }
    afterSelection();
  }
  function afterSelection() {
    savePrefs();
    buildPickers();
    buildRail();
    renderTab();
  }

  // ------------------------------------------------------------------ rail and tabs
  function tabAvailable(tab) {
    if (tab.pair === "observed") return true; // validation tabs always show, with a clear empty state
    const s = lib.packages[state.scenario];
    const r = state.reference ? lib.packages[state.reference] : null;
    return tab.views.some((v) => v.type !== "scenarios" && v.type !== "notes" && v.type !== "section" && (A.viewAvailable(v, s) || A.viewAvailable(v, r)));
  }

  function visibleTabs() {
    return viewCfg.tabs.filter((t) => t.always || tabAvailable(t));
  }

  function buildRail() {
    const rail = document.getElementById("rail");
    rail.innerHTML = "";
    const tabs = visibleTabs();
    if (!tabs.find((t) => t.id === state.tab)) state.tab = tabs[0] && tabs[0].id;
    for (const g of viewCfg.groups) {
      const gt = tabs.filter((t) => t.group === g.id);
      if (!gt.length) continue;
      const box = A.el("div", { class: "rail-group" });
      if (g.label) box.append(A.el("h2", { text: g.label }));
      for (const t of gt) {
        const a = A.el("a", { href: "#" + t.id, text: t.label, "aria-current": t.id === state.tab ? "page" : null });
        a.addEventListener("click", (e) => { e.preventDefault(); goTab(t.id); });
        box.append(a);
      }
      rail.append(box);
    }
    const s = lib.packages[state.scenario];
    const pf = s.manifest.platform || {};
    if (A.shareButton && window.CompressionStream) rail.append(A.el("div", { class: "rail-share" }, A.shareButton(lib, state)));
    rail.append(A.el("div", { class: "rail-foot", text: pf.software ? `Produced by ${pf.software} ${pf.version || ""}`.trim() : "" }));
  }

  function goTab(id) {
    state.tab = id;
    history.replaceState(null, "", "#" + id);
    savePrefs();
    for (const a of document.querySelectorAll(".rail a")) a.setAttribute("aria-current", a.getAttribute("href") === "#" + id ? "page" : "false");
    renderTab();
    document.getElementById("content").scrollTop = 0;
  }

  function runAllCleanups() {
    for (const k in cleanups) for (const fn of cleanups[k]) { try { fn(); } catch (e) { /* ignore */ } }
    cleanups = {};
  }

  function targets() {
    const d = JSON.parse(JSON.stringify(viewCfg.validation_targets || {}));
    const pt = (lib.project.validation && lib.project.validation.targets) || {};
    for (const k in pt) d[k] = pt[k] && typeof pt[k] === "object" && !Array.isArray(pt[k]) ? Object.assign(d[k] || {}, pt[k]) : pt[k];
    return d;
  }

  function makeCtx(refOverride) {
    const scen = lib.packages[state.scenario];
    const ref = refOverride !== undefined ? refOverride : state.reference ? lib.packages[state.reference] : null;
    const lab = A.makeLabeler(lib, scen);
    const dims = (lib.labels && lib.labels._dims) || {};
    return {
      lib, scen, ref, hasRef: !!ref,
      scenLabel: scen.label, refLabel: ref ? ref.label : "",
      noise: Object.assign({ min_records: 30, pct_min_base_records: 100 }, lib.project.noise || {}),
      label: lab.label, domain: lab.domain, order: lab.order, targets: targets(),
      dimTitle: (d) => dims[d] || dims[(lib.labels._aliases || {})[d]] || d.replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase()),
      setScenario, setReference,
      addCleanup: (id, fn) => { (cleanups[id] = cleanups[id] || []).push(fn); },
      runCleanups: (id) => { for (const fn of cleanups[id] || []) { try { fn(); } catch (e) { /* ignore */ } } delete cleanups[id]; },
    };
  }

  function renderTab() {
    runAllCleanups();
    A.hideTip(true);
    const content = document.getElementById("content");
    content.innerHTML = "";
    panels = [];
    const tab = viewCfg.tabs.find((t) => t.id === state.tab);
    if (!tab) { content.append(A.el("div", { class: "empty-state", text: "Nothing to show for this selection." })); return; }
    let ctx = makeCtx();
    let desc = tab.description;
    document.title = `${tab.label} – ${A.siteTitle || document.title}`;
    if (tab.pair === "observed") {
      const obs = A.pairedObserved(lib, ctx.scen);
      const yr = ctx.scen.manifest.scenario && ctx.scen.manifest.scenario.year;
      if (!obs) {
        content.append(A.el("div", { class: "tab-head" }, [A.el("h2", { text: tab.label })]));
        content.append(A.el("div", { class: "empty-state", text: `No observed data for ${ctx.scenLabel} (${yr}). Validation needs an observed package in the library with a data year within 3 years of the scenario.` }));
        return;
      }
      ctx = makeCtx(obs);
      desc = `${ctx.scenLabel} against ${obs.label}. ${tab.description || ""}`.trim();
    }
    content.append(A.el("div", { class: "tab-head" }, [A.el("h2", { text: tab.label }), desc ? A.el("p", { text: desc }) : null]));
    // the page title names the open tab (WCAG 2.4.2)
    document.title = `${tab.label} – ${A.siteTitle || document.title}`;
    const grid = A.el("div", { class: "grid" });
    content.append(grid);
    let shown = 0;
    // views the model has no data for (not-modeled slots, or a scenario lacking the table) go last,
    // keeping the configured order within each group
    const gaps = (v) => v.type === "not_modeled" || !A.viewAvailable(v, ctx.scen);
    const ordered = tab.views.filter((v) => !gaps(v)).concat(tab.views.filter(gaps));
    for (const spec of ordered) {
      // comparison-only views (and their section heading) need a model reference
      if (spec.needsReference && !(ctx.hasRef && ctx.ref.kind === "model")) continue;
      if (spec.type === "section") {
        grid.append(A.el("div", { class: "section-head w-full" }, [A.el("h3", { text: spec.title }), spec.text ? A.el("p", { text: spec.text }) : null]));
        continue;
      }
      if (!(A.viewAvailable(spec, ctx.scen) || A.viewAvailable(spec, ctx.ref))) continue;
      if (!A.viewAvailable(spec, ctx.scen) && !["scenarios", "notes"].includes(spec.type)) {
        // the reference has it but the scenario does not: say so instead of hiding silently
        const p = A.el("section", { class: "view w-" + (spec.width || "half") }, [A.el("h3", { class: "view-title", text: spec.title }), A.el("div", { class: "empty-state", text: `${ctx.scenLabel} does not include this output.` })]);
        grid.append(p);
        continue;
      }
      const id = spec.id;
      const vs = (vstates[id] = vstates[id] || { mode: tab.pair ? "scenario" : state.mode, filters: {} });
      const p = A.renderView(spec, ctx, vs);
      grid.append(p.el);
      p.draw();
      panels.push({ p, spec });
      shown += 1;
    }
    if (!shown) grid.append(A.el("div", { class: "empty-state w-full", text: "Neither package has the outputs this tab needs." }));
  }

  let lastWidth = window.innerWidth;
  window.addEventListener("resize", A.debounce(() => {
    if (Math.abs(window.innerWidth - lastWidth) < 30) return;
    lastWidth = window.innerWidth;
    for (const { p, spec } of panels) if (!/^map_/.test(spec.type)) p.redraw();
  }, 200));
  window.addEventListener("hashchange", () => {
    const id = decodeURIComponent(location.hash.slice(1));
    if (id && id !== state.tab && viewCfg.tabs.find((t) => t.id === id)) goTab(id);
  });

  // ------------------------------------------------------------------ boot
  async function boot() {
    const loading = document.getElementById("loading");
    try {
      lib = await A.loadLibrary((done, n) => { loading.textContent = `Loading scenario library: ${done} of ${n} packages…`; });
      A.lib = lib; // before the first render: link pairing and map availability read it
      viewCfg = lib.views;
      if (!viewCfg || !viewCfg.tabs) throw new Error("No view configuration found (config/views.json).");
      applyBranding();
      resolveInitial();
      buildPickers();
      buildRail();
      renderTab();
      A.state = state;
    } catch (err) {
      console.error(err);
      loading.textContent = err.message;
      loading.classList.add("empty-state");
    }
  }
  document.addEventListener("DOMContentLoaded", boot);
})(window.ABMD);
