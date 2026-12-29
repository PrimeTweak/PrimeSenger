// A photo or video pasted or dropped into a chat skips the picker, and Messenger
// always makes it without HD. It is switched on as the item is made.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRebind.h"
#import <objc/message.h>

// Where Messenger says a pasted item comes from, once it is in the text field.
static const NSInteger kPSGPastedSource = 999;

// Raised while the sheet that confirms a pasted item sends it.
static BOOL gSendingPasted = NO;

static BOOL PSGIsPasted(id logging) {
    if (gSendingPasted) return YES;
    SEL getter = @selector(mediaSource);
    if (![logging respondsToSelector:getter]) return NO;
    id source = ((id (*)(id, SEL))objc_msgSend)(logging, getter);
    return [source isKindOfClass:[NSNumber class]] && [source integerValue] == kPSGPastedSource;
}

static BOOL PSGPastedInHD(id logging) {
    if (!PSGIsPasted(logging)) return NO;
    [PRMDebug noteHook:@"hd pasted"];
    return PRMActs(PRMKeyUploadHD, @"hd pasted");
}

#pragma mark - The two functions every item is made with

typedef id (*PSGMakeImage)(id image, id edits, id logging, BOOL transparent, BOOL hd, id ephemeral,
                           id metadata, id preview, id music, id source, id identifier, id blur);
typedef id (*PSGMakeVideo)(id video, id edits, id logging, id ephemeral, id metadata, id music,
                           id source, BOOL hd, id blur);
static PSGMakeImage gMakeImage = NULL;
static PSGMakeVideo gMakeVideo = NULL;

static id PSGImageItem(id image, id edits, id logging, BOOL transparent, BOOL hd, id ephemeral,
                       id metadata, id preview, id music, id source, id identifier, id blur) {
    return gMakeImage(image, edits, logging, transparent, hd || PSGPastedInHD(logging), ephemeral,
                      metadata, preview, music, source, identifier, blur);
}

static id PSGVideoItem(id video, id edits, id logging, id ephemeral, id metadata, id music,
                       id source, BOOL hd, id blur) {
    return gMakeVideo(video, edits, logging, ephemeral, metadata, music, source,
                      hd || PSGPastedInHD(logging), blur);
}

%hook MSGAttachmentConfirmationViewController

- (void)_handleSend {
    gSendingPasted = YES;
    %orig;
    gSendingPasted = NO;
}

%end

%ctor {
    %init;
    PSGRebind("LightSpeedCore", "MSGMediaWithEditsImageCreate", (void *)PSGImageItem, (void **)&gMakeImage);
    PSGRebind("LightSpeedCore", "MSGMediaWithEditsVideoCreate", (void *)PSGVideoItem, (void **)&gMakeVideo);
}
