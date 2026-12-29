#import "PSGProofs.h"

#if PRIMESENGER_DEBUG

#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <string.h>

// Outside the prefix of the settings, so a backup or a reset leaves it alone.
static NSString *const kPSGStore = @"primesenger_proofs";

// How long new counts wait before they are written.
static const NSTimeInterval kPSGSaveDelay = 5.0;

static NSMutableDictionary<NSString *, id> *gStore = nil;
static BOOL gSaving = NO;
static NSSet<NSString *> *gChanged = nil;
static BOOL gAllChanged = NO;
static NSString *gStaged = nil;

#pragma mark - What this is

// The identity the linker gives a binary, the same however it is signed.
static NSString *PSGBinaryIdentity(const struct mach_header *header) {
    if (header == NULL || header->magic != MH_MAGIC_64) return @"?";
    const uint8_t *next = (const uint8_t *)header + sizeof(struct mach_header_64);
    for (uint32_t index = 0; index < header->ncmds; index++) {
        const struct load_command *command = (const struct load_command *)next;
        if (command->cmd == LC_UUID) {
            const uint8_t *uuid = ((const struct uuid_command *)command)->uuid;
            return [[NSUUID alloc] initWithUUIDBytes:uuid].UUIDString;
        }
        next += command->cmdsize;
    }
    return @"?";
}

static NSString *PSGMessengerIdentity(void) {
    const struct mach_header *header = _dyld_get_image_header(0);
    for (uint32_t index = 0; index < _dyld_image_count(); index++) {
        const char *path = _dyld_get_image_name(index);
        const char *name = path != NULL ? strrchr(path, '/') : NULL;
        if (name != NULL && strcmp(name, "/LightSpeedCore") == 0) header = _dyld_get_image_header(index);
    }
    return PSGBinaryIdentity(header);
}

static NSString *PSGBuildIdentity(void) {
    Dl_info info = {0};
    if (dladdr((const void *)&PSGProofNote, &info) == 0) return @"?";
    return PSGBinaryIdentity((const struct mach_header *)info.dli_fbase);
}

// A mark of what each source file holds, written by the build.
static NSDictionary<NSString *, NSString *> *PSGSourcePrints(void) {
    return @{
#if __has_include("PSGSourcePrints.inc")
#include "PSGSourcePrints.inc"
#endif
    };
}

#pragma mark - The store

static NSMutableDictionary *PSGCopy(id stored) {
    return [stored isKindOfClass:[NSDictionary class]] ? [stored mutableCopy] : [NSMutableDictionary dictionary];
}

// Reads what was kept, and starts over on another version of Messenger.
static void PSGLoad(void) {
    if (gStore != nil) return;
    NSMutableDictionary *store = PSGCopy([[NSUserDefaults standardUserDefaults] dictionaryForKey:kPSGStore]);
    NSString *messenger = PSGMessengerIdentity();
    NSString *build = PSGBuildIdentity();

    if (![store[@"messenger"] isEqual:messenger]) {
        store = [@{@"messenger": messenger, @"build": build, @"since": [NSDate date], @"due": @YES} mutableCopy];
    } else if (![store[@"build"] isEqual:build]) {
        NSDictionary *before = store[@"prints"];
        NSDictionary *now = PSGSourcePrints();
        NSMutableSet<NSString *> *changed = [NSMutableSet set];
        for (NSString *file in now) {
            if (![before[file] isEqual:now[file]]) [changed addObject:file];
        }
        gChanged = changed;
        gAllChanged = now.count == 0;
        store[@"build"] = build;
        store[@"build since"] = [NSDate date];
        [store removeObjectForKey:@"screens"];
    }
    store[@"prints"] = PSGSourcePrints();
    store[@"counts"] = PSGCopy(store[@"counts"]);
    store[@"failures"] = PSGCopy(store[@"failures"]);
    store[@"screens"] = PSGCopy(store[@"screens"]);
    gStore = store;
}

// Every use of the store goes through here, whatever the thread.
static void PSGWithStore(void (^work)(NSMutableDictionary *store)) {
    static NSObject *guard = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ guard = [[NSObject alloc] init]; });
    @synchronized (guard) {
        PSGLoad();
        work(gStore);
    }
}

// Written outside the store's guard: Messenger hears about the write, and what
// it does then may come back here from another thread.
void PSGProofSave(void) {
    __block NSMutableDictionary *kept = nil;
    PSGWithStore(^(NSMutableDictionary *store) {
        gSaving = NO;
        kept = [store mutableCopy];
        for (NSString *part in @[@"counts", @"failures", @"screens"]) kept[part] = [store[part] copy];
    });
    [[NSUserDefaults standardUserDefaults] setObject:kept forKey:kPSGStore];
}

// One write for a burst of changes.
static void PSGSaveSoon(void) {
    if (gSaving) return;
    gSaving = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPSGSaveDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ PSGProofSave(); });
}

#pragma mark - Counts

void PSGProofNote(PSGProofKind kind, NSString *name) {
    if (name.length == 0) return;
    PSGWithStore(^(NSMutableDictionary *store) {
        NSMutableDictionary *counts = store[@"counts"];
        NSMutableArray<NSNumber *> *count = [counts[name] mutableCopy] ?: [@[@0, @0, @0] mutableCopy];
        count[(NSUInteger)kind] = @(count[(NSUInteger)kind].unsignedIntegerValue + 1);
        counts[name] = count;
        PSGSaveSoon();
    });
}

void PSGProofFail(NSString *name, NSString *detail) {
    if (name.length == 0) return;
    PSGWithStore(^(NSMutableDictionary *store) {
        store[@"failures"][name] = detail;
        PSGSaveSoon();
    });
}

NSUInteger PSGProofCount(PSGProofKind kind, NSArray<NSString *> *names) {
    __block NSUInteger total = 0;
    PSGWithStore(^(NSMutableDictionary *store) {
        for (NSString *name in names) {
            NSArray<NSNumber *> *count = store[@"counts"][name];
            if (count.count == 3) total += count[(NSUInteger)kind].unsignedIntegerValue;
        }
    });
    return total;
}

NSString *PSGProofFailure(NSArray<NSString *> *names) {
    __block NSString *failure = nil;
    PSGWithStore(^(NSMutableDictionary *store) {
        for (NSString *name in names) failure = failure ?: store[@"failures"][name];
    });
    return failure;
}

NSString *PSGProofCountsText(void) {
    NSMutableString *text = [NSMutableString string];
    PSGWithStore(^(NSMutableDictionary *store) {
        NSDictionary<NSString *, NSArray<NSNumber *> *> *counts = store[@"counts"];
        for (NSString *name in [counts.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            NSArray<NSNumber *> *count = counts[name];
            if (count.count != 3) continue;
            [text appendFormat:@"%@  asked %@, ready %@, acted %@\n", name, count[0], count[1], count[2]];
        }
    });
    return text;
}

#pragma mark - A new build

BOOL PSGProofSourcesChanged(NSArray<NSString *> *files) {
    __block BOOL changed = NO;
    PSGWithStore(^(NSMutableDictionary *store) {
        changed = gAllChanged || [gChanged intersectsSet:[NSSet setWithArray:files]];
    });
    return changed;
}

void PSGProofForget(BOOL (^matches)(NSString *name)) {
    PSGWithStore(^(NSMutableDictionary *store) {
        for (NSString *part in @[@"counts", @"failures"]) {
            NSMutableDictionary *kept = store[part];
            for (NSString *name in kept.allKeys) if (matches(name)) [kept removeObjectForKey:name];
        }
        PSGSaveSoon();
    });
}

#pragma mark - The check

void PSGProofSetScreen(NSString *screen, NSString *outcome) {
    PSGWithStore(^(NSMutableDictionary *store) {
        store[@"screens"][screen] = outcome ?: @"";
        PSGSaveSoon();
    });
}

NSString *PSGProofScreen(NSString *screen) {
    __block NSString *outcome = nil;
    PSGWithStore(^(NSMutableDictionary *store) { outcome = store[@"screens"][screen]; });
    return outcome;
}

void PSGProofStage(NSString *name) {
    PSGWithStore(^(NSMutableDictionary *store) { gStaged = [name copy]; });
}

BOOL PSGProofIsStaged(NSString *name) {
    __block BOOL staged = NO;
    PSGWithStore(^(NSMutableDictionary *store) { staged = [gStaged isEqualToString:name]; });
    return staged;
}

void PSGProofSetJournal(NSArray<NSString *> *lines) {
    PSGWithStore(^(NSMutableDictionary *store) {
        store[@"journal"] = [lines copy];
        PSGSaveSoon();
    });
}

NSArray<NSString *> *PSGProofJournal(void) {
    __block NSArray<NSString *> *lines = nil;
    PSGWithStore(^(NSMutableDictionary *store) { lines = store[@"journal"]; });
    return lines ?: @[];
}

BOOL PSGProofCheckIsDue(void) {
    __block BOOL due = NO;
    PSGWithStore(^(NSMutableDictionary *store) { due = [store[@"due"] boolValue]; });
    return due;
}

void PSGProofCheckDone(void) {
    PSGWithStore(^(NSMutableDictionary *store) {
        [store removeObjectForKey:@"due"];
        PSGSaveSoon();
    });
}

NSDate *PSGProofSince(BOOL build) {
    __block NSDate *since = nil;
    PSGWithStore(^(NSMutableDictionary *store) {
        since = store[build ? @"build since" : @"since"] ?: store[@"since"];
    });
    return since;
}

void PSGProofClear(void) {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kPSGStore];
    PSGWithStore(^(NSMutableDictionary *store) {
        gStore = nil;
        PSGLoad();
    });
    PSGProofSave();
}

#endif
