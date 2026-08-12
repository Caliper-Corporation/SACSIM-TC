"""
Build the four input tables CreateRouteSystemFromTables reads, from the Cube
.LIN deck and the TransitGeo geometry.

RUN ORDER
    1. rts1_export_geometry.rsc   rts_links.bin + rts_nodes.bin
    2. rts2_build_tables.py       <- this file
    3. rts3_build.rsc             runs the build and verifies it

WHY A SCRATCH FOLDER, REGENERATED EVERY RUN

CreateRouteSystemFromTables MOVES its inputs: a table handed in comes back
renamed into the route system and the original is left ZERO BYTES. Two
consequences, and ignoring either turns a reproducible build into a coin flip:

  - Regenerate the inputs before EVERY attempt. A re-run after a failure
    otherwise reads emptied files and fails in some new, unrelated way.
  - Build in a folder holding nothing but the input tables. All the optional
    tables must sit in the links table's folder anyway, and a shared folder
    lets the rename step collide with its own inputs.

So this script wipes BUILD_DIR and rewrites all four tables from source every
time. It is the only thing that should ever write there.

NAMING IS ASYMMETRIC. The function renames the ROUTES table itself but not the
stops or physical-stops tables, so routes go in under a neutral name and the
other two arrive ALREADY NAMED <base>S and <base>C.

THE FOUR TABLES ARE READ POSITIONALLY, so column order is the contract and a
wrong name at position N is reported against whatever the function wanted
there. Written as FFB rather than CSV or DBF because FFB states every type
outright: CSV lets TransCAD infer, and it types a Direction column of "+" / "-"
as INTEGER (it reads them as numeric signs); DBF caps field names at 10
characters, so Physical_Stop_ID truncates to Physical_S and fails as a name
error.

WHAT GOES IN EACH COLUMN

  Direction   "+" when the route traverses the link from FromNode to ToNode,
              "-" otherwise. TransitGeo's FromNode / ToNode are the digitized
              order, which is what this compares against.

  Milepost    cumulative distance along the route in the LAYER'S GEOMETRY,
              accumulated from Length. NOT from the coded Length2: a geography
              built from link and node tables has straight-segment links, so a
              coded attribute runs past the geometric length and mileposts
              computed from it overshoot their own links.

  Pass_Count  passes over a LINK, not visits to a NODE. A route that loops can
              return to the same node by a different link; numbering stops by
              node visits then claims a second pass over a link the route
              crossed once, and the function rejects the stop into <base>s.err
              without failing the build. Routes here traverse a single link up
              to 4 times, so this is live, not theoretical.

  Longitude   DEGREES, whatever the database's projection. Projected units read
  Latitude    back as the 32-bit null sentinel, "Invalid coordinate
              (-2147483648,-2147483648)", which looks like a projection problem
              on the .dbd and is not.

STOPS SIT ON LINKS, NOT NODES. A Cube .LIN stop is a node in the sequence, so
each is attached to the link the vehicle ARRIVES on, at that node's milepost.
The first node of a route has no arriving link, so it attaches to the first
link at milepost 0.

Run:  python rts2_build_tables.py
"""

import collections
import os
import shutil
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb, write_ffb, Field  # noqa: E402
from lin_parse import parse_lin              # noqa: E402

SCEN = r"C:\projects\SACOG\converted_model\scenarios\base_2020\input"
LINKS_BIN = SCEN + r"\transit\rts_links.bin"
NODES_BIN = SCEN + r"\transit\rts_nodes.bin"
LIN_DECK = (r"C:\projects\SACOG\from_client\SACSIM net\inputs"
            r"\2020_tranline.lin")

BUILD_DIR = SCEN + r"\transit\rts"
RS_BASE = "TransitRoutes"          # -> TransitRoutes.rts + R / L / S / C

EXPECTED_ROUTES = 356              # the one hard external target: the .LIN deck
                                   # is all ONEWAY=T, and SKIPBADLINES=Y means
                                   # Cube drops a failed line silently

# WRITE THE DICTIONARIES BARE, WITH NO DESCRIPTIONS.
#
# CreateRouteSystemFromTables reads the links table through its own reader, not
# through the Table class, and that reader is far less tolerant of the .DCB. A
# dictionary carrying descriptions made it reject 22,692 of 22,716 hops with
# link and route IDs that exist in NO FILE ON DISK -- uninitialized memory,
# identical byte for byte across runs, which is what reading a buffer it never
# filled looks like. TransCAD's own dictionaries for the same tables
# (TransitRoutesL.DCB, TransitRoutesR.DCB) carry empty description columns.
#
# The field documentation lives in this file instead, next to the code that
# decides each column, which is where it is actually useful.
WRITE_DESCRIPTIONS = False


def dcb(fields):
    """Return the fields with descriptions stripped, unless they are wanted."""
    if WRITE_DESCRIPTIONS:
        return fields
    out = []
    for f in fields:
        out.append(Field(f.name, f.type, f.start, f.width, f.decimals,
                         f.display, ""))
    return out


TABLE_DESCR = "Route system input, built by rts2_build_tables.py" \
    if WRITE_DESCRIPTIONS else ""


def main(limit=None, out_dir=None):
    """limit: keep only the first N routes, for a reduced-sample test run.
    out_dir: write somewhere other than BUILD_DIR, so a reduced run cannot
    clobber the real inputs."""
    build_dir = out_dir or BUILD_DIR

    # ---- geometry ---------------------------------------------------------
    _, lrows = read_ffb(LINKS_BIN)
    link_of = {}
    length = {}
    for r in lrows:
        fn, tn, lid = r["FromNode"], r["ToNode"], r["ID"]
        link_of[(fn, tn)] = (lid, "+")
        link_of[(tn, fn)] = (lid, "-")
        length[lid] = r["Length"]
    print("links            : %d   node pairs indexed %d"
          % (len(lrows), len(link_of)))
    if len(link_of) != 2 * len(lrows):
        print("  NOTE: %d node pairs are carried by more than one link"
              % (2 * len(lrows) - len(link_of)))

    _, nrows = read_ffb(NODES_BIN)
    lonlat = {r["ID"]: (r["NodeLon"], r["NodeLat"]) for r in nrows}
    print("nodes            : %d" % len(nrows))

    # ---- the deck ---------------------------------------------------------
    recs = parse_lin(LIN_DECK)
    print("LINE records     : %d   (target %d)" % (len(recs), EXPECTED_ROUTES))
    if len(recs) != EXPECTED_ROUTES:
        raise SystemExit("route count %d does not match the target %d"
                         % (len(recs), EXPECTED_ROUTES))
    if limit:
        recs = recs[:limit]
        print("REDUCED SAMPLE   : first %d routes only" % len(recs))

    route_rows, link_rows, stop_rows, phys_rows = [], [], [], []
    phys_of_node = {}                       # node -> Physical_Stop_ID
    stop_id = 0
    unresolved = []

    for rid, rec in enumerate(recs, start=1):
        nodes, stops = rec["nodes"], rec["stops"]
        route_rows.append({"Route_ID": rid, "Route_Name": rec["name"]})

        if len(nodes) < 2:
            unresolved.append((rec["name"], "fewer than two nodes"))
            continue

        # walk the hops once: link id, traverse direction, per-link pass tally,
        # and the cumulative geometric milepost at each node
        hop_link, hop_dir, hop_pass = [], [], []
        cum = [0.0]
        tally = collections.Counter()
        ok = True
        for i in range(len(nodes) - 1):
            key = (nodes[i], nodes[i + 1])
            hit = link_of.get(key)
            if hit is None:
                unresolved.append((rec["name"], "no link for %d-%d" % key))
                ok = False
                break
            lid, direction = hit
            tally[lid] += 1
            hop_link.append(lid)
            hop_dir.append(direction)
            hop_pass.append(tally[lid])
            cum.append(cum[-1] + length[lid])
        if not ok:
            continue

        for lid, direction in zip(hop_link, hop_dir):
            link_rows.append({"Route_ID": rid, "Link_ID": lid,
                              "Direction": direction})

        for j, is_stop in enumerate(stops):
            if not is_stop:
                continue
            # attach to the ARRIVING link; the first node has none, so it
            # attaches to the first link at milepost 0
            hop = 0 if j == 0 else j - 1
            node = nodes[j]
            if node not in lonlat:
                unresolved.append((rec["name"], "no coordinate for node %d" % node))
                continue
            if node not in phys_of_node:
                phys_of_node[node] = len(phys_of_node) + 1
                lon, lat = lonlat[node]
                phys_rows.append({"Stop_ID": phys_of_node[node],
                                  "Link_ID": hop_link[hop],
                                  "Direction": hop_dir[hop],
                                  "Name": "N%d" % node,
                                  "Longitude": lon, "Latitude": lat})
            stop_id += 1
            lon, lat = lonlat[node]
            stop_rows.append({"Stop_ID": stop_id, "Route_ID": rid,
                              "Link_ID": hop_link[hop],
                              "Pass_Count": hop_pass[hop],
                              "Milepost": cum[j] if j > 0 else 0.0,
                              "Physical_Stop_ID": phys_of_node[node],
                              "Longitude": lon, "Latitude": lat})

    print("\nroutes           : %d" % len(route_rows))
    print("route-link hops  : %d" % len(link_rows))
    print("stop visits      : %d" % len(stop_rows))
    print("physical stops   : %d" % len(phys_rows))
    if unresolved:
        print("\nUNRESOLVED (%d):" % len(unresolved))
        for x in unresolved[:20]:
            print("   %s: %s" % x)
        raise SystemExit("refusing to write tables with unresolved hops")

    # ---- assertions the build itself will not make ------------------------
    # No stop may claim a pass number higher than that route's traversals of
    # that link. The build reports a violation into <base>s.err and carries on,
    # so every count can match while rows were silently rejected.
    traversals = collections.Counter((r["Route_ID"], r["Link_ID"])
                                     for r in link_rows)
    bad = [s for s in stop_rows
           if s["Pass_Count"] > traversals[(s["Route_ID"], s["Link_ID"])]]
    if bad:
        raise SystemExit("%d stops claim a pass count above their route's "
                         "traversals of that link, e.g. %s" % (len(bad), bad[0]))

    # A milepost past the route's own length means the accumulation used
    # something other than the layer geometry.
    route_len = collections.defaultdict(float)
    for r in link_rows:
        route_len[r["Route_ID"]] += length[r["Link_ID"]]
    over = [s for s in stop_rows
            if s["Milepost"] > route_len[s["Route_ID"]] + 1e-6]
    if over:
        raise SystemExit("%d stops sit past the end of their route" % len(over))

    mp = sorted(s["Milepost"] for s in stop_rows)
    print("\nassertions passed. milepost range %.4f to %.3f miles"
          % (mp[0], mp[-1]))
    print("max traversals of one link by one route: %d" % max(traversals.values()))

    # ---- write ------------------------------------------------------------
    # The build MOVES its inputs, so the folder is wiped and rewritten every
    # run and holds nothing else.
    # A wipe that TOLERATES LOCKED LEFTOVERS. When a build rejects rows it
    # writes a <base>l.err beside the route system and KEEPS THE HANDLE OPEN;
    # nothing can delete that file, not even TransCAD itself, until the process
    # restarts. A plain rmtree aborts on it part-way through, having already
    # removed some input tables, so the next build fails on a missing file and
    # the real cause is two errors back.
    #
    # A leftover cannot corrupt the build: the four inputs are rewritten below
    # under known names, and .err / index files are not read by the build. What
    # it CAN do is defeat the "no .err file" check, so survivors are reported
    # and the count is passed to the next stage through the caller's eyes.
    # Remove the DIRECTORY and recreate it, not just its contents. Falls back
    # to a per-file sweep only when a lock makes that impossible.
    survivors = []
    if os.path.isdir(build_dir):
        try:
            shutil.rmtree(build_dir)
        except OSError:
            for name in os.listdir(build_dir):
                try:
                    os.unlink(os.path.join(build_dir, name))
                except OSError:
                    survivors.append(name)
    if not os.path.isdir(build_dir):
        os.makedirs(build_dir)
    if survivors:
        print("\nLOCKED LEFTOVERS, could not remove %d file(s):" % len(survivors))
        for s in survivors:
            print("   %s" % s)
        print("   A .err here means a PREVIOUS build rejected rows and still")
        print("   holds the file open. Restart TransCAD to clear it, and treat")
        print("   stage 3's .err count as suspect until you do.")

    def out(name):
        return os.path.join(build_dir, name)

    # Links table -- passed POSITIONALLY as the first argument
    write_ffb(out("RouteLinks.bin"), dcb([
        Field("Route_ID", "I", 1, 4, descr="Route this hop belongs to"),
        Field("Link_ID", "I", 5, 4, descr="TransitGeo link the hop traverses"),
        Field("Direction", "C", 9, 1,
              descr="'+' traversed FromNode to ToNode, '-' the other way. "
                    "MUST be a string field: a CSV round-trip types it as "
                    "integer and the build rejects it."),
    ]), link_rows, description=TABLE_DESCR)

    # Routes table -- a NEUTRAL name, because the build renames this one
    write_ffb(out("RoutesIn.bin"), dcb([
        Field("Route_ID", "I", 1, 4, descr="1..N in .LIN deck order"),
        Field("Route_Name", "C", 5, 32, descr="Cube LINE NAME="),
    ]), route_rows, description=TABLE_DESCR)

    # Stops table -- ALREADY NAMED <base>S, and 8 columns because physical
    # stops are supplied. With them omitted the schema is 7 columns and
    # Physical_Stop_ID at position 6 is REJECTED.
    write_ffb(out(RS_BASE + "S.bin"), dcb([
        Field("Stop_ID", "I", 1, 4, descr="Unique across the whole system"),
        Field("Route_ID", "I", 5, 4, descr="Route this stop belongs to"),
        Field("Link_ID", "I", 9, 4, descr="Link the stop sits on"),
        Field("Pass_Count", "I", 13, 4,
              descr="Which pass over that LINK, not which visit to the node"),
        Field("Milepost", "R", 17, 8, 6,
              descr="Cumulative geometric Length along the route, miles"),
        Field("Physical_Stop_ID", "I", 25, 4,
              descr="Into TransitRoutesC. MUST be a 4-byte INTEGER: as a real "
                    "the build reports 'Invalid field Physical_Stop_ID. "
                    "Looking for real field Physical_Stop_ID', which names the "
                    "field it WANTS on both sides and is a TYPE error."),
        Field("Longitude", "R", 29, 8, 8, descr="DEGREES, not projected units"),
        Field("Latitude", "R", 37, 8, 8, descr="DEGREES, not projected units"),
    ]), stop_rows, description=TABLE_DESCR)

    # Physical stops -- ALREADY NAMED <base>C. The help calls this table
    # optional and the build does succeed without it, but the route system
    # names a <base>C companion regardless and then will not LOAD:
    # "Error loading route system, some files are missing or not on the search
    # path." One physical stop per distinct stop node satisfies the reference.
    write_ffb(out(RS_BASE + "C.bin"), dcb([
        Field("Stop_ID", "I", 1, 4, descr="Referenced by TransitRoutesS"),
        Field("Link_ID", "I", 5, 4, descr="Link the physical stop sits on"),
        Field("Direction", "C", 9, 1, descr="'+' or '-'"),
        Field("Name", "C", 10, 32, descr="N<node number>; Cube names no stops"),
        Field("Longitude", "R", 42, 8, 8, descr="DEGREES"),
        Field("Latitude", "R", 50, 8, 8, descr="DEGREES"),
    ]), phys_rows, description=TABLE_DESCR)

    print("\nwrote into %s" % build_dir)
    for f in sorted(os.listdir(build_dir)):
        print("   %-24s %8d bytes" % (f, os.path.getsize(out(f))))


if __name__ == "__main__":
    # python rts2_build_tables.py [N [folder]]
    #   N       keep only the first N routes -- a reduced-sample test run, used
    #           to bisect the CreateRouteSystemFromTables failure in S-03
    #   folder  write there instead of BUILD_DIR
    n = int(sys.argv[1]) if len(sys.argv) > 1 else None
    d = sys.argv[2] if len(sys.argv) > 2 else None
    main(limit=n, out_dir=d)
