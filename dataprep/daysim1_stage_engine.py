"""Stage the DaySim engine and its coefficients into the model's `daysim\\` home.

    python daysim1_stage_engine.py [--dry-run] [--force]

    converted_model\\daysim\\software\\        43 files, 10 MB  (DaySim.exe + DLLs)
    converted_model\\daysim\\coefficients\\    23 .F12 files, 1.4 MB
    converted_model\\daysim\\sacog_taz_indexes.dat
    converted_model\\daysim\\sacog_roster.combinations.csv

WHY THIS FOLDER EXISTS, AND WHY IT IS NOT PER SCENARIO
------------------------------------------------------
Every path in the delivered `.properties` files is RELATIVE. DaySim reads its
coefficients as `..\\daysim\\coefficients\\...` and its zone index as
`..\\daysim\\sacog_taz_indexes.dat`, which only resolves if the process runs
from a folder whose SIBLING is called `daysim`. Cube satisfies that with its
run folder; the converted model reproduces the same shape rather than editing
the delivered configs, which is the decision on record.

So this script stages the engine ONCE, at model level, and `DaySim.rsc`
mirrors it into each scenario's `output\\daysim` at run time, beside that
scenario's `output\\daysim_run`. Two hops, and the second one is what makes
`..\\daysim\\` resolve.

WHY A COPY AND NOT A DIRECTORY JUNCTION
---------------------------------------
A junction (`mklink /J`) would avoid the second copy, and it is the right tool
when the payload is large. Measured here it is **11.4 MB**, so a copy costs
nothing and avoids three complications: a junction confuses backup and archive
tools, it needs the target to outlive every run that points at it, and DaySim
WRITES `last-run.log` into that folder -- so a shared junction would give three
scenarios one log to fight over, where a copy gives each its own. Revisit only
if the engine folder grows by an order of magnitude.

ONE DELIVERY, BOTH SCENARIOS
----------------------------
Checked 2026-08-17: the 2035 and 2050 zips ship a BYTE-IDENTICAL `software\\`,
`coefficients\\`, `sacog_taz_indexes.dat` and `sacog_roster.combinations.csv`.
Staging from the 2035 delivery for every scenario is therefore a fact about the
delivery rather than a shortcut, the same way the station-links and PNR files
are (see `scenarios.py`).

REDISTRIBUTION
--------------
`converted_model\\daysim\\` is gitignored. The DaySim binaries are not ours to
redistribute (D3 in ROADMAP, closed by the no-more-data decision: proceed
without packaging them and flag the question in the delivery). This script
copies them out of the delivery on the machine that runs the model, which
keeps them out of the repository.
"""

import filecmp
import os
import shutil
import sys

REPO = r"C:\projects\SACOG\converted_model"
WORK35 = r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\daysim"

DEST = os.path.join(REPO, "daysim")

TREES = ["software", "coefficients"]
FILES = ["sacog_taz_indexes.dat", "sacog_roster.combinations.csv"]


def stage_tree(name, dry_run, force):
    src = os.path.join(WORK35, name)
    dst = os.path.join(DEST, name)
    if not os.path.isdir(src):
        sys.exit("source tree not found: %s" % src)

    if os.path.isdir(dst) and not force:
        # Cheap staleness check: same file names, same sizes.
        cmp_result = filecmp.dircmp(src, dst)
        if not cmp_result.left_only and not cmp_result.diff_files:
            print("    OK    %s\\ already staged (%d files)"
                  % (name, len(os.listdir(dst))))
            return
        print("    STALE %s\\ differs from the delivery, restaging" % name)

    if dry_run:
        print("    would stage %s\\ (%d files)" % (name, len(os.listdir(src))))
        return

    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    total = sum(os.path.getsize(os.path.join(dst, f)) for f in os.listdir(dst)
                if os.path.isfile(os.path.join(dst, f)))
    print("    %-14s %d files, %.1f MB" % (name + "\\", len(os.listdir(dst)),
                                           total / 1024.0 / 1024.0))


def stage_file(name, dry_run, force):
    src = os.path.join(WORK35, name)
    dst = os.path.join(DEST, name)
    if not os.path.isfile(src):
        sys.exit("source file not found: %s" % src)

    if os.path.isfile(dst) and not force and filecmp.cmp(src, dst, shallow=False):
        print("    OK    %s already staged" % name)
        return
    if dry_run:
        print("    would stage %s" % name)
        return
    shutil.copy2(src, dst)
    print("    %-14s %d bytes" % (name, os.path.getsize(dst)))


def main(argv):
    dry_run = "--dry-run" in argv
    force = "--force" in argv

    print("staging the DaySim engine into %s" % DEST)
    if not dry_run and not os.path.isdir(DEST):
        os.makedirs(DEST)

    for name in TREES:
        stage_tree(name, dry_run, force)
    for name in FILES:
        stage_file(name, dry_run, force)

    exe = os.path.join(DEST, "software", "DaySim.exe")
    if not dry_run and not os.path.isfile(exe):
        sys.exit("staged, but %s is missing -- DaySim.rsc will refuse to launch" % exe)
    print("done. DaySim.rsc mirrors this into each scenario's output\\daysim at run time.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
