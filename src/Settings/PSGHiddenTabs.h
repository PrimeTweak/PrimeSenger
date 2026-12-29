// The tabs PrimeSenger removes from Messenger's bar, one switch per tab.

#import <UIKit/UIKit.h>

@interface PSGHiddenTabsViewController : UITableViewController
@end

// The key that hides a tab outside Messenger's usual five, nil without an identifier.
FOUNDATION_EXPORT NSString *PSGKeyForExtraTab(NSString *identifier);

// Takes the tabs Messenger gives the account, in bar order: key, label. Called
// each time the bar is drawn, so a tab that comes back gets its switch back.
FOUNDATION_EXPORT void PSGNoteTabs(NSArray<NSArray<NSString *> *> *tabs);

// Those tabs, as title, symbol, key. The usual five until the bar is drawn.
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *PSGTabs(void);

// Whether the account has a Menu tab and hides it.
FOUNDATION_EXPORT BOOL PSGMenuTabIsHidden(void);

// The hidden tabs by name, or "None", for the row that opens this screen.
FOUNDATION_EXPORT NSString *PSGHiddenTabsSummary(void);
