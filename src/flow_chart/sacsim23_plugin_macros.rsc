Macro "Model.Attributes" (Args, Result)
    Attributes = {
        {"Requires", {{"Program", "TransCAD"}, {"Version", 10}, {"Build", 40755}}},
        {"CodeUI", "src\\sacsim23.dbd"},
        {"DebugMode", 1},
        {"ReportAfterStep", 1},
        {"ShowTaskMonitor", 1},
        {"HideBanner", 0},
        {"Shape", "Rectangle"},
        {"ExpandStages", "Side by Side"},
        {"MinItemSpacing", 24},
        {"MaxProgressBars", 4},
        {"Output Folder Parameter", "OutputFolder"},
        {"WallPaper", "SACOG2d.jpg"},
        {"WallPaperPosition", "CenterRight"},
        {"WindowWidth", 800},
        {"WindowHeight", 800},
        {"BannerWidth", 680},
        {"BannerHeight", 120},
        {"BackgroundColor",{255,255,255}},
        {"BannerPicture", "SACSIM2.jpg"}
    }
EndMacro

Macro "Model.Step" (Args, Result)
    Attributes = {
        {"FrameColor", {255, 255, 255}},
        {"Height", 30},
        {"Width", 260},
        {"TextFont", "Calibri|12|400|000000|0"},
        {"FrameColor",{0,0,128}},
        {"FillColor",{255,255,255}},
        {"FillColor2",{127,217,255}}
    }
EndMacro

Macro "Model.Arrow" (Args, Result)
    Attributes = {
        {"ArrowHead", "Triangle"},
        {"ArrowHeadSize", 10},
        {"ArrowBaseSize", 12},
        {"PenWidth", 2}
    }
EndMacro

Macro "Model.OnModelLoad" (Args, Results)
Body:
    flowchart = RunMacro("GetFlowChart")
    { drive, path, name, ext } = SplitPath(flowchart.UI)
    rootFolder = drive + path
    ui_DB = rootFolder + "src\\sacsim23.dbd"
    srcFile = rootFolder + "src\\_Sacsim23Compile.lst"
    RunMacro("CompileGISDKCode", {Source: srcFile, UIDB: ui_DB, Silent: 0, ErrorMessage: "Error compiling code"})

    // The dashboard auto-opens once per model load: this marker folder asks
    // the next Model.OnModelReady to open it (src\Dashboard.rsc,
    // "Dashboard Model Ready"), which then removes the marker.
    marker = CreateObject("CC.Directory", GetTempPath() + "abm_dashboard_open_pending")
    marker.Create()

    if lower(GetMapUnits()) <> "miles" then
        MessageBox("Set the system units to miles before running SACSIM23. Every distance in the deck is in miles.", {Caption: "Warning", Icon: "Warning", Buttons: "yes"})
EndMacro

// Runs when the model opens, when the scenario changes, and after other major
// model interactions. Opens the dashboard beside the flowchart when the
// library has output for the scenario. The step code is not reachable from
// OnModelLoad, so this is the load-time entry point; RunCodeEx skips the
// active-scenario check. Never lets a dashboard problem block the model.
Macro "Model.OnModelReady" (Args, Result)
Body:
    on error, notfound do
        goto done
    end
    mr = CreateObject("Model.Runtime")
    mr.RunCodeEx("Dashboard Model Ready", mr.GetValues())
    done:
    on error, notfound default
    Return()
EndMacro
