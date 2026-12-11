# SACSIM23 -- TransCAD conversion

The TransCAD version of SACOG's SACSIM23 travel model, converted from Cube
Voyager, with a model-output dashboard that opens inside TransCAD. The DaySim ABM
core is unchanged and is not part of this repo: what is here replaces the Cube
scripting that surrounds it -- 64 `RUN PGM` blocks across network prep, skimming,
the external / airport / commercial vehicle models, matrix assembly, assignment,
and the transit chain.

**To install and run the model, follow [Setting up and running the
model](#setting-up-and-running-the-model) below.** No experience with GitHub is
needed.

## Status

**The conversion is complete and the model runs.** All fifteen step files are
written, `Args.[Disable Steps]` is empty, and `mtp_2035` and `base_2020` have
each run end to end -- three feedback iterations plus the post-loop chain,
converged. `mtp_2050` has not been run.

---

## Setting up and running the model

These steps take you from nothing to a running SACSIM23 model in TransCAD, with
the dashboard, on a Windows computer. You will:

1. Check the computer has what the model needs.
2. Get access to the model on GitHub and copy it to your computer with GitHub Desktop.
3. Download the DaySim engine and the scenario inputs, and unzip them into the model folder.
4. Open the model in TransCAD and run a scenario.
5. Look at the results in the dashboard.

Allow about 30 minutes for steps 1 to 4, plus the run itself (6 to 10 hours per
scenario, depending on your machine's configuration).

### 1. What the computer needs

| | |
|---|---|
| **Windows** | Windows 10 or 11, 64-bit. |
| **TransCAD** | **TransCAD 10.0, build 40755 or later.** The model checks this when it opens and refuses an older build. TransCAD's window title (or **Help > About**) shows the version and build, for example "TransCAD 10.0.40760". |
| **Microsoft Visual C++ 2010 Redistributable (x64)** | DaySim needs it. Many computers already have it; if not, download "Microsoft Visual C++ 2010 Service Pack 1 Redistributable Package (x64)" from Microsoft and install it. Without it the DaySim step fails with an error about reading OMX files that names a managed wrapper, not the missing runtime. |
| **Disk space** | About 3 GB for the model and inputs, plus **about 45 GB for each scenario you run** (the run's outputs). Use a local drive, not a network drive. |
| **Time** | 6 to 10 hours for a full run of one scenario, depending on your machine's configuration. The dashboard is rebuilt at the end of the run (about 15 minutes more). |
| **Microsoft Edge WebView2** | The dashboard window uses it. It is part of Windows 11 and comes with Microsoft Edge on Windows 10, so nothing is usually needed. |

You do **not** need Python, Java or any other software. The dashboard is a
compiled program included with the model.

### 2. Copy the model to your computer

The model lives in a private GitHub repository (a project folder whose history
GitHub keeps): **Caliper-Corporation/SACOG**. You copy it to your computer once
("clone" it), and later you can download updates with one click.

**2a. Accept the invitation**

1. If you do not have a GitHub account, create one at <https://github.com/signup>
   (free) and tell Caliper the account name, so we can invite you.
2. Caliper sends an invitation by email. Open it and click **View invitation**,
   then **Accept invitation**. (You can also find it at
   <https://github.com/Caliper-Corporation/SACOG/invitations> while signed in.)
3. Check that you can see the model at <https://github.com/Caliper-Corporation/SACOG>.

**2b. Install GitHub Desktop**

GitHub Desktop is GitHub's free point-and-click program for copying and updating
repositories.

1. Download it from <https://desktop.github.com> and install it.
2. Start it and choose **Sign in to GitHub.com**. Sign in with the account you
   were invited with. When it asks to configure Git, keep the suggested name and
   email and continue.

**2c. Clone the model**

1. Pick where the model will go. Any folder works, but use one with a **short
   path and no spaces**, for example `C:\Models`. Create it in File Explorer if it
   does not exist. (Avoid OneDrive, Documents and Desktop folders: OneDrive tries
   to sync the 45 GB of outputs, and long paths can trouble some model files.)
2. In GitHub Desktop choose **File > Clone repository...**.
3. On the **GitHub.com** tab, select **Caliper-Corporation/SACOG**.
4. Set **Local path** to your folder from step 1 plus `\SACOG`, for example
   `C:\Models\SACOG`.
5. Click **Clone**. It downloads a few hundred megabytes, so it can take a few minutes.

When it finishes you have the model folder (for example `C:\Models\SACOG`). The
rest of these steps call it **the model folder**, and the paths below are inside
it. It contains, among other things:

```
sacsim23.model          the model (you open this in TransCAD)
src\                    the model code
abm_dashboard\          the dashboard program
scenarios\              scenario folders (the inputs go here in step 3)
parameters\
...
```

### 3. Download and unzip the DaySim engine and the inputs

The repository holds the model but not its data. The data comes as three zip
files in a shared OneDrive folder. **For access, contact Vince Bernardin at
<vince@caliper.com>.**

| Zip file | What it is | Size |
|---|---|---|
| `SACSIM23_DaySim.zip` | the DaySim engine and its coefficients | 3.5 MB |
| `SACSIM23_base_2020_inputs.zip` | inputs for the 2020 base scenario | 141 MB |
| `SACSIM23_mtp_2035_inputs.zip` | inputs for the 2035 MTP scenario | 151 MB |

Download all three. **Each one is unzipped into the model folder** (each zip
already contains the right folders inside it):

1. In File Explorer, right-click the zip file and choose **Extract All...**.
2. In the box **Files will be extracted to this folder**, replace what Windows
   suggests with the model folder (for example `C:\Models\SACOG`).
3. Click **Extract**. Repeat for the other two zips.

**Check the result.** These must exist exactly, inside the model folder:

```
daysim\software\DaySim.exe
daysim\coefficients\
scenarios\base_2020\input\networks\
scenarios\base_2020\input\tables\
scenarios\base_2020\input\transit\
scenarios\base_2020\input\daysim\
scenarios\mtp_2035\input\networks\
    (and the same for mtp_2035)
```

If Windows added an extra folder named after the zip (for example
`SACSIM23_DaySim\daysim\` in the model folder), the destination still had the
zip's name on the end. Move the inner folder up so the paths match the list above.

The DaySim engine is licensed to SACOG; please do not pass the DaySim zip on
outside SACOG.

### 4. Open the model in TransCAD and run a scenario

**4a. One-time TransCAD setting: miles.** Every distance in the model is in miles.
In TransCAD choose **Edit > Preferences**, and on the **System** tab set
**Map Units** to **Miles**. (The model warns you when it opens if this is not set.)

**4b. Open the model.**

1. Start TransCAD.
2. Choose **File > Open**, go to the model folder, and open **`sacsim23.model`**.
   (If you do not see it, set the file type list in the Open dialog to show model
   files or all files.)
3. The model's flowchart opens. The first time, TransCAD compiles the model code,
   which takes a few seconds. A **Dashboard** menu appears in TransCAD's menu bar.

**4c. Choose a scenario and run it.**

1. On the main toolbar, open the drop-down list (it shows **Design or Edit Model**
   or a scenario name) and choose the scenario: **base_2020** or **mtp_2035**.
   Only scenarios whose inputs you unzipped in step 3 can run.
2. Click the **Run** button on the toolbar (the one that runs the model once), or
   right-click an empty part of the flowchart and choose **Run Model**.
3. Leave TransCAD running. A full run takes 6 to 10 hours, depending on your
   machine's configuration: the steps light up in
   the flowchart as they run, and the feedback loop runs three times. Keep the
   computer from sleeping during the run.

When the run finishes, the scenario's outputs are in
`scenarios\<scenario>\output\` in the model folder.

### 5. The dashboard

The dashboard shows the run's results in a window inside TransCAD: population and
land use, travel patterns, highway and transit results, VMT, equity, and
comparisons between scenarios.

- **It is built automatically at the end of every run** (the last part of the
  Post Process step, about 15 minutes), and then it opens beside the flowchart.
- **After that, it opens by itself** whenever you open the model, showing the
  scenario selected in TransCAD.
- **Before your first run there is nothing to show**, so no window opens.
  **Dashboard > Open dashboard** says so too.
- **Dashboard > Rebuild dashboard for this scenario** rebuilds it from a
  scenario's existing outputs (about 15 minutes), for example if the end-of-run
  build was skipped.

In the dashboard:

- The **Scenario** and **Reference** lists at the top choose what you look at and
  what it is compared with. Run both base_2020 and mtp_2035 to compare them.
- Every chart and map has a **Table** option with the same numbers, and a
  **Download CSV** link.
- **Save a shareable copy** (in the left sidebar) saves the dashboard as a single
  HTML file that opens in any web browser and works offline, so you can send it to
  people who do not have TransCAD.

### Getting updates

When Caliper publishes changes:

1. Close the model in TransCAD.
2. In GitHub Desktop, select the **SACOG** repository and click **Fetch origin**,
   then **Pull origin** if it appears.
3. Open the model again. Your inputs and outputs are not touched by an update.

Do not edit the model's files unless you mean to: GitHub Desktop lists any edited
file under **Changes**, and edits can get in the way of updates.

### If something goes wrong

| What you see | What to do |
|---|---|
| The model refuses to open, naming a TransCAD version or build | Install TransCAD 10.0 build 40755 or later. |
| "Set the system units to miles..." when the model opens | Do step 4a. |
| A step fails immediately saying an input file is missing | Check the folder list in step 3; most often an extra folder level from unzipping. |
| The DaySim step fails with a message about OMX or a managed wrapper | Install the Visual C++ 2010 Redistributable (x64), step 1. |
| The run stops partway with a disk error | Free up space: each scenario's outputs need about 45 GB. |
| No dashboard window | It appears after a scenario has run. Use **Dashboard > Open dashboard**; if it says there is no output yet, run the scenario (or use **Dashboard > Rebuild dashboard for this scenario** if the outputs exist). |
| The dashboard window is blank or shows an error | Close the window and use **Dashboard > Open dashboard**. If it persists, send Caliper the file `scenarios\<scenario>\output\_summaries\dashboard_build.txt`. |

For anything else, contact Caliper with a description of what you did, the
scenario, and a screenshot of any message.

---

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

---

## About the repository

### What is in it

| | |
|---|---|
| `sacsim23.model`, `ModelConfig.json`, `sacsim23.scenarios` | the model project |
| `src\*.rsc` | the fifteen model steps |
| `src\flow_chart\` | the generated `.parameters`, the plugin macros, the menus, the styles |
| `src\Dashboard.rsc`, `src\dashboard\` | the dashboard's TransCAD side: the window, the Dashboard menu, the end-of-run rebuild |
| `abm_dashboard\` | the dashboard program (compiled; built from Caliper's ABM_Dashboard project) |
| `scenarios\_dashboard_library\` | the dashboard's one-time setup (map geometry, settings, traffic counts); each run adds its scenario's results here |
| `vdf\` | the volume-delay function: `sacsim.vdf` is the built plugin and the deliverable, `sacsim.c` is its source |
| `dataprep\` | what BUILDS a scenario's inputs out of the delivery, and `make_data_zips.py`, which packages the data zips of step 3 |
| `validation\` | the checking tools and their reports |
| `analysis\` | what was established by reading the Cube source and the documentation |

### What is NOT in git

Model data (networks, matrices, route systems, tables), every scenario's
`input\` and `output\` tree, the staged DaySim engine, and the drivers'
working files. The raw parcel file alone is 465 MB and it is a copy of client
data. The `.gitignore` says why in each case. The DaySim engine and the scenario
inputs come as the zips of step 3, made by `dataprep\make_data_zips.py`.

### Building a scenario

`dataprep\` converts the delivery into a scenario input tree: networks, route
systems, transit tables, lookup tables and the DaySim staging. It reads
`..\from_client\` and `..\working\`, neither of which is in git. Without it a
clone cannot produce inputs, so it is tracked even though it is conversion
apparatus rather than model code.

### Running it unattended

`validation\run_full.rsc` runs one scenario start to finish unattended --
Initialization, three feedback iterations, then the post-loop chain -- in 6 to
10 hours, depending on the machine's configuration.
`validation\run_iteration.rsc` runs a single span so a failure can be diagnosed
in minutes. Neither replaces the other.

`Args.Iteration` does not carry itself: the framework re-seeds it from the
`.parameters` default on every run, so a bounded re-entry must override it or
it silently runs at iteration-1 semantics. Both drivers print the seeded value
beside the override.
