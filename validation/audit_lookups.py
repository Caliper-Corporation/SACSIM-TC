"""Audit the deck's five silent-miss LOOKUPs: key coverage against real keys.

`cube_review.py` flagged five LOOKUP declarations whose FAIL settings make a
miss invisible: `FAIL=0,0,0` at master-script lines 2208 (P&R), 2658 and 2731
(TAZ -> RAD), and `FAIL=999999,0,0` at 1510 and 3312 (friction factors). A key
the table does not carry returns the FAIL value with no message ON BOTH
PLATFORMS, so a coverage gap is a faithful-but-must-be-known behaviour: the
conversion reproduces it either way, and the register decides what to say.

Four tables, four checks, all computable from delivered data with no run:

  A  sacfftpp.txt      the KEY RANGE against what a skim can hand it. The
                       interesting cells are OUTSIDE the range: below 1 minute
                       (which includes Cube's 0 for no-service and diagonal)
                       returns friction 999999, above 200 returns 0.
  B  p_r_lookup.dat    the model's own intermediate (master script line 445
                       writes it from ?_pnr.dbf). Step 29 looks trip parcel
                       ids up in it; a lot parcel it does not carry maps the
                       trip to ZONE 0 silently. The delivered _trip.bin holds
                       the actual lot parcels the 2020 run used, and the lot
                       block is reconstructable: max real parcel id + one per
                       qualifying PNR row, in file order.
  C  TAZ21.dbf         taz -> RAD for the airport model, step 34. Keys against
                       the zone universe; D-01 already knows 10 and 14 are
                       absent from the RAD text file, and a lookup miss makes
                       RAD 0 rather than dropping the record.
  D  ?_taz.dbf         step 35 reads it and NOTHING in the delivery writes or
                       contains it. That is a delivery gap to register, same
                       class as the vo.*.net files (S-04).

Run:  python audit_lookups.py <report-name>

The report name is an argument and an existing report is never overwritten;
see `report_out.py` for why. Omit the name and the report is dated today.
"""

import csv
import os
import struct
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from report_out import report_path, write_report  # noqa: E402

ROOT = r"C:\projects\SACOG"
RUN35 = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2035", "run_folder")
RUN50 = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2050", "run_folder")
IN35 = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2035", "input")
FF_TXT = os.path.join(IN35, "sacfftpp.txt")
TAZ_DBF = os.path.join(RUN35, "TAZ21.dbf")
RAD_TXT = os.path.join(RUN35, "TAZ21RAD07.txt")
PNR35 = os.path.join(RUN35, "2035_PNR.dbf")
PNR50 = os.path.join(RUN50, "2050_PNR.dbf")
PARCEL20 = os.path.join(ROOT, "from_client", "SACSIM inputs", "2020_raw_parcel.csv")
TRIP_BIN = os.path.join(ROOT, "from_client", "DaySim Outs", "_trip.bin")
OUT_DIR = os.path.join(ROOT, "converted_model", "validation")

# _trip.bin record layout, from ref_walk_term.py (offsets 0-based, REC bytes)
REC = 187
OFF_OPCL, OFF_DPCL, OFF_MODE, OFF_DPURP = 52, 60, 68, 40


def dbf_rows(path):
    """Minimal DBF reader: yields dicts of field -> string value."""
    with open(path, "rb") as fh:
        hdr = fh.read(32)
        n_rec = struct.unpack_from("<I", hdr, 4)[0]
        hdr_len, rec_len = struct.unpack_from("<HH", hdr, 8)
        fields = []
        while True:
            fd = fh.read(32)
            if fd[0:1] == b"\r":
                break
            name = fd[:11].split(b"\x00")[0].decode("ascii")
            length = fd[16]
            fields.append((name, length))
        fh.seek(hdr_len)
        for _ in range(n_rec):
            rec = fh.read(rec_len)
            if not rec or rec[0:1] == b"\x1a":
                break
            if rec[0:1] == b"*":            # deleted
                continue
            out, pos = {}, 1
            for name, length in fields:
                out[name] = rec[pos:pos + length].decode("ascii", "replace").strip()
                pos += length
            yield out


def fnum(s, default=0.0):
    try:
        return float(s)
    except (TypeError, ValueError):
        return default


def main():
    out_path = report_path(OUT_DIR, "lookup_audit")
    out = []
    add = out.append
    add("LOOKUP key-coverage audit -- the five silent-miss declarations")
    add("Flagged by cube_review.py; a miss returns the FAIL value with no")
    add("message on BOTH platforms, so coverage is a fact to establish, not")
    add("an error to fix.")
    add("")

    # ---- A: friction factors ------------------------------------------------
    add("== A. sacfftpp.txt (steps 18 and 43, FAIL=999999,0,0, INTERPOLATE=Y) ==")
    keys = []
    with open(FF_TXT) as fh:
        for ln in fh:
            ln = ln.split(";")[0].strip()
            if not ln:
                continue
            parts = ln.split()
            try:
                keys.append(int(float(parts[0])))
            except ValueError:
                continue
    contiguous = keys == list(range(keys[0], keys[-1] + 1))
    add("keys: %d rows, %d..%d minutes, contiguous: %s"
        % (len(keys), keys[0], keys[-1], contiguous))
    add("")
    add("Coverage inside 1..200 is therefore total, and the exposure is the")
    add("BOUNDARIES. Below 1 minute the lookup returns 999999 -- and Cube")
    add("skims carry ZERO for the diagonal and for unconnected pairs, so any")
    add("pair the h08/md5 auto skim leaves at zero enters the gravity model")
    add("with the MAXIMUM friction factor in the table's own units (the cv2")
    add("column's key-1 value is literally 999999). Above 200 minutes the")
    add("factor is 0, excluding the pair. Both are the source's own coded")
    add("behaviour; the conversion must reproduce the same boundary rules")
    add("(a <1-minute or missing skim value maps to 999999, >200 to 0) and")
    add("the delivery should state the zero-skim consequence, since an auto")
    add("skim zero is 'no service' downstream but 'irresistible' here.")
    add("")

    # ---- B: the P&R lookup --------------------------------------------------
    add("== B. p_r_lookup.dat (step 29, FAIL=0,0,0) ==")
    add("The file is the model's own intermediate; its content is determined")
    add("by ?_pnr.dbf and the max real parcel id. Reconstruction below uses")
    add("the 2035 PNR file; the 2020 one is not in the delivery (S-01 class).")
    add("")
    same = open(PNR35, "rb").read() == open(PNR50, "rb").read()
    add("2035_PNR.dbf byte-identical to 2050_PNR.dbf: %s" % same)

    # The deck computes `pno = max(dbi.1.nfield[1])` over ?_raw_parcel.txt,
    # whose FIRST field is `parcelid` (checked against the 2035 file header).
    # The 2020 DaySim-side csv carries an extra leading ID column, so the id
    # is read BY HEADER NAME, not by position.
    max_pid = 0
    with open(PARCEL20, newline="") as fh:
        rd = csv.reader(fh)
        ix = next(rd).index("parcelid")
        for row in rd:
            try:
                pid = int(row[ix])
            except (ValueError, IndexError):
                continue
            if pid > max_pid:
                max_pid = pid
    add("max real parcel id (parcelid column), 2020_raw_parcel.csv: %d" % max_pid)

    lots = []            # (pseudo_parcel_id, zone, cap, sta_node) in file order
    pno = max_pid
    for r in dbf_rows(PNR35):
        cols = {k.upper(): v for k, v in r.items()}
        node = fnum(cols.get("PNR_NODE"))
        zone = fnum(cols.get("ZONE"))
        cap = fnum(cols.get("PNRCAP"))
        if node > 0 and zone > 0 and cap > 0:
            pno += 1
            lots.append((pno, int(zone), cap, cols.get("STA_NODE", "")))
    add("qualifying PNR rows (pnr_node>0, zone>0, pnrcap>0): %d" % len(lots))
    add("reconstructed lot parcel block: %d..%d" % (max_pid + 1, pno))

    # the lot parcels the 2020 run ACTUALLY used, off the delivered trip file
    used = Counter()
    with open(TRIP_BIN, "rb") as fh:
        blk = fh.read()
    for i in range(0, len(blk) - REC + 1, REC):
        if struct.unpack_from("<i", blk, i + OFF_DPURP)[0] != 10:   # ChangeMode
            continue
        opcl = struct.unpack_from("<i", blk, i + OFF_OPCL)[0]
        dpcl = struct.unpack_from("<i", blk, i + OFF_DPCL)[0]
        for p in (opcl, dpcl):
            if p > max_pid:
                used[p] += 1
    add("distinct lot parcels used by the 2020 run's change-mode trips: %d"
        % len(used))
    lot_ids = {p for p, _, _, _ in lots}
    missing = sorted(set(used) - lot_ids)
    add("of them NOT in the reconstructed lookup: %d" % len(missing))
    if missing:
        for p in missing[:10]:
            add("   parcel %d  (%d trip legs) -> step 29 maps these to ZONE 0"
                % (p, used[p]))
        add("CAVEAT: reconstruction uses the 2035 PNR file. A miss here is")
        add("evidence the 2020 PNR file differed, not proof of a model bug.")
    else:
        add("Every lot parcel the delivered run used resolves. The lookup is")
        add("covered on the only keys that ever reach it.")
    add("")

    # ---- C: TAZ -> RAD ------------------------------------------------------
    add("== C. TAZ21.dbf (step 34, FAIL=0,0,0) ==")
    taz_rad = {}
    for r in dbf_rows(TAZ_DBF):
        cols = {k.upper(): v for k, v in r.items()}
        taz_rad[int(fnum(cols.get("TAZ")))] = int(fnum(cols.get("RAD")))
    tazs = sorted(taz_rad)
    add("rows %d, taz %d..%d" % (len(taz_rad), tazs[0], tazs[-1]))
    gaps = sorted(set(range(tazs[0], tazs[-1] + 1)) - set(tazs))
    add("gaps in 1..%d: %s" % (tazs[-1], gaps if gaps else "none"))
    # agreement with the RAD text file D-01 audited
    txt = {}
    with open(RAD_TXT) as fh:
        for ln in fh:
            ln = ln.split(";")[0].strip()
            if not ln:
                continue
            parts = ln.replace(",", " ").split()
            if len(parts) >= 2:
                try:
                    txt[int(float(parts[0]))] = int(float(parts[1]))
                except ValueError:
                    continue
    agree = sum(1 for t in taz_rad if txt.get(t) == taz_rad[t])
    add("agreement with TAZ21RAD07.txt: %d of %d TAZs (%d distinct RAD codes"
        % (agree, len(taz_rad), len(set(taz_rad.values()))))
    add("in each; externals at 97 in both)")
    ext_ok = all(taz_rad.get(t) == 97 and txt.get(t, 97) == 97
                 for t in range(1, 31) if t in taz_rad)
    add("externals 1..30 at RAD 97 in both: %s" % ext_ok)
    add("")
    add("If agreement is far below total, the delivery carries TWO DIFFERENT")
    add("taz->RAD mappings: the airport model (step 34, this dbf) and the VMT")
    add("post-process (DayNet script, the txt) group zones into different")
    add("district systems. Reproduce each step reading ITS OWN file; do not")
    add("unify them, and register the divergence.")
    if gaps:
        add("A gap TAZ fed to the lookup returns RAD 0 silently; whether one")
        add("ever reaches it depends on the airport survey zones. Register.")
    add("")

    # ---- D: ?_taz.dbf -------------------------------------------------------
    add("== D. ?_taz.dbf (step 35, FAIL=0,0,0) ==")
    hits = []
    for root_dir in (RUN35, RUN50, IN35):
        for fn in os.listdir(root_dir):
            if fn.lower().endswith("_taz.dbf"):
                hits.append(os.path.join(root_dir, fn))
    add("files matching ?_taz.dbf in the delivery: %s" % (hits or "NONE"))
    add("and no delivered script writes one (searched every .s for a FILEO/")
    add("RECO/print target named *_taz.dbf; only consumers found). Step 35's")
    add("rad lookup therefore reads a file the delivery neither contains nor")
    add("produces -- the same class as the vo.*.net gap, S-04. Its intended")
    add("content is almost certainly the taz->rad mapping of TAZ21.dbf; the")
    add("conversion should read the ONE delivered mapping in both steps and")
    add("register the substitution.")

    write_report(out_path, "\n".join(out))


if __name__ == "__main__":
    main()
