/*
 * Not part of Apple's source. finger includes the deprecated <utmp.h> only for
 * these two sizes; providing them here means the build doesn't depend on
 * whether the macOS SDK still has that header.
 */
#ifndef _UTMP_H_
#define _UTMP_H_
#define UT_LINESIZE 8
#define UT_HOSTSIZE 16
#endif
