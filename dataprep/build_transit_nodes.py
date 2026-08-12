"""
Prepare everything Cube step 11 adds to the highway network, split into the
links that are genuinely NEW and the links that MERGE onto an existing one.

RUN ORDER
    1. geo1_topology.rsc       creates TransitGeo.dbd + base_topology.bin
    2. build_transit_nodes.py  <- this file
    3. geo2_build.rsc          adds and merges, sets Dir, fills coded fields

WHAT STEP 11 ACTUALLY DOES

Step 11 reads five inputs on top of the base network and merges them with
`merge record=true`:

    linki[6]  ?_base.net                the highway network
    linki[7]  ?_transit_links.csv       var=A,B,Distance,Speed,REV,Mode,...
    linki[8]  ?_station_links.csv       rev=2
    linki[9]  templink.dbf              step 10's dump of EVERY base link,
                                        read back with A and B swapped
    linki[10] ?_pnr.dbf                 rename=zone-A, sta_node-B, rev=2

Three consequences drive this script, and none of them is optional:

1.  MERGE RECORD=TRUE COLLAPSES DUPLICATE KEYS. A support-file record whose
    (A,B) pair already exists in the base network does not create a second
    link; it merges into the existing one. TransCAD holds parallel links
    happily, so adding every support record blindly gives the converted
    geography connections Cube never had. 247 of the 610 records are
    duplicates of a base pair, and 99 of those sit on node pairs the .LIN
    deck actually traverses, where a parallel zero-length walk connector
    would be picked over the real link.

2.  REV=2 MEANS THE RECORD IS TWO LINKS. Bentley: the REV parameter states
    whether "an input record is to represent a single directional link or if
    it is to be considered as two links (A-B and B-A)". Every transit_links
    record carries 2 (the CSV heads that column ONEWAY, but Cube binds it to
    REV by position), and station links and PNR links take rev=2 from the
    LINKI keyword. So every added link is two-way.

3.  TEMPLINK MAKES THE WHOLE NETWORK TWO-WAY. Step 10 writes every base link
    to templink.dbf with no selection; step 11 reads it back with A and B
    swapped. For a two-way base link the reverse already exists and the merge
    changes nothing; for a one-way link the reverse is new. So the transit
    background network is two-way throughout, which in TransCAD is Dir = 0 on
    every link rather than 4,412 extra link records. The script comment says
    so outright: "this will also correctly set transit speeds if vehicle runs
    on disabled reverse link (e.g., wrong way on one-way street)".

THE CODED DISTANCE CHAIN, VERBATIM FROM STEP 11

    distance = li.1.distance                          ; base coded DISTANCE
    if (li.7.distance>0) distance = li.7.distance     ; transit overrides base
    if (li.8.distance>0) distance = li.8.distance     ; station overrides both
    if (distance=0)      distance = li.9.distance     ; reverse of a base link
    if (li.10.pnrcap > 0)
        if (distance=0 || distance>0.10) distance = 0.10
    endif
    if (distance=0)      distance = straight line from the endpoint coords

Two things fall out of reading it in order rather than by LINKI number:

  - STATION LINKS OVERRIDE TRANSIT LINKS, not the reverse. LINKI order is
    read order; the COMP statements execute in written order and the last
    assignment wins. See DEFECT_REGISTER D-04.
  - A STATION LINK CODED 0.00 OVERRIDES NOTHING. The guard is `>0`, so those
    records fall through to the straight-line fallback and end up with a real
    length. See DEFECT_REGISTER D-05.

NODE PLACEMENT (S-02)

A Cube network tolerates topological nodes with no coordinates, so the light
rail alignment can live entirely in transit_links.csv. TransCAD is a GIS and
requires geometry, so those nodes are placed, in order of confidence:

  INTERPOLATED  the node lies on a chain between two anchor nodes whose
                coordinates are known, so it is positioned at its cumulative
                coded-distance fraction along the straight line between them.
  EXTRAPOLATED  the node lies on a dead-end spur with only one anchor, so it
                continues the bearing established by the placed part of its
                chain, stepping the coded distance each hop.

OUTPUTS, consumed by geo2_build.rsc. Written as TransCAD FFB (.bin + .DCB)
rather than CSV so node IDs and micro-degree coordinates arrive as declared
INTEGERS. A CSV round-trip types them as Real, and AddLink's "Node IDs" option
then rejects them with "Option Node IDs has an invalid value"; CSV schemas are
also cached in a sibling .DCC that goes stale whenever a column is added.

  new_nodes.bin    ID,X,Y,LON_UD,LAT_UD,METHOD,CODED_DIST
  links_add.bin    A,B,ALON,ALAT,BLON,BLAT,DIST,SPEED,MODES,SOURCE
  links_merge.bin  LINKID,DIST,SPEED,MODES,SOURCE

Run:  python build_transit_nodes.py
"""

import collections
import csv
import math
import os
import struct
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
from ffb import read_ffb, write_ffb, Field  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scenarios import selected  # noqa: E402

PNR_MAX_MILES = 0.10        # step 11: links ending at a park-and-ride
FEET_PER_MILE = 5280.0


# --------------------------------------------------------------------------
# readers
# --------------------------------------------------------------------------

def read_csv_links(path, cols):
    """Read (A, B, plus the requested extra columns) from a Cube LINKI CSV.

    Cube is given an explicit `var=` list, so the columns are positional and
    values are read by position rather than by header name.

    TWO CUBE READING RULES THIS HAS TO HONOUR, both of which a plain csv reader
    gets wrong, and both of which silently DROP records:

    `;` STARTS A COMMENT that runs to the end of the line. The station file
    opens with `;station,ground,distance,notes`, which is a commented-out
    header, and 12 of its records annotate the distance in place:

        8773,3641,0.03; Horn Station

    Cube reads that distance as 0.03. Treating the field as a number and
    failing drops the record outright, which is 12 missing walk connectors at
    stations -- exactly where transit path building is most sensitive.

    A BLANK NUMERIC FIELD IS ZERO, not a parse failure. 27 station records
    leave the distance empty. They still declare a link; the distance simply
    falls through step 11's chain to the straight-line fallback.

    A record whose A or B will not parse is genuinely dropped, because a link
    needs two nodes. That is a real mechanism in this deck rather than dirty
    data -- see the disabled transit record under I-06.
    """
    out = []
    with open(path, encoding="latin-1") as f:
        for line in f:
            line = line.split(";", 1)[0].strip()
            if not line:
                continue
            row = next(csv.reader([line]))
            if len(row) < 2:
                continue
            try:
                vals = [int(float(row[0])), int(float(row[1]))]
            except (ValueError, IndexError):
                continue
            for c in cols:
                try:
                    vals.append(float(row[c]) if row[c].strip() else 0.0)
                except (ValueError, IndexError):
                    vals.append(0.0)
            out.append(vals)
    return out


def read_dbf(path):
    """Minimal DBF reader. Only 2020_PNR.dbf needs it, and pulling in a
    dependency for one 80-row file is not worth it."""
    d = open(path, "rb").read()
    nrec, hlen, rlen = struct.unpack("<IHH", d[4:12])
    flds, off = [], 32
    while d[off] != 0x0D:
        flds.append((d[off:off + 11].split(b"\0")[0].decode("latin-1"),
                     d[off + 16]))
        off += 32
    rows = []
    for i in range(nrec):
        rec = d[hlen + i * rlen: hlen + (i + 1) * rlen]
        if rec[:1] == b"*":                      # deleted
            continue
        o, r = 1, {}
        for name, ln in flds:
            r[name] = rec[o:o + ln].decode("latin-1").strip()
            o += ln
        rows.append(r)
    return rows


# --------------------------------------------------------------------------
# node placement (S-02)
# --------------------------------------------------------------------------

def place_nodes(need, adj, xy):
    """Return {node: (x, y)}, {node: method}, {node: coded distance used}."""
    placed, method, hops = dict(xy), {}, {}

    def nearest_anchors(start):
        """Coded distance to every anchor reachable from start, keyed by the
        first-hop neighbour so the two 'sides' can be told apart."""
        best, seen, pq = {}, {}, [(0.0, start, None)]
        while pq:
            pq.sort()
            dist, cur, first = pq.pop(0)
            if cur in seen and seen[cur] <= dist:
                continue
            seen[cur] = dist
            if cur in xy and cur != start:
                if first not in best or best[first][1] > dist:
                    best[first] = (cur, dist)
                continue                          # do not path THROUGH an anchor
            for nb, w in adj[cur]:
                if nb == start:
                    continue
                pq.append((dist + w, nb, first if first is not None else nb))
        return best

    # pass 1: interpolate between anchor pairs
    for n in sorted(need):
        sides = sorted(nearest_anchors(n).values(), key=lambda t: t[1])
        if len(sides) < 2:
            continue
        (a1, d1), (a2, d2) = sides[0], sides[1]
        if a1 == a2 or d1 + d2 <= 0:
            continue
        f = d1 / (d1 + d2)
        x1, y1 = xy[a1]
        x2, y2 = xy[a2]
        placed[n] = (x1 + (x2 - x1) * f, y1 + (y2 - y1) * f)
        method[n] = "INTERPOLATED"
        hops[n] = round(min(d1, d2), 3)

    # pass 2: extrapolate the dead-end spurs, continuing the bearing that
    # reached the placed neighbour and stepping the coded distance each hop
    changed = True
    while changed:
        changed = False
        for n in sorted(need):
            if n in method:
                continue
            for nb, w in adj[n]:
                if nb not in placed:
                    continue
                prev = next((p for p, _ in adj[nb]
                             if p in placed and p != n), None)
                bx, by = placed[nb]
                if prev is None:
                    dx, dy, norm = 1.0, 0.0, 1.0
                else:
                    px, py = placed[prev]
                    dx, dy = bx - px, by - py
                    norm = math.hypot(dx, dy) or 1.0
                    if norm == 1.0 and dx == 0 and dy == 0:
                        dx, dy = 1.0, 0.0
                step = w * FEET_PER_MILE
                placed[n] = (bx + dx / norm * step, by + dy / norm * step)
                method[n] = "EXTRAPOLATED"
                hops[n] = round(w, 3)
                changed = True
                break

    return placed, method, hops


# --------------------------------------------------------------------------

def main(scen):
    """Build one scenario's step-11 node and link tables."""
    inp = os.path.join(scen["scen_dir"], "input")
    NODE_BIN = os.path.join(inp, "networks", "Highway_.bin")
    OUT_DIR = os.path.join(inp, "transit")
    BASE_TOPO = os.path.join(OUT_DIR, "base_topology.bin")
    TRANSIT_LINKS = scen["transit_links"]
    STATION_LINKS = scen["station_links"]
    PNR_DBF = scen["pnr_dbf"]

    print("=" * 70)
    print("scenario %s   %s" % (scen["name"], scen["scen_dir"]))
    print("=" * 70)

    # ---- base network -----------------------------------------------------
    _, nrows = read_ffb(NODE_BIN)
    xy = {r["ID"]: (r["X"], r["Y"]) for r in nrows}
    known = set(xy)
    print("existing network nodes : %d" % len(known))

    _, lrows = read_ffb(BASE_TOPO)
    # After stage 2 sets Dir = 0 every base link carries both directions, so a
    # support record matching EITHER orientation merges onto the same link.
    base_link = {}
    base_dist = {}
    for r in lrows:
        key = (min(r["FromNode"], r["ToNode"]), max(r["FromNode"], r["ToNode"]))
        base_link[key] = r["ID"]
        base_dist[key] = r["AB DISTANCE"] or 0.0
    print("existing network links : %d" % len(lrows))

    # ---- the three support files -----------------------------------------
    # transit: A,B,DIST,SPEED,REV,MODES  -- REV is column 4, MODES column 5
    tl = read_csv_links(TRANSIT_LINKS, [2, 3, 4, 5])
    rev_values = collections.Counter(int(r[4]) for r in tl)
    print("transit link records   : %d   REV values %s"
          % (len(tl), dict(rev_values)))

    # Station links are filtered AFTER node placement, further down, because
    # the test is "does this endpoint exist in the finished geography" and 73
    # of those nodes do not exist until placement creates them.
    sl_all = read_csv_links(STATION_LINKS, [2])

    pnr_rows = read_dbf(PNR_DBF)
    pnr = []
    for r in pnr_rows:
        try:
            a, b = int(r["ZONE"]), int(r["STA_NODE"])
            cap = float(r["PNRCAP"] or 0)
        except ValueError:
            continue
        pnr.append((a, b, cap))
    print("PNR link records       : %d   (rename=zone-A, sta_node-B, rev=2)"
          % len(pnr))

    # ---- place the nodes the base network does not have -------------------
    need = set()
    for a, b, *_ in tl:
        need.update({n for n in (a, b) if n not in known})
    print("nodes needing coords   : %d" % len(need))

    adj = collections.defaultdict(list)
    for a, b, d, *_ in tl:
        adj[a].append((b, d))
        adj[b].append((a, d))

    placed, method, hops = place_nodes(need, adj, xy)
    n_int = sum(1 for m in method.values() if m == "INTERPOLATED")
    n_ext = sum(1 for m in method.values() if m == "EXTRAPOLATED")
    missing = sorted(x for x in need if x not in method)
    print("  interpolated %d, extrapolated %d, unplaced %d %s"
          % (n_int, n_ext, len(missing), missing[:10]))

    # ---- NOW filter the station links (S-01) ------------------------------
    # Keep a record only when BOTH endpoints exist in the finished geography,
    # which is the base network PLUS the nodes just placed.
    #
    # Testing against the base network ALONE, as this did until 2026-08-12,
    # drops 65 records per scenario whose endpoints are perfectly real: they
    # are the walk connectors serving the light rail stations, and those
    # stations are exactly the nodes that live only in transit_links.csv and
    # therefore only exist after placement. Losing them removes walk access at
    # the stations where transit path building is most sensitive.
    #
    # The records that remain dropped reference nodes present in NO scenario
    # network and in no transit alignment, so there is nothing to place them
    # against. Cube would carry them as coordinate-free topological nodes;
    # TransCAD is a GIS and cannot. Registered as S-01.
    sl = [r for r in sl_all if r[0] in placed and r[1] in placed]
    unplaceable = [r for r in sl_all if r not in sl]
    bad_nodes = sorted({n for r in unplaceable for n in (r[0], r[1])
                        if n not in placed})
    print("station link records   : %d of %d kept (S-01)"
          % (len(sl), len(sl_all)))
    if unplaceable:
        print("  dropped %d records referencing %d nodes that exist nowhere: %s"
              % (len(unplaceable), len(bad_nodes), bad_nodes[:8]))

    # PNR endpoints have to exist too; report rather than silently drop.
    pnr_bad = [(a, b) for a, b, _ in pnr if a not in placed or b not in placed]
    if pnr_bad:
        print("  PNR records with an unplaceable endpoint: %d %s"
              % (len(pnr_bad), pnr_bad[:5]))

    # ---- the coded-distance chain, per unordered node pair ----------------
    def key(a, b):
        return (a, b) if a <= b else (b, a)

    # Within one file a duplicate key is undefined behaviour: Bentley states
    # "duplicate records from the same file may not occur in the MERGE phase".
    # FIRST occurrence wins here, matching sequential record processing. The
    # station file holds 8 such pairs and two carry conflicting distances, so
    # this stays an assumption -- DEFECT_REGISTER D-04.
    def first_wins(recs, valfn):
        out, dups = {}, []
        for r in recs:
            k = key(r[0], r[1])
            if k in out:
                dups.append((k, out[k], valfn(r)))
            else:
                out[k] = valfn(r)
        return out, dups

    t_map, t_dups = first_wins(tl, lambda r: (r[2], r[3], int(r[5])))
    s_map, s_dups = first_wins(sl, lambda r: r[2])
    p_map, _ = first_wins([(a, b, c) for a, b, c in pnr], lambda r: r[2])

    for label, dups in (("transit", t_dups), ("station", s_dups)):
        if dups:
            print("\nD-04: %d duplicate node pairs within %s_links "
                  "(first record wins)" % (len(dups), label))
            for k, kept, dropped in dups:
                flag = ""
                kd = kept[0] if isinstance(kept, tuple) else kept
                dd = dropped[0] if isinstance(dropped, tuple) else dropped
                if abs(kd - dd) > 1e-9:
                    flag = "   <-- CONFLICTING: kept %.2f, dropped %.2f" % (kd, dd)
                print("   %-7d %-7d%s" % (k[0], k[1], flag))

    all_pairs = set(t_map) | set(s_map) | set(p_map)

    add_rows, merge_rows = [], []
    n_straight = n_pnr_capped = 0
    for k in sorted(all_pairs):
        a, b = k
        if a not in placed or b not in placed:
            continue

        in_base = k in base_link
        dist = base_dist.get(k, 0.0)            # li.1.distance
        speed = 0.0
        mode = 0

        if k in t_map:                          # li.7
            td, ts, tm = t_map[k]
            if td > 0:
                dist = td
            speed, mode = ts, tm
        if k in s_map and s_map[k] > 0:         # li.8
            dist = s_map[k]
        if k in p_map and p_map[k] > 0:         # li.10, pnrcap > 0
            if dist == 0 or dist > PNR_MAX_MILES:
                dist = PNR_MAX_MILES
                n_pnr_capped += 1
        if dist == 0:                           # straight-line fallback
            x1, y1 = placed[a]
            x2, y2 = placed[b]
            dist = math.hypot(x2 - x1, y2 - y1) / FEET_PER_MILE
            n_straight += 1

        src = []
        if in_base:
            src.append("BASE")
        if k in t_map:
            src.append("TRANSIT")
        if k in s_map:
            src.append("STATION")
        if k in p_map:
            src.append("PNR")
        source = "+".join(src)

        if in_base:
            merge_rows.append({"LINKID": base_link[k], "DIST": dist,
                               "SPEED": speed, "MODES": mode, "SOURCE": source})
        else:
            alo, ala = None, None               # filled below, after the
            add_rows.append({"A": a, "B": b, "DIST": dist, "SPEED": speed,
                             "MODES": mode, "SOURCE": source})

    print("\nstep 11 support links  : %d distinct node pairs" % len(all_pairs))
    print("  merge onto an existing link : %d" % len(merge_rows))
    print("  genuinely new links         : %d" % len(add_rows))
    print("  distance from straight line : %d" % n_straight)
    print("  distance capped at %.2f mi  : %d" % (PNR_MAX_MILES, n_pnr_capped))

    # ---- write ------------------------------------------------------------
    os.makedirs(OUT_DIR, exist_ok=True)
    for stale in ("new_nodes.DCC", "transit_geo_links.DCC", "new_nodes.csv",
                  "transit_geo_links.csv", "transit_geo_links.bin",
                  "transit_geo_links.DCB"):
        p = os.path.join(OUT_DIR, stale)
        if os.path.exists(p):
            os.remove(p)
            print("removed superseded %s" % stale)

    # GISDK's Coord(lon, lat) takes MILLIONTHS OF A DEGREE as integers, not
    # projected units, so the conversion happens here where pyproj already is.
    # EPSG:2226 is NAD83 / California zone 2 (US survey feet); see
    # DATA_PREP_PLAN for how that was established.
    from pyproj import Transformer
    tf = Transformer.from_crs("EPSG:2226", "EPSG:4326", always_xy=True)

    def microdeg(node):
        lon, lat = tf.transform(*placed[node])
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
              descr="INTERPOLATED between two anchors, or EXTRAPOLATED along "
                    "a dead-end spur"),
        Field("CODED_DIST", "R", 43, 8, 3,
              descr="Coded distance in miles to the anchor used"),
    ]
    node_rows = []
    for n in sorted(need):
        if n in method:
            x, y = placed[n]
            lo, la = microdeg(n)
            node_rows.append({"ID": n, "X": x, "Y": y, "LON_UD": lo,
                              "LAT_UD": la, "METHOD": method[n],
                              "CODED_DIST": hops.get(n, 0.0)})
    p = os.path.join(OUT_DIR, "new_nodes.bin")
    write_ffb(p, node_fields, node_rows,
              description="Transit nodes absent from base.net (S-02)")
    print("\nwrote %s  (%d rows)" % (p, len(node_rows)))

    # Endpoint coordinates are precomputed so the GISDK build macro does not
    # have to hold a node lookup: AddLink needs a coordinate array for the
    # geometry and a "Node IDs" option for the topology.
    add_fields = [
        Field("A", "I", 1, 4, descr="From node (Cube node number)"),
        Field("B", "I", 5, 4, descr="To node (Cube node number)"),
        Field("ALON", "I", 9, 4, descr="From node longitude, millionths deg"),
        Field("ALAT", "I", 13, 4, descr="From node latitude, millionths deg"),
        Field("BLON", "I", 17, 4, descr="To node longitude, millionths deg"),
        Field("BLAT", "I", 21, 4, descr="To node latitude, millionths deg"),
        Field("DIST", "R", 25, 8, 5,
              descr="Coded length in miles after the step 11 chain. Goes to "
                    "Length2, NOT Length"),
        Field("SPEED", "R", 33, 8, 2,
              descr="Coded speed, mph, from transit_links.csv; 0 elsewhere"),
        Field("MODES", "I", 41, 4, descr="Coded mode from transit_links.csv"),
        Field("SOURCE", "C", 45, 20,
              descr="Which step 11 input(s) contributed, e.g. TRANSIT, "
                    "STATION, TRANSIT+STATION"),
    ]
    for r in add_rows:
        r["ALON"], r["ALAT"] = microdeg(r["A"])
        r["BLON"], r["BLAT"] = microdeg(r["B"])
    p = os.path.join(OUT_DIR, "links_add.bin")
    write_ffb(p, add_fields, add_rows,
              description="Step 11 links with no existing (A,B) pair")
    print("wrote %s  (%d rows)" % (p, len(add_rows)))

    merge_fields = [
        Field("LINKID", "I", 1, 4,
              descr="ID of the existing TransitGeo link this record merges "
                    "onto, per Cube's merge record=true"),
        Field("DIST", "R", 5, 8, 5,
              descr="Coded length in miles after the step 11 chain"),
        Field("SPEED", "R", 13, 8, 2, descr="Coded speed, mph; 0 if none"),
        Field("MODES", "I", 21, 4, descr="Coded mode; 0 if none"),
        Field("SOURCE", "C", 25, 20,
              descr="Which step 11 input(s) contributed, e.g. BASE+TRANSIT"),
    ]
    p = os.path.join(OUT_DIR, "links_merge.bin")
    write_ffb(p, merge_fields, merge_rows,
              description="Step 11 links merging onto an existing base link")
    print("wrote %s  (%d rows)" % (p, len(merge_rows)))

    # ---- sanity: coded versus geometric on the added links ----------------
    devs = []
    for r in add_rows:
        x1, y1 = placed[r["A"]]
        x2, y2 = placed[r["B"]]
        geo = math.hypot(x2 - x1, y2 - y1) / FEET_PER_MILE
        if r["DIST"] > 0:
            devs.append(abs(geo - r["DIST"]) / r["DIST"])
    if devs:
        devs.sort()
        print("\ncoded vs straight-line length on the added links:")
        print("  median %.1f%%   p90 %.1f%%   worst %.1f%%"
              % (100 * devs[len(devs) // 2], 100 * devs[int(len(devs) * 0.9)],
                 100 * devs[-1]))
        print("  -> coded DIST drives impedance, never geometric Length")


if __name__ == "__main__":
    # python build_transit_nodes.py [scenario ...]   default: every scenario
    for _s in selected(sys.argv):
        main(_s)
