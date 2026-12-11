"""Build the data zips that go with a clone: the DaySim engine and each scenario's inputs.

    py dataprep/make_data_zips.py <out folder> [--scenario NAME ...] [--dry-run]

A clone of the repository has the model but not its data (README, "What is NOT in git"):
the staged DaySim engine (`daysim/`, licence) and every scenario's `input/` tree (size). This
script packages exactly those, one zip each, laid out so that EVERY zip is extracted into the
model folder (the folder holding sacsim23.model):

    SACSIM23_DaySim.zip              daysim/...
    SACSIM23_base_2020_inputs.zip    scenarios/base_2020/input/...
    SACSIM23_mtp_2035_inputs.zip     scenarios/mtp_2035/input/...

Files are taken as release1_make_zip.py takes them (everything under the folder except
__pycache__ and .pyc), which is what passed deployment testing on a fresh machine.

The DaySim engine is NOT redistributable outside SACOG (ROADMAP D3): share these zips with
SACOG only.
"""
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from release1_make_zip import ROOT, walk  # noqa: E402  (same file selection as the release)


def make(out, name, folders, dry):
    items = []
    for d in folders:
        items += list(walk(d))
    total = sum(os.path.getsize(f) for f, _ in items)
    path = os.path.join(out, name)
    print("%-34s %5d files  %8.1f MB  (%s)" % (name, len(items), total / 1e6, ", ".join(folders)))
    if dry or not items:
        return
    tmp = path + ".part"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, allowZip64=True, compresslevel=6) as z:
        for full, rel in items:
            z.write(full, rel)
    os.replace(tmp, path)
    print("  wrote %s, %.1f MB" % (path, os.path.getsize(path) / 1e6))


def main(argv):
    dry = "--dry-run" in argv
    args = [a for a in argv if not a.startswith("--")]
    if not args:
        print(__doc__)
        return 2
    out = args[0]
    scens = []
    if "--scenario" in argv:
        i = argv.index("--scenario")
        scens = [a for a in argv[i + 1:] if not a.startswith("--")]
        args = args[:1]
    if not scens:
        sdir = os.path.join(ROOT, "scenarios")
        scens = sorted(d for d in os.listdir(sdir)
                       if not d.startswith("_") and os.path.isdir(os.path.join(sdir, d, "input")))
    os.makedirs(out, exist_ok=True)
    make(out, "SACSIM23_DaySim.zip", ["daysim"], dry)
    for s in scens:
        make(out, "SACSIM23_%s_inputs.zip" % s, [os.path.join("scenarios", s, "input")], dry)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
