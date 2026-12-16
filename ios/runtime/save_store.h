#import <Foundation/Foundation.h>
#include <stdio.h>
#include <sys/stat.h>
#include <fcntl.h>

// Only accept regular save files and directories inside the selected snapshot.
static BOOL saveDirectory(NSString *path) {
    struct stat info;
    return lstat(path.fileSystemRepresentation, &info) == 0 && S_ISDIR(info.st_mode);
}

static BOOL validSave(NSString *directory) {
    if (!saveDirectory(directory)) return NO;
    BOOL hasData = NO;
    for (NSString *relative in [NSFileManager.defaultManager enumeratorAtPath:directory]) {
        NSString *path = [directory stringByAppendingPathComponent:relative];
        struct stat info;
        if (lstat(path.fileSystemRepresentation, &info)) return NO;
        if (S_ISDIR(info.st_mode)) continue;
        if (!S_ISREG(info.st_mode)) return NO;
        if (info.st_size && ([relative.pathExtension.lowercaseString isEqual:@"dat"] || [relative.lastPathComponent isEqual:@"profile.bin"])) hasData = YES;
    }
    return hasData;
}

static NSString *snapshotName(void) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.dateFormat = @"yyyy-MM-dd HH.mm.ss";
    NSString *suffix = [NSUUID.UUID.UUIDString substringToIndex:6];
    return [NSString stringWithFormat:@"%@ %@", [format stringFromDate:NSDate.date], suffix];
}

static BOOL copySave(NSString *source, NSString *destination) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *parent = destination.stringByDeletingLastPathComponent;
    if (!validSave(source)) return NO;
    if (![fm createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    if (!saveDirectory(parent)) return NO;
    NSString *temp = [parent stringByAppendingPathComponent:[@"." stringByAppendingString:NSUUID.UUID.UUIDString]];
    BOOL success = [fm copyItemAtPath:source toPath:temp error:nil] && validSave(temp) &&
                   [fm moveItemAtPath:temp toPath:destination error:nil];
    if (!success) [fm removeItemAtPath:temp error:nil];
    return success;
}

// Developer mode refuses to create a profile from scratch. Seed only missing
// profile folders, never checkpoints, and never move the original.
static void seedProfiles(NSString *original, NSString *modded) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (!saveDirectory(original)) return;
    for (NSString *player in [fm contentsOfDirectoryAtPath:original error:nil]) {
        if (!player.length || [player rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) continue;
        NSString *source = [original stringByAppendingPathComponent:player];
        if (!saveDirectory(source)) continue;
        NSString *target = [[modded stringByAppendingPathComponent:player] stringByAppendingPathComponent:@"PROFILE"];
        if ([fm fileExistsAtPath:target]) continue;
        copySave([source stringByAppendingPathComponent:@"PROFILE"], target);
    }
}

static BOOL restoreSave(NSString *live, NSString *store, NSString *name) {
    if (!name.length || [name hasPrefix:@"."] || ![name isEqual:name.lastPathComponent]) return NO;
    NSString *source = [store stringByAppendingPathComponent:name];
    NSString *parent = live.stringByDeletingLastPathComponent;
    NSString *staged = [parent stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (!saveDirectory(store) || !copySave(source, staged)) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:live]) {
        if ([fm moveItemAtPath:staged toPath:live error:nil]) return YES;
    } else {
        // Never alter the live directory unless a recoverable backup exists first.
        NSString *backup = [store stringByAppendingPathComponent:snapshotName()];
        if (copySave(live, backup) &&
            renameatx_np(AT_FDCWD, staged.fileSystemRepresentation, AT_FDCWD, live.fileSystemRepresentation, RENAME_SWAP) == 0) {
            [fm removeItemAtPath:staged error:nil];
            return YES;
        }
    }
    [fm removeItemAtPath:staged error:nil];
    return NO;
}

// Compare game timestamps. File modification times can change during a restore.
static NSDate *latestCheckpoint(NSString *directory) {
    if (!saveDirectory(directory)) return nil;
    NSDate *latest = nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *relative in [fm enumeratorAtPath:directory]) {
        if (![relative.lastPathComponent isEqual:@"game.details"]) continue;
        NSString *path = [directory stringByAppendingPathComponent:relative];
        struct stat info;
        if (lstat(path.fileSystemRepresentation, &info) || !S_ISREG(info.st_mode) || info.st_size > 65536) continue;
        NSString *details = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        for (NSString *line in [details componentsSeparatedByString:@"\n"]) {
            if (![line hasPrefix:@"date="]) continue;
            long long timestamp = [line substringFromIndex:5].longLongValue;
            if (timestamp <= 0) continue;
            NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
            if (!latest || [date compare:latest] == NSOrderedDescending) latest = date;
        }
    }
    return latest;
}
