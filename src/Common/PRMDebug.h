// What floats over Messenger, and what each option is seen doing. The button
// that opens the settings is in every build; the rest works in debug builds
// only, where no console can be read on a sideloaded app.

#import <UIKit/UIKit.h>

@interface PRMDebug : NSObject

// Shows the floating buttons once Messenger is on screen.
+ (void)arm;

// The window in use, and the screen in front of everything on it.
+ (UIWindow *)keyWindow;
+ (UIViewController *)frontController;

#pragma mark - The record behind the Compatibility page

// Messenger reached a hook.
+ (void)noteHook:(NSString *)name;
// An option changed something.
+ (void)noteAction:(NSString *)name;
// An option would have changed something, had it been on.
+ (void)noteReady:(NSString *)name;
// An option had something to change and could not.
+ (void)noteFailure:(NSString *)name detail:(NSString *)detail;

// YES until something is recorded under this name, for proofs that take a
// search to find.
+ (BOOL)owesProof:(NSString *)name;

// YES while the Compatibility check shows an option what it exists to change,
// when Messenger may have nothing of the kind.
+ (BOOL)stages:(NSString *)name;

#pragma mark - The log of Record activity

+ (BOOL)recording;
// Adds a line, kept only while recording.
+ (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
#if PRIMESENGER_DEBUG
+ (NSString *)logText;
#endif

#pragma mark - Floating buttons

// Places or removes them, according to the current settings.
+ (void)installButton;

// Glides them back to their place. A drag also ends that way after a while.
+ (void)returnButtonToSlot;

@end

// Whether an option is on, asked at the point where it changes something. The
// change is recorded, as is the one it would have made while off.
FOUNDATION_EXPORT BOOL PRMActs(NSString *key, NSString *name);

@interface PRMDebug (PRMLauncher)

// Opens the settings over whatever Messenger shows.
+ (void)openSettings;

// Asks for the floating buttons to be placed again, once things settle.
+ (void)refreshFloatingButton;

@end

@interface PRMDebug (PSGFlex)

// Shows or hides the FLEX explorer, as its switch says.
+ (void)applyFlexState;

@end

#if PRIMESENGER_DEBUG
@interface PRMDebug (PSGCompatibility)

// Opens the Compatibility page over whatever Messenger shows.
+ (void)openCompatibilityReport;

@end
#endif
