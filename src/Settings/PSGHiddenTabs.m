#import "PSGHiddenTabs.h"
#import "PSGSettings.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"

#pragma mark - Tab names

// Messenger's usual tabs in bar order, each with the key that hides it.
static NSArray<NSArray<NSString *> *> *PSGUsualTabs(void) {
    return @[
        @[@"Chats",         @"bubble.left.fill",     PRMKeyHideTabChats],
        @[@"Meta AI",       @"circle.circle.fill",   PRMKeyHideTabMetaAI],
        @[@"Stories",       @"play.rectangle.fill",  PRMKeyHideTabStories],
        @[@"Notifications", @"bell.badge.fill",      PRMKeyHideTabNotifications],
        @[@"Menu",          @"line.3.horizontal",    PRMKeyHideTabMenu],
    ];
}

// Names and symbols for the tabs only some accounts have.
static NSDictionary<NSString *, NSArray<NSString *> *> *PSGExtraTabNames(void) {
    return @{
        @"tabbar-muse"            : @[@"Muse", @"sparkles"],
        @"tabbar-calls"           : @[@"Calls", @"phone.fill"],
        @"tabbar-create"          : @[@"Create", @"plus.circle.fill"],
        @"tabbar-homebase"        : @[@"Homebase", @"house.fill"],
        @"tabbar-close-friends"   : @[@"Close friends", @"star.circle.fill"],
        @"tabbar-people-business" : @[@"People", @"person.2.fill"],
        @"tabbar-comments"        : @[@"Comments", @"text.bubble.fill"],
        @"tabbar-tools"           : @[@"Tools", @"wrench.and.screwdriver.fill"],
        @"tabbar-spectra-games"   : @[@"Games", @"gamecontroller.fill"],
    };
}

static NSString *const kPSGExtraPrefix = @"psg_hide_";

NSString *PSGKeyForExtraTab(NSString *identifier) {
    if (![identifier hasPrefix:@"tabbar-"]) return nil;
    return [kPSGExtraPrefix stringByAppendingString:identifier];
}

// Any other tab goes by the name Messenger shows, or by its identifier.
static NSArray<NSString *> *PSGDescribeTab(NSString *key, NSString *label) {
    for (NSArray<NSString *> *tab in PSGUsualTabs()) {
        if ([tab[2] isEqualToString:key]) return tab;
    }
    NSString *identifier = [key substringFromIndex:kPSGExtraPrefix.length];
    NSArray<NSString *> *known = PSGExtraTabNames()[identifier]
        ?: @[label.length ? label : [identifier substringFromIndex:7], @"dock.rectangle"];
    return @[known[0], known[1], key];
}

#pragma mark - The account's tabs

static NSArray<NSArray<NSString *> *> *gTabs = nil;

NSArray<NSArray<NSString *> *> *PSGTabs(void) {
    return gTabs ?: PSGUsualTabs();
}

BOOL PSGMenuTabIsHidden(void) {
    if (![PRMPrefs isEnabled:PRMKeyHideTabMenu]) return NO;
    for (NSArray<NSString *> *tab in gTabs) {
        if ([tab[2] isEqualToString:PRMKeyHideTabMenu]) return YES;
    }
    return NO;
}

void PSGNoteTabs(NSArray<NSArray<NSString *> *> *tabs) {
    NSMutableArray<NSArray<NSString *> *> *described = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSArray<NSString *> *tab in tabs) {
        if ([seen containsObject:tab[0]]) continue;
        [seen addObject:tab[0]];
        [described addObject:PSGDescribeTab(tab[0], tab[1])];
    }
    if (described.count == 0 || [described isEqualToArray:gTabs]) return;
    gTabs = [described copy];
    // The floating button depends on the Menu tab.
    [PRMDebug refreshFloatingButton];
}

NSString *PSGHiddenTabsSummary(void) {
    NSMutableArray<NSString *> *hidden = [NSMutableArray array];
    for (NSArray<NSString *> *tab in PSGTabs()) {
        if ([PRMPrefs isEnabled:tab[2]]) [hidden addObject:tab[0]];
    }
    return hidden.count ? [hidden componentsJoinedByString:@", "] : @"None";
}

@implementation PSGHiddenTabsViewController {
    // Read once, so the rows stay put while the screen is open.
    NSArray<NSArray<NSString *> *> *_tabs;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _tabs = PSGTabs();
    self.title = @"Hidden tabs";
    PSGStyleTable(self.tableView);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_tabs.count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return PSGHeader(@"Tabs", nil, NULL, 0);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return PSGHeaderHeight(section, @"Tabs");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"Lists the tabs Messenger gives your account. Changes take effect after a restart.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray<NSString *> *tab = _tabs[(NSUInteger)indexPath.row];
    PSGSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:PSGSettingsCellIdentifier
                                                            forIndexPath:indexPath];
    [cell prepareWithTitle:tab[0] symbol:tab[1]];
    cell.accessoryView = cell.toggle;
    cell.toggle.on = [PRMPrefs isEnabled:tab[2]];
    cell.toggle.tag = indexPath.row;
    [cell.toggle addTarget:self action:@selector(toggleChanged:)
          forControlEvents:UIControlEventValueChanged];
    return cell;
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
    PSGApplyCard(tableView, cell, indexPath);
}

- (void)toggleChanged:(UISwitch *)toggle {
    NSArray<NSString *> *tab = _tabs[(NSUInteger)toggle.tag];
    [PRMPrefs setEnabled:toggle.on forKey:tab[2]];
    [PRMDebug refreshFloatingButton];
    [PRMDebug returnButtonToSlot];
    if (toggle.on && [tab[2] isEqualToString:PRMKeyHideTabMenu]) {
        [self noteMenuTabHidden];
    } else {
        PSGNoteRestart(self, @"tabs");
    }
}

// The settings open from the Menu tab, so hiding it says where they went. Shown
// every time, since the floating button is then the only way back.
- (void)noteMenuTabHidden {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"Menu tab hidden"
                         message:@"PrimeSenger settings now open from the floating button. "
                                  "The tab disappears once Messenger restarts."
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
