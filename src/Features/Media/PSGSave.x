// A save button on pictures and videos where Messenger shows none. Photos,
// videos and profile pictures each have a screen of their own.

#import "PSGMedia.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const NSInteger kPSGSaveButtonTag = 0x50534753;
static const char kPSGSaverKey;

#pragma mark - Saving

// Saves the picture a view shows at the time of the tap. The view is held
// weakly, since Messenger may replace it while the button stays.
@interface PSGPictureSaver : NSObject
@property (nonatomic, weak) UIView *carrier;
@end

@implementation PSGPictureSaver

- (void)saveTapped:(UIButton *)sender {
    UIImage *picture = PSGValue(self.carrier, @selector(image));
    if (![picture isKindOfClass:[UIImage class]]) {
        [PRMDebug log:@"save: the picture is gone"];
        return;
    }
    [PRMDebug noteAction:@"save media"];
    // Held until the picture is written, in case the screen closes before.
    UIImageWriteToSavedPhotosAlbum(picture, self, @selector(image:didFinishSavingWithError:contextInfo:),
                                   (void *)CFBridgingRetain(self));
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)held {
    if (error != nil) [PRMDebug log:@"save: %@", error.localizedDescription];
    CFRelease(held);
}

@end

// Saves through Messenger's own download, which already knows where the video
// is and how to write it.
@interface PSGVideoSaver : NSObject
@property (nonatomic, weak) UIViewController *viewer;
@end

@implementation PSGVideoSaver

- (void)saveTapped:(UIButton *)sender {
    id viewer = self.viewer;
    SEL save = @selector(saveMediaWithDownloadProgressBlock:completionBlock:);
    if (![viewer respondsToSelector:save]) return;

    // Dimmed for as long as the download runs, so it is not started twice.
    sender.enabled = NO;
    sender.alpha = 0.4;
    [PRMDebug noteAction:@"save media"];

    void (^progress)(double) = ^(double fraction) {};
    void (^finished)(BOOL, NSError *) = ^(BOOL saved, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            sender.enabled = YES;
            sender.alpha = 1.0;
            if (error != nil) [PRMDebug log:@"save: %@", error.localizedDescription];
        });
    };
    ((void (*)(id, SEL, id, id))objc_msgSend)(viewer, save, progress, finished);
}

@end

#pragma mark - The button

// Placed at the top right of the picture rather than of the screen. A button
// does not keep what it calls, so the saver is tied to it.
static void PSGPlaceSaveButton(UIView *root, UIView *carrier, id saver) {
    CGRect frame = [carrier convertRect:carrier.bounds toView:root];
    CGFloat x = MIN(CGRectGetMaxX(frame) - 52, root.bounds.size.width - 52);
    CGFloat y = MAX(CGRectGetMinY(frame) + 8, 60);

    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
    save.tag = kPSGSaveButtonTag;
    save.frame = CGRectMake(MAX(x, 8), y, 44, 44);
    save.tintColor = [UIColor whiteColor];
    save.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    save.layer.cornerRadius = 22;
    save.accessibilityLabel = @"Save";
    [save setImage:[UIImage systemImageNamed:@"square.and.arrow.down"] forState:UIControlStateNormal];
    [save addTarget:saver action:@selector(saveTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(save, &kPSGSaverKey, saver, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [root addSubview:save];
}

static void PSGAddPictureButton(UIView *root, UIView *carrier) {
    PSGPictureSaver *saver = [[PSGPictureSaver alloc] init];
    saver.carrier = carrier;
    PSGPlaceSaveButton(root, carrier, saver);
}

// Whether to look for a place for the button. Off, one is looked for only until
// the report has its proof.
static BOOL PSGSeeksPlace(NSString *name) {
    return [PRMPrefs isEnabled:PRMKeySaveButton] || [PRMDebug owesProof:name];
}

#pragma mark - Messenger's own button

// Whether Messenger puts a save button of its own over a page of the chat
// viewer. The conditions are the ones it goes by.
static BOOL PSGMessengerSaves(id page) {
    if (PSGAskQuietly(page, @selector(isMediaManagerViewerMedia))) return YES;
    if (!PSGAskQuietly(PSGIvar(page, "_currentMediaVC"), @selector(canSaveMedia))) return NO;
    if (PSGAskQuietly(PSGIvar(page, "_mediaConfig"), @selector(isViewOnce))) return NO;
    if ([PSGIvar(page, "_installedRightBarButtonItemsSignature") isEqual:@"minimal"]) return NO;
    NSArray *custom = PSGValue(PSGIvar(page, "_threadMediaViewerConfig"), @selector(customNavigationItems));
    return custom.count == 0;
}

// Keeps a photo or video to one save button: the added one is taken away where
// Messenger shows its own.
static BOOL PSGLeavesSaving(UIViewController *media) {
    Class page = objc_getClass("LSThreadMediaViewerBucketViewController");
    UIResponder *owner = media;
    while (owner != nil && ![owner isKindOfClass:page]) owner = owner.nextResponder;
    if (owner == nil || !PSGMessengerSaves(owner)) return NO;
    [[media.viewIfLoaded viewWithTag:kPSGSaveButtonTag] removeFromSuperview];
    return YES;
}

// Asked again once the page is on screen, when Messenger places its buttons.
%hook LSThreadMediaViewerBucketViewController

- (void)didDisplayBucket {
    %orig;
    UIViewController *media = PSGIvar(PSGIvar(self, "_currentMediaVC"), "_mediaContentVC");
    if ([media isKindOfClass:[UIViewController class]]) PSGLeavesSaving(media);
}

%end

#pragma mark - Profile pictures

// The largest picture on the screen, which leaves out the small round ones. One
// that covers most of the screen is a background and is left out too.
static UIView *PSGLargestPicture(UIView *root) {
    UIView *best = nil;
    CGFloat bestArea = 0;
    CGFloat rootArea = root.bounds.size.width * root.bounds.size.height;

    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < queue.count; index++) {
        UIView *node = queue[index];
        [queue addObjectsFromArray:node.subviews];

        CGSize size = node.bounds.size;
        CGFloat area = size.width * size.height;
        if (size.width < 80 || size.height < 80 || area <= bestArea) continue;
        if (node.hidden || node.alpha < 0.05 || (rootArea > 0 && area > rootArea * 0.8)) continue;
        if (![PSGValue(node, @selector(image)) isKindOfClass:[UIImage class]]) continue;
        best = node;
        bestArea = area;
    }
    return best;
}

%hook _TtC33LSThreadProfilePictureViewerSwift30LSProfilePictureViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (!PSGSeeksPlace(@"save profile")) return;
    [PRMDebug noteHook:@"save profile"];

    UIView *root = ((UIViewController *)self).viewIfLoaded;
    if (root == nil || [root viewWithTag:kPSGSaveButtonTag] != nil) return;
    UIView *carrier = PSGLargestPicture(root);
    if (carrier != nil && PRMActs(PRMKeySaveButton, @"save profile")) PSGAddPictureButton(root, carrier);
}

%end

#pragma mark - Photos

// Stories, disappearing photos and ordinary photos in full screen all come here.
%hook LSMediaPhotoViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (!PSGSeeksPlace(@"save photo")) return;
    [PRMDebug noteHook:@"save photo"];

    UIViewController *controller = (UIViewController *)self;
    UIView *root = controller.viewIfLoaded;
    if (root == nil || PSGLeavesSaving(controller) || [root viewWithTag:kPSGSaveButtonTag] != nil) return;

    UIView *carrier = PSGIvar(self, "_networkImageView");
    BOOL loaded = [carrier isKindOfClass:[UIView class]]
        && [PSGValue(carrier, @selector(image)) isKindOfClass:[UIImage class]];
    if (loaded && PRMActs(PRMKeySaveButton, @"save photo")) PSGAddPictureButton(root, carrier);
}

%end

#pragma mark - Videos

%hook LSMediaVideoViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (!PSGSeeksPlace(@"save video")) return;
    [PRMDebug noteHook:@"save video"];

    UIViewController *controller = (UIViewController *)self;
    UIView *root = controller.viewIfLoaded;
    if (root == nil || PSGLeavesSaving(controller)) return;
    UIView *player = PSGIvar(self, "_videoPlayerView");

    // Messenger may swap the player for another, which lands over the button.
    // Moved only then: Messenger orders its own views on every layout pass.
    UIView *button = [root viewWithTag:kPSGSaveButtonTag];
    if (button != nil) {
        NSUInteger video = [root.subviews indexOfObjectIdenticalTo:player];
        NSUInteger added = [root.subviews indexOfObjectIdenticalTo:button];
        if (video != NSNotFound && added != NSNotFound && video > added) {
            [root insertSubview:button aboveSubview:player];
        }
        return;
    }
    if (![player isKindOfClass:[UIView class]] || !PSGHoldsMedia(self)) return;
    if (!PRMActs(PRMKeySaveButton, @"save video")) return;

    PSGVideoSaver *saver = [[PSGVideoSaver alloc] init];
    saver.viewer = controller;
    PSGPlaceSaveButton(root, player, saver);
}

%end
