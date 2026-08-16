"""Audit ARGS_REGISTRY.md: does every name resolve to something real?

R2.5. Two checks, and they fail in different directions:

  A  DATA FLOW.  Every Args a file READS must be produced by an earlier
     file, or be a genuine external input. An Args read but never written
     and never delivered is a null at run time, not an error -- the skim
     simply comes back empty. The reverse, an output nothing consumes, is
     usually a step that no longer needs converting.

  B  EXISTENCE.  **A NAME IN THE REGISTRY IS NOT EVIDENCE THE DATA EXISTS.**
     The registry was written in Phase 1 by reading the Cube source, so an
     entry can name a parameter whose values are still sitting as inline
     Cube text with nothing extracting them. The conversion skill records
     this costing a real conversion two jurisdiction tables and 250
     calibrated values, discovered only when the consuming file went to read
     them. So every external input whose description names a concrete file
     is looked for on disk.

Check B reports THREE outcomes, and the middle one is the useful one:

    STAGED        in the scenario's input tree; ready to convert against
    NOT STAGED    it exists in the delivery but R2.3 did not copy it in.
                  A staging gap -- cheap to fix, and invisible until a
                  converted step reads a path that is not there
    NOT FOUND     not delivered AND not declared as any step's output.
                  **This is usually a REGISTRY gap, not a delivery gap.**
                  Before registering anything, grep the deck for a producer
                  -- and do NOT grep only for FILEO / MATO. A Cube block
                  writes files four other ways, and a registry built from
                  FILEI/FILEO alone misses every one of them:
                      PAO=            a GENERATION block's P&A output
                      PRINT FILE=     writes a formatted table
                      REPORT ... FILE= same, from a report statement
                      *copy           writes outside any block entirely
                  All nine entries this bucket first reported on SACSIM23
                  were produced by one of those, not missing at all.

Run:  python audit_args_registry.py [report-name]

The report name is an argument and an existing report is never overwritten;
see `report_out.py`. Omit it and the report is dated today.
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from report_out import report_path, write_report          # noqa: E402

REPO = r"C:\projects\SACOG\converted_model"
REGISTRY = os.path.join(REPO, "ARGS_REGISTRY.md")
# ALL THREE SCENARIO TREES, not just one. Checking a single scenario cannot
# tell a real staging gap from a file that simply does not exist for that
# year -- 2020 has no tolls.csv, ixxi.dbf, thru.dbf or raw_parcel_pnr, which
# is a DELIVERY gap already on record and not something staging can fix. The
# report says which scenarios stage each file so the two are distinguishable.
SCEN_INPUTS = [os.path.join(REPO, "scenarios", s, "input")
               for s in ("base_2020", "mtp_2035", "mtp_2050")]
DELIVERY = [r"C:\projects\SACOG\from_client", r"C:\projects\SACOG\working"]

# A description names a file when it carries one of these extensions. Kept
# explicit rather than "anything with a dot": descriptions are prose and
# contain sentence-ending periods, version numbers and `.rsc` references.
FILE_EXT = (".txt", ".csv", ".dbf", ".dat", ".mat", ".net", ".dbd", ".bin",
            ".mtx", ".rts", ".tnw", ".lin", ".properties")

# Types that are computed rather than read off disk, so an unresolved one is
# not a finding.
DERIVED_TYPES = {"int", "real", "string", "NETWORK", "Matrix"}


def parse_registry(path):
    """-> [(section, kind, args_name, type, description)] in file order."""
    out = []
    section = "(preamble)"
    kind = None
    for line in open(path, encoding="utf-8"):
        m = re.match(r"^##\s+(.+?)\s*$", line)
        if m:
            section = m.group(1)
            kind = None
            continue
        if re.match(r"^\s*#\s*Inputs", line):
            kind = "input"
            continue
        if re.match(r"^\s*#\s*Outputs", line):
            kind = "output"
            continue
        m = re.match(r"^Args\.(\[?[\w@\]]+)\s+(\S+)\s+(.*?)\s*$", line)
        if m and kind:
            out.append((section, kind, m.group(1), m.group(2), m.group(3)))
    return out


def filenames_in(desc):
    """EVERY concrete filename a description names, in order.

    A description often names BOTH the converted target and the Cube source
    it came from -- "Scenario highway network (.dbd), from ?_base.net". Taking
    only the first (or only the last) reports the highway network as unstaged
    when Highway.dbd is staged and fine. Any one of them resolving is enough.

    Cube parameterizes names with a scenario-year prefix written `?_` in the
    registry, so `?_raw_parcel.txt` is a real file under another name. The
    prefix is stripped here and the stem matched loosely below.
    """
    out = []
    for tok in re.split(r"[\s,;()]+", desc):
        t = tok.strip("`'\"").rstrip(".")
        # A BARE EXTENSION IS NOT A FILENAME. Descriptions write "(.dbd)" to
        # name a FORMAT; reading that as a file is meaningless.
        if t.lower().endswith(FILE_EXT) and re.match(r"^[\w?][\w.?@-]*\.", t):
            out.append(t)
    return out


def index_tree(roots):
    """basename(lowercased) -> one full path, for every file under roots."""
    idx = {}
    for root in roots:
        if not os.path.isdir(root):
            continue
        for dirpath, _dirs, files in os.walk(root):
            for f in files:
                idx.setdefault(f.lower(), os.path.join(dirpath, f))
    return idx


def base_name(args_name):
    """`TollSegLength@Per@` -> `TollSegLength`.

    A family is declared once with a placeholder and expanded at run time, so
    the member and the base are the same parameter. Matching them separately
    reported a family as having no producer when its base is produced.
    """
    return re.sub(r"@[^@]*@", "", args_name)


def stem_of(name):
    """`?_raw_parcel.txt` -> `raw_parcel`; `TAZ21.dbf` -> `taz21`."""
    base = os.path.basename(name)
    base = re.sub(r"^\?[_.]?", "", base)
    base = re.sub(r"^\d{4}_", "", base)
    return os.path.splitext(base)[0].lower()


def find(name, idx, stems):
    """Exact basename first, then the stem (extension and year may differ)."""
    b = os.path.basename(name).lower()
    if b in idx:
        return idx[b]
    return stems.get(stem_of(name))


def main():
    out_path = report_path(HERE, "args_registry_audit",
                           "Name it for what changed, e.g. "
                           "args_registry_audit_<date>_after_staging.")

    rows = parse_registry(REGISTRY)
    out = []
    out.append("ARGS_REGISTRY.md audit -- R2.5")
    out.append("=" * 70)
    out.append("%d entries across %d sections"
               % (len(rows), len({r[0] for r in rows})))
    out.append("")

    # ---- check A: data flow ------------------------------------------------
    produced = {}
    for section, kind, name, _t, _d in rows:
        if kind == "output":
            produced.setdefault(base_name(name), section)

    # 3. A DESCRIPTION GIVEN ONCE COVERS EVERY OCCURRENCE. The registry
    # describes a parameter where it is first declared and leaves the column
    # blank in later sections that merely read it, so resolving per-occurrence
    # reported nine PT and DaySim inputs as undescribed.
    desc_of = {}
    for _s, _k, name, _t, d in rows:
        if d and base_name(name) not in desc_of:
            desc_of[base_name(name)] = d
    # Globals and Initialization inputs are the model's external surface.
    external = {name for section, kind, name, _t, _d in rows
                if kind == "input"
                and (section.startswith("Global")
                     or section.startswith("Initialization"))}

    per_scen = []
    for d in SCEN_INPUTS:
        idx = index_tree([d])
        per_scen.append((os.path.basename(os.path.dirname(d)), idx,
                         {stem_of(k): v for k, v in idx.items()}))
    staged = {}
    for _n, idx, _s in per_scen:
        staged.update(idx)
    delivered = index_tree(DELIVERY)
    staged_stems = {stem_of(k): v for k, v in staged.items()}
    delivered_stems = {stem_of(k): v for k, v in delivered.items()}

    # THE TWO CHECKS ONLY MEAN ANYTHING TOGETHER. An input with no producing
    # step is FINE if it is delivered data -- and the registry declares
    # external inputs in whichever section READS them, not all in
    # Initialization, so "not produced" on its own flags 55 entries that are
    # simply the PT support files and the DaySim configs. The finding is an
    # input that is neither produced by a step NOR present in the delivery.
    def staged_in(fns):
        """Which scenarios stage any of these filenames."""
        return [n for n, idx, stems in per_scen
                if any(find(f, idx, stems) for f in fns)]

    buckets = {"internal": [], "staged": [], "partial": [], "not_staged": [],
               "not_found": [], "unknown": []}
    for section, kind, name, t, d in rows:
        if kind != "input":
            continue
        if base_name(name) in produced:
            buckets["internal"].append((section, name, t, d))
            continue
        d = d or desc_of.get(base_name(name), "")
        fns = filenames_in(d)
        hit_staged = [f for f in fns if find(f, staged, staged_stems)]
        hit_deliv = [f for f in fns if find(f, delivered, delivered_stems)]
        if hit_staged:
            where = staged_in(fns)
            if len(where) == len(per_scen):
                buckets["staged"].append((section, name, hit_staged[0], d))
            else:
                buckets["partial"].append(
                    (section, name, hit_staged[0], ", ".join(where)))
        elif hit_deliv:
            buckets["not_staged"].append(
                (section, name, hit_deliv[0],
                 find(hit_deliv[0], delivered, delivered_stems)))
        elif fns:
            buckets["not_found"].append((section, name, fns[0], d))
        elif t in DERIVED_TYPES or name in external:
            buckets["internal"].append((section, name, t, d))
        else:
            buckets["unknown"].append((section, name, t, d))

    consumed = {base_name(name) for _s, kind, name, _t, _d in rows
                if kind == "input"}
    orphans = sorted({(produced[n], n) for n in produced
                      if n not in consumed})

    out.append("EVERY INPUT ARGS, RESOLVED")
    out.append("-" * 70)
    out.append("  produced by an earlier step        : %d"
               % len(buckets["internal"]))
    out.append("  external, STAGED in all 3 scenarios: %d"
               % len(buckets["staged"]))
    out.append("  external, staged in SOME scenarios  : %d"
               % len(buckets["partial"]))
    out.append("  external, DELIVERED BUT NOT STAGED : %d"
               % len(buckets["not_staged"]))
    out.append("  names a file that is NOT FOUND     : %d"
               % len(buckets["not_found"]))
    out.append("  no producer and no file named      : %d"
               % len(buckets["unknown"]))
    out.append("")

    if buckets["partial"]:
        out.append("STAGED IN SOME SCENARIOS ONLY -- check the delivery before")
        out.append("calling it a gap. 2020 genuinely has no tolls.csv,")
        out.append("ixxi.dbf, thru.dbf or raw_parcel_pnr; that is a DELIVERY")
        out.append("gap on record, not something staging can fix.")
        for section, name, fn, where in buckets["partial"]:
            out.append("   %-26s %-24s staged in: %s"
                       % ("Args." + name, fn, where))
        out.append("")
    if buckets["not_staged"]:
        out.append("NOTE FIRST: a DATABASE / route-system input names its")
        out.append("CUBE SOURCE (?_base.net, ?_tranline.lin) while what is")
        out.append("staged is the CONVERTED artifact (Highway.dbd,")
        out.append("TransitRoutes.rts) under input\networks or input\transit.")
        out.append("No text links the two, so those lines are expected here")
        out.append("and are NOT staging gaps. Check them by hand; the rest of")
        out.append("this list is real.")
        out.append("")
        out.append("DELIVERED BUT NOT STAGED -- R2.3 did not copy these in.")
        out.append("A converted step reading the path finds nothing, and")
        out.append("nothing reports it. Cheap to fix; fix it before Phase 2.")
        for section, name, fn, where in buckets["not_staged"]:
            out.append("   %-26s %-24s %s" % ("Args." + name, fn, section))
            out.append("       delivered at %s" % where)
        out.append("")
    if buckets["not_found"]:
        out.append("NOT FOUND -- not delivered, and no step declares it as")
        out.append("an output. GREP THE DECK BEFORE REGISTERING: PAO=,")
        out.append("PRINT FILE=, REPORT ... FILE= and *copy all write files")
        out.append("and none is a FILEO. A registry built from FILEI/FILEO")
        out.append("under-declares outputs, which is what this bucket found.")
        for section, name, fn, d in buckets["not_found"]:
            out.append("   %-26s %-24s %s" % ("Args." + name, fn, section))
            out.append("       %s" % d)
        out.append("")
    if buckets["unknown"]:
        out.append("NO PRODUCER AND NO FILE NAMED -- the description does not")
        out.append("say what backs these, so neither check can reach them.")
        out.append("Read each one; this is where a parameter still sitting as")
        out.append("inline Cube text hides.")
        for section, name, t, d in buckets["unknown"]:
            out.append("   %-26s %-9s %s" % ("Args." + name, t, section))
            out.append("       %s" % (d or "(no description)"))
        out.append("")

    out.append("ORPHAN OUTPUTS -- written, never read: %d" % len(orphans))
    for section, name in orphans:
        out.append("   %-26s %s" % ("Args." + name, section))
    out.append("   Not automatically wrong: a report or a delivered file has")
    out.append("   no downstream consumer BY DESIGN. Read the list, do not")
    out.append("   act on the count.")
    out.append("")

    out.append("NOT CHECKED, and no linter reaches these:")
    out.append("  * whether a staged file carries the FIELDS the code will")
    out.append("    read -- that needs the converted step to exist first, and")
    out.append("    it is the OTHER half of R2.5")
    out.append("  * whether a name is the RIGHT name for what the step wants")
    out.append("  * whether a file resolved by STEM is really the same file:")
    out.append("    a `?_` year prefix and a changed extension both match")
    out.append("    loosely here, on purpose, to avoid false alarms")

    write_report(out_path, "\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
