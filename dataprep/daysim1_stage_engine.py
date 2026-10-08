"""Stage the DaySim engine and its coefficients into the model's `daysim\\` home.

    python daysim1_stage_engine.py [--dry-run] [--force]

    converted_model\\daysim\\software\\        DaySim.exe + DLLs, OUR Release build (see below)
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
when the payload is large. Measured here it is about **11 MB**, so a copy costs
nothing and avoids three complications: a junction confuses backup and archive
tools, it needs the target to outlive every run that points at it, and DaySim
WRITES `last-run.log` into that folder -- so a shared junction would give three
scenarios one log to fight over, where a copy gives each its own. Revisit only
if the engine folder grows by an order of magnitude.

ONE DELIVERY, ALL SCENARIOS
---------------------------
Checked 2026-08-17 and again 2026-10-08: the 2020, 2035 and 2050 zips ship a
BYTE-IDENTICAL `software\\` (DaySim.exe SHA-1 bd5b4793...), `coefficients\\`,
`sacog_taz_indexes.dat` and `sacog_roster.combinations.csv`. Staging from the
2035 delivery for every scenario is therefore a fact about the delivery rather
than a shortcut, the same way the station-links and PNR files are (see
`scenarios.py`).

THE ENGINE IS OUR BUILD, NOT THE DELIVERED BINARY (U-23)
--------------------------------------------------------
The delivered `DaySim.exe` is a DEBUG build of RSGInc/DaySim commit 4928c04:
the JIT optimizer is off (`DebuggableAttribute` 0x107), and a Debug rebuild of
that commit reproduces it method for method. `software\\` is therefore staged
from a Release build of the `sacog-optimize` branch of ENGINE_REPO (GPLv3),
which is 4928c04 plus speed changes, each gated on base_2020 to produce
row-identical outputs and identical log checksums (`sacog\\bench.py` in that
repository). The coefficients and the two support files still come from the
delivery, and so does `DaySim.exe.config` (server GC, very large objects).

The script refuses a DaySim tree with uncommitted changes, or a build older
than its sources, so the staged engine always corresponds to one commit; it
writes that commit to `software\\ENGINE_BUILD.txt`. Build first, from
ENGINE_REPO:

    MSBuild DaySim.sln /p:Configuration=Release /p:Platform=x64

The build includes `hdf5.dll` (HDF5 1.10.6) for direct OMX chunk reading. It
needs the Visual C++ 2015 or later x64 runtime; without it DaySim falls back to
the original OMX reader and says so once in its run log.

REDISTRIBUTION
--------------
`converted_model\\daysim\\` is gitignored. DaySim is GPLv3, so the engine can
be handed to SACOG together with its source (the DaySim repository); the
coefficients are SACOG's own delivery.
"""

import filecmp
import os
import shutil
import subprocess
import sys

REPO = r"C:\projects\SACOG\converted_model"
WORK35 = r"C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\daysim"
ENGINE_REPO = r"C:\projects\SACOG\DaySim"
ENGINE_BUILD = os.path.join(ENGINE_REPO, "DaySim_dist")

DEST = os.path.join(REPO, "daysim")

TREES = ["coefficients"]
FILES = ["sacog_taz_indexes.dat", "sacog_roster.combinations.csv"]

# Folders of the DaySim repository that hold build output or tooling, not
# engine source, for the "is the build older than its sources" check.
NOT_SOURCE = {".git", "DaySim_dist", "obj", "bin", "packages", "sacog"}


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


def git(*args):
    return subprocess.run(["git", "-C", ENGINE_REPO] + list(args), check=True,
                          capture_output=True, text=True).stdout.strip()


def engine_commit():
    """HEAD of the DaySim repository and its branch. Refuses a tree with
    uncommitted changes, a missing build, or a build older than its sources."""
    dirty = git("status", "--porcelain", "--untracked-files=no")
    if dirty:
        sys.exit("REFUSING: %s has uncommitted changes, so a build of it would "
                 "not match any commit:\n%s" % (ENGINE_REPO, dirty))

    exe = os.path.join(ENGINE_BUILD, "DaySim.exe")
    if not os.path.isfile(exe):
        sys.exit("engine build not found: %s\nBuild DaySim.sln Release x64 first." % exe)

    newest, newest_file = 0.0, None
    for root, dirs, files in os.walk(ENGINE_REPO):
        dirs[:] = [d for d in dirs if d not in NOT_SOURCE]
        for f in files:
            if f.endswith((".cs", ".csproj", ".props")):
                path = os.path.join(root, f)
                if os.path.getmtime(path) > newest:
                    newest, newest_file = os.path.getmtime(path), path
    if newest > os.path.getmtime(exe):
        sys.exit("REFUSING: %s is newer than %s.\nRebuild Release x64 first."
                 % (newest_file, exe))

    return git("rev-parse", "HEAD"), git("rev-parse", "--abbrev-ref", "HEAD")


def stage_engine(dry_run, force):
    head, branch = engine_commit()
    dst = os.path.join(DEST, "software")
    stamp = os.path.join(dst, "ENGINE_BUILD.txt")

    if os.path.isdir(dst) and not force and os.path.isfile(stamp) and head in open(stamp).read():
        cmp_result = filecmp.dircmp(ENGINE_BUILD, dst)
        if not cmp_result.left_only and not cmp_result.diff_files:
            print("    OK    software\\ already staged from %s %s" % (branch, head[:7]))
            return

    if dry_run:
        print("    would stage software\\ from %s %s" % (branch, head[:7]))
        return

    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(ENGINE_BUILD, dst)
    shutil.copy2(os.path.join(WORK35, "software", "DaySim.exe.config"),
                 os.path.join(dst, "DaySim.exe.config"))
    with open(stamp, "w") as f:
        f.write("RSGInc/DaySim from %s, branch %s, commit %s, Release x64\n"
                % (ENGINE_REPO, branch, head))
        f.write("DaySim.exe.config is the delivered one.\n")
    print("    software\\     %d files, from %s %s" % (len(os.listdir(dst)), branch, head[:7]))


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

    stage_engine(dry_run, force)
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
