// The tab bar: an iOS bar placed over Messenger's brings Liquid Glass, and the
// tabs the user hides are left out of whichever bar shows.

#import "PSGTabBar.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGHiddenTabs.h"
#import "PSGRuntime.h"
#import <objc/runtime.h>
#import <objc/message.h>

// Marks what the tweak hid, so nothing Messenger hid by itself is ever shown.
static const void *kPSGHiddenByTweak = &kPSGHiddenByTweak;
static const void *kPSGBarDelegate = &kPSGBarDelegate;

// The character drawn as a dot, and the width of the dot on Messenger's own tabs.
static NSString *const kPSGDot = @"\u25CF";
static const CGFloat kPSGDotSize = 10.0;

#pragma mark - Tab names

// Messenger's names for its tabs, the same in every language. Stories and Menu
// each go by either of two, depending on the account.
static NSDictionary<NSString *, NSString *> *PSGKeysByIdentifier(void) {
    return @{
        @"tabbar-chats"                   : PRMKeyHideTabChats,
        @"tabbar-meta-ai"                 : PRMKeyHideTabMetaAI,
        @"tabbar-stories"                 : PRMKeyHideTabStories,
        @"tabbar-people"                  : PRMKeyHideTabStories,
        @"tabbar-jewel-notification-menu" : PRMKeyHideTabNotifications,
        @"tabbar-more-menu"               : PRMKeyHideTabMenu,
        @"tabbar-me-setting"              : PRMKeyHideTabMenu,
    };
}

// The names on screen, for a tab that comes without one of those.
static NSDictionary<NSString *, NSString *> *PSGKeysByLabel(void) {
    return @{
        @"Chats"         : PRMKeyHideTabChats,
        @"Meta AI"       : PRMKeyHideTabMetaAI,
        @"Stories"       : PRMKeyHideTabStories,
        @"Notifications" : PRMKeyHideTabNotifications,
        @"Menu"          : PRMKeyHideTabMenu,
    };
}

static NSString *PSGKeyForTab(NSString *identifier, NSString *label) {
    NSString *key = identifier.length ? PSGKeysByIdentifier()[identifier] : nil;
    if (key != nil) return key;
    NSDictionary *byLabel = label.length ? PSGKeysByLabel() : nil;
    for (NSString *candidate in byLabel) {
        if ([label compare:candidate options:NSCaseInsensitiveSearch] == NSOrderedSame) {
            return byLabel[candidate];
        }
    }
    return PSGKeyForExtraTab(identifier);
}

// Whether the user chose to hide a tab. Recorded under its key, so the report
// counts a tab the same way whatever the device language.
static BOOL PSGHidesTab(NSString *identifier, NSString *label) {
    NSString *key = PSGKeyForTab(identifier, label);
    return key != nil && PRMActs(key, [@"tab hidden " stringByAppendingString:key]);
}

static NSString *PSGNameForItem(UITabBarItem *item) {
    if (item.title.length > 0) return item.title;
    return item.accessibilityLabel ?: @"";
}

// Keeps the Hidden tabs screen on the tabs this bar holds, hidden ones included.
static void PSGListTabs(UIView *host) {
    if (![host respondsToSelector:@selector(items)]) return;
    NSMutableArray<NSArray<NSString *> *> *tabs = [NSMutableArray array];
    for (UITabBarItem *item in ((id (*)(id, SEL))objc_msgSend)(host, @selector(items))) {
        if (![item isKindOfClass:[UITabBarItem class]]) continue;
        NSString *name = PSGNameForItem(item);
        NSString *key = PSGKeyForTab(item.accessibilityIdentifier, name);
        if (key != nil) [tabs addObject:@[key, name]];
    }
    PSGNoteTabs(tabs);
}

static UIView *PSGButtonFor(UIView *host, UITabBarItem *item) {
    if (![host respondsToSelector:@selector(viewForItem:)]) return nil;
    id button = ((id (*)(id, SEL, id))objc_msgSend)(host, @selector(viewForItem:), item);
    return [button isKindOfClass:[UIView class]] ? button : nil;
}

#pragma mark - Icons and unread badges

// The glass bar shows what Messenger draws on its own buttons, hidden under
// it. Each tab leads back to its button here.
static NSMapTable<UITabBarItem *, UIView *> *PSGButtons(void) {
    static NSMapTable *buttons = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        buttons = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                        valueOptions:NSPointerFunctionsWeakMemory];
    });
    return buttons;
}

// The icon as it is now, outlined or filled. A tab that shows the user's picture
// has none, and gets a symbol for it.
static UIImage *PSGIconOf(UIView *button) {
    UIImageView *icon = PSGIvar(button, "iconImageView");
    if ([icon isKindOfClass:[UIImageView class]] && !icon.hidden && icon.image != nil) return icon.image;
    UIView *picture = PSGIvar(button, "avatarView");
    if (![picture isKindOfClass:[UIView class]] || picture.hidden) return nil;
    return [UIImage systemImageNamed:@"person.crop.circle"];
}

// The count as Messenger writes it, empty for a plain dot, nil for none.
static NSString *PSGCountOf(UIView *button) {
    UIView *badge = PSGIvar(button, "badgeView");
    if (![badge isKindOfClass:[UIView class]] || badge.hidden) return nil;
    UILabel *label = PSGIvar(badge, "label");
    return [label isKindOfClass:[UILabel class]] ? label.text ?: @"" : @"";
}

// A bare red dot is a red character on a clear badge, in the font size that
// makes its ink as wide as Messenger's dot.
static NSDictionary *PSGDotAttributes(void) {
    static NSDictionary *attributes = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGFloat size = 14.0;
        CGRect ink = [kPSGDot boundingRectWithSize:CGSizeMake(100.0, 100.0)
                                           options:NSStringDrawingUsesDeviceMetrics
                                        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:size]}
                                           context:nil];
        if (ink.size.width > 0.0) size *= kPSGDotSize / ink.size.width;
        attributes = @{NSFontAttributeName: [UIFont systemFontOfSize:size],
                       NSForegroundColorAttributeName: [UIColor systemRedColor]};
    });
    return attributes;
}

static void PSGMarkTab(UITabBarItem *item, NSString *count) {
    BOOL dot = count != nil && (count.length == 0 || [PRMPrefs isEnabled:PRMKeyUnreadDot]);
    NSString *badge = dot ? kPSGDot : count;
    if (badge == item.badgeValue || [badge isEqualToString:item.badgeValue]) return;
    item.badgeColor = dot ? [UIColor clearColor] : nil;
    for (NSNumber *state in @[@(UIControlStateNormal), @(UIControlStateSelected)]) {
        [item setBadgeTextAttributes:dot ? PSGDotAttributes() : nil forState:state.unsignedIntegerValue];
    }
    item.badgeValue = badge;
}

static void PSGDressTab(UIView *button) {
    if (button == nil || ![PRMPrefs isEnabled:PRMKeyGlassTabBar]) return;
    UITabBarItem *item = PSGIvar(button, "item");
    if (![item isKindOfClass:[UITabBarItem class]]) return;
    [PSGButtons() setObject:button forKey:item];

    UIImage *icon = PSGIconOf(button);
    if (icon != nil) {
        BOOL selected = [button isKindOfClass:[UIControl class]] && ((UIControl *)button).selected;
        if (selected && item.selectedImage != icon) item.selectedImage = icon;
        if ((!selected || item.image == nil) && item.image != icon) item.image = icon;
    }

    NSString *count = PSGCountOf(button);
    if (count != nil && !PRMActs(PRMKeyUnreadCount, @"tab count")) count = nil;
    PSGMarkTab(item, count);
}

void PSGRefreshTabs(void) {
    for (UIView *button in PSGButtons().objectEnumerator.allObjects) PSGDressTab(button);
}

NSUInteger PSGTabsWithoutIcon(void) {
    NSUInteger bare = 0;
    for (UITabBarItem *item in PSGButtons().keyEnumerator.allObjects) {
        if ([item isKindOfClass:objc_getClass("MDSTabBarItem")] && item.image == nil) bare++;
    }
    return bare;
}

#pragma mark - Taps on the glass bar

@interface PSGTabBarBridge : NSObject <UITabBarDelegate>
@property (nonatomic, weak) UIView *host;
@property (nonatomic, strong) UITabBar *bar;
@end

@implementation PSGTabBarBridge

// Handed to Messenger, which opens the tab as if its own bar had been tapped.
- (void)tabBar:(UITabBar *)tabBar didSelectItem:(UITabBarItem *)item {
    UIView *host = self.host;
    UIView *button = host != nil ? PSGButtonFor(host, item) : nil;
    if (button == nil || ![host respondsToSelector:@selector(didTapButton:)]) return;

    ((void (*)(id, SEL, id))objc_msgSend)(host, @selector(didTapButton:), button);
}

@end

#pragma mark - The glass bar

// The glass bar made for one of Messenger's, even while it shows elsewhere.
static UITabBar *PSGGlassBar(UIView *host) {
    PSGTabBarBridge *bridge = objc_getAssociatedObject(host, kPSGBarDelegate);
    return bridge.bar;
}

// Keeps the glass bar on the tab Messenger moved to.
static void PSGFollowSelection(UIView *button) {
    UITabBarItem *item = PSGIvar(button, "item");
    for (UIView *view = button.superview; view != nil; view = view.superview) {
        UITabBar *native = PSGGlassBar(view);
        if (native == nil) continue;
        if ([native.items containsObject:item]) native.selectedItem = item;
        return;
    }
}

// Hides what Messenger draws in its own bar, or brings it back.
static void PSGHideOwnBar(UIView *host, UIView *glass, BOOL hidden) {
    for (UIView *child in host.subviews) {
        if (child == glass) continue;
        BOOL ownedBefore = [objc_getAssociatedObject(child, kPSGHiddenByTweak) boolValue];
        if (hidden) {
            if (child.hidden) continue;
            child.hidden = YES;
            objc_setAssociatedObject(child, kPSGHiddenByTweak, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (ownedBefore) {
            child.hidden = NO;
            objc_setAssociatedObject(child, kPSGHiddenByTweak, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static NSArray<UITabBarItem *> *PSGVisibleItems(UIView *host) {
    if (![host respondsToSelector:@selector(items)]) return nil;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(host, @selector(items));

    NSMutableArray<UITabBarItem *> *kept = [NSMutableArray array];
    for (id entry in items) {
        if (![entry isKindOfClass:[UITabBarItem class]]) continue;
        UITabBarItem *item = entry;
        if (!PSGHidesTab(item.accessibilityIdentifier, PSGNameForItem(item))) [kept addObject:item];
    }
    return kept;
}

static UITabBarItem *PSGHostSelection(UIView *host) {
    if (![host respondsToSelector:@selector(selectedItem)]) return nil;
    id item = ((id (*)(id, SEL))objc_msgSend)(host, @selector(selectedItem));
    return [item isKindOfClass:[UITabBarItem class]] ? item : nil;
}

// With the glass bar off, records that every tab leads to a button whose icon
// and count it could show.
static void PSGTryNativeBar(UIView *host) {
    if (![PRMDebug owesProof:@"native tab bar"] && ![PRMDebug owesProof:@"tab count"]) return;
    if (![host respondsToSelector:@selector(items)]) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(host, @selector(items));
    NSUInteger dressed = 0;
    for (id item in items) {
        UIView *button = PSGButtonFor(host, item);
        if (button == nil) continue;
        if (PSGIconOf(button) != nil) dressed++;
        if (PSGCountOf(button) != nil) [PRMDebug noteReady:@"tab count"];
    }
    if (dressed > 0 && dressed == items.count) [PRMDebug noteReady:@"native tab bar"];
}

// Back in Messenger's bar, as soon as that one shows again.
static void PSGReturnGlassBar(UIView *host) {
    UITabBar *native = PSGGlassBar(host);
    if (native == nil || host.hidden || native.superview == host) return;
    native.frame = host.bounds;
    [host addSubview:native];
}

static void PSGApplyNativeBar(UIView *host) {
    UITabBar *native = PSGGlassBar(host);
    BOOL wanted = [PRMPrefs isEnabled:PRMKeyGlassTabBar];

    if (!wanted) {
        PSGTryNativeBar(host);
        PSGHideOwnBar(host, native, NO);
        if (native == nil) return;
        [native removeFromSuperview];
        objc_setAssociatedObject(host, kPSGBarDelegate, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    NSArray<UITabBarItem *> *items = PSGVisibleItems(host);
    if (items.count == 0) return;

    if (native == nil) {
        PSGTabBarBridge *bridge = [[PSGTabBarBridge alloc] init];
        bridge.host = host;

        native = [[UITabBar alloc] initWithFrame:host.bounds];
        native.delegate = bridge;
        native.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                                  UIViewAutoresizingFlexibleHeight;
        [host addSubview:native];

        bridge.bar = native;
        objc_setAssociatedObject(host, kPSGBarDelegate, bridge,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [PRMDebug noteAction:@"native tab bar"];
    }

    PSGReturnGlassBar(host);
    native.frame = host.bounds;
    for (UITabBarItem *item in items) PSGDressTab(PSGButtonFor(host, item));
    if (![native.items isEqualToArray:items]) native.items = items;

    UITabBarItem *selected = PSGHostSelection(host);
    if (selected != nil && [items containsObject:selected]) {
        native.selectedItem = selected;
    }

    PSGHideOwnBar(host, native, YES);
    host.backgroundColor = [UIColor clearColor];
    if (native.superview == host) [host bringSubviewToFront:native];
}

// While a screen opens or closes, Messenger hides its bar and shows a picture in its
// place, cut from the whole screen as it was when that screen opened. Over the side
// menu, that is a plain white band. The glass bar goes there instead of the picture.
static void PSGReplaceBarPicture(id animator, id<UIViewControllerContextTransitioning> context) {
    UIView *place = PSGIvar(animator, "_tabbarSnapshotView");
    if (![place isKindOfClass:[UIView class]] || place.superview == nil) return;
    UIViewController *leaving = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIView *host = PSGValue(PSGValue(leaving, @selector(mds_tabBarController)), @selector(tabBar));
    if (![host isKindOfClass:objc_getClass("_TtC15MDSModernTabBar15MDSModernTabBar")]) return;

    [PRMDebug noteHook:@"tab bar picture"];
    PSGApplyNativeBar(host);
    UITabBar *native = PSGGlassBar(host);
    [UIView performWithoutAnimation:^{
        for (UIView *picture in place.subviews) if (picture != native) picture.hidden = native != nil;
        place.clipsToBounds = native == nil;
        if (native == nil || native.superview == place) return;
        native.frame = place.bounds;
        [place addSubview:native];
        [PRMDebug noteAction:@"tab bar picture"];
    }];
}

#pragma mark - Messenger's own bar

static BOOL PSGHoldsHiddenTab(UIView *host) {
    for (UIView *child in host.subviews) {
        if ([objc_getAssociatedObject(child, kPSGHiddenByTweak) boolValue]) return YES;
    }
    return NO;
}

// Shares the room every tab had between those left, and brings the marker
// behind the selected tab along.
static void PSGSpreadTabs(UIView *host, NSArray<UIView *> *shown, NSArray<UIView *> *all) {
    CGRect room = all.firstObject.frame;
    for (UIView *button in all) room = CGRectUnion(room, button.frame);

    CGFloat width = room.size.width / (CGFloat)shown.count;
    CGFloat middle = CGRectGetMinX(room) + width / 2.0;
    for (UIView *button in shown) {
        button.center = CGPointMake(middle, button.center.y);
        middle += width;
    }

    UIView *marker = PSGIvar(host, "selectionIndicatorView");
    UITabBarItem *item = PSGHostSelection(host);
    if (![marker isKindOfClass:[UIView class]] || item == nil) return;
    UIView *selected = PSGButtonFor(host, item);
    if (selected == nil || ![shown containsObject:selected]) return;
    marker.center = CGPointMake(selected.center.x, marker.center.y);
}

#pragma mark - Hooks

%hook _TtC15MDSModernTabBar15MDSModernTabBar

- (void)layoutSubviews {
    %orig;
    UIView *host = (UIView *)self;
    PSGListTabs(host);
    PSGApplyNativeBar(host);

    // Without the glass bar, the tabs are hidden in Messenger's own.
    if (PSGGlassBar(host) != nil) return;

    NSMutableArray<UIView *> *hidden = [NSMutableArray array];
    NSMutableArray<UIView *> *shown = [NSMutableArray array];
    for (UIView *child in host.subviews) {
        if ([NSStringFromClass([child class]) rangeOfString:@"TabBarButton"].location
            == NSNotFound) {
            continue;
        }
        BOOL ownedBefore = [objc_getAssociatedObject(child, kPSGHiddenByTweak) boolValue];

        if (PSGHidesTab(child.accessibilityIdentifier, child.accessibilityLabel)) {
            [hidden addObject:child];
            continue;
        }
        if (ownedBefore) {
            child.hidden = NO;
            objc_setAssociatedObject(child, kPSGHiddenByTweak, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!child.hidden) [shown addObject:child];
    }

    for (UIView *button in hidden) {
        button.hidden = YES;
        objc_setAssociatedObject(button, kPSGHiddenByTweak, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // The bar goes only when every tab does, and comes back only if it was
    // hidden here; a bar Messenger hides itself is left alone.
    if (hidden.count > 0 && shown.count == 0) {
        host.hidden = YES;
        objc_setAssociatedObject(host, kPSGHiddenByTweak, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if ([objc_getAssociatedObject(host, kPSGHiddenByTweak) boolValue]) {
        host.hidden = NO;
        objc_setAssociatedObject(host, kPSGHiddenByTweak, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hidden.count == 0) return;

    PSGSpreadTabs(host, shown, [hidden arrayByAddingObjectsFromArray:shown]);
}

// Messenger shows its bar again once the animation is over, or puts it back at once
// when there is none.
- (void)setHidden:(BOOL)hidden {
    %orig;
    PSGReturnGlassBar((UIView *)self);
}

- (void)didMoveToWindow {
    %orig;
    PSGReturnGlassBar((UIView *)self);
}

// Messenger lets a finger slide along its bar and opens the nearest tab, even
// a hidden one, or one under the glass bar that no longer lines up with it.
- (void)didPress:(id)gesture {
    UIView *host = (UIView *)self;
    if (PSGGlassBar(host) != nil || PSGHoldsHiddenTab(host)) return;
    %orig;
}

// Messenger moved to another tab, so the glass bar follows.
- (void)didTapButton:(id)button {
    %orig;
    UIView *host = (UIView *)self;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITabBar *native = PSGGlassBar(host);
        UITabBarItem *selected = PSGHostSelection(host);
        if (native != nil && selected != nil) native.selectedItem = selected;
    });
}

%end

// Messenger's own animation between two screens. Any of these three can be the one
// that puts the picture up.
%hook MDSPushTransitionAnimator

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    %orig;
    PSGReplaceBarPicture(self, context);
}

- (id)interruptibleAnimatorForTransition:(id<UIViewControllerContextTransitioning>)context {
    id animator = %orig;
    PSGReplaceBarPicture(self, context);
    return animator;
}

- (void)startInteractiveTransition:(id<UIViewControllerContextTransitioning>)context {
    %orig;
    PSGReplaceBarPicture(self, context);
}

%end

// Every change of tab ends here, and swaps the icon for its other version.
%hook _TtC15MDSModernTabBar21MDSModernTabBarButton

- (void)setSelected:(BOOL)selected {
    %orig;
    PSGDressTab((UIView *)self);
    if (selected) PSGFollowSelection((UIView *)self);
}

%end

// A new unread count reaches a tab here, without a layout of the bar.
%hook MDSTabBarItem

- (void)setProps:(id)props {
    %orig;
    PSGDressTab([PSGButtons() objectForKey:(UITabBarItem *)self]);
}

%end

// Messenger can seat its Meta AI button at the end of the bar. Hidden, it
// would leave a hole there, so the seat is not made.
%hook MSGMuseFABFloatingNavSlotInstaller

+ (id)installInTabBarController:(id)controller
          canShowMuseFABInline:(id)canShow
            matchesFloatingNav:(id)matches
                   makeMuseFAB:(id)make {
    [PRMDebug noteHook:@"meta ai seat"];
    if ([PRMPrefs isEnabled:PRMKeyHideMetaAIButton]) return nil;
    return %orig;
}

%end
