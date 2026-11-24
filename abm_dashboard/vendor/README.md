# Vendored viewer libraries

The viewer has no build step (Node/npm is not part of the toolchain). These
minified, pinned files are loaded directly by `viewer/index.html` and inlined
into the single-file report by `viewer/build_report.py`. To upgrade one, replace
the file, update the version and hash here, and re-check the viewer.

| Library | Version | File | License | SHA-256 |
|---|---|---|---|---|
| MapLibre GL JS | 4.7.1 | `maplibre/maplibre-gl.js` | BSD-3-Clause (`maplibre/LICENSE.txt`) | `be9633c4d870e26fb37f1cfe5c5a77181667114003ea16207ac7850d8da8add1` |
| MapLibre GL CSS | 4.7.1 | `maplibre/maplibre-gl.css` | BSD-3-Clause | `576b085fdd9487a65a19215328c1e086c07ce5bf6da09b666b3806d3d008dae9` |
| d3 | 7.9.0 | `d3/d3.min.js` | ISC (`d3/LICENSE`) | `f2094bbf6141b359722c4fe454eb6c4b0f0e42cc10cc7af921fc158fceb86539` |
| Observable Plot | 0.6.16 | `plot/plot.umd.min.js` | ISC (`plot/LICENSE`) | `ee8e99124680704d3ea4878bdb786362c70a412b7b9eb988ae852827fd6e0711` |
| Overpass (variable, latin) | fontsource 5.1.0 | `fonts/overpass-latin-wght-normal.woff2` | SIL OFL 1.1 (`fonts/OFL.txt`) | `970c5a0e1747891e68f7ff12ef016b91a3e6a74d537219d81ab73512399a4a38` |

Sources: `https://cdn.jsdelivr.net/npm/<package>@<version>/...` (downloaded 2026-10-16).

Overpass is an open-source face derived from the US Highway Gothic signage
alphabet, chosen because it fits the subject matter.
