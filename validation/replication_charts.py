"""Charts for the replication summary, drawn from replication_scores' JSON.

    python replication_charts.py <scores.json> <out_folder>

Needs matplotlib (user site, so run WITHOUT -I). Static PNGs at 200 dpi for
slides. Refuses an existing output folder.

Colour: the reference palette's first three categorical slots, which validate
on all pairs in light mode. Fixed by entity across every chart:
SACSIM (Cube) blue, converted (TransCAD) orange, observed aqua. Aqua sits
below 3:1 on the surface, so every aqua mark carries a direct value label.
"""
import json, os, sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

SAC, OURS, OBS = "#2a78d6", "#eb6834", "#1baf7a"
INK, INK2, GRID, SURF = "#0b0b0b", "#52514e", "#e4e3df", "#fcfcfb"
MAXDEV = [(2000, 1.00), (5000, 0.60), (10000, 0.40), (20000, 0.295), (30000, 0.26),
          (40000, 0.24), (50000, 0.22), (60000, 0.20), (70000, 0.185), (80000, 0.17),
          (90000, 0.16), (100000, 0.15), (130000, 0.15)]

plt.rcParams.update({
    "font.family": "Segoe UI", "font.size": 10, "text.color": INK,
    "axes.edgecolor": INK2, "axes.labelcolor": INK2, "axes.linewidth": 0.8,
    "xtick.color": INK2, "ytick.color": INK2, "axes.facecolor": SURF,
    "figure.facecolor": SURF, "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.6,
    "axes.spines.top": False, "axes.spines.right": False, "axes.axisbelow": True,
    "legend.frameon": False,
})


def save(fig, out, name):
    fig.tight_layout()
    fig.savefig(os.path.join(out, name), dpi=200)
    plt.close(fig)


def bars(ax, groups, series, fmt="{:.2f}", ymax=None):
    """Grouped bars, 2px gap between neighbours, value label on every bar."""
    n = len(series)
    w = 0.8 / n
    for j, (label, color, vals) in enumerate(series):
        xs = [i - 0.4 + w * (j + 0.5) for i in range(len(groups))]
        ax.bar(xs, vals, width=w * 0.92, color=color, label=label, edgecolor=SURF, linewidth=1)
        for x, v in zip(xs, vals):
            ax.text(x, v, fmt.format(v), ha="center", va="bottom", fontsize=8, color=INK2)
    ax.set_xticks(range(len(groups)))
    ax.set_xticklabels(groups)
    ax.grid(axis="x", visible=False)
    if ymax:
        ax.set_ylim(0, ymax)


def main():
    src, out = sys.argv[1:3]
    os.makedirs(out)
    S = json.load(open(src, encoding="utf-8"))

    # 1. Link volume scatter and the Figure 11.6 view
    sc = S["counts"]["scatter"]
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 4.6))
    a1.scatter([c for c, _ in sc], [m for _, m in sc], s=9, color=OURS, alpha=0.55, linewidths=0)
    top = 140000
    a1.plot([0, top], [0, top], color=INK2, linewidth=1.2)
    a1.set_xlim(0, top); a1.set_ylim(0, top)
    a1.set_xlabel("2020 count, vehicles per weekday"); a1.set_ylabel("converted model, vehicles per weekday")
    a1.set_title("Assigned volume against count, %d directional counts" % len(sc), loc="left", fontsize=11)
    a1.text(top * 0.97, top * 0.9, "1 : 1", ha="right", color=INK2, fontsize=9)
    a1.xaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, p: "{:,.0f}k".format(v / 1000)))
    a1.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, p: "{:,.0f}k".format(v / 1000)))
    a2.scatter([c for c, _ in sc], [100 * abs(m - c) / c for c, m in sc], s=9, color=OURS, alpha=0.55, linewidths=0)
    a2.plot([x for x, _ in MAXDEV], [100 * y for _, y in MAXDEV], color=INK, linewidth=2)
    a2.set_xlim(0, 120000); a2.set_ylim(0, 100)
    a2.set_xlabel("2020 count, vehicles per weekday"); a2.set_ylabel("absolute error, % of count")
    a2.set_title("Error against the Caltrans maximum desirable deviation", loc="left", fontsize=11)
    a2.text(62000, 24, "Caltrans maximum deviation (Figure 11.6)", fontsize=9, color=INK)
    a2.xaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, p: "{:,.0f}k".format(v / 1000)))
    save(fig, out, "fig1_link_volumes.png")

    # 2. CTC measures, SACSIM vs ours, one panel per measure (no shared axis)
    o = S["counts"]["overall"]
    meas = [("Within maximum deviation", 0.83, o["within"], 0.75, "higher is better, target over 75%", "{:.0%}"),
            ("Correlation", 0.97, o["corr"], 0.88, "higher is better, target over 0.88", "{:.2f}"),
            ("Percent RMSE", 0.36, o["prmse"], 0.40, "lower is better, target under 0.40", "{:.2f}")]
    fig, axs = plt.subplots(1, 3, figsize=(11, 3.6))
    for ax, (t, s_, u, thr, note, f) in zip(axs, meas):
        ax.bar([0, 1], [s_, u], color=[SAC, OURS], width=0.6, edgecolor=SURF, linewidth=1)
        for x, v in zip([0, 1], [s_, u]):
            ax.text(x, v / 2, f.format(v), ha="center", va="center", fontsize=12, color=SURF, fontweight="bold")
        ax.axhline(thr, color=INK2, linewidth=1, linestyle=(0, (4, 3)))
        ax.text(1.38, thr + 0.02, "CTC " + f.format(thr), va="bottom", ha="left", fontsize=8, color=INK2)
        ax.set_xticks([0, 1]); ax.set_xticklabels(["SACSIM23\n(Cube)", "Converted\n(TransCAD)"])
        ax.set_ylim(0, 1.1); ax.set_xlim(-0.6, 1.8)
        ax.set_title(t, loc="left", fontsize=11); ax.set_xlabel(note, fontsize=8)
        ax.grid(axis="x", visible=False)
    save(fig, out, "fig2_ctc_measures.png")

    # 3. By functional class: volume ratio and percent RMSE, two panels
    T20 = {"Freeway": (0.99, 0.20), "Major Arterial": (1.04, 0.32), "Minor Arterial": (0.93, 0.51),
           "Collector": (0.89, 0.76), "Ramp": (0.97, 0.57), "Rural Art./Coll": (1.02, 0.46)}
    fcs = list(T20)
    bf = S["counts"]["by_fc"]
    labels = [f.replace("Rural Art./Coll", "Rural art./coll.").replace(" Arterial", "\narterial") for f in fcs]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 6.4))
    bars(a1, labels, [("SACSIM23 (Cube)", SAC, [T20[f][0] for f in fcs]),
                      ("Converted (TransCAD)", OURS, [bf[f]["ratio"] for f in fcs])], ymax=1.25)
    a1.axhline(1.0, color=INK2, linewidth=1)
    a1.set_title("Sum of model / sum of counts, by functional class", loc="left", fontsize=11)
    a1.legend(loc="upper right", ncol=2)
    bars(a2, labels, [("SACSIM23 (Cube)", SAC, [T20[f][1] for f in fcs]),
                      ("Converted (TransCAD)", OURS, [bf[f]["prmse"] for f in fcs])], ymax=0.95)
    a2.set_title("Percent RMSE, by functional class (lower is better)", loc="left", fontsize=11)
    save(fig, out, "fig3_functional_class.png")

    # 4. Auto skim ratio by period and VOT class (dot plot about 1.0)
    a = S["auto"]
    pers = ["h07", "h08", "h09", "md5", "h15", "h16", "h17", "ev2", "n11"]
    fig, ax = plt.subplots(figsize=(11, 3.6))
    for k, (v, mk) in enumerate([(1, "o"), (2, "s"), (3, "D")]):
        xs = [i + (k - 1) * 0.18 for i in range(len(pers))]
        ys = [a["%s.%d" % (p, v)]["time_median"] for p in pers]
        lo = [a["%s.%d" % (p, v)]["time_p25"] for p in pers]
        hi = [a["%s.%d" % (p, v)]["time_p75"] for p in pers]
        ax.vlines(xs, lo, hi, color=OURS, linewidth=2, alpha=0.45)
        ax.scatter(xs, ys, marker=mk, s=40, color=OURS, edgecolor=SURF, linewidth=1.5, zorder=3,
                   label="value-of-time class %d" % v)
    ax.axhline(1.0, color=INK2, linewidth=1)
    ax.set_xticks(range(len(pers))); ax.set_xticklabels(pers)
    ax.set_ylim(0.94, 1.06)
    ax.set_ylabel("converted / Cube travel time")
    ax.set_title("Drive-alone skim time, converted against Cube, on 4.0 million SACOG DaySim trips "
                 "(median, bar = middle 50%)", loc="left", fontsize=11)
    ax.legend(loc="upper right", ncol=3, fontsize=9)
    ax.grid(axis="x", visible=False)
    save(fig, out, "fig4_auto_skims.png")

    # 5. Transit skims: by path type, and the long-trip local-bus tail (S-39)
    t = S["transit"]
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 4.2), gridspec_kw={"width_ratios": [1, 1.6]})
    cls = [("onlyloc", "local only"), ("mustrail", "must use rail"), ("mustcomm", "must use\ncommuter bus")]
    ys = [t["class:" + c]["median"] for c, _ in cls]
    a1.bar(range(3), ys, color=OURS, width=0.6, edgecolor=SURF, linewidth=1)
    for i, c in enumerate(cls):
        v = t["class:" + c[0]]
        a1.vlines(i, v["p25"], v["p75"], color=INK2, linewidth=1.5)
        a1.text(i, 0.45, "{:.2f}".format(v["median"]), ha="center", fontsize=12, color=SURF, fontweight="bold")
    a1.axhline(1.0, color=INK2, linewidth=1)
    a1.set_xticks(range(3)); a1.set_xticklabels([l for _, l in cls])
    a1.set_ylim(0, 1.35); a1.set_ylabel("converted / Cube (in-vehicle + waits)")
    a1.set_title("Transit skim by path type (median, line = middle 50%)", loc="left", fontsize=11)
    a1.grid(axis="x", visible=False)
    bands = ["a 0-20", "b 20-30", "c 30-40", "d 40-50", "e 50-70", "f 70-100"]
    lab = [b[2:] for b in bands]
    for c, name, mk in (("onlyloc", "local only", "o"), ("mustrail", "must use rail", "s"), ("mustcomm", "must use commuter bus", "D")):
        pts = [(i, t["len0x:%s:%s" % (c, b)]["median"]) for i, b in enumerate(bands)
               if "len0x:%s:%s" % (c, b) in t and t["len0x:%s:%s" % (c, b)]["n"] >= 30]
        color = OURS if c == "onlyloc" else INK2
        a2.plot([p[0] for p in pts], [p[1] for p in pts], marker=mk, color=color, linewidth=2 if c == "onlyloc" else 1.2,
                markersize=7, markeredgecolor=SURF, label=name)
    a2.axhline(1.0, color=INK2, linewidth=1, linestyle=(0, (4, 3)))
    a2.set_xticks(range(len(bands))); a2.set_xticklabels(lab)
    a2.set_xlabel("Cube's in-vehicle + wait time on the trip, minutes")
    a2.set_ylim(0.4, 1.3)
    a2.set_title("No-transfer trips by length: the local-bus tail", loc="left", fontsize=11)
    a2.legend(loc="lower left", fontsize=9)
    a2.grid(axis="x", visible=False)
    save(fig, out, "fig5_transit_skims.png")

    # 6. Boardings by service type
    T24 = {"Light Rail": (37016, 43571), "Express Bus": (6659, 4237), "Local Bus": (74993, 95090)}
    b = S["boardings"]["by_service"]
    svc = list(T24)
    fig, ax = plt.subplots(figsize=(11, 4.2))
    bars(ax, ["Light rail", "Express bus", "Local bus"],
         [("Observed 2020", OBS, [T24[s][0] for s in svc]),
          ("SACSIM23 (Cube), Table 11-24", SAC, [T24[s][1] for s in svc]),
          ("Converted (TransCAD)", OURS, [b[s] for s in svc])], fmt="{:,.0f}", ymax=145000)
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, p: "{:,.0f}".format(v)))
    ax.set_ylabel("weekday boardings")
    ax.set_title("Weekday transit boardings by service type", loc="left", fontsize=11)
    ax.legend(loc="upper left")
    save(fig, out, "fig6_boardings.png")

    # 7. Trips by mode, converted vs SACOG DaySim run, percent difference
    names = [(1, "walk"), (2, "bike"), (3, "drive alone"), (4, "shared ride 2"), (5, "shared ride 3+"),
             (6, "transit"), (8, "school bus")]
    o_, r_ = S["trips_ours"], S["trips_ref"]
    diffs = [100 * (o_[str(k)] / r_[str(k)] - 1) for k, _ in names]
    fig, ax = plt.subplots(figsize=(11, 3.8))
    ax.barh(range(len(names)), diffs, color=OURS, height=0.6, edgecolor=SURF, linewidth=1)
    for i, v in enumerate(diffs):
        ax.text(v + (0.6 if v >= 0 else -0.6), i, "0.0%" if abs(v) < 0.05 else "{:+.1f}%".format(v), va="center",
                ha="left" if v >= 0 else "right", fontsize=9, color=INK)
    ax.axvline(0, color=INK2, linewidth=1)
    ax.set_yticks(range(len(names))); ax.set_yticklabels([n for _, n in names]); ax.invert_yaxis()
    ax.set_xlim(-12, 32)
    ax.set_xlabel("converted DaySim trips vs SACOG's own 2020 DaySim run")
    ax.set_title("Daily person trips by mode (all trips: %+.1f%%)" % (100 * (sum(o_.values()) / sum(r_.values()) - 1)),
                 loc="left", fontsize=11)
    ax.grid(axis="y", visible=False)
    save(fig, out, "fig7_trips_by_mode.png")

    # 8. Daily VMT
    v = S["counts"]["vmt"] / 1e6
    fig, ax = plt.subplots(figsize=(7, 3.4))
    vals = [("HPMS 2019 (observed)", 62.162, OBS), ("SACSIM23 (Cube), Table 11-17", 60.509, SAC),
            ("Converted (TransCAD)", v, OURS)]
    ax.barh(range(3), [x[1] for x in vals], color=[x[2] for x in vals], height=0.6, edgecolor=SURF, linewidth=1)
    for i, x in enumerate(vals):
        ax.text(x[1] + 0.4, i, "{:.1f} million".format(x[1]), va="center", fontsize=9, color=INK)
    ax.set_yticks(range(3)); ax.set_yticklabels([x[0] for x in vals]); ax.invert_yaxis()
    ax.set_xlim(0, 75); ax.set_xlabel("daily vehicle miles traveled, millions")
    ax.set_title("Regional daily VMT, 2020", loc="left", fontsize=11)
    ax.grid(axis="y", visible=False)
    save(fig, out, "fig8_vmt.png")
    print("charts written to", out)


if __name__ == "__main__":
    main()
