"""Score our AUTO skim against the delivered DaySim trip file.

THE GAP THIS FILLS
------------------
The transit skim has had a scoring chain against the 2020 reference since
ROADMAP 4.8. The auto skim never had one, and its absence was load-bearing:
the transit over-prediction could as easily have been AUTO being too slow --
which makes transit relatively attractive -- as transit being too fast, and
nothing on disk could tell the two apart. Regional VMT within a few per cent
does not settle it, because VMT is a sum over links and mode choice reads
O-D TIMES.

Same reference, different mode. Every drive-alone row of
`from_client\\DaySim Outs\\_trip.tsv` carries `travtime` and `travdist` that
DaySim read out of CUBE's auto skim for that trip's period and VOT class. Ours
are in the OMX the model writes for the same period and class.

WHY THIS NEEDS NO TransCAD AND NO EXTRACT STEP
-----------------------------------------------
The auto skim is exported to OMX for the DaySim seam, and OMX is HDF5, so the
whole comparison is two `h5py` reads and a dictionary. That is also why this is
one file where the transit equivalent is three: the transit skims stay in
`.mtx` and need GISDK to read.

WHAT IT DOES NOT TEST
---------------------
One period and one VOT class, chosen because midday is the longest window and
the least sensitive to the departure-time convention. It is a check on the
skim, not on the assignment: a pair whose time is right can still carry the
wrong volume.

THE DEPARTURE-TIME CONVENTION IS RESOLVED BY THE DATA, not assumed. D-11
records a three-hour shift in Cube's step 29, and whether `_trip.tsv` carries
it is not obvious from the file. Both readings are computed and printed; the
one that matches is the one that is right, and printing both is what makes
that visible rather than a choice made silently upstream.

Run:  python score_auto_skim.py [report-name]
"""

import csv
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from report_out import report_path, write_report          # noqa: E402

try:
    import h5py
except ImportError:
    sys.exit("score_auto_skim.py needs h5py:  pip install h5py")

REF = r"C:\projects\SACOG\from_client\DaySim Outs\_trip.tsv"
OMX = (r"C:\projects\SACOG\converted_model\scenarios\base_2020\output"
       r"\skims\skim.auto.md5.1.omx")
TIME_CORE = "datimd5_1"
DIST_CORE = "dadimd5_1"

DRIVE_ALONE = 3
# md5 spans hours 10 to 15 -- `seghr = {7,8,9,10,15,16,17,18,20}` in
# `DSO Auto Trips By Period`, where md5 is the fourth segment.
WINDOWS = {"deptm as minutes after midnight": (600, 900),
           "deptm shifted 3h, the D-11 reading": (780, 1080)}

med = statistics.median


def pct(v, f):
    v = sorted(v)
    return v[int(f * (len(v) - 1))]


def main():
    out_path = report_path(HERE, "auto_skim_score",
                           hint="e.g. auto_skim_score_<date>_<what changed>.txt")

    rows = {k: [] for k in WINDOWS}
    n_da = 0
    with open(REF, newline="") as fh:
        for r in csv.DictReader(fh, delimiter="\t"):
            if int(r["mode"]) != DRIVE_ALONE:
                continue
            n_da += 1
            d = float(r["deptm"])
            for k, (lo, hi) in WINDOWS.items():
                if lo <= d < hi:
                    rows[k].append((int(r["otaz"]), int(r["dtaz"]),
                                    float(r["travtime"]), float(r["travdist"])))

    with h5py.File(OMX, "r") as f:
        # The row lookup's name depends on which matrix-creation call built the
        # skim: RowZoneIndex (CreateFromArrays), Origin (Model New Matrix), or
        # RCIndex (one shared index). Take the first present, fail otherwise.
        lookup = f["lookup"]
        name = next((n for n in ("RowZoneIndex", "Origin", "RCIndex") if n in lookup), None)
        if name is None:
            sys.exit("no row lookup in %s: %s" % (OMX, list(lookup.keys())))
        ids = list(lookup[name][:])
        pos = {int(z): i for i, z in enumerate(ids)}
        tim = f["data"][TIME_CORE][:]
        dis = f["data"][DIST_CORE][:]

    L = []
    A = L.append
    A("SACSIM23 AUTO skim vs the DaySim trip reference")
    A("=" * 70)
    A("")
    A("2020 scenario, md5 period, VOT class 1, drive-alone trips only.")
    A("Ratio is OURS / REFERENCE, so below 1.0 means our auto is faster.")
    A("")
    A("drive-alone reference trips in the file : %d" % n_da)
    A("skim read                               : %s" % os.path.basename(OMX))
    A("")

    for k, sel in rows.items():
        good = [(t, dd, tim[pos[o], pos[d]], dis[pos[o], pos[d]])
                for o, d, t, dd in sel
                if o in pos and d in pos and tim[pos[o], pos[d]] > 0]
        A("-" * 70)
        A(k)
        A("-" * 70)
        if len(good) < 100:
            A("   only %d usable rows -- not this convention." % len(good))
            A("")
            continue
        tr = [g[2] / g[0] for g in good if g[0] > 0]
        dr = [g[3] / g[1] for g in good if g[1] > 0]
        A("   rows            %d" % len(good))
        A("   travTIME  ref median %6.2f min   ours %6.2f"
          % (med(g[0] for g in good), med(g[2] for g in good)))
        A("             ratio  p10 %.3f  p25 %.3f  MEDIAN %.3f  p75 %.3f  p90 %.3f"
          % (pct(tr, .10), pct(tr, .25), med(tr), pct(tr, .75), pct(tr, .90)))
        A("   travDIST  ref median %6.2f mi    ours %6.2f"
          % (med(g[1] for g in good), med(g[3] for g in good)))
        A("             ratio  p10 %.3f  p25 %.3f  MEDIAN %.3f  p75 %.3f  p90 %.3f"
          % (pct(dr, .10), pct(dr, .25), med(dr), pct(dr, .75), pct(dr, .90)))
        A("")

    A("=" * 70)
    A("HOW TO READ IT")
    A("=" * 70)
    A("A time ratio near 1.0 says the auto level of service DaySim sees is the")
    A("one Cube gave it, pair by pair, on the trips that actually happened. It")
    A("is the check that decides whether a MODE-SHARE error is about the mode")
    A("in question or about what it is being compared against.")

    write_report(out_path, chr(10).join(L))
    return 0


if __name__ == "__main__":
    sys.exit(main())
