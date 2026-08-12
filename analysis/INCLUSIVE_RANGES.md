# Inclusive ranges and list membership -- R0.3 sweep

Cube's `IF (VAR = a-b)` is a **membership test**, not subtraction, and
`IF (VAR = a,b,c)` is membership in a list. Both mistranslate silently:
the GISDK compiles, runs, and produces wrong answers with no error. This
file is the complete catalogue for SACSIM23, swept before any authoring.

Source: `RUN_sacsim23_2035_AO181_pricing.s` and the three companion
scripts, 2035 delivery. The 2050 scripts are identical apart from
`auto_cost_per_mile`, so this catalogue covers both.

**Rule when converting:** every entry below becomes an explicit GISDK
membership expression. A range becomes `x >= a and x <= b`. A list
becomes a chain of `or` comparisons. Never a subtraction.

## The one line that proves the point

    EXCLUDELINK = ((li.capclass-(10.0*int(li.capclass*0.1))) = 1,6,8,9)

Both meanings of the same symbols appear here. The inner
`li.capclass - (10.0*int(li.capclass*0.1))` **is** arithmetic: it is
`capclass mod 10`. The outer `= 1,6,8,9` is list membership. A converter
that treats `-` uniformly gets this line wrong in one direction or the
other. Occurs at lines 1144, 1156, 4763, 4775 (transit skim and transit
assignment `GENERATE` blocks).

## Membership tests inside conditionals

The silent-failure class. All 25 instances.

### `RUN_sacsim23_2035_AO181_pricing.s`

| Line | Test | Kind | Context |
|---|---|---|---|
| 190 | `capclass = 1,6,8,9,16,18,26,36,40,46,51,56` | list | Network init, link classification |
| 192 | `capclass = 2,22,24` | list | Same block, `elseif` |
| 199 | `capclass = 0,7,99,61` | list | Guarded with `\|\| speed=0` |
| 474 | `li.capclass = 0,7,99,61` | list | Distance skim, `ADDTOGROUP=1` exclusion |
| 1093 | `p = 1-5` | range | Transit skim cluster process select |
| 1264 | `_func = 1,6,8,9` | list | Daily volume, `delete` |
| 1952 | `mode = 1-10` | range | DaySim trips to matrices |
| 1952 | `pathtype = 0-9` | range | Same test, **starts at 0** |
| 2279 | `mode = 1-10` | range | Auto trips by period |
| 2279 | `pathtype = 0-9` | range | Same test |
| 2285 | `mode = 3,4,5` | list | With `dpurp=10` |
| 2293 | `mode = 3,4,5` | list | With `dorp=1` |
| 2924 | `seg = 1,2` | list | Airport segment grouping |
| 2925 | `seg = 3,4` | list | Airport segment grouping |
| 4703 | `p = 1-5` | range | Transit assignment cluster process select |
| 5036 | `ri.mode = 1-4` | range | Transit roll-up |

### `sacsim23 attach skims to trips_MTP_181.s`

| Line | Test | Kind | Context |
|---|---|---|---|
| 20 | `p = 1,2,3,5,6,7` | list | Period select, **skips 4** (md5) |
| 461 | `mode = 1,2,6,7,8` | list | Skim attach by mode |
| 467 | `mode = 3,4,5,9` | list | `ELSEIF` companion to the above |

### `sacsim23 DayNet vmt_new.s` -- RAD to county mapping

| Line | Test | County |
|---|---|---|
| 19 | `rad = 1-29` | Sacramento |
| 20 | `rad = 30-36` | Sutter |
| 21 | `rad = 40-47` | Yuba |
| 22 | `rad = 50-57` | Yolo |
| 23 | `rad = 70-82` | Placer |
| 24 | `rad = 85-96` | El Dorado |

**Note the gaps**: 37-39, 48-49, 58-69, 83-84, and 97+ map to no county.
A RAD in a gap leaves `county` unset. Whether that is intentional (no
such RAD exists) or a latent defect needs checking against the actual
RAD values in `TAZ21RAD07.txt` when this script is converted. Candidate
for `DEFECT_REGISTER.md`.

## Ranges in keywords, not conditionals

These are unambiguous in context but still convert to explicit bounds.

| Line | Keyword | Range | Meaning |
|---|---|---|---|
| 1136, 4755 | `fromnode` / `tonode` | `31-2999` / `3000-20000` | Zone centroids to stop nodes, walk access `GENERATE` |
| 1148, 4767 | `fromnode` / `tonode` | `3000-20000` both | Stop to stop, transfer `GENERATE` |
| 1534, 3333, 3334 | `losrange` | `1-200` | Gravity model LOS band |

**Node-number ranges are model conventions, not standards.** Centroids
are 31-2999 and transit stop nodes are 3000-20000 in THIS model. Confirm
against the actual network before relying on either.

Also in `PTfactor.*.txt`: `delmode=1-2` (modes 1 and 2), and
`xferfactor=2.0, from=1-18, to=1-18` (mode pairs). Same rule applies.

## Constructs that LOOK like ranges and are not

Do not convert these as membership tests.

- **`MO=1-24`, `mo=1-11`, `mo=7-16`** and similar on `FILEO MATO`: these
  enumerate output matrix work arrays. They are lists of cores to write,
  handled by the matrix output spec, not by a conditional.
- **`RANGE=1-100-1`, `range=1-4-1`** in `FREQUENCY`: a **triple**, min to
  max by step. Reading the first two numbers as a range and dropping the
  step is wrong.
- **`ProcessList=1-3`** in `DistributeIntraStep`: Cube Cluster process
  list, dropped entirely in the first conversion pass.
- **Skim function mode lists** are expressions, not ranges. SACOG writes
  `timea(0,12,-17)` correctly for modes 12 through 17. Writing `12-17`
  there would evaluate to `-5`. Preserve the comma form.
