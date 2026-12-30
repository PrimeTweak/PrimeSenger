#import "PSGCheckList.h"

#if PRIMESENGER_DEBUG

#ifndef PRIMESENGER_VERSION
#define PRIMESENGER_VERSION "?"
#endif

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGHiddenTabs.h"
#import "PSGProofs.h"
#import "PSGRebind.h"
#import "PSGTabBar.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>

NSString *const PSGScreenChats = @"chats";
NSString *const PSGScreenNotifications = @"notifications";
NSString *const PSGScreenSearch = @"search";
NSString *const PSGScreenChat = @"chat";
NSString *const PSGScreenPicker = @"picker";
NSString *const PSGScreenPhoto = @"photo";
NSString *const PSGScreenVideo = @"video";
NSString *const PSGScreenProfile = @"profile";
NSString *const PSGScreenSettings = @"settings";

@implementation PSGCheckResult
@end

#pragma mark - Options

// What brings the proof of an option: a screen the check opens, with the reason
// given when that screen had nothing for it, or something only the user can do.
static NSDictionary *PSGByScreen(NSArray<NSString *> *screens, NSString *nothing) {
    return @{@"screens": screens, @"nothing": nothing};
}

static NSDictionary *PSGByUse(NSString *how) {
    return @{@"use": how};
}

// One place where an option acts, with the names it records under there. The report
// counts the places Messenger came through and names the others.
static NSDictionary *PSGPath(NSString *name, NSArray<NSString *> *proofs) {
    return @{@"name": name, @"proofs": proofs, @"marks": proofs};
}

// The same, with marks that only tell Messenger came through: the place is seen, and
// the option is not proven.
static NSDictionary *PSGPathSeen(NSString *name, NSArray<NSString *> *proofs, NSArray<NSString *> *marks) {
    return @{@"name": name, @"proofs": proofs, @"marks": [proofs arrayByAddingObjectsFromArray:marks]};
}

// A place that one of the check's screens always brings.
static NSDictionary *PSGPathOn(NSString *screen, NSString *name, NSArray<NSString *> *proofs) {
    return @{@"name": name, @"proofs": proofs, @"marks": proofs, @"screen": screen};
}

// For an option that acts in one place, which needs no name.
static NSArray<NSDictionary *> *PSGOnePath(NSArray<NSString *> *proofs) {
    return @[PSGPath(@"", proofs)];
}

// The files hold the option's code, the paths are where it acts, and done says what
// its proofs mean. PSGIsPresent below reads the needs.
static NSDictionary *PSGOption(NSString *section, NSString *title, NSString *key,
                               NSArray<NSString *> *files, NSArray<NSDictionary *> *paths, NSString *done,
                               NSDictionary *seen, NSArray<NSArray<NSString *> *> *needs) {
    NSMutableArray<NSString *> *proofs = [NSMutableArray array];
    NSMutableArray<NSString *> *marks = [NSMutableArray array];
    for (NSDictionary *path in paths) {
        [proofs addObjectsFromArray:path[@"proofs"]];
        [marks addObjectsFromArray:path[@"marks"]];
    }
    NSMutableDictionary *option = [@{@"section": section, @"title": title, @"key": key, @"files": files,
                                     @"paths": paths, @"proofs": proofs, @"marks": marks, @"done": done,
                                     @"needs": needs} mutableCopy];
    [option addEntriesFromDictionary:seen];
    return option;
}

// The requirements for several gates of one class.
static NSArray<NSArray<NSString *> *> *PSGGates(NSString *owner, NSArray<NSString *> *gates) {
    NSMutableArray *needs = [NSMutableArray array];
    for (NSString *gate in gates) [needs addObject:@[owner, gate, @"m"]];
    return needs;
}

static NSString *const kPSGTabProof = @"tab hidden ";

static NSArray<NSDictionary *> *PSGOptions(void) {
    NSString *tabBar = @"_TtC15MDSModernTabBar15MDSModernTabBar";
    static NSArray *options = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *quickReply = @"_TtC24MSGThreadListInlineReply28MSGThreadListInlineReplyView";
        NSString *blurTap =
            @"MSGThreadInterventionsMediaBlurMaskProvider_MSGGetMediaBlurMaskViewStateIsMasked:";
        NSString *hdPreference = @"_TtC21MSGStickyHDPreference21MSGStickyHDPreference";
        NSString *page = @"LSThreadMediaViewerBucketViewController";
        NSString *tabButton = @"_TtC15MDSModernTabBar21MDSModernTabBarButton";
        NSString *searchSettings =
            @"_TtC37MSGUniversalSearchSwiftConfigProvider37MSGUniversalSearchSwiftConfigProvider";
        NSArray *searchGates = @[@"isAIPromptsEnabled", @"isMetaAITypeaheadSearchEnabled",
            @"isAIBotSearchEnabled", @"isAIBotSearchResultTypeEnabled", @"isAIButtonInSearchEnabled",
            @"isBoostLocalAIBotsEnabled", @"isBoostNullStateAIBotsEnabled"];
        NSString *nudityCheck =
            @"_TtC44MSGOnDeviceNudityDetectionEligibilityChecker44MSGOnDeviceNudityDetectionEligibilityChecker";
        NSString *peoplePage =
            @"MSGPeopleYouMayKnowSuggestedConnectionsListViewControllerProvider_MSGProvideViewController:";
        options = @[
            PSGOption(@"Privacy", @"Read anonymously", PRMKeyReadAnonymously,
                @[@"PSGAnonymity.x", @"PSGReadReceipts.m", @"PSGReceiptGate.x", @"PSGSeenGates.m",
                  @"PSGThreadBar.x", @"PSGRebind.m"],
                @[PSGPath(@"opening a chat", @[@"read receipt", @"receipt on show"]),
                  PSGPathSeen(@"receipt sent", @[@"receipt stopped"], @[@"receipt sent"]),
                  PSGPathSeen(@"encrypted chats", @[], @[@"mpe read receipts"]),
                  PSGPath(@"message sent", @[@"send mark read"]),
                  PSGPathSeen(@"reply", @[], @[@"read on reply"]),
                  PSGPathSeen(@"reaction", @[], @[@"read on reaction"])],
                @"Held back a read receipt %@",
                PSGByUse(@"open a chat with unread messages"),
                @[@[@"MSGMessageListViewController", @"_notifyObserversDidSetAsRead:", @"m"],
                  @[@"MSGMessageListViewController", @"_disableReadReceipts", @"i"],
                  @[@"MSGThreadViewUserScopedPlugin",
                    @"MSGThreadViewControllerProvider_MSGShowThreadViewControllerInstance:", @"m"],
                  @[@"MSGThreadViewController", @"_viewOptions", @"i"],
                  @[@"MSGSendMessageTextOptionalInputBuilder", @"withMarkRead:", @"m"],
                  @[@"MSGSendMessageStickerOptionalInputBuilder", @"withMarkRead:", @"m"],
                  @[@"MPESettings", @"_isReadReceiptsDisabledFromPersistentStorage", @"m"],
                  @[@"MSGThreadViewMessageSendManager",
                    @"updateRankingLoggingMessageSendWithEntryPoint:rankingMetadata:", @"m"],
                  @[@"MSGFacebookReactionView", @"didTap", @"m"],
                  @[@"MSGMessageRowCell", @"viewDidDoubleTap:", @"m"],
                  @[@"MSGThreadListActionMarkAsReadActionHandler",
                    @"sendMessageReadReceiptForMailbox:inboxModel:", @"c"],
                  @[@"MSGThreadListBulkEditActionHandlers",
                    @"readSelectedThreadsWithMailbox:rows:surface:", @"c"],
                  @[@"_TtC18MSGInboxCatchUpKit25MSGCatchUpModalController", @"viewDidDisappear:", @"m"],
                  @[@"_TtC18MSGMetaAIThreading39MSGMetaAIThreadingHistoryViewController",
                    @"viewDidDisappear:", @"m"],
                  @[@"MSGThreadNavigationTitleViewDefaultRenderer", @"setRightBarButtons:toView:", @"m"],
                  @[@"MSGThreadViewNavBarManager", @"titleViewRendererLoader", @"m"],
                  @[@"MSGThreadViewNavBarManager", @"_forwardRightBarButtonViews:", @"m"],
                  @[@"LightSpeedCore", @"MSGRouteThreadMarkReadThroughSendService", @"s"],
                  @[@"LightSpeedCore", @"MBAMailboxGetSync", @"f"]]),
            PSGOption(@"Privacy", @"Hide typing indicator", PRMKeyHideTypingIndicator,
                @[@"PSGAnonymity.x", @"PSGQuickReply.x"],
                @[PSGPath(@"chat", @[@"typing"]),
                  PSGPathSeen(@"encrypted chats", @[], @[@"mpe typing"]),
                  PSGPath(@"quick reply", @[@"typing quick reply"])],
                @"Kept the typing dots back %@",
                PSGByUse(@"type in a chat, then erase it"),
                @[@[@"MSGTypingIndicatorSender",
                    @"sendTypingIndicatorWithMailbox:threadViewContext:isTyping:", @"c"],
                  @[@"MPESettings", @"_isTypingIndicatorsDisabledFromPersistentStorage", @"m"],
                  @[quickReply, @"textFieldDidChange", @"m"],
                  @[quickReply, @"isTyping", @"i"], @[quickReply, @"textField", @"i"]]),
            PSGOption(@"Privacy", @"Watch stories anonymously", PRMKeyStoriesAnonymously,
                @[@"PSGAnonymity.x", @"PSGSeenGates.m", @"PSGRebind.m"],
                @[PSGPath(@"story", @[@"story seen"]),
                  PSGPath(@"story through the mailbox", @[@"story seen mailbox"]),
                  PSGPath(@"Quicksnap", @[@"quicksnap seen"]),
                  PSGPathSeen(@"Stories tab", @[], @[@"stories badge"])],
                @"Stopped a story view %@",
                PSGByUse(@"watch a story"),
                [PSGGates(@"MSGStoryBucketsDataManager", @[
                    @"markStoriesAsSeen:bucketID:isStoryPeekView:completion:",
                    @"markStoriesAsSeenWithoutLoggingPersistExposure:bucketID:isStoryPeekView:completion:",
                    @"markStoriesAsSeenLocallyAndRetry:bucketID:isStoryPeekView:",
                    @"recordPendingSeenStoryIDs:bucketID:isStoryPeekView:",
                    @"_sendMarkStoriesAsSeen:bucketID:isStoryPeekView:idempotenceToken:isQueueSend:completion:",
                    @"markTabViewTimeAndClearBadgeCount"]) arrayByAddingObjectsFromArray:
                @[@[@"_TtC18MSGQuicksnapGating18MSGQuicksnapGating",
                    @"isMarkSeenDisabledForDebugWithMailbox:", @"c"],
                  @[@"LightSpeedCore", @"MCAMailboxIsValid", @"f"],
                  @[@"LightSpeedCore", @"MBISessionedNotificationCenterRegisterSingleUseObserver", @"f"]]]),
            PSGOption(@"Privacy", @"Block screenshot alerts", PRMKeyBlockScreenshotNotice,
                @[@"PSGScreenshots.x"],
                @[PSGPath(@"chat", @[@"screenshot chat"]),
                  PSGPath(@"encrypted chat", @[@"screenshot encrypted"]),
                  PSGPath(@"photo", @[@"screenshot photo"]),
                  PSGPath(@"viewer", @[@"screenshot viewer"]),
                  PSGPath(@"disappearing photo", @[@"screenshot notice"]),
                  PSGPath(@"recording an encrypted chat", @[@"recording encrypted"]),
                  PSGPath(@"recording a disappearing photo", @[@"screen capture state"])],
                @"Blocked a screenshot alert %@",
                PSGByUse(@"take a screenshot in an encrypted chat"),
                @[@[@"MSGArmadilloThreadMessageImpressionObserver",
                    @"_triggerScreenRecordingNotificationIfNeeded", @"m"],
                  @[@"MSGEphemeralMediaViewController", @"_didCaptureContent", @"m"],
                  @[@"MSGEphemeralMediaViewController", @"_screenCaptureStateDidChange:", @"m"],
                  @[@"LSMediaViewerViewController", @"_didCaptureContent", @"m"],
                  @[@"LSMediaViewerViewController", @"_screenCaptureStateDidChange:", @"m"],
                  @[@"LSMediaPhotoViewController", @"_handleUserDidTakeScreenshot:", @"m"],
                  @[@"MSGMessageListViewController", @"_handleUserDidTakeScreenshot:", @"m"]]),

            PSGOption(@"Chats", @"Mute bell", PRMKeySilencedChats,
                @[@"PSGThreadBar.x", @"PSGNotifications.x", @"PSGSilence.m"],
                @[PSGPath(@"bell", @[@"silence bell"]),
                  PSGPath(@"incoming message", @[@"silence"]),
                  PSGPathSeen(@"message in the background", @[], @[@"silence local"])],
                @"Showed the bell or silenced a message %@",
                PSGByScreen(@[PSGScreenChat], @"No place for the bell in that chat"),
                @[@[@"LSNotificationHandler",
                    @"userNotificationCenter:willPresentNotification:withCompletionHandler:", @"m"],
                  @[@"MSGInAppNotificationsUserScopedPlugin",
                    @"MSGInAppNotifHandler_LSHandleIntent:", @"m"],
                  @[@"MBIPushPayload", @"initWithMCIPushPayload:", @"m"],
                  @[@"MBIPushPayload", @"initWithPushDictionary:", @"m"],
                  @[@"UNUserNotificationCenter",
                    @"addNotificationRequest:withCompletionHandler:", @"m"],
                  @[@"MSGThreadNavigationTitleViewDefaultRenderer", @"setRightBarButtons:toView:", @"m"],
                  @[@"MSGThreadViewNavBarManager", @"_forwardRightBarButtonViews:", @"m"],
                  @[@"MBIPushPayload", @"threadKey", @"m"],
                  @[@"MBIPushPayload", @"isGroupNotification", @"m"],
                  @[@"MBIPushPayload", @"threadFBID", @"m"],
                  @[@"MBIPushPayload", @"senderID", @"m"],
                  @[@"MSGThreadViewController", @"_threadModel", @"i"],
                  @[@"MSGThreadViewNavBarManager", @"updateRightBarButtonItems", @"m"]]),
            PSGOption(@"Chats", @"Confirm before calling", PRMKeyCallConfirmation,
                @[@"PSGCalls.x", @"PSGRebind.m"],
                @[PSGPath(@"call button", @[@"call button"]),
                  PSGPath(@"call step", @[@"call step"])],
                @"Asked before a call %@",
                PSGByUse(@"start a call"),
                @[@[@"LSRTCCallButton", @"handleButtonTap", @"m"],
                  @[@"LightSpeedEngine", @"dlopen", @"f"],
                  @[@"LSPluginRTC", @"getNextStepForCallIntent:previousStep:", @"l"]]),
            PSGOption(@"Chats", @"Keep keyboard closed", PRMKeyNoAutoKeyboard,
                @[@"PSGComposer.x"],
                @[PSGPath(@"opening a chat", @[@"auto keyboard"]),
                  PSGPath(@"chat with a draft", @[@"restored keyboard"])],
                @"Kept the keyboard down %@",
                PSGByScreen(@[PSGScreenChat], @"Messenger did not raise the keyboard by itself"),
                @[@[@"LSComposerViewController",
                    @"_scheduleAutoOpenKeyboardAfterOpenComposerView", @"m"],
                  @[@"LSComposerViewController", @"_autoOpenKeyboardAfterOpenComposerView", @"m"],
                  @[@"LSComposerViewController",
                    @"_makeTextViewFirstResponderWithTLTVEventContext:shouldSetCollapsing:asAutoOpen:",
                    @"m"]]),
            PSGOption(@"Chats", @"Hide quick reaction", PRMKeyHideQuickReaction,
                @[@"PSGComposer.x"],
                PSGOnePath(@[@"quick reaction"]),
                @"Swapped the emoji for a send button %@",
                PSGByScreen(@[PSGScreenChat], @"No quick reaction next to the message field"),
                @[@[@"LSComposerActionView", @"setAction:animated:", @"m"],
                  @[@"LSComposerActionView", @"_sendButton", @"i"],
                  @[@"LSComposerViewController", @"textViewDidBeginEditing:", @"m"],
                  @[@"LSComposerViewController", @"textViewDidEndEditing:", @"m"],
                  @[@"LSComposerViewController", @"_resignTextViewFirstResponderIfNeeded", @"m"]]),
            PSGOption(@"Chats", @"Upload in HD", PRMKeyUploadHD,
                @[@"PSGUploads.x", @"PSGPastedMedia.x", @"PSGRebind.m"],
                @[PSGPath(@"photo picker", @[@"hd uploads"]),
                  PSGPath(@"HD preference", @[@"hd preference"]),
                  PSGPath(@"pasted media", @[@"hd pasted"])],
                @"Turned HD on %@",
                PSGByScreen(@[PSGScreenPicker], @"HD was already on, or not offered"),
                @[@[@"LSMediaPickerViewController", @"_hdToggleButton", @"i"],
                  @[@"LSMediaPickerViewController", @"_didTapHDToggle:", @"m"],
                  @[@"MSGUserScopedSettings", @"migrationBoolForKey:defaultValue:mailbox:", @"m"],
                  @[hdPreference, @"setEnabledWithMailbox:enabled:", @"c"],
                  @[@"MSGAttachmentConfirmationViewController", @"_handleSend", @"m"],
                  @[@"LightSpeedCore", @"MSGMediaWithEditsImageCreate", @"f"],
                  @[@"LightSpeedCore", @"MSGMediaWithEditsVideoCreate", @"f"]]),
            PSGOption(@"Chats", @"Hide View once", PRMKeyBlockViewOnceSend,
                @[@"PSGUploads.x"],
                @[PSGPath(@"button", @[@"view once button"]),
                  PSGPath(@"new picker", @[@"view once picker"]),
                  PSGPath(@"sending", @[@"view once send"]),
                  PSGPath(@"editor", @[@"view once editor"])],
                @"Removed View once %@",
                PSGByUse(@"select a photo in an encrypted chat"),
                @[@[@"LSMediaPickerViewController", @"_viewOnceToggleButton", @"i"],
                  @[@"LSMediaPickerViewController", @"_didTapViewOnceToggle", @"m"],
                  @[@"LSMediaPickerViewController", @"viewOnceToggleTapHandlerWithIsToggleOn:", @"m"],
                  @[@"_TtC26MSGMediaPickerComposerView26MSGMediaPickerComposerView",
                    @"initWithBackgroundColor:imageManager:mailbox:isViewOnceSupported:", @"m"],
                  @[@"MSGMediaEditorToolbar",
                    @"initWithToolBarItemActionHandler:navigationCoordinator:", @"m"],
                  @[@"MSGMediaEditorToolbarProps", @"", @"k"],
                  @[@"MSGMediaEditorViewController", @"sendOptionItemProps", @"m"]]),

            PSGOption(@"Chat list", @"Hide stories tray", PRMKeyHideStoriesTray,
                @[@"PSGInbox.x", @"PSGScreens.x", @"PRMSuppress.m"],
                PSGOnePath(@[[@"suppressed " stringByAppendingString:PRMKeyHideStoriesTray]]),
                @"Removed the stories tray %@",
                PSGByScreen(@[PSGScreenChats], @"No stories tray in the chat list"),
                @[@[@"MSGThreadListDataSource", @"inboxRows", @"m"]]),
            PSGOption(@"Chat list", @"Hide “Notifications are off”", PRMKeyHideNotificationsOff,
                @[@"PSGInbox.x", @"PSGScreens.x", @"PRMSuppress.m"],
                @[PSGPath(@"chat list", @[
                      [@"suppressed " stringByAppendingString:PRMKeyHideNotificationsOff]]),
                  PSGPath(@"Notifications tab", @[@"notifications off tab"])],
                @"Removed the line %@",
                PSGByScreen(@[PSGScreenChats, PSGScreenNotifications], @"Messenger shows no such line now"),
                @[@[@"MSGThreadListDataSource", @"inboxRows", @"m"],
                  @[@"MSGPushabilityInboxBannerPlugin.MSGPushabilityInboxBannerViewController", @"", @"k"],
                  @[@"MSGJewelPushabilityBannerController", @"shouldShowBanner", @"m"]]),
            PSGOption(@"Chat list", @"Hide People you may know", PRMKeyHidePeopleYouMayKnow,
                @[@"PSGInbox.x", @"PSGScreens.x", @"PRMSuppress.m"],
                @[PSGPathSeen(@"chat list", @[@"pymk show", @"pymk count", @"pymk models",
                      [@"suppressed " stringByAppendingString:PRMKeyHidePeopleYouMayKnow]], @[@"pymk hidden"]),
                  PSGPath(@"stories", @[@"pymk story"]),
                  PSGPath(@"sign-in", @[@"pymk sign in"]),
                  PSGPath(@"suggestions page", @[@"pymk page"])],
                @"Removed suggestions %@",
                PSGByScreen(@[PSGScreenChats], @"No suggestions in the chat list"),
                @[@[@"MSGThreadListDataSource", @"shouldShowThreadlistEndPYMK", @"m"],
                  @[@"MSGThreadListDataSource", @"isPYMKHiddenByUser", @"m"],
                  @[@"MSGThreadListDataSource", @"threadlistEndPYMKDisplayCount", @"m"],
                  @[@"MSGThreadListDataSource", @"inboxPYMKUserModels", @"m"],
                  @[@"LSStoryViewerContentController", @"_appendPYMKCard:startingIndex:", @"m"],
                  @[@"MSGPeopleYouMayKnowProviderUserScopedPlugin",
                    @"PYMKNUXVisibilityInfoProvider_MSGNUXShouldShow", @"m"],
                  @[@"MSGPeopleYouMayKnowUIUserScopedPlugin", peoplePage, @"m"]]),
            PSGOption(@"Chat list", @"Hide friend suggestions", PRMKeyHidePymkInNotifications,
                @[@"PSGInbox.x"],
                PSGOnePath(@[@"notif pymk count", @"notif pymk jewels", @"notif pymk convert"]),
                @"Removed suggestions %@",
                PSGByScreen(@[PSGScreenNotifications], @"No suggestions in Notifications"),
                @[@[@"MSGJewelNotificationDataManager", @"peopleYouMayKnowSuggestionJewels", @"m"],
                  @[@"MSGJewelNotificationDataManager",
                    @"peopleYouMayKnowSuggestionJewelsCount", @"m"],
                  @[@"MSGJewelNotificationDataManager",
                    @"_convertPeopleYouMayKnowSuggestionsToJewels", @"m"]]),

            PSGOption(@"Stories", @"Hide reply bar", PRMKeyHideStoryReplyBar,
                @[@"PSGStories.x"],
                @[PSGPath(@"reply bar", @[@"story reply bar"]),
                  PSGPath(@"full composer", @[@"story composer"])],
                @"Removed the reply bar %@",
                PSGByUse(@"open a story"),
                @[@[@"LSStoryBucketViewController", @"_addReplyBarViewController", @"m"],
                  @[@"LSStoryBucketViewController", @"_configureReplyBar", @"m"],
                  @[@"_TtC20MSGTrayPostTapGating20MSGTrayPostTapGating",
                    @"isFullComposerEnabledWithMailbox:", @"c"]]),
            PSGOption(@"Stories", @"Start with sound", PRMKeyStorySound,
                @[@"PSGStories.x"],
                PSGOnePath(@[@"story sound"]),
                @"Unmuted a story %@",
                PSGByUse(@"open a video story"),
                @[@[@"LSStoryBucketViewController", @"shouldDefaultVideoToMute", @"m"]]),

            PSGOption(@"Media", @"Unlock media actions", PRMKeyUnlockMedia,
                @[@"PSGMedia.x", @"PSGVideo.x", @"PSGOpenChat.m"],
                @[PSGPath(@"viewer", @[@"canSaveMedia", @"canShareMedia", @"canForwardMedia",
                      @"canCopyMedia", @"canEditMedia", @"canReplyMedia", @"canGetInfo", @"canLiveText",
                      @"canAddToStory", @"canAddToAlbum", @"canShareSheet"]),
                  PSGPath(@"video", @[@"video canSave", @"video canShare", @"video canForward",
                      @"video canCopy", @"video canEdit", @"video canReply", @"video canGetInfo",
                      @"video canLiveText", @"video canAddToStory", @"video canAddToAlbum",
                      @"video canShareSheet"]),
                  PSGPath(@"menu", @[@"menu canShare", @"menu canForward", @"menu canCopy"]),
                  PSGPath(@"open chat", @[@"open chat"]),
                  PSGPath(@"forwarding", @[@"forward media"])],
                @"Opened a locked action %@",
                PSGByScreen(@[PSGScreenPhoto, PSGScreenVideo], @"Nothing was locked on the photo"),
                [PSGGates(@"LSMediaViewController", @[@"canSaveMedia", @"canShareMedia",
                    @"canForwardMedia", @"canCopyMedia", @"canEditMedia", @"canReplyMedia",
                    @"canGetInfo", @"canShowLiveText", @"canMediaAddToStory",
                    @"canMediaAddToSharedAlbum", @"canOpenUnifiedShareSheet"])
                    arrayByAddingObjectsFromArray:
                 [PSGGates(@"LSMediaVideoViewController", @[@"canSaveMedia", @"canShareMedia",
                    @"canForwardMedia", @"canCopyMedia"]) arrayByAddingObjectsFromArray:
                 [PSGGates(@"LSThreadMediaViewerBucketViewController", @[@"canShareMedia",
                    @"canForwardMedia", @"canCopyMedia"]) arrayByAddingObjectsFromArray:
                  @[@[@"LSMediaViewController", @"forwardMedia", @"m"],
                    @[@"LSMediaViewController", @"shareMedia", @"m"],
                    @[@"LSMediaPhotoViewController", @"_config", @"i"],
                    @[@"LSMediaVideoViewController", @"_config", @"i"],
                    @[@"LSMediaViewController", @"_mediaContentVC", @"i"],
                    @[@"LSMediaViewController", @"_mediaLoadFailed", @"i"],
                    @[page, @"_currentMediaVC", @"i"],
                    @[page, @"canOpenMetaAIChat", @"m"], @[page, @"_openChatButtonTapped", @"m"],
                    @[page, @"_threadViewContext", @"i"], @[page, @"_messageId", @"i"],
                    @[page, @"_context", @"i"], @[page, @"_delegate", @"i"],
                    @[@"LSThreadMediaViewerContentController", @"dismissViewer", @"m"],
                    @[@"LSRTCNavigateToThreadHelper", @"showThreadViewControllerForNavigationDestination:"
                       "navigationCoordinator:authDataContext:completion:", @"c"],
                    @[@"LightSpeedCore", @"LSThreadQueryKeyCreate", @"s"],
                    @[@"LightSpeedCore", @"MSGThreadNavigationDestinationDeprecatedThreadQueryKeyCreate", @"s"],
                    @[@"LSMediaPhotoViewController", @"_mediaList", @"i"],
                    @[@"LSMediaPhotoViewController", @"_mediaId", @"i"],
                    @[@"LSMediaVideoViewController", @"_mediaList", @"i"],
                    @[@"LSMediaVideoViewController", @"_mediaId", @"i"]]]]]),
            PSGOption(@"Media", @"Save button", PRMKeySaveButton,
                @[@"PSGSave.x", @"PSGMedia.x"],
                @[PSGPathOn(PSGScreenPhoto, @"photo", @[@"save photo"]),
                  PSGPathOn(PSGScreenVideo, @"video", @[@"save video"]),
                  PSGPathOn(PSGScreenProfile, @"profile photo", @[@"save profile"]),
                  PSGPath(@"saving", @[@"save media"])],
                @"Placed or used the button %@",
                PSGByScreen(@[PSGScreenProfile], @"The profile photo did not load"),
                @[@[@"LSMediaPhotoViewController", @"_networkImageView", @"i"],
                  @[@"LSMediaVideoViewController", @"_videoPlayerView", @"i"],
                  @[@"_TtC33LSThreadProfilePictureViewerSwift30LSProfilePictureViewController", @"", @"k"],
                  @[@"LSMediaVideoViewController",
                    @"saveMediaWithDownloadProgressBlock:completionBlock:", @"m"],
                  @[page, @"isMediaManagerViewerMedia", @"m"], @[page, @"_mediaConfig", @"i"],
                  @[page, @"_threadMediaViewerConfig", @"i"],
                  @[page, @"_installedRightBarButtonItemsSignature", @"i"]]),
            PSGOption(@"Media", @"Reveal covered photos", PRMKeyRevealCensored,
                @[@"PSGMedia.x", @"PSGVideo.x", @"PSGRebind.m"],
                @[PSGPath(@"photo", @[@"photo censored"]),
                  PSGPath(@"viewer", @[@"censored"]),
                  PSGPath(@"video", @[@"video censored"]),
                  PSGPath(@"blur in a chat", @[@"chat blur"]),
                  PSGPath(@"tap to see", @[@"chat blur tap"]),
                  PSGPath(@"sensitive photo check", @[@"sensitive check"]),
                  PSGPathSeen(@"direct check", @[], @[@"direct check"])],
                @"Kept photos uncovered %@",
                PSGByUse(@"open a covered photo"),
                @[@[@"LSMediaPhotoViewController", @"isContentCensored", @"m"],
                  @[@"LSMediaViewController", @"isContentCensored", @"m"],
                  @[@"LSMediaVideoViewController", @"isContentCensored", @"m"],
                  @[@"MSGThreadInterventionsThreadScopedPlugin",
                    @"MSGMediaBlurViewProvider_MSGShouldEnableBlurMedia:", @"m"],
                  @[@"MSGThreadInterventionsThreadScopedPlugin", blurTap, @"m"],
                  @[nudityCheck, @"isODNCTurnedOnAndEligible", @"m"],
                  @[nudityCheck, @"newWithMailbox:", @"c"],
                  @[@"MBAMailbox", @"userSafetySettingsService", @"m"]]),
            PSGOption(@"Media", @"Replay View once", PRMKeyViewOnce,
                @[@"PSGMedia.x"],
                @[PSGPath(@"photo", @[@"view once"]),
                  PSGPath(@"viewer", @[@"view once bucket"]),
                  PSGPath(@"older viewer", @[@"view once viewer"])],
                @"Kept a View once photo %@",
                PSGByUse(@"open a View once photo"),
                @[@[@"LSMediaViewController", @"markViewOnceMessageAsOpened:", @"m"],
                  @[@"LSThreadMediaViewerBucketViewController", @"_didMarkAsRead", @"i"],
                  @[@"LSThreadMediaViewerBucketViewController", @"didDisplayBucket", @"m"],
                  @[@"LSThreadMediaViewerBucketViewController",
                    @"mediaViewController:loadedWithContentView:actualContentSize:", @"m"],
                  @[@"MSGEphemeralMediaViewController",
                    @"_updateSeenStatusStoreForCurrentMedia", @"m"]]),
            PSGOption(@"Media", @"Loop videos", PRMKeyLoopVideos,
                @[@"PSGVideo.x"],
                @[PSGPathOn(PSGScreenVideo, @"opening", @[@"video appeared"]),
                  PSGPath(@"end", @[@"video playDidEnd"]),
                  PSGPath(@"loop setting", @[@"video loop setting"])],
                @"Set a video to loop %@",
                PSGByScreen(@[PSGScreenVideo], @"The video did not start"),
                @[@[@"LSMediaVideoViewController", @"playDidEnd", @"m"],
                  @[@"LSMediaVideoViewController", @"mediaVideoControlsView:didToggleLoop:", @"m"],
                  @[@"LSMediaViewerVideoSettings", @"isAutoLoopEnabledForMailbox:config:", @"c"]]),
            PSGOption(@"Media", @"Start videos with sound", PRMKeySoundOnOpen,
                @[@"PSGPlayback.x"],
                PSGOnePath(@[@"sound on open"]),
                @"Unmuted a video %@",
                PSGByScreen(@[PSGScreenVideo], @"The video had its sound on already"),
                @[@[@"LSThreadMediaViewerContentController", @"isAudioMuted", @"m"]]),
            PSGOption(@"Media", @"Speed up videos", PRMKeySpeed,
                @[@"PSGPlayback.x"],
                PSGOnePath(@[@"speed"]),
                @"Sped up a video %@",
                PSGByScreen(@[PSGScreenVideo], @"The video did not start"),
                @[@[@"LSVideoPlayerView", @"setState:", @"m"],
                  @[@"LSVideoPlayerView", @"setRate:callsite:", @"m"],
                  @[@"LSMediaVideoViewController", @"_mediaId", @"i"],
                  @[@"LSMediaVideoViewController", @"_videoControlsView", @"i"],
                  @[@"LSMediaVideoExtendedControlsView", @"_currentPlaybackSpeed", @"i"],
                  @[@"LSMediaVideoExtendedControlsView", @"_settingsButton", @"i"]]),

            PSGOption(@"Meta AI", @"Hide Meta AI in search", PRMKeyHideMetaAI,
                @[@"PSGSearchBar.x"],
                @[PSGPath(@"icons", @[@"search ask", @"search left icon", @"search right icon",
                      @"search voice icon", @"search button"]),
                  PSGPath(@"suggestions", @[@"search snippet", @"search prompts", @"search typeahead",
                      @"search suggested bots"]),
                  PSGPath(@"results", @[@"search bots", @"search bot results", @"search local bots"])],
                @"Refused Meta AI in search %@",
                PSGByScreen(@[PSGScreenSearch], @"No Meta AI in your search"),
                [[PSGGates(@"MSGUniversalSearchMobileConfigManager", searchGates)
                    arrayByAddingObjectsFromArray:PSGGates(searchSettings, searchGates)]
                    arrayByAddingObjectsFromArray:
                @[@[@"MSGMetaAiEntrypointExperimentsUtils",
                    @"enableAskMetaAISearchBarButtonWithMailbox:", @"c"],
                  @[@"MSGMetaAiEntrypointExperimentsUtils",
                    @"enableUniversalSearchSnippetWithMailbox:", @"c"],
                  @[@"MSGMetaAiEntrypointExperimentsUtils",
                    @"shouldShowLeftSearchEntrypointWithMailbox:", @"c"],
                  @[@"MSGMetaAiEntrypointExperimentsUtils",
                    @"shouldShowRightSearchEntrypointWithMailbox:", @"c"],
                  @[@"MSGMetaAiEntrypointExperimentsUtils",
                    @"shouldShowVoiceModeEntrypointWithMailbox:", @"c"]]]),
            PSGOption(@"Meta AI", @"Hide Meta AI button", PRMKeyHideMetaAIButton,
                @[@"PSGScreens.x", @"PSGInbox.x", @"PRMSuppress.m", @"PSGTabBar.x"],
                @[PSGPath(@"chat list", @[
                      [@"suppressed " stringByAppendingString:PRMKeyHideMetaAIButton]]),
                  PSGPathSeen(@"tab bar", @[], @[@"meta ai seat"])],
                @"Removed the button %@",
                PSGByScreen(@[PSGScreenChats], @"No Meta AI button in the chat list"),
                @[@[@"MSGMetaAIFAB.MSGMetaAIFABViewController", @"", @"k"],
                  @[@"MSGMuseTabPlugin.MSGMuseFABViewController", @"", @"k"],
                  @[@"MSGMuseFABFloatingNavSlotInstaller",
                    @"installInTabBarController:canShowMuseFABInline:matchesFloatingNav:makeMuseFAB:",
                    @"c"]]),
            PSGOption(@"Meta AI", @"Hide Meta AI in media menu", PRMKeyHideMetaAIMedia,
                @[@"PSGMedia.x"],
                @[PSGPath(@"open chat", @[@"meta ai media"]),
                  PSGPath(@"description", @[@"meta ai describe"]),
                  PSGPath(@"editing", @[@"meta ai edit"])],
                @"Removed Meta AI %@",
                PSGByScreen(@[PSGScreenPhoto], @"No Meta AI offered on the photo"),
                @[@[@"LSThreadMediaViewerBucketViewController", @"canOpenMetaAIChat", @"m"],
                  @[@"LSThreadMediaViewerBucketViewController", @"canGenerateAltText", @"m"],
                  @[@"LSMediaViewController", @"canMediaEditWithAi", @"m"]]),

            PSGOption(@"Tab bar", @"Liquid Glass", PRMKeyGlassTabBar,
                @[@"PSGTabBar.x"],
                @[PSGPath(@"tab bar", @[@"native tab bar"]),
                  PSGPathSeen(@"between screens", @[], @[@"tab bar picture"])],
                @"Swapped in the glass tab bar",
                PSGByScreen(@[PSGScreenChats], @"The tab bar was not on screen"),
                @[@[tabBar, @"items", @"m"], @[tabBar, @"viewForItem:", @"m"],
                  @[tabButton, @"setSelected:", @"m"], @[tabButton, @"item", @"i"],
                  @[tabButton, @"iconImageView", @"i"], @[tabButton, @"avatarView", @"i"],
                  @[@"MDSPushTransitionAnimator", @"animateTransition:", @"m"],
                  @[@"MDSPushTransitionAnimator", @"interruptibleAnimatorForTransition:", @"m"],
                  @[@"MDSPushTransitionAnimator", @"startInteractiveTransition:", @"m"],
                  @[@"MDSPushTransitionAnimator", @"_tabbarSnapshotView", @"i"],
                  @[@"UIViewController", @"mds_tabBarController", @"m"],
                  @[@"_TtC25MDSModernTabBarController25MDSModernTabBarController", @"tabBar", @"m"]]),
            PSGOption(@"Tab bar", @"Unread badge", PRMKeyUnreadCount,
                @[@"PSGTabBar.x"],
                PSGOnePath(@[@"tab count"]),
                @"Marked a tab as unread %@",
                PSGByScreen(@[PSGScreenChats], @"Nothing unread to show"),
                @[@[@"MDSTabBarItem", @"setProps:", @"m"], @[tabButton, @"badgeView", @"i"],
                  @[@"_TtC15MDSModernTabBar24MDSModernTabBarBadgeView", @"label", @"i"]]),
        ];
    });

    // The tabs this account has, as the Hidden tabs screen lists them.
    NSArray *tabNeeds = @[@[tabBar, @"didTapButton:", @"m"], @[tabBar, @"didPress:", @"m"],
                          @[tabBar, @"items", @"m"],
                          @[@"MDSTabBarItem", @"accessibilityIdentifier", @"m"]];
    NSMutableArray *all = [options mutableCopy];
    for (NSArray<NSString *> *tab in PSGTabs()) {
        [all addObject:PSGOption(@"Hidden tabs", tab[0], tab[2], @[@"PSGTabBar.x"],
                                 PSGOnePath(@[[kPSGTabProof stringByAppendingString:tab[2]]]), @"Removed the tab",
                                 PSGByScreen(@[PSGScreenChats], @"The tab was not in the bar"), tabNeeds)];
    }

    // No switch turns this one off: it is the way into these settings.
    [all addObject:PSGOption(@"Tools", @"Settings button", @"", @[@"PSGEntry.x"],
                             PSGOnePath(@[@"settings button"]),
                             @"Placed the button %@",
                             PSGByScreen(@[PSGScreenSettings], @"Messenger's settings did not open"),
                             @[@[@"MSGSettingsViewController", @"", @"k"]])];
    return all;
}

#pragma mark - Verdicts

NSString *PSGMessengerVersion(void) {
    return [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"?";
}

// A need is a class, one of its members and the kind of member: m method, c class
// method, i ivar, k the class alone, l method of a class Messenger loads later.
// For C functions, s is one a framework provides and f one the tweak replaced.
static BOOL PSGIsPresent(NSArray<NSString *> *need) {
    NSString *member = need[1];
    NSString *kind = need[2];
    if ([kind isEqualToString:@"f"]) return PSGIsRebound(member);
    if ([kind isEqualToString:@"s"]) return dlsym(RTLD_DEFAULT, member.UTF8String) != NULL;

    Class cls = NSClassFromString(need[0]);
    if (cls == Nil) return [kind isEqualToString:@"l"];
    SEL selector = NSSelectorFromString(member);
    if ([kind isEqualToString:@"m"] || [kind isEqualToString:@"l"]) return [cls instancesRespondToSelector:selector];
    if ([kind isEqualToString:@"c"]) return [cls respondsToSelector:selector];
    if ([kind isEqualToString:@"i"]) return class_getInstanceVariable(cls, member.UTF8String) != NULL;
    return YES;
}

// Everything an option needs that this Messenger build no longer has.
static NSArray<NSString *> *PSGMissingRequirements(NSArray<NSArray<NSString *> *> *needs) {
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSArray<NSString *> *need in needs) {
        if (PSGIsPresent(need)) continue;
        NSString *name = [[NSString stringWithFormat:@"%@ %@", need[0], need[1]]
                          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        [missing addObject:name];
    }
    return missing;
}

static BOOL PSGIsProven(NSDictionary *option) {
    return PSGProofCount(PSGProofActed, option[@"proofs"]) + PSGProofCount(PSGProofReady, option[@"proofs"]) > 0;
}

// Whether Messenger came through that place, with the option on or off.
static BOOL PSGIsReached(NSDictionary *path) {
    return PSGProofCount(PSGProofAsked, path[@"marks"]) + PSGProofCount(PSGProofReady, path[@"marks"])
         + PSGProofCount(PSGProofActed, path[@"marks"]) > 0;
}

// The names of an option's places not seen yet: all of them, or those that one
// screen always brings.
static NSArray<NSString *> *PSGPathsLeft(NSDictionary *option, NSString *screen) {
    NSMutableArray<NSString *> *left = [NSMutableArray array];
    for (NSDictionary *path in option[@"paths"]) {
        if (screen != nil && ![path[@"screen"] isEqualToString:screen]) continue;
        if (!PSGIsReached(path)) [left addObject:path[@"name"]];
    }
    return left;
}

// "paths 1/2, not seen yet: video".
static NSString *PSGPathsNote(NSUInteger total, NSArray<NSString *> *left) {
    NSString *seen = [NSString stringWithFormat:@"paths %lu/%lu", (unsigned long)(total - left.count),
                                                (unsigned long)total];
    if (left.count == 0) return seen;
    return [seen stringByAppendingFormat:@", not seen yet: %@", [left componentsJoinedByString:@", "]];
}

// A place the check did not meet on the screen that always brings it, nil when
// there is none.
static NSString *PSGPathMissed(NSDictionary *option) {
    for (NSDictionary *path in option[@"paths"]) {
        NSString *screen = path[@"screen"];
        if (screen == nil || ![PSGProofScreen(screen) isEqualToString:@""] || PSGIsReached(path)) continue;
        return [NSString stringWithFormat:@"Shown: %@. Path not reached: %@", screen, path[@"name"]];
    }
    return nil;
}

// Why an option has no proof yet, from what the check met on its screens.
static NSString *PSGReasonNotTested(NSDictionary *option) {
    if (option[@"use"] != nil) return [@"Proven by use: " stringByAppendingString:option[@"use"]];
    NSString *closed = nil;
    for (NSString *screen in option[@"screens"]) {
        NSString *outcome = PSGProofScreen(screen);
        if (outcome == nil) continue;
        if (outcome.length == 0) return option[@"nothing"];
        closed = closed ?: outcome;
    }
    return closed ?: @"Not checked yet";
}

// Only the bell needs a word once proven: it finds its place in a chat before
// any message was there to silence.
static NSString *PSGStillToSee(NSDictionary *option) {
    if (![option[@"key"] isEqualToString:PRMKeySilencedChats]) return nil;
    return PSGProofCount(PSGProofActed, @[@"silence"]) > 0
        ? nil : @"The bell has its place. Silencing shows once a muted chat writes";
}

static NSString *PSGTimes(NSUInteger count) {
    return count == 1 ? @"once" : [NSString stringWithFormat:@"%lu times", (unsigned long)count];
}

static NSString *PSGEvidence(NSDictionary *option) {
    NSUInteger acted = PSGProofCount(PSGProofActed, option[@"proofs"]);
    NSUInteger ready = PSGProofCount(PSGProofReady, option[@"proofs"]);
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *done = option[@"done"];
    if (acted > 0) {
        [parts addObject:[done stringByReplacingOccurrencesOfString:@"%@" withString:PSGTimes(acted)]];
    }
    if (ready > 0) {
        [parts addObject:[@"while off, had something to change " stringByAppendingString:PSGTimes(ready)]];
    }
    return [parts componentsJoinedByString:@", "];
}

NSArray<PSGCheckResult *> *PSGCheckResults(void) {
    NSMutableArray *results = [NSMutableArray array];
    for (NSDictionary *option in PSGOptions()) {
        NSString *key = option[@"key"];
        PSGCheckResult *result = [[PSGCheckResult alloc] init];
        result.section = option[@"section"];
        result.title = option[@"title"];
        result.state = key.length == 0 ? @"Always on" : [PRMPrefs isEnabled:key] ? @"On" : @"Off";
        result.evidence = PSGEvidence(option);
        NSUInteger places = [option[@"paths"] count];
        if (places > 1) {
            NSArray<NSString *> *left = PSGPathsLeft(option, nil);
            result.paths = PSGPathsNote(places, left);
            result.pathsSeen = places - left.count;
        }

        NSArray<NSString *> *missing = PSGMissingRequirements(option[@"needs"]);
        NSString *failure = PSGProofFailure(option[@"proofs"]);
        NSString *missed = PSGPathMissed(option);
        NSUInteger bareTabs = [key isEqualToString:PRMKeyGlassTabBar] ? PSGTabsWithoutIcon() : 0;
        if (missing.count > 0) {
            result.verdict = PSGVerdictBroken;
            result.detail = [@"Missing: " stringByAppendingString:[missing componentsJoinedByString:@", "]];
        } else if (failure != nil) {
            result.verdict = PSGVerdictBroken;
            result.detail = failure;
        } else if (bareTabs > 0) {
            result.verdict = PSGVerdictBroken;
            result.detail = [NSString stringWithFormat:@"Tabs without an icon: %lu", (unsigned long)bareTabs];
        } else if (missed != nil) {
            result.verdict = PSGVerdictNotTested;
            result.detail = missed;
        } else if (PSGIsProven(option)) {
            result.verdict = PSGVerdictWorking;
            result.detail = PSGStillToSee(option);
        } else {
            result.verdict = PSGVerdictNotTested;
            result.detail = PSGReasonNotTested(option);
        }
        [results addObject:result];
    }
    return results;
}

NSUInteger PSGCheckCount(NSArray<PSGCheckResult *> *results, PSGVerdict verdict) {
    NSUInteger count = 0;
    for (PSGCheckResult *result in results) if (result.verdict == verdict) count++;
    return count;
}

NSArray<NSString *> *PSGCheckOwed(NSString *screen) {
    NSMutableArray<NSString *> *owed = [NSMutableArray array];
    for (NSDictionary *option in PSGOptions()) {
        NSString *title = option[@"title"];
        NSArray<NSString *> *left = PSGPathsLeft(option, screen);
        if ([option[@"screens"] containsObject:screen] && !PSGIsProven(option)) {
            [owed addObject:title];
        } else if (left.count > 0) {
            [owed addObject:[NSString stringWithFormat:@"%@ (%@)", title, [left componentsJoinedByString:@", "]]];
        }
    }
    return owed;
}

void PSGCheckArm(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                      object:nil queue:nil
                                                  usingBlock:^(NSNotification *note) { PSGProofSave(); }];

    NSMutableSet<NSString *> *stale = [NSMutableSet set];
    for (NSDictionary *option in PSGOptions()) {
        if (PSGProofSourcesChanged(option[@"files"])) [stale addObjectsFromArray:option[@"marks"]];
    }
    if (stale.count == 0) return;
    // The account's own tabs are not known this early, so all go together.
    BOOL tabs = PSGProofSourcesChanged(@[@"PSGTabBar.x"]);
    PSGProofForget(^BOOL(NSString *name) {
        return [stale containsObject:name] || (tabs && [name hasPrefix:kPSGTabProof]);
    });
}

#pragma mark - Copied report

static NSString *PSGMark(PSGVerdict verdict) {
    switch (verdict) {
        case PSGVerdictWorking: return @"[OK]";
        case PSGVerdictBroken: return @"[XX]";
        default: return @"[--]";
    }
}

NSString *PSGCheckReport(void) {
    NSArray<PSGCheckResult *> *results = PSGCheckResults();
    NSString *messenger = [NSString stringWithFormat:@"%@ (%@)", PSGMessengerVersion(),
                           [NSBundle mainBundle].infoDictionary[@"CFBundleVersion"] ?: @"?"];
    NSDateFormatter *day = [[NSDateFormatter alloc] init];
    day.dateStyle = NSDateFormatterMediumStyle;
    day.timeStyle = NSDateFormatterShortStyle;
    NSMutableString *text = [NSMutableString stringWithFormat:
        @"PrimeSenger %@ \u00b7 Messenger %@ \u00b7 iOS %@\n%lu broken \u00b7 %lu not tested \u00b7 %lu working\n"
        "Counting since %@ \u00b7 this build since %@\n",
        @PRIMESENGER_VERSION, messenger, [UIDevice currentDevice].systemVersion,
        (unsigned long)PSGCheckCount(results, PSGVerdictBroken),
        (unsigned long)PSGCheckCount(results, PSGVerdictNotTested),
        (unsigned long)PSGCheckCount(results, PSGVerdictWorking),
        [day stringFromDate:PSGProofSince(NO)], [day stringFromDate:PSGProofSince(YES)]];

    NSString *section = nil;
    for (PSGCheckResult *result in results) {
        if (![result.section isEqualToString:section]) {
            section = result.section;
            [text appendFormat:@"\n%@\n", section];
        }
        [text appendFormat:@"%@ %@ \u00b7 %@", PSGMark(result.verdict), result.title, result.state];
        if (result.detail.length > 0) [text appendFormat:@" \u00b7 %@", result.detail];
        if (result.evidence.length > 0) [text appendFormat:@" \u00b7 %@", result.evidence];
        if (result.paths != nil) [text appendFormat:@" \u00b7 %@", result.paths];
        [text appendString:@"\n"];
    }

    [text appendFormat:@"\n--- last check ---\n%@\n", [PSGProofJournal() componentsJoinedByString:@"\n"]];
    [text appendFormat:@"\n--- counts ---\n%@", PSGProofCountsText()];
    NSString *log = [PRMDebug logText];
    if (log.length > 0) [text appendFormat:@"\n--- log ---\n%@\n", log];
    return text;
}

#endif
