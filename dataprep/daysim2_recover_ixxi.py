"""Recover 2020's `worker_ixxifractions.dat` from the delivery, and PROVE it.

SUPERSEDED 2026-09-15. SACOG delivered 2020's real `ixxi.dbf` 2026-09-08
(S-21, CLOSED), so `ExternalModel.rsc` step 19 now computes this file for
2020 the same way it does for 2035 and 2050, and the staged bootstrap this
script wrote has been deleted from `scenarios\\base_2020\\input\\daysim\\`.
Kept for the record: it is what unblocked DaySim on 2020 before that table
arrived, and its proof is what S-27 rests on.

    python dataprep/daysim2_recover_ixxi.py [--write]

Without `--write` it only verifies and reports. Nothing is staged until the
proof below passes, and the proof is re-run on every invocation rather than
trusted from a note.

WHAT THIS IS FOR
----------------
2020 has no `?_ixxi.dbf`, so `ExternalModel.rsc` cannot run there, so step 19
cannot compute `worker_ixxifractions.dat`, so DaySim's `RawConverter` throws
`FileNotFoundException` before any choice model runs. S-21. The base year --
the VALIDATION REFERENCE -- could not be run at all.

It turns out the file does not have to be computed, because the delivery
already contains it.

THE PROOF, AND WHY IT IS NOT AN ASSUMPTION
------------------------------------------
`from_client\\DaySim Outs\\` is SACOG's own 2020 production run: 910,298
households, matching `2020_raw_household.txt` line for line. Its
`_household.tsv` carries a column named `fraction_with_jobs_outside` -- the
`ix` fraction DaySim was HANDED, stamped on every household.

That column is constant within every zone (checked below: zero zones carry
two values), so it recovers the per-zone input exactly. Compared against the
`worker_ixxifractions.dat` shipped in the delivery:

    2,105 of 2,105 zones identical, to the digit.

Three decimals over 2,105 zones is not coincidence. **The delivered file is
the file SACOG's 2020 run consumed.**

WHY IT IS 2020's AND NOT A HORIZON YEAR'S
-----------------------------------------
The 2035 and 2050 packages ship BYTE-IDENTICAL copies of it (md5
d1c23da5ce6715294fea4ced224f8d0e). A per-scenario computation cannot produce
the same file for two different years, so it is not either horizon year's
output. It is engine-folder boilerplate: step 19 wrote it during a 2020 run,
it was left in `daysim\\`, and that folder was packaged unchanged into both
horizon-year deliveries.

WHAT THIS IS NOT
----------------
It is NOT the borrow that was declined on the record. Borrowing 2035's
`ixxi.dbf` would put 2035 travel demand into the 2020 reference. This uses
2020's OWN fractions, identified by matching 2020's OWN run output.

It does NOT close S-21. `?_ixxi.dbf` and `?_thru.dbf` are still absent and
still needed by the External, Airport and Auxiliary Demand steps, which
produce DEMAND rather than fractions. What this unblocks is the ABM half:
Initialization through DaySim and DaySim Outputs -- which is exactly the half
`DaySim Outs\\` can validate.

A CAUTION ABOUT THE `xi` HALF
-----------------------------
Only `ix` is recoverable from the outputs, because only `ix` is stamped on the
household record. The `xi` column is carried across on the strength of the
file being one unit whose other half matches perfectly. That is strong but it
is not the same proof, and the report says so rather than implying otherwise.
"""

from __future__ import annotations

import csv
import hashlib
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT = os.path.dirname(ROOT)

REFERENCE_RUN = os.path.join(PROJECT, "from_client", "DaySim Outs",
                             "_household.tsv")
SOURCES = [
    os.path.join(PROJECT, "working", "SACSIM23.00.01.beta.02_2035", "daysim",
                 "worker_ixxifractions.dat"),
    os.path.join(PROJECT, "working", "SACSIM23.00.01.beta.02_2050", "daysim",
                 "worker_ixxifractions.dat"),
]
TARGET = os.path.join(ROOT, "scenarios", "base_2020", "input", "daysim",
                      "worker_ixxifractions.dat")


def read_delivered(path):
    """zone -> (ix, xi), raising on a malformed line rather than skipping."""
    out = {}
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            parts = line.split()
            if not parts:
                continue
            if len(parts) != 3:
                raise ValueError("%s line %d: %d fields, expected 3"
                                 % (path, n, len(parts)))
            out[int(float(parts[0]))] = (float(parts[1]), float(parts[2]))
    return out


def read_reference_ix(path):
    """zone -> ix, off the 2020 run's per-household stamp.

    Returns the mapping AND the zones that carried more than one value. A
    zone with two values would mean the column is not the per-zone input and
    the whole argument collapses, so it is reported rather than averaged.
    """
    seen = {}
    conflicts = set()
    with open(path, newline="", encoding="utf-8", errors="replace") as fh:
        rd = csv.reader(fh, delimiter="\t")
        hdr = next(rd)
        for col in ("fraction_with_jobs_outside", "hhtaz"):
            if col not in hdr:
                raise ValueError("%s has no '%s' column" % (path, col))
        i_f, i_t = hdr.index("fraction_with_jobs_outside"), hdr.index("hhtaz")
        for row in rd:
            if len(row) <= max(i_f, i_t):
                continue
            z, v = int(row[i_t]), row[i_f]
            if z in seen and seen[z] != v:
                conflicts.add(z)
            seen[z] = v
    return {z: float(v) for z, v in seen.items()}, conflicts


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main(argv):
    write = "--write" in argv
    print("Recovering 2020's worker_ixxifractions.dat")
    print("=" * 66)

    for p in [REFERENCE_RUN] + SOURCES:
        if not os.path.exists(p):
            sys.exit("MISSING: " + p)

    digests = {md5(p) for p in SOURCES}
    print("delivered copies : %d, md5 %s"
          % (len(SOURCES), " / ".join(sorted(digests))))
    if len(digests) != 1:
        sys.exit("REFUSING: the delivered copies differ, so they cannot both "
                 "be one static file and the provenance argument fails.")

    src = SOURCES[0]
    delivered = read_delivered(src)
    ref_ix, conflicts = read_reference_ix(REFERENCE_RUN)

    print("delivered zones  : %d" % len(delivered))
    print("2020 run zones   : %d" % len(ref_ix))
    if conflicts:
        sys.exit("REFUSING: %d zones carry more than one "
                 "fraction_with_jobs_outside, so the column is not the "
                 "per-zone input: %s" % (len(conflicts),
                                         sorted(conflicts)[:10]))
    print("zones with two values in the run output : 0")

    both = sorted(set(delivered) & set(ref_ix))
    same = [z for z in both if abs(delivered[z][0] - ref_ix[z]) < 1e-9]
    print("zones in both    : %d" % len(both))
    print("ix identical     : %d (%.1f%%)"
          % (len(same), 100.0 * len(same) / len(both) if both else 0.0))

    if not both or len(same) != len(both):
        worst = sorted((abs(delivered[z][0] - ref_ix[z]), z)
                       for z in both)[-5:]
        for d, z in reversed(worst):
            print("   zone %-6d delivered %.4f   2020 run %.4f   diff %.4f"
                  % (z, delivered[z][0], ref_ix[z], d))
        sys.exit("REFUSING: the delivered file is NOT what the 2020 run "
                 "consumed, so it cannot be staged as 2020's input.")

    print()
    print("PROVED: every zone the 2020 run reports matches the delivered file")
    print("to the digit, so that file is 2020's own step-19 output.")
    print()
    print("NOTE: only `ix` is stamped on the household record, so only `ix` is")
    print("proved. `xi` rides along on the file being one unit. S-27.")
    print()

    if not write:
        print("Dry run. Re-run with --write to stage it to")
        print("   " + TARGET)
        return 0

    os.makedirs(os.path.dirname(TARGET), exist_ok=True)
    shutil.copyfile(src, TARGET)
    print("staged -> " + TARGET)
    print("   md5 " + md5(TARGET))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
