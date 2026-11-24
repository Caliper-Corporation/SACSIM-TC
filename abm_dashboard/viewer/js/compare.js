/* Roll-up and scenario comparison. The only "joins" the viewer does are the
   reference/scenario pairing (here) and attaching geometry (maps.js). */
(function (A) {
  "use strict";

  /** Normalize a view's measure spec.
   *  "trips"                          -> table measure (sum, or wmean if the manifest says so)
   *  {ratio:["hb_vmt","residents"]}   -> sum(num)/sum(den); either side may be {measure, filter}
   */
  A.measureSpec = function (m) {
    if (typeof m === "string") return { kind: "simple", name: m };
    if (m.ratio) {
      const side = (s) => (typeof s === "string" ? { measure: s, filter: null } : { measure: s.measure, filter: s.filter || null });
      return { kind: "ratio", num: side(m.ratio[0]), den: side(m.ratio[1]), scale: m.scale || 1 };
    }
    // {measure, agg} lets a view assert how a measure combines across the dims it rolls up
    return { kind: "simple", name: m.measure || m.name, agg: m.agg || null };
  };

  function matchFilter(row, filter) {
    if (!filter) return true;
    for (const f of filter) {
      const [dim, op, val] = f;
      const v = row[dim];
      switch (op) {
        case "=": case "==": if (String(v) !== String(val)) return false; break;
        case "!=": if (String(v) === String(val)) return false; break;
        case "in": if (!val.map(String).includes(String(v))) return false; break;
        case "not in": if (val.map(String).includes(String(v))) return false; break;
        case "<": if (!(+v < val)) return false; break;
        case "<=": if (!(+v <= val)) return false; break;
        case ">": if (!(+v > val)) return false; break;
        case ">=": if (!(+v >= val)) return false; break;
        default: break;
      }
    }
    return true;
  }
  A.matchFilter = matchFilter;

  /** Which measures a spec needs from the table (for a "table has this" check). */
  A.specMeasures = function (spec) {
    const s = A.measureSpec(spec);
    return s.kind === "ratio" ? [s.num.measure, s.den.measure] : [s.name];
  };

  /** Group rows by `by` dims and evaluate the measure.
   *  Returns Map(key -> {keys, value, n}) where n is the summed n_records (or null). */
  A.rollup = function (table, by, measure, filter) {
    const out = new Map();
    if (!table) return out;
    const spec = A.measureSpec(measure);
    const hasN = table.measureByName.has("n_records");
    const metaOf = (name) => table.measureByName.get(name) || { name, agg: "sum" };
    const keyOf = (r) => by.map((d) => r[d]).join("\u0001");
    const slot = (r) => {
      const k = keyOf(r);
      let s = out.get(k);
      if (!s) {
        s = { keys: Object.fromEntries(by.map((d) => [d, r[d]])), a: 0, w: 0, num: 0, den: 0, n: hasN ? 0 : null };
        out.set(k, s);
      }
      return s;
    };
    for (const r of table.rows) {
      if (!matchFilter(r, filter)) continue;
      if (spec.kind === "simple") {
        const meta = spec.agg ? { agg: spec.agg } : metaOf(spec.name);
        const v = r[spec.name];
        if (v == null) continue;
        const s = slot(r);
        if (meta.agg === "none") {
          // non-additive (a share, average or rate): only meaningful when one row maps to the slot
          s.a = v;
          s.w += 1;
        } else if (meta.agg === "se") {
          s.a += v * v;
        } else if (meta.agg === "wmean") {
          const w = r[meta.weight] || 0;
          s.a += v * w;
          s.w += w;
        } else if (meta.agg === "max" || meta.agg === "min") {
          // not additive: keep the extreme across rolled-up rows
          s.a = s.w ? (meta.agg === "max" ? Math.max(s.a, v) : Math.min(s.a, v)) : v;
          s.w = 1;
        } else s.a += v;
        if (hasN && r.n_records != null) s.n += r.n_records;
        s.agg = meta.agg;
      } else {
        const inNum = matchFilter(r, spec.num.filter);
        const inDen = matchFilter(r, spec.den.filter);
        if (!inNum && !inDen) continue;
        const s = slot(r);
        if (inNum) s.num += r[spec.num.measure] || 0;
        if (inDen) {
          s.den += r[spec.den.measure] || 0;
          if (hasN && r.n_records != null) s.n += r.n_records;
        }
      }
    }
    for (const s of out.values()) {
      if (spec.kind === "ratio") s.value = s.den ? (s.num / s.den) * spec.scale : null;
      else if (s.agg === "none") { s.value = s.w === 1 ? s.a : null; s.nonAdditive = s.w > 1; }
      else s.value = s.agg === "wmean" ? (s.w ? s.a / s.w : null) : s.agg === "se" ? Math.sqrt(s.a) : s.a;
    }
    return out;
  };

  /** Share within groups: divide each value by the total of rows sharing `within` dims. */
  function normalize(map, within) {
    const tot = new Map();
    const nTot = new Map();
    const k = (s) => within.map((d) => s.keys[d]).join("\u0001");
    for (const s of map.values()) {
      tot.set(k(s), (tot.get(k(s)) || 0) + (s.value || 0));
      if (s.n != null) nTot.set(k(s), (nTot.get(k(s)) || 0) + s.n);
    }
    for (const s of map.values()) {
      const t = tot.get(k(s));
      s.value = t ? (s.value || 0) / t : null;
      // a share is as reliable as its group total, but the cell itself still flags small counts
    }
    return map;
  }

  /** Compare scenario and reference packages for one view.
   *  opts: {source, by, measure, filter, normalize (dims), noise: {min_records, pct_min_base_records}, minBase}
   *  Returns rows {keys, scen, ref, delta, pct, nScen, nRef, nMin, lowN, pctSuppressed, status}. */
  const matchedCache = new WeakMap();
  /** Rows of a model table whose full dim key also occurs in an observed table. Observed
   *  coverage is partial (a missing row means "not observed"), so totals and shares are
   *  computed over the matched set only. */
  A.matchedTable = function (st, rt) {
    if (!st || !rt) return st;
    let byRef = matchedCache.get(st);
    if (!byRef) { byRef = new WeakMap(); matchedCache.set(st, byRef); }
    if (byRef.has(rt)) return byRef.get(rt);
    const dims = rt.dims.filter((d) => st.dims.includes(d));
    const key = (r) => dims.map((d) => r[d]).join("");
    const have = new Set(rt.rows.map(key));
    const t = Object.assign({}, st, { rows: st.rows.filter((r) => have.has(key(r))) });
    byRef.set(rt, t);
    return t;
  };

  /** Contract v0.6: tables with a period dim (period, start_period, depart_period, ...) carry
   *  "day" total rows, and the viewer never sums periods. Rolling up across such a dim uses the
   *  day rows; grouping by it uses the real periods only. A view that filters on it is left alone. */
  function periodRule(table, by, filter) {
    if (!table) return filter;
    let out = filter;
    for (const d of table.dims) {
      if (!/period$/.test(d)) continue;
      if ((out || []).some((f) => f[0] === d)) continue;
      if (!table.rows.some((r) => r[d] === "day")) continue;
      out = (out || []).concat([by.includes(d) ? [d, "!=", "day"] : [d, "=", "day"]]);
    }
    return out;
  }
  A.periodRule = periodRule;

  A.compare = function (scenPkg, refPkg, opts) {
    const rt = refPkg && refPkg.tables[opts.source];
    let st = scenPkg && scenPkg.tables[opts.source];
    if (refPkg && refPkg.kind === "observed" && rt) st = A.matchedTable(st, rt);
    let S = A.rollup(st, opts.by, opts.measure, periodRule(st, opts.by, opts.filter));
    let R = refPkg ? A.rollup(rt, opts.by, opts.measure, periodRule(rt, opts.by, opts.filter)) : new Map();
    if (opts.normalize) { S = normalize(S, opts.normalize); R = normalize(R, opts.normalize); }
    const minN = (opts.noise && opts.noise.min_records) || 30;
    const minPctN = (opts.noise && opts.noise.pct_min_base_records) || 100;
    const minBase = opts.minBase || 0;
    const keys = new Set([...S.keys(), ...R.keys()]);
    const rows = [];
    for (const k of keys) {
      const s = S.get(k), r = R.get(k);
      const scen = s ? s.value : null;
      const ref = refPkg ? (r ? r.value : null) : null;
      const status = !refPkg ? "scen" : s && r ? "both" : s ? "scen_only" : "ref_only";
      const nScen = s ? s.n : null, nRef = r ? r.n : null;
      let delta = null, pct = null, pctSuppressed = false;
      if (status === "both" && scen != null && ref != null) {
        delta = scen - ref;
        if (ref === 0 || Math.abs(ref) < minBase || (nRef != null && nRef < minPctN)) pctSuppressed = true;
        else pct = delta / Math.abs(ref);
      } else if (refPkg) pctSuppressed = true;
      const nMin = status === "both" ? (nScen == null ? nRef : nRef == null ? nScen : Math.min(nScen, nRef)) : (nScen != null ? nScen : nRef);
      rows.push({
        key: k, keys: (s || r).keys, scen, ref, delta, pct, pctSuppressed, nScen, nRef, nMin,
        lowNScen: nScen != null && nScen < minN,
        lowNRef: nRef != null && nRef < minN,
        lowN: nMin != null && nMin < minN,
        status,
      });
    }
    return rows;
  };

  /** Value of a compared row in a display mode. */
  A.valueIn = function (row, mode) {
    switch (mode) {
      case "reference": return row.ref;
      case "delta": return row.delta;
      case "pct": return row.pctSuppressed ? null : row.pct;
      default: return row.scen;
    }
  };
  /** Noise flag for the active mode (Δ modes use the smaller side). */
  A.lowIn = function (row, mode) {
    if (mode === "scenario") return row.lowNScen;
    if (mode === "reference") return row.lowNRef;
    return row.lowN;
  };

  /** Single value (no dims) comparison, for KPI tiles. */
  A.compareScalar = function (scenPkg, refPkg, item, noise) {
    const rows = A.compare(scenPkg, refPkg, { source: item.source, by: [], measure: item.measure, filter: item.filter, noise });
    return rows[0] || null;
  };
})(window.ABMD);
