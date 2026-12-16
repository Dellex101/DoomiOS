#import <Foundation/Foundation.h>

// Read once before the game thread starts. Keep in sync with assist_defaults.py.
static int assistFlags;

static int selectedAssists(NSUserDefaults *prefs) {
    int flags = 0;
    if ([prefs boolForKey:@"healthAssist"]) flags |= 1;
    if ([prefs boolForKey:@"ammoAssist"]) flags |= 2;
    if ([prefs boolForKey:@"equipmentAssist"]) flags |= 4;
    if ([prefs boolForKey:@"jumpAssist"]) flags |= 8;
    return flags;
}

int doom_assist_enabled(int flag) {
    return (assistFlags & flag) != 0;
}
