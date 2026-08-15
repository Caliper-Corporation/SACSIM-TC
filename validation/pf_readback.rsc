// SACSIM23 validation -- read the pathfinder configuration back off a .tnw
//
// READ-ONLY. Dumps every option baked onto a built network, per user class.
//
// RUN THIS AFTER EVERY PATHFINDER CHANGE. SetPublicPathFinder.Run() returning
// 1 proves nothing: some field references are validated and raise, others are
// accepted and silently do nothing. This is the cheap check that does prove
// it, and on 2026-08-14 it both confirmed all four classes and every intended
// value AND found five platform defaults with no SACSIM counterpart that
// nothing else would have surfaced -- one of which refuted a recorded decision
// (S-08 had called the wait "unclamped" while the platform clamped it to
// [2, 60]).
//
// Edit the path below to the network you want to read.
//
// PF Options is an array of {class name, options array}. This walks one level
// further in than probe_pf.rsc did and prints every key/value pair it finds,
// recursing one more level for nested option arrays.

Macro "Probe PF2"

    tnw = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\output\\transit\\transit_am4.tnw"
    out = "C:\\Users\\kyle\\AppData\\Local\\Temp\\claude\\C--projects-SACOG\\" +
          "82363a4f-c50e-4e6f-b483-aea77712158c\\scratchpad\\probe_pf2.txt"

    net = ReadNetwork(tnw)
    opts = GetNetworkInformationItem(net, "PF Options")

    fp = OpenFile(out, "w")
    WriteLine(fp, "PROBE pathfinder OPTION VALUES")
    WriteLine(fp, tnw)

    for cls in opts do
        WriteLine(fp, "")
        WriteLine(fp, "================ class: " + RunMacro("PFV", cls[1]))
        inner = cls[2]
        if TypeOf(inner) <> "array" then do
            WriteLine(fp, "   not an array: " + TypeOf(inner))
            continue
        end
        for kv in inner do
            if TypeOf(kv) <> "array" then do
                WriteLine(fp, "   " + RunMacro("PFV", kv))
                continue
            end
            key = RunMacro("PFV", kv[1])
            val = kv[2]
            if TypeOf(val) = "array" then do
                WriteLine(fp, "   " + key + ":")
                for kv2 in val do
                    if TypeOf(kv2) = "array"
                        then WriteLine(fp, "       " + RunMacro("PFV", kv2[1]) +
                                           " = " + RunMacro("PFV", kv2[2]))
                        else WriteLine(fp, "       " + RunMacro("PFV", kv2))
                end
            end
            else WriteLine(fp, "   " + key + " = " + RunMacro("PFV", val))
        end
    end

    CloseFile(fp)
    ShowMessage("PROBE wrote " + out, , {Caption: "Debug: probe pf2"})

endMacro


// Stringify anything without throwing. String() throws on a string, and a null
// concatenated into a message crashes the probe before it captures anything.
Macro "PFV" (v)
    if v = null then Return("<null>")
    t = TypeOf(v)
    if t = "string" then Return(v)
    if t = "int" or t = "double" then Return(String(v))
    if t = "array" then do
        s = "{"
        for e in v do
            s = s + RunMacro("PFV", e) + ", "
        end
        Return(s + "}")
    end
    Return("<" + t + ">")
endMacro
