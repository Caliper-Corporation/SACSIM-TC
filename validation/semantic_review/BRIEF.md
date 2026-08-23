# Semantic review brief -- SACSIM23 Cube to TransCAD conversion

**This is ROADMAP Phase 6, item R6.2.** Read it in full before you start.
It has never been run on any file. You are reviewing ONE file.

## What you are doing, and what you are NOT doing

You read the Cube Voyager source block and the GISDK macro side by side and
answer one question: **does this code produce the same mathematical result as
the Cube code?**

**READ THE CUBE FIRST, ALL OF IT, BEFORE YOU OPEN THE `.rsc`.** This is not a
style point. If you read the GISDK first you will be checking whether the
conversion is self-consistent, which it is, instead of whether it matches its
source. Establish what the Cube block computes on its own terms, write that
down for yourself, and only then look at what was written.

**DO NOT MODIFY ANY FILE except your own report.** Not the `.rsc`, not the
register, not the parameters. You are a reviewer. If something is wrong, you
report it; someone else decides and edits.

**Do not run the model.** Do not run TransCAD. You may compile a snippet with
`python C:\Users\kyle\.claude\skills\gisdk\scripts\gisdk_native.py compile -c "..."`
if you need to settle whether a GISDK function exists or what arity it takes.
You may read `.bin` tables with
`python C:\Users\kyle\.claude\skills\gisdk\scripts\ffb.py info <file.bin>` if a
field name or a data value would settle a question.

## The conversion's governing rule, which changes what counts as a finding

**The goal is faithful reproduction, DEFECTS INCLUDED.** A silently corrected
defect is indistinguishable from a conversion error once outputs differ. So:

- Cube does something that looks wrong and the GISDK reproduces it -> **NOT a
  finding.** That is the project working as designed.
- Cube does something that looks wrong and the GISDK CORRECTED it -> **that IS
  a finding, and a serious one.** Report it as an ERROR.
- The GISDK does something Cube does not, or omits something Cube does ->
  finding, unless the register already explains it.

## CHECK THE REGISTERS BEFORE YOU REPORT ANYTHING

Most differences you will find are already known, deliberate, and documented.
Reporting them again is noise that buries the real findings.

- `C:\projects\SACOG\converted_model\DEFECT_REGISTER.md` -- source defects
  reproduced on purpose (`D-*`), conversion substitutions (`S-*`), inert
  mechanisms (`I-*`). 94 entries.
- `C:\projects\SACOG\converted_model\UPGRADES.md` -- deliberate changes that
  cannot alter a number (`U-*`). 20 entries.

**The `.rsc` file's own header block lists the register ids that apply to it.**
Start there, then grep the registers for the ids and read them.

If you find a difference that IS registered but the register's DESCRIPTION of
it is wrong, or its stated magnitude does not match what you can see in the
code, **that is a finding.** A wrong entry in the register is worse than no
entry: it makes a real difference look accounted for. One such error was found
on 2026-08-23 (D-01, retired on evidence from a file the step does not read),
and it had stood for eight days.

## What to check, in this order

1. **Every formula, coefficient, conditional and accumulator.** Flag any term
   dropped, changed, added, or reordered where order matters.
2. **Inclusive ranges.** Cube's `IF (X = 5-8)` is MEMBERSHIP, not subtraction,
   and `IF (X = 1,3,7)` is list membership. Every mistranslation is silent.
   `C:\projects\SACOG\converted_model\analysis\INCLUSIVE_RANGES.md` catalogues
   the 30 in this deck; check the ones in your line range against the code, and
   report any the sweep missed.
3. **`RECO` bare names.** Cube lets the `RO.` prefix be dropped, so a line that
   looks like a scratch variable writes an output COLUMN. The rule: a bare name
   binds to the output field only when (a) no `RECI` variable carries the same
   name AND (b) `RO.name` appears NOWHERE in the script. Check both conditions
   against the block's `FIELDS=` list and its `RECI`. Getting this wrong is a
   whole blank column or a whole wrong column.
4. **Loop structure.** Cube processes records one at a time; the GISDK is
   vectorized. Does the vectorized form handle the same IF / ELSEIF / ELSE set,
   in the same order, with the same fall-through?
5. **Edge cases.** Division-by-zero guards; Cube's silent treatment of missing
   as 0; boundary conditions (first and last zone, internal vs external); the
   special zones (airport, truck generators, gateways). **Cube's `ARRAY` is
   ZERO-FILLED and reads index 0 as 0; GISDK's `dim` is NULL-filled and raises
   on index 0.** Both differences change ported logic silently.
6. **Matrix indexing.** Cube uses zone numbers; GISDK uses named indices. Are
   the right zones included and excluded? Zones 1-30 are external stations in
   this model and 31+ internal.
7. **Period and direction loops.** Same nine highway periods (`h07 h08 h09 md5
   h15 h16 h17 ev2 n11`), same five transit periods (`am4 md6 pm3 ev2 ni9`),
   same three VOT classes? One Cube link attribute becomes an AB/BA PAIR, so
   every exclusion and every attribute test doubles -- check both directions
   are handled.
8. **Constants.** Every hardcoded number in your Cube range must appear
   somewhere: in the macro, or in
   `C:\projects\SACOG\converted_model\src\flow_chart\sacsim23.parameters`. A
   number that appears in neither is a dropped coefficient. This is R6.1's
   constants cross-check and it has also never been run, so do it here.

## WHAT THE FIRST WAVE OF THIS REVIEW FOUND, added 2026-08-23

Three files have been reviewed. Two lessons generalise and you should apply
both to yours.

**1. GREP YOUR FILE FOR `= null` ON AN ACCUMULATOR. It has been wrong three
times out of three.** The pattern is

```gisdk
out = null
for ... do
    term = <something that is a VECTOR>
    if out = null then out = term else out = out + term      // WRONG
end
```

`out` holds a Vector after the first pass, `if out = null` is then an
ELEMENTWISE comparison yielding a vector of flags, and `if` reads that vector
as TRUE. So it REPLACES on every pass and the "sum" is its LAST term alone.
Found in `PostProcess.rsc` (a daily total that was one period of nine), in
`ExternalModel.rsc` (three gravity size terms that were one rate of eleven,
four and twelve), and it is the same trap that once skipped 786 records while
reporting success.

Run `grep -n "= null then" <your file>` and inspect EVERY hit. Then decide
what the accumulator HOLDS. A Vector or a matrix currency is the bug. A
scalar, a Table object or a plain array is fine -- `PostProcess.rsc:196`
accumulates Table objects through the same shape and is correct, proven by its
output row count, so do not report a hit without establishing the type.

**2. A RETIRED or RETRACTED register entry may have been fixed in ONE file and
not the others.** `HighwaySkimming.rsc` was found still carrying the code S-14
was retracted for, while `Initialization.rsc` already had the corrected form
and the parameters the fix needs already existed. When your file's header
cites a RETIRED, RETRACTED or NARROWED entry, check that the code actually
reflects the resolution rather than the original.

## Two GISDK traps that have already cost this project real runs

Both compile clean and neither raises anything. If you see either, it is an
ERROR.

- **`if v = null` where `v` may be a VECTOR is not a null test.** It is an
  ELEMENTWISE comparison yielding a vector of flags, which `if` then reads as
  TRUE. So the guarded branch runs unconditionally. Found twice: once skipping
  every one of 786 records while reporting success, and once on 2026-08-23
  making an accumulator REPLACE instead of add, which reported a daily total
  that was one period out of nine.
- **A second `AddFields` call on a populated table can NULL what an earlier one
  wrote.** One `AddFields` per table.

## Your report

Write it to
`C:\projects\SACOG\converted_model\validation\semantic_review\semantic_<FileStem>_2026-08-23.md`
where `<FileStem>` is the `.rsc` name without extension, e.g.
`semantic_AirportModel_2026-08-23.md`.

Structure:

```
# Semantic review -- <File>.rsc

Cube source: RUN_sacsim23_2035_AO181_pricing.s lines <range>
Reviewed <date>. Register ids already covering this file: <list>

## Verdict
<one paragraph: how many ERRORs, WARNINGs, NOTEs, and whether the file
faithfully reproduces its Cube blocks>

## Block-by-block
### <Cube line range> -- <MSG or description> -> <macro name>
<what the Cube block computes, in your own words, from reading the Cube>
<what the macro does>
<agree / differ, and how>

## Findings
### F1 [ERROR|WARNING|NOTE] <one-line title>
**Cube** (`<file>` line N):
```
<the exact lines>
```
**GISDK** (`<file>.rsc` line N):
```
<the exact lines>
```
**What differs**: ...
**What it costs**: ... (a number if you can get one, "unquantified" if not)
**Registered?**: <register id, or "no">
**Suggested fix**: ...
```

Severity, and be strict about it:

- **ERROR** -- wrong result or a runtime failure: a wrong formula, a dropped
  term, a swapped sign, a wrong loop bound, a mistranslated membership test, a
  Cube defect silently CORRECTED, a missing `obj.Run()`, an Args name that
  cannot resolve.
- **WARNING** -- incomplete or divergent in a way that affects results: a
  missing edge case, an unhandled boundary, a hardcoded value that should be a
  parameter, a coefficient that reaches the code by a different route than the
  source's.
- **NOTE** -- correct, but undocumented or relying on a simplification worth
  recording. No code change needed.

**If you find nothing, say so plainly and show your work anyway** -- the
block-by-block section is the evidence that the review happened. A report that
says "looks fine" without walking the blocks is worth nothing.

## Return value

Your final message is read by the conductor, not by a human. Return:

- the report file path
- counts: ERRORs, WARNINGs, NOTEs
- a ONE-LINE title for each ERROR and WARNING (not the NOTEs)
- anything that blocked you from completing the review

Nothing else. Do not restate the report.

## Where everything is

| | |
|---|---|
| Cube master script | `C:\projects\SACOG\working\SACSIM23.00.01.beta.02_2035\run_folder\RUN_sacsim23_2035_AO181_pricing.s` |
| the three companion `.S` scripts | same folder |
| converted code | `C:\projects\SACOG\converted_model\src\*.rsc` |
| parameters | `C:\projects\SACOG\converted_model\src\flow_chart\sacsim23.parameters` |
| Args registry | `C:\projects\SACOG\converted_model\ARGS_REGISTRY.md` |
| block map (line ranges, I/O per block) | `C:\projects\SACOG\converted_model\analysis\BLOCK_MAP.md` |
| defect register | `C:\projects\SACOG\converted_model\DEFECT_REGISTER.md` |
| upgrades | `C:\projects\SACOG\converted_model\UPGRADES.md` |
| inclusive ranges | `C:\projects\SACOG\converted_model\analysis\INCLUSIVE_RANGES.md` |
| project intro and conventions | `C:\projects\SACOG\CLAUDE.md` |

**Cube keyword semantics: do not state a default or a behaviour from recall.**
Bentley's whole CUBE help is mirrored at
`C:\Users\kyle\.claude\skills\cube-to-transcad\references\data\bentley\`, with
a keyword index at `...\references\data\bentley_keyword_index.md`. Grep the
index, then open the file it names. A guessed Cube default is the easiest way
to file a wrong finding.

**GISDK API semantics**: `C:\Users\kyle\.claude\skills\gisdk\references\`. The
router is `INDEX.md`; exact signatures are in `data\classes.tier1.md` and
`data\functions.tier1.md`. The syntax traps are in
`language\syntax_primer.md` and it is worth reading before you judge any GISDK
line as wrong.

## Conventions for your report

- **No em-dashes.** Use `--`, commas, colons or separate sentences. Absolute.
- Quote both sides. A finding without the two code blocks cannot be acted on.
- Cite line numbers on both sides.
