"""
The scenario table. ONE definition of where every scenario's inputs live.

Python reads SCENARIOS directly. The GISDK macros cannot import Python, so
this module also WRITES the same table to `scenarios.bin` beside itself, and
every macro loops over that. Regenerate it whenever this file changes:

    python scenarios.py

Keeping the table here rather than duplicating a `jobs` array into each macro
is deliberate. A conversion accumulates per-scenario paths faster than anything
else, and two copies of a path list drift silently: the run succeeds against
the stale copy and nothing reports a difference.

WHY EACH SCENARIO POINTS SOMEWHERE DIFFERENT

  2020  the delivered reference scenario. Its network and line deck sit in
        from_client. `2020_station_links.csv` was received 2026-09-08 in
        `SACSIM23.00.01.beta.02_2020.zip`; before that date the delivery had
        none and 2020 borrowed the 2035 file (S-01, CLOSED). The endpoint
        filter in build_transit_nodes.py still runs -- some records reference
        coordinate-free topological nodes on ANY year's file -- it now
        filters 2020's own data instead of an inappropriate borrow.

  2035  its own everything, out of the delivered scenario zip.

  2050  its own network and line deck. Its station_links.csv and PNR.dbf are
        BYTE-IDENTICAL to 2035's, checked 2026-08-12, so the shared value is a
        fact about the delivery rather than a shortcut.

EXPECTED_ROUTES is the one hard external target per scenario: the LINE record
count plus one extra per ONEWAY=F record, since Cube treats the reverse
direction of a two-way line as a separate line. `SKIPBADLINES=Y` means Cube
drops a failed line silently, so nothing else in the delivery states this
number.
"""

import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
from ffb import write_ffb, Field  # noqa: E402

REPO = r"C:\projects\SACOG\converted_model"
CLIENT = r"C:\projects\SACOG\from_client"
WORK = r"C:\projects\SACOG\working"

# The estimated-parameter tier. Model-level, one copy, no scenario token in
# the path -- which is the whole point: a scenario overlay cannot repoint
# something that has no scenario in its path without editing `.parameters`,
# and that edit shows up in a diff. Args.ParametersFolder is the GISDK side
# of this same constant.
PARAMS_DIR = REPO + r"\parameters"

_S2020 = WORK + r"\SACSIM23.00.01.beta.02_2020\run_folder"
_S2035 = WORK + r"\SACSIM23.00.01.beta.02_2035\run_folder"
_S2050 = WORK + r"\SACSIM23.00.01.beta.02_2050\run_folder"

SCENARIOS = [
    {
        "name": "2020",
        "scen_dir": REPO + r"\scenarios\base_2020",
        "lin_deck": CLIENT + r"\SACSIM net\inputs\2020_tranline.lin",
        "transit_links": CLIENT + r"\SACSIM net\inputs\2020_transit_links.csv",
        # 2020's own file, received 2026-09-08. S-01 CLOSED; filtered at
        # build time the same way every scenario's station links are.
        "station_links": _S2020 + r"\2020_station_links.csv",
        "pnr_dbf": CLIENT + r"\SACSIM net\inputs\2020_PNR.dbf",
        "expected_routes": 356,       # 356 LINE records, 0 ONEWAY=F
    },
    {
        "name": "2035",
        "scen_dir": REPO + r"\scenarios\mtp_2035",
        "lin_deck": _S2035 + r"\2035_tranline.lin",
        "transit_links": _S2035 + r"\2035_transit_links.csv",
        "station_links": _S2035 + r"\2035_station_links.csv",
        "pnr_dbf": _S2035 + r"\2035_PNR.dbf",
        "expected_routes": 401,       # 376 LINE records + 25 ONEWAY=F
    },
    {
        "name": "2050",
        "scen_dir": REPO + r"\scenarios\mtp_2050",
        "lin_deck": _S2050 + r"\2050_tranline.lin",
        "transit_links": _S2050 + r"\2050_transit_links.csv",
        # byte-identical to 2035's, verified 2026-08-12
        "station_links": _S2050 + r"\2050_station_links.csv",
        "pnr_dbf": _S2050 + r"\2050_PNR.dbf",
        "expected_routes": 434,       # 399 LINE records + 35 ONEWAY=F
    },
]

BIN_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "scenarios.bin")


def get(name):
    """The one scenario whose name matches, or raise."""
    for s in SCENARIOS:
        if s["name"] == name:
            return s
    raise SystemExit("no scenario named %r; have %s"
                     % (name, [s["name"] for s in SCENARIOS]))


def selected(argv):
    """Scenarios named on the command line, or all of them."""
    names = [a for a in argv[1:] if not a.startswith("-")]
    return [get(n) for n in names] if names else list(SCENARIOS)


def write_bin(path=BIN_PATH):
    """Emit the table the GISDK macros read.

    Paths are wide on purpose. A truncated path fails as 'file not found' on
    a path that looks right in the report, which is a slow thing to notice.
    """
    W = 220
    fields = [
        Field("NAME", "C", 1, 8, descr="Scenario label"),
        Field("SCENDIR", "C", 9, W, descr="Scenario folder under scenarios\\"),
        Field("LINDECK", "C", 9 + W, W, descr="Cube .LIN transit line deck"),
        Field("TRANLINKS", "C", 9 + 2 * W, W, descr="transit_links.csv"),
        Field("STALINKS", "C", 9 + 3 * W, W, descr="station_links.csv"),
        Field("PNRDBF", "C", 9 + 4 * W, W, descr="PNR .dbf"),
        Field("EXPROUTES", "I", 9 + 5 * W, 4,
              descr="LINE records plus one per ONEWAY=F record"),
    ]
    rows = [{"NAME": s["name"], "SCENDIR": s["scen_dir"],
             "LINDECK": s["lin_deck"], "TRANLINKS": s["transit_links"],
             "STALINKS": s["station_links"], "PNRDBF": s["pnr_dbf"],
             "EXPROUTES": s["expected_routes"]} for s in SCENARIOS]
    write_ffb(path, fields, rows, description="")
    return path


def check():
    """Every declared input must exist. Cheap, and it turns a typo into one
    clear message instead of a failure three stages later."""
    missing = []
    for s in SCENARIOS:
        for key in ("lin_deck", "transit_links", "station_links", "pnr_dbf"):
            if not os.path.isfile(s[key]):
                missing.append("%s %s -> %s" % (s["name"], key, s[key]))
        if not os.path.isdir(s["scen_dir"]):
            missing.append("%s scen_dir -> %s" % (s["name"], s["scen_dir"]))
    return missing


if __name__ == "__main__":
    bad = check()
    for m in bad:
        print("MISSING  " + m)
    if bad:
        raise SystemExit("%d declared input(s) missing" % len(bad))
    p = write_bin()
    print("wrote %s" % p)
    for s in SCENARIOS:
        print("  %-5s %-46s target %d routes"
              % (s["name"], s["scen_dir"], s["expected_routes"]))
