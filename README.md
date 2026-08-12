# SACSIM23 -- TransCAD conversion

The TransCAD version of SACOG's SACSIM23 travel model, converted from Cube
Voyager. The DaySim ABM core is unchanged: this repo replaces the Cube
scripting that surrounds it.

Source delivery lives in `..\from_client\` and is read-only. Project
orientation, running log, and open work live one level up in `..\CLAUDE.md`,
`..\LOG.md`, and `..\TODO.md`.

## Status

Scaffolding. No model code authored yet. See `..\TODO.md`.

## What goes in this repo

Code and configuration only:

- `.rsc` step macros
- the `.model` flowchart, `.parameters`, `.scenarios`, `.styles`
- conversion artifacts: `ARGS_REGISTRY.md`, `DEFECT_REGISTER.md`,
  `VALIDATION_REPORT.md`, `errors_left_unfixed.md`
- data-prep macros and scripts

Model data (networks, matrices, route systems, tables) is gitignored. It
lives on disk at the paths the `.parameters` file declares.

## Running the model

Not yet runnable. DaySim is invoked as an external process from within the
feedback loop, the same way the Cube script does it, so a run needs the
DaySim binaries and its config / coefficient files present.
