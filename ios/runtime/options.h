#import <UIKit/UIKit.h>

void doom_frame_limit(int fps);
void doom_update_controls(void);
void doom_edit_controls(void);
void doom_set_pad_options(void);
void doom_choose_profile(BOOL assisted, void (^start)(BOOL));
void doom_manage_saves(BOOL assists);
UIMenu *doom_save_menu(void);
UIMenu *doom_mod_menu(void);
BOOL doom_mod_active(void);
BOOL doom_prepare_mod(const char *root);
UIViewController *cocoa_ios_root(void);
void doom_message(NSString *title, NSString *detail);
UIMenu *doom_choices(NSString *title, NSString *key, NSArray<NSString *> *labels, NSArray<NSNumber *> *values);
UIAction *doom_action(NSString *title, void (^run)(void));
UIAction *doom_toggle(NSString *title, NSString *key);
