/*
 * sacsim.c -- SACSIM23's volume-delay function as a TransCAD VDF plugin.
 *
 * Reproduces Cube step 49's `PHASE=ADJUST` TC functions exactly.
 * Source: RUN_sacsim23_2035_AO181_pricing.s, lines 3805-3812.
 * Register: converted_model/DEFECT_REGISTER.md, S-23.
 *
 * THE SOURCE FORMULA
 * ------------------
 * Three curves selected by LINKCLASS = li.spdcurv, each a Spiess conical with
 * its own v/c multiplier and its own ceiling, plus an additive ramp-metering
 * delay with a second conical form and a second ceiling. The deck's own
 * comment states the family:
 *
 *     Conical (2 - beta) - alpha(1-x) + sqrt(alpha^2*(1-x)^2 + beta^2)
 *     where x = factor*v/c, beta = (2*alpha-1)/(2*alpha-2)
 *
 * and the three curves instantiate it as:
 *
 *     curve 1   alpha 6   factor 0.88   ceiling 9.1 + 0.5*(v/c)
 *     curve 2   alpha 5   factor 0.86   ceiling 7.2 + 0.5*(v/c)
 *     curve 3   alpha 4   factor 0.83   ceiling 5.3 + 0.5*(v/c)
 *
 * The ramp term is the same shape with alpha 18 and factor 1.8, normalised to
 * roughly ZERO at zero flow rather than to one, because it is an additive
 * delay in minutes rather than a multiplier:
 *
 *     ramp = -0.029 + sqrt(324*(1-1.8*vc)^2 + 1.06) - 18*(1-1.8*vc)
 *     capped at 12 + (v/c)
 *
 * so the whole function is
 *
 *     TC = T0 * min(conical_k(vc), ceil_k(vc))  +  ramp_flag * min(ramp(vc), 12+vc)
 *
 * THE CONSTANTS ARE THE DECK'S LITERALS, NOT DERIVED
 * ---------------------------------------------------
 * The deck writes `9/10`, `121/100`, `7/8`, `81/64`, `5/6`, `49/36`, `-0.029`
 * and `1.06`. Six of those are exactly (2 - beta) and beta^2 for their alpha,
 * but `-0.029` is NOT: the derived value is 1 - sqrt(1.06) = -0.0295630...,
 * and the deck rounds it. Deriving the constants would therefore change the
 * ramp delay by about 4.2e-4 minutes at every flow. The literals are used.
 *
 * A pleasant consequence worth knowing when reading the harness: all three
 * main curves evaluate to EXACTLY 1.0 at zero flow, because
 * sqrt(36+1.21) = 6.1, sqrt(25+1.265625) = 5.125 and sqrt(16+1.361111) =
 * 4.1666... are exact. The ramp term evaluates to +0.00042 rather than 0,
 * which is the rounding of -0.029 showing through.
 *
 * CURVE ID 0
 * ----------
 * Cube step 1 sets `spdcurv = 0` alongside `time_1 = 9999` for capacity
 * classes 0, 7, 61 and 99 and for any link with zero speed. Bentley states
 * that a link with no LINKCLASS defaults to LINKCLASS=1, and that is what
 * this plugin does for any id outside 1..3.
 *
 * It cannot matter: those links carry a free-flow time of 9999 minutes, so no
 * path uses them whatever multiplier applies. The choice is documented rather
 * than defended.
 *
 * Build (64-bit; the -D is REQUIRED under anything but MSVC, see the README):
 *     gcc -O2 -Wall -shared -static-libgcc \
 *         -D"DLLEXPORT=__declspec(dllexport)" -o sacsim.vdf sacsim.c
 */

#include <math.h>
#include <string.h>
#include <stdio.h>

#include "vdfdll.h"

/* Slot order. Fixed by converted_model/src/HighwayAssignment.rsc's
 * Args.HwyVDFFields and by S-23; do not reorder without changing both.
 * VDF_GetFunctionBounds force-sets slots 0 and 1 as required, so free-flow
 * time and capacity must be first and second. */
typedef enum field_
{
    T0,
    CAPACITY,
    CURVEID,
    RAMPMETER,
    PRELOAD,
    TYPE,
    CURRENT,
    N_FIELDS
} FIELD;

static char *fieldname[N_FIELDS - 2]   = {"Time", "Capacity", "CurveID", "RampMeter", "Preload"};
static short Required[N_FIELDS - 2]    = {1,       1,          1,         0,           0};
static short CheckBounds[N_FIELDS - 2] = {1,       1,          1,         1,           0};
static float LowerBound[N_FIELDS - 2]  = {0,       1,          0,         0,           0};
static float UpperBound[N_FIELDS - 2]  = {flt_max, flt_max,    3,         1,           0};

#include "VDF_Include.c"

/* One conical branch: c0 - a*u + sqrt(a*a*u*u + b2), with u = 1 - factor*vc,
 * capped at ceil0 + ceilslope*vc. */
typedef struct
{
    double c0;
    double alpha;
    double beta2;
    double factor;
    double ceil0;
    double ceilslope;
} CURVE;

/* Index 0 is a copy of curve 1: see "CURVE ID 0" above. */
static const CURVE curves[4] =
{
    { 9.0 /  10.0, 6.0, 121.0 / 100.0, 0.88, 9.1, 0.5 },
    { 9.0 /  10.0, 6.0, 121.0 / 100.0, 0.88, 9.1, 0.5 },
    { 7.0 /   8.0, 5.0,  81.0 /  64.0, 0.86, 7.2, 0.5 },
    { 5.0 /   6.0, 4.0,  49.0 /  36.0, 0.83, 5.3, 0.5 }
};

static const CURVE ramp_curve = { -0.029, 18.0, 1.06, 1.8, 12.0, 1.0 };

static double conical(const CURVE *c, double vc)
{
    double u    = 1.0 - c->factor * vc;
    double raw  = c->c0 - c->alpha * u + sqrt(c->alpha * c->alpha * u * u + c->beta2);
    double cap  = c->ceil0 + c->ceilslope * vc;

    return raw < cap ? raw : cap;
}

/* d(conical)/d(vc), zero on the capped branch except for the ceiling's own
 * slope. The kink is a genuine discontinuity in the source function. */
static double conical_deriv(const CURVE *c, double vc)
{
    double u    = 1.0 - c->factor * vc;
    double raw  = c->c0 - c->alpha * u + sqrt(c->alpha * c->alpha * u * u + c->beta2);
    double cap  = c->ceil0 + c->ceilslope * vc;
    double root;

    if (raw >= cap)
        return c->ceilslope;

    root = sqrt(c->alpha * c->alpha * u * u + c->beta2);
    /* du/dvc = -factor */
    return c->factor * c->alpha - c->factor * c->alpha * c->alpha * u / root;
}

static int curve_index(double id)
{
    int k = (int)(id + 0.5);

    if (k < 1 || k > 3)
        k = 1;              /* Bentley: no LINKCLASS defaults to LINKCLASS=1 */
    return k;
}

/* The whole function at one flow on one link. */
static double sacsim_tc(double flow, long link, float **Cost)
{
    double t0       = F2D(Cost[T0][link]);
    double capacity = F2D(Cost[CAPACITY][link]);
    double idval    = F2D(Cost[CURVEID][link]);
    double rampflag = F2D(Cost[RAMPMETER][link]);
    double preload  = F2D(Cost[PRELOAD][link]);
    double vc, val;
    int    k;

    if (capacity < 1.0)     /* lower bound is 1; belt and braces */
        capacity = 1.0;
    if (preload == dbl_miss || preload < 0.0)
        preload = 0.0;
    if (rampflag == dbl_miss)
        rampflag = 0.0;

    vc  = (flow + preload) / capacity;
    if (vc < 0.0)
        vc = 0.0;

    k   = curve_index(idval);
    val = t0 * conical(&curves[k], vc);

    if (rampflag >= 0.5)
        val += conical(&ramp_curve, vc);

    if (val < t0)
        {
        /* The conical is 1.0 at vc=0 and rises, and the ramp term is
         * non-negative, so this cannot happen on valid input. */
        *_platform_tc_status = TC_INVINPUT;
        val = t0;
        }
    return val;
}

short DLLEXPORT VDF_GetDefaults(double *d)
{
    d[T0]        = flt_miss;    /* read from the link */
    d[CAPACITY]  = flt_miss;    /* read from the link */
    d[CURVEID]   = 1.0;
    d[RAMPMETER] = 0.0;
    d[PRELOAD]   = 0.0;

    return TC_OKAY;
}

double DLLEXPORT VDFValue(double *FlowVal, long *link, float **Cost, short *DisabledLinks)
{
    if (DisabledLinks[*link])
        return flt_max;

    return sacsim_tc(*FlowVal, *link, Cost);
}

void DLLEXPORT VDFValues(double *Flow, float **Cost, long *links, short *DisabledLinks)
{
    long   link;
    float *CurrCost = Cost[CURRENT];

    for (link = 0; link < *links; link++)
        {
        if (DisabledLinks[link])
            continue;
        CurrCost[link] = D2F(sacsim_tc(Flow[link], link, Cost));
        }
}

/* The function IS in the time domain, so pure time is the same call. */
void DLLEXPORT VDFTimeOnly(double *Flow, float **Cost, long *links, short *DisabledLinks)
{
    VDFValues(Flow, Cost, links, DisabledLinks);
}

/* d(cost)/d(flow). The chain rule turns d/d(vc) into d/d(flow) by 1/capacity.
 * Analytic on both branches; the ceiling's own slope carries through. */
double DLLEXPORT VDF_Derivative(double *FlowVal, long *link, float **Cost, short *DisabledLinks)
{
    double t0, capacity, preload, vc, d;
    int    k;

    if (DisabledLinks[*link])
        return 0.0;

    t0       = F2D(Cost[T0][*link]);
    capacity = F2D(Cost[CAPACITY][*link]);
    preload  = F2D(Cost[PRELOAD][*link]);

    if (t0 == dbl_miss || capacity == dbl_miss || capacity < 1.0)
        return 0.0;
    if (preload == dbl_miss || preload < 0.0)
        preload = 0.0;

    vc = (*FlowVal + preload) / capacity;
    if (vc < 0.0)
        vc = 0.0;

    k = curve_index(F2D(Cost[CURVEID][*link]));
    d = t0 * conical_deriv(&curves[k], vc);

    if (F2D(Cost[RAMPMETER][*link]) >= 0.5)
        d += conical_deriv(&ramp_curve, vc);

    return d / capacity;
}

/*
 * The Beckmann integral, integral of TC(w) dw from 0 to flow. This is the
 * objective the equilibrium line search minimises, so it is implemented
 * rather than left out.
 *
 * The integrand is smooth except at the ceiling kink, and there is one kink
 * per curve at most because both branches are monotone in vc and the conical
 * grows faster than the ceiling. So: locate the kink by bisection when the
 * binding state differs between the endpoints, then composite Simpson on each
 * smooth piece. That is exact to well past the precision the line search
 * needs, and it cannot be got subtly wrong the way a hand-derived closed form
 * with two branches and a crossover can.
 */
#define SIMPSON_N 64        /* even; intervals per SMOOTH piece */

static double tc_at(double flow, long link, float **Cost)
{
    return sacsim_tc(flow, link, Cost);
}

/* v/c at a given flow, with the same guards sacsim_tc applies. */
static double vc_at(double flow, long link, float **Cost)
{
    double capacity = F2D(Cost[CAPACITY][link]);
    double preload  = F2D(Cost[PRELOAD][link]);
    double vc;

    if (capacity < 1.0)
        capacity = 1.0;
    if (preload == dbl_miss || preload < 0.0)
        preload = 0.0;

    vc = (flow + preload) / capacity;
    return vc < 0.0 ? 0.0 : vc;
}

/* Is this curve on its capped branch at this flow? */
static int curve_capped(const CURVE *c, double vc)
{
    double u   = 1.0 - c->factor * vc;
    double raw = c->c0 - c->alpha * u + sqrt(c->alpha * c->alpha * u * u + c->beta2);

    return raw >= c->ceil0 + c->ceilslope * vc;
}

/* Bisect for the flow at which `c` crosses onto its capped branch, given that
 * the state differs between `a` and `b`. Both branches are monotone in v/c and
 * the conical grows faster than its ceiling, so there is exactly one crossing.
 */
static double find_kink(const CURVE *c, double a, double b, long link, float **Cost)
{
    int    i;
    int    state_a = curve_capped(c, vc_at(a, link, Cost));
    double lo = a, hi = b, mid;

    for (i = 0; i < 60; i++)
        {
        mid = 0.5 * (lo + hi);
        if (curve_capped(c, vc_at(mid, link, Cost)) == state_a)
            lo = mid;
        else
            hi = mid;
        }
    return 0.5 * (lo + hi);
}

static double simpson(double a, double b, long link, float **Cost)
{
    double h, s;
    int    i;

    if (b <= a)
        return 0.0;

    h = (b - a) / SIMPSON_N;
    s = tc_at(a, link, Cost) + tc_at(b, link, Cost);
    for (i = 1; i < SIMPSON_N; i++)
        s += (i & 1 ? 4.0 : 2.0) * tc_at(a + i * h, link, Cost);

    return s * h / 3.0;
}

double DLLEXPORT VDF_Integral(double *FlowVal, long *link, float **Cost, short *DisabledLinks)
{
    double flow, brk[2], t, total;
    int    nbrk = 0, i, j;
    int    k;

    if (DisabledLinks[*link])
        return 0.0;

    flow = *FlowVal;
    if (flow <= 0.0)
        return 0.0;
    if (F2D(Cost[T0][*link]) == dbl_miss || F2D(Cost[CAPACITY][*link]) == dbl_miss)
        return 0.0;

    /* TWO curves can kink inside the interval, and they kink at different
     * flows: the main conical against its own ceiling, and -- when the link is
     * metered -- the ramp term against `12 + v/c`. Splitting on only the first
     * leaves Simpson straddling the second, which is worth about 1e-4 relative
     * on a metered link and was exactly the bug the C harness caught. */
    k = curve_index(F2D(Cost[CURVEID][*link]));
    if (curve_capped(&curves[k], vc_at(0.0, *link, Cost)) !=
        curve_capped(&curves[k], vc_at(flow, *link, Cost)))
        brk[nbrk++] = find_kink(&curves[k], 0.0, flow, *link, Cost);

    if (F2D(Cost[RAMPMETER][*link]) >= 0.5 &&
        curve_capped(&ramp_curve, vc_at(0.0, *link, Cost)) !=
        curve_capped(&ramp_curve, vc_at(flow, *link, Cost)))
        brk[nbrk++] = find_kink(&ramp_curve, 0.0, flow, *link, Cost);

    /* Two elements at most; a swap is the whole sort. */
    if (nbrk == 2 && brk[0] > brk[1])
        {
        t = brk[0];
        brk[0] = brk[1];
        brk[1] = t;
        }

    total = 0.0;
    t = 0.0;
    for (i = 0, j = 0; j <= nbrk; j++)
        {
        double next = (j < nbrk) ? brk[j] : flow;
        total += simpson(t, next, *link, Cost);
        t = next;
        }
    (void)i;

    return total;
}

/*
 * bpr.c uses VDF_PreprocessExtra to precompute a bound for its power function.
 * This curve has no power term and needs no precomputation, so there is
 * nothing to do here -- but the export is present anyway, so the plugin's
 * export set matches the shipped ones exactly. Whether the engine calls it at
 * all is not something the SDK documentation settles, and an absent optional
 * export is a question this removes rather than answers.
 */
short DLLEXPORT VDF_PreprocessExtra(float **Cost, long nLinks, short *DisabledLinks)
{
    (void)Cost;
    (void)nLinks;
    (void)DisabledLinks;
    return TC_OKAY;
}

/*
 * The label is a diagnostic channel: it is reachable from GISDK through
 * CreateObject("TransCAD.VDF", path).GetLabel(), and reporting the curve
 * constants proves the plugin TransCAD loaded is the one that was built.
 * Keep it under VDF_LABELSIZE including the terminator.
 */
short DLLEXPORT VDF_GetLabel(char *label)
{
    char buf[VDF_LABELSIZE * 2];

    snprintf(buf, sizeof(buf), "SACSIM conical a=%g/%g/%g f=%g/%g/%g",
             curves[1].alpha, curves[2].alpha, curves[3].alpha,
             curves[1].factor, curves[2].factor, curves[3].factor);

    strncpy(label, buf, VDF_LABELSIZE - 1);
    label[VDF_LABELSIZE - 1] = '\0';
    return TC_OKAY;
}
