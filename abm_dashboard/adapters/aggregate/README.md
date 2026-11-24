# Aggregate demand adapter (W7)

This adapter reads OD matrices by segment, purpose, mode and period and writes
the canonical `od_demand` table (DATA_CONTRACT §3). It serves auxiliary models
(external, commercial vehicle and truck, airport, special generators) and,
later, the whole demand side of a trip-based model. The code is generic. All
model knowledge is in `<model>.json` (first config: `sacsim23.json`).

```
py dashboard.py build --producer aggregate --run <scenario>\output --project projects\sacsim23\project.json --library <library>
```

W1's producer builds it from the project's `producers` entry
`{"adapter": "aggregate", "options": {"config_path": ...}, "specs": {...}}`, and
constructs `AggregateAdapter(run_dir=, scratch_dir=, log=, config_path=)`.

The adapter needs W1's `producer/` and `engine/` on the path, plus numpy,
duckdb and TransCAD's `CaliperMTX.dll` (see *Reading TransCAD matrices*
below). The adapter writes Parquet to a scratch folder outside the repo, then
runs `specs/std/aux_demand/aux_demand.json` and `specs/aggregate/*.json`. It writes those
tables and `aux_demand_reconciliation` into the package with
`"producer": "aggregate"`.

## od_demand rows

| column | meaning |
|---|---|
| source | `abm`, `external`, `cv`, `airport`, … (stream config) |
| segment | free-form sub-market within the source (`ix_xi`, `xx`, `2_axle`, `vot1`, …) |
| stream | the config stream id (native drill-down and reconciliation) |
| purpose / purpose_native | standard and native purpose; NULL where the matrix has no purpose (ABM vehicle matrices) |
| mode / mode_native | standard and native mode or vehicle class |
| assign_class | the highway assignment class the stream loads onto (NULL if not assigned) |
| period | highway assignment period |
| origin_zone, dest_zone | zones; the producer adds `origin_<level>` / `dest_<level>` geography columns |
| od_type | `ii`, `ix`, `xi` or `xx`, from the config's external zone ranges |
| trips | person trips; NULL where the source has no person-trip concept |
| vehicles | highway vehicle trips; NULL if the stream is not assigned |
| vmt | vehicles × skim distance; NULL without a `distance` entry |

Only non-zero cells are written. Daily = sum over periods.

## Config schema

- `zones.external`: `[[lo, hi], ...]`, the zone ranges treated as external
  (used for `od_type`).
- `paths`: named folders. `{run_dir}` and `{scenario_dir}` are given, and later
  entries can use earlier ones.
- `periods`: the period ids, in output order.
- `matrices`: `{key: path}`. A `{period}` in the path makes it a per-period
  matrix, read once per period. Others are daily and read once.
- `factor_tables`: per-period factors from whitespace text tables.
  `columns` are positional, `key_column` holds the period key, and
  `period_keys` maps period ids to that key.
- `constants`: named numbers (and `_doc*` strings, which are ignored).
- `distance`: `{key: [{matrix, core, weight}]}`. A stream's distance is the
  weighted sum of these skim cores. Core names may use `{period}`.
- `codes`: `{purpose|mode: {native: standard}}`. Every native code used by a
  stream must be listed.
- `streams[]`: one per row group. An entry without `id` is a comment.
  - `source`, `segment`, `purpose_native`, `mode_native`, `assign_class`,
    `periods` (optional subset).
  - `unit`: `person` means the terms are person trips, and `vehicles` =
    trips / `occupancy` if `occupancy` is given (otherwise NULL).
    `vehicle` means the terms are vehicle trips and `trips` is NULL.
  - `terms[]`: `{matrix, core, transpose, factors[], divide[]}`. The cell value
    is the core value (or its transpose) × the product of `factors` ÷ the
    product of `divide`. Each factor is a number, `const.<name>` or
    `<factor_table>.<column>` (that period's value).
  - `distance`: key into `distance`.
- `checks[]`: reconciliation (see `checks.py`).
  - `matrix_cells` compares, cell by cell, the selected streams' vehicles by
    `assign_class` with the sum of the listed cores of a model matrix.
  - `text_log` compares with totals in a text log, either per period by a code
    column or as daily sums of columns.
  - `package_table` compares daily stream totals by `assign_class` with
    columns of a table another producer wrote into the same package. For
    SACSIM23 this is W2's `network_by_fclass` `vmt_<group>`, with a ±5%
    tolerance. It reads the package (the seam), never another producer's
    model files, and reports "skipped" if that table isn't there yet.

The semantics are deliberately small. Every stream is a linear combination of
matrix cores with scalar per-period factors, and that covers time-of-day
splits, PA→OD (core + transpose), occupancy and symmetrization. A C++/C# port
needs a matrix reader, a dense accumulator and this loop.

## Reading TransCAD matrices (recommendation)

**Read `.mtx` files through `CaliperMTX.dll`** (`tcmatrix.py`, ctypes). This is
Caliper's own matrix C API, shipped with TransCAD.
- It reads any matrix file in place, without starting TransCAD or exporting
  anything first.
- Speed: about 0.2 s per 2315² core.
- It uses only the standard library (ctypes) plus numpy, so it compiles under
  Nuitka.
- The native product calls the same DLL.

Process exit hangs unless every handle is released (`MATRIX_Done`) and the DLL
is unloaded (`UnloadMatDLL`). `tcmatrix` does both at exit.

The fallback, for machines without TransCAD, is a GISDK step that exports the
needed cores to OMX. Reading OMX needs h5py, which is not installed and is
heavier to bundle. Exporting to CSV is not recommended: dense 2315² matrices
are about 5 M rows per core.

## SACSIM23: which matrix holds what (no double counting)

| file | contents | source |
|---|---|---|
| `autotrips.<per>.mtx` | DaySim vehicle trips: DA/S2/S3 × VOT1-3 (9 cores) | abm only |
| `trips.external.mtx` | daily PA person trips xwk/xpb/xsh/xsr, gateway at one end | external IX/XI |
| `trips.thru.mtx` | daily non-directional vehicles auxx/c3xx, 60 gateway pairs | external XX |
| `trips.cv.mtx` | daily CV2X/CV3X gravity vehicle trips | cv |
| `trips.airport.mtx` | person trips by 7 access modes + 6 vehicle cores, airport column (zone 1283) | airport |
| `pnrautopersik.airport.mtx` | origin→lot leg of airport drive-to-transit | airport |
| `veh.aux.<per>.mtx` | step 46: all auxiliary demand, DA/S2/S3/C2/C3 (sources mixed) | reconciliation |
| `veh.<per>.mtx` | autotrips + veh.aux, split over 3 VOT classes (15 cores) | reconciliation |
| `veh.avg.<per>.mtx` | MSA average actually assigned | not used |

`autotrips` (ABM) and `veh.aux` (auxiliary) are disjoint. They are summed only
in `veh.<per>`, so reading the components never double counts. Reading
`veh.<per>` together with either component would double count. The
`veh_aux_cells` and `veh_total_cells` checks confirm that the streams
reproduce both matrices cell by cell.
