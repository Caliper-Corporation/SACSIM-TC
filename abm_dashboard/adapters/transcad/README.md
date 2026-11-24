# TransCAD supply adapter

Model-agnostic export of TransCAD assignment outputs into the dashboard data
package. Design and measurements: `docs/W2_SUPPLY.md`.

- `export_supply.rsc`: GISDK step that writes the link geometry, and
  optionally the link results.
- `dashboard_host.rsc`: the dashboard window inside TransCAD and the
  end-of-run build runner (see "Inside TransCAD" below).
- `<model>.json`: every model-specific field name, code, period and file.
  `sacsim23.json` is the first one.

## Inside TransCAD

`dashboard_host.rsc` shows the viewer in a TransCAD window and rebuilds a
scenario's package from GISDK. It is generic; a model adds a thin
integration file (SACSIM23: `C:\git\SACOG\src\Dashboard.rsc`) that maps its
Args onto the options.

- **Window.** Caliper's WebView2 control (`<TransCAD>\webview\CaliperControlLibrary.dll`,
  type `CaliperControlLibrary.CaliperWebView`, TransCAD 9 and later) in a
  `CreateDotNetControl` window named "ABM Dashboard". The library folder is
  mapped to `https://abm.lib/`, so the viewer fetches packages as it would from
  a web server, with no server process. The page is
  `https://abm.lib/index.html?scenario=<id>`; `?scenario=` overrides the
  viewer's stored scenario so the window follows the flowchart.
- **The viewer must be a real copy in the library.** WebView2 does not follow
  junctions or symlinks under a mapped folder. `dashboard.py site --library <lib>`
  writes `<lib>/_viewer/` and `<lib>/index.html`; the build runner calls it
  after every build.
- **Start-up is asynchronous.** WebView2 starts after the control is created;
  `ABM Dashboard Wait Ready` pumps messages with `Pause()` until
  `CoreWebView2` exists (up to 20 s) before mapping the host and navigating.
- **Placement.** GISDK has no docking call for a .NET control window, so
  `ABM Dashboard Tile` puts the flowchart (the "COM Control" window named
  "Model - ...") on the left 38% of the frame and the dashboard on the right 62%.
- **Build.** `ABM Dashboard Build` runs `Dashboard Supply Export` (geometry),
  then `<program> build ...` and `<program> site ...` through `RunProgram`
  (the program is `dashboard.exe`, or `dashboard.py` run with `py`), logs to
  the given file, throws on a non-zero exit, and reloads the window if open.

Install into a model's source tree with
`py dashboard.py gisdk --dest <model>\src\dashboard` and list both `.rsc`
files in the model's compile list.

## Run

1. In TransCAD (model step, end-of-run hook, or a one-off macro):

   ```gisdk
   Macro "Dashboard Export base_2020"
       Args = null
       Args.OutputDir  = "C:\\git\\SACOG\\scenarios\\base_2020\\output"
       Args.ConfigFile = "C:\\git\\ABM_Dashboard\\adapters\\transcad\\sacsim23.json"
       Args.PackageDir = "C:\\git\\SACOG\\scenarios\\_dashboard_library\\base_2020"
       Return(RunMacro("Dashboard Supply Export", Args))
   endMacro
   ```

   Compile it together with `export_supply.rsc`. Set `Args.WriteLinks = 1` to
   have GISDK write `links_<period>.csv` as well (the fallback path).

2. Producer, either as part of the whole package (registered adapter `transcad_supply`, see `adapter.py`):

   ```bash
   py dashboard.py build --run "C:\git\SACOG\scenarios\base_2020\output" --project projects/sacsim23/project.json --library "C:\git\SACOG\scenarios\_dashboard_library"
   ```

   with this entry in the project's `producers` list:
   `{"adapter": "transcad_supply", "run_dir": "{run_dir}", "options": {"config_path": "../../adapters/transcad/sacsim23.json"}}`.
   Options: `config_path` (required), `links` (`python` | `gisdk`), `geometry` (`auto` | `require` | `skip`).
   `auto` uses a geometry staged by step 1 if there is one, and otherwise keeps the package's geometry_id.

   Or on its own:

   ```bash
   py -m producer.supply.build --run "C:\git\SACOG\scenarios\base_2020\output" --config adapters/transcad/sacsim23.json --library "C:\git\SACOG\scenarios\_dashboard_library" --scenario base_2020
   ```

## A config for another TransCAD model

Copy `sacsim23.json` and change the names. The config holds:
- Field templates: `{dir}` is the direction prefix, `{period}` the period id,
  `{class}` the assignment class, `{index}` the transit period position.
- `class_groups`.
- `fclass_map`, with standard and native codes.
- `show_filter`, in the summary-spec filter language: `[[field, op, value], ...]`,
  AND-ed. Operators are `=`, `!=`, `<`, `<=`, `>`, `>=`, `in` and `not in`.
- Period definitions, including `capacity_hours`.
- Transit and diagnostics file layouts.

Text tables (`text_tables`) are whitespace-separated, with columns named in
order.
