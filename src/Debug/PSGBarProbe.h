// What was painted behind the tab bar the last times a screen closed, for the
// copied report. Empty when no screen closed since launch.

#import <Foundation/Foundation.h>

#if PRIMESENGER_DEBUG

FOUNDATION_EXPORT NSString *PSGBarProbeText(void);

#endif
