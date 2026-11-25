# DaySim demand adapter

The adapter reads DaySim's `_household`, `_person`, `_person_day`, `_tour` and
`_trip` TSVs, plus the parcel file named by `RawParcelPath` in the last
`config.run<N>.properties`. It reads them in place through DuckDB. It writes
canonical tables as Parquet to a scratch folder outside the repo (default
`%LOCALAPPDATA%\ABM_Dashboard\scratch\<project>\<scenario>`). The Parquet is
reused while the source files, `codes.json`, the geography config and
`code_version` are unchanged.

- `codes.json`: every native → standard code mapping and rule (modes,
  purposes, person types, transit submode, vehicle factors, auto occupancy
  class, worker type, PNR override, univ purpose, day pattern).
- `adapter.py`: one SELECT per canonical table. Only DaySim column names and
  joins live here.
- `validate.py`: checks against `_summaries/persontripslog.txt` and the parcel
  households. Results go to the package table `demand_validation`.

## Canonical tables (beyond the contract's key columns)

Every coded column also has a `_native` column holding the DaySim code (v0.2).

| table | extra columns |
|---|---|
| household | home_zone, auto_sufficiency (zero/insufficient/sufficient) |
| person | work/school parcel, work/school dist and time (auto skim), work_location_type (none/home/workplace), home_zone, hh_income, hh_vehicles |
| person_day | n_subtours, n_tours_<purpose>, person_type, home_zone |
| tour | source=abm, transit_submode, is_subtour, parent_tour_id, arrive/leave dest times, n_stops_out/in, dist, time, person_type, home_zone |
| trip | source=abm, transit_submode, direction, home_based, activity_end_min, veh_factor, veh_dist, tour_purpose, tour_mode, is_subtour, tour_dest_zone, person_type, home_zone |
| land_use | parcel_id, zone, households, jobs_total + 9 sectors, enroll_k8/9_12/univ |

Each `<prefix>_zone` column also gets `<prefix>_district` and `<prefix>_county`
from the project geography crosswalk.

## Mapping decisions worth knowing

- **Times** are minutes after midnight (0–1439), verified from the tour start
  hour distribution.
- **Drive-transit trips.** At trip level DaySim writes the transit leg of a
  park-and-ride tour as mode 6. Those legs become `drive_transit` when the tour
  mode is 7. The auto leg to the lot (purpose 10) keeps its auto mode.
  `persontripslog` has no mode 7, which agrees with this.
- **change_mode.** Purpose 10, the park-and-ride lot, maps to `change_mode`
  (PROPOSED).
- **univ purpose** is DaySim school purpose for `univ_student` persons.
- **Vehicle factors** match SACSIM23's assignment step: 1 / 0.5 / 0.3 for
  modes 3/4/5. TNC uses `dorp` 11/12/13 → 1 / 0.5 / 0.25.
- **worker_type.** SACSIM23's population codes `pwtyp` as a 0/1 flag, so
  full/part time comes from person type. Students who work are labelled
  full_time per the DaySim code, which overstates full-time work for SACSIM23.
- **day pattern.** M = any work or school tour, N = other home-based tours
  only, H = no tours. DaySim's `wkathome` is not used.
