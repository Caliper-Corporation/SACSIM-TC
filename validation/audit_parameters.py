"""Audit `sacsim23.parameters` against the step code, both directions.

R5.2 made permanent, and pointed at the file that actually runs rather than
at the register that describes it. `audit_args_registry.py` asks whether the
REGISTRY's names resolve to real data; this asks whether the `.parameters`
file declares every name the CODE will ask for, and whether it declares
anything the code will never ask for.

WHY THIS MATTERS MORE THAN IT SOUNDS
------------------------------------
`Args.SomeUndeclaredName` does not raise. It evaluates to null, and the null
travels: a matrix path that is null opens nothing, a numeric parameter that
is null arithmetics to null, and the step either throws somewhere unrelated
or completes on empty data. There is no compiler check and no run-time check
between the reference and the failure.

Two directions, and they catch different faults:

  A  USED BUT NOT DECLARED.  A name the code builds that the .parameters
     file does not define. Always a defect. Includes the names built by
     computed `Args.(expr)` forms, which is where the case bugs hide: this
     check is what caught `Args.HwySkimmd5V1` (lowercase, from concatenating
     the raw Cube period code straight into an Args key) against the
     declared `HwySkimMd5V1`.

  B  DECLARED BUT NOT USED.  Either an unwritten step file's parameter, in
     which case it is expected and listed below, or an over-declaration --
     a name with nothing on either side of it. Checking this direction has
     caught, so far: a capacity lookup table that was never a file, a RAD
     table no block in the deck reads, a zone count produced by nothing, and
     three families of loaded-network filenames that U-01 had already
     collapsed into per-period fields on one link layer.

THE COMPUTED FORMS
------------------
`scan_args.py` reports a computed reference as its source text and cannot
resolve it, so the family each one addresses is declared here by hand,
against the call site. That mapping is the one part of this script that goes
stale silently, so an unmapped expression is a hard failure and not a
warning: a new `Args.(expr)` in the code stops this audit until someone says
what it builds.

Run:  python audit_parameters.py [report-name]

The report name is an argument and an existing report is never overwritten;
see `report_out.py`. Omit it and the report is dated today.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
from report_out import report_path, write_report          # noqa: E402

PARAMS = ROOT / "src" / "flow_chart" / "sacsim23.parameters"
SRC = ROOT / "src"
SCAN = Path(r"C:\Users\kyle\.claude\skills\gisdk\scripts\scan_args.py")

PERIODS = ["H07", "H08", "H09", "Md5", "H15", "H16", "H17", "Ev2", "N11"]
TRPERIODS = ["Am4", "Md6", "Pm3", "Ev2", "Ni9"]
VOT = ["1", "2", "3"]
CLASSES = ["OnlyLoc", "MustRail", "MustComm", "All"]
# The three Cube CONVERTMATs to OMX. The general class is skimmed and never
# exported, so the OMX family is three wide where the skim family is four.
OMXCLASSES = ["OnlyLoc", "MustRail", "MustComm"]
SPITER = ["0", "1", "2", "3", "4"]

# Each computed `Args.(expr)` scan_args reports, mapped to the family or
# families it addresses. Resolved by reading the call site, because the
# scanner truncates an expression at a nested call's argument list.
COMPUTED = {
    '"AutoTrips" + sfx':                              ["AutoTrips@Per@"],
    '"AutoTrips" + suffix':                           ["AutoTrips@Per@"],
    '"AutoTrips" + suffix + "Table"':                 ["AutoTrips@Per@Table"],
    '"CompanionSkim" + sfx':                          ["CompanionSkim@Per@"],
    '"CompanionSkim" + sk[s][1]':                     ["CompanionSkim@Per@"],
    '"CompanionSkim" + sk[s][2]':                     ["CompanionSkim@Per@"],
    '"HwyFlow" + sfx':                                ["HwyFlow@Per@"],
    '"HwyIterLog" + sfx':                             ["HwyIterLog@Per@"],
    '"HwyNet" + RunMacro("Model Period Suffix", per': ["HwyNet@Per@"],
    '"HwyNet" + sfx':                                 ["HwyNet@Per@"],
    '"HwySkim" + RunMacro("Model Period Suffix", per': ["HwySkim@Per@V@N@"],
    '"HwySkim" + suffix + "V" + String(v':            ["HwySkim@Per@V@N@",
                                                       "HwySkim@Per@V@N@Old"],
    '"HwySkimOMX" + suffix + "V" + String(v':         ["HwySkimOMX@Per@V@N@"],
    '"NextToll" + sfx':                               ["NextToll@Per@"],
    '"ShadowPricesIter" + String(spiter':             ["ShadowPricesIter@S@"],
    '"Veh" + sfx':                                    ["Veh@Per@"],
    '"Veh" + suffix':                                 ["Veh@Per@"],
    '"VehAux" + sfx':                                 ["VehAux@Per@"],
    '"VehAux" + suffix':                              ["VehAux@Per@"],
    '"VehAvg" + RunMacro("Model Period Suffix", per': ["VehAvg@Per@"],
    '"VehAvg" + sfx':                                 ["VehAvg@Per@"],
    '"VehAvg" + sfx + "Previous"':                    ["VehAvg@Per@Previous"],
    "tbl_arg":                                        ["AutoTrips@Per@Table"],
    # The two airport tags pin one period each (deck lines 2352-2353) and
    # Pascal-case it through "Model Period Suffix" to reach an Args key.
    '"HwySkim" + RunMacro("AM Auto Tag", Args':       ["HwySkimMd5V1"],
    '"HwySkim" + atag':                               ["HwySkimMd5V1"],
    '"TranSkim" + RunMacro("AM Transit Tag", Args':   ["TranSkimMd6All"],
    '"TranSkim" + ttag':                              ["TranSkimMd6All"],
    # TransitSkimming loops the five transit periods and the four path
    # classes; `cls` comes from Utilities' "Model Transit Class", whose
    # ArgsSuffix field IS the registry's class token. The OMX family is three
    # of the four, because Cube does not convert the general class.
    '"TranSkim" + suffix + cls.ArgsSuffix':           ["TranSkim@TrPer@@Cls@"],
    '"TranSkimOMX" + suffix + cls.ArgsSuffix':        ["TranSkimOMX@TrPer@@OCls@"],
    '"TransitNet" + suffix':                          ["TransitNet@TrPer@"],
    '"TransitXferWait" + suffix':                     ["TransitXferWait@TrPer@"],
    '"TransitXferWait" + RunMacro("Model Period Suffix", tper':
                                                      ["TransitXferWait@TrPer@"],
    # TransitDemand, TransitAssignment and PostProcess, all looping the five
    # transit periods through "Model Period Suffix".
    '"TranSkim" + suffix + "All"':                    ["TranSkim@TrPer@All"],
    '"TransitTrips" + suffix':                        ["TransitTrips@TrPer@"],
    '"TransitTrips" + suffix + "Tab"':                ["TransitTrips@TrPer@Tab"],
    '"TransitTrips" + RunMacro("Model Period Suffix", tper':
                                                      ["TransitTrips@TrPer@Tab"],
    '"TransitLinkFlow" + suffix':                     ["TransitLinkFlow@TrPer@"],
    '"TransitLoaded" + suffix':                       ["TransitLoaded@TrPer@"],
    '"TransitReport" + suffix':                       ["TransitReport@TrPer@"],
    '"TransitOnOff" + suffix':                        ["TransitOnOff@TrPer@"],
    '"TransitWalkFlow" + suffix':                     ["TransitWalkFlow@TrPer@"],
}

# Parameters that belong to a step file not yet written. Delete a line here
# when its file lands; anything left over then shows up as a real finding.
#
# EMPTY since 2026-08-23: all fifteen step files are written. The bucket stays
# because it is the right place for the next one, and because an empty bucket
# is a checkable claim where a deleted one is not.
UNWRITTEN = {}

# Scenario inputs the CONVERTED CODE never opens, because the offline data
# build digested them into the tables the model does read. They are declared
# so a scenario folder carries a complete manifest of what it was built from,
# and deleting them would lose the only record of that provenance in the
# schema. Each names the dataprep stage that consumes it.
# Outputs no step reads, each with the reason. An output written for a human
# and read by nothing is normal in a reporting step and must still be
# explained, because "nothing reads it" is also what a broken data flow looks
# like.
WRITE_ONLY = {
    "TransitWalkFlow@TrPer@": "TransitAssignment writes the walk-leg link "
                              "flows because Cube writes them (NTLEGS "
                              "defaults to Y). The station summary they would "
                              "have fed reads the on-off table instead, for "
                              "the reason `TA On Offs` gives",
}

DATAPREP_ONLY = {
    "TransitLinks": "dataprep build_transit_nodes.py -> links_add / links_merge",
    "StationLinks": "dataprep build_transit_nodes.py -> links_add / links_merge",
    "PTSystem": "dataprep pt1_parse_support.py -> mode_table.bin, route_wait.bin",
    "PTFactorOnlyLoc": "dataprep tnw1d_mode_table.py -> the MODEUSED_LOC column",
    "PTFactorMustRail": "dataprep tnw1d_mode_table.py -> the MODEUSED_LRT column",
    "PTFactorMustComm": "dataprep tnw1d_mode_table.py -> the MODEUSED_COM column",
    "PTFactorAll": "dataprep tnw1d_mode_table.py -> the MODEUSED_ALL column",
    "PTFare": "dataprep tnw1e_mode_transfer.py -> mode_transfer.bin",
}

# Declared for the framework or the path cascade, and read by no step macro.
# Each needs a REASON, not just an exemption.
NOT_CODE_FACING = {
    "CompanionSkim@Per@": "reached as Args.(\"CompanionSkim\" + sfx) by "
                          "CompanionReports, which is a computed name this "
                          "audit cannot see as a literal",
    "CompanionTollPerception": "the no-toll class's toll perception factor. "
                               "The source fixes tnt=1 so its branch cannot "
                               "be taken; recorded, deliberately not coded",
    "[Base Folder]": "framework-reserved root alias; the engine reads it",
    "ScenariosFolder": "path cascade only; resolved into ScenarioFolder",
    "ScenarioFolder": "path cascade only; resolved into Input/OutputFolder",
    "InputFolder": "path cascade only; every input path is built from it",
    "ScenarioYear": "identifies the scenario in reports; no step branches on it",
    "FeedbackIterations": "read by the Feedback Control decision macro",
    "Disable Steps": "framework-reserved; the engine reads it to skip steps. "
                     "EMPTY: all fourteen model steps are converted",
    "InputTAZs": "declared but unbound -- the delivery has no zone .dbd",
    "TAZs": "declared but unbound -- see InputTAZs",
    "votClasses": "the highway files loop on TollClasses; kept for the "
                  "transit files, which key on it",
    "DaySimHouseholds": "DaySim writes it; nothing in the converted scope reads it",
    "DaySimTours": "DaySim writes it; nothing in the converted scope reads it",
    "DaySimPersonDays": "DaySim writes it; nothing in the converted scope reads it",
    "DaySimHouseholdDays": "DaySim writes it; nothing in the converted scope reads it",
}


def expand(name):
    """A family name -> its concrete members."""
    out = [name]
    for tok, members in (("@Per@", PERIODS), ("@TrPer@", TRPERIODS),
                         ("@Cls@", CLASSES), ("@OCls@", OMXCLASSES),
                         ("@N@", VOT), ("@S@", SPITER)):
        nxt = []
        for n in out:
            if tok in n:
                nxt.extend(n.replace(tok, m) for m in members)
            else:
                nxt.append(n)
        out = nxt
    return out


def declared_names():
    text = PARAMS.read_text(encoding="utf-8")
    return set(re.findall(r"^\s*Args\.(\[[^\]]+\]|[A-Za-z_][A-Za-z0-9_]*)\s*=",
                          text, re.M))


def scan():
    files = sorted(SRC.glob("*.rsc"))
    res = subprocess.run([sys.executable, str(SCAN), "--json"]
                         + [str(f) for f in files],
                         capture_output=True, text=True, check=True)
    return json.loads(res.stdout), files


def main():
    out_path = report_path(HERE, "parameters_audit",
                           "  (the .parameters vs src/*.rsc reconciliation)")

    data, files = scan()
    declared = declared_names()
    union = data["union"]

    out = []
    out.append("Parameters audit -- sacsim23.parameters vs src/*.rsc")
    out.append("=" * 72)
    out.append("")
    out.append("parameters file : %s" % PARAMS)
    out.append("step files      : %d" % len(files))
    out.append("declared        : %d" % len(declared))
    out.append("literal Args    : %d" % len(union["keys"]))
    out.append("computed forms  : %d" % len(union["computed"]))
    out.append("")

    unmapped = [e for e in union["computed"] if e not in COMPUTED]
    used = {}
    for k in union["keys"]:
        used[k] = "literal"
    for expr in union["computed"]:
        for fam in COMPUTED.get(expr, []):
            for m in expand(fam):
                used.setdefault(m, "computed: " + fam)

    status = 0

    out.append("-" * 72)
    out.append("UNMAPPED COMPUTED FORMS (%d)" % len(unmapped))
    out.append("-" * 72)
    if unmapped:
        status = 1
        out.append("A computed Args.(expr) with no entry in this script's COMPUTED")
        out.append("map. The audit cannot tell what key it builds, so it cannot")
        out.append("check it. Read the call site and add the mapping.")
        out.append("")
        for e in unmapped:
            out.append("   " + e)
    else:
        out.append("none -- every computed form resolves to a declared family")
    out.append("")

    missing = sorted(k for k in used if k not in declared
                     and ("[" + k + "]") not in declared)
    out.append("-" * 72)
    out.append("A. USED IN CODE, NOT DECLARED (%d)" % len(missing))
    out.append("-" * 72)
    if missing:
        status = 1
        out.append("Each of these evaluates to null at run time. There is no")
        out.append("compiler or run-time check between the reference and the")
        out.append("failure it eventually causes.")
        out.append("")
        for k in missing:
            out.append("   %-30s  %s" % (k, used[k]))
    else:
        out.append("none")
    out.append("")

    unwritten_names = set()
    for fams in UNWRITTEN.values():
        for fam in fams:
            unwritten_names.update(expand(fam))

    write_only_names = {}
    for fam, why in WRITE_ONLY.items():
        for m in expand(fam):
            write_only_names[m] = why

    # NOT_CODE_FACING takes family tokens too, expanded the same way. Before
    # 2026-08-28 it matched exact names only, so a family key sat there
    # looking correct and silently matched nothing -- which is the failure
    # mode this whole audit exists to catch, in the audit itself.
    not_code_facing = {}
    for fam, why in NOT_CODE_FACING.items():
        for m in expand(fam):
            not_code_facing[m] = why

    unused = sorted(d for d in declared if d not in used)
    real, expected, framework, prep, wonly = [], [], [], [], []
    for d in unused:
        bare = d.strip("[]")
        if d in not_code_facing or bare in not_code_facing:
            framework.append(d)
        elif d in DATAPREP_ONLY or bare in DATAPREP_ONLY:
            prep.append(d)
        elif d in write_only_names:
            wonly.append(d)
        elif d in unwritten_names:
            expected.append(d)
        else:
            real.append(d)

    out.append("-" * 72)
    out.append("B. DECLARED, NOT USED (%d)" % len(unused))
    out.append("-" * 72)
    out.append("  %4d  belong to a step file not yet written" % len(expected))
    out.append("  %4d  framework or path-cascade, each with a reason below"
               % len(framework))
    out.append("  %4d  consumed by the offline data build, not by a step"
               % len(prep))
    out.append("  %4d  written for a human and read by no step, with a reason"
               % len(wonly))
    out.append("  %4d  UNEXPLAINED -- a name with nothing on either side of it"
               % len(real))
    out.append("")
    if real:
        status = 1
        out.append("UNEXPLAINED:")
        for d in real:
            out.append("   " + d)
        out.append("")
    out.append("Written and read by no step:")
    for d in wonly:
        out.append("   %-22s %s" % (d, write_only_names[d]))
    out.append("")
    out.append("Consumed by the offline data build:")
    for d in prep:
        out.append("   %-22s %s" % (d, DATAPREP_ONLY.get(d.strip("[]"),
                                                         DATAPREP_ONLY.get(d, ""))))
    out.append("")
    out.append("Framework and path-cascade entries:")
    for d in framework:
        out.append("   %-22s %s" % (d, not_code_facing.get(d.strip("[]"),
                                                           not_code_facing.get(d, ""))))
    out.append("")
    if UNWRITTEN:
        out.append("Waiting on an unwritten step file:")
        for fname in sorted(UNWRITTEN):
            got = [d for d in expected if d in set(
                m for fam in UNWRITTEN[fname] for m in expand(fam))]
            out.append("   %-26s %3d" % (fname, len(got)))
    else:
        out.append("No step file is unwritten: all sixteen are in src/, of which fifteen are nodes.")
    out.append("")

    out.append("=" * 72)
    out.append("VERDICT: " + ("PASS" if status == 0 else "FAIL"))
    out.append("=" * 72)

    write_report(out_path, chr(10).join(out))
    return status


if __name__ == "__main__":
    raise SystemExit(main())
