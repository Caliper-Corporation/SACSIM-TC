/*
 * harness.c -- layer 1 of the VDF verification: exercise sacsim.vdf as a DLL,
 * with no TransCAD anywhere.
 *
 *     harness.exe grid.csv harness.csv [path\to\sacsim.vdf]
 *
 * The GISDK `VDF` class cannot evaluate a compiled plugin -- `Delay()` throws
 * `Array not initialized` inside the DLL, because a compiled VDF expects a
 * NETWORK context rather than a bare parameter vector. So the only way to
 * check the math is to LoadLibrary the plugin and call its exports directly,
 * which is what this does. It runs in milliseconds and needs no session.
 *
 * It reads a grid of (flow, t0, capacity, curveid, ramp, preload) rows, calls
 * VDFValue, VDFValues, VDF_Derivative and VDF_Integral on each, and writes the
 * results out for `oracle.py --check` to diff against the deck's own TC
 * expressions. This program deliberately knows NOTHING about the curve: it is
 * a driver, not a second implementation.
 *
 * It also dumps the introspection exports -- parameter count, slot names and
 * defaults, and the label -- which is where a slot-order mistake shows up
 * first.
 *
 * Build:
 *     gcc -O2 -Wall -o harness.exe harness.c
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

/* Must match sacsim.c's enum exactly. The harness builds the Cost array the
 * engine would build, so it has to agree on the layout. */
enum { T0, CAPACITY, CURVEID, RAMPMETER, PRELOAD, TYPE, CURRENT, N_FIELDS };

#define VDF_LABELSIZE 64
#define MAXROWS 20000

typedef void   (*fn_init)(int *);
typedef long   (*fn_nparams)(void);
typedef short  (*fn_params)(char **);
typedef short  (*fn_defaults)(double *);
typedef short  (*fn_label)(char *);
typedef short  (*fn_bounds)(short *, short *, float *, float *);
typedef double (*fn_value)(double *, long *, float **, short *);
typedef void   (*fn_values)(double *, float **, long *, short *);

static float  col[N_FIELDS][MAXROWS];
static float *Cost[N_FIELDS];
static short  disabled[MAXROWS];
static double flowv[MAXROWS];

static double g_flow[MAXROWS];
static double g_t0[MAXROWS];
static double g_cap[MAXROWS];
static int    g_curve[MAXROWS];
static int    g_ramp[MAXROWS];
static double g_pre[MAXROWS];

int main(int argc, char **argv)
{
    const char *gridfile = argc > 1 ? argv[1] : "grid.csv";
    const char *outfile  = argc > 2 ? argv[2] : "harness.csv";
    const char *dllpath  = argc > 3 ? argv[3] : "sacsim.vdf";

    HMODULE h;
    fn_init      Init;
    fn_nparams   NParams;
    fn_params    Params;
    fn_defaults  Defaults;
    fn_label     Label;
    fn_bounds    Bounds;
    fn_value     Value;
    fn_values    Values;
    fn_value     Deriv;
    fn_value     Integ;

    FILE  *fp;
    char   line[512];
    long   n = 0, i;
    int    status = 0;
    char   label[VDF_LABELSIZE];
    char  *names[16];
    char   namebuf[16][VDF_LABELSIZE];
    double defs[16];
    short  req[16], chk[16];
    float  lo[16], hi[16];
    long   nparams;

    h = LoadLibraryA(dllpath);
    if (!h)
        {
        fprintf(stderr, "LoadLibrary failed on %s (error %lu)\n",
                dllpath, GetLastError());
        return 2;
        }

    Init     = (fn_init)     (void *)GetProcAddress(h, "InitVDFDLL");
    NParams  = (fn_nparams)  (void *)GetProcAddress(h, "VDF_GetNParameters");
    Params   = (fn_params)   (void *)GetProcAddress(h, "VDF_GetParameters");
    Defaults = (fn_defaults) (void *)GetProcAddress(h, "VDF_GetDefaults");
    Label    = (fn_label)    (void *)GetProcAddress(h, "VDF_GetLabel");
    Bounds   = (fn_bounds)   (void *)GetProcAddress(h, "VDF_GetFunctionBounds");
    Value    = (fn_value)    (void *)GetProcAddress(h, "VDFValue");
    Values   = (fn_values)   (void *)GetProcAddress(h, "VDFValues");
    Deriv    = (fn_value)    (void *)GetProcAddress(h, "VDF_Derivative");
    Integ    = (fn_value)    (void *)GetProcAddress(h, "VDF_Integral");

    if (!Init || !NParams || !Params || !Defaults || !Label || !Bounds ||
        !Value || !Values || !Deriv || !Integ)
        {
        fprintf(stderr, "one or more exports missing from %s\n", dllpath);
        return 2;
        }

    /* The host hands the plugin a status pointer first; without it the plugin
     * writes through its own static and nothing is reported back. */
    Init(&status);

    nparams = NParams();
    for (i = 0; i < 16; i++)
        names[i] = namebuf[i];
    Params(names);
    Defaults(defs);
    Label(label);
    Bounds(req, chk, lo, hi);

    printf("plugin: %s\n", dllpath);
    printf("label : %s\n", label);
    printf("slots : %ld\n", nparams);
    for (i = 0; i < nparams; i++)
        printf("   %ld  %-10s default=%-14g required=%d checkbounds=%d "
               "bounds=[%g, %g]\n",
               i + 1, names[i], defs[i], req[i], chk[i], lo[i], hi[i]);
    printf("\n");

    fp = fopen(gridfile, "r");
    if (!fp)
        {
        fprintf(stderr, "cannot open %s\n", gridfile);
        return 2;
        }
    if (!fgets(line, sizeof(line), fp))     /* header */
        {
        fprintf(stderr, "%s is empty\n", gridfile);
        return 2;
        }

    while (fgets(line, sizeof(line), fp) && n < MAXROWS)
        {
        double flow, t0, cap, pre;
        int    curve, ramp;

        if (sscanf(line, "%lf,%lf,%lf,%d,%d,%lf",
                   &flow, &t0, &cap, &curve, &ramp, &pre) != 6)
            continue;

        g_flow[n]  = flow;
        g_t0[n]    = t0;
        g_cap[n]   = cap;
        g_curve[n] = curve;
        g_ramp[n]  = ramp;
        g_pre[n]   = pre;

        col[T0][n]        = (float)t0;
        col[CAPACITY][n]  = (float)cap;
        col[CURVEID][n]   = (float)curve;
        col[RAMPMETER][n] = (float)ramp;
        col[PRELOAD][n]   = (float)pre;
        col[TYPE][n]      = 0.0f;
        col[CURRENT][n]   = 0.0f;
        flowv[n]          = flow;
        disabled[n]       = 0;
        n++;
        }
    fclose(fp);

    for (i = 0; i < N_FIELDS; i++)
        Cost[i] = col[i];

    /* The vectorised form writes into Cost[CURRENT]; call it once over the
     * whole grid, then compare element by element against the scalar form.
     * The engine's hot path is the vectorised one and it is easy to fix a bug
     * in only one of the two. */
    Values(flowv, Cost, &n, disabled);

    fp = fopen(outfile, "w");
    if (!fp)
        {
        fprintf(stderr, "cannot write %s\n", outfile);
        return 2;
        }
    fprintf(fp, "flow,t0,capacity,curveid,ramp,preload,"
                "vdfvalue,vdfvalues,derivative,integral\n");

    for (i = 0; i < n; i++)
        {
        double v, d, ig;

        v  = Value(&flowv[i], &i, Cost, disabled);
        d  = Deriv(&flowv[i], &i, Cost, disabled);
        ig = Integ(&flowv[i], &i, Cost, disabled);

        fprintf(fp, "%.10g,%.10g,%.10g,%d,%d,%.10g,%.17g,%.17g,%.17g,%.17g\n",
                g_flow[i], g_t0[i], g_cap[i], g_curve[i], g_ramp[i], g_pre[i],
                v, (double)col[CURRENT][i], d, ig);
        }
    fclose(fp);

    printf("evaluated %ld rows -> %s\n", n, outfile);
    if (status != 0)
        printf("WARNING: the plugin set tc_status = %d\n", status);

    FreeLibrary(h);
    return 0;
}
