// What each option was seen doing on this version of Messenger, kept between
// launches. A new version starts over; a new build of PrimeSenger forgets only
// the options whose code changed.

#import <Foundation/Foundation.h>

#if PRIMESENGER_DEBUG

typedef NS_ENUM(NSInteger, PSGProofKind) {
    PSGProofAsked,  // Messenger reached the hook.
    PSGProofReady,  // The option is off and would have changed something.
    PSGProofActed,  // The option changed something.
};

FOUNDATION_EXPORT void PSGProofNote(PSGProofKind kind, NSString *name);
FOUNDATION_EXPORT void PSGProofFail(NSString *name, NSString *detail);
FOUNDATION_EXPORT NSUInteger PSGProofCount(PSGProofKind kind, NSArray<NSString *> *names);
FOUNDATION_EXPORT NSString *PSGProofFailure(NSArray<NSString *> *names);

// Whether one of these source files changed since the proofs were recorded.
FOUNDATION_EXPORT BOOL PSGProofSourcesChanged(NSArray<NSString *> *files);
FOUNDATION_EXPORT void PSGProofForget(BOOL (^matches)(NSString *name));

// What the last check met on a screen: empty when it opened, the reason when it
// did not, nil when it was not checked yet.
FOUNDATION_EXPORT void PSGProofSetScreen(NSString *screen, NSString *outcome);
FOUNDATION_EXPORT NSString *PSGProofScreen(NSString *screen);

// The proof the check now sets up for, nil when there is none.
FOUNDATION_EXPORT void PSGProofStage(NSString *name);
FOUNDATION_EXPORT BOOL PSGProofIsStaged(NSString *name);

// The lines of the last check, for the copied report.
FOUNDATION_EXPORT void PSGProofSetJournal(NSArray<NSString *> *lines);
FOUNDATION_EXPORT NSArray<NSString *> *PSGProofJournal(void);

// Whether this version of Messenger still waits for its first full check.
FOUNDATION_EXPORT BOOL PSGProofCheckIsDue(void);
FOUNDATION_EXPORT void PSGProofCheckDone(void);

// When the counting started, on this version or on this build of PrimeSenger.
FOUNDATION_EXPORT NSDate *PSGProofSince(BOOL build);
// Every count by name, for the copied report.
FOUNDATION_EXPORT NSString *PSGProofCountsText(void);
FOUNDATION_EXPORT void PSGProofSave(void);
FOUNDATION_EXPORT void PSGProofClear(void);

#endif
