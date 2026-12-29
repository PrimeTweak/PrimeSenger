// The Compatibility page: whether every option still works on this version of
// Messenger, and the check that finds out. Compiled into debug builds only.

#import <UIKit/UIKit.h>

#if PRIMESENGER_DEBUG

@interface PSGCompatibilityViewController : UITableViewController
@end

// What the settings show next to the page's name: "Compatible", "3 not tested",
// "Not checked yet" or "2 problems", and its color.
FOUNDATION_EXPORT NSString *PSGCompatStatusText(void);
FOUNDATION_EXPORT UIColor *PSGCompatStatusColor(void);

#endif
