// While Record activity is on, writes down each screen of Messenger the first
// time it shows, with every view on it. The copied report carries the result.

#import "PRMDebug.h"
#import <UIKit/UIKit.h>

#if PRIMESENGER_DEBUG

static const NSInteger kPSGDeepest = 14;
static const NSInteger kPSGMostViews = 400;

static void PSGLogView(UIView *view, NSInteger depth, NSInteger *count) {
    if (depth > kPSGDeepest || *count > kPSGMostViews) return;
    (*count)++;

    NSString *text = @"";
    if ([view isKindOfClass:[UILabel class]]) {
        text = [NSString stringWithFormat:@"  \"%@\"", ((UILabel *)view).text ?: @""];
    } else if ([view isKindOfClass:[UIButton class]]) {
        text = [NSString stringWithFormat:@"  \"%@\"", [(UIButton *)view titleForState:UIControlStateNormal] ?: @""];
    }
    if (view.accessibilityLabel.length > 0) {
        text = [text stringByAppendingFormat:@"  a11y=\"%@\"", view.accessibilityLabel];
    }

    CGRect frame = view.frame;
    [PRMDebug log:@"%@%@ (%.0f,%.0f %.0fx%.0f)%@%@",
              [@"" stringByPaddingToLength:(NSUInteger)depth * 2 withString:@" " startingAtIndex:0],
              NSStringFromClass([view class]), frame.origin.x, frame.origin.y,
              frame.size.width, frame.size.height, view.hidden ? @" HIDDEN" : @"", text];
    for (UIView *child in view.subviews) PSGLogView(child, depth + 1, count);
}

// The tweak's own screens and the plain containers of iOS are left out.
static BOOL PSGIsWorthLogging(NSString *name) {
    if ([name hasPrefix:@"PSG"]) return NO;
    return ![@[@"UINavigationController", @"UITabBarController", @"UIInputWindowController"] containsObject:name];
}

%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (![PRMDebug recording]) return;

    static NSMutableSet<NSString *> *seen = nil;
    if (seen == nil) seen = [NSMutableSet set];
    NSString *name = NSStringFromClass([self class]);
    if (!PSGIsWorthLogging(name) || [seen containsObject:name]) return;
    [seen addObject:name];

    [PRMDebug log:@"=== %@ ===", name];
    NSInteger count = 0;
    UIView *view = self.viewIfLoaded;
    if (view != nil) PSGLogView(view, 1, &count);
}

%end

%ctor {
    %init;
}

#endif
