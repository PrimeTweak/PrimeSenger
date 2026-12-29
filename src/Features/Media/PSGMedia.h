// What the photo and video options share.

#import <Foundation/Foundation.h>

// Puts a yes or no question to one of Messenger's objects, left out of the
// report's counts. NO when the object does not know the question.
BOOL PSGAskQuietly(id owner, SEL question);

// Turns Messenger's no into a yes while Unlock media actions is on, provided the
// action has something ready to work on.
BOOL PSGUnlockGate(BOOL original, BOOL ready, NSString *name);

// Turns "this is covered" into a no while Reveal covered photos is on.
BOOL PSGCensorGate(BOOL original, NSString *name);

// YES once a photo or video holds what its actions work on.
BOOL PSGHoldsMedia(id content);
