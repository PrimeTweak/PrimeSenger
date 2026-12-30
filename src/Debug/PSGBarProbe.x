// Debug probe for the white band seen behind the tab bar when a screen closes. For
// a moment it records every wide view painted at the bottom of the screen.

#import "PSGBarProbe.h"

#if PRIMESENGER_DEBUG

#import "PRMDebug.h"
#import "PRMPrefs.h"
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const NSTimeInterval kPSGWatchTime = 1.8;
static const CGFloat kPSGZoneHeight = 120.0;
static const NSUInteger kPSGMostLines = 200;
static const NSUInteger kPSGMostWatches = 4;

// The picture of the zone: one dot for four points, in six bands of 20 points.
static const size_t kPSGDotsHigh = 30;
static const size_t kPSGBands = 6;

static NSMutableArray<NSString *> *gWatches = nil;

static NSString *PSGColorText(CGColorRef color) {
    CGFloat red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0;
    if (color == NULL) return nil;
    if (![[UIColor colorWithCGColor:color] getRed:&red green:&green blue:&blue alpha:&alpha]) return @"pattern";
    if (alpha < 0.02) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X/%.2f", (int)round(red * 255.0), (int)round(green * 255.0),
                                      (int)round(blue * 255.0), alpha];
}

@interface PSGBarWatch : NSObject
@end

@implementation PSGBarWatch {
    CADisplayLink *_link;
    CFTimeInterval _started;
    CFTimeInterval _ends;
    NSUInteger _tick;
    UIWindow *_window;
    CALayer *_root;
    CGRect _zone;
    // This frame's views from the back to the front, then what each one last was.
    NSMutableArray<NSValue *> *_order;
    NSMutableDictionary<NSValue *, NSString *> *_now;
    NSMutableDictionary<NSValue *, NSString *> *_before;
    BOOL _barNow;
    BOOL _barBefore;
    NSString *_picture;
    NSMutableArray<NSString *> *_lines;
}

+ (instancetype)shared {
    static PSGBarWatch *watch = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ watch = [[PSGBarWatch alloc] init]; });
    return watch;
}

- (void)begin:(NSString *)reason {
    UIWindow *window = [PRMDebug keyWindow];
    if (window == nil) return;
    if (_link != nil) {
        [self note:[@"then: " stringByAppendingString:reason]];
        _ends = CACurrentMediaTime() + kPSGWatchTime;
        return;
    }
    _window = window;
    _started = CACurrentMediaTime();
    _ends = _started + kPSGWatchTime;
    _tick = 0;
    _before = [NSMutableDictionary dictionary];
    _barBefore = NO;
    _picture = nil;
    _lines = [NSMutableArray arrayWithObject:reason];
    [self note:[NSString stringWithFormat:@"screen %.0fx%.0f, safe area bottom %.0f, Liquid Glass %@, %@",
                window.bounds.size.width, window.bounds.size.height, window.safeAreaInsets.bottom,
                [PRMPrefs isEnabled:PRMKeyGlassTabBar] ? @"on" : @"off",
                window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? @"dark" : @"light"]];
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(look)];
    _link.preferredFramesPerSecond = 30;
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)note:(NSString *)line {
    if (_lines.count >= kPSGMostLines) return;
    [_lines addObject:[NSString stringWithFormat:@"%+5.0f ms  %@", (CACurrentMediaTime() - _started) * 1000.0, line]];
}

- (void)look {
    CGRect bounds = _window.bounds;
    _zone = CGRectMake(0.0, CGRectGetMaxY(bounds) - kPSGZoneHeight, bounds.size.width, kPSGZoneHeight);
    _root = _window.layer.presentationLayer ?: _window.layer;
    _order = [NSMutableArray array];
    _now = [NSMutableDictionary dictionary];
    _barNow = NO;
    [self walk:_window alpha:1.0];

    if (_barNow != _barBefore) [self note:_barNow ? @"the bar is on screen" : @"the bar left the screen"];
    if (_tick == 0) [self noteStack:@"at the start"];
    else [self noteChanges];
    if (_tick % 3 == 0) [self notePicture];
    _before = _now;
    _barBefore = _barNow;
    _tick++;
    if (CACurrentMediaTime() >= _ends) [self end];
}

- (void)end {
    [self noteStack:@"at rest"];
    [_link invalidate];
    _link = nil;
    // Only the closings that bring the bar back are of use.
    if (_barNow) {
        gWatches = gWatches ?: [NSMutableArray array];
        [gWatches addObject:[_lines componentsJoinedByString:@"\n"]];
        if (gWatches.count > kPSGMostWatches) [gWatches removeObjectAtIndex:0];
    }
    _window = nil;
    _root = nil;
    _lines = nil;
}

#pragma mark - The views

- (void)walk:(UIView *)view alpha:(CGFloat)alpha {
    CALayer *layer = view.layer.presentationLayer ?: view.layer;
    alpha *= layer.opacity;
    if (view.hidden || alpha < 0.02) return;
    CGRect frame = [layer convertRect:layer.bounds toLayer:_root];
    CGRect shared = CGRectIntersection(frame, _zone);
    BOOL touches = !CGRectIsNull(shared) && shared.size.height > 0.0 && shared.size.width > 0.0;
    if (!touches && view.clipsToBounds) return;
    if ([view isKindOfClass:objc_getClass("_TtC15MDSModernTabBar15MDSModernTabBar")] && touches) _barNow = YES;
    if (touches && shared.size.width >= _zone.size.width / 2.0 && shared.size.height >= 20.0) {
        NSString *paint = [self paintOf:view layer:layer];
        if (paint != nil) {
            NSValue *key = [NSValue valueWithNonretainedObject:view];
            [_order addObject:key];
            _now[key] = [NSString stringWithFormat:@"%@ %04lx  y %.0f to %.0f%@%@  %@", NSStringFromClass([view class]),
                         (unsigned long)(((uintptr_t)(__bridge void *)view >> 4) & 0xFFFF), CGRectGetMinY(frame),
                         CGRectGetMaxY(frame), view.clipsToBounds ? @" clips" : @"",
                         alpha < 0.98 ? [NSString stringWithFormat:@" alpha %.1f", alpha] : @"", paint];
        }
    }
    for (UIView *child in view.subviews) [self walk:child alpha:alpha];
}

// What the view paints by itself, nil for one that only holds others.
- (NSString *)paintOf:(UIView *)view layer:(CALayer *)layer {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *color = PSGColorText(layer.backgroundColor);
    if (color != nil) [parts addObject:color];
    if (layer.contents != nil) [parts addObject:@"picture"];
    if ([view isKindOfClass:[UIVisualEffectView class]]) {
        UIVisualEffect *effect = ((UIVisualEffectView *)view).effect;
        [parts addObject:effect != nil ? effect.description : @"no effect"];
    }
    if ([view isKindOfClass:[UIScrollView class]]) {
        UIScrollView *list = (UIScrollView *)view;
        [parts addObject:[NSString stringWithFormat:@"list, inset bottom %.0f, content to %.0f",
                          list.adjustedContentInset.bottom, list.contentSize.height - list.contentOffset.y]];
    }
    NSString *name = NSStringFromClass([view class]);
    for (NSString *mark in @[@"TabBar", @"BarBackground", @"Backdrop", @"Pocket", @"EdgeEffect", @"Glass", @"Lens",
                             @"Material", @"Snapshot", @"Portal", @"Platter"]) {
        if (parts.count > 0 || ![name containsString:mark]) continue;
        [parts addObject:@"-"];
    }
    if (parts.count == 0) return nil;
    UIResponder *owner = view.nextResponder;
    if ([owner isKindOfClass:[UIViewController class]]) {
        [parts addObject:[@"of " stringByAppendingString:NSStringFromClass([owner class])]];
    }
    return [parts componentsJoinedByString:@", "];
}

- (void)noteStack:(NSString *)when {
    [self note:[NSString stringWithFormat:@"%@, from the back to the front:", when]];
    for (NSValue *key in _order) [_lines addObject:[@"            " stringByAppendingString:_now[key]]];
}

- (void)noteChanges {
    for (NSValue *key in _before) if (_now[key] == nil) [self note:[@"- " stringByAppendingString:_before[key]]];
    for (NSUInteger index = 0; index < _order.count; index++) {
        NSString *text = _now[_order[index]];
        NSString *was = _before[_order[index]];
        if (was == nil) {
            [self note:[NSString stringWithFormat:@"+ %lu of %lu  %@", (unsigned long)index + 1,
                        (unsigned long)_order.count, text]];
        } else if (![was isEqualToString:text]) {
            [self note:[@"~ " stringByAppendingString:text]];
        }
    }
}

#pragma mark - The picture

// How much of each band of 20 points is not its main color, from the top band to
// the bottom one, with that color. An opaque band reads 0.
- (void)notePicture {
    CGFloat scale = (CGFloat)kPSGDotsHigh / kPSGZoneHeight;
    size_t wide = (size_t)(_zone.size.width * scale);
    if (wide == 0) return;
    NSMutableData *dots = [NSMutableData dataWithLength:wide * kPSGDotsHigh * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(dots.mutableBytes, wide, kPSGDotsHigh, 8, wide * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (context == NULL) return;
    CGContextTranslateCTM(context, 0.0, (CGFloat)kPSGDotsHigh);
    CGContextScaleCTM(context, scale, -scale);
    CGContextTranslateCTM(context, 0.0, -_zone.origin.y);
    UIGraphicsPushContext(context);
    [_window drawViewHierarchyInRect:_window.bounds afterScreenUpdates:NO];
    UIGraphicsPopContext();
    CGContextRelease(context);

    const uint8_t *bytes = dots.bytes;
    size_t rows = kPSGDotsHigh / kPSGBands;
    NSMutableArray<NSString *> *bands = [NSMutableArray array];
    for (size_t band = 0; band < kPSGBands; band++) {
        NSCountedSet<NSNumber *> *colors = [NSCountedSet set];
        size_t first = band * rows * wide;
        for (size_t dot = first; dot < first + rows * wide; dot++) {
            const uint8_t *pixel = bytes + dot * 4;
            [colors addObject:@(((pixel[0] >> 3) << 10) | ((pixel[1] >> 3) << 5) | (pixel[2] >> 3))];
        }
        NSNumber *main = nil;
        for (NSNumber *color in colors) if (main == nil || [colors countForObject:color] > [colors countForObject:main]) main = color;
        NSUInteger other = rows * wide - [colors countForObject:main];
        [bands addObject:[NSString stringWithFormat:@"%lu%% on #%02X%02X%02X", (unsigned long)(other * 100 / (rows * wide)),
                          (main.intValue >> 10) << 3, ((main.intValue >> 5) & 31) << 3, (main.intValue & 31) << 3]];
    }
    NSString *picture = [bands componentsJoinedByString:@" | "];
    if ([picture isEqualToString:_picture]) return;
    _picture = picture;
    [self note:[@"picture  " stringByAppendingString:picture]];
}

@end

NSString *PSGBarProbeText(void) {
    NSMutableString *text = [NSMutableString string];
    for (NSString *watch in gWatches) [text appendFormat:@"\n--- behind the tab bar ---\n%@\n", watch];
    return text;
}

#pragma mark - The closings

// Messenger takes its bar away with a screen that opens, and brings it back here.
%hook _TtC25MDSModernTabBarController25MDSModernTabBarController

- (void)navigationControllerWillShowViewController:(id)notification {
    [[PSGBarWatch shared] begin:@"a screen is pushed or popped"];
    %orig;
}

%end

%hook UIViewController

- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    [[PSGBarWatch shared] begin:[NSStringFromClass([(id)self class]) stringByAppendingString:@" dismisses"]];
    %orig;
}

%end

%hook MSGDrawerViewController

- (void)closeDrawer {
    [[PSGBarWatch shared] begin:@"the drawer closes"];
    %orig;
}

%end

%hook MSGOverlayDrawerController

- (void)closeDrawer {
    [[PSGBarWatch shared] begin:@"the drawer closes"];
    %orig;
}

%end

%ctor {
    %init;
}

#endif
