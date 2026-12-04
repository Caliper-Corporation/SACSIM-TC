// Model-output dashboard: the TransCAD host window and the build runner.
//
// Generic: nothing here knows about any one model. A model's own integration
// file (for SACSIM23, src\Dashboard.rsc) passes in the library, scenario and
// producer paths. Copied into a model by `dashboard.py gisdk --dest <dir>`;
// edit the copy in ABM_Dashboard\adapters\transcad, never the model's copy.
//
// The window hosts Caliper's WebView2 control (CaliperControlLibrary.dll in
// <TransCAD>\webview, TransCAD 9 and later). The library folder is mapped to
// the virtual host https://abm.lib/, so the viewer reads its packages with
// fetch() exactly as it does from a web server, with no server process.
// WebView2 does not follow junctions or symlinks under a mapped folder, so the
// viewer must be a real copy inside the library (`dashboard.py site`).
//
// Entry points (all take one options array):
//   RunMacro("ABM Dashboard Show", {Library, Scenario, Reload, Quiet})
//   RunMacro("ABM Dashboard Build", {Program, Project, SupplyConfig, Run,
//            Library, Scenario, Log})
//   RunMacro("ABM Dashboard Model Runs", library)  -> array of scenario ids
//   RunMacro("ABM Dashboard Tile")

// ---------------------------------------------------------------- window

// Opens the dashboard window (or reuses it), points it at the library and
// shows the given scenario. Returns 1 when the dashboard is showing, 0 when
// there is nothing to show (no model run in the library yet) or it failed.
//   opts.Library   the library folder (holds index.json and index.html)
//   opts.Scenario  scenario id to show first; ignored if not in the library
//   opts.Reload    1 to reload even if already showing this scenario
//   opts.Quiet     1 to report problems by return value only (load-time use)
Macro "ABM Dashboard Show" (opts)
    lib = RunMacro("ABM Dashboard Slash", opts.Library)
    runs = RunMacro("ABM Dashboard Model Runs", lib)
    if runs = null then do
        if opts.Quiet <> 1 then ShowMessage("There is no dashboard output yet in " + lib +
            ". Run the model, or use Dashboard > Rebuild dashboard for this scenario.")
        Return(0)
    end
    if GetFileInfo(lib + "index.html") = null then do
        if opts.Quiet <> 1 then ShowMessage("The dashboard viewer is not installed in " + lib +
            ". Use Dashboard > Rebuild dashboard for this scenario, or run `dashboard site --library` on it.")
        Return(0)
    end

    url = "https://abm.lib/index.html"
    if opts.Scenario <> null and ArrayPosition(runs, {opts.Scenario}, ) > 0 then
        url = url + "?scenario=" + opts.Scenario

    on error, notfound do
        msg = GetLastError()
        goto failed
    end

    wv = RunMacro("ABM Dashboard Window")
    web = RunMacro("ABM Dashboard Wait Ready", wv)
    if web = null then do
        msg = "the WebView2 browser did not start within 20 seconds"
        goto failed
    end
    core = web.CoreWebView2
    // Already showing this URL (any tab, i.e. any #fragment)? Then leave it.
    current = core.Source
    same = 0
    if current <> null then do
        bare = current
        hash_at = Position(current, "#")
        if hash_at > 0 then bare = Left(current, hash_at - 1)
        if bare = url then same = 1
    end
    if opts.Reload = 1 or same = 0 then do
        // a second mapping of the same host does not replace the first (seen 2026-11-25:
        // the window kept serving the first library), so clear it before mapping
        core.ClearVirtualHostNameToFolderMapping("abm.lib")
        wv.SetVirtualHostNameToFolderMapping("abm.lib", Left(lib, Len(lib) - 1))
        web = wv.GetWebView(url)
    end
    RunMacro("ABM Dashboard Tile")
    on error, notfound default
    Return(1)

    failed:
    on error, notfound default
    if opts.Quiet <> 1 then ShowMessage("Could not open the dashboard window: " + msg)
    Return(0)
endMacro

// The dashboard window's control, created on first use.
Macro "ABM Dashboard Window"
    name = "ABM Dashboard"
    if RunMacro("ABM Dashboard Find Window", "DotNet Control", name) = null then do
        prog = GetProgram()
        parts = SplitPath(prog[1])
        dll = parts[1] + parts[2] + "webview\\CaliperControlLibrary.dll"
        if GetFileInfo(dll) = null then
            Throw("this TransCAD has no WebView2 control (" + dll + " is missing); TransCAD 9 or later is needed")
        win = CreateDotNetControl(name, dll, "CaliperControlLibrary.CaliperWebView", )
        SetDotNetControlTitle(win, "Model dashboard")
    end
    Return(GetDotNetControlObject(name))
endMacro

// WebView2 starts asynchronously when the control is created. Pause() lets
// TransCAD pump messages so that start-up can finish; returns the inner
// WebView2 control once its CoreWebView2 exists, or null after 20 s.
Macro "ABM Dashboard Wait Ready" (wv)
    ctls = wv.Controls
    web = ctls.get_Item(0)
    for i = 1 to 100 do
        if web.CoreWebView2 <> null then Return(web)
        Pause(200)
    end
    Return()
endMacro

// Puts the flowchart on the left and the dashboard on the right of the
// TransCAD frame (GISDK has no docking call for a .NET control window).
Macro "ABM Dashboard Tile"
    dash = RunMacro("ABM Dashboard Find Window", "DotNet Control", "ABM Dashboard")
    if dash = null then Return()
    flow = RunMacro("ABM Dashboard Find Window", "COM Control", "Model - ")
    if flow <> null then do
        SetWindowPosition(flow, 0, 0)
        SetWindowSize(flow, 38, 100)
        SetWindowPosition(dash, 38, 0)
        SetWindowSize(dash, 62, 100)
    end
    else do
        SetWindowPosition(dash, 0, 0)
        SetWindowSize(dash, 100, 100)
    end
endMacro

// "type|name" of the first window of this type whose name starts with
// prefix, or null.
Macro "ABM Dashboard Find Window" (wtype, prefix)
    wins = GetWindows("All")
    names = wins[1]
    types = wins[2]
    for i = 1 to names.length do
        if types[i] = wtype and Left(names[i], Len(prefix)) = prefix then
            Return(types[i] + "|" + names[i])
    end
    Return()
endMacro

// ---------------------------------------------------------------- library

// Scenario ids of the model runs (kind "model") listed in <library>\index.json,
// or null when there are none.
Macro "ABM Dashboard Model Runs" (library)
    lib = RunMacro("ABM Dashboard Slash", library)
    idx_file = lib + "index.json"
    if GetFileInfo(idx_file) = null then Return()
    f = OpenFile(idx_file, "r")         // a JSON text file; no table opener applies
    lines = ReadArray(f)
    CloseFile(f)
    txt = ""
    for ln in lines do
        if ln <> null then txt = txt + ln + " "
    end
    idx = JsonToArray(txt)
    runs = null
    for s in idx.scenarios do
        if s.kind = "model" then runs = runs + {s.id}
    end
    Return(runs)
endMacro

// ---------------------------------------------------------------- build

// Rebuilds one scenario's data package and reinstalls the viewer, then
// opens (or reloads) the window on it. Throws on failure, naming the log.
//   opts.Program       the producer: dashboard.exe, or dashboard.py (run with py)
//   opts.Project       the project config (project.json)
//   opts.SupplyConfig  the TransCAD supply config for the geometry export;
//                      null skips the export and keeps the package geometry
//   opts.Run           the scenario's output folder
//   opts.Library       the library folder
//   opts.Scenario      scenario id (the package folder name in the library)
//   opts.Log           text log for the producer's output
Macro "ABM Dashboard Build" (opts)
    lib = RunMacro("ABM Dashboard Slash", opts.Library)
    run_dir = RunMacro("ABM Dashboard Slash", opts.Run)
    if GetFileInfo(opts.Program) = null then Throw("Dashboard: the producer is missing: " + opts.Program)
    if GetFileInfo(opts.Project) = null then Throw("Dashboard: the project config is missing: " + opts.Project)

    // 1. link geometry, which only TransCAD can read natively (about 5 s)
    if opts.SupplyConfig <> null then
        RunMacro("Dashboard Supply Export", {OutputDir: run_dir, ConfigFile: opts.SupplyConfig,
                                             PackageDir: lib + opts.Scenario})

    // 2. the data package, then the viewer copy inside the library
    parts = SplitPath(opts.Program)
    exe = "\"" + opts.Program + "\""
    if Lower(parts[4]) = ".py" then exe = "py " + exe
    run_arg = Left(run_dir, Len(run_dir) - 1)
    lib_arg = Left(lib, Len(lib) - 1)
    build_cmd = exe + " build --run \"" + run_arg + "\" --project \"" + opts.Project + "\" --library \"" +
                lib_arg + "\" --scenario " + opts.Scenario
    site_cmd = exe + " site --library \"" + lib_arg + "\""
    rc = RunMacro("ABM Dashboard Run", build_cmd, opts.Log)
    if rc <> 0 then Throw("Dashboard: the package build failed (exit code " + String(rc) + "). See " + opts.Log)
    rc = RunMacro("ABM Dashboard Run", site_cmd, opts.Log + ".site.txt")
    if rc <> 0 then Throw("Dashboard: installing the viewer failed (exit code " + String(rc) + "). See " + opts.Log + ".site.txt")

    // 3. show the fresh package: reload the window, or open it (a first run had nothing to
    //    show when the model was loaded, so the window is not open yet)
    RunMacro("ABM Dashboard Show", {Library: lib, Scenario: opts.Scenario, Reload: 1, Quiet: 1})
    Return(1)
endMacro

// Runs a command line through cmd /c with its output in log; returns the exit code.
Macro "ABM Dashboard Run" (cmd, log)
    Return(RunProgram("cmd /c \"" + cmd + " > \"" + log + "\" 2>&1\"", {Display: "Minimized"}))
endMacro

Macro "ABM Dashboard Slash" (path)
    if Right(path, 1) <> "\\" then path = path + "\\"
    Return(path)
endMacro
