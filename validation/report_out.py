"""One rule, one implementation: a kept report is never silently overwritten.

Every script in this directory writes a report that is meant to be KEPT and
read back later against the run that produced it. That only works if a report
on disk is proof the run happened. A silently overwritten report is
indistinguishable from one that was never written, and the cost of that is on
record: the two `skim_score` reports meant to stand side by side as
before-and-after for S-09 came out byte-identical, because the second run
overwrote the first and the first was then copied to the new name. A dated
report that has quietly become a copy of a later one reads as evidence that
nothing changed.

So the discipline every report-writing script here follows is:

  * the report name is an ARGUMENT,
  * the default carries TODAY'S DATE rather than a bare name, so even a
    no-argument run lands on a name that says when it was produced,
  * and an existing file is never overwritten -- the script exits instead and
    asks for a new name.

Use it at the TOP of main(), before the work, so a name collision costs
nothing:

    out_path = report_path(OUT_DIR, "transfer_fare_audit")
    ...
    write_report(out_path, text)

`report_path` resolves the name and does the refusing; `write_report` prints
the text, writes the file, and echoes where it went.
"""

import datetime
import os
import sys


def report_path(out_dir, default_tag, hint=""):
    """Resolve argv[1] (or a dated default) to a report path under `out_dir`.

    Raises SystemExit if the file already exists. `hint` is appended to that
    message to suggest what the caller's names usually say.
    """
    today = datetime.date.today().isoformat()
    # argv[1] is the report name ONLY if it is not a flag. Several scripts
    # here take options as well as a name, and taking argv[1] unconditionally
    # made the first FLAG the report name: `audit_omx_seam.py --omx <file>
    # --pair 31 2315` wrote its report to `--omx.txt` (2026-08-18). That is
    # the failure this module exists to prevent, wearing a different hat -- a
    # report nobody will find again is no better than one silently
    # overwritten.
    if len(sys.argv) > 1 and not sys.argv[1].startswith("-"):
        tag = sys.argv[1]
    else:
        tag = "%s_%s" % (default_tag, today)
    if tag.lower().endswith(".txt"):          # tolerate a full filename
        tag = tag[:-len(".txt")]

    path = os.path.join(out_dir, tag + ".txt")
    if os.path.exists(path):
        script = os.path.basename(sys.argv[0]) or "the script"
        msg = ["%s already exists." % path,
               "Reports are KEPT, not overwritten -- an overwritten report is",
               "indistinguishable from one that was never run. Pass a NEW name",
               "so the earlier one survives for comparison:",
               "    python %s %s_%s_<what changed>"
               % (script, default_tag, today)]
        if hint:
            msg.append(hint)
        raise SystemExit("\n".join(msg))
    return path


def write_report(path, text):
    """Print the report and write it. Assumes `report_path` cleared the name."""
    print(text)
    with open(path, "w") as fh:
        fh.write(text + "\n")
    print("\nwritten to %s" % path)
