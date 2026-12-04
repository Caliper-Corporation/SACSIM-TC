# Setting up and running SACSIM23 in TransCAD

These instructions take you from nothing to a running SACSIM23 model in TransCAD,
with the model-output dashboard, on a Windows computer. No experience with GitHub
is needed.

You will:

1. Check the computer has what the model needs.
2. Get access to the model on GitHub and copy it to your computer with GitHub Desktop.
3. Download the scenario inputs and the DaySim engine, and unzip them into the model folder.
4. Open the model in TransCAD and run a scenario.
5. Look at the results in the dashboard.

Allow about 30 minutes for steps 1 to 4, plus the run itself (about 10 hours per
scenario).

---

## 1. What the computer needs

| | |
|---|---|
| **Windows** | Windows 10 or 11, 64-bit. |
| **TransCAD** | **TransCAD 10.0, build 40755 or later.** The model checks this when it opens and refuses an older build. TransCAD's window title (or **Help > About**) shows the version and build, for example "TransCAD 10.0.40760". |
| **Microsoft Visual C++ 2010 Redistributable (x64)** | DaySim needs it. Many computers already have it; if not, download "Microsoft Visual C++ 2010 Service Pack 1 Redistributable Package (x64)" from Microsoft and install it. Without it the DaySim step fails with an error about reading OMX files. |
| **Disk space** | About 3 GB for the model and inputs, plus **about 45 GB for each scenario you run** (the run's outputs). Use a local drive, not a network drive. |
| **Time** | About 10 hours for a full run of one scenario. The dashboard is rebuilt at the end of the run (about 15 minutes more). |
| **Microsoft Edge WebView2** | The dashboard window uses it. It is part of Windows 11 and comes with Microsoft Edge on Windows 10, so nothing is usually needed. |

You do **not** need Python, Java or any other software. The dashboard is a compiled
program included with the model.

---

## 2. Copy the model to your computer

The model lives in a private GitHub repository (a project folder that GitHub keeps
the history of): **Caliper-Corporation/SACOG**. You copy it to your computer once
("clone" it), and later you can download updates with one click.

### 2a. Accept the invitation

1. If you do not have a GitHub account, create one at <https://github.com/signup>
   (free) and tell Caliper the account name, so we can invite you.
2. Caliper sends an invitation by email. Open it and click **View invitation**,
   then **Accept invitation**. (You can also find it at
   <https://github.com/Caliper-Corporation/SACOG/invitations> while signed in.)
3. Check that you can see the model at <https://github.com/Caliper-Corporation/SACOG>.

### 2b. Install GitHub Desktop

GitHub Desktop is GitHub's free point-and-click program for copying and updating
repositories.

1. Download it from <https://desktop.github.com> and install it.
2. Start it and choose **Sign in to GitHub.com**. Sign in with the account you invited.
   When it asks to configure Git, keep the suggested name and email and continue.

### 2c. Clone the model

1. Pick a folder for models with a **short path and no spaces**, for example
   `C:\Models`. Create it in File Explorer if it does not exist.
   (Avoid OneDrive, Documents and Desktop folders: OneDrive tries to sync the 45 GB
   of outputs, and long paths can trouble some model files.)
2. In GitHub Desktop choose **File > Clone repository...**.
3. On the **GitHub.com** tab, select **Caliper-Corporation/SACOG**.
4. Set **Local path** to `C:\Models\SACOG` (your folder from step 1, plus `\SACOG`).
5. Click **Clone**. It downloads a few hundred megabytes, so it can take a few minutes.

When it finishes you have the model folder, `C:\Models\SACOG`. It contains, among
other things:

```
C:\Models\SACOG\
    sacsim23.model          the model (you open this in TransCAD)
    src\                    the model code
    abm_dashboard\          the dashboard program
    scenarios\              scenario folders (inputs go here in step 3)
    parameters\
    ...
```

The rest of these instructions call this folder **the model folder**.

---

## 3. Download and unzip the inputs and the DaySim engine

The repository holds the model but not its data. The data comes as zip files in a
shared folder:

**[LINK TO THE SHARED FOLDER]**

Download these files:

| Zip file | What it is | Unzip it into |
|---|---|---|
| **[DAYSIM ZIP NAME]** | the DaySim engine and its coefficients | the model folder, so that it creates `C:\Models\SACOG\daysim\` |
| **[BASE 2020 INPUTS ZIP NAME]** | inputs for the 2020 base scenario | `C:\Models\SACOG\scenarios\base_2020\`, so that it creates `...\base_2020\input\` |
| **[MTP 2035 INPUTS ZIP NAME]** | inputs for the 2035 MTP scenario | `C:\Models\SACOG\scenarios\mtp_2035\`, so that it creates `...\mtp_2035\input\` |

How to unzip a file to the right place in Windows:

1. In File Explorer, right-click the zip file and choose **Extract All...**.
2. In the box **Files will be extracted to this folder**, type the folder from the
   table above (for example `C:\Models\SACOG\scenarios\base_2020`). Clear the
   **Show extracted files when complete** box if you like.
3. Click **Extract**.

**Check the result.** Windows sometimes adds an extra folder named after the zip
(for example `base_2020\base_2020_inputs\input\`). The model will not find its
data if that happens. When you are done, these must exist exactly:

```
C:\Models\SACOG\daysim\software\DaySim.exe
C:\Models\SACOG\daysim\coefficients\
C:\Models\SACOG\scenarios\base_2020\input\networks\
C:\Models\SACOG\scenarios\base_2020\input\tables\
C:\Models\SACOG\scenarios\base_2020\input\transit\
C:\Models\SACOG\scenarios\base_2020\input\daysim\
C:\Models\SACOG\scenarios\mtp_2035\input\networks\
    (and the same for mtp_2035)
```

If you see an extra folder level, move its contents up one level so the paths
match the list above.

---

## 4. Open the model in TransCAD and run a scenario

### 4a. One-time TransCAD setting: miles

Every distance in the model is in miles. In TransCAD choose
**Edit > Preferences**, and on the **System** tab set **Map Units** to **Miles**.
(The model warns you when it opens if this is not set.)

### 4b. Open the model

1. Start TransCAD.
2. Choose **File > Open**, go to the model folder, and open **`sacsim23.model`**.
   (If you do not see it, set the file type list in the Open dialog to show model
   files or all files.)
3. The model's flowchart opens. The first time, TransCAD compiles the model code,
   which takes a few seconds. A **Dashboard** menu appears in TransCAD's menu bar.

### 4c. Choose a scenario and run it

1. On the main toolbar, open the drop-down list (it shows **Design or Edit Model**
   or a scenario name) and choose the scenario: **base_2020** or **mtp_2035**.
   Only scenarios whose inputs you unzipped in step 3 can run.
2. Click the **Run** button on the toolbar (the one that runs the model once), or
   right-click an empty part of the flowchart and choose **Run Model**.
3. Leave TransCAD running. A full run takes about 10 hours: the steps light up in
   the flowchart as they run, and the feedback loop runs three times. Keep the
   computer from sleeping during the run.

When the run finishes, the scenario's outputs are in
`C:\Models\SACOG\scenarios\<scenario>\output\`.

---

## 5. The dashboard

The dashboard shows the run's results in a window inside TransCAD: population and
land use, travel patterns, highway and transit results, VMT, equity, and
comparisons between scenarios.

- **It is built automatically at the end of every run** (the last part of the
  Post Process step, about 15 minutes), and then it opens beside the flowchart.
- **After that, it opens by itself** whenever you open the model, showing the
  scenario selected in TransCAD.
- **Before your first run there is nothing to show**, so no window opens.
  **Dashboard > Open dashboard** says so too.
- **Dashboard > Rebuild dashboard for this scenario** rebuilds it from a scenario's
  existing outputs (about 15 minutes), for example if the end-of-run build was
  skipped.

In the dashboard:

- The **Scenario** and **Reference** lists at the top choose what you look at and
  what it is compared with. Run both base_2020 and mtp_2035 to compare them.
- Every chart and map has a **Table** option with the same numbers, and a
  **Download CSV** link.
- **Save a shareable copy** (in the left sidebar) saves the dashboard as a single
  HTML file that opens in any web browser and works offline, so you can send it to
  people who do not have TransCAD.

---

## Getting updates

When Caliper publishes changes:

1. Close the model in TransCAD.
2. In GitHub Desktop, select the **SACOG** repository and click **Fetch origin**,
   then **Pull origin** if it appears.
3. Open the model again. Your inputs and outputs are not touched by an update.

Do not edit the model's files directly unless you mean to; GitHub Desktop lists
any edited file under **Changes**, and edits can get in the way of updates.

---

## If something goes wrong

| What you see | What to do |
|---|---|
| The model refuses to open, naming a TransCAD version or build | Install TransCAD 10.0 build 40755 or later. |
| "Set the system units to miles..." when the model opens | Do step 4a. |
| A step fails immediately saying an input file is missing | Check the folder list at the end of step 3; most often an extra folder level from unzipping. |
| The DaySim step fails with a message about OMX or a managed wrapper | Install the Visual C++ 2010 Redistributable (x64), section 1. |
| The run stops partway with a disk error | Free up space: each scenario's outputs need about 45 GB. |
| No dashboard window | It appears after a scenario has run. Use **Dashboard > Open dashboard**; if it says there is no output yet, run the scenario (or use **Dashboard > Rebuild dashboard for this scenario** if the outputs exist). |
| The dashboard window is blank or shows an error | Close the window and use **Dashboard > Open dashboard**. If it persists, send Caliper the file `scenarios\<scenario>\output\_summaries\dashboard_build.txt`. |

For anything else, contact Caliper with a description of what you did, the
scenario, and a screenshot of any message.
