/* Shared helpers: DOM, formatting, colors, tooltip. Classic script (no modules) so the
   viewer runs from file:// and inlines into a single HTML file without a bundler. */
window.ABMD = window.ABMD || {};
(function (A) {
  "use strict";

  // ------------------------------------------------------------------ DOM
  A.el = function (tag, attrs, children) {
    const e = document.createElement(tag);
    if (attrs) {
      for (const k in attrs) {
        const v = attrs[k];
        if (v == null || v === false) continue;
        if (k === "class") e.className = v;
        else if (k === "text") e.textContent = v;
        else if (k === "html") e.innerHTML = v;
        else if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
        else e.setAttribute(k, v === true ? "" : v);
      }
    }
    if (children) for (const c of [].concat(children)) if (c != null) e.append(c);
    return e;
  };

  A.esc = function (s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  };

  /** Segmented control. options: [{value,label,disabled,title}] */
  A.seg = function (options, value, onChange, cls) {
    const box = A.el("div", { class: "seg" + (cls ? " " + cls : ""), role: "radiogroup" });
    function paint(v) {
      for (const b of box.children) b.setAttribute("aria-checked", String(b.dataset.value === String(v)));
    }
    for (const o of options) {
      const b = A.el("button", { type: "button", role: "radio", "data-value": o.value, disabled: !!o.disabled, title: o.title || null, text: o.label });
      b.addEventListener("click", () => { paint(o.value); onChange(o.value); });
      box.append(b);
    }
    paint(value);
    box.setValue = paint;
    return box;
  };

  A.select = function (options, value, onChange, label) {
    const s = A.el("select", { class: "ctl-select", "aria-label": label || null });
    for (const o of options) {
      const op = A.el("option", { value: o.value, text: o.label });
      if (String(o.value) === String(value)) op.selected = true;
      s.append(op);
    }
    s.addEventListener("change", () => onChange(s.value));
    return label ? A.el("label", { class: "ctl" }, [A.el("span", { text: label }), s]) : s;
  };

  /** A range control: two handles on one track (spec {label, min, max, step, format: "clock"}).
   *  Calls onChange([lo, hi]) when a handle is released. */
  A.rangeSlider = function (spec, value, onChange) {
    const fmtV = (v) => (spec.format === "clock" ? A.clockHour(v) : String(v));
    const mk = (v) => A.el("input", { type: "range", min: String(spec.min), max: String(spec.max), step: String(spec.step || 1), value: String(v) });
    const a = mk(value[0]), b = mk(value[1]);
    a.setAttribute("aria-label", (spec.label || "Range") + ", from");
    b.setAttribute("aria-label", (spec.label || "Range") + ", to");
    const out = A.el("span", { class: "range-out" });
    const fill = A.el("i", { class: "range-fill" });
    const paint = () => {
      const lo = Math.min(+a.value, +b.value), hi = Math.max(+a.value, +b.value);
      out.textContent = lo === spec.min && hi === spec.max ? "All day" : `${fmtV(lo)}–${fmtV(hi)}`;
      a.setAttribute("aria-valuetext", fmtV(+a.value));
      b.setAttribute("aria-valuetext", fmtV(+b.value));
      const span = spec.max - spec.min;
      fill.style.left = (100 * (lo - spec.min)) / span + "%";
      fill.style.width = (100 * (hi - lo)) / span + "%";
    };
    const done = () => {
      let lo = +a.value, hi = +b.value;
      if (lo > hi) [lo, hi] = [hi, lo];
      if (hi === lo) hi = Math.min(spec.max, lo + (spec.step || 1));
      onChange([lo, hi]);
    };
    for (const el of [a, b]) { el.addEventListener("input", paint); el.addEventListener("change", done); }
    paint();
    return A.el("label", { class: "ctl" }, [A.el("span", { text: spec.label || "Range" }), A.el("span", { class: "range2" }, [A.el("i", { class: "range-track" }), fill, a, b]), out]);
  };
  A.clockHour = function (h) {
    const hh = ((Math.round(h) % 24) + 24) % 24;
    if (Math.round(h) === 24) return "12 AM";
    return hh === 0 ? "12 AM" : hh < 12 ? hh + " AM" : hh === 12 ? "12 PM" : hh - 12 + " PM";
  };

  // ------------------------------------------------------------------ formatting
  const nf0 = new Intl.NumberFormat("en-US", { maximumFractionDigits: 0 });
  const nf1 = new Intl.NumberFormat("en-US", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const nf2 = new Intl.NumberFormat("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const nf3 = new Intl.NumberFormat("en-US", { minimumFractionDigits: 3, maximumFractionDigits: 3 });

  function compact(v) {
    const a = Math.abs(v);
    if (a >= 1e9) return nf2.format(v / 1e9) + "B";
    if (a >= 1e6) return (a >= 1e8 ? nf0 : a >= 1e7 ? nf1 : nf2).format(v / 1e6) + "M";
    if (a >= 1e4) return (a >= 1e5 ? nf0 : nf1).format(v / 1e3) + "k";
    return nf0.format(v);
  }

  /** Format a value. kind: int | compact | dec1 | dec2 | dec3 | share | sci */
  A.fmt = function (v, kind) {
    if (v == null || !isFinite(v)) return "–";
    switch (kind) {
      case "compact": return compact(v);
      case "dec1": return nf1.format(v);
      case "dec2": return nf2.format(v);
      case "dec3": return nf3.format(v);
      case "share": return nf1.format(v * 100) + "%";
      case "sci": return v === 0 ? "0" : v.toExponential(1).replace("e-", "e−");
      case "minutes": return v >= 60 ? Math.floor(v / 60) + " h " + nf0.format(v % 60) + " min" : nf0.format(v) + " min";
      default: return nf0.format(v);
    }
  };
  /** Signed difference in the measure's own format; shares become percentage points. */
  A.fmtDelta = function (v, kind) {
    if (v == null || !isFinite(v)) return "–";
    const sign = v > 0 ? "+" : v < 0 ? "−" : "±";
    if (kind === "share") return sign + nf1.format(Math.abs(v) * 100) + " pts";
    return sign + A.fmt(Math.abs(v), kind);
  };
  A.fmtPct = function (v) {
    if (v == null || !isFinite(v)) return "–";
    const a = Math.abs(v * 100);
    const sign = a < 0.05 ? "±" : v > 0 ? "+" : "−";
    return sign + (a >= 100 ? nf0 : nf1).format(a) + "%";
  };

  // ------------------------------------------------------------------ colors
  A.css = function (name) { return getComputedStyle(document.documentElement).getPropertyValue(name).trim(); };
  A.colors = function () {
    return {
      scen: A.css("--scen"), ref: A.css("--ref"), neg: A.css("--neg"), pos: A.css("--pos"), mid: A.css("--mid"),
      ink: A.css("--ink"), ink2: A.css("--ink-2"), muted: A.css("--muted"), hair: A.css("--hair"), axis: A.css("--axis"),
      newc: A.css("--new"), brand: A.css("--brand"), accent: A.css("--accent"),
    };
  };
  /** Sequential blue ramp (light to dark) used for magnitudes. */
  A.SEQ = ["#e3eefb", "#b7d3f6", "#86b6ef", "#5598e7", "#2a78d6", "#1c5cab", "#104281"];
  /** Diverging purple – gray – orange; symmetric around zero by construction. */
  A.DIV = ["#4b2f8f", "#7b65b8", "#b3a6d6", "#efeeea", "#f3c089", "#e08214", "#a35200"];
  A.divColor = function (t) { // t in [-1, 1]
    const i = d3.scaleLinear().domain([-1, -0.66, -0.33, 0, 0.33, 0.66, 1]).range(A.DIV).clamp(true);
    return i(t);
  };
  /** Same diverging scale for map marks: the neutral midpoint is a mid gray so unchanged links stay visible. */
  A.DIV_MAP = ["#4b2f8f", "#7b65b8", "#a99fc9", "#aab1b2", "#e9b27a", "#e08214", "#a35200"];
  A.divColorMap = function (t) {
    return d3.scaleLinear().domain([-1, -0.66, -0.33, 0, 0.33, 0.66, 1]).range(A.DIV_MAP).clamp(true)(t);
  };
  A.seqColor = function (t) { // t in [0, 1]
    return d3.scaleLinear().domain(A.SEQ.map((_, i) => i / (A.SEQ.length - 1))).range(A.SEQ).clamp(true)(t);
  };
  /** Stepped V/C classes, the familiar traffic-engineering reading (semantic heat). */
  A.VC_CLASSES = [
    { max: 0.6, color: "#9fb2b7", label: "under 0.60" },
    { max: 0.8, color: "#f2c14e", label: "0.60–0.80" },
    { max: 0.9, color: "#ec8b35", label: "0.80–0.90" },
    { max: 1.0, color: "#d4442a", label: "0.90–1.00" },
    { max: Infinity, color: "#7d1538", label: "over 1.00" },
  ];
  A.vcColor = function (vc) {
    if (vc == null) return "#c9d1d1";
    for (const c of A.VC_CLASSES) if (vc < c.max) return c.color;
    return A.VC_CLASSES[A.VC_CLASSES.length - 1].color;
  };
  // congested speed (mph) and delay (minutes per vehicle-mile) classes for the highway map
  A.SPEED_CLASSES = [
    { max: 15, color: "#7d1538", label: "under 15 mph" },
    { max: 25, color: "#d4442a", label: "15–25" },
    { max: 35, color: "#ec8b35", label: "25–35" },
    { max: 45, color: "#f2c14e", label: "35–45" },
    { max: 55, color: "#9fb2b7", label: "45–55" },
    { max: Infinity, color: "#5d7f8a", label: "55 mph and over" },
  ];
  A.DELAY_CLASSES = [
    { max: 0.05, color: "#9fb2b7", label: "under 0.05 min/mi" },
    { max: 0.2, color: "#f2c14e", label: "0.05–0.2" },
    { max: 0.5, color: "#ec8b35", label: "0.2–0.5" },
    { max: 1, color: "#d4442a", label: "0.5–1" },
    { max: Infinity, color: "#7d1538", label: "over 1 min/mi" },
  ];
  // speed index = average congested speed / free-flow speed (1 = free flow)
  A.SI_CLASSES = [
    { max: 0.5, color: "#7d1538", label: "under 0.50" },
    { max: 0.7, color: "#d4442a", label: "0.50–0.70" },
    { max: 0.8, color: "#ec8b35", label: "0.70–0.80" },
    { max: 0.9, color: "#f2c14e", label: "0.80–0.90" },
    { max: Infinity, color: "#9fb2b7", label: "0.90 and over" },
  ];
  /** Highway map palettes, sampled from good (free-flowing) to bad (congested). */
  A.LINK_PALETTES = [
    { id: "green_red", label: "Green to red", ramp: (t) => d3.interpolateRdYlGn(0.92 - 0.88 * t) },
    { id: "blue_red", label: "Blue to red", ramp: (t) => d3.interpolateRdYlBu(0.95 - 0.9 * t) },
    { id: "inferno", label: "Yellow to purple (colorblind-safe)", ramp: (t) => d3.interpolateInferno(0.92 - 0.72 * t) },
    { id: "muted", label: "Muted (original)", ramp: null },
  ];
  /** The classes for a link measure with the palette's colors. `badFirst` lists run from the most
   *  congested class (speed, speed index); V/C and delay lists run from the least congested. */
  A.linkClasses = function (colorBy, paletteId) {
    const base = { vc: A.VC_CLASSES, speed: A.SPEED_CLASSES, delay: A.DELAY_CLASSES, si: A.SI_CLASSES }[colorBy];
    if (!base) return null;
    const pal = A.LINK_PALETTES.find((x) => x.id === paletteId) || A.LINK_PALETTES[0];
    if (!pal.ramp) return base;
    const badFirst = colorBy === "speed" || colorBy === "si";
    const n = base.length;
    return base.map((c, i) => Object.assign({}, c, { color: pal.ramp(n > 1 ? (badFirst ? n - 1 - i : i) / (n - 1) : 0.5) }));
  };
  A.classColor = function (classes, v) {
    if (v == null || !isFinite(v)) return "#c9d1d1";
    for (const c of classes) if (v < c.max) return c.color;
    return classes[classes.length - 1].color;
  };
  /** A "nice" symmetric bound for a diverging domain. */
  A.symBound = function (values) {
    let m = 0;
    for (const v of values) if (v != null && isFinite(v)) m = Math.max(m, Math.abs(v));
    if (!m) return 1;
    const p = Math.pow(10, Math.floor(Math.log10(m)));
    for (const s of [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) if (s * p >= m) return s * p;
    return m;
  };

  // ------------------------------------------------------------------ tooltip
  const tip = () => document.getElementById("tooltip");
  // Tooltips (WCAG 1.4.13): the tooltip stays where it first appeared while the pointer moves over
  // the same item, so the pointer can move onto it; it hides shortly after the pointer leaves both
  // the item and the tooltip, and Esc hides it at once.
  let tipHtml = null, tipTimer = null, overTip = false, tipBound = false;
  A.showTip = function (html, x, y) {
    const t = tip();
    if (!tipBound) {
      tipBound = true;
      t.addEventListener("mouseenter", () => { overTip = true; clearTimeout(tipTimer); });
      t.addEventListener("mouseleave", () => { overTip = false; A.hideTip(); });
    }
    clearTimeout(tipTimer);
    if (!t.hidden && html === tipHtml) return;          // same item: keep it still
    tipHtml = html;
    t.innerHTML = html;
    t.hidden = false;
    const r = t.getBoundingClientRect();
    let left = x + 14, top = y + 14;
    if (left + r.width > window.innerWidth - 8) left = x - r.width - 14;
    if (top + r.height > window.innerHeight - 8) top = y - r.height - 14;
    t.style.left = Math.max(4, left) + "px";
    t.style.top = Math.max(4, top) + "px";
  };
  A.hideTip = function (now) {
    clearTimeout(tipTimer);
    const go = () => { if (!overTip || now === true) { tip().hidden = true; tipHtml = null; overTip = false; } };
    if (now === true) go(); else tipTimer = setTimeout(go, 400);
  };
  // hover content can be dismissed without moving the pointer (WCAG 1.4.13)
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") A.hideTip(true); });
  /** Text color for a label drawn on `bg`: white or dark ink, whichever contrasts more (WCAG 1.4.3). */
  A.inkOn = function (bg) {
    const c = d3.rgb(bg);
    const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
    const L = 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    return 1.05 / (L + 0.05) >= (L + 0.05) / 0.0667 ? "#fff" : "#17252b";
  };
  /** Say something to screen readers without moving focus (WCAG 4.1.3). */
  A.announce = function (text) { const el = document.getElementById("announce"); if (el) { el.textContent = ""; setTimeout(() => { el.textContent = text; }, 30); } };

  /** Standard comparison tooltip body for a compared row. */
  A.tipRows = function (row, kind, ctx) {
    const c = A.colors();
    const lines = [];
    const sw = (col) => `<span class="sw" style="background:${col}"></span>`;
    lines.push(`<tr><td class="k">${sw(c.scen)}${A.esc(ctx.scenLabel)}</td><td>${A.fmt(row.scen, kind)}</td></tr>`);
    if (ctx.hasRef) {
      lines.push(`<tr><td class="k">${sw(c.ref)}${A.esc(ctx.refLabel)}</td><td>${A.fmt(row.ref, kind)}</td></tr>`);
      lines.push(`<tr><td class="k">Δ</td><td>${A.fmtDelta(row.delta, kind)}</td></tr>`);
      lines.push(`<tr><td class="k">%Δ</td><td>${row.pctSuppressed ? "n/a" : A.fmtPct(row.pct)}</td></tr>`);
    }
    let warn = "";
    if (row.status === "scen_only") warn = `<div class="warn">Not in ${A.esc(ctx.refLabel)}</div>`;
    else if (row.status === "ref_only") warn = `<div class="warn">Not in ${A.esc(ctx.scenLabel)}</div>`;
    if (row.lowN) warn += `<div class="warn">Small sample (${A.fmt(row.nMin)} records): read with caution</div>`;
    if (ctx.hasRef && row.pctSuppressed && row.status === "both") warn += `<div class="warn">%Δ not shown: reference base too small</div>`;
    return `<table>${lines.join("")}</table>${warn}`;
  };

  // ------------------------------------------------------------------ misc
  /** Chart / Table switch for a view (WCAG 1.1.1, 1.4.1, 2.1.1: every chart and map has the same
   *  information as a table). Returns true when the table is shown. */
  A.displaySeg = function (p, vstate, rerender, chartLabel) {
    const v = vstate.display === "table" ? "table" : "chart";
    p.ctrls.append(A.seg([{ value: "chart", label: chartLabel || "Chart" }, { value: "table", label: "Table" }], v, (x) => { vstate.display = x; rerender(); }, "small"));
    return v === "table";
  };
  /** A plain data table with a CSV download. head: column titles; rows: arrays of cells, each a
   *  string or [shown text, raw value for the CSV]. The first `opts.dims` columns are labels.
   *  opts.limit: rows shown (the CSV has all of them). */
  A.dataTable = function (p, head, rows, opts) {
    opts = opts || {};
    const dims = opts.dims == null ? 1 : opts.dims;
    const tbl = A.el("table", { class: "tbl" });
    if (opts.caption) tbl.append(A.el("caption", { class: "sr-only", text: opts.caption }));
    tbl.append(A.el("thead", null, A.el("tr", null, head.map((h) => A.el("th", { scope: "col", text: h })))));
    const tb = A.el("tbody");
    const shown = opts.limit ? rows.slice(0, opts.limit) : rows;
    for (const r of shown) tb.append(A.el("tr", null, r.map((c, k) => {
      const txt = Array.isArray(c) ? c[0] : c;
      return k < dims ? A.el("th", { scope: "row", class: "dim", text: txt == null ? "–" : String(txt) }) : A.el("td", { text: txt == null ? "–" : String(txt) });
    })));
    tbl.append(tb);
    p.body.append(A.el("div", { class: "tbl-wrap", tabindex: "0", role: "region", "aria-label": (opts.caption || "Table") + " (scrollable)" }, tbl));
    if (opts.limit && rows.length > opts.limit) p.foot.append(A.el("span", { text: `Showing the first ${A.fmt(opts.limit)} of ${A.fmt(rows.length)} rows; the CSV has all of them.` }));
    const q = (v) => { const t = v == null ? "" : String(v); return /[",\n]/.test(t) ? '"' + t.replace(/"/g, '""') + '"' : t; };
    const csv = [head.map(q).join(",")].concat(rows.map((r) => r.map((c) => q(Array.isArray(c) ? c[1] : c)).join(","))).join("\n");
    p.foot.append(A.el("button", { class: "link-btn", type: "button", text: "Download CSV", onclick: () => A.download((opts.file || "table") + ".csv", csv) }));
    return tbl;
  };

  /** Text shortened with an ellipsis to about `px` pixels at a `size` px font. */
  A.fitText = function (text, px, size) {
    const n = Math.max(4, Math.floor(px / ((size || 12) * 0.56)));
    return text.length <= n ? text : text.slice(0, n - 1).trimEnd() + "…";
  };
  /** Contrast ratio of two colors (WCAG relative luminance). */
  A.contrast = function (a, b) {
    const L = (c) => { c = d3.rgb(c); const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b); };
    const x = L(a), y = L(b);
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
  };
  /** A darker edge of the same hue for a light mark, so the mark reaches 3:1 against the white
   *  background (WCAG 1.4.11); null when the fill already does. opacity: the mark's fill opacity. */
  const edgeCache = new Map();
  A.edgeFor = function (fill, opacity) {
    if (!fill || fill === "none") return null;
    const key = fill + "|" + (opacity == null ? 1 : opacity);
    if (edgeCache.has(key)) return edgeCache.get(key);
    let c = d3.rgb(fill);
    if (opacity != null && opacity < 1) c = d3.rgb(c.r * opacity + 255 * (1 - opacity), c.g * opacity + 255 * (1 - opacity), c.b * opacity + 255 * (1 - opacity));
    let out = null;
    if (A.contrast(c, "#fff") < 3) {
      const h = d3.hsl(c);
      if (!isFinite(h.h)) h.h = 0;
      if (!isFinite(h.s)) h.s = 0;
      for (let l = h.l; l > 0; l -= 0.03) { const e = d3.hsl(h.h, h.s, l).rgb(); if (A.contrast(e, "#fff") >= 3.05) { out = e.formatHex(); break; } }
    }
    edgeCache.set(key, out);
    return out;
  };

  /** Give pale chart marks (bars, areas, arcs, Sankey bands, histogram bars, contours) a thin
   *  darker edge of their own hue, so they reach 3:1 against the white panel (WCAG 1.4.11).
   *  Heatmap cells (their values are printed or in the table) and small dots are left alone. */
  A.outlineLightMarks = function (svg) {
    if (!svg || svg.closest("button") || svg.getAttribute("aria-hidden") === "true") return;
    for (const el of svg.querySelectorAll("path, rect, circle")) {
      if (el.closest('[aria-label="cell"], [data-mark="cell"], [aria-label="frame"], defs, pattern, clipPath, .tick, [aria-label$="axis"], [data-mark$="axis"], [aria-label="rule"], [data-mark="rule"]')) continue;
      if (el.tagName === "circle" && +el.getAttribute("r") < 3) continue;
      const cs = getComputedStyle(el);
      const fill = cs.fill;
      if (!fill || fill === "none" || fill.startsWith("url")) continue;
      const st = cs.stroke;
      if (st && st !== "none" && !/^rgb\(255, 255, 255\)$/.test(st)) continue;   // has its own edge already
      const op = (+cs.fillOpacity) * (+cs.opacity || 1);
      if (op < 0.06 || A.contrast(fill, "#fff") < 1.1) continue;       // backgrounds, near-white "no data" fills
      const e = A.edgeFor(fill, op);
      if (!e) continue;
      el.style.stroke = e;
      if (!el.getAttribute("stroke-width") || +el.getAttribute("stroke-width") < 0.8) el.style.strokeWidth = "0.8";
    }
  };

  A.download = function (filename, text) {
    const a = A.el("a", { href: URL.createObjectURL(new Blob([text], { type: "text/csv" })), download: filename });
    document.body.append(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 0);
  };
  A.debounce = function (fn, ms) {
    let t;
    return function () { clearTimeout(t); const args = arguments; t = setTimeout(() => fn.apply(null, args), ms); };
  };
})(window.ABMD);
