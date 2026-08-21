// ===========================================================================
// probe_capacity_floor.rsc -- is the S-25 capacity floor doing its job, or is
// the capacity build wrong?
//
// S-25 records that a link whose assignment capacity computes to zero is
// floored to one vehicle, because the delay function declares a capacity lower
// bound and TransCAD enforces a plugin's declared bounds during network
// preprocessing. The register's own acceptance test is written down:
//
//     "Watch it on the first run anyway. The logged count is the evidence: a
//      large number, or a number that includes links with an ordinary
//      free-flow time, means the capacity build is wrong rather than that the
//      guard is doing its job."
//
// The first run logged 9,471 AB and 13,148 BA of 22,667 links on `h07`. That
// is half the network, which is a large number by any reading, so this probe
// answers the second half of the test: WHICH links, and do they have an
// ordinary free-flow time?
//
// The three innocent explanations, and how to tell them apart:
//
//   a one-way link          the reverse direction has no lanes coded, so its
//                           capacity is zero and always was. Expected to
//                           dominate the BA count, and to be unreachable.
//   a zero-capacity class   `SPDCAP CAPACITY` is 0 for capacity classes 7, 62,
//                           63 and 99 -- a park-and-ride dummy, a centroid
//                           connector, and two unusable classes.
//   an unusable link        Cube step 1 gives it a free-flow time of 9999
//                           minutes, so no path uses it at any capacity.
//
// The worrying set is what is left: a link with lanes, an ordinary capacity
// class, and an ordinary free-flow time, whose capacity still came out zero.
// Every one of those is reachable by a path and is now modelled at one vehicle
// per hour. The probe counts that set FIRST and breaks it down by capacity
// class, which is what says whether a class is missing from the SPDCAP table.
//
// Run it after `Highway Assignment` has at least reached `HA Prepare Network`
// on the period below -- the fields it reads are written there.
// ===========================================================================

Macro "ProbeCapacityFloor"
    SCENARIO = "mtp_2035"
    PERIOD = "h07"

    links = "C:\\projects\\SACOG\\converted_model\\scenarios\\" + SCENARIO +
            "\\output\\networks\\Highway.dbd"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\capacity_floor_probe.txt"

    // An ordinary free-flow time. Cube step 1 stamps the unusable links at
    // 9999 minutes, so anything at or above this is one of those.
    UNUSABLE = 9000

    if GetFileInfo(links) = null
        then Throw("ProbeCapacityFloor: no working network at " + links)

    lyr = CreateObject("Table", {FileName: links, LayerType: "Line"})
    lines = {"S-25 capacity floor -- which links, and are they reachable?",
             "==========================================================",
             "",
             "network : " + links,
             "period  : " + PERIOD,
             "unusable free-flow time at or above : " + String(UNUSABLE),
             ""}

    for d in {"AB", "BA"} do
        v_cap = nz(lyr.(d + "_" + PERIOD + "_ASGNCAP"))
        v_lanes = nz(lyr.(d + "_" + PERIOD + "_LANES"))
        v_class = nz(lyr.(d + "_CAPCLASS"))
        v_ff = nz(lyr.(d + "_FFTIME"))
        v_curv = nz(lyr.(d + "_SPDCURV"))

        n = v_cap.length
        floored = 0
        no_lanes = 0
        zero_class = 0
        unusable = 0
        worrying = 0
        dim by_class[200]

        for i = 1 to n do
            if v_cap[i] > 1 then continue
            // A capacity of exactly 1 is the floor's own signature. A link
            // whose real capacity is 1 vehicle does not exist in this network.
            floored = floored + 1
            k = r2i(v_class[i])
            // DEAD FIRST, and dead means what Cube step 1 means by it:
            // spdcurv 0 and a free-flow time of 9999. Those links are
            // genuinely unreachable and their capacity cannot matter.
            //
            // Everything else is LIVE -- it carries a real free-flow time and
            // a real speed-flow curve, so the capacity it is given decides its
            // congested time. Classifying by capacity CLASS instead, as the
            // register did, hides exactly the links that matter: capclass 62
            // and 63 have SPDCAP CAPACITY=0 and are NOT in Cube's dead list,
            // so every centroid connector lands here.
            if nz(v_curv[i]) = 0 or v_ff[i] >= UNUSABLE then do
                unusable = unusable + 1
                continue
            end
            if v_lanes[i] <= 0 then no_lanes = no_lanes + 1
            if k = 7 or k = 62 or k = 63 or k = 99 then zero_class = zero_class + 1
            worrying = worrying + 1
            if k >= 1 and k <= 200 then by_class[k] = nz(by_class[k]) + 1
        end

        lines = lines + {
            d + " direction",
            "  links                     : " + String(n),
            "  floored to capacity 1     : " + String(floored),
            "    ... DEAD (spdcurv 0, ff 9999), capacity cannot matter : " +
            String(unusable),
            "    ... LIVE, modelled at 1 vehicle                       : " +
            String(worrying),
            "        of the live ones, with no lanes coded : " +
            String(no_lanes),
            "        of the live ones, capclass 7/62/63/99 : " +
            String(zero_class)}

        if worrying > 0 then do
            lines = lines + {"", "  the LIVE floored links, by capacity class:"}
            for k = 1 to 200 do
                if nz(by_class[k]) > 0
                    then lines = lines + {"    class " + String(k) + "  " +
                                          String(by_class[k]) + " links"}
            end
        end
        lines = lines + {""}
    end

    lyr = null

    fh = OpenFile(report, "w")
    for i = 1 to lines.length do
        WriteLine(fh, lines[i])
    end
    CloseFile(fh)
    Return(1)
endMacro
