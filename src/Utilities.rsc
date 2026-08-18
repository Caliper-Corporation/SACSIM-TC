// ===========================================================================
// Utilities.rsc -- the helpers every model-step file needs
//
// Args: converted_model\ARGS_REGISTRY.md, "Utilities.rsc".
//
// WHY THIS FILE EXISTS
// ---------------------
// Six step files were written before there was anywhere shared to put a
// helper, so each grew its own copy of the same four macros under its own
// prefix -- `EM Zone IDs`, `AM Zone IDs`, `AD Zone IDs`, and so on. By the
// seventh file that was 25 definitions of four things, and the copies had
// already started to drift:
//
//   `Init Zone IDs` and `Hwy Zone IDs` still passed
//   `SortVector(ids, {Order: "Ascending"})`. `SortVector` has NO `Order`
//   option -- only `Omit Missing` and `Unique` -- so the argument was
//   silently ignored. It happened to be right, because `SortVector` ascends
//   anyway, which is exactly the shape of drift nobody notices.
//
//   `Init Frame By Zone` wrote `Vector(n, "Double", {Constant: 0})` where
//   the other four wrote `{{"Constant", 0}}`. Both work here because
//   `Constant` is single valued, but the positional form is the one that
//   stays correct if an option ever takes two values, and one spelling
//   across the model is worth more than the argument.
//
// Neither difference changed a number. That is the point: a helper that
// drifts silently is a helper nobody re-reads, and the next drift will not
// be harmless.
//
// WHAT IS DELIBERATELY *NOT* HERE
// --------------------------------
// - **`* Require Fields`** stays per file. Its whole job is to raise an error
//   naming the MODULE, and folding it here would replace six specific
//   messages with one generic one. Three lines duplicated six times is the
//   cheaper half of that trade.
// (`* Time Core` USED to be listed here as deliberately per-file, on the
// grounds that `ExternalModel`'s and `AuxiliaryDemand`'s versions "search
// different core-name lists against different skims". That was simply untrue
// -- they searched the SAME list, `Time` / `CongTime` / `TravelTime`, and no
// skim this model writes carries any of those names, so BOTH were dead code
// that could only ever throw. They are now one `Model Auto Time Core` below.
//
// Worth keeping the story: the wrong note is part of why the bug survived a
// file-by-file review. It asserted a difference that justified not looking at
// the two together, and the difference did not exist. A comment claiming two
// things differ is a claim to CHECK, not a reason to skip the check.)
//
// A NEW helper that more than one step file needs belongs here on its FIRST
// duplication, not its fifth.
// ===========================================================================


// ---------------------------------------------------------------------------
// "h07" -> "H07", "md5" -> "Md5". The Args registry spells a period suffix
// with a leading capital, so every `Args.("HwySkim" + suffix + ...)` lookup
// goes through this.
// ---------------------------------------------------------------------------
Macro "Model Period Suffix" (per)
    Return(Upper(Left(per, 1)) + Right(per, 2))
endMacro


// ---------------------------------------------------------------------------
// The zone ids: the centroid nodes of the working network, ascending. This is
// where Cube's `log var=_zones` comes from, and it is what every token
// `RUN PGM=NETWORK` in the deck exists to fetch (U-06).
//
// Note there is no `{Order: "Ascending"}` on the sort. `SortVector` takes
// `Omit Missing` and `Unique` and nothing else; it ascends by default.
//
// **THIS RETURNS A VECTOR, AND `Matrix.CreateFromArrays` WILL NOT TAKE ONE.**
// Wrap it in `V2A()` at every `RowIDs:` / `ColIDs:`. The failure is a runtime
// "Invalid inputs to method 'CreateFromArray'" that names neither the option
// nor the type, and it cost a 2.5-minute run to locate. Three of the five
// call sites in this model shipped without the wrapper.
//
// It stays a vector because that is what its other consumers want: element
// indexing, `.length`, and arithmetic against other zone vectors all work on
// it directly, and converting here would push a `A2V` onto those instead.
// ---------------------------------------------------------------------------
Macro "Model Zone IDs" (Args)
    nodes = CreateObject("Table", {FileName: Args.Links, LayerType: "Node"})
    n = nodes.SelectByQuery({SetName: "centroids",
                             Filter: "[Zone Centroid] = 'Y'"})
    if n = 0
        then Throw("Model Zone IDs: the network has no centroid nodes. " +
                   "Everything zonal downstream depends on this.")
    ids = SortVector(nodes.ID)
    nodes.ChangeSet()
    Return(ids)
endMacro


// ---------------------------------------------------------------------------
// A zonal table covers only the zones it has records for. Cube's zonal data
// reader returns ZERO for a zone with no record, which is what makes a
// 30-record gateway table usable as a filter over 2,315 zones. A zone with
// nothing in it must therefore come back as a zero rather than as a gap.
//
// `keys` is the table's zone column and `values` an array of its data
// columns; the return is an array of full-length zone vectors in the same
// order.
// ---------------------------------------------------------------------------
Macro "Model Frame By Zone" (zone_ids, keys, values)
    n_zone = zone_ids.length
    max_zone = r2i(zone_ids[n_zone])

    dim slot[max_zone]
    for i = 1 to keys.length do
        k = keys[i]
        if k = null then continue
        k = r2i(k)
        if k >= 1 and k <= max_zone then slot[k] = i
    end

    out = null
    for c = 1 to values.length do
        v = Vector(n_zone, "Double", {{"Constant", 0}})
        src = values[c]
        for z = 1 to n_zone do
            i = slot[r2i(zone_ids[z])]
            if i <> null then v[z] = nz(src[i])
        end
        out = out + {v}
    end
    Return(out)
endMacro


// ---------------------------------------------------------------------------
// The drive-alone TIME core of an auto skim.
//
// `HighwaySkimming.rsc` names every core Cube's way, with the period and VOT
// class IN the name, because the OMX dataset name is what DaySim's roster
// addresses: the twelve cores of `skim.auto.h08.1.mtx` are `datih08_1`,
// `tolldah08_1`, `dadih08_1` and so on. So there is no core called "Time",
// and a consumer that looks for one finds nothing.
//
// Two files looked for `Time` / `CongTime` / `TravelTime` and therefore could
// never have worked (found on the first real run of `External Model`,
// 2026-08-18). They are replaced by this one macro rather than by two fixed
// copies, which is the same rule the other four helpers here are paying off.
//
// It matches on the `dati` PREFIX rather than rebuilding the full name,
// because each skim file carries exactly one drive-alone time core and the
// caller already chose the file. That keeps the period and class knowledge in
// one place -- the `Args` name the caller opened -- instead of restating it at
// three call sites where it could drift.
//
// It throws when the match is not exactly one, which is the point: the
// alternative to failing here is minimizing on the wrong quantity silently.
// ---------------------------------------------------------------------------
Macro "Model Auto Time Core" (m)
    names = m.GetCoreNames()
    hits = null
    n_hit = 0
    for nm in names do
        if Left(nm, 4) = "dati" then do
            n_hit = n_hit + 1
            hits = hits + {nm}
        end
    end

    // NOTE THE TWO FORMS IN THIS ONE MESSAGE, because neither is universally
    // safe and getting it wrong is silent in one direction:
    //
    //   String(v)  correct for a NUMBER. THROWS on a string
    //              ("Expected Real, found String").
    //   "" + v     correct for a STRING. On a number it returns the EMPTY
    //              STRING -- measured, not assumed: `"" + 42` has length 0.
    //
    // So a count goes through String() and a name is concatenated bare. Using
    // one form everywhere would either throw or silently drop the number.
    // Where a value's type is genuinely unknown, the only safe form is
    // `if TypeOf(v) = "string" then v else String(v)`.
    //
    // This matters more than it looks: it is on the ERROR path, so getting it
    // wrong replaces a diagnosis with a type error or a blank. That is exactly
    // how the bug this macro replaces stayed hidden.
    if n_hit <> 1
        then Throw("Model Auto Time Core: expected exactly one 'dati' core " +
                   "and found " + String(n_hit) + ". The skim carries " +
                   String(names.length) + " cores, the first being '" +
                   names[1] + "'. HighwaySkimming.rsc names them " +
                   "dati<per>_<votclass>; if that changed, change this too.")

    Return(hits[1])
endMacro


// ---------------------------------------------------------------------------
// A new matrix over the full zone set, cores zeroed, and the object returned
// LIVE for the caller to write into.
//
// Row major, because these matrices reach `Network.Assignment` and a
// column-major demand matrix fails there.
// ---------------------------------------------------------------------------
Macro "Model New Matrix" (path, zone_ids, cores, label)
    obj = CreateObject("Matrix", {Empty: TRUE})
    obj.CreateFromArrays({
        RowIDs: V2A(zone_ids),
        ColIDs: V2A(zone_ids),
        MatrixNames: cores,
        RowIndexName: "Origin",
        ColIndexName: "Destination",
        NewMatrixInfo: {FileName: path,
                        MatrixLabel: label,
                        DataType: "Double",
                        Compressed: 1,
                        ColumnMajor: 0}})
    m = CreateObject("Matrix", path)
    for c in cores do
        m.(c) := 0
    end
    Return(m)
endMacro


// ---------------------------------------------------------------------------
// The feedback loop's per-iteration parameters, Cube lines 629-648.
//
//     iter.s        1        household sampling rate, 1-in-X
//     iter.m        1        sampling start offset
//     iter.ssi      1 on iteration 1, else 2      MSA step size denominator
//     iter.pnrss    1 on iteration 1, else 2/(i+1)
//     iter.relgap   0.0006, 0.0003, 0.0002        assignment convergence
//
// Note what `iter.ssi` is and is not. Cube sets it to 2 by default and to 1
// on the first iteration only, and the branches for iterations 2 and 3 do not
// touch it. So the MSA weight on the new matrix is 1, 0.5, 0.5 -- a FIXED
// half-step after the first pass, NOT the classic 1/n successive average the
// name suggests. `HighwayAssignment` step 47 depends on this exactly.
//
// Moved here from `DaySim.rsc` when `HighwayAssignment.rsc` became the second
// consumer, which is what that file's own comment said to do.
// ---------------------------------------------------------------------------
Macro "Feedback Iteration Params" (Args)
    i = Args.Iteration
    gaps = Args.AssignConvergence

    fb = null
    // Cube's `iter.s` and `iter.m`, the household sampling rate (1-in-X) and
    // its start offset. The delivered deck sets both to 1 on every iteration
    // -- its own comment records the change to "3 loops with 100% sample
    // each" -- so the DEFAULTS here reproduce it exactly.
    //
    // They are Args rather than literals so a PIPELINE TEST can run a sample
    // without editing code. Nothing else changes: at 1 the appended config
    // lines are identical to the delivered values. See U-15, and note that a
    // sampled run is NOT a validation run.
    fb.SampleRate = Args.DaySimSampleRate
    fb.SampleStart = Args.DaySimSampleStart
    fb.StepDenominator = if i = 1 then 1 else 2
    fb.PNRStepSize = if i = 1 then 1 else 2.0 / (i + 1)
    fb.RelativeGap = if i <= gaps.length then gaps[i] else gaps[gaps.length]

    Return(fb)
endMacro
