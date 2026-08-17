"""S-18 -- read an OMX the way DaySim reads it, and say whether the seam holds.

    python audit_omx_seam.py [report_tag]                 the probe files
    python audit_omx_seam.py [report_tag] --omx <file> --pair <o> <d> --core <name>
                                                          a real skim, one cell

WHY THIS EXISTS
---------------
DaySim resolves an OMX skim cell in a way that ignores most of what the file
says about itself. From `DaySim.Framework/Roster/OMXSkimFileReader.cs`:

    H5GroupId luGroup = H5G.open(dataFile, "lookup");
    if (H5G.getNumObjects(luGroup) == 1L) { ...read lookupMap... }
    ...
    int mappingKey = (lookupMap == null) ? (row + 1) : lookupMap[row];

TransCAD writes TWO datasets into `lookup` -- one per dimension -- so the
count test fails, the map is never read, and **row N is taken to be zone N**.
The export's row ORDER is therefore the contract, and a wrong order lands real
numbers in the wrong cells. No total, mean or matrix statistic can see that,
which is why this audit reads cells and not summaries.

The default mode reads the probe matrices `omx_seam_probe.rsc` writes, whose
every cell states its own zone pair as `row_zone * 1000 + column_zone`. That
validates the MECHANISM. Once the model has run, point `--omx` at a real skim
with `--pair` and the audit reports what DaySim would read for that pair,
which is the production check.

WHAT A PASS MEANS
-----------------
Only that the row order and the dataset type are right. It says nothing about
whether the skim VALUES are correct.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from report_out import report_path, write_report  # noqa: E402

try:
    import h5py
except ImportError:
    sys.exit("audit_omx_seam.py needs h5py:  pip install h5py")

HERE = os.path.dirname(os.path.abspath(__file__))
PROBE_DIR = os.path.join(HERE, "_omx_probe")
OUT_DIR = HERE

PROBE_CASES = [
    ("contig", [1, 2, 3, 4], "what the converted export produces"),
    ("gapped", [1, 2, 3, 5], "what exporting a SUBSET would produce"),
]


def describe(path):
    """The structural facts DaySim's reader depends on."""
    out = []
    with h5py.File(path, "r") as f:
        version = f.attrs.get("OMX_VERSION")
        if isinstance(version, bytes):
            version = version.decode()
        shape = f.attrs.get("SHAPE")
        out.append("  OMX_VERSION %s   SHAPE %s"
                   % (version, [int(x) for x in shape] if shape is not None else "absent"))

        groups = sorted(f.keys())
        out.append("  root groups: %s" % ", ".join(groups))

        lookups = sorted(f["lookup"].keys()) if "lookup" in f else []
        out.append("  lookup datasets: %d  %s" % (len(lookups), ", ".join(lookups)))
        out.append("     DaySim reads the lookup map only when this count is 1, so "
                   + ("it IS read here" if len(lookups) == 1 else "it is IGNORED here"))
        for name in lookups:
            out.append("     %-16s %s" % (name, [int(x) for x in f["lookup"][name][:]]))

        data = sorted(f["data"].keys()) if "data" in f else []
        out.append("  data datasets: %s" % ", ".join(data))
        for name in data:
            ds = f["data"][name]
            out.append("     %-16s dtype %s  shape %s" % (name, ds.dtype, ds.shape))
            if ds.dtype != "float64":
                out.append("     ^^ NOT float64. DaySim reads each dataset into a double "
                           "buffer while passing the file's own datatype as the memory "
                           "type, so this would be misread rather than converted.")
    return out, len(lookups), data


def check_probe(path, ids, note):
    """Read the self-identifying probe matrix positionally, as DaySim does."""
    out = ["", "-" * 66, "%s   zone ids %s" % (os.path.basename(path), ids), "  %s" % note]
    struct, n_lookup, cores = describe(path)
    out += struct

    with h5py.File(path, "r") as f:
        a = f["data"]["datih07_2"][:]

    out.append("  positional read, the way DaySim does it when the lookup is ignored:")
    ok = True
    for i in range(a.shape[0]):
        implied = i + 1                      # DaySim: mappingKey = row + 1
        stated = int(a[i][0]) // 1000        # the cell says which zone it is
        flag = "ok" if implied == stated else "MISMATCH"
        if implied != stated:
            ok = False
        out.append("     row %d: DaySim reads it as zone %-3d cell says zone %-3d  %s"
                   % (i, implied, stated, flag))

    out.append("  VERDICT: %s" % ("row order is CORRECT for DaySim"
                                  if ok else "row order is WRONG for DaySim"))
    return out, ok


def check_pair(path, core, orig, dest):
    """What DaySim would read for one O-D pair out of a real skim."""
    out = ["", "-" * 66, "%s   core %s   pair (%d, %d)" % (os.path.basename(path), core, orig, dest)]
    struct, n_lookup, cores = describe(path)
    out += struct

    if core not in cores:
        out.append("  core %s is not in this file. Cores: %s" % (core, ", ".join(cores)))
        return out, False

    with h5py.File(path, "r") as f:
        ds = f["data"][core]
        n = ds.shape[0]
        # DaySim with the lookup ignored: zone Z is row Z-1.
        row, col = orig - 1, dest - 1
        if not (0 <= row < n and 0 <= col < n):
            out.append("  pair is outside the matrix (%d rows)" % n)
            return out, False
        positional = float(ds[row][col])

        # And what the file's own lookup says, for comparison.
        lookups = sorted(f["lookup"].keys())
        by_id = None
        if lookups:
            ids = [int(x) for x in f["lookup"][lookups[0]][:]]
            if orig in ids and dest in ids:
                by_id = float(ds[ids.index(orig)][ids.index(dest)])

    out.append("  DaySim would read      : %s" % positional)
    out.append("  the file's lookup says : %s" % ("same cell" if by_id == positional else by_id))
    agree = (by_id is None) or (by_id == positional)
    out.append("  VERDICT: %s" % ("the two readings AGREE, so the row order is safe"
                                  if agree else
                                  "the two readings DISAGREE -- DaySim would read the "
                                  "wrong cell for this pair"))
    return out, agree


def main(argv):
    out_path = report_path(OUT_DIR, "omx_seam", hint=" (e.g. omx_seam_2026-08-17)")

    lines = ["S-18 -- the DaySim OMX seam, read the way DaySim reads it",
             "",
             "DaySim ignores an OMX lookup group that holds more than one dataset and",
             "falls back to treating row N as zone N. These are the consequences,",
             "measured rather than assumed."]

    ok_all = True
    if "--omx" in argv:
        i = argv.index("--omx")
        omx = argv[i + 1]
        core = argv[argv.index("--core") + 1] if "--core" in argv else "datih07_2"
        j = argv.index("--pair")
        orig, dest = int(argv[j + 1]), int(argv[j + 2])
        block, ok = check_pair(omx, core, orig, dest)
        lines += block
        ok_all = ok_all and ok
    else:
        missing = [c for c, _, _ in PROBE_CASES
                   if not os.path.exists(os.path.join(PROBE_DIR, "order_%s.omx" % c))]
        if missing:
            sys.exit("no probe files for %s. Run omx_seam_probe.rsc in TransCAD first "
                     "(it writes into %s)." % (", ".join(missing), PROBE_DIR))
        for label, ids, note in PROBE_CASES:
            block, ok = check_probe(os.path.join(PROBE_DIR, "order_%s.omx" % label), ids, note)
            lines += block
            # The gapped case is EXPECTED to fail; that is the point of it.
            if label == "contig":
                ok_all = ok_all and ok
            else:
                ok_all = ok_all and (not ok)

        lines += ["",
                  "The gapped case is EXPECTED to fail. It is here to show that the",
                  "failure is real and silent: the values are all present and",
                  "plausible, they are simply in the wrong rows from the gap onward.",
                  "That is why the converted export writes the FULL contiguous zone",
                  "set in ascending order."]

    lines += ["", "=" * 66,
              "OVERALL: %s" % ("as expected" if ok_all else "NOT as expected, read the detail above")]

    write_report(out_path, "\n".join(lines))
    return 0 if ok_all else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
