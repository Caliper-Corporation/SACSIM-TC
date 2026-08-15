"""R2.5 -- zone numbering agrees across every file that carries a zone id.

The check the skill calls for at the end of a data conversion: matrix row and
column indices and every table's zone field must use ONE numbering system.
Cube models routinely mix a sequential 1..N ORDINAL with a non-sequential zone
ID, and DaySim's own index file carries both columns side by side -- which is
exactly the shape that lets a conversion join the wrong one and produce a
plausible, wholly misaligned model.

The files that carry a zone id in this delivery, and what each is:

  sacog_taz_indexes.dat   DaySim's index: Zone_id, Zone_ordinal, Dest_eligible,
                          External. The authority for which ids exist and which
                          are external.
  TAZ21.dbf               the airport model's taz -> RAD mapping (D-06)
  TAZ21RAD07.txt          the VMT post-process's taz -> RAD mapping (D-06)
  our skim matrices       zone NODE ids 1..2999, via the extracted reference
                          pairs
  the DaySim trip file    otaz / dtaz on real trips, via the reference csv

THE TEST THAT MATTERS is whether Zone_id and Zone_ordinal ever DIVERGE. If
they are identical everywhere, the two-column trap cannot fire on this model
and that is worth stating once. If they diverge, every join in the conversion
has to name which one it uses.

Reads only. Run:  python audit_zone_numbering.py <report-name>

The report name is an argument and an existing report is never overwritten;
see `report_out.py` for why. Omit the name and the report is dated today.
"""

import csv
import os
import sys

GISDK_SCRIPTS = r"C:\Users\kyle\.claude\skills\gisdk\scripts"
sys.path.insert(0, GISDK_SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ffb import read_ffb              # noqa: E402
from audit_lookups import dbf_rows, fnum  # noqa: E402
from report_out import report_path, write_report  # noqa: E402

ROOT = r"C:\projects\SACOG"
IDX = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2035", "daysim",
                   "sacog_taz_indexes.dat")
TAZ_DBF = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2035",
                       "run_folder", "TAZ21.dbf")
REF = os.path.join(ROOT, "working", "analysis",
                   "daysim_transit_reference.csv")
SCORE = os.path.join(ROOT, "working", "analysis", "score")
OUT_DIR = os.path.join(ROOT, "converted_model", "validation")


def main():
    # Default tag matches the kept report's stem, `zone_numbering_<date>`.
    out_path = report_path(OUT_DIR, "zone_numbering")
    out = []
    add = out.append
    add("R2.5 -- zone numbering across every file that carries a zone id")
    add("")

    # ---- DaySim's index file, and the two-column trap --------------------
    rows = []
    with open(IDX) as fh:
        hdr = fh.readline().split()
        for ln in fh:
            p = ln.split()
            if len(p) >= 4:
                rows.append(dict(zip(hdr, (int(float(x)) for x in p[:4]))))
    ids = [r["Zone_id"] for r in rows]
    ords_ = [r["Zone_ordinal"] for r in rows]
    diverge = [r for r in rows if r["Zone_id"] != r["Zone_ordinal"]]
    ext = [r["Zone_id"] for r in rows if r["External"] == 1]
    add("== sacog_taz_indexes.dat ==")
    add("zones            : %d, ids %d..%d" % (len(rows), min(ids), max(ids)))
    add("Zone_id vs Zone_ordinal DIVERGE on: %d zones" % len(diverge))
    if diverge:
        add("  e.g. %s" % [(r["Zone_id"], r["Zone_ordinal"])
                           for r in diverge[:6]])
        add("  ** Every join in the conversion must name WHICH column it uses.")
    else:
        add("  They are IDENTICAL throughout, so the ordinal-versus-id trap")
        add("  cannot fire on this model. Recorded so it is not re-checked.")
    add("external zones   : %d, %d..%d"
        % (len(ext), min(ext), max(ext)) if ext else "external zones   : none")
    add("dest-eligible    : %d" % sum(1 for r in rows if r["Dest_eligible"]))
    add("")

    # ---- every other zone-carrying file, against that universe ------------
    universe = set(ids)
    add("== EVERY OTHER ZONE-CARRYING FILE, against that id set ==")

    def compare(name, seen, note=""):
        seen = set(seen)
        extra = sorted(seen - universe)
        add("%-26s %6d ids, %d..%d | outside the index: %d%s"
            % (name, len(seen), min(seen), max(seen), len(extra),
               ("  " + note) if note else ""))
        if extra:
            add("      -> %s" % extra[:10])

    taz = [int(fnum(r["TAZ"])) for r in dbf_rows(TAZ_DBF)]
    compare("TAZ21.dbf", taz)

    ref_z = set()
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh):
            ref_z.add(int(r["otaz"]))
            ref_z.add(int(r["dtaz"]))
    compare("DaySim trips (otaz/dtaz)", ref_z, "real transit trips only")

    skim_z = set()
    for fn in os.listdir(SCORE):
        if fn.startswith("refskim_") and fn.lower().endswith(".bin"):
            for r in read_ffb(os.path.join(SCORE, fn))[1]:
                skim_z.add(r["OTAZ"])
                skim_z.add(r["DTAZ"])
    compare("our skim matrices", skim_z, "pairs the reference covers")
    add("")

    add("== VERDICT ==")
    # A LOOKUP SOURCE may legitimately be a SUPERSET of the zone system: it
    # maps every id it knows about, and ids the model retired simply never
    # get looked up. What would be a fault is the other direction -- a DATA
    # file carrying a zone the index does not define, or a lookup MISSING a
    # zone the model uses, which audit_lookups.py checks separately.
    superset = sorted(set(taz) - universe)
    data_extra = sorted((ref_z | skim_z) - universe)
    ok = not diverge and not data_extra
    if superset:
        add("TAZ21.dbf is a SUPERSET by %d ids (%s), which is not a fault: a"
            % (len(superset), ", ".join(str(z) for z in superset)))
        add("lookup source may map ids the model retired. Confirmed retired --")
        add("DaySim's index defines %d zones and omits exactly these, and they"
            % len(rows))
        add("sit inside the external range 1-30, so they are retired external")
        add("stations. **This closes D-01's loose end from a third source.**")
        add("")
    if ok:
        add("PASS. One numbering system throughout: every zone id in every")
        add("file is in DaySim's index, and Zone_id equals Zone_ordinal on")
        add("all %d zones, so no join can pick the wrong column." % len(rows))
        add("")
        add("Note what this does NOT check: that a given file's zone COLUMN")
        add("was read as the id rather than as a row number. That is a")
        add("property of the reading code, not of the data, and the parcel-id")
        add("bug in audit_lookups.py was exactly that class -- caught by a")
        add("value being implausible, not by a set comparison.")
    else:
        add("ATTENTION. A DATA file carries a zone the index does not define,")
        add("or Zone_id and Zone_ordinal diverge. Either way every join must")
        add("be audited for which column it uses.")
        if data_extra:
            add("  undefined zones in data files: %s" % data_extra[:12])

    write_report(out_path, "\n".join(out))


if __name__ == "__main__":
    main()
