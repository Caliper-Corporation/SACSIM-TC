// SACSIM23 conversion -- clear the workspace before a route-system build
//
// Run this BEFORE rts3_build.rsc when a previous run left state behind.
//
// WHY THE TOOLCHAIN'S OWN `clean` IS NOT ENOUGH HERE
// `gisdk_native.py clean` closes maps and standalone views with CloseView.
// That fails outright ("CloseView returned an error") on a view whose
// underlying file has been DELETED, which is exactly the state rts2 leaves
// behind: it wipes each build folder and regenerates, so any route-system view
// still open from a previous run now points at nothing. One failed CloseView
// aborts the rest of the sweep, leaving most of the stale views in place.
//
// DropLayerFromWorkspace is the documented one-argument counterpart for a
// layer opened INTO THE WORKSPACE rather than into a map, which is what
// AddRSLayers and AddDBLayers produce. It is Tier-2 and used deliberately:
// those classes expose no drop method, so there is no Tier-1 form.
//
// WHAT GOES WRONG WITHOUT IT
// A route system whose layer names are already taken loads with NULL layer
// names, and AddRSLayers reports nothing. The failure surfaces later as
// "Table: No arguments provided", which names neither the collision nor the
// stale view that caused it.
//
// THE .err FILES ARE THE OTHER HALF. A failed build writes <base>l.err and
// TransCAD KEEPS THE HANDLE OPEN, so rts2 cannot wipe its build folder and the
// next inspection reads a STALE error file as fresh evidence. TransCAD owns
// the handle, so TransCAD is what can delete the file -- but only in a process
// that did not write it. If a delete below fails, RESTART TransCAD and re-run.
// See DEFECT_REGISTER S-03.

Macro "SACSIM RTS 0 Clean Workspace"

    cfg = "C:\\projects\\SACOG\\converted_model\\dataprep\\scenarios.bin"
    if GetFileInfo(cfg) = null then Throw("run scenarios.py first: " + cfg)

    // The layer names this pipeline creates: the route system's three, plus
    // the two TransitGeo layers the geometry export opens.
    names = {"Routes", "Stops", "Physical Stops", "Highway", "Nodes"}

    dropped = ""
    n_dropped = 0
    for nm in names do
        // Dropping a layer that is not there raises, so each is guarded by its
        // own handler rather than by a prior existence test: there is no
        // reliable "is this layer in the workspace" predicate.
        on error, notfound do
            goto next
        end
        DropLayerFromWorkspace(nm)
        n_dropped = n_dropped + 1
        dropped = dropped + " " + nm
        next:
        on error default
    end

    cf = CreateObject("Table", {FileName: cfg, ReadOnly: true})
    n_scen = cf.GetRecordCount()
    v_name = cf.NAME
    v_dir  = cf.SCENDIR
    cf = null

    n_err = 0
    n_stuck = 0
    stuck = ""
    for i = 1 to n_scen do
        rs_dir = v_dir[i] + "\\input\\transit\\rts\\"
        errs = GetDirectoryInfo(rs_dir + "*.err", "File")
        if errs = null then continue
        for e in errs do
            on error do
                n_stuck = n_stuck + 1
                stuck = stuck + "\n    " + v_name[i] + " " + e[1]
                goto nexterr
            end
            DeleteFile(rs_dir + e[1])
            n_err = n_err + 1
            nexterr:
            on error default
        end
    end

    report = "PROBE SACSIM rts workspace clean"
    report = report + "\nlayers dropped: " + String(n_dropped) + dropped
    report = report + "\n.err deleted  : " + String(n_err)
    if n_stuck > 0
        then report = report + "\n.err LOCKED   : " + String(n_stuck) + stuck +
                      "\n  RESTART TransCAD -- this process holds the handle."

    ShowMessage(report, , {Caption: "Debug: SACSIM rts clean"})

endMacro
