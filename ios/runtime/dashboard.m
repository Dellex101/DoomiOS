#import "options.h"
#import "video.h"
#include <mach/mach.h>
#include <stdatomic.h>
#include <sys/resource.h>

static _Atomic uint64_t gpuTime;
static _Atomic uint64_t frames;
static UILabel *hud;
static UIButton *settings;
static NSUserDefaults *prefs;
static double lastTick;
static double lastCPU;
static NSLayoutConstraint *keyboardTop;

void doom_presented(void) {
    atomic_fetch_add_explicit(&frames, 1, memory_order_relaxed);
}

// Called from the bundled driver's Metal completion handler on arbitrary threads.
// Sum command durations, not device-wide GPU utilization.
__attribute__((used, visibility("default")))
void doom_record_gpu(double start, double end) {
    if (start > 0 && end > start) {
        atomic_fetch_add_explicit(&gpuTime, (uint64_t)((end - start) * 1e9), memory_order_relaxed);
    }
}

static double cpuSeconds(void) {
    struct rusage usage = {0};
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec +
           (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

static void updateHUD(void) {
    double now = CACurrentMediaTime();
    double cpu = cpuSeconds();
    double elapsed = now - lastTick;
    double used = cpu - lastCPU;
    lastCPU = cpu;
    lastTick = now;
    uint64_t count = atomic_exchange(&frames, 0);
    uint64_t duration = atomic_exchange(&gpuTime, 0);
    if (hud.hidden || elapsed < 0.2 || elapsed > 2) return;

    double fps = count / elapsed;
    NSString *first = [NSString stringWithFormat:@" %.0f FPS ", fps];
    if ([prefs integerForKey:@"hudMode"] == 1) {
        hud.text = first;
        return;
    }
    NSProcessInfo *device = NSProcessInfo.processInfo;
    NSString *gpu = count && duration ? [NSString stringWithFormat:@"%.1f ms", duration / 1e6 / count] : @"—";
    task_vm_info_data_t memory = {0};
    mach_msg_type_number_t length = TASK_VM_INFO_COUNT;
    kern_return_t result = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&memory, &length);
    NSString *ram = result == KERN_SUCCESS ? [NSString stringWithFormat:@"%.2f GiB", memory.phys_footprint / 1073741824.0] : @"—";
    NSString *thermal = @"Unknown";
    switch (device.thermalState) {
        case NSProcessInfoThermalStateNominal: thermal = @"Nominal"; break;
        case NSProcessInfoThermalStateFair: thermal = @"Fair"; break;
        case NSProcessInfoThermalStateSerious: thermal = @"Serious"; break;
        case NSProcessInfoThermalStateCritical: thermal = @"Critical"; break;
    }
    hud.textColor = device.thermalState >= NSProcessInfoThermalStateSerious ? UIColor.systemOrangeColor : UIColor.whiteColor;
    double percent = used * 100 / elapsed / MAX(1, device.activeProcessorCount);
    hud.text = [NSString stringWithFormat:@"%@  CPU %.0f%%   GPU %@ \n RAM %@   Thermal %@ ", first, percent, gpu, ram, thermal];
}

void doom_dashboard_front(void) {
    [hud.superview bringSubviewToFront:hud];
    [settings.superview bringSubviewToFront:settings];
}

static int currentLimit(void) {
    return protectedLimit((int)[prefs integerForKey:@"frameLimit"], [prefs boolForKey:@"thermalGuard"],
                          NSProcessInfo.processInfo.thermalState);
}

static void applySettings(void) {
    NSInteger mode = [prefs integerForKey:@"hudMode"];
    hud.hidden = mode == 0;
    hud.textColor = UIColor.whiteColor;
    keyboardTop.constant = mode == 2 ? 48 : mode == 1 ? 31 : 8;
    doom_frame_limit(currentLimit());
    doom_update_controls();
    doom_set_pad_options();
}

void doom_message(NSString *title, NSString *detail) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:detail
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [cocoa_ios_root() presentViewController:alert animated:YES completion:nil];
    });
}

UIAction *doom_action(NSString *title, void (^run)(void)) {
    return [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *sender) {
        run();
        applySettings();
    }];
}

UIAction *doom_toggle(NSString *title, NSString *key) {
    BOOL enabled = [prefs boolForKey:key];
    UIAction *item = doom_action(title, ^{
        [prefs setBool:!enabled forKey:key];
    });
    item.state = enabled ? UIMenuElementStateOn : UIMenuElementStateOff;
    return item;
}

UIMenu *doom_choices(NSString *title, NSString *key, NSArray<NSString *> *labels, NSArray<NSNumber *> *values) {
    NSMutableArray *items = [NSMutableArray array];
    NSInteger current = [prefs integerForKey:key];
    for (NSUInteger i = 0; i < labels.count; i++) {
        NSInteger value = values[i].integerValue;
        UIAction *action = doom_action(labels[i], ^{
            [prefs setInteger:value forKey:key];
            if ([key isEqual:@"graphics"]) [prefs removeObjectForKey:@"renderScale"];
        });
        action.state = current == value ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    UIMenu *menu = [UIMenu menuWithTitle:title children:items];
    NSUInteger selected = [values indexOfObject:@(current)];
    if (selected != NSNotFound) menu.subtitle = labels[selected];
    return menu;
}

static UIMenu *controllerMenu(void) {
    NSArray *names = @[@"D-pad up", @"D-pad down", @"D-pad left", @"D-pad right", @"Menu", @"View",
                       @"Left stick click", @"Right stick click", @"LB", @"RB", @"A", @"B", @"X", @"Y"];
    NSArray *bits = @[@0,@1,@2,@3,@4,@5,@6,@7,@8,@9,@12,@13,@14,@15];
    NSMutableArray *routes = [NSMutableArray array];
    NSMutableArray *values = [NSMutableArray arrayWithObject:@0];
    for (NSNumber *bit in bits) [values addObject:@(bit.integerValue + 1)];
    NSArray *destinations = [@[@"Original"] arrayByAddingObjectsFromArray:names];
    for (NSUInteger i = 0; i < bits.count; i++) {
        NSString *key = [NSString stringWithFormat:@"padButton%@", bits[i]];
        [routes addObject:doom_choices(names[i], key, destinations, values)];
    }
    NSArray *zones = @[@"Off", @"5%", @"10%", @"15%", @"20%", @"25%", @"30%"];
    NSArray *sizes = @[@0,@5,@10,@15,@20,@25,@30];
    return [UIMenu menuWithTitle:@"Controller" children:@[
        doom_choices(@"Left stick deadzone", @"leftZone", zones, sizes),
        doom_choices(@"Right stick deadzone", @"rightZone", zones, sizes),
        [UIMenu menuWithTitle:@"Remap buttons" children:routes],
        doom_toggle(@"Swap triggers", @"swapTriggers"),
        doom_action(@"Reset controller", ^{
            for (NSNumber *bit in bits) {
                [prefs removeObjectForKey:[NSString stringWithFormat:@"padButton%@", bit]];
            }
            for (NSString *key in @[@"leftZone", @"rightZone", @"swapTriggers"]) [prefs removeObjectForKey:key];
        })
    ]];
}

static UIMenu *graphicsMenu(void) {
    NSMutableArray *values = [NSMutableArray arrayWithObject:@0];
    NSMutableArray *labels = [NSMutableArray arrayWithObject:@"From preset or game"];
    for (int scale = 50; scale <= 100; scale += 5) {
        [values addObject:@(scale)];
        [labels addObject:[NSString stringWithFormat:@"%d%%", scale]];
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Graphics & startup" children:@[
        doom_choices(@"Graphics preset", @"graphics", @[@"Game default", @"Performance · 60%", @"Balanced · 75%", @"Quality · 100%"], @[@0,@1,@2,@3]),
        doom_choices(@"Resolution scale", @"renderScale", labels, values),
        doom_toggle(@"Dynamic resolution", @"dynamicScale"),
        doom_toggle(@"Skip intro videos", @"skipIntro")
    ]];
    menu.subtitle = @"Applies next launch";
    return menu;
}

static UIMenu *assistMenu(void) {
    UIMenu *menu = [UIMenu menuWithTitle:@"Campaign assists" children:@[
        doom_toggle(@"Unlimited health", @"healthAssist"),
        doom_toggle(@"Unlimited ammo", @"ammoAssist"),
        doom_toggle(@"Unlimited throwables", @"equipmentAssist"),
        doom_toggle(@"Extra air jumps", @"jumpAssist"),
        doom_action(@"Turn off all assists", ^{
            for (NSString *key in @[@"healthAssist", @"ammoAssist", @"equipmentAssist", @"jumpAssist"]) {
                [prefs removeObjectForKey:key];
            }
        })
    ]];
    menu.subtitle = @"Restart · Separate cheat saves";
    return menu;
}

static NSArray *settingsItems(void) {
    UIAction *thermal = doom_toggle(@"Thermal protection", @"thermalGuard");
    thermal.subtitle = currentLimit() != [prefs integerForKey:@"frameLimit"]
        ? [NSString stringWithFormat:@"Active · %d FPS", currentLimit()]
        : @"Serious 40 FPS · Critical 30 FPS";
    UIMenu *touch = [UIMenu menuWithTitle:@"Touch controls" children:@[
        doom_choices(@"Visibility", @"touchMode", @[@"Auto-hide with controller", @"Always show", @"Hidden"], @[@0,@1,@2]),
        doom_choices(@"Opacity", @"controlAlpha", @[@"40%", @"70%", @"100%"], @[@40,@70,@100]),
        doom_choices(@"Button size", @"buttonSize", @[@"75%", @"90%", @"100%", @"110%", @"125%"], @[@75,@90,@100,@110,@125]),
        doom_action(@"Edit layout", ^{ doom_edit_controls(); }),
        doom_action(@"Reset layout", ^{
            [prefs removeObjectForKey:@"layout"];
            [prefs removeObjectForKey:@"buttonSize"];
        })
    ]];
    return @[
        doom_choices(@"Performance HUD", @"hudMode", @[@"Off", @"FPS", @"Full"], @[@0,@1,@2]),
        doom_choices(@"Frame limit", @"frameLimit", @[@"Game default", @"30 FPS", @"40 FPS", @"60 FPS", @"90 FPS", @"120 FPS"], @[@0,@30,@40,@60,@90,@120]),
        thermal, graphicsMenu(), controllerMenu(), touch, assistMenu(), doom_save_menu(), doom_mod_menu()
    ];
}

void doom_dashboard(UIView *view, NSLayoutConstraint *top) {
    prefs = NSUserDefaults.standardUserDefaults;
    [prefs registerDefaults:@{@"hudMode":@2, @"controlAlpha":@100, @"buttonSize":@100}];
    keyboardTop = top;
    hud = [UILabel new];
    hud.backgroundColor = [UIColor colorWithWhite:0 alpha:0.67];
    hud.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightSemibold];
    hud.numberOfLines = 2;
    hud.layer.cornerRadius = 5;
    hud.clipsToBounds = YES;
    hud.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:hud];

    settings = [UIButton buttonWithType:UIButtonTypeSystem];
    settings.tintColor = UIColor.whiteColor;
    settings.backgroundColor = hud.backgroundColor;
    settings.layer.cornerRadius = 12;
    settings.accessibilityLabel = @"DOOM settings";
    [settings setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    settings.showsMenuAsPrimaryAction = YES;
    settings.menu = [UIMenu menuWithTitle:@"DOOM" children:@[
        [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            completion(settingsItems());
        }]
    ]];
    settings.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:settings];
    UILayoutGuide *safe = view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [hud.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [hud.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [settings.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [settings.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [settings.widthAnchor constraintEqualToConstant:44],
        [settings.heightAnchor constraintEqualToConstant:44]
    ]];
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification
                                                 object:nil queue:NSOperationQueue.mainQueue
                                             usingBlock:^(NSNotification *note) {
        doom_frame_limit(currentLimit());
    }];
    applySettings();
    updateHUD();
    NSTimer *timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        doom_frame_limit(currentLimit());
        updateHUD();
    }];
    timer.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
