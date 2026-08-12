"""
Compute coordinates for the transit nodes that base.net does not contain.

Cube's step 11 merges transit_links.csv into the background network with
`merge record=true`, and a Cube network tolerates topological nodes with no
coordinates. TransCAD is a GIS and requires geometry, so those nodes have to be
placed. See DEFECT_REGISTER S-02.

Placement, in order of confidence:

  INTERPOLATED  the node lies on a chain between two anchor nodes whose
                coordinates are known, so it is positioned at its cumulative
                coded-distance fraction along the straight line between them.
  EXTRAPOLATED  the node lies on a dead-end spur with only one anchor, so it
                continues the bearing established by the placed part of its
                chain, stepping the coded distance each hop.

Outputs, consumed by build_transit_geo.rsc. Written as TransCAD FFB (.bin +
.DCB) rather than CSV, so the node IDs and micro-degree coordinates arrive as
declared INTEGERS. A CSV round-trip types them as Real, and AddLink's
"Node IDs" option then rejects them with "Option Node IDs has an invalid
value"; CSV schemas are also cached in a sibling .DCC that goes stale whenever
a column is added.

  new_nodes.bin          ID,X,Y,LON_UD,LAT_UD,METHOD,CODED_DIST
  transit_geo_links.bin  A,B,ALON,ALAT,BLON,BLAT,DIST,SPEED,MODES,SOURCE

Run:  python build_transit_nodes.py
"""

import csv
import math
import os
import sys
import collections

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
from ffb import read_ffb, write_ffb, Field  # noqa: E402

NODE_BIN = (r"C:\projects\SACOG\converted_model\scenarios\base_2020"
            r"\input\networks\Highway_.bin")
TRANSIT_LINKS = (r"C:\projects\SACOG\from_client\SACSIM net\inputs"
                 r"\2020_transit_links.csv")
STATION_LINKS = (r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035"
                 r"\run_folder\2035_station_links.csv")
OUT_DIR = r"C:\projects\SACOG\converted_model\scenarios\base_2020\input\transit"


def read_links(path, want_speed):
    """A,B,DIST[,SPEED,ONEWAY,MODES,...] with a one-line header."""
    out = []
    with open(path, encoding="latin-1") as f:
        rd = csv.reader(f)
        next(rd)
        for r in rd:
            if not r or len(r) < 3:
                continue
            try:
                a, b, d = int(float(r[0])), int(float(r[1])), float(r[2])
            except ValueError:
                continue
            spd = 0.0
            mode = 0
            if want_speed and len(r) > 3:
                try:
                    spd = float(r[3])
                except ValueError:
                    spd = 0.0
                if len(r) > 5:
                    try:
                        mode = int(float(r[5]))
                    except ValueError:
                        mode = 0
            out.append((a, b, d, spd, mode))
    return out


def main():
    _, rows = read_ffb(NODE_BIN)
    xy = {r["ID"]: (r["X"], r["Y"]) for r in rows}
    known = set(xy)
    print("existing network nodes: %d" % len(known))

    tl = read_links(TRANSIT_LINKS, want_speed=True)
    sl = read_links(STATION_LINKS, want_speed=False)

    # S-01: keep only station links whose BOTH endpoints already exist, so no
    # 2035-only station is injected into a 2020 network.
    sl_keep = [t for t in sl if t[0] in known and t[1] in known]
    print("station links kept: %d of %d" % (len(sl_keep), len(sl)))

    need = set()
    for a, b, *_ in tl:
        if a not in known:
            need.add(a)
        if b not in known:
            need.add(b)
    print("nodes needing coordinates: %d" % len(need))

    adj = collections.defaultdict(list)
    for a, b, d, *_ in tl:
        adj[a].append((b, d))
        adj[b].append((a, d))

    placed = dict(xy)
    method = {}
    hops = {}

    # --- pass 1: interpolate between anchor pairs -------------------------
    # For each new node, Dijkstra out to the nearest anchors on each side and
    # position it at its coded-distance fraction along the straight line.
    def nearest_anchors(start):
        """coded-distance to every anchor reachable from start, with the
        first-hop neighbour so we can tell 'sides' apart."""
        best = {}
        pq = [(0.0, start, None)]
        seen = {}
        while pq:
            pq.sort()
            dist, cur, first = pq.pop(0)
            if cur in seen and seen[cur] <= dist:
                continue
            seen[cur] = dist
            if cur in known and cur != start:
                key = first
                if key not in best or best[key][1] > dist:
                    best[key] = (cur, dist)
                continue                      # do not path THROUGH an anchor
            for nb, w in adj[cur]:
                if nb == start:
                    continue
                f = first if first is not None else nb
                pq.append((dist + w, nb, f))
        return best

    for n in sorted(need):
        anch = nearest_anchors(n)
        sides = sorted(anch.values(), key=lambda t: t[1])
        if len(sides) >= 2:
            (a1, d1), (a2, d2) = sides[0], sides[1]
            if a1 == a2:
                continue
            total = d1 + d2
            if total <= 0:
                continue
            f = d1 / total
            x1, y1 = xy[a1]
            x2, y2 = xy[a2]
            placed[n] = (x1 + (x2 - x1) * f, y1 + (y2 - y1) * f)
            method[n] = "INTERPOLATED"
            hops[n] = round(min(d1, d2), 3)

    print("interpolated: %d" % len(method))

    # --- pass 2: extrapolate the dead-end spurs ---------------------------
    # Walk outward from placed nodes, continuing the bearing of the segment
    # that reached them, stepping the coded distance each hop.
    changed = True
    while changed:
        changed = False
        for n in sorted(need):
            if n in method:
                continue
            for nb, w in adj[n]:
                if nb not in placed:
                    continue
                # bearing: from whatever reached nb, through nb, onward
                prev = None
                for p, _ in adj[nb]:
                    if p in placed and p != n:
                        prev = p
                        break
                bx, by = placed[nb]
                if prev is not None:
                    px, py = placed[prev]
                    dx, dy = bx - px, by - py
                    norm = math.hypot(dx, dy)
                    if norm == 0:
                        dx, dy, norm = 1.0, 0.0, 1.0
                else:
                    dx, dy, norm = 1.0, 0.0, 1.0
                step = w * 5280.0            # coded distance is miles, coords are feet
                placed[n] = (bx + dx / norm * step, by + dy / norm * step)
                method[n] = "EXTRAPOLATED"
                hops[n] = round(w, 3)
                changed = True
                break

    missing = sorted(x for x in need if x not in method)
    print("extrapolated: %d" % sum(1 for m in method.values() if m == "EXTRAPOLATED"))
    print("unplaced: %d %s" % (len(missing), missing[:10]))

    os.makedirs(OUT_DIR, exist_ok=True)

    # TransCAD caches a CSV's schema in a sibling .DCC dictionary. If the CSV
    # gains or loses a column, a stale .DCC silently wins and every new field
    # reads as "not in the table". Clear them whenever the CSVs are rewritten.
    for stale in ("new_nodes.DCC", "transit_geo_links.DCC",
                  "new_nodes.csv", "transit_geo_links.csv"):
        p = os.path.join(OUT_DIR, stale)
        if os.path.exists(p):
            os.remove(p)
            print("removed stale dictionary %s" % stale)

    # GISDK's Coord(lon, lat) takes MILLIONTHS OF A DEGREE as integers, not
    # projected units, so the projected coordinates are converted here where
    # pyproj is already available. EPSG:2226 is NAD83 / California zone 2
    # (US survey feet); see DATA_PREP_PLAN for how that was established.
    from pyproj import Transformer
    tf = Transformer.from_crs("EPSG:2226", "EPSG:4326", always_xy=True)

    def microdeg(x, y):
        lon, lat = tf.transform(x, y)
        return int(round(lon * 1e6)), int(round(lat * 1e6))

    node_fields = [
        Field("ID", "I", 1, 4, descr="Cube node number"),
        Field("X", "R", 5, 8, 4, descr="Projected X, EPSG:2226 US survey feet"),
        Field("Y", "R", 13, 8, 4, descr="Projected Y, EPSG:2226 US survey feet"),
        Field("LON_UD", "I", 21, 4,
              descr="Longitude in millionths of a degree, for Coord()"),
        Field("LAT_UD", "I", 25, 4,
              descr="Latitude in millionths of a degree, for Coord()"),
        Field("METHOD", "C", 29, 14,
              descr="INTERPOLATED between two anchors, or EXTRAPOLATED "
                    "along a dead-end spur"),
        Field("CODED_DIST", "R", 43, 8, 3,
              descr="Coded distance in miles to the anchor used"),
    ]
    node_rows = []
    for n in sorted(need):
        if n in placed and n in method:
            x, y = placed[n]
            lo, la = microdeg(x, y)
            node_rows.append({"ID": n, "X": x, "Y": y, "LON_UD": lo,
                              "LAT_UD": la, "METHOD": method[n],
                              "CODED_DIST": hops.get(n, 0.0)})
    np_path = os.path.join(OUT_DIR, "new_nodes.bin")
    write_ffb(np_path, node_fields, node_rows,
              description="Transit nodes absent from base.net (S-02)")
    print("wrote %s (%d rows)" % (np_path, len(node_rows)))

    # Endpoint coordinates are precomputed here so the GISDK build macro does
    # not have to hold a node lookup in memory: AddLink needs a coordinate
    # array for geometry and a "Node IDs" option for topology.
    link_fields = [
        Field("A", "I", 1, 4, descr="From node (Cube node number)"),
        Field("B", "I", 5, 4, descr="To node (Cube node number)"),
        Field("ALON", "I", 9, 4, descr="From node longitude, millionths deg"),
        Field("ALAT", "I", 13, 4, descr="From node latitude, millionths deg"),
        Field("BLON", "I", 17, 4, descr="To node longitude, millionths deg"),
        Field("BLAT", "I", 21, 4, descr="To node latitude, millionths deg"),
        Field("DIST", "R", 25, 8, 5,
              descr="Coded length in miles. Goes to Length2, NOT Length"),
        Field("SPEED", "R", 33, 8, 2, descr="Coded speed, mph, transit links"),
        Field("MODES", "I", 41, 4, descr="Coded mode from transit_links.csv"),
        Field("SOURCE", "C", 45, 14, descr="TRANSIT_LINK or STATION_LINK"),
    ]
    # DEDUP (D-04). A Cube network keys links by their (A,B) node pair, so a
    # duplicate pair cannot exist: the step 11 merge necessarily collapses it.
    # TransCAD happily holds parallel links, so without this the converted
    # geography carries connections Cube never had.
    #
    # Precedence, in order:
    #   1. TRANSIT_LINK over STATION_LINK, matching Cube's read order
    #      (linki[7] is transit_links, linki[8] is station_links).
    #   2. Within one source, the SHORTEST coded distance. That mirrors the
    #      documented GENERATE tie-break (lowest cost, then lowest distance),
    #      which is the closest stated analogue Cube gives us.
    # The second rule is an assumption -- see D-04, registered as OPEN.
    best = {}
    dropped = []
    for src, recs in (("TRANSIT_LINK", tl), ("STATION_LINK", sl_keep)):
        rank = 0 if src == "TRANSIT_LINK" else 1
        for a, b, d, spd, mode in recs:
            if a not in placed or b not in placed:
                continue
            key = (a, b) if a <= b else (b, a)
            cand = (rank, d, a, b, spd, mode, src)
            if key not in best:
                best[key] = cand
            else:
                keep = best[key]
                if (cand[0], cand[1]) < (keep[0], keep[1]):
                    best[key] = cand
                    dropped.append((keep, "superseded"))
                else:
                    dropped.append((cand, "duplicate"))

    if dropped:
        print("\nDEDUP (D-04): dropped %d duplicate node-pair links" % len(dropped))
        for (rank, d, a, b, spd, mode, src), why in dropped:
            kept = best[(a, b) if a <= b else (b, a)]
            note = ""
            if abs(kept[1] - d) > 1e-9:
                note = "  <-- CONFLICTING coded distance, kept %.2f dropped %.2f" % (kept[1], d)
            print("   %-7d %-7d %-13s %s%s" % (a, b, src, why, note))

    link_rows = []
    for (rank, d, a, b, spd, mode, src) in sorted(
            best.values(), key=lambda c: (c[0], c[2], c[3])):
        alo, ala = microdeg(*placed[a])
        blo, bla = microdeg(*placed[b])
        link_rows.append({
            "A": a, "B": b, "ALON": alo, "ALAT": ala,
            "BLON": blo, "BLAT": bla, "DIST": d,
            "SPEED": spd if src == "TRANSIT_LINK" else 0.0,
            "MODES": mode if src == "TRANSIT_LINK" else 0,
            "SOURCE": src})

    # D-05: zero-length walk connectors, reported not altered.
    zl = [r for r in link_rows if r["DIST"] == 0]
    if zl:
        print("\nD-05: %d links carry a coded length of 0.00 miles "
              "(all %s). Reproduced as coded."
              % (len(zl), ", ".join(sorted({r["SOURCE"] for r in zl}))))
    lk_path = os.path.join(OUT_DIR, "transit_geo_links.bin")
    write_ffb(lk_path, link_fields, link_rows,
              description="Transit and station links to add (S-01, S-02)")
    print("wrote %s  (%d links: %d transit + %d station)"
          % (lk_path, len(link_rows), len(tl), len(sl_keep)))

    # sanity: how far did interpolation put nodes from their anchors?
    devs = []
    for a, b, d, *_ in tl:
        if a in placed and b in placed:
            x1, y1 = placed[a]
            x2, y2 = placed[b]
            geo = math.hypot(x2 - x1, y2 - y1) / 5280.0
            if d > 0:
                devs.append(abs(geo - d) / d)
    devs.sort()
    if devs:
        print("\ngeometric vs coded length on transit links:")
        print("  median relative error: %.1f%%" % (100 * devs[len(devs) // 2]))
        print("  90th percentile      : %.1f%%" % (100 * devs[int(len(devs) * 0.9)]))
        print("  worst                : %.1f%%" % (100 * devs[-1]))
        print("  -> this is why coded DIST must drive impedance, not geometry")


if __name__ == "__main__":
    main()
