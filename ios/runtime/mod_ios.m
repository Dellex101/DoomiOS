#import "options.h"
#import <CommonCrypto/CommonDigest.h>
#include <sys/clonefile.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>

void rt_log(const char *fmt, ...);
static NSString *activePack;
static NSString *const builtin = @"Weapons Mod v1.2";
static char *modIndex;
static char *modPatch;

BOOL doom_mod_active(void) {
    return modPatch != NULL;
}

// Resolve just the campaign pair. Leave SnapMap, saves and verification files alone.
const char *doom_override_path(const char *relative) {
    if (!modPatch) return NULL;
    if (!strcasecmp(relative, "/base/gameresources.pindex")) return modIndex;
    if (!strcasecmp(relative, "/base/gameresources.patch")) return modPatch;
    return NULL;
}

static NSString *digest(NSData *index) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(index.bytes, (CC_LONG)index.length, hash);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", hash[i]];
    }
    return hex;
}

static BOOL appendData(NSString *path, NSData *data) {
    int fd = open(path.fileSystemRepresentation, O_WRONLY | O_APPEND | O_NOFOLLOW);
    if (fd < 0) return NO;
    ssize_t written = write(fd, data.bytes, data.length);
    int result = close(fd);
    return result == 0 && written == (ssize_t)data.length;
}

static NSString *modsRoot(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Mods"];
}

static NSArray<NSString *> *installedPacks(void) {
    NSMutableArray *packs = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:modsRoot() error:nil]) {
        if ([name hasPrefix:@"."] || [name isEqual:builtin]) continue;
        NSString *path = [modsRoot() stringByAppendingPathComponent:name];
        struct stat info;
        if (!lstat(path.fileSystemRepresentation, &info) && S_ISDIR(info.st_mode)) [packs addObject:name];
    }
    return packs;
}

static NSString *selectedPack(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *name = [prefs stringForKey:@"selectedPack"];
    if (name) return name;
    return [prefs boolForKey:@"weaponsMod"] ? builtin : @"";
}

static NSData *packFile(NSString *folder, NSString *name, NSInteger maxSize) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    struct stat info;
    if (lstat(path.fileSystemRepresentation, &info) || !S_ISREG(info.st_mode) ||
        info.st_size <= 0 || info.st_size > maxSize) return nil;
    return [NSData dataWithContentsOfFile:path];
}

static NSString *metadata(NSString *folder, NSString *name) {
    NSData *bytes = packFile(folder, name, 128);
    if (!bytes) return nil;
    return [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
}

BOOL doom_prepare_mod(const char *root) {
    NSString *name = selectedPack();
    if (!name.length) return YES;
    if (![installedPacks() containsObject:name]) return NO;
    NSString *base = [[NSString stringWithUTF8String:root] stringByAppendingPathComponent:@"base"];
    NSString *source = [base stringByAppendingPathComponent:@"gameresources.patch"];
    NSString *original = [base stringByAppendingPathComponent:@"gameresources.pindex"];
    NSString *resources = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"ModData"];
    if (![name isEqual:builtin]) resources = [modsRoot() stringByAppendingPathComponent:name];
    NSData *index = packFile(resources, @"override.pindex", 15321704);
    NSData *tail = packFile(resources, @"override.tail", 64 * 1024 * 1024);
    struct stat info;
    if (!tail || index.length != 15321704 || stat(source.fileSystemRepresentation, &info) ||
        info.st_size != metadata(resources, @"patch.size").longLongValue) return NO;
    NSData *originalData = [NSData dataWithContentsOfFile:original options:NSDataReadingMappedIfSafe error:nil];
    if (originalData.length != index.length || ![digest(originalData) isEqual:metadata(resources, @"source.sha256")]) return NO;
    NSMutableData *combined = [index mutableCopy];
    [combined appendData:tail];
    if (![digest(combined) isEqual:metadata(resources, @"pack.sha256")]) return NO;

    // Keep a private snapshot so removing an imported pack cannot change a running game.
    NSString *snapshot = [NSTemporaryDirectory() stringByAppendingPathComponent:@"campaign.pindex"];
    NSString *clone = [NSTemporaryDirectory() stringByAppendingPathComponent:@"campaign.patch"];
    const char *path = clone.fileSystemRepresentation;
    unlink(path);
    if (![index writeToFile:snapshot atomically:YES]) return NO;
    if (clonefile(source.fileSystemRepresentation, path, CLONE_NOFOLLOW)) return NO;
    if (!appendData(clone, tail)) {
        unlink(path);
        return NO;
    }
    modIndex = strdup(snapshot.fileSystemRepresentation);
    modPatch = strdup(path);
    activePack = name;
    rt_log("[mods] Active pack: %s\n", name.UTF8String);
    return YES;
}

UIMenu *doom_mod_menu(void) {
    NSString *chosen = selectedPack();
    NSMutableArray *items = [NSMutableArray array];
    NSArray *packs = [@[@""] arrayByAddingObjectsFromArray:installedPacks()];
    for (NSString *name in packs) {
        UIAction *action = doom_action(name.length ? name : @"Original game", ^{
            [NSUserDefaults.standardUserDefaults setObject:name forKey:@"selectedPack"];
        });
        action.state = [chosen isEqual:name] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    [items addObject:doom_action(@"Manage packs in Files", ^{
        [NSFileManager.defaultManager createDirectoryAtPath:modsRoot() withIntermediateDirectories:YES attributes:nil error:nil];
        doom_message(@"Mod packs", @"In Files → DOOM → Mods, add or remove a prepared pack folder. Use trusted packs only. Reopen this menu to refresh. Choose one pack, then restart. Developer mode permanently marks saves made with mods. This build keeps them separate.");
    })];
    UIMenu *menu = [UIMenu menuWithTitle:@"Mod manager" children:items];
    menu.subtitle = [NSString stringWithFormat:@"%@ now · Changes on restart", activePack ?: @"Original"];
    return menu;
}
