// The reply field in the chat list, which sends the typing dots by itself.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>

%hook _TtC24MSGThreadListInlineReply28MSGThreadListInlineReplyView

// The dots are sent when this flag and the field disagree. Made to agree
// beforehand, they leave nothing to send.
- (void)textFieldDidChange {
    [PRMDebug noteHook:@"typing quick reply"];
    BOOL *typing = PSGSlot(self, "isTyping");
    void *slot = PSGSlot(self, "textField");
    if (typing != NULL && slot != NULL) {
        UITextField *field = *(__unsafe_unretained UITextField **)slot;
        BOOL written = [field.text stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
        if (*typing != written && PRMActs(PRMKeyHideTypingIndicator, @"typing quick reply")) *typing = written;
    }
    %orig;
}

%end
