#import "../runtime/assists.h"
#import "../runtime/video.h"
#import "../runtime/pad.h"
#import "../runtime/save_store.h"
#include <assert.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
        assert(selectedAssists(prefs) == 0);
        NSArray *keys = @[@"healthAssist", @"ammoAssist", @"equipmentAssist", @"jumpAssist"];
        for (int mask = 0; mask < 16; mask++) {
            for (int i = 0; i < 4; i++) {
                [prefs setBool:(mask & (1 << i)) != 0 forKey:keys[i]];
            }
            assistFlags = selectedAssists(prefs);
            for (int bit = 1; bit <= 8; bit *= 2) {
                assert(doom_assist_enabled(bit) == ((mask & bit) != 0));
            }
        }
        assert(!videoArguments(prefs).count);
        [prefs setInteger:75 forKey:@"renderScale"];
        [prefs setBool:YES forKey:@"skipIntro"];
        [prefs setInteger:2 forKey:@"graphics"];
        NSArray *fixed = videoArguments(prefs);
        assert([fixed containsObject:@"+com_skipIntroVideo"]);
        assert([fixed containsObject:@"0"]);
        assert(textureBudget(prefs) == 1792);
        assert(resolutionPercent(prefs) == 75);
        [prefs setInteger:50 forKey:@"renderScale"];
        assert(resolutionPercent(prefs) == 50);
        [prefs setInteger:100 forKey:@"renderScale"];
        assert(resolutionPercent(prefs) == 100);
        [prefs setBool:YES forKey:@"dynamicScale"];
        [prefs setInteger:120 forKey:@"frameLimit"];
        NSArray *dynamic = videoArguments(prefs);
        assert([dynamic containsObject:@"3"]);
        assert(![dynamic containsObject:@"+rs_forceFractionX"]);
        assert(protectedLimit(120, NO, NSProcessInfoThermalStateCritical) == 120);
        assert(protectedLimit(90, YES, NSProcessInfoThermalStateFair) == 90);
        assert(protectedLimit(90, YES, NSProcessInfoThermalStateSerious) == 40);
        assert(protectedLimit(0, YES, NSProcessInfoThermalStateCritical) == 30);
        assert(protectedLimit(30, YES, NSProcessInfoThermalStateSerious) == 30);
        assert(remapButtons(0xffff) == 0xffff);
        atomic_store(&routing, UINT64_C(0xfeddba9876543210));
        assert(remapButtons(0x1001) == 0x2001);
        uint8_t state[12] = {0, 0, 60, 121};
        int16_t xy[4] = {1500, 2500, 32767, 0};
        atomic_store(&leftZone, 10);
        atomic_store(&rightZone, 25);
        atomic_store(&swapTriggers, 1);
        adjustPad(0x1000, state, xy);
        assert(!xy[0] && !xy[1] && xy[2] == 32767);
        assert(state[2] == 121 && state[3] == 60);
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *live = [root stringByAppendingPathComponent:@"live"];
        NSString *store = [root stringByAppendingPathComponent:@"snapshots"];
        NSString *file = [live stringByAppendingPathComponent:@"checkpoint.dat"];
        assert([fm createDirectoryAtPath:live withIntermediateDirectories:YES attributes:nil error:nil]);
        assert([@"old" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert(!latestCheckpoint(live));
        NSString *details = [live stringByAppendingPathComponent:@"game.details"];
        assert([@"date=1797399850\n" writeToFile:details atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert(latestCheckpoint(live).timeIntervalSince1970 == 1797399850);
        if (argc == 3) {
            NSDate *original = latestCheckpoint([NSString stringWithUTF8String:argv[1]]);
            NSDate *recent = latestCheckpoint([NSString stringWithUTF8String:argv[2]]);
            assert(original && recent && [recent compare:original] == NSOrderedDescending);
        }
        assert(copySave(live, [store stringByAppendingPathComponent:@"trial"]));
        assert([@"new" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert(!restoreSave(live, store, @"../live"));
        assert(!restoreSave(live, store, @"missing"));
        assert(restoreSave(live, store, @"trial"));
        assert([[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] isEqual:@"old"]);
        NSArray *backups = [fm contentsOfDirectoryAtPath:store error:nil];
        assert(backups.count == 2);
        for (NSString *name in backups) {
            if ([name isEqual:@"trial"]) continue;
            assert(restoreSave(live, store, name));
        }
        assert([[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] isEqual:@"new"]);
        NSString *profile = [live stringByAppendingPathComponent:@"123/PROFILE"];
        NSString *profileFile = [profile stringByAppendingPathComponent:@"profile.bin"];
        NSString *mod = [root stringByAppendingPathComponent:@"mod"];
        assert([fm createDirectoryAtPath:profile withIntermediateDirectories:YES attributes:nil error:nil]);
        assert([@"first" writeToFile:profileFile atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        seedProfiles(live, mod);
        NSString *seeded = [mod stringByAppendingPathComponent:@"123/PROFILE/profile.bin"];
        assert([[NSString stringWithContentsOfFile:seeded encoding:NSUTF8StringEncoding error:nil] isEqual:@"first"]);
        assert([@"second" writeToFile:profileFile atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        seedProfiles(live, mod);
        assert([[NSString stringWithContentsOfFile:seeded encoding:NSUTF8StringEncoding error:nil] isEqual:@"first"]);
        assert(![fm fileExistsAtPath:[mod stringByAppendingPathComponent:@"checkpoint.dat"]]);
        assert([fm removeItemAtPath:root error:nil]);
        puts("PASS: checkpoint dates, assists, video, thermal limits, pad, save backup, restore and rollback");
    }
}
