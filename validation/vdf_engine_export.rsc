// ===========================================================================
// vdf_engine_export.rsc -- dump the six delay-function inputs and the one
// output, per link per direction, so the ENGINE can be checked against the
// deck rather than the plugin against the deck.
//
// WHY THIS IS A SEPARATE CHECK FROM THE ONES IN `vdf\`
// ----------------------------------------------------
// `vdf\README.md` carries two layers, and neither answers this question.
// Layer 1 loads `sacsim.vdf` as a plain DLL and matches `VDFValue` against the
// deck's own `TC[n]=` expressions on 832 grid rows. Layer 2 loads it in a live
// TransCAD beside two shipped plugins and confirms the slot ORDER. Both prove
// the plugin computes the right curve when it is handed the right numbers.
//
// **Neither proves the ENGINE hands it those numbers.** `DelayFunction` binds
// `Fields` POSITIONALLY, and a slot that never arrives reads as its DEFAULT
// rather than raising: the assignment converges, reports a healthy relative
// gap, writes a plausible loaded network, and models a different curve. That
// failure has no symptom on our side at all -- which is exactly the class this
// conversion registers rather than hopes about.
//
// The test is arithmetic and it is total. After an assignment, every link
// carries what went in and what came out:
//
//     AB_FFTIME          the free-flow time        slot 1
//     AB_<per>_ASGNCAP   the period capacity       slot 2
//     AB_SPDCURV         the curve id, 1..3        slot 3
//     AB_<per>_RAMPMTR   the ramp-meter flag       slot 4
//     (preload)          not used here, always 0   slot 5
//     AB_<per>_VOL       the loaded volume         the engine's own answer
//     AB_<per>_TIME      the congested time        what the curve returned
//
// so `TC[curve](t0 = FFTIME, vc = VOL / ASGNCAP, ramp = RAMPMTR)` must equal
// `TIME` on EVERY link at once. `vdf_engine_check.py` evaluates the left side
// straight out of the deck text -- it does not know the constants -- and
// diffs. A slot that failed to bind shows up as a whole family of links off by
// the same shape, not as noise.
//
// Edit PERIOD and SCENARIO, run it after `Highway Assignment`, then run
// `validation\vdf_engine_check.py` on what it writes.
// ===========================================================================

Macro "VDFEngineExport"
    SCENARIO = "mtp_2035"
    PERIOD = "h07"

    root = "C:\\projects\\SACOG\\converted_model\\scenarios\\" + SCENARIO
    links = root + "\\output\\networks\\Highway.dbd"
    out = "C:\\projects\\SACOG\\converted_model\\validation" +
          "\\vdf_engine_" + SCENARIO + "_" + PERIOD + ".csv"

    if GetFileInfo(links) = null
        then Throw("VDFEngineExport: no working network at " + links +
                   ". Initialization has not run on " + SCENARIO + ".")

    lyr = CreateObject("Table", {FileName: links, LayerType: "Line"})

    // Named once, checked once. A missing field here means the assignment has
    // not run on this period, and reading it as null would produce a report
    // full of zeros that looks like a curve mismatch.
    want = {"ID", "AB_FFTIME", "BA_FFTIME", "AB_SPDCURV", "BA_SPDCURV",
            "AB_" + PERIOD + "_ASGNCAP", "BA_" + PERIOD + "_ASGNCAP",
            "AB_" + PERIOD + "_RAMPMTR", "BA_" + PERIOD + "_RAMPMTR",
            "AB_" + PERIOD + "_VOL", "BA_" + PERIOD + "_VOL",
            "AB_" + PERIOD + "_TIME", "BA_" + PERIOD + "_TIME"}
    have = lyr.GetFieldNames()
    for f in want do
        if ArrayPosition(have, {f}, ) = 0
            then Throw("VDFEngineExport: the link layer has no '" + f +
                       "' field. Run Highway Assignment on " + SCENARIO +
                       " period " + PERIOD + " first.")
    end

    v_id = lyr.ID
    n = v_id.length

    dim col[13]
    for c = 1 to want.length do
        col[c] = lyr.(want[c])
    end
    lyr = null

    // Written as CSV by hand rather than exported. `Table.Export` writes a
    // QUOTED header with a BOM while the data rows come out bare, which is the
    // trap this project has already been bitten by, and the checker reads the
    // header.
    if GetFileInfo(out) <> null then DeleteFile(out)
    fh = OpenFile(out, "w")
    WriteLine(fh, "id,dir,fftime,spdcurv,asgncap,rampmtr,vol,time")
    for d = 1 to 2 do
        dir = if d = 1 then "AB" else "BA"
        // want[] is {ID, AB_FF, BA_FF, AB_CURV, BA_CURV, AB_CAP, BA_CAP, ...}
        // so the AB member of each pair sits at 2*k and the BA at 2*k+1.
        off = d - 1
        v_ff = col[2 + off]
        v_cv = col[4 + off]
        v_cap = col[6 + off]
        v_rm = col[8 + off]
        v_vol = col[10 + off]
        v_tm = col[12 + off]
        for i = 1 to n do
            WriteLine(fh, String(r2i(nz(v_id[i]))) + "," + dir + "," +
                          String(nz(v_ff[i])) + "," +
                          String(r2i(nz(v_cv[i]))) + "," +
                          String(nz(v_cap[i])) + "," +
                          String(r2i(nz(v_rm[i]))) + "," +
                          String(nz(v_vol[i])) + "," +
                          String(nz(v_tm[i])))
        end
    end
    CloseFile(fh)

    AppendToLogFile(0, "VDFEngineExport: " + String(n * 2) +
                       " link directions written to " + out)
    Return(1)
endMacro
