#!/usr/bin/env bash
#
# Build sacsim.vdf and run layer 1 of its verification.
#
#     bash build.sh            build, then verify against the deck
#     bash build.sh --build    build only
#
# Layer 2 (the live-TransCAD load test) is a separate step because it needs a
# running product:
#
#     python <skill-gisdk>/scripts/gisdk_native.py run-file probe_vdf.rsc
#
# See README.md for what each layer proves and what neither of them does.

set -euo pipefail
cd "$(dirname "$0")"

# --- toolchain -------------------------------------------------------------
# Rtools' mingw. ucrt64 links the Universal CRT, which ships with Windows 10+;
# mingw64 would link msvcrt instead. Either works, ucrt64 is preferred.
GCC=""
for root in /c/rtools45 /c/rtools44 /c/rtools43 /c/rtools42 /c/rtools41 /c/rtools40; do
    for sub in ucrt64 mingw64 x86_64-w64-mingw32.static.posix; do
        if [ -x "$root/$sub/bin/gcc.exe" ]; then
            GCC="$root/$sub/bin/gcc.exe"
            break 2
        fi
    done
done
if [ -z "$GCC" ]; then
    echo "no Rtools mingw gcc found. Install Rtools; the plugin needs a" >&2
    echo "64-bit C toolchain and there is no way around that." >&2
    exit 2
fi
echo "toolchain: $GCC ($("$GCC" -dumpversion), $("$GCC" -dumpmachine))"
# objdump lives beside gcc and is not otherwise on PATH; the export-table
# check below silently skips without it, which is worse than not having it.
export PATH="$(dirname "$GCC"):$PATH"

# --- SDK headers -----------------------------------------------------------
# Copied rather than included from the install, so the build does not depend
# on a path that varies by machine. They are unmodified.
SDK=""
for d in "/c/Program Files/TransCAD 10.0/GISDK/VDF" \
         "/c/Program Files/TransCAD 9.0/GISDK/VDF"; do
    [ -d "$d" ] && SDK="$d" && break
done
if [ -n "$SDK" ]; then
    for f in VDFDLL.H VDF_Include.c; do
        if ! cmp -s "$SDK/$f" "$(echo "$f" | tr 'A-Z' 'a-z')" 2>/dev/null &&
           ! cmp -s "$SDK/$f" "$f" 2>/dev/null; then
            echo "note: local $f differs from the SDK's, or is new; refreshing"
            cp "$SDK/VDFDLL.H" vdfdll.h
            cp "$SDK/VDF_Include.c" VDF_Include.c
            break
        fi
    done
fi

# --- build -----------------------------------------------------------------
# The -D is REQUIRED under anything but MSVC. Without it vdfdll.h falls back to
# the obsolete 16-bit `_export` keyword and GCC errors on every single export,
# which reads like a broken SDK rather than a macro problem.
"$GCC" -O2 -Wall -shared -static-libgcc \
     -D"DLLEXPORT=__declspec(dllexport)" \
     -o sacsim.vdf sacsim.c
echo "built sacsim.vdf"

"$GCC" -O2 -Wall -o harness.exe harness.c
echo "built harness.exe"

# --- the export table must match a shipped plugin's -------------------------
if ! command -v objdump >/dev/null 2>&1; then
    echo "WARNING: no objdump on PATH -- export table NOT checked" >&2
elif [ ! -f "/c/Program Files/TransCAD 10.0/bpr.vdf" ]; then
    echo "WARNING: no shipped bpr.vdf to compare against -- export table NOT checked" >&2
else
    exports() {
        objdump -p "$1" | awk '/\[Ordinal\/Name Pointer\]/,/^$/' \
            | grep -oE "VDF[A-Za-z_]*|InitVDFDLL" | sort
    }
    if diff <(exports "/c/Program Files/TransCAD 10.0/bpr.vdf") \
            <(exports sacsim.vdf) >/dev/null; then
        echo "exports: identical to the shipped bpr.vdf (13 symbols)"
    else
        echo "WARNING: export table differs from bpr.vdf's:" >&2
        diff <(exports "/c/Program Files/TransCAD 10.0/bpr.vdf") \
             <(exports sacsim.vdf) >&2 || true
    fi
fi

if [ "${1:-}" = "--build" ]; then
    exit 0
fi

# --- layer 1 ---------------------------------------------------------------
echo
python oracle.py --emit-grid grid.csv
./harness.exe grid.csv harness.csv sacsim.vdf
echo
python oracle.py --check harness.csv
