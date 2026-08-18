Macro "Model.Attributes" (Args, Result)
    Attributes = {
        {"Requires", {{"Program", "TransCAD"}, {"Version", 10}, {"Build", 40755}}},
        {"CodeUI", "src\\sacsim23.dbd"},
        {"DebugMode", 1},
        {"ReportAfterStep", 1},
        {"ShowTaskMonitor", 1},
        {"HideBanner", 1},
        {"Shape", "Rectangle"},
        {"ExpandStages", "Side by Side"},
        {"MinItemSpacing", 24},
        {"MaxProgressBars", 4},
        {"Output Folder Parameter", "OutputFolder"}
    }
EndMacro

Macro "Model.Step" (Args, Result)
    Attributes = {
        {"FrameColor", {255, 255, 255}},
        {"Height", 30},
        {"Width", 260},
        {"TextFont", "Calibri|12|400|000000|0"}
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

    if lower(GetMapUnits()) <> "miles" then
        MessageBox("Set the system units to miles before running SACSIM23. Every distance in the deck is in miles.", {Caption: "Warning", Icon: "Warning", Buttons: "yes"})
EndMacro
