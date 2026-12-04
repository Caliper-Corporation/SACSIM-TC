// ===========================================================================
// Dashboard.rsc -- the model-output dashboard, wired into SACSIM23
//
// The dashboard itself is a separate product (ABM_Dashboard). Its generic
// GISDK lives in src\dashboard\ (dashboard_host.rsc and export_supply.rsc,
// copied in by `dashboard gisdk --dest src\dashboard`; change them in
// ABM_Dashboard\adapters\transcad and copy again). This file is the SACSIM23
// side only: which Args name the library, the producer and the configs, and
// how a scenario maps to a package.
//
// THREE ENTRY POINTS
//   "Dashboard"              second macro of the Post Process node: rebuilds
//                            the scenario's package after every full run.
//   "Dashboard Model Ready"  called from Model.OnModelReady: opens the window
//                            beside the flowchart when the library has output.
//   "Dashboard Menu ..."     the Dashboard menu (src\flow_chart\sacsim23_menus.rsc).
//
// WHY NOT A NODE OF ITS OWN: a fifteenth FlowChartNode once stopped
// Initialization executing (D-44, never root-caused). A second MacroNames
// entry on the existing Post Process node changes no topology.
//
// A scenario's package id is its scenario folder name (base_2020, mtp_2035),
// which is also the producer's default, so the library and the
// scenarios folder line up one to one.
// ===========================================================================

// Post Process, second macro. Rebuilds this scenario's dashboard package and
// opens the dashboard window on it (or reloads it). Args.DashboardBuild = 0 skips it.
// A model without the dashboard program (a copy that left out abm_dashboard\)
// skips it too, with a line in the log: the model outputs are complete by now
// and must not be reported as a failed run. A build that starts and fails
// still raises, naming its log.
Macro "Dashboard" (Args, Result)
    if Args.DashboardBuild = 0 then Return(1)
    opts = RunMacro("Dashboard Options", Args)
    if opts.Program = null or GetFileInfo(opts.Program) = null then do
        AppendToLogFile(1, "Dashboard: not rebuilt, the dashboard program is not installed (" +
                           (if opts.Program = null then "Args.DashboardProgram is empty" else opts.Program) + ").")
        Return(1)
    end
    summaries = CreateObject("CC.Directory", Args.SummaryFolder)
    summaries.Create()
    RunMacro("ABM Dashboard Build", opts)
    Return(1)
endMacro


// From Model.OnModelReady, which fires on open, on a scenario change, and on
// other "major model interactions".
// - Right after a model load it opens the dashboard beside the flowchart.
//   Model.OnModelLoad leaves a marker folder (the state lives on disk, not in
//   a process global); the first OnModelReady after it opens and removes it.
// - While the window is open it follows the active scenario.
// - If the user closes the window it stays closed until the next model load
//   or Dashboard > Open dashboard.
// Never raises: a dashboard problem must not get in the way of the model.
Macro "Dashboard Model Ready" (Args)
    on error, notfound do
        goto quiet_exit
    end
    marker = GetTempPath() + "abm_dashboard_open_pending"
    pending = GetDirectoryInfo(marker + "*", "Directory") <> null
    if pending then RemoveDirectory(marker)
    is_open = RunMacro("ABM Dashboard Find Window", "DotNet Control", "ABM Dashboard") <> null
    if pending or is_open then
        RunMacro("ABM Dashboard Show", {Library: Args.DashboardLibrary,
                                        Scenario: RunMacro("Dashboard Scenario Id", Args), Quiet: 1})
    quiet_exit:
    on error, notfound default
    Return(1)
endMacro


Macro "Dashboard Menu Open" (Args)
    RunMacro("ABM Dashboard Show", {Library: Args.DashboardLibrary,
                                    Scenario: RunMacro("Dashboard Scenario Id", Args)})
endMacro


// Rebuilds the current scenario's package from its existing outputs (a few
// minutes), then opens the dashboard on it.
Macro "Dashboard Menu Rebuild" (Args)
    opts = RunMacro("Dashboard Options", Args)
    if GetDirectoryInfo(opts.Run + "\\daysim_run*", "Directory") = null then do
        ShowMessage("Scenario " + opts.Scenario + " has no model output yet (" + opts.Run +
                    "). Run the model first.")
        Return()
    end
    summaries = CreateObject("CC.Directory", Args.SummaryFolder)
    summaries.Create()
    RunMacro("ABM Dashboard Build", opts)
    RunMacro("ABM Dashboard Show", {Library: opts.Library, Scenario: opts.Scenario, Reload: 1})
endMacro


// ---------------------------------------------------------------- helpers

Macro "Dashboard Options" (Args)
    Return({Program: Args.DashboardProgram,
            Project: Args.DashboardProject,
            SupplyConfig: Args.DashboardSupplyConfig,
            Run: Args.OutputFolder,
            Library: Args.DashboardLibrary,
            Scenario: RunMacro("Dashboard Scenario Id", Args),
            Log: Args.SummaryFolder + "\\dashboard_build.txt"})
endMacro

// The scenario folder's name: ...\scenarios\mtp_2035 -> "mtp_2035".
Macro "Dashboard Scenario Id" (Args)
    folder = Args.ScenarioFolder
    if Right(folder, 1) = "\\" then folder = Left(folder, Len(folder) - 1)
    parts = SplitPath(folder)
    Return(parts[3] + parts[4])
endMacro
