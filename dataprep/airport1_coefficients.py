"""Lift the airport mode-choice coefficient table out of the Cube deck.

    python airport1_coefficients.py [--dry-run]

Writes ONE file, into the estimated-parameter tier. It takes no
scenario argument any more: estimated mode-choice coefficients are
a property of the model, not of a scenario.

    RUN_sacsim23_*.s step 37, LOOKUP name=coef  ->  airport_mc_coef.bin

WHY THIS IS A CONVERSION STEP AND NOT A TABLE OF TYPED NUMBERS
--------------------------------------------------------------
Cube step 37 codes its mode-choice coefficients as thirty quoted string
literals inside a `LOOKUP`, 30 rows by 4 market segments. That is 120
calibrated numbers, and it is the largest single block of them in the
conversion. Retyping the block is not an option: a digit changed by hand is
indistinguishable from a modelling decision, and nothing downstream would flag
it. So the numbers are PARSED out of the deck, once, into a named table, and
`AirportModel.rsc` reads that table.

The block is addressed BY ROW NUMBER in the source (`coef(seg, 19)` is row 19
of the segment's column), so the table keeps the row number as its key and the
converted code addresses it the same way. The trailing comment beside each row
is carried into a LABEL column: it is the only statement anywhere of what each
row means, and it costs four hundred bytes to keep.

THE FOUR SEGMENTS
-----------------
Row 1 of the block is a self-index (`1 2 3 4`) rather than a coefficient, and
the deck's own column header names them:

    1  resident / business      2  resident / leisure
    3  visitor  / business      4  visitor  / leisure

`zi.1.seg[j]` on the airport survey selects the column per survey record.

BOTH DELIVERED DECKS ARE CHECKED AGAINST EACH OTHER
----------------------------------------------------
The 2035 and 2050 master scripts differ by exactly one line
(`auto_cost_per_mile`), so their coefficient blocks must be identical. This
script parses BOTH and refuses to write anything if they disagree -- a
difference would mean the one-line claim is wrong, which is worth a hard stop
rather than a silent per-scenario table.

2020 HAS NO DECK. The delivery carries no 2020 master script at all, so the
2020 scenario gets the same table as the other two. That is not a substitution:
the coefficients are model-wide, not scenario data, and there is no 2020
variant anywhere to prefer.
"""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scenarios import PARAMS_DIR  # noqa: E402

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
from ffb import write_ffb, Field  # noqa: E402

CUBE_SCRIPTS = r"C:\Users\kyle\.claude\skills\cube-to-transcad\scripts"
sys.path.insert(0, CUBE_SCRIPTS)
from cube_parse import strip_inline_comment  # noqa: E402

WORK = r"C:\projects\SACOG\working"

DECKS = [
    ("2035", WORK + r"\SACSIM23.00.01.beta.02_2035\run_folder"
                    r"\RUN_sacsim23_2035_AO181_pricing.s"),
    ("2050", WORK + r"\SACSIM23.00.01.beta.02_2050\run_folder"
                    r"\RUN_sacsim23_2050_AO186_pricing.s"),
]

EXPECTED_ROWS = 30
SEGMENTS = 4

COLUMNS = [
    ("IDX", "I", 0, "row number; the deck addresses it as coef(seg, IDX)"),
    ("RESBUS", "R", 6, "segment 1, resident / business"),
    ("RESLEIS", "R", 6, "segment 2, resident / leisure"),
    ("VISBUS", "R", 6, "segment 3, visitor / business"),
    ("VISLEIS", "R", 6, "segment 4, visitor / leisure"),
]
LABEL_WIDTH = 48

# The quoted data rows of the block: a single-quoted literal holding
# whitespace-separated numbers, optionally followed by a `;` comment.
ROW_RE = re.compile(r"'\s*([-\d.\s]+?)\s*'")
COMMENT_RE = re.compile(r";\s*(.*?)\s*$")


def find_block(lines):
    """Return the source line indexes spanning the `name=coef` LOOKUP rows.

    The block is located from its `name=coef` declaration and then read
    downward for as long as lines carry quoted data rows. Comments are stripped
    before the search so a superseded block left commented out above the live
    one cannot win -- the failure `cube_parse.lookup_rows` documents, and the
    reason this walks the deck rather than pattern-matching a `R=` anywhere.
    """
    start = None
    for i, raw in enumerate(lines):
        live = strip_inline_comment(raw)
        if re.search(r"\bname\s*=\s*coef\b", live, re.I):
            start = i
            break
    if start is None:
        raise SystemExit("no `name=coef` LOOKUP found in the deck")

    first = None
    last = None
    for i in range(start, min(start + 80, len(lines))):
        live = strip_inline_comment(lines[i])
        if ROW_RE.search(live):
            if first is None:
                first = i
            last = i
        elif first is not None:
            break
    if first is None:
        raise SystemExit("the `name=coef` LOOKUP carries no quoted data rows")
    return first, last


def parse(path):
    """Return (rows, labels) for one deck.

    `rows` is a list of EXPECTED_ROWS lists of SEGMENTS+1 floats, the first
    being the row index. `labels` is the deck's own trailing comment per row.
    """
    with open(path, "r", errors="replace") as fh:
        lines = fh.read().splitlines()

    first, last = find_block(lines)

    rows = []
    labels = []
    for i in range(first, last + 1):
        raw = lines[i]
        live = strip_inline_comment(raw)
        m = ROW_RE.search(live)
        if not m:
            continue
        cells = m.group(1).split()
        if len(cells) != SEGMENTS + 1:
            raise SystemExit(
                "%s line %d: the coefficient row has %d cells, expected %d.\n"
                "    %s" % (path, i + 1, len(cells), SEGMENTS + 1, raw.strip()))
        rows.append([float(c) for c in cells])
        cm = COMMENT_RE.search(raw)
        labels.append(cm.group(1) if cm else "")

    if len(rows) != EXPECTED_ROWS:
        raise SystemExit(
            "%s: parsed %d coefficient rows, expected %d. The deck changed, "
            "and the converted mode choice addresses these BY ROW NUMBER."
            % (path, len(rows), EXPECTED_ROWS))

    for n, row in enumerate(rows, start=1):
        if int(row[0]) != n:
            raise SystemExit(
                "%s: row %d carries index %g. The block must be a dense 1..%d "
                "sequence, because `coef(seg, n)` is a row NUMBER."
                % (path, n, row[0], EXPECTED_ROWS))

    return rows, labels


def build_fields():
    fields, start = [], 1
    widths = {"I": 4, "R": 8}
    for name, typ, dec, descr in COLUMNS:
        w = widths[typ]
        fields.append(Field(name, typ, start, w, decimals=dec, descr=descr))
        start += w
    fields.append(Field("LABEL", "C", start, LABEL_WIDTH,
                        descr="the deck's own comment beside the row"))
    return fields


def main(argv):
    dry = "--dry-run" in argv

    parsed = {}
    for name, path in DECKS:
        if not os.path.isfile(path):
            raise SystemExit("deck not found: %s" % path)
        parsed[name] = parse(path)
        print("  parsed %s: %d rows x %d segments"
              % (name, EXPECTED_ROWS, SEGMENTS))

    ref_name, (ref_rows, ref_labels) = list(parsed.items())[0]
    for name, (rows, _labels) in parsed.items():
        if rows != ref_rows:
            for n, (a, b) in enumerate(zip(ref_rows, rows), start=1):
                if a != b:
                    print("    row %d: %s has %s, %s has %s"
                          % (n, ref_name, a, name, b))
            raise SystemExit(
                "the delivered decks disagree on the airport coefficients. "
                "The conversion rests on the two scripts differing by exactly "
                "one line; settle this before writing a table.")
    print("  the %s decks agree, row for row" % "/".join(parsed))

    rows = []
    for row, label in zip(ref_rows, ref_labels):
        rows.append({
            "IDX": int(row[0]),
            "RESBUS": row[1],
            "RESLEIS": row[2],
            "VISBUS": row[3],
            "VISLEIS": row[4],
            "LABEL": label[:LABEL_WIDTH],
        })

    fields = build_fields()

    # ONE copy, in the estimated-parameter tier. These are estimated
    # mode-choice coefficients: a scenario is not entitled to a different
    # set, and two scenarios holding different ones would not be comparable.
    # Before 2026-08-26 this wrote a copy into each scenario's input	ables\.
    out_dir = PARAMS_DIR
    out = os.path.join(out_dir, "airport_mc_coef.bin")
    if dry:
        print("    DRY   %s" % out)
        return 0
    if not os.path.isdir(out_dir):
        os.makedirs(out_dir)
    write_ffb(out, fields, rows,
              description="Airport mode-choice coefficients, Cube step 37")
    print("    wrote %s" % out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
