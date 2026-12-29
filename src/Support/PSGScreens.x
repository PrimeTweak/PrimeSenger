// Hides what Messenger shows as a screen of its own inside another one, such as
// the Meta AI button or the stories tray. PRMSuppress says which switch does.

#import "PRMDebug.h"
#import "PRMPrefs.h"
#import "PRMSuppress.h"

%hook UIViewController

// Brought back as well as hidden: Messenger reuses these screens, and one left
// hidden would stay so after its switch is turned off.
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NSString *key = [PRMSuppress keyForControllerName:NSStringFromClass([self class])];
    UIView *view = self.viewIfLoaded;
    if (key == nil || view == nil) return;

    BOOL suppress = view.hidden ? [PRMPrefs isEnabled:key]
                                : PRMActs(key, [@"suppressed " stringByAppendingString:key]);
    if (view.hidden != suppress) view.hidden = suppress;
}

%end
