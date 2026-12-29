// Meta AI in search. Messenger asks these before writing "Ask Meta AI or
// search", placing its icons, and mixing Meta AI into the search screen.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import <objc/runtime.h>

static BOOL PSGSearchGate(BOOL original, NSString *name) {
    [PRMDebug noteHook:name];
    return original && !PRMActs(PRMKeyHideMetaAI, name);
}

%hook MSGMetaAiEntrypointExperimentsUtils

+ (BOOL)enableAskMetaAISearchBarButtonWithMailbox:(id)mailbox {
    BOOL original = %orig;
    return PSGSearchGate(original, @"search ask");
}

+ (BOOL)shouldShowLeftSearchEntrypointWithMailbox:(id)mailbox {
    BOOL original = %orig;
    return PSGSearchGate(original, @"search left icon");
}

+ (BOOL)shouldShowRightSearchEntrypointWithMailbox:(id)mailbox {
    BOOL original = %orig;
    return PSGSearchGate(original, @"search right icon");
}

+ (BOOL)shouldShowVoiceModeEntrypointWithMailbox:(id)mailbox {
    BOOL original = %orig;
    return PSGSearchGate(original, @"search voice icon");
}

+ (BOOL)enableUniversalSearchSnippetWithMailbox:(id)mailbox {
    BOOL original = %orig;
    return PSGSearchGate(original, @"search snippet");
}

%end

#pragma mark - The search screen

// Messenger has two sets of settings for its search screen, one per class, and
// picks either depending on the account. Both answer the same questions.
static void PSGWatchSearchGate(Class settings, SEL gate, NSString *name) {
    Method method = class_getInstanceMethod(settings, gate);
    if (method == NULL) return;
    BOOL (*original)(id, SEL) = (BOOL (*)(id, SEL))method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(id settingsInUse) {
        return PSGSearchGate(original(settingsInUse, gate), name);
    }));
}

%ctor {
    %init;
    NSDictionary<NSString *, NSString *> *gates = @{
        @"isAIPromptsEnabled"             : @"search prompts",
        @"isMetaAITypeaheadSearchEnabled" : @"search typeahead",
        @"isAIBotSearchEnabled"           : @"search bots",
        @"isAIBotSearchResultTypeEnabled" : @"search bot results",
        @"isAIButtonInSearchEnabled"      : @"search button",
        @"isBoostLocalAIBotsEnabled"      : @"search local bots",
        @"isBoostNullStateAIBotsEnabled"  : @"search suggested bots",
    };
    NSArray<NSString *> *owners = @[
        @"MSGUniversalSearchMobileConfigManager",
        @"_TtC37MSGUniversalSearchSwiftConfigProvider37MSGUniversalSearchSwiftConfigProvider",
    ];
    for (NSString *owner in owners) {
        for (NSString *gate in gates) {
            PSGWatchSearchGate(objc_getClass(owner.UTF8String), NSSelectorFromString(gate), gates[gate]);
        }
    }
}
