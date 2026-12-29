// The Compatibility check: opens Messenger's screens one after the other so each
// option meets what it changes. It opens chats already read, sends nothing, and
// stops at any time.

#import <Foundation/Foundation.h>

#if PRIMESENGER_DEBUG

// Opens every screen, or only those with something left to prove.
FOUNDATION_EXPORT void PSGTourStart(BOOL everything);
// How many screens that is, and how long it takes, as in "9 screens, about 40 s".
FOUNDATION_EXPORT NSUInteger PSGTourScreens(BOOL everything);
FOUNDATION_EXPORT NSString *PSGTourLength(BOOL everything);

// Runs a full check once Messenger opens again.
FOUNDATION_EXPORT void PSGTourSchedule(void);

// At launch: runs the check that was asked for, or offers one on a new version.
FOUNDATION_EXPORT void PSGTourArm(void);

#endif
