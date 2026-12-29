// The chat list without the stories tray, the suggested people and the
// "Notifications are off" line. Suggested people are also removed from the
// Notifications tab, the stories and the launch of Messenger.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PRMSuppress.h"
#import "PSGRuntime.h"

// Messenger calls the suggested people PYMK, for People you may know.
%hook MSGThreadListDataSource

- (BOOL)shouldShowThreadlistEndPYMK {
    BOOL original = %orig;
    [PRMDebug noteHook:@"pymk show"];
    return original && !PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk show");
}

- (BOOL)isPYMKHiddenByUser {
    BOOL original = %orig;
    [PRMDebug noteHook:@"pymk hidden"];
    return original || PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk hidden");
}

- (long long)threadlistEndPYMKDisplayCount {
    long long original = %orig;
    [PRMDebug noteHook:@"pymk count"];
    return original > 0 && PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk count") ? 0 : original;
}

// The people already loaded, which the answers above do not take back.
- (NSArray *)inboxPYMKUserModels {
    NSArray *original = %orig;
    [PRMDebug noteHook:@"pymk models"];
    if (original.count == 0) return original;
    return PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk models") ? @[] : original;
}

// What is not a chat comes as a row with a screen of its own, whose name tells
// the stories tray from the search bar.
- (id)inboxRows {
    id rows = %orig;
    if (![rows isKindOfClass:[NSArray class]]) return rows;

    NSMutableArray *kept = [NSMutableArray array];
    BOOL removed = NO;
    for (id row in (NSArray *)rows) {
        id screen = PSGValue(row, @selector(controller));
        NSString *key = screen != nil ? [PRMSuppress keyForControllerName:NSStringFromClass([screen class])] : nil;
        if (key != nil && PRMActs(key, [@"suppressed " stringByAppendingString:key])) removed = YES;
        else [kept addObject:row];
    }
    return removed ? kept : rows;
}

%end

#pragma mark - The Notifications tab

// Suggested people, emptied at every read so none comes back.
%hook MSGJewelNotificationDataManager

- (id)peopleYouMayKnowSuggestionJewels {
    id original = %orig;
    [PRMDebug noteHook:@"notif pymk jewels"];
    if ([original count] == 0) return original;
    return PRMActs(PRMKeyHidePymkInNotifications, @"notif pymk jewels") ? @[] : original;
}

- (unsigned long long)peopleYouMayKnowSuggestionJewelsCount {
    unsigned long long original = %orig;
    [PRMDebug noteHook:@"notif pymk count"];
    return original > 0 && PRMActs(PRMKeyHidePymkInNotifications, @"notif pymk count") ? 0 : original;
}

- (id)_convertPeopleYouMayKnowSuggestionsToJewels {
    id original = %orig;
    [PRMDebug noteHook:@"notif pymk convert"];
    if ([original count] == 0) return original;
    return PRMActs(PRMKeyHidePymkInNotifications, @"notif pymk convert") ? @[] : original;
}

%end

// The "Notifications are off" line, at the top of that tab.
%hook MSGJewelPushabilityBannerController

- (BOOL)shouldShowBanner {
    BOOL original = %orig;
    [PRMDebug noteHook:@"notifications off tab"];
    return original && !PRMActs(PRMKeyHideNotificationsOff, @"notifications off tab");
}

%end

#pragma mark - Between stories

// Suggestions also take a page of their own between two stories. The page is
// never added, since hiding what it shows would leave it empty.
%hook LSStoryViewerContentController

- (void)_appendPYMKCard:(long long)card startingIndex:(unsigned long long)index {
    [PRMDebug noteHook:@"pymk story"];
    if (!PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk story")) %orig;
}

%end

#pragma mark - The page of suggestions

// Opened from a button, the page is left alone. It also comes up by itself, as
// a step after signing in and as Messenger starts.
%hook MSGPeopleYouMayKnowProviderUserScopedPlugin

- (BOOL)PYMKNUXVisibilityInfoProvider_MSGNUXShouldShow {
    BOOL original = %orig;
    [PRMDebug noteHook:@"pymk sign in"];
    return original && !PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk sign in");
}

%end

static BOOL PSGOpensAtLaunch(id context) {
    return [PSGValue(context, @selector(pymkLocation)) isEqual:@"PYMK_MESSENGER_ONBOARDING_APP_LAUNCH"];
}

// Given no page, Messenger shows none.
%hook MSGPeopleYouMayKnowUIUserScopedPlugin

- (id)MSGPeopleYouMayKnowSuggestedConnectionsListViewControllerProvider_MSGProvideViewController:(id)context {
    [PRMDebug noteHook:@"pymk page"];
    if (PSGOpensAtLaunch(context) && PRMActs(PRMKeyHidePeopleYouMayKnow, @"pymk page")) return nil;
    return %orig;
}

%end
