// Every option of PrimeSenger with what proves it, and the verdict that follows
// on this version of Messenger.

#import <Foundation/Foundation.h>

#if PRIMESENGER_DEBUG

// The screens the check opens, in its order.
FOUNDATION_EXPORT NSString *const PSGScreenChats;
FOUNDATION_EXPORT NSString *const PSGScreenNotifications;
FOUNDATION_EXPORT NSString *const PSGScreenSearch;
FOUNDATION_EXPORT NSString *const PSGScreenChat;
FOUNDATION_EXPORT NSString *const PSGScreenPicker;
FOUNDATION_EXPORT NSString *const PSGScreenPhoto;
FOUNDATION_EXPORT NSString *const PSGScreenVideo;
FOUNDATION_EXPORT NSString *const PSGScreenProfile;
FOUNDATION_EXPORT NSString *const PSGScreenSettings;

typedef NS_ENUM(NSInteger, PSGVerdict) {
    PSGVerdictBroken,
    PSGVerdictNotTested,
    PSGVerdictWorking,
};

@interface PSGCheckResult : NSObject
@property (nonatomic, copy) NSString *section;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) PSGVerdict verdict;
// "On", "Off" or "Always on".
@property (nonatomic, copy) NSString *state;
// What is missing or still to be seen, nil when there is nothing to add.
@property (nonatomic, copy) NSString *detail;
// What was seen, for the copied report.
@property (nonatomic, copy) NSString *evidence;
// How many of the places where the option acts were seen, and the names of the
// others. Nil for an option that acts in one place.
@property (nonatomic, copy) NSString *paths;
@property (nonatomic) NSUInteger pathsSeen;
@end

FOUNDATION_EXPORT NSArray<PSGCheckResult *> *PSGCheckResults(void);
FOUNDATION_EXPORT NSUInteger PSGCheckCount(NSArray<PSGCheckResult *> *results, PSGVerdict verdict);

// The options and the paths without a proof that a screen can bring.
FOUNDATION_EXPORT NSArray<NSString *> *PSGCheckOwed(NSString *screen);

// Drops the proofs of the options whose code changed since they were recorded.
FOUNDATION_EXPORT void PSGCheckArm(void);

FOUNDATION_EXPORT NSString *PSGMessengerVersion(void);
FOUNDATION_EXPORT NSString *PSGCheckReport(void);

#endif
