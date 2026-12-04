# SACSIM23 -- TransCAD conversion

**To install and run the model, start with [SETUP.md](SETUP.md).** It walks
through copying the model with GitHub Desktop, unzipping the inputs and DaySim,
running a scenario in TransCAD, and the model-output dashboard.

The TransCAD version of SACOG's SACSIM23 travel model, converted from Cube
Voyager. The DaySim ABM core is unchanged and is not part of this repo: what
is here replaces the Cube scripting that surrounds it -- 64 `RUN PGM` blocks
across network prep, skimming, the external / airport / commercial vehicle
models, matrix assembly, assignment, and the transit chain.

## Status

**The conversion is complete and the model runs.** All fifteen step files are
written, `Args.[Disable Steps]` is empty, and `mtp_2035` and `base_2020` have
each run end to end -- three feedback iterations plus the post-loop chain,
converged. `mtp_2050` has not been run.

## What a clone gives you, and what it does not

**You get the model.** You do NOT get a runnable scenario, because the model
data is not in git and should not be: the raw parcel file alone is 465 MB and
it is a copy of client data. See "Building a scenario" below.

| | |
|---|---|
| `sacsim23.model`, `ModelConfig.json`, `sacsim23.scenarios` | the model project |
| `src\*.rsc` | the fifteen model steps |
| `src\flow_chart\` | the generated `.parameters`, the plugin macros, the styles |
| `vdf\` | the volume-delay function: `sacsim.vdf` is the built plugin and the deliverable, `sacsim.c` is its source |
| `dataprep\` | what BUILDS a scenario's inputs out of the delivery |
| `validation\` | the checking tools and their reports |
| `analysis\` | what was established by reading the Cube source and the documentation |

**Requires TransCAD 10.0 build 40755.** The model pins itself with a
`Requires` clause and an older build refuses at open. DaySim additionally
needs the 64-bit Visual C++ 2010 redistributable; without it the OMX read
fails with a message that names the managed wrapper and not the missing
runtime.

## The documents that state what differs from Cube

These are the conversion's product as much as the code is, and they are the
first thing to read before trusting a number:

- **`errors_left_unfixed.md`** -- the client-facing statement: what was
  preserved, what could not be carried, and what each costs.
- `DEFECT_REGISTER.md` -- source defects reproduced deliberately (`D-*`),
  conversion substitutions (`S-*`), inert mechanisms (`I-*`). Every entry
  carries a Status and a Priority.
- `UPGRADES.md` -- deliberate changes that cannot alter a number (`U-*`).
- `ARGS_REGISTRY.md` -- the canonical `Args` names.
- `MODEUSE_vs_MAINMODE.md` -- read before touching the transit skim.

**The goal of the conversion is faithful reproduction, defects included.** A
silently corrected defect is indistinguishable from a conversion error once
outputs differ. Anything that looks wrong was reproduced and registered
instead, with one exception, S-37, which is a calibrated parameter and says so.

## Building a scenario

`dataprep\` converts the delivery into a scenario input tree: networks, route
systems, transit tables, lookup tables and the DaySim staging. It reads
`..\from_client\` and `..\working\`, neither of which is in git. Without it a
clone cannot produce inputs, so it is tracked even though it is conversion
apparatus rather than model code.

## Running it

`validation\run_full.rsc` runs one scenario start to finish unattended --
Initialization, three feedback iterations, then the post-loop chain -- in about
ten hours. `validation\run_iteration.rsc` runs a single span so a failure can
be diagnosed in minutes. Neither replaces the other.

`Args.Iteration` does not carry itself: the framework re-seeds it from the
`.parameters` default on every run, so a bounded re-entry must override it or
it silently runs at iteration-1 semantics. Both drivers print the seeded value
beside the override.

## What is NOT in git

Model data (networks, matrices, route systems, tables), every scenario's
`input\` and `output\` tree, the staged DaySim engine, and the drivers'
working files. The `.gitignore` says why in each case.
