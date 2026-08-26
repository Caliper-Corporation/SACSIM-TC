// ===========================================================================
// probe_view_close.rsc -- does `Model Close Text Table` actually close it?
//
// D-39's fix closes a leaked view BY NAME, and the close is guarded by a
// membership test against `GetViewNames()`. The installed help describes that
// function as returning "an array of OPTIONS with the name of the views",
// which is not the same shape as an array of strings -- and if it is options,
// `if v = name` never matches and the guard turns the whole fix into a silent
// no-op that compiles, runs, and does nothing.
//
// So it is probed rather than assumed. Opens a text table through the real
// helper, prints what `GetViewNames` returns and its element TYPE, closes it
// through the real helper, and prints the count again.
//
// PASS is: the view is present after the open, absent after the close.
// ===========================================================================

Macro "ProbeViewClose"
    report = "C:\\projects\\SACOG\\converted_model\\validation\\view_close_probe.txt"
    file = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020\\input" +
           "\\daysim\\raw_household.txt"

    if GetFileInfo(report) <> null then DeleteFile(report)
    lines = {"probe_view_close", "=================", ""}

    if GetFileInfo(file) = null then do
        lines = lines + {"NO INPUT FILE at " + file}
        RunMacro("ProbeWrite", report, lines)
        Return(0)
    end

    before = GetViewNames()
    lines = lines + {"views before open : " +
                     String(if before = null then 0 else before.length)}

    tbl = RunMacro("Model Open Text Table", "probehh", file, ",")
    v = GetViewNames()
    lines = lines + {"views after open  : " + String(v.length)}

    // The shape question, answered rather than assumed. `String()` on an
    // array throws, so a bare print is not safe -- ask the value what it is.
    e = v[1]
    is_string = (TypeOf(e) = "string")
    lines = lines + {"element 1 TypeOf  : " + TypeOf(e),
                     "element 1 printed : " +
                     (if is_string then e else "(not a string)")}

    found = 0
    for x in v do
        if x = "probehh" then found = 1
    end
    lines = lines + {"'probehh' found by string compare : " + String(found)}

    tbl = null
    RunMacro("Model Close Text Table", "probehh")

    a = GetViewNames()
    still = 0
    if a <> null then do
        for x in a do
            if x = "probehh" then still = 1
        end
    end
    lines = lines + {"views after close : " +
                     String(if a = null then 0 else a.length),
                     "'probehh' still open : " + String(still),
                     "",
                     if found = 1 and still = 0
                        then "PASS -- the name compares as a string and the close removes it."
                        else "FAIL -- the guard or the close does not work; D-39's fix is inert."}

    RunMacro("ProbeWrite", report, lines)
    Return(1)
endMacro


Macro "ProbeWrite" (report, lines)
    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
