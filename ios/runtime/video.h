#import <Foundation/Foundation.h>

// Explicit scaling takes precedence over the preset. Zero keeps the original mode list.
static int resolutionPercent(NSUserDefaults *prefs) {
    NSInteger scale = [prefs integerForKey:@"renderScale"];
    if (scale >= 50 && scale <= 100) return (int)scale;
    switch ([prefs integerForKey:@"graphics"]) {
        case 1: return 60;
        case 2: return 75;
        case 3: return 100;
        default: return 0;
    }
}

static int textureBudget(NSUserDefaults *prefs) {
    switch ([prefs integerForKey:@"graphics"]) {
        case 1: return 1536;
        case 2: return 1792;
        default: return 2048;
    }
}

static NSArray<NSString *> *videoArguments(NSUserDefaults *prefs) {
    NSMutableArray *args = [NSMutableArray array];
    if ([prefs boolForKey:@"skipIntro"]) {
        [args addObjectsFromArray:@[@"+com_skipIntroVideo", @"1"]];
    }
    if ([prefs boolForKey:@"dynamicScale"]) {
        [args addObjectsFromArray:@[@"+rs_enable", @"3"]];
    } else if (resolutionPercent(prefs)) {
        [args addObjectsFromArray:@[@"+rs_enable", @"0"]];
    }
    return args;
}

static int protectedLimit(int target, BOOL enabled, NSProcessInfoThermalState heat) {
    if (!enabled || heat < NSProcessInfoThermalStateSerious) return target;
    int cap = heat == NSProcessInfoThermalStateCritical ? 30 : 40;
    return target == 0 ? cap : MIN(target, cap);
}
