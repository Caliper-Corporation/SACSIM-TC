// Banner and canvas, after the Oahu TDFM model. The banner is SACOG's logo
// beside the SACSIM wordmark, both lifted from the delivered model
// documentation (pages 1 and 2), on SACSIM navy.
// NO COMMENTS INSIDE an Attributes array: the flowchart evaluates the
// array as an expression and a // line inside it fails at model open,
// although rscc compiles it clean.
Macro "Model.Attributes" (Args, Result)
    Attributes = {
        {"Requires", {{"Program", "TransCAD"}, {"Version", 10}, {"Build", 40755}}},
        {"CodeUI", "src\\sacsim23.dbd"},
        {"DebugMode", 1},
        {"ReportAfterStep", 1},
        {"ShowTaskMonitor", 1},
        {"HideBanner", 0},
        {"BannerPicture", "src\\flow_chart\\bmp\\sacsim23_banner.bmp"},
        {"BannerWidth", 250},
        {"BannerHeight", 119},
        {"ResizePicture", 1},
        {"BackgroundColor", {255, 255, 255}},
        {"Shape", "Rectangle"},
        {"ExpandStages", "Side by Side"},
        {"MinItemSpacing", 20},
        {"MaxProgressBars", 4},
        {"Output Folder Parameter", "OutputFolder"}
    }
EndMacro

// Every step box the same size, as in Oahu: 250 x 40, the label left and the
// stock TransCAD icon right. SACSIM navy {33,45,105} with white bold text.
Macro "Model.Step" (Args, Result)
    Attributes = {
        {"FillColor", {33, 45, 105}},
        {"FillColor2", {33, 45, 105}},
        {"FrameColor", {33, 45, 105}},
        {"Height", 40},
        {"Width", 250},
        {"PicturePosition", "CenterRight"},
        {"TextColor", {255, 255, 255}},
        {"TextFont", "Verdana|10|700|ffffff|0"},
        {"TextStyle", "Left"},
        {"PenWidth", 0},
        {"Shape", "Rectangle"}
    }
EndMacro

Macro "Model.Arrow" (Args, Result)
    Attributes = {
        {"ArrowHead", "Triangle"},
        {"ArrowHeadSize", 9},
        {"Color", "#1ba4de"},
        {"FillColor", "#1ba4de"},
        {"ForwardColor", "#212d69"},
        {"FeedbackColor", "#1ba4de"},
        {"PenStyle", "Solid"},
        {"PenWidth", 2},
        {"TextColor", "#202020"},
        {"TextStyle", "Center"},
        {"TextFont", "Verdana|9|700|202020|0"}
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
