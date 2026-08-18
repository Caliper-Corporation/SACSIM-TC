// ===========================================================================
// probe_external_trips.rsc -- do the external trips have exactly one end
// outside the region?
//
// `trips.external.mtx` is assignable vehicle demand for four purposes, and
// every trip in it is by definition an IX or an XI: one end at a gateway
// (zones 1 to 30) and one end internal. Nothing in the matrix should sit in
// the internal-by-internal block, because those trips belong to DaySim.
//
// That is a STRUCTURAL claim a total cannot test. A mis-indexed matrix, an
// off-by-one in the gateway list, or a distribution that ignored the barrier
// would all produce a plausible grand total and put mass in the wrong block.
//
// The arithmetic is inclusion-exclusion on the four blocks:
//
//     internal-internal = total - gatewayRows - gatewayCols + gatewayBoth
//
// and it should come out at zero. `EM Worker Distribution` enforces this
// upstream by setting the impedance to 32767 on gateway-to-gateway cells,
// so the gateway-gateway block should be near zero too -- through trips are
// a separate table (`?_thru.dbf`), not this one.
// ===========================================================================

Macro "ProbeExternalTrips"
    f = "C:\\projects\\SACOG\\converted_model\\scenarios\\mtp_2035" +
        "\\output\\demand\\trips.external.mtx"
    report = "C:\\projects\\SACOG\\converted_model\\validation" +
             "\\external_trips_probe.txt"
    ext_max = 30

    m = CreateObject("Matrix", f)
    cores = m.GetCoreNames()
    ids = m.GetVector({Core: cores[1], Index: "Row"})
    n = ids.length

    gateways = null
    for i = 1 to n do
        if ids[i] <= ext_max then gateways = gateways + {r2i(ids[i])}
    end

    lines = {"external trips block structure -- mtp_2035",
             "=========================================", "",
             "file    : " + f,
             "cores   : " + String(cores.length),
             "zones   : " + String(n),
             "gateways: " + String(gateways.length) + " (ids at or below " +
             String(ext_max) + ")", ""}

    // The BASE index names, taken off the matrix rather than assumed. A
    // vector has no `.name` property, so the index cannot be recovered from
    // the id vector; GetIndexNames is the way back to the full-zone index.
    existing = m.GetIndexNames()
    base_row = existing[1][1]
    base_col = existing[2][1]
    if ArrayPosition(existing[1], {"Gate"}, ) > 0
        then m.DeleteMatrixIndex("Gate")
    m.AddIndexFromIDs("Gate", {List: gateways, Dimension: "Both"})

    lines = lines + {"core          total        gatewayRows   gatewayCols" +
                     "   gwXgw        internal x internal"}

    for c in cores do
        m.SetRowIndex(base_row)
        m.SetColIndex(base_col)
        v = m.GetVector({Core: c, Marginal: "Row Sum"})
        total = VectorStatistic(v, "Sum", )

        m.SetRowIndex("Gate")
        v = m.GetVector({Core: c, Marginal: "Row Sum"})
        grows = VectorStatistic(v, "Sum", )

        m.SetColIndex("Gate")
        v = m.GetVector({Core: c, Marginal: "Row Sum"})
        gboth = VectorStatistic(v, "Sum", )

        m.SetRowIndex(base_row)
        v = m.GetVector({Core: c, Marginal: "Row Sum"})
        gcols = VectorStatistic(v, "Sum", )
        m.SetColIndex(base_col)

        ii = total - grows - gcols + gboth
        lines = lines + {"  " + c + "   " + Format(nz(total), "*.00") +
                         "   " + Format(nz(grows), "*.00") +
                         "   " + Format(nz(gcols), "*.00") +
                         "   " + Format(nz(gboth), "*.00") +
                         "   " + Format(nz(ii), "*.00")}
    end

    m = null

    lines = lines + {"", "The last column is the finding. It should be ZERO:",
                     "an external trip has one end at a gateway, so nothing",
                     "belongs in the internal-by-internal block.",
                     "",
                     "gwXgw should also be near zero -- EM Worker Distribution",
                     "sets the impedance to 32767 on gateway-to-gateway cells,",
                     "and through trips are a separate table."}

    fh = OpenFile(report, "w")
    for l in lines do
        WriteLine(fh, l)
    end
    CloseFile(fh)
    Return(1)
endMacro
