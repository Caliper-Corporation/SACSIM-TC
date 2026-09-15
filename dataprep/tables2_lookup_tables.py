"""Convert the headerless Cube LOOKUP files of steps 1 and 8 into named tables.

    python tables2_lookup_tables.py [scenario ...] [--dry-run]

    tolls.csv         -> tolls.bin          (23 columns, key = TOLLSEG*100 + period)
    transit_lanes.csv -> transit_lanes.bin  (5 columns, key = BUSLANE*100 + period)
    RAD_UserFee.csv   -> RAD_UserFee.bin    (4 columns, key = the link's RAD)

WHY A CONVERSION STEP AND NOT A DIRECT READ
-------------------------------------------
Both files are Cube `LOOKUP` inputs: headerless CSV, addressed by COLUMN
NUMBER inside the deck (`tolls(4, _fac_index)` is column 6). TransCAD reads a
CSV by field NAME, and a headerless CSV has none -- so a step macro reading
`tolls.csv` directly would either consume the first data row as a header or
address columns by whatever names the CSV driver invents. Neither is
something the converted step should depend on.

Data conversion is a separate job from code conversion, so the column names
are established HERE, once, and `Initialization.rsc` reads them. The names
come from the deck's own comments beside each `lookup[n]=1, result=c` line
(lines 225-251 and 321-327 of the master script), not from guesswork.

WHAT THE CONVERTED STEP STILL HAS TO IMPLEMENT ITSELF
-----------------------------------------------------
The table is only half of a Cube `LOOKUP`. The other half is what happens on
a MISS, and neither declaration codes `FAIL=`, so Cube's defaults apply:

    key below the lowest key   -> CLAMP to the lowest row (NOT zero)
    key above the highest key  -> CLAMP to the highest row (NOT zero)
    key in range, not present  -> 0   (FAIL[3] default)

Measured on the delivered data, no branch of that can fire in step 1: all
711 keys `TOLLSEG*100 + p` for the 79 TOLLIDs and 79 GPIDs coded on the 2035
and 2050 networks are present, and both guarded branches (`TOLLID > 0`,
`GPID > 0`) put the key inside the coded range. The rules are still stated
in `Initialization.rsc` so the next network to arrive fails loudly rather
than silently clamping.

**`RAD_UserFee.csv` is the one where the clamp DOES fire.** Its keys run
1..99 with 25 gaps, no network link lands in a gap, and **219 links per
scenario carry `RAD = 0`**, below the lowest key. Cube therefore hands them
RAD 1's row -- a fee factor of 2.0, where the deck's own comment says the
factor defaults to 1. That is reproduced, not fixed: D-09.

CLOSED 2026-09-15: SACOG delivered 2020's own `tolls.csv` 2026-09-08 (S-21).
The paragraph below is kept as the record of the gap while it stood.

2020 HAD NO tolls.csv OF ITS OWN, from 2026-08-24 to 2026-09-08. It was
absent from `from_client` entirely, which was a delivery gap and not a
staging bug, and **it did not mean 2020 was unpriced**: all three delivered
networks code the SAME 79 toll segments on the SAME 598 links, so 2020 was
fully tolled infrastructure shipped without rates. An earlier version of
this note read the absence as "no priced facilities, which is what a 2020
base year should be". That was wrong and the network says so.

**From 2026-08-24 to 2026-09-15 the scenario borrowed 2035's `tolls.csv`**
by owner decision -- S-21, the same class of substitution as the station
links (S-01), because it priced infrastructure that was present rather than
inventing demand. It now converts 2020's own delivered rates instead. This
script converts whatever is staged and still skips what is not there.
"""

import csv
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scenarios import selected  # noqa: E402

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
from ffb import write_ffb, Field  # noqa: E402

# (name, type, decimals, description). Column order IS the CSV column order,
# and the description records the Cube lookup function that reads it.
TOLLS_COLUMNS = [
    ("IDX", "I", 0, "key: TOLLSEG*100 + period 1-9"),
    ("TOLLSEG", "I", 0, "toll segment id (matches TOLLID / GPID on the link)"),
    ("PERIOD", "I", 0, "period 1-9, tolls(1,)"),
    ("FACTYPE", "I", 0, "toll facility type, tolls(2,)"),
    ("ADJUST", "I", 0, "adjust flag, tolls(3,)"),
    ("TOLL_DA", "R", 4, "drive-alone toll for the whole segment, tolls(4,)"),
    ("TOLL_S2", "R", 4, "shared-ride-2 toll, tolls(5,)"),
    ("TOLL_S3", "R", 4, "shared-ride-3 toll, tolls(6,) -- ZERO on every row"),
    ("TOLL_CV", "R", 4, "commercial-vehicle toll, tolls(7,)"),
    ("MINTOLL_DA", "R", 4, "toll optimization floor, tolls(8,)"),
    ("MINTOLL_S2", "R", 4, "tolls(9,)"),
    ("MINTOLL_S3", "R", 4, "tolls(10,) -- ZERO on every row"),
    ("MINTOLL_CV", "R", 4, "tolls(11,)"),
    ("MAXTOLL_DA", "R", 4, "toll optimization ceiling, tolls(12,)"),
    ("MAXTOLL_S2", "R", 4, "tolls(13,)"),
    ("MAXTOLL_S3", "R", 4, "tolls(14,) -- ZERO on every row"),
    ("MAXTOLL_CV", "R", 4, "tolls(15,)"),
    ("R_AM", "I", 0, "reversible lane on/off, tolls(16,) -- ZERO on every row"),
    ("R_PM", "I", 0, "tolls(17,) -- ZERO on every row"),
    ("S_AM", "I", 0, "tolls(18,) -- ZERO on every row"),
    ("S_PM", "I", 0, "tolls(19,) -- ZERO on every row"),
    ("A_AM", "I", 0, "auxiliary lane on/off, tolls(20,) -- CODED, 0 or 1"),
    ("A_PM", "I", 0, "tolls(21,) -- CODED, 0 or 1"),
]

RAD_FEE_COLUMNS = [
    ("RAD", "I", 0, "key: the link's RAD district id"),
    ("FEE_FACTOR", "R", 6, "user-fee multiplier, RAD_UserFee(1,). Deck comment says default 1"),
    ("PEAK_ADJ", "R", 6, "peak per-mile adjustment, RAD_UserFee(2,)"),
    ("OFFPEAK_ADJ", "R", 6, "off-peak per-mile adjustment, RAD_UserFee(3,)"),
]

LANES_COLUMNS = [
    ("IDX", "I", 0, "key: BUSLANE*100 + period 1-9"),
    ("FACTYPE", "I", 0, "bus-lane facility type, transit_lanes(1,)"),
    ("PERIOD", "I", 0, "period 1-9, transit_lanes(2,)"),
    ("TRN_LANES", "I", 0, "transit-only lanes in the period, transit_lanes(3,)"),
    ("GP_TAKEN", "I", 0, "general-purpose lanes given up, transit_lanes(4,)"),
]

WIDTH = {"I": 4, "R": 8}


def build_fields(columns):
    fields, start = [], 1
    for name, typ, dec, descr in columns:
        w = WIDTH[typ]
        fields.append(Field(name, typ, start, w, decimals=dec, descr=descr))
        start = start + w
    return fields


def convert(src, dst, columns, dry_run):
    """Read a headerless Cube LOOKUP csv and write the named FFB table."""
    if not os.path.exists(src):
        print("    SKIP  %s -- not in this scenario" % os.path.basename(src))
        return 0

    rows = []
    with open(src, newline="") as fh:
        for lineno, raw in enumerate(csv.reader(fh), start=1):
            if not raw or not raw[0].strip():
                continue
            if len(raw) != len(columns):
                raise ValueError(
                    "%s line %d has %d columns, expected %d. The column map in "
                    "this script is derived from the deck and a width change "
                    "means the deck changed too."
                    % (src, lineno, len(raw), len(columns))
                )
            row = {}
            for (name, typ, _dec, _d), text in zip(columns, raw):
                text = text.strip()
                row[name] = (int(float(text)) if typ == "I" else float(text)) if text else None
            rows.append(row)

    key_field = columns[0][0]
    keys = [r[key_field] for r in rows]
    if len(set(keys)) != len(keys):
        raise ValueError("%s has duplicate keys; a Cube LOOKUP takes the FIRST" % src)

    if dry_run:
        print("    would write %s (%d rows)" % (os.path.basename(dst), len(rows)))
        return len(rows)

    write_ffb(dst, build_fields(columns), rows,
              description="Converted from " + os.path.basename(src))
    print("    %-20s %4d rows  keys %d..%d"
          % (os.path.basename(dst), len(rows), min(keys), max(keys)))
    return len(rows)


def main(argv):
    dry_run = "--dry-run" in argv
    for scen in selected(argv):
        tables = os.path.join(scen["scen_dir"], "input", "tables")
        print("%s  %s" % (scen["name"], tables))
        convert(os.path.join(tables, "tolls.csv"),
                os.path.join(tables, "tolls.bin"), TOLLS_COLUMNS, dry_run)
        convert(os.path.join(tables, "transit_lanes.csv"),
                os.path.join(tables, "transit_lanes.bin"), LANES_COLUMNS, dry_run)
        convert(os.path.join(tables, "RAD_UserFee.csv"),
                os.path.join(tables, "RAD_UserFee.bin"), RAD_FEE_COLUMNS, dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
