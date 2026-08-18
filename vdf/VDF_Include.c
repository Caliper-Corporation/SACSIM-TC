//
// VDF Include file with common functions
//
// Caliper Corporation 2007
//
//

#include "vdfdll.h"

#ifndef NULL
#define NULL 0
#endif

#ifndef sqr
#define sqr(x) ((x) * (x))
#endif

static int          local_status = TC_OKAY;
static int          *_platform_tc_status = &local_status;
static double       BigReal = flt_max;
static VDF_FLAGS    flags;

void DLLEXPORT VDF_CALLING_CONV InitVDFDLL(int *ptc_status)
{
    _platform_tc_status = ptc_status;
}

void DLLEXPORT VDF_CALLING_CONV VDF_SetFlags(VDF_FLAGS *flags_)
{
    flags = *flags_;    
}

long DLLEXPORT VDF_CALLING_CONV VDF_GetNParameters( void )
{
    return N_FIELDS - 2;
}

short DLLEXPORT VDF_CALLING_CONV VDF_GetParameters(char **param_names)
{
    short i;

    for (i=0; i < N_FIELDS - 2; i++)
        {
        strncpy(&(param_names[i][0]), fieldname[i], VDF_LABELSIZE);
        }

    return *_platform_tc_status = TC_OKAY;
}

// Function to fill in the VDF specific value bounds as defined in the static arrays. These values will be used 
// ... by TransCAD to preprocess the network data against the VDF specific rules
short DLLEXPORT VDF_CALLING_CONV VDF_GetFunctionBounds(short *arrRequired, short *arrCheckBounds, float *arrLowerBound, float *arrUpperBound)
{
    short i;

    // fill in the return arrays for pre-processing for all VDF specific attributes
    for (i = 0; i < N_FIELDS - 2; i++)
        {
        arrRequired[i]    = Required[i];
        arrCheckBounds[i] = CheckBounds[i];
        arrLowerBound[i]  = LowerBound[i];
        arrUpperBound[i]  = UpperBound[i];
        }

    // preprocessing of T0, CAP (the first two fields in all VDF functions) is required
    arrRequired[0] = 1; 
    arrRequired[1] = 1;         

    return *_platform_tc_status = TC_OKAY;
}


