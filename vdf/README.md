# The SACSIM volume-delay function

`sacsim.vdf` is a compiled TransCAD delay-function plugin that reproduces Cube
step 49's `PHASE=ADJUST` `TC[n]` functions exactly.

It exists because no shipped TransCAD curve fits. Register entry **S-23**
carries the full argument; the short version is that SACSIM's curve is three
conical variants selected by link class, each with its own v/c multiplier and
its own ceiling, plus an additive ramp-metering delay with a second conical
form and a second ceiling. `emme2.vdf` is the "Conical Congestion Function"
and takes a single alpha with no multiplier, no ceiling and no additive term.
Refitting to BPR would move every congested time on every link and make a
validation difference unattributable.

| file | what it is |
|---|---|
| `sacsim.c` | the plugin. The curve, and nothing else |
| `sacsim.vdf` | the built 64-bit DLL |
| `harness.c` | layer 1: drives the DLL directly, with no TransCAD |
| `oracle.py` | the independent oracle, and the layer-1 checker |
| `probe_vdf.rsc` | layer 2: loads the plugin in a live TransCAD |
| `build.sh` | build and run both layers |
| `vdfdll.h`, `VDF_Include.c` | copied unmodified from the TransCAD SDK |
| `grid.csv`, `harness.csv`, `vdf_probe.txt` | the last run's output |

## Building

```
bash build.sh
```

The toolchain is Rtools' mingw. `build.sh` resolves it, and the two things
that matter are:

- **64-bit.** Every shipped `.vdf` is x64.
- **`-D"DLLEXPORT=__declspec(dllexport)"` is REQUIRED.** `vdfdll.h` defines
  `DLLEXPORT` as `__declspec(dllexport)` only under `_MSC_VER` and otherwise
  falls back to the obsolete 16-bit `_export` keyword. GCC rejects that with
  `expected '=', ',', ';', 'asm' or '__attribute__'` on *every* export, which
  reads like a broken SDK rather than a macro problem. The header guards the
  define with `#ifndef`, so supplying it on the command line needs no source
  edit.

Built with Rtools 4.0's `ucrt64` GCC 10.3.0 on 2026-08-17. The result imports
`KERNEL32` plus the Universal CRT (`api-ms-win-crt-*`), both of which ship
with Windows 10 and later. No `libgcc_s_seh-1.dll`, which is the dependency
that would make the plugin fail to load on another machine with no useful
message.

Its PE export table is **identical to the shipped `bpr.vdf`'s**, all thirteen
symbols, checked with `objdump -p`. `VDF_PreprocessExtra` has nothing to do
here (there is no power term to bound) and is exported anyway, so an absent
optional export is a question that does not arise.

## Verifying

Two layers, and both are needed. Layer 1 proves the MATH and says nothing
about whether TransCAD can load the DLL. Layer 2 proves the LOAD and says
nothing about whether the curve is right.

### Layer 1 -- the DLL against the deck's own expressions

```
python oracle.py --emit-grid grid.csv
./harness.exe grid.csv harness.csv sacsim.vdf
python oracle.py --check harness.csv
```

**The oracle does not know the curve constants.** `sacsim.c` carries them as
compiled-in literals; a harness that also carried them would prove only that
two copies of the same typo agree. So `oracle.py` reads the three `TC[n]=`
lines out of `RUN_sacsim23_2035_AO181_pricing.s`, rewrites Cube's expression
syntax into Python's with four textual substitutions, and evaluates that. A
wrong digit in the C shows up as a disagreement.

The GISDK `VDF` class cannot do this job: `Delay()` throws `Array not
initialized` inside a compiled plugin, which expects a network context rather
than a bare parameter vector. Hence a C harness that `LoadLibrary`s the DLL.

Last run, 832 grid rows over four curve ids, both ramp states, two preload
splits and thirteen flows from zero to forty times capacity:

| check | worst difference |
|---|---|
| `VDFValue` vs the deck | **0.000e+00** -- exact |
| `VDFValues` vs `VDFValue` | 3.052e-06, which is float storage |
| `VDF_Derivative` vs a central difference | 1.810e-10 |
| `VDF_Integral` vs refined Simpson | 1.003e-02, about 4e-7 relative |

`VDFValues` writes into `Cost[CURRENT]`, a `float*`. That is the SDK's own
contract and `bpr.c` does the same, so the vectorised form is the scalar one
at single precision and the comparison is at float epsilon rather than exact.

Four curve properties are asserted separately, because they are true of the
curve rather than of any one evaluation:

- every curve is **exactly** 1.0 at zero flow (`sqrt(36+1.21) = 6.1`,
  `sqrt(25+1.265625) = 5.125`, `sqrt(16+1.361111) = 4.1666...` are all exact)
- the ramp term is **+0.00042** at zero flow, not 0, because the deck rounds
  `1 - sqrt(1.06) = -0.0295630` to `-0.029`
- past the ceiling the multiplier is linear with slope 0.5 per unit v/c
- the curve is monotone non-decreasing

and **preload equivalence** -- flow `f` with preload `p` equals flow `f+p`
with no preload -- is checked on 272 totals that appear in the grid under both
splits. Preload is the slot a first assignment leaves at zero, so nothing
about a clean first run would otherwise say it works.

### Layer 2 -- the plugin in a live TransCAD

```
python <skill-gisdk>/scripts/gisdk_native.py run-file probe_vdf.rsc
```

Writes `vdf_probe.txt`. **Two shipped plugins are probed alongside as
controls**, because without one a silent probe failure reads as a plugin
failure and sends you back into C code that was fine.

Last run, TransCAD build 40755:

```
SACSIM (under test)
  label : SACSIM conical a=6/5/4 f=0.88/0.86/0.83
  slots : 5
    1 Time  <null>   2 Capacity  <null>   3 CurveID  1
    4 RampMeter  0   5 Preload  0
PASS: the slot order TransCAD reads matches Args.HwyVDFFields exactly.
```

The label is built at RUNTIME from the curve constants, so that string could
only have come from our compiled plugin loaded inside the TransCAD process.

**The `<null>` on the first two defaults is correct**, not a bug.
`VDF_GetDefaults` sets them to `flt_miss` to mean "no default, read the value
from the link", and GISDK surfaces `flt_miss` as null. Both controls show the
same thing on their first two slots, which is the single most useful thing
they tell you.

The same run confirmed live what S-23 had established from a string scan of
the compiled binaries: `emme2.vdf` reports four slots, `Time / Capacity /
Alpha / Preload`.

## The slot contract

`DelayFunction.Fields` is POSITIONAL against the plugin's own parameter order,
so the two must not drift. This order is fixed in three places and changing it
means changing all three in one commit:

    1  Time       free-flow time, minutes            AB_T0 / BA_T0
    2  Capacity   period capacity, vehicles          AB_<per>_ASGNCAP
    3  CurveID    1, 2 or 3, from SPDCURV            AB_SPDCURV
    4  RampMeter  1 if the link is metered, else 0   AB_<per>_RAMPMTR
    5  Preload    unused here, always 0              "None"

- `sacsim.c`'s `fieldname[]`
- `Args.HwyVDFFields`, read by `src\HighwayAssignment.rsc`
- S-23 in `DEFECT_REGISTER.md`

Slots 1 and 2 must be free-flow time and capacity in that order:
`VDF_GetFunctionBounds` force-sets both as required and the ordering is not
rearrangeable.

**Slot 1 is `AB_T0`, not `AB_FFTIME`, and the difference is D-37.** Cube step
49 recomputes the free-flow time on every link (`t0 = li.distance * 60 /
CmpNumRetNum(li.speed,'=',0,1,li.speed)`, line 3721) and never sentinels it,
while step 1's `time_1` -- which `AB_FFTIME` carries -- is 9999 on a dead link.
Cube holds both at once on the same link. This contract named `AB_FFTIME`
until 2026-08-23, and the binding matched it: 6,480 link-directions entered the
delay function at 9999 minutes, 3,837 of them capacity class 7, which is in no
Cube exclusion group and open to all fifteen classes.

`Initialization.rsc` registers `ASGNCAP` and `RAMPMTR` into the `.net` with
`AddLinkField`, and `HighwayAssignment.rsc` recomputes both per period and
pushes them in with `Network.Update`.

**The registration is deliberate but NOT required**, and that was measured
rather than assumed. `validation/probe_network_update.rsc` builds a network
registering one field and not a second, then updates the unregistered one: it
is absent from the `.net` before and present after, with no error, and a
positive control on the registered field passes so the probe is sound.
**`Network.Update` adds a field.**

An earlier draft of this README claimed the opposite and called the
registration mandatory. That was wrong -- it was extrapolated from the true
and neighbouring fact that editing the `.dbd` does not reach the `.net` until
something updates or rebuilds it. The registration stays because it puts the
whole delay-function parameter set in one place that can be read against
`Args.HwyVDFFields`, not because omitting it would break anything.

## What is NOT yet verified

The two layers above prove the math and the load. **Neither proves the ENGINE
drives the plugin the way we think** -- a slot that never arrives simply reads
as its default, so a run converges and reports a healthy gap while modelling
something else.

The check that settles it needs a completed assignment, which the model has
not run yet:

```
t/t0 from the run  =  AB_Time / AB_T0
t/t0 expected      =  the deck's TC expression at (flow + preload) / capacity
```

computed independently from the flow table and the link fields. Agreement
across every link at once confirms the engine calls the plugin, that each
declared slot binds from the field it was mapped to, and that the curve
reproduces its source. `oracle.py` already carries the expression parser that
check needs. It is the first thing to do after the first assignment.

**`Preload` needs its own evidence** when it is ever used. It is zero for a
first assignment, so nothing about a clean run says it works.
