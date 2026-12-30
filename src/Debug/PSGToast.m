#import "PSGToast.h"

#if PRIMESENGER_DEBUG

#import "PSGRuntime.h"
#import <dlfcn.h>

@interface MDSToast : UIViewController
- (instancetype)initWithTheme:(NSInteger)theme;
- (void)setProps:(id)props;
- (void)presentInWindow:(UIWindow *)window;
@end

// What Messenger reads to draw a toast's button.
@interface PSGToastButton : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) dispatch_block_t handler;
@end

@implementation PSGToastButton
@end

// Messenger makes the look of a toast, then what it shows, with two functions. The
// third closes it: a method Messenger calls directly, so it goes by its symbol.
typedef id (*PSGMakeStyle)(NSString *text, PSGToastButton *button, dispatch_block_t closed);
typedef id (*PSGMakeProps)(id style);
typedef void (*PSGCloseToast)(MDSToast *toast, double delay, BOOL animated);

@implementation PSGToast {
    MDSToast *_toast;
    UILabel *_label;
    PSGCloseToast _close;
}

- (instancetype)initWithTexts:(NSArray<NSString *> *)texts
                       button:(NSString *)title
                      handler:(dispatch_block_t)handler {
    self = [super init];
    if (self == nil) return nil;
    PSGMakeStyle makeStyle = (PSGMakeStyle)dlsym(RTLD_DEFAULT, "MDSToastInAppNotificationStyleStandardCreate");
    PSGMakeProps makeProps = (PSGMakeProps)dlsym(RTLD_DEFAULT, "MDSToastPropsInAppNotificationCreate");
    _close = (PSGCloseToast)dlsym(RTLD_DEFAULT, "-<MDSToast dismissWithDelay:animated:>D");
    Class kind = NSClassFromString(@"MDSToast");
    if (makeStyle == NULL || makeProps == NULL || _close == NULL) return nil;
    for (NSString *method in @[@"initWithTheme:", @"setProps:", @"presentInWindow:"]) {
        if (![kind instancesRespondToSelector:NSSelectorFromString(method)]) return nil;
    }

    PSGToastButton *button = [[PSGToastButton alloc] init];
    button.title = title;
    __weak PSGToast *weakSelf = self;
    // Messenger closes the toast itself once its button is tapped.
    button.handler = ^{
        PSGToast *toast = weakSelf;
        if (toast != nil) toast->_toast = nil;
        handler();
    };

    _toast = [(MDSToast *)[kind alloc] initWithTheme:0];
    [_toast setProps:makeProps(makeStyle(texts.firstObject, button, nil))];
    UILabel *label = PSGIvar(_toast.childViewControllers.firstObject, "_textLabel");
    if (![label isKindOfClass:[UILabel class]]) return nil;
    _label = label;
    [self keepWidthOf:texts];
    return self;
}

- (void)keepWidthOf:(NSArray<NSString *> *)texts {
    CGFloat widest = 0.0;
    for (NSString *text in texts) {
        widest = MAX(widest, ceil([text sizeWithAttributes:@{NSFontAttributeName: _label.font}].width));
    }
    NSLayoutConstraint *width = [_label.widthAnchor constraintGreaterThanOrEqualToConstant:widest];
    width.priority = UILayoutPriorityDefaultHigh;
    width.active = YES;
}

- (NSString *)text {
    return _label.text;
}

- (void)setText:(NSString *)text {
    _label.text = text;
}

- (UIWindow *)window {
    return _toast.viewIfLoaded.window;
}

- (void)showIn:(UIWindow *)window {
    [_toast presentInWindow:window];
}

- (void)close {
    MDSToast *toast = _toast;
    _toast = nil;
    if (toast != nil) _close(toast, 0.0, YES);
}

@end

#endif
