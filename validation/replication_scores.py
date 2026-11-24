"""Replication scores for the converted SACSIM23 base_2020 run, in one report.

    python -I replication_scores.py [report_tag]

Writes <tag>.txt (the report, through report_out, which refuses to
overwrite) and <tag>.json beside it (the same numbers, for
replication_charts.py). Reads only.

WHAT "REPLICATION" CAN MEAN FOR THIS MODEL
------------------------------------------
The delivery holds no Cube skims, no loaded Cube networks and no PT reports,
so nothing here compares a converted number with the Cube number for the same
cell or link. There are three references instead, and every section says which
one it uses:

  1. SACOG's own 2020 DaySim run (`from_client\\DaySim Outs`). Every trip row
     carries the travel time and distance DaySim read out of CUBE's skims for
     that trip, so the trip file is a sample of Cube's skims, pair by pair, on
     the trips that happened. Sections A1 and B1.
  2. SACSIM23's published 2020 validation, Chapter 11 of the model
     documentation (Tables 11-17, 11-19, 11-20, 11-21, 11-24). Our run is
     scored by the SAME measures, so the comparison is method to method.
     Sections A2, A3, B3.
  3. Observed data: the 2020 traffic counts coded on the network (`C20DYD`),
     and observed boardings as printed in Table 11-24.

THE MEASURES, AS CHAPTER 11 DEFINES THEM (section 11.3.3.3, CTC 2017)
--------------------------------------------------------------------
  * share of count locations within the Caltrans maximum desirable deviation
    (target > 75%). The curve is read off Figure 11.6: 100% at 2,000 vehicles
    a day falling to 15% at 100,000 and flat beyond. Below 2,000 it is held at
    100%; Figure 11.6 shows the curve leaving the plot there.
  * Pearson correlation of model with count over the locations (> 0.88).
  * percent RMSE, RMSE divided by the mean count (< 0.40).
  * Table 11-20's "Avg. Link Error" is taken as sum |model - count| / sum
    count. The table does not define it; that reading reproduces its scale.
"""
import csv, json, os, statistics, struct, sys
from collections import defaultdict

import h5py

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from report_out import report_path, write_report  # noqa: E402

ROOT = r"C:\projects\SACOG"
RUN = os.path.join(ROOT, r"converted_model\scenarios\base_2020")
OUT = os.path.join(RUN, "output")
SKIMS = os.path.join(OUT, "skims")
REF_TRIPS = os.path.join(ROOT, r"from_client\DaySim Outs\_trip.tsv")
REF_TRANSIT = os.path.join(ROOT, r"working\analysis\daysim_transit_reference.csv")
OUR_TRIPS = os.path.join(OUT, r"daysim_run\_trip.tsv")

# Cube period windows in minutes after midnight (`seghr` in the deck).
PERIODS = [("h07", 420, 480), ("h08", 480, 540), ("h09", 540, 600), ("md5", 600, 900),
           ("h15", 900, 960), ("h16", 960, 1020), ("h17", 1020, 1080), ("ev2", 1080, 1200)]
# n11 is everything else: 20:00 to 07:00.
VOT_EDGES = (7.25, 16.85)       # VotLowMedium, VotMediumHigh in the DaySim config

# Caltrans maximum desirable deviation, read off Figure 11.6.
MAXDEV = [(2000, 1.00), (5000, 0.60), (10000, 0.40), (20000, 0.295), (30000, 0.26),
          (40000, 0.24), (50000, 0.22), (60000, 0.20), (70000, 0.185), (80000, 0.17),
          (90000, 0.16), (100000, 0.15)]

# CAPCLASS to Table 11-20's functional class (Table 6-2 for the codes).
FCLASS = {1: "Freeway", 8: "Freeway", 51: "Freeway", 56: "Freeway", 9: "Freeway",
          2: "Expressway", 12: "Expressway",
          3: "Major Arterial", 4: "Minor Arterial", 5: "Collector",
          6: "Ramp", 16: "Ramp", 26: "Ramp",
          22: "Rural Hwy", 24: "Rural Art./Coll", 25: "Rural Art./Coll"}
FC_ORDER = ["Freeway", "Expressway", "Major Arterial", "Minor Arterial", "Collector",
            "Ramp", "Rural Hwy", "Rural Art./Coll"]

# Chapter 11 published figures.
T11_19 = {"within": 0.83, "corr": 0.97, "prmse": 0.36}
T11_20 = {"Freeway": (440, 21547338, 21415485, 0.24, 0.20),
          "Expressway": (2, 49728, 69432, 0.40, 0.40),
          "Major Arterial": (411, 5863470, 6084932, 0.23, 0.32),
          "Minor Arterial": (494, 4293171, 4008294, 0.36, 0.51),
          "Collector": (493, 1498593, 1338554, 0.53, 0.76),
          "Ramp": (77, 565096.7, 550333, 0.38, 0.57),
          "Rural Hwy": (17, 92988, 112836, 0.29, 0.34),
          "Rural Art./Coll": (422, 1285810, 1311197, 0.33, 0.46),
          "Total": (2356, 35196194, 34891063, 0.22, 0.36)}
T11_21 = {"within": 1.00, "corr": 1.00, "prmse": 0.15}
T11_17_VMT = 60509e3
HPMS_VMT = 62162e3
T11_24 = {"Light Rail": (37016, 43571), "Express Bus": (6659, 4237),
          "Local Bus": (74993, 95090), "All Service Types": (118668, 142897)}

med = statistics.median


def pct(v, f):
    v = sorted(v)
    return v[int(f * (len(v) - 1))] if v else float("nan")


def read_ffb(dcb, fields):
    """TransCAD fixed-format binary: {field: [values]} for the named fields."""
    lines = open(dcb, encoding="latin-1").read().splitlines()
    reclen = int(lines[1].split(",")[0])
    spec = {r[0]: (r[1], int(r[2]) - 1, int(r[3])) for r in csv.reader(lines[2:]) if len(r) >= 4}
    data = open(dcb[:-4] + ".bin", "rb").read()
    n = len(data) // reclen
    fm = {("I", 4): "<i", ("S", 2): "<h", ("R", 8): "<d", ("F", 4): "<f"}
    out = {}
    for f in fields:
        t, o, w = spec[f]
        if t == "C":
            out[f] = [data[i * reclen + o:i * reclen + o + w].decode("latin-1").strip("\x00 ") for i in range(n)]
        else:
            u = struct.Struct(fm[(t, w)])
            col = []
            for i in range(n):
                v = u.unpack_from(data, i * reclen + o)[0]
                col.append(None if (t == "I" and v == -2147483647) or (t == "R" and v < -1e300) else v)
            out[f] = col
    return n, out


def period_of(m):
    for name, lo, hi in PERIODS:
        if lo <= m < hi:
            return name
    return "n11"


def vot_class(v):
    return 1 if v < VOT_EDGES[0] else 2 if v < VOT_EDGES[1] else 3


def maxdev(c):
    if c <= MAXDEV[0][0]:
        return MAXDEV[0][1]
    for (x0, y0), (x1, y1) in zip(MAXDEV, MAXDEV[1:]):
        if c <= x1:
            return y0 + (y1 - y0) * (c - x0) / (x1 - x0)
    return MAXDEV[-1][1]


def link_stats(pairs):
    """pairs: [(count, model)]. Chapter 11's measures."""
    n = len(pairs)
    if n == 0:
        return None
    sc = sum(c for c, _ in pairs)
    sm = sum(m for _, m in pairs)
    within = sum(1 for c, m in pairs if abs(m - c) <= maxdev(c) * c) / n
    mc, mm = sc / n, sm / n
    cov = sum((c - mc) * (m - mm) for c, m in pairs)
    vc = sum((c - mc) ** 2 for c, _ in pairs)
    vm = sum((m - mm) ** 2 for _, m in pairs)
    corr = cov / (vc * vm) ** 0.5 if vc and vm else float("nan")
    rmse = (sum((m - c) ** 2 for c, m in pairs) / n) ** 0.5
    return {"n": n, "sum_count": sc, "sum_model": sm, "ratio": sm / sc, "within": within,
            "corr": corr, "prmse": rmse / mc, "avg_err": sum(abs(m - c) for c, m in pairs) / sc}


# ---------------------------------------------------------------- A1 auto skims

def score_auto():
    rows = defaultdict(list)                 # (period, vot) -> [(o, d, t, dist)]
    with open(REF_TRIPS, newline="") as fh:
        r = csv.reader(fh, delimiter="\t")
        h = next(r)
        ix = {k: h.index(k) for k in ("mode", "otaz", "dtaz", "deptm", "travtime", "travdist", "vot")}
        for row in r:
            if row[ix["mode"]] != "3":
                continue
            t, d = float(row[ix["travtime"]]), float(row[ix["travdist"]])
            if t <= 0 or d <= 0:
                continue
            key = (period_of(int(float(row[ix["deptm"]]))), vot_class(float(row[ix["vot"]])))
            rows[key].append((int(row[ix["otaz"]]), int(row[ix["dtaz"]]), t, d))
    res = {}
    allt, alld = [], []
    for (per, v), sel in sorted(rows.items()):
        path = os.path.join(SKIMS, "skim.auto.%s.%d.omx" % (per, v))
        with h5py.File(path, "r") as f:
            lk = f["lookup"]
            name = next(n for n in ("RowZoneIndex", "Origin", "RCIndex") if n in lk)
            pos = {int(z): i for i, z in enumerate(lk[name][:])}
            tim = f["data"]["dati%s_%d" % (per, v)][:]
            dis = f["data"]["dadi%s_%d" % (per, v)][:]
        tr, dr = [], []
        for o, d, t, dd in sel:
            if o in pos and d in pos:
                a, b = tim[pos[o], pos[d]], dis[pos[o], pos[d]]
                if a > 0:
                    tr.append(a / t); dr.append(b / dd)
        allt += tr; alld += dr
        res["%s.%d" % (per, v)] = {"n": len(tr), "time_median": med(tr), "time_p25": pct(tr, .25),
                                   "time_p75": pct(tr, .75), "dist_median": med(dr)}
    res["ALL"] = {"n": len(allt), "time_median": med(allt), "time_p25": pct(allt, .25),
                  "time_p75": pct(allt, .75), "dist_median": med(alld),
                  "time_within10": sum(1 for x in allt if 0.9 <= x <= 1.1) / len(allt)}
    return res


# ---------------------------------------------------------------- A2/A3 counts and VMT

def score_counts():
    n, net = read_ffb(os.path.join(OUT, r"networks\Highway.DCB"),
                      ["ID", "AB C20DYD", "BA C20DYD"])
    cnt = {}
    for i in range(n):
        for side in ("AB", "BA"):
            c = net[side + " C20DYD"][i]
            if c is not None and c > 0:
                cnt[(net["ID"][i], side)] = c
    m, day = read_ffb(os.path.join(OUT, r"_summaries\daynet_vmt.DCB"),
                      ["ID", "A", "B", "DIR", "capclass", "county", "dyv", "dayvmt"])
    vmt = sum(v for v in day["dayvmt"] if v)
    pairs, by_fc, unmapped = [], defaultdict(list), defaultdict(int)
    for i in range(m):
        key = (day["ID"][i], day["DIR"][i])
        if key not in cnt:
            continue
        c, mod = cnt[key], day["dyv"][i] or 0.0
        pairs.append((c, mod))
        fc = FCLASS.get(day["capclass"][i])
        if fc is None:
            unmapped[day["capclass"][i]] += 1
        else:
            by_fc[fc].append((c, mod))
    matched = len(pairs)
    return {"counts_on_network": len(cnt), "matched": matched,
            "overall": link_stats(pairs),
            "by_fc": {k: link_stats(v) for k, v in by_fc.items()},
            "unmapped_capclass": dict(unmapped),
            "scatter": [(c, mo) for c, mo in pairs],
            "vmt": vmt}


# ---------------------------------------------------------------- B1 transit skims

SFX = {"onlyloc": "lo", "mustrail": "ra", "mustcomm": "co"}
LEN_BANDS = [(20, "a 0-20"), (30, "b 20-30"), (40, "c 30-40"), (50, "d 40-50"),
             (70, "e 50-70"), (100, "f 70-100"), (1e9, "g 100+")]


def score_transit():
    ref = defaultdict(list)
    with open(REF_TRANSIT, newline="") as fh:
        for r in csv.DictReader(fh):
            if r["ambiguous"] != "0" or r["resid_lo"] != r["resid_hi"]:
                continue
            res = float(r["resid_lo"])
            if res <= 0:
                continue
            ref[(r["period"], r["cube_class"])].append((int(r["otaz"]), int(r["dtaz"]), res))
    strata = defaultdict(list)
    unserved = 0
    total = 0
    for (per, cls), sel in sorted(ref.items()):
        s = SFX[cls]
        path = os.path.join(SKIMS, "skim.tran.%s.%s.omx" % (per, cls))
        with h5py.File(path, "r") as f:
            lk = f["lookup"]
            name = next(n for n in ("RCIndex", "RowZoneIndex", "Origin") if n in lk)
            pos = {int(z): i for i, z in enumerate(lk[name][:])}
            g = lambda c: f["data"]["%s%s%s" % (c, per, s)][:]
            ivt, iw, xw, br = g("ivtt"), g("iwait"), g("xwait"), g("brds")
        for o, d, res in sel:
            total += 1
            if o not in pos or d not in pos:
                unserved += 1
                continue
            a, b = pos[o], pos[d]
            if not ivt[a, b] > 0:
                unserved += 1
                continue
            ratio = (ivt[a, b] + iw[a, b] + xw[a, b]) / res
            xf = max(int(round(br[a, b])) - 1, 0)
            for key in ("ALL", "class:" + cls, "period:" + per, "xfers:" + (str(xf) if xf < 3 else "3+")):
                strata[key].append(ratio)
            # S-39's signature: the no-transfer stratum by Cube's trip length.
            if xf == 0:
                band = next(lab for lim, lab in LEN_BANDS if res < lim)
                strata["len0x:%s:%s" % (cls, band)].append(ratio)
    out = {"scored": len(strata["ALL"]), "unserved": unserved, "reference_rows": total}
    for k, v in strata.items():
        out[k] = {"n": len(v), "median": med(v), "p25": pct(v, .25), "p75": pct(v, .75),
                  "within10": sum(1 for x in v if 0.9 <= x <= 1.1) / len(v)}
    return out


# ---------------------------------------------------------------- B2 transit trips, B3 boardings

def trips_by_mode(path):
    by = defaultdict(float)
    with open(path, newline="") as fh:
        r = csv.reader(fh, delimiter="\t")
        h = next(r)
        im, iw = h.index("mode"), h.index("trexpfac")
        for row in r:
            by[int(row[im])] += float(row[iw])
    return dict(by)


def score_boardings():
    n, rts = read_ffb(os.path.join(RUN, r"input\transit\rts\TransitRoutesR.DCB"),
                      ["Route_ID", "Route_Name", "Mode", "Operator"])
    info = {rts["Route_ID"][i]: (rts["Route_Name"][i], rts["Mode"][i], rts["Operator"][i]) for i in range(n)}
    by = defaultdict(float)
    unknown = 0.0
    for per in ("am4", "md6", "pm3", "ev2", "ni9"):
        k, oo = read_ffb(os.path.join(OUT, "trans.onoff.%s.DCB" % per), ["ROUTE", "On"])
        for rid, on in zip(oo["ROUTE"], oo["On"]):
            if not on:
                continue
            if rid not in info:
                unknown += on
                continue
            _, mode, op = info[rid]
            # PTsystem.txt: mode 1 Guideway, 2 Commuter, 3 Local; operator 10 Amtrak.
            if mode == 1 and op == 10:
                svc = "Amtrak (not in Table 11-24)"
            elif mode == 1:
                svc = "Light Rail"
            elif mode == 2:
                svc = "Express Bus"
            else:
                svc = "Local Bus"
            by[svc] += on
    by["All Service Types"] = sum(v for k, v in by.items() if not k.startswith("Amtrak"))
    return {"by_service": dict(by), "unknown_route_boardings": unknown}


def main():
    out_path = report_path(HERE, "replication_scores")
    S = {"auto": score_auto(), "counts": score_counts(), "transit": score_transit(),
         "boardings": score_boardings(),
         "trips_ours": trips_by_mode(OUR_TRIPS), "trips_ref": trips_by_mode(REF_TRIPS)}
    L = []
    A = L.append
    A("SACSIM23 conversion: replication scores, base_2020 run of 2026-10-08")
    A("=" * 78)
    A("")
    A("A1. AUTO SKIMS vs Cube's, sampled through SACOG's DaySim trips (drive alone)")
    A("    ratio = ours / Cube's, per trip; all 27 period x VOT cells")
    a = S["auto"]
    A("    %-8s %9s %8s %8s %8s %8s" % ("cell", "trips", "time", "p25", "p75", "dist"))
    for k in sorted(a, key=lambda k: (k == "ALL", k)):
        v = a[k]
        A("    %-8s %9d %8.3f %8.3f %8.3f %8.3f" % (k, v["n"], v["time_median"], v["time_p25"], v["time_p75"], v["dist_median"]))
    A("    trips within +/-10%% on time: %.1f%%" % (100 * a["ALL"]["time_within10"]))
    A("")
    c = S["counts"]
    A("A2. LINK VOLUMES vs 2020 COUNTS (C20DYD), Chapter 11's measures")
    A("    counts on the network %d, matched to an assigned direction %d" % (c["counts_on_network"], c["matched"]))
    o = c["overall"]
    A("    %-36s %10s %10s" % ("measure (CTC threshold)", "SACSIM", "ours"))
    A("    %-36s %9.0f%% %9.1f%%" % ("within max deviation (>75%)", 100 * T11_19["within"], 100 * o["within"]))
    A("    %-36s %10.2f %10.3f" % ("correlation (>0.88)", T11_19["corr"], o["corr"]))
    A("    %-36s %10.2f %10.3f" % ("percent RMSE (<0.40)", T11_19["prmse"], o["prmse"]))
    A("    %-36s %10.3f %10.3f" % ("sum model / sum count", T11_20["Total"][2] / T11_20["Total"][1], o["ratio"]))
    A("    Gateways (Table 11-21) are not scored: only 4 counted links touch the 40")
    A("    external stations, so the gateway count locations cannot be identified.")
    A("")
    A("    By functional class (Table 11-20 beside ours)")
    A("    %-16s %5s %5s | %6s %6s | %6s %6s | %6s %6s" % ("class", "n S", "n us", "ratio", "ours", "err", "ours", "RMSE", "ours"))
    for fc in FC_ORDER + ["Total"]:
        t = T11_20[fc]
        v = o if fc == "Total" else c["by_fc"].get(fc)
        if v is None:
            A("    %-16s %5d %5s | %6.2f %6s | %6.0f%% %6s | %6.2f %6s" % (fc, t[0], "-", t[2] / t[1], "-", 100 * t[3], "-", t[4], "-"))
            continue
        A("    %-16s %5d %5d | %6.2f %6.2f | %5.0f%% %5.0f%% | %6.2f %6.2f" % (
            fc, t[0], v["n"], t[2] / t[1], v["ratio"], 100 * t[3], 100 * v["avg_err"], t[4], v["prmse"]))
    if c["unmapped_capclass"]:
        A("    count links on capclasses outside Table 11-20: %s" % c["unmapped_capclass"])
    A("")
    A("A3. DAILY VMT")
    A("    ours %.0fk  SACSIM %.0fk (%+.2f%%)  HPMS 2019 %.0fk (%+.2f%%)" % (
        c["vmt"] / 1e3, T11_17_VMT / 1e3, 100 * (c["vmt"] / T11_17_VMT - 1), HPMS_VMT / 1e3, 100 * (c["vmt"] / HPMS_VMT - 1)))
    A("")
    t = S["transit"]
    A("B1. TRANSIT SKIMS vs Cube's, sampled through SACOG's DaySim transit trips")
    A("    the model's own skims (the OMX DaySim read); ratio = (ivtt+iwait+xwait) / Cube's same sum")
    A("    reference rows %d, scored %d, not served by our skim %d" % (t["reference_rows"], t["scored"], t["unserved"]))
    A("    %-18s %7s %7s %7s %7s %9s" % ("stratum", "n", "median", "p25", "p75", "+/-10%"))
    for k in ["ALL"] + sorted(x for x in t if ":" in x):
        v = t[k]
        A("    %-18s %7d %7.3f %7.3f %7.3f %8.1f%%" % (k, v["n"], v["median"], v["p25"], v["p75"], 100 * v["within10"]))
    A("")
    A("B2. TRIPS BY MODE, ours vs SACOG's DaySim run (expanded)")
    names = {1: "walk", 2: "bike", 3: "drive alone", 4: "shared ride 2", 5: "shared ride 3+",
             6: "transit walk-access", 7: "transit drive-access", 8: "school bus", 9: "other"}
    to, tr_ = sum(S["trips_ours"].values()), sum(S["trips_ref"].values())
    for k in sorted(set(S["trips_ours"]) | set(S["trips_ref"])):
        a_, b_ = S["trips_ours"].get(k, 0), S["trips_ref"].get(k, 0)
        A("    %-22s %10.0f %10.0f %+8.2f%%   share %+.2f pt" % (
            names.get(k, str(k)), a_, b_, 100 * (a_ / b_ - 1) if b_ else 0, 100 * (a_ / to - b_ / tr_)))
    A("    %-22s %10.0f %10.0f %+8.2f%%" % ("all", to, tr_, 100 * (to / tr_ - 1)))
    A("")
    b = S["boardings"]["by_service"]
    A("B3. WEEKDAY BOARDINGS BY SERVICE TYPE (Table 11-24 beside ours)")
    A("    from the five period on-off tables, so both directions of two-way lines are counted")
    A("    %-30s %9s %9s %9s %8s %8s" % ("service", "observed", "SACSIM", "ours", "ours/obs", "ours/SAC"))
    for svc in ("Light Rail", "Express Bus", "Local Bus", "All Service Types"):
        ob, sm = T11_24[svc]
        A("    %-30s %9d %9d %9.0f %8.2f %8.2f" % (svc, ob, sm, b.get(svc, 0), b.get(svc, 0) / ob, b.get(svc, 0) / sm))
    for k, v in b.items():
        if k.startswith("Amtrak"):
            A("    %-30s %9s %9s %9.0f" % (k, "", "", v))
    if S["boardings"]["unknown_route_boardings"]:
        A("    boardings on routes not in the route table: %.0f" % S["boardings"]["unknown_route_boardings"])
    write_report(out_path, chr(10).join(L))
    S["counts"]["scatter_n"] = len(S["counts"]["scatter"])
    with open(out_path[:-4] + ".json", "x", encoding="utf-8") as f:
        json.dump(S, f)
    return 0


if __name__ == "__main__":
    sys.exit(main())
