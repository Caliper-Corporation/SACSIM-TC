// ===========================================================================
// probe_network_update.rsc -- can `Network.Update` ADD a link field, or only
// refresh one `Network.Create` already registered?
//
//     python <skill-gisdk>/scripts/gisdk_native.py run-file "<abs path>.rsc"
//
// WHY THIS EXISTS
// ----------------
// `HighwayAssignment.rsc` computes two delay-function parameters per period
// (`ASGNCAP`, `RAMPMTR`) and pushes them into the compiled `.net` with
// `Network.Update`. `Initialization.rsc` was changed to REGISTER both with
// `Network.Create` first, on the stated ground that `Network.Update` can only
// refresh a field that is already there.
//
// **That claim was never tested, and it is not in the gisdk skill either.**
// It was extrapolated from the true and adjacent statement in `networks.md`
// that editing the `.dbd` does not reach the compiled `.net` until something
// updates or rebuilds -- which is about STALENESS, not registration -- and
// then written into five documents as fact.
//
// It is load-bearing either way. If the claim is wrong the registration is
// merely harmless. If it is RIGHT, what it prevents is the dangerous kind of
// failure: an unregistered plugin parameter reaching the curve as its
// default, with the assignment converging and reporting a healthy gap while
// modelling the wrong capacity.
//
// ANSWER, measured 2026-08-17 on build 40755: **`Network.Update` DOES add a
// field.** The claim was wrong. This file is kept so nobody re-derives it.
//
// So: settle it by measurement, on a throwaway network built from tutorial
// data. Nothing in the SACOG model is touched.
//
// THE PROBE
// ----------
//  1. Build a network registering ONE field, and NOT a second.
//  2. Read the registered field list back with `NetworkLinkVarNames`.
//  3. `Network.Update` the UNREGISTERED field. Does it error? Does it appear?
//  4. `Network.Update` the REGISTERED one, as a positive control -- if that
//     fails too, the probe is broken rather than the claim.
//
// THE TWO LINTER FINDINGS ON THIS FILE ARE DELIBERATE
// ----------------------------------------------------
// `CreateDirectory` and `OpenFile` are the documented escape hatches -- there
// is no Tier-1 way to make a folder or write text. And the `missing_centroid
// _filter` CAUTION is correct to raise and wrong to act on here: this network
// is built ONLY so its compiled field list can be read back, nothing is ever
// routed on it, and the tutorial `freeways.dbd` carries no centroid
// convention of ours to designate.
//
// Step 4 is the part that makes the answer trustworthy. Without a control, a
// probe that fails for an unrelated reason reads as "Update cannot add
// fields", which is exactly the conclusion under test.
// ===========================================================================

Macro "Probe Network Update"
    out = "C:\\projects\\SACOG\\converted_model\\validation\\network_update_probe.txt"
    scratch = "C:\\projects\\SACOG\\converted_model\\validation\\_netupd\\"

    if GetDirectoryInfo(scratch, "All") = null then CreateDirectory(scratch)

    L = null
    L = L + {"Network.Update: can it ADD a link field?"}
    L = L + {"=========================================="}
    p = GetProgram()
    L = L + {"TransCAD build " + RunMacro("PNU Str", p[4]) + ", version " +
             RunMacro("PNU Str", p[5])}
    L = L + {""}

    // A throwaway line database from the tutorial data, copied so the probe
    // cannot touch the original.
    tut = RunMacro("G30 Tutorial Folder")
    src = tut + "freeways.dbd"
    if GetFileInfo(src) = null then do
        L = L + {"tutorial network not found at " + src}
        RunMacro("PNU Write", out, L)
        Return(out)
    end
    dbd = scratch + "probe.dbd"
    if GetFileInfo(dbd) <> null then DeleteDatabase(dbd)
    CopyDatabase(src, dbd)
    L = L + {"network: " + dbd}

    lyrs = CreateObject("AddDBLayers", {FileName: dbd})
    names = lyrs.Layers
    llyr = names[2]
    lyrs = null

    lyr = CreateObject("Table", {FileName: dbd, LayerType: "Line"})
    have = lyr.GetFieldNames()
    L = L + {"line layer '" + llyr + "' has " +
             RunMacro("PNU Str", have.length) + " fields"}

    // Two fields of our own, both POPULATED on the layer, so the only thing
    // that differs between them is whether Network.Create registered them.
    lyr.DropFields({FieldNames: {"PROBE_REG", "PROBE_UNREG"}, NotFoundError: false})
    lyr.AddFields({Fields: {
        {FieldName: "PROBE_REG", Type: "Real", Decimals: 4},
        {FieldName: "PROBE_UNREG", Type: "Real", Decimals: 4}}})
    n = lyr.GetRecordCount()
    lyr.PROBE_REG = Vector(n, "Double", {{"Constant", 11}})
    lyr.PROBE_UNREG = Vector(n, "Double", {{"Constant", 22}})
    lyr = null
    L = L + {"added PROBE_REG = 11 and PROBE_UNREG = 22 on " +
             RunMacro("PNU Str", n) + " links"}
    L = L + {""}

    // 1. Build, registering ONE of the two.
    net = scratch + "probe.net"
    if GetFileInfo(net) <> null then DeleteFile(net)
    nc = CreateObject("Network.Create")
    nc.LayerDB = dbd
    nc.OutNetworkName = net
    nc.AddLinkField({Name: "PROBE_REG",
                     Field: {"PROBE_REG", "PROBE_REG"}, IsTimeField: false})
    nc.Run()
    nc = null
    L = L + {"built the network registering PROBE_REG ONLY"}

    // 2. What does the compiled network actually carry?
    before = RunMacro("PNU Vars", net)
    L = L + {"  fields in the .net BEFORE any update: " + before.Text}
    L = L + {"    PROBE_REG present   : " + RunMacro("PNU YN", before.HasReg)}
    L = L + {"    PROBE_UNREG present : " + RunMacro("PNU YN", before.HasUnreg)}
    L = L + {""}

    // 3. The question: update the UNREGISTERED field.
    err = null
    on error do
        err = "RAISED"
        goto after_unreg
    end
    u = CreateObject("Network.Update")
    u.LayerDB = dbd
    u.Network = net
    u.UpdateLinkField({Name: "PROBE_UNREG",
                       Field: {"PROBE_UNREG", "PROBE_UNREG"}})
    u.Run()
    u = null
    after_unreg:
    on error default

    if err = null
        then L = L + {"Network.Update on the UNREGISTERED field: returned without error"}
        else L = L + {"Network.Update on the UNREGISTERED field: RAISED an error"}

    mid = RunMacro("PNU Vars", net)
    L = L + {"  fields in the .net AFTER that update: " + mid.Text}
    L = L + {"    PROBE_UNREG present : " + RunMacro("PNU YN", mid.HasUnreg)}
    L = L + {""}

    // 4. The positive control: update the REGISTERED field the same way.
    err2 = null
    on error do
        err2 = "RAISED"
        goto after_reg
    end
    u2 = CreateObject("Network.Update")
    u2.LayerDB = dbd
    u2.Network = net
    u2.UpdateLinkField({Name: "PROBE_REG",
                        Field: {"PROBE_REG", "PROBE_REG"}})
    u2.Run()
    u2 = null
    after_reg:
    on error default

    if err2 = null
        then L = L + {"CONTROL -- Network.Update on the REGISTERED field: " +
                      "returned without error"}
        else L = L + {"CONTROL -- Network.Update on the REGISTERED field: " +
                      "RAISED. The probe is broken, not the claim."}
    L = L + {""}

    // The verdict, stated so it cannot be misread.
    L = L + {"VERDICT"}
    L = L + {"-------"}
    if err2 <> null then
        L = L + {"INCONCLUSIVE: the control failed, so this run says nothing " +
                 "about the unregistered case."}
    else if mid.HasUnreg then
        L = L + {"Network.Update CAN add a field. The registration in " +
                 "Initialization.rsc is belt-and-braces, and the claim " +
                 "in S-23 and the vdf README needs correcting."}
    else
        L = L + {"Network.Update CANNOT add a field -- it only refreshes one " +
                 "Network.Create registered. Registering ASGNCAP and RAMPMTR " +
                 "in Initialization.rsc is REQUIRED, and an unregistered " +
                 "plugin parameter would reach the curve as its default."}

    RunMacro("PNU Write", out, L)
    Return(out)
endMacro


// The link variables a COMPILED network carries. `NetworkLinkVarNames` is the
// tier-1 reader for exactly this and needs no assignment.
Macro "PNU Vars" (net)
    nh = ReadNetwork(net)
    v = NetworkLinkVarNames(nh)

    o = null
    o.HasReg = 0
    o.HasUnreg = 0
    s = ""
    for i = 1 to v.length do
        s = s + v[i]
        if i < v.length then s = s + ", "
        if v[i] = "PROBE_REG" then o.HasReg = 1
        if v[i] = "PROBE_UNREG" then o.HasUnreg = 1
    end
    o.Text = s
    o.Count = v.length
    Return(o)
endMacro


Macro "PNU YN" (b)
    if b then Return("YES") else Return("no")
endMacro


Macro "PNU Str" (v)
    if v = null then Return("<null>")
    if TypeOf(v) = "string" then Return(v)
    Return(String(v))
endMacro


Macro "PNU Write" (path, lines)
    fh = OpenFile(path, "w")
    for L in lines do
        WriteLine(fh, L)
    end
    CloseFile(fh)
    Return(1)
endMacro
