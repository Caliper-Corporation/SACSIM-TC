// ===========================================================================
// probe_vdf.rsc -- layer 2 of the VDF verification: does TransCAD LOAD the
// plugin, and does it agree with us about the slots?
//
//     python <skill-gisdk>/scripts/gisdk_native.py run-file "<abs path>.rsc"
//
// Layer 1 (harness.exe + oracle.py) proves the MATH, with no TransCAD
// anywhere. It says nothing about whether TransCAD can load the DLL or reads
// the same parameter order out of it. That is this file.
//
// THREE THINGS MAKE THIS TRUSTWORTHY RATHER THAN DECORATIVE
// ----------------------------------------------------------
// 1. **A shipped plugin is probed alongside ours as a CONTROL.** If `bpr.vdf`
//    also comes back wrong then the probe is broken, not our plugin. Without
//    a control, a silent probe failure reads as a plugin failure and sends
//    you back into C code that was fine.
// 2. **The results go to a FILE**, not to a `ShowMessage`. A modal blocks a
//    COM run until dismissed, and a multi-value dump belongs in text anyway.
// 3. **Every value is stringified through a type-checking helper.**
//    `GetParameterNames` returns STRINGS and `GetDefaults` returns NUMBERS,
//    and `String()` throws when handed a string -- so a naive report crashes
//    while building itself and the failure looks like the plugin.
//
// WHAT A CORRECT RESULT LOOKS LIKE
// ---------------------------------
// Our plugin should report five slots named Time, Capacity, CurveID,
// RampMeter and Preload IN THAT ORDER, because `Args.HwyVDFFields` in
// `HighwayAssignment.rsc` is positional against it.
//
// **The first two defaults come back as `<null>`, and that is correct.**
// `VDF_GetDefaults` sets them to `flt_miss` to mean "no default, read the
// value from the link", and GISDK surfaces `flt_miss` as null rather than as
// a large negative number. The shipped `bpr.vdf` shows exactly the same thing
// for its first two slots, which is the single most useful thing the control
// tells you.
//
// The label is built at RUNTIME from the curve constants, so the string that
// comes back could only have come from our compiled plugin being loaded
// inside the TransCAD process.
// ===========================================================================

Macro "Probe VDF"
    dir = "C:\\projects\\SACOG\\converted_model\\vdf\\"
    report = dir + "vdf_probe.txt"

    // The plugin under test, and a shipped one as the control.
    targets = {{"SACSIM (under test)", dir + "sacsim.vdf"},
               {"bpr.vdf (CONTROL)",
                "C:\\Program Files\\TransCAD 10.0\\bpr.vdf"},
               {"emme2.vdf (CONTROL, conical)",
                "C:\\Program Files\\TransCAD 10.0\\emme2.vdf"}}

    lines = null
    lines = lines + {"VDF load probe"}
    lines = lines + {"=============="}
    p = GetProgram()
    lines = lines + {"TransCAD build " + RunMacro("PV Str", p[4]) +
                     ", version " + RunMacro("PV Str", p[5])}
    lines = lines + {""}

    ok = 0
    for t in targets do
        name = t[1]
        path = t[2]
        lines = lines + {name}
        lines = lines + {"  file: " + path}

        if GetFileInfo(path) = null then do
            lines = lines + {"  NOT FOUND"}
            lines = lines + {""}
            continue
        end

        vdf = null
        on error do
            lines = lines + {"  LOAD FAILED"}
            goto nextone
        end
        vdf = CreateObject("TransCAD.VDF", path)
        on error default

        if vdf = null then do
            lines = lines + {"  CreateObject returned null"}
            lines = lines + {""}
            continue
        end

        lines = lines + {"  label : " + RunMacro("PV Str", vdf.GetLabel())}
        np = vdf.GetNumParameters()
        lines = lines + {"  slots : " + RunMacro("PV Str", np)}

        nm = vdf.GetParameterNames()
        dv = vdf.GetDefaults()
        for i = 1 to nm.length do
            d = "<null>"
            if dv <> null and i <= dv.length then d = RunMacro("PV Str", dv[i])
            lines = lines + {"    " + RunMacro("PV Str", i) + "  " +
                             RunMacro("PV Str", nm[i]) + "   default=" + d}
        end
        ok = ok + 1
        vdf = null
        lines = lines + {""}

        nextone:
    end

    // The one assertion this file makes, rather than merely reporting.
    lines = lines + {"CHECK"}
    lines = lines + {"-----"}
    vdf = CreateObject("TransCAD.VDF", dir + "sacsim.vdf")
    nm = vdf.GetParameterNames()
    want = {"Time", "Capacity", "CurveID", "RampMeter", "Preload"}
    bad = 0
    if nm.length <> want.length then do
        lines = lines + {"FAIL: slot count is " + RunMacro("PV Str", nm.length) +
                         ", expected " + RunMacro("PV Str", want.length)}
        bad = 1
    end
    else do
        for i = 1 to want.length do
            if nm[i] <> want[i] then do
                lines = lines + {"FAIL: slot " + RunMacro("PV Str", i) +
                                 " is '" + RunMacro("PV Str", nm[i]) +
                                 "', expected '" + want[i] + "'"}
                bad = 1
            end
        end
    end
    if bad = 0
        then lines = lines + {"PASS: the slot order TransCAD reads matches " +
                              "Args.HwyVDFFields exactly."}
    vdf = null

    lines = lines + {""}
    lines = lines + {RunMacro("PV Str", ok) + " of " +
                     RunMacro("PV Str", targets.length) + " plugins loaded"}

    // `OpenFile` is the only way to write a text file; the documented escape
    // hatch, and this is a probe rather than model code.
    fh = OpenFile(report, "w")
    for L in lines do
        WriteLine(fh, L)
    end
    CloseFile(fh)

    Return(report)
endMacro


// `String()` THROWS when handed a string ("Expected Real, found String"), and
// this report mixes slot NAMES with slot DEFAULTS. Route everything through
// here or the probe crashes building its own output.
Macro "PV Str" (v)
    if v = null then Return("<null>")
    if TypeOf(v) = "string" then Return(v)
    Return(String(v))
endMacro
