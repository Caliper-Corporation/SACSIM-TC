"""Build a deployable release zip of the converted model.

WHAT A RELEASE IS, AND WHY IT IS NOT A GIT CLONE
------------------------------------------------
The repository holds code and configuration. It deliberately does NOT hold
the scenario input trees (size) or the DaySim engine (licence), and both are
required to run. So a clone is not runnable and a release is a clone plus the
two things the clone leaves out.

WHAT IS DELIBERATELY EXCLUDED
-----------------------------
- `scenarios/*/output/`. Run output. Including it would let a deployment test
  pass by reading results the new machine never computed, which is the exact
  failure this release exists to detect.
- `src/sacsim23.dbd` and its six numbered companions. That is the compiled
  CodeUI database, a BUILD PRODUCT. Leaving it out is deliberate: whether a
  fresh unzip rebuilds it on model load, or needs `rscc` run first, is a
  DEPLOYMENT QUESTION this release is built to answer. If the answer turns out
  to be "it must be built", that becomes a documented install step rather than
  a file we ship stale.
- Everything already ignored by git for a stated reason: scratch, logs, run
  reports, `working/`.

WHAT IS INCLUDED BEYOND THE CLONE
---------------------------------
- `daysim/`, 12 MB, the staged engine. NOT redistributable outside SACOG
  (ROADMAP D3) -- this release is for testing on machines that already hold a
  licence, and the zip must not be forwarded further.
- `scenarios/*/input/`, about 2.24 GB, the three scenarios' inputs.
- `abm_dashboard/`, about 120 MB, the compiled model-output dashboard
  (dashboard.exe, built by ABM_Dashboard's tools/build_exe.py; no Python
  needed). A build product, so git-ignored; the release carries it so the
  Post Process rebuild works on a machine with nothing else installed.
- `scenarios/_dashboard_library/`, the dashboard library: the viewer, the
  one-time map and branding setup, and the packages built from this
  machine's runs, so the dashboard window opens on model load. A run on the
  new machine rebuilds its own scenario's package over the shipped one.

Run:  python dataprep/release1_make_zip.py [out.zip] [--scenario NAME ...]
      python dataprep/release1_make_zip.py --dry-run
"""

import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Directories copied whole, relative to the model root.
WHOLE = ["src", "parameters", "vdf", "dataprep", "validation", "daysim",
         "abm_dashboard", os.path.join("scenarios", "_dashboard_library")]

# Files at the model root.
ROOT_FILES = ["sacsim23.model", "sacsim23.scenarios", "ModelConfig.json",
              "ARGS_REGISTRY.md", "DEFECT_REGISTER.md", "UPGRADES.md",
              "MODEUSE_vs_MAINMODE.md", "errors_left_unfixed.md",
              ".gitignore",
              # flowchart banner, wallpaper and Banner node picture, named
              # relative to the model folder in sacsim23.model and the plugin
              "SACOG.jpg", "SACOG2d.jpg", "SACSIM2.jpg"]

# Anything matching these is never included, wherever it appears.
SKIP_EXT = {".pyc"}
SKIP_DIRS = {"__pycache__", "_omx_probe", "_netupd"}


def skip(rel):
    parts = rel.replace("\\", "/").split("/")
    if any(p in SKIP_DIRS for p in parts):
        return True
    if os.path.splitext(rel)[1].lower() in SKIP_EXT:
        return True
    # The compiled CodeUI database and its six numbered companions.
    base = parts[-1]
    if base == "sacsim23.dbd":
        return True
    # sacsim23.1 through .6 -- ten characters, not eleven. The first version
    # of this test said 11 and therefore excluded NOTHING, so the release
    # shipped six stale compiled companions without the .dbd index that names
    # them. Half a build product is worse than all or none of one.
    if base.startswith("sacsim23.") and base[len("sacsim23."):].isdigit():
        return True
    # Driver working output: overwritten every run, never a release input.
    if base in ("run_step_result.txt", "run_iteration_result.txt",
                "run_full_result.txt"):
        return True
    return False


def walk(top_rel):
    top = os.path.join(ROOT, top_rel)
    if not os.path.isdir(top):
        return
    for dirpath, dirnames, filenames in os.walk(top):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, ROOT)
            if not skip(rel):
                yield full, rel


def main(argv):
    dry = "--dry-run" in argv
    args = [a for a in argv if not a.startswith("--")]
    out = args[0] if args else os.path.join(
        os.path.dirname(ROOT), "sacsim23_release.zip")

    scens = []
    if "--scenario" in argv:
        i = argv.index("--scenario")
        scens = [a for a in argv[i + 1:] if not a.startswith("--")]
    if not scens:
        sdir = os.path.join(ROOT, "scenarios")
        scens = sorted(d for d in os.listdir(sdir)
                       if os.path.isdir(os.path.join(sdir, d)))

    items = []
    for d in WHOLE:
        items += list(walk(d))
    for fn in ROOT_FILES:
        full = os.path.join(ROOT, fn)
        if os.path.isfile(full):
            items.append((full, fn))
    # the dashboard library is not a scenario (it is copied whole above)
    scens = [s for s in scens if not s.startswith("_")]
    for s in scens:
        # INPUT ONLY. output/ is excluded on purpose -- see the docstring.
        items += list(walk(os.path.join("scenarios", s, "input")))

    total = sum(os.path.getsize(f) for f, _ in items)
    print("release contents")
    print("  scenarios : %s" % ", ".join(scens))
    print("  files     : %d" % len(items))
    print("  bytes     : %.1f MB" % (total / 1e6))
    print("  excluded  : scenarios/*/output, src/sacsim23.dbd + companions,")
    print("              __pycache__, driver working output")

    if dry:
        print("\nDRY RUN -- nothing written.")
        return 0

    if os.path.exists(out):
        os.remove(out)
    print("\nwriting %s" % out)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED,
                         allowZip64=True, compresslevel=6) as z:
        for n, (full, rel) in enumerate(items, 1):
            z.write(full, os.path.join("converted_model", rel))
            if n % 500 == 0:
                print("  %d / %d" % (n, len(items)))
    print("done, %.1f MB on disk" % (os.path.getsize(out) / 1e6))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
