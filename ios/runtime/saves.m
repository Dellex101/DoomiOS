#import "options.h"
#import "save_store.h"
#import <mach-o/ldsyms.h>
#import <mach-o/loader.h>

static NSString *profile = @"Original";

static NSString *profilePath(NSString *data) {
    NSString *relative = [NSString stringWithFormat:@"Library/Application Support/%@/c/users/Player/Saved Games/id Software/DOOM/base/savegame.user", data];
    return [NSHomeDirectory() stringByAppendingPathComponent:relative];
}

static NSString *savePath(BOOL modded) {
    if (!modded) return profilePath(@"doom-recomp");
    return profilePath([profile isEqual:@"Assists"] ? @"doom-assists" : @"doom-modded");
}

static NSString *const keepAssists = @"keepAssistsSaves";

void doom_choose_profile(BOOL assisted, void (^start)(BOOL)) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    if (assisted) {
        [prefs setBool:YES forKey:keepAssists];
        start(YES);
        return;
    }
    if (doom_mod_active() || [prefs objectForKey:keepAssists]) {
        start(!doom_mod_active() && [prefs boolForKey:keepAssists]);
        return;
    }
    // Older builds could silently return to Original after a temporary assist session.
    NSDate *recent = latestCheckpoint(profilePath(@"doom-assists"));
    NSDate *original = latestCheckpoint(profilePath(@"doom-recomp"));
    if (!recent || (original && [recent compare:original] != NSOrderedDescending)) {
        start(NO);
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *when = [NSDateFormatter localizedStringFromDate:recent dateStyle:NSDateFormatterShortStyle
                                                        timeStyle:NSDateFormatterShortStyle];
        NSString *message = [NSString stringWithFormat:@"Your newer checkpoint is in Assists (%@). Choose which saves to keep using. Gameplay assists stay off. You can switch in Save manager.", when];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Choose campaign saves"
            message:message preferredStyle:UIAlertControllerStyleAlert];
        for (NSString *name in @[@"Assists", @"Original"]) {
            [alert addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                BOOL selected = [name isEqual:@"Assists"];
                [prefs setBool:selected forKey:keepAssists];
                start(selected);
            }]];
        }
        [cocoa_ios_root() presentViewController:alert animated:YES completion:nil];
    });
}

static NSString *storePath(void) {
    NSString *store = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Save Backups"];
    return [store stringByAppendingPathComponent:profile];
}

static NSString *restoreKey(void) {
    return [@"restore" stringByAppendingString:profile];
}

static NSString *buildID(void) {
    const struct mach_header_64 *header = &_mh_execute_header;
    const struct load_command *command = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        if (command->cmd == LC_UUID) {
            const struct uuid_command *identifier = (const void *)command;
            return [[NSUUID alloc] initWithUUIDBytes:identifier->uuid].UUIDString;
        }
        command = (const void *)((const char *)command + command->cmdsize);
    }
    return nil;
}

static NSArray *snapshots(void) {
    NSMutableArray *names = [NSMutableArray array];
    NSString *store = storePath();
    if (saveDirectory(store)) {
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:store error:nil]) {
            if ([name hasPrefix:@"."]) continue;
            if (saveDirectory([store stringByAppendingPathComponent:name])) [names addObject:name];
        }
    }
    return [names sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator.allObjects;
}

void doom_manage_saves(BOOL assists) {
    if (assists) profile = @"Assists";
    else if (doom_mod_active()) profile = @"Modded";
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *live = savePath(![profile isEqual:@"Original"]);
    NSString *key = [@"lastBuild-" stringByAppendingString:profile];
    NSString *version = buildID();
    // Snapshot the entire slot and all companion files before this build starts the game.
    if (version && ![version isEqual:[prefs stringForKey:key]]) {
        NSString *label = [snapshotName() stringByAppendingString:@" before update"];
        if (!validSave(live) || copySave(live, [storePath() stringByAppendingPathComponent:label])) {
            [prefs setObject:version forKey:key];
        } else {
            doom_message(@"Backup failed", @"Check storage before saving new progress.");
        }
    }
    if (assists || doom_mod_active()) seedProfiles(savePath(NO), live);
    NSString *pending = [prefs stringForKey:restoreKey()];
    if (!pending.length) return;
    [prefs removeObjectForKey:restoreKey()];
    if (restoreSave(live, storePath(), pending)) {
        doom_message(@"Save restored", pending);
    } else {
        doom_message(@"Restore failed", @"The current saves were left in place. Check the backup and available storage.");
    }
}

static void confirmRestore(NSString *name) {
    NSString *detail = [NSString stringWithFormat:
        @"Restore %@ on the next launch of this profile? All current slots and the profile will be backed up first. Progress after this request will also be replaced.", name];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Restore all saves?"
                                                                  message:detail preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Restore next launch" style:UIAlertActionStyleDestructive
                                           handler:^(UIAlertAction *action) {
        [NSUserDefaults.standardUserDefaults setObject:name forKey:restoreKey()];
    }]];
    [cocoa_ios_root() presentViewController:alert animated:YES completion:nil];
}

UIMenu *doom_save_menu(void) {
    NSMutableArray *items = [NSMutableArray array];
    UIAction *keep = doom_toggle(@"Use Assists saves with assists off", keepAssists);
    keep.subtitle = @"Applies after restart with no mod selected";
    [items addObject:keep];
    UIAction *backup = doom_action(@"Back up all slots", ^{
        NSString *name = snapshotName();
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            if (copySave(savePath(![profile isEqual:@"Original"]), [storePath() stringByAppendingPathComponent:name])) {
                doom_message(@"Backup created", [@"Files → DOOM → Save Backups → " stringByAppendingString:[storePath().lastPathComponent stringByAppendingPathComponent:name]]);
            } else {
                doom_message(@"No backup created", @"Check for a saved profile and available space.");
            }
        });
    });
    backup.subtitle = @"Pause first and wait for saving to finish";
    [items addObject:backup];
    NSString *pending = [NSUserDefaults.standardUserDefaults stringForKey:restoreKey()];
    if (pending.length) {
        UIAction *cancel = doom_action(@"Cancel pending restore", ^{
            [NSUserDefaults.standardUserDefaults removeObjectForKey:restoreKey()];
        });
        cancel.subtitle = pending;
        [items addObject:cancel];
    }
    NSMutableArray *restore = [NSMutableArray array];
    for (NSString *name in snapshots()) {
        [restore addObject:doom_action(name, ^{ confirmRestore(name); })];
    }
    if (restore.count) [items addObject:[UIMenu menuWithTitle:@"Restore backup" children:restore]];
    [items addObject:doom_action(@"Import or export in Files", ^{
        [NSFileManager.defaultManager createDirectoryAtPath:storePath() withIntermediateDirectories:YES attributes:nil error:nil];
        doom_message(@"Save Backups", @"In Files → On My iPhone → DOOM → Save Backups, open Original, Modded or Assists and copy a complete dated folder out or back in. Keep the numbered player folder inside. Open this menu again to refresh.");
    })];
    UIMenu *menu = [UIMenu menuWithTitle:@"Save manager" children:items];
    menu.subtitle = [profile stringByAppendingString:@" saves"];
    return menu;
}
