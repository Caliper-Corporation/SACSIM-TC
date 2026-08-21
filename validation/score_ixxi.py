"""Compare `EM IXXI Fractions` against the delivered ixxi fraction files.

    python score_ixxi.py [report_tag] [--scenario mtp_2035]

READ THIS BEFORE READING THE REPORT: IT IS NOT AN ORACLE
--------------------------------------------------------
This script was written believing the delivered `worker_ixxifractions.dat`
was Cube step 19's own output, and therefore an EXTERNAL check on the
converted step -- the rarest and most valuable kind. **It is not, and the
provenance is what decides that.**

The delivery ships the file inside `daysim\`, the ENGINE folder, beside
`CalculateIXXIFractions.exe` and its control file. Step 19 writes into the
RUN folder. And the control file reads:

    ZONEFN c:	emp\sacog\sacog_taz_indexes.dat
    PARCFN c:	emp\sacog\sacog_parcel_flatQandH_2008.dat
    HHLDFN c:	emp\sacog\sacog_2008_hrec_screened.dat

-- 2008 input files on a path that has not existed for years. I-01 already
recorded that the executable is retired and that step 19 computes the same
quantity inline. So the delivered file is the RETIRED TOOL's output from an
earlier vintage, not this scenario's step 19.

Two more tells agree: the delivery ships a second file,
`new_worker_ixxifractions.dat`, with a DIFFERENT row count (2,274 against
2,285) and otherwise near-identical statistics -- two siblings of one
lineage; and neither is dated with this scenario.

WHAT THE COMPARISON CAN STILL SUPPORT
-------------------------------------
A DISTRIBUTIONAL check, and that is worth having. If step 19 were wrong in a
structural way -- a transposed marginal, a missing gateway, the wrong
denominator -- the shape of the distribution would move, not just the
per-zone values. So the test is on the quantiles and the coverage, and the
per-zone table is printed as CONTEXT rather than as a pass criterion.

**Per-zone agreement is not expected and its absence proves nothing.** The
underlying worker data differs between vintages, so the values must differ.
Reading the per-zone diffs as error would be reading a different model's
answer as ground truth.

WHAT THE FILE IS
----------------
One line per internal zone, space separated, no header:

    <zone> <ix fraction> <xi fraction>

`ix` is the share of a zone's resident workers who work outside the region;
`xi` is the share of its jobs held by workers living outside. Zones 1-30, the
gateways, are not written. DaySim reads it as `IxxiPath` with
`IxxiDelimiter=32` and `IxxiFirstLineIsHeader=false`.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from report_out import report_path, write_report  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORKING = r"C:\projects\SACOG\working"

REFERENCE = {
    "mtp_2035": os.path.join(
        WORKING, "SACSIM23.00.01.beta.02_2035", "daysim",
        "worker_ixxifractions.dat"),
    "mtp_2050": os.path.join(
        WORKING, "SACSIM23.00.01.beta.02_2050", "daysim",
        "worker_ixxifractions.dat"),
}


def read_fractions(path):
    """zone -> (ix, xi). Raises rather than skipping a malformed line: a
    positional file that silently drops rows is the failure this checks for."""
    out = {}
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            parts = line.split()
            if not parts:
                continue
            if len(parts) != 3:
                raise ValueError(
                    "%s line %d has %d fields, expected 3: %r"
                    % (path, n, len(parts), line[:80]))
            out[int(float(parts[0]))] = (float(parts[1]), float(parts[2]))
    return out


def quantiles(vals):
    if not vals:
        return None
    s = sorted(vals)
    n = len(s)
    pick = lambda q: s[min(n - 1, int(q * n))]  # noqa: E731
    return pick(0.50), pick(0.90), pick(0.99), s[-1]


def main(argv):
    scen = "mtp_2035"
    if "--scenario" in argv:
        scen = argv[argv.index("--scenario") + 1]

    # report_path reads argv itself and knows to ignore flags -- that is the
    # bug it was written to prevent, so do not hand it a name here.
    out_path = report_path(HERE, "ixxi_score",
                           hint=" (e.g. ixxi_score_2026-08-19)")

    ref_path = REFERENCE.get(scen)
    ours_path = os.path.join(ROOT, "scenarios", scen, "output", "daysim_run",
                             "worker_ixxifractions.dat")

    lines = ["EM IXXI Fractions against SACOG's own step-19 output",
             "=" * 66,
             "",
             "scenario  : " + scen,
             "reference : " + str(ref_path),
             "ours      : " + ours_path,
             ""]

    if ref_path is None or not os.path.exists(ref_path):
        lines.append("NO REFERENCE for this scenario. 2020 ships none, which is")
        lines.append("S-21: without ?_ixxi.dbf the step cannot run there at all.")
        write_report(out_path, "\n".join(lines))
        return 1
    if not os.path.exists(ours_path):
        lines.append("OURS NOT WRITTEN. Run the External Model step first.")
        write_report(out_path, "\n".join(lines))
        return 1

    ref = read_fractions(ref_path)
    ours = read_fractions(ours_path)

    only_ref = sorted(set(ref) - set(ours))
    only_ours = sorted(set(ours) - set(ref))
    both = sorted(set(ref) & set(ours))

    lines += ["rows in reference : %d" % len(ref),
              "rows in ours      : %d" % len(ours),
              "zones in both     : %d" % len(both),
              "only in reference : %d%s" % (
                  len(only_ref),
                  ("  e.g. " + str(only_ref[:8])) if only_ref else ""),
              "only in ours      : %d%s" % (
                  len(only_ours),
                  ("  e.g. " + str(only_ours[:8])) if only_ours else ""),
              ""]

    # Coverage is a real criterion: the zone SET must match, because both
    # files are one row per internal zone over the same zone system.
    ok = not only_ref and not only_ours
    notes = []

    for idx, label in ((0, "ix -- resident workers working OUTSIDE"),
                       (1, "xi -- jobs held from OUTSIDE")):
        diffs = [abs(ours[z][idx] - ref[z][idx]) for z in both]
        exact = sum(1 for d in diffs if d == 0.0)
        # The file carries three decimals, so anything at or under 0.0005 is
        # the same number written out. Above that is a real disagreement.
        within = sum(1 for d in diffs if d <= 0.0005)
        q = quantiles(diffs)
        lines += [label,
                  "  identical to the digit : %d of %d" % (exact, len(both)),
                  "  within rounding        : %d of %d" % (within, len(both))]
        if q:
            lines += ["  |difference| median %.6f  p90 %.6f  p99 %.6f  max %.6f"
                      % q]
        worst = sorted(both, key=lambda z: -abs(ours[z][idx] - ref[z][idx]))[:8]
        lines.append("  worst zones:")
        for z in worst:
            lines.append("    zone %-6d reference %.4f   ours %.4f   diff %+.4f"
                         % (z, ref[z][idx], ours[z][idx],
                            ours[z][idx] - ref[z][idx]))
        # The DISTRIBUTION is the criterion, not the per-zone values. A
        # median or a p90 an order of magnitude apart would say the step
        # computes a different quantity; values that differ zone by zone say
        # only that the two runs used different worker data.
        rv = sorted(ref[z][idx] for z in both)
        ov = sorted(ours[z][idx] for z in both)
        med_r, med_o = rv[len(rv) // 2], ov[len(ov) // 2]
        p90_r, p90_o = rv[int(0.9 * len(rv))], ov[int(0.9 * len(ov))]
        lines += ["  distribution, which is what this can actually test:",
                  "    median   reference %.4f   ours %.4f" % (med_r, med_o),
                  "    p90      reference %.4f   ours %.4f" % (p90_r, p90_o),
                  "    maximum  reference %.4f   ours %.4f" % (rv[-1], ov[-1]),
                  "    at the 0.9 cap  reference %d   ours %d" % (
                      sum(1 for x in rv if x >= 0.8995),
                      sum(1 for x in ov if x >= 0.8995))]
        # An order of magnitude apart at the median or the p90 is a different
        # quantity; anything closer is two vintages of the same one.
        for what, a, b in (("median", med_r, med_o), ("p90", p90_r, p90_o)):
            hi, lo = max(a, b), min(a, b)
            if lo <= 0 or hi / lo > 10:
                ok = False
                notes.append("%s: %s is %s against %s -- an order of "
                             "magnitude apart, which is a different quantity "
                             "rather than a different vintage"
                             % (label.split(" --")[0], what, a, b))
        lines.append("")

    lines += ["=" * 66]
    if ok:
        lines += ["OVERALL: the zone sets match and the distributions agree.",
                  "",
                  "That is the whole of what this can establish. The delivered",
                  "files come from the RETIRED CalculateIXXIFractions.exe on",
                  "2008-vintage inputs (I-01), so per-zone agreement was never",
                  "expected and its absence is not evidence of an error."]
    else:
        lines += ["OVERALL: NOT as expected."] + ["  " + n for n in notes]

    write_report(out_path, "\n".join(lines))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
