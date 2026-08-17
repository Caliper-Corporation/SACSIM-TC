// ===========================================================================
// omx_seam_probe.rsc -- the DaySim OMX seam check, supply side
//
// Run this in TransCAD, then run `audit_omx_seam.py`, which reads the OMX
// files this writes and applies DaySim's own reader rules to them.
//
// WHAT IS BEING CHECKED, AND WHY IT NEEDS A PROBE AT ALL
// -----------------------------------------------------
// DaySim reads an OMX skim's zone lookup ONLY when the file's `lookup` group
// holds exactly ONE dataset:
//
//     H5GroupId luGroup = H5G.open(dataFile, "lookup");
//     if (H5G.getNumObjects(luGroup) == 1L) { ...read the map... }
//     int mappingKey = (lookupMap == null) ? (row + 1) : lookupMap[row];
//
// TransCAD writes one dataset per DIMENSION, so the map is ignored and row N
// is read as zone N. That makes the export's ROW ORDER the contract with
// DaySim, and a wrong order produces plausible numbers in the wrong cells --
// which no total, mean or matrix statistic can detect. S-18.
//
// So the probe writes matrices whose every cell states which zone pair it
// belongs to:
//
//     value = row_zone * 1000 + column_zone
//
// and the audit reads them back POSITIONALLY, the way DaySim does. Two zone
// sets, because the difference between them IS the finding:
//
//     contig   1, 2, 3, 4    what the converted export produces
//     gapped   1, 2, 3, 5    what exporting a SUBSET would produce
//
// This is deliberately a toy. It validates the MECHANISM -- row order, the
// lookup-group count, and the dataset type -- on a matrix small enough to
// state its own answer. The production check on a real skim is the same audit
// pointed at a real `.omx` with a real O-D pair, and it needs the model to
// have run.
// ===========================================================================

Macro "OMX Seam Probe"
    // ---- inputs (edit if the scratch location moves) ----
    dir = "C:\\projects\\SACOG\\converted_model\\validation\\_omx_probe\\"

    cases = {{"contig", {1, 2, 3, 4}},
             {"gapped", {1, 2, 3, 5}}}

    if GetDirectoryInfo(dir, "All") = null
        then Throw("OMX Seam Probe: create the folder first: " + dir)

    for c = 1 to cases.length do
        label = cases[c][1]
        ids = cases[c][2]
        mtx = dir + "order_" + label + ".mtx"
        omx = dir + "order_" + label + ".omx"

        for f in {mtx, omx} do
            if GetFileInfo(f) <> null then DeleteFile(f)
        end

        obj = CreateObject("Matrix", {Empty: TRUE})
        obj.CreateFromArrays({
            RowIDs: ids,
            ColIDs: ids,
            // The core names are SACSIM's, so the audit also confirms that an
            // OMX dataset is named after its core and therefore that DaySim's
            // roster addresses resolve.
            MatrixNames: {"datih07_2", "dadih07_2"},
            RowIndexName: "RowZoneIndex",
            ColIndexName: "ColumnZoneIndex",
            NewMatrixInfo: {FileName: mtx, MatrixLabel: "omx seam probe " + label,
                            DataType: "Double", Compressed: 1, ColumnMajor: 0}})

        m = CreateObject("Matrix", mtx)
        for i = 1 to ids.length do
            v = Vector(ids.length, "Double", {Constant: 0})
            for j = 1 to ids.length do
                v[j] = ids[i] * 1000 + ids[j]
            end
            m.SetVector({Core: "datih07_2", Row: ids[i], Vector: v})
            m.SetVector({Core: "dadih07_2", Row: ids[i], Vector: v})
        end

        // The export HighwaySkimming uses. `Type: "Double"` is required:
        // DaySim reads each dataset into a double buffer while passing the
        // file's own datatype as the memory type.
        mc = m.datih07_2
        newm = CopyMatrix(mc, {{"File Name", omx},
                               {"Label", "omx seam probe " + label},
                               {"OMX", "True"},
                               {"Type", "Double"}})
        newm = null
        m = null

        if GetFileInfo(omx) = null
            then Throw("OMX Seam Probe: no OMX written for " + label)
    end

    Return(1)
endMacro
