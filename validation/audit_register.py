"""Audit the three registers against the code they describe.

WHY THIS EXISTS
---------------
The Phase 6 semantic review of 2026-08-23 raised 29 warnings. **Eleven of them
were the register being wrong about the code, not the code being wrong.** One
of the eleven, S-15, asserted that the bike step blanked every one of its six
matrix cores correctly. It did not -- that was D-31, a live defect -- and
anyone auditing the conversion by reading the register would have confirmed a
broken mask as correct behaviour.

Nothing checked the registers. `audit_parameters.py` checks `.parameters`
against the code and reads neither `ARGS_REGISTRY.md` nor
`DEFECT_REGISTER.md`. Eleven wrong claims in one review is a missing tool, not
bad luck.

WHAT THIS CAN AND CANNOT CATCH, STATED UP FRONT
------------------------------------------------
It checks CITATIONS, not claims. A register entry is prose plus references,
and only the references are mechanical:

    CATCHES     a named macro that no longer exists or was renamed
                a file:line citation off the end of its file
                an `Args.` name that is not declared
                an `AB_`/`BA_` field the code never builds
                a quoted code block that appears in neither the deck nor the
                converted code
                a module file that does not exist
                an entry with no Status or no Priority

    DOES NOT    S-15's actual error. "The bike step blanks every core" is a
    CATCH       sentence about behaviour with no citation in it, and no tool
                short of a semantic review reads that. The defence against
                that class is R6.2 and `semantic_review\\BRIEF.md`.

So a PASS here means the registers point at things that exist. It does not
mean they describe them correctly. Do not let it stand in for a review.

WHY A QUOTED BLOCK IS A WARNING AND NOT A FAILURE
--------------------------------------------------
Register entries quote three different things in fenced blocks: Cube source,
converted GISDK, and illustrative shapes that were never anyone's code (a
proposed fix, a table of numbers, a log excerpt). Only the first two are
locatable, so an unlocated block is reported and counted but does not fail the
audit -- except a block explicitly tagged ```gisdk, which claims to BE the
converted code and must be findable in it.

Whitespace and line breaks are normalised before matching, because a register
quote is routinely re-indented to sit inside a bullet.

Run:  python audit_register.py [report-name]

The report name is an argument and an existing report is never overwritten;
see `report_out.py`. Omit it and the report is dated today.
"""

import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from report_out import report_path, write_report          # noqa: E402

REPO = os.path.dirname(HERE)
ROOT = os.path.dirname(REPO)

REGISTERS = [
    os.path.join(REPO, "DEFECT_REGISTER.md"),
    os.path.join(REPO, "UPGRADES.md"),
    os.path.join(REPO, "ARGS_REGISTRY.md"),
]
# `validation` is in this list because register entries cite the checkers as
# their evidence, and a checker that has been renamed is the same broken
# citation as a renamed macro.
SRC_DIRS = [os.path.join(REPO, "src"), os.path.join(REPO, "dataprep"),
            os.path.join(REPO, "validation"), os.path.join(REPO, "vdf")]
PARAMETERS = os.path.join(REPO, "src", "flow_chart", "sacsim23.parameters")
# The 2035 master script. The 2050 one differs by a single line
# (`auto_cost_per_mile`), so either serves as "the deck" for a line citation.
DECK = os.path.join(ROOT, "working", "SACSIM23.00.01.beta.02_2035", "run_folder",
                    "RUN_sacsim23_2035_AO181_pricing.s")

# A backticked string is treated as a MACRO NAME only if its first word is a
# prefix the code itself uses at least this many times. Deriving the prefixes
# from the code rather than listing them means a new step file's macros are
# covered the day they are written, and it keeps ordinary backticked prose
# ("Highway Skimming", a step name) out of the check unless it collides.
MIN_PREFIX_USES = 5

# A fenced block shorter than this is a fragment -- a single keyword, a column
# name, a two-token expression -- and matching it proves nothing.
MIN_BLOCK_CHARS = 40

# A CITATION TO SOMETHING THAT NO LONGER EXISTS IS CORRECT WHEN THE ENTRY IS
# SAYING SO. U-13 names the six per-file `EM Zone IDs` copies it replaced;
# U-16, U-17 and U-19 name the Args they retired. Those are the entries doing
# their job. The words below, found in the same paragraph as the citation,
# move it out of the failure list and into a section of its own -- where it
# stays visible, because "the entry says it is gone" is itself a claim.
GONE_WORDS = ("retire", "no longer", "was removed", "is removed", "replaced",
              "deleted", "renamed", "was gone", "is gone", "dropped",
              "not created", "never created", "does not exist", "superseded",
              "merge", "consolidat",
              # This project's own idioms for "it went away", collected from
              # the entries that use them rather than invented.
              "nothing behind it", "was a duplicate", "read by no block",
              "is not read", "not bound", "unbound")

# A block carrying one of these is a SHAPE, not a quotation: a family name
# standing in for nine periods, a Cube token, an elision. Matching it against
# the code would fail on every correct entry.
PLACEHOLDERS = ("<", "@", "...")


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def norm(text):
    """Collapse to a single space-separated line, for whitespace-blind search."""
    return " ".join(text.split())


def load_code():
    r"""Every converted source file, as {path: text}.

    THIS FILE IS EXCLUDED FROM ITS OWN SCAN, and that is not tidiness. The
    self-test below plants a field name and a code block that must be found
    NOWHERE -- and `validation\` is in the search path, so on the first run
    the planted names were found in this file's own SELFTEST string and two of
    the six planted faults went uncaught. A checker that reads itself cannot
    plant a negative.
    """
    out = {}
    me = os.path.abspath(__file__)
    for d in SRC_DIRS:
        for pat in ("*.rsc", "*.py"):
            for f in glob.glob(os.path.join(d, pat)):
                if os.path.abspath(f) == me:
                    continue
                out[f] = read(f)
        for f in glob.glob(os.path.join(d, "*", "*.rsc")):
            out[f] = read(f)
    return out


def macro_names(code):
    names = set()
    for text in code.values():
        names.update(re.findall(r'^\s*Macro\s+"([^"]+)"', text, re.M))
    return names


def macro_prefixes(names):
    counts = {}
    for n in names:
        head = n.split()[0]
        counts[head] = counts.get(head, 0) + 1
    return {h for h, c in counts.items() if c >= MIN_PREFIX_USES}


def declared_args(text):
    return set(re.findall(r"Args\.(\[[^\]]+\]|[A-Za-z_][A-Za-z_0-9]*)\s*=", text))


def field_vocabulary(code):
    """Every field-name segment the code builds, however it builds it.

    Three shapes, and all three are in use:
        lyr.(d + "_FFTIME")                    -> _FFTIME
        lyr.(d + "_" + per + "_AOCOST")        -> _AOCOST
        "AB_CAPCLASS" as a literal             -> _CAPCLASS
    """
    vocab = set()
    for text in code.values():
        vocab.update(s.upper() for s in re.findall(r'"_([A-Za-z_0-9]+)"', text))
        vocab.update(s.upper() for s in re.findall(r'"(?:AB|BA)_([A-Za-z_0-9]+)"', text))
        vocab.update(s.upper() for s in re.findall(r'\[(?:AB|BA)_([A-Za-z_0-9 ]+)\]', text))
    return vocab


# ---------------------------------------------------------------------------
# Entry parsing. An entry is a heading carrying an id, plus everything up to
# the next heading at the same or a higher level.
# ---------------------------------------------------------------------------
ENTRY_RE = re.compile(r"^(#{2,3})\s+((?:D|S|I|U)-\d{2})\s*--\s*(.+)$", re.M)


def parse_entries(path):
    return parse_text(read(path), os.path.basename(path))


# ARGS_REGISTRY.md has no id-numbered entries: it is one section per step
# file. Sectioning it on its `## ` headings gives the same per-unit reporting
# and, more to the point, gets its Args and macro names CHECKED -- the
# semantic review found its Utilities section wrong about the code, and a file
# that parses to zero entries is a file nothing looks at.
SECTION_RE = re.compile(r"^##\s+(.+)$", re.M)


def parse_text(text, name):
    hits = list(ENTRY_RE.finditer(text))
    if not hits:
        return parse_sections(text, name)
    entries = []
    for i, m in enumerate(hits):
        end = hits[i + 1].start() if i + 1 < len(hits) else len(text)
        entries.append({
            "file": name,
            "id": m.group(2),
            "title": m.group(3).strip(),
            "line": text[:m.start()].count(chr(10)) + 1,
            "body": text[m.start():end],
        })
    return entries


def parse_sections(text, name):
    hits = list(SECTION_RE.finditer(text))
    entries = []
    for i, m in enumerate(hits):
        end = hits[i + 1].start() if i + 1 < len(hits) else len(text)
        entries.append({
            "file": name,
            "id": m.group(1).strip()[:12],
            "title": m.group(1).strip(),
            "line": text[:m.start()].count(chr(10)) + 1,
            "body": text[m.start():end],
            "sectioned": True,
        })
    return entries


def fenced_blocks(body):
    return re.findall(r"```(\w*)\n(.*?)```", body, re.S)


def check_entries(entries, code, macros, prefixes, args, vocab, deck, out):
    code_norm = {p: norm(t) for p, t in code.items()}
    deck_norm = norm(deck)
    deck_lines = deck.count(chr(10)) + 1

    problems = []
    unlocated = []
    historical = []
    seen_ids = {}

    def says_gone(body):
        """Does this entry record a removal?

        Scoped to the whole ENTRY and not to the paragraph, because the
        removal is routinely stated one paragraph after the names -- U-13
        lists the six copied helpers, then says in the next breath that they
        are now one definition each. Over-matching here is cheap: a suppressed
        citation still appears, under HISTORICAL, where it can be read.
        """
        low = body.lower()
        return any(w in low for w in GONE_WORDS)

    for e in entries:
        eid, body, where = e["id"], e["body"], "%s:%d" % (e["file"], e["line"])

        # -- duplicate ids ------------------------------------------------
        if eid in seen_ids:
            problems.append((eid, where, "id also used at " + seen_ids[eid]))
        else:
            seen_ids[eid] = where

        # -- Status and Priority ------------------------------------------
        # UPGRADES entries carry no Priority by design: an upgrade that could
        # change a number would be a register entry instead.
        if e.get("sectioned"):
            pass
        elif "**Status**" not in body and e["file"] != "UPGRADES.md":
            problems.append((eid, where, "no **Status**"))
        if (not e.get("sectioned") and "**Priority**" not in body
                and e["file"] != "UPGRADES.md"):
            problems.append((eid, where, "no **Priority**"))

        # -- module files exist -------------------------------------------
        for mod in re.findall(r"\*\*Module\*\*:\s*(.+)", body):
            for name in re.findall(r"([A-Za-z_0-9]+\.(?:rsc|py))", mod):
                if not any(os.path.basename(p) == name for p in code):
                    problems.append((eid, where, "Module names %s, which is "
                                                 "not in src\\ or dataprep\\" % name))

        # -- file:line and "file lines N" citations ------------------------
        cites = re.findall(r"`?([A-Za-z_0-9]+\.rsc)`?:(\d+)", body)
        cites += re.findall(r"`([A-Za-z_0-9]+\.rsc)`[^.\n]{0,40}?lines? (\d+)", body)
        for name, num in cites:
            match = [p for p in code if os.path.basename(p) == name]
            if not match:
                problems.append((eid, where, "cites %s:%s and there is no "
                                             "such file" % (name, num)))
                continue
            n_lines = code[match[0]].count(chr(10)) + 1
            if int(num) > n_lines:
                problems.append((eid, where, "cites %s:%s and that file has %d "
                                             "lines" % (name, num, n_lines)))

        # -- deck line citations -------------------------------------------
        for num in re.findall(r"(?:master script|deck)[^.\n]{0,24}?lines? (\d+)", body):
            if int(num) > deck_lines:
                problems.append((eid, where, "cites deck line %s and the deck "
                                             "has %d lines" % (num, deck_lines)))

        # -- macro names ----------------------------------------------------
        for cand in re.findall(r"`([A-Z][A-Za-z0-9]*(?: [A-Za-z0-9]+){1,6})`", body):
            if cand.split()[0] not in prefixes:
                continue
            if cand in macros:
                continue
            msg = 'names macro "%s", which no file defines' % cand
            if says_gone(body):
                historical.append((eid, where, msg))
            else:
                problems.append((eid, where, msg))

        # -- Args names ------------------------------------------------------
        for cand in set(re.findall(r"Args\.(\[[^\]]+\]|[A-Za-z_][A-Za-z_0-9]*)", body)):
            if cand in args:
                continue
            # A family is cited with its expansion token in place: HwySkim@Per@V@N@,
            # HwyNet<per>. Accept it if any declared name starts with the stem.
            # Three characters, because `Args.Veh@Per@` is a real family and
            # its stem is `Veh`.
            stem = re.split(r"[@<]", cand)[0]
            if len(stem) >= 3 and any(a.startswith(stem) for a in args):
                continue
            msg = "cites Args.%s, which .parameters does not declare" % cand
            if says_gone(body):
                historical.append((eid, where, msg))
            else:
                problems.append((eid, where, msg))

        # -- AB_ / BA_ field names --------------------------------------------
        for cand in set(re.findall(r"`(?:AB|BA)_([A-Za-z_0-9@<>]+)`", body)):
            seg = re.split(r"[@<]", cand)[-1].lstrip(">@_")
            seg = seg.split("_")[-1].upper()
            if seg and seg not in vocab:
                problems.append((eid, where, "names field AB_%s and no file "
                                             "builds a '_%s' segment"
                                             % (cand, seg)))

        # -- quoted blocks ------------------------------------------------------
        for lang, block in fenced_blocks(body):
            nb = norm(block)
            if len(nb) < MIN_BLOCK_CHARS:
                continue
            in_code = any(nb in t for t in code_norm.values())
            in_deck = nb in deck_norm
            if in_code or in_deck:
                continue
            if any(t in nb for t in PLACEHOLDERS):
                continue
            # A ```gisdk block that is not in the code is a FAILURE only where
            # the entry claims the code currently reads that way. An entry
            # whose status is FIXED or RETIRED quotes what the code USED to
            # say, on purpose, and that quote is the evidence.
            claims_now = re.search(r"\*\*Status\*\*:\s*(REPRODUCED|PENDING)", body)
            if lang == "gisdk" and claims_now:
                problems.append((eid, where, "a ```gisdk block is not in any "
                                             "converted file: " + nb[:70]))
            else:
                unlocated.append((eid, where, nb[:90]))

    return problems, unlocated, historical


SELFTEST = """
## D-97 -- A planted entry with six broken citations

**Status**: REPRODUCED | **Priority**: 1 | **Module**: NoSuchFile.rsc

It cites `HighwayAssignment.rsc`:999999, names `HA Nonexistent Thing`, reads
Args.NotAParameterAtAll, writes `AB_NOTAFIELDATALL`, and quotes code that is
in no file:

```gisdk
lyr.(d + "_NOTAFIELDATALL") = 42 * this_is_not_in_any_converted_file
```

## D-96 -- A planted entry that is entirely correct

**Status**: REPRODUCED | **Priority**: 1 | **Module**: HighwayAssignment.rsc

`HA Run Assignment` reads Args.HwyVDF and the layer's `AB_FFTIME`.

## D-95 -- A planted broken citation inside an entry that records a removal

**Status**: REPRODUCED | **Priority**: 3 | **Module**: HighwayAssignment.rsc

`HA Nonexistent Thing` was retired, and so was Args.NotAParameterAtAll.
"""


def selftest(code, macros, prefixes, args, vocab, deck):
    """Plant the faults and prove each one is caught.

    A checker that has only ever been run against correct data cannot tell
    "nothing is wrong" from "the comparison is broken", and this one has a
    regex behind every check -- six of them, each able to silently match
    nothing. `vdf_engine_check.py` carries the same discipline for the same
    reason.
    """
    entries = parse_text(SELFTEST, "SELFTEST")
    problems, unlocated, historical = check_entries(
        entries, code, macros, prefixes, args, vocab, deck, None)

    planted = [p for p in problems if p[0] == "D-97"]
    clean = [p for p in problems if p[0] == "D-96"]
    suppressed = [h for h in historical if h[0] == "D-95"]

    lines = ["self-test: %d planted faults caught on D-97, %d false alarms on "
             "D-96" % (len(planted), len(clean))]
    for eid, _where, msg in planted:
        lines.append("   caught  %s" % msg)
    if clean:
        for eid, _where, msg in clean:
            lines.append("   FALSE ALARM on the correct entry: %s" % msg)
    lines.append("   D-95: %d citation(s) suppressed into HISTORICAL by the "
                 "word 'retired'." % len(suppressed))
    lines.append("   THAT IS THE DOCUMENTED COST of scoping the suppressor to")
    lines.append("   the whole entry: a genuinely broken citation inside an")
    lines.append("   entry that records a removal is listed, not failed. Read")
    lines.append("   the HISTORICAL section; it is not decoration.")

    ok = len(planted) >= 5 and not clean and len(suppressed) >= 1
    lines.append("self-test: %s" % ("PASS" if ok else "FAIL -- the checks are "
                                    "not doing what this report claims"))
    return ok, lines


def main():
    out_path = report_path(HERE, "register_audit",
                           hint="e.g. register_audit_<date>_after_d37.txt")

    code = load_code()
    macros = macro_names(code)
    prefixes = macro_prefixes(macros)
    args = declared_args(read(PARAMETERS))
    vocab = field_vocabulary(code)
    deck = read(DECK) if os.path.exists(DECK) else ""

    entries = []
    for r in REGISTERS:
        entries += parse_entries(r)

    st_ok, st_lines = selftest(code, macros, prefixes, args, vocab, deck)

    problems, unlocated, historical = check_entries(entries, code, macros,
                                                   prefixes, args, vocab,
                                                   deck, None)

    L = []
    A = L.append
    A("register audit -- do the registers point at things that exist?")
    A("=" * 72)
    A("")
    A("%d entries read from %d files" % (len(entries), len(REGISTERS)))
    for r in REGISTERS:
        A("   %-24s %d" % (os.path.basename(r),
                           len([e for e in entries if e["file"] == os.path.basename(r)])))
    A("")
    A("checked against %d code files, %d macros, %d declared Args, "
      "%d field segments" % (len(code), len(macros), len(args), len(vocab)))
    A("deck: %s" % ("%d lines" % (deck.count(chr(10)) + 1) if deck
                    else "NOT FOUND -- deck line citations were not checked"))
    A("")

    A("-" * 72)
    A("SELF TEST -- can this tool fail?")
    A("-" * 72)
    for line in st_lines:
        A("   " + line)
    A("")

    A("-" * 72)
    A("BROKEN CITATIONS")
    A("-" * 72)
    if not problems:
        A("   none.")
    for eid, where, msg in problems:
        A("   %-6s %-28s %s" % (eid, where, msg))
    A("")

    A("-" * 72)
    A("HISTORICAL CITATIONS -- named, absent, and the entry says so")
    A("-" * 72)
    A("An entry that records a removal has to name what it removed. These are")
    A("citations to things the code no longer has, in paragraphs that say as")
    A("much. They are listed rather than hidden: 'the entry says it is gone' is")
    A("itself a claim, and a WRONG one reads exactly like a right one here.")
    A("")
    if not historical:
        A("   none.")
    for eid, where, msg in historical:
        A("   %-6s %-28s %s" % (eid, where, msg))
    A("")

    A("-" * 72)
    A("QUOTED BLOCKS FOUND IN NEITHER THE DECK NOR THE CODE")
    A("-" * 72)
    A("Expected, and not a failure: entries quote proposed fixes, log excerpts,")
    A("numeric tables and illustrative shapes as well as real source. Read this")
    A("list when an entry's evidence matters -- a block that claims to be quoted")
    A("code and is not findable is the drift this tool is looking for.")
    A("")
    if not unlocated:
        A("   none.")
    for eid, where, snippet in unlocated:
        A("   %-6s %-28s %s" % (eid, where, snippet))
    A("")

    A("=" * 72)
    if not st_ok:
        verdict = "FAIL -- the SELF TEST failed, so nothing below means anything"
    elif problems:
        verdict = "FAIL -- %d broken citation(s)" % len(problems)
    else:
        verdict = "PASS"
    A("VERDICT: %s" % verdict)
    A("=" * 72)
    A("")
    A("A PASS means the registers point at things that exist. It does not mean")
    A("they describe them correctly: a wrong sentence with no citation in it is")
    A("invisible here, and that is exactly what S-15 was. R6.2 is what catches")
    A("that, and this tool does not replace it.")

    write_report(out_path, chr(10).join(L))
    return 0 if (st_ok and not problems) else 1


if __name__ == "__main__":
    sys.exit(main())
