// SACSIM23 conversion -- drop the workspace layers the rts pipeline opens
//
// Run this BEFORE rts3_build.rsc.
//
// WHY THE TOOLCHAIN'S OWN `clean` IS NOT ENOUGH HERE
// `gisdk_native.py clean` closes maps and standalone views with CloseView.
// That fails outright ("CloseView returned an error") on a view whose
// underlying file has been DELETED, which is exactly the state rts2 leaves
// behind: it wipes the build folder and regenerates, so any route-system view
// still open from a previous run now points at nothing. One failed CloseView
// aborts the rest of the sweep, leaving most of the stale views in place.
//
// DropLayerFromWorkspace is the documented one-argument counterpart for a
// layer opened INTO THE WORKSPACE rather than into a map, which is what
// AddRSLayers and AddDBLayers produce. It is Tier-2 and used deliberately:
// AddRSLayers / AddDBLayers expose no drop method, so there is no Tier-1 form.
//
// WHAT GOES WRONG WITHOUT IT
// A route system whose layer names are already taken loads with NULL layer
// names, and AddRSLayers reports nothing. The failure surfaces three lines
// later as "Table: No arguments provided", which names neither the collision
// nor the stale view that caused it.

Macro "SACSIM RTS 0 Clean Workspace"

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
        dropped = dropped + "\n    " + nm
        next:
        on error default
    end

    // The build writes a <base>l.err beside the route system when it rejects
    // rows, and it keeps the handle OPEN afterwards -- dropping every layer
    // does not release it. rts2_build_tables.py then cannot wipe its build
    // folder ("The process cannot access the file because it is being used by
    // another process") and aborts part-way, leaving no input tables behind.
    //
    // TransCAD owns the handle, so TransCAD is what can delete the file.
    rs_dir = "C:\\projects\\SACOG\\converted_model\\scenarios\\base_2020" +
             "\\input\\transit\\rts\\"
    n_err = 0
    errs = GetDirectoryInfo(rs_dir + "*.err", "File")
    if errs <> null then do
        for e in errs do
            DeleteFile(rs_dir + e[1])
            n_err = n_err + 1
        end
    end

    report = "PROBE SACSIM rts workspace clean"
    report = report + "\nlayers dropped: " + String(n_dropped) + dropped
    report = report + "\n.err files deleted: " + String(n_err)

    ShowMessage(report, , {Caption: "Debug: SACSIM rts clean"})

endMacro
