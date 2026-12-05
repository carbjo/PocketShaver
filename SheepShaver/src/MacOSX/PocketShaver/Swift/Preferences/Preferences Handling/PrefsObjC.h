//
//  PrefsObjC.h
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-29.
//

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C"
#endif
NSString* _Nullable objc_findString(NSString * _Nonnull name);

#ifdef __cplusplus
extern "C"
#endif
NSString* _Nullable objc_findStringWithIndex(NSString * _Nonnull name, int index);

#ifdef __cplusplus
extern "C"
#endif
void objc_removeItem(NSString * _Nonnull name);

#ifdef __cplusplus
extern "C"
#endif
void objc_addString(NSString * _Nonnull name, NSString * _Nonnull str);

#ifdef __cplusplus
extern "C"
#endif
void objc_replaceString(NSString * _Nonnull name, NSString * _Nonnull str);

#ifdef __cplusplus
extern "C"
#endif
NSInteger objc_findInt32(NSString * _Nonnull name);

#ifdef __cplusplus
extern "C"
#endif
void objc_replaceInt32(NSString * _Nonnull name, NSInteger value);

#ifdef __cplusplus
extern "C"
#endif
BOOL objc_findBool(NSString * _Nonnull name);

#ifdef __cplusplus
extern "C"
#endif
void objc_replaceBool(NSString * _Nonnull name, BOOL value);

#ifdef __cplusplus
extern "C"
#endif
void objc_update_sdl_ipad_mouse_setting(BOOL);

#ifdef __cplusplus
extern "C"
#endif
void objc_update_audio_enabled_setting(BOOL isEnabled);

#ifdef __cplusplus
extern "C"
#endif
void objc_update_audio_mute_in_silent_mode_setting(BOOL mute);

#ifdef __cplusplus
extern "C"
#endif
void objc_savePrefs(void);

// Keep SDL's rotation policy consistent with the selected boot layout.
#ifdef __cplusplus
extern "C"
#endif
void objc_set_emulation_orientation(BOOL portrait);

// Catalyst only: apply Windowed (NO) / Full Screen (YES) to the live emulation window.
#ifdef __cplusplus
extern "C"
#endif
void objc_set_catalyst_fullscreen(BOOL enable);

// Catalyst only: height in points of the notch / menu-bar safe-area strip, from
// AppKit's NSScreen (UIKit reports 0 in Catalyst). Returns 0 off Catalyst, on
// notchless or external displays, and on macOS < 12.
#ifdef __cplusplus
extern "C"
#endif
double catalyst_screen_top_inset(void);

// iOS devices: PowerPC JIT code memory obtained through StikDebug.
// Implemented in jit-cache.cpp (see jit-wx.hpp); all report false on
// Mac Catalyst and the simulator.
#ifdef __cplusplus
extern "C" {
#endif
bool jit_ios_supported(void);
bool jit_ios_debugger_attached(void);
bool jit_ios_needs_prepare_script(void);
bool jit_ios_acquire(void);
bool jit_ios_ready(void);
void jit_ios_note(const char * _Nonnull message);
#ifdef __cplusplus
}
#endif

// True when this file was compiled in the Debug configuration (Swift has no equivalent
// of the DEBUG macro here, since SWIFT_ACTIVE_COMPILATION_CONDITIONS is not set).
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_isDebugConfiguration(void);

// Mac OS X guest CD images that can change while the guest runs (osxguest/osxata.cpp).
// Available is NO before a Mac OS X guest has booted, and for the classic Mac OS guest.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_osxGuestMediaAvailable(void);

// Asks the running guest to put an image in a free CD drive (or queue it), or to take it out.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_osxGuestMediaRequest(NSString * _Nonnull path, BOOL insert);

// YES while the image sits in one of the guest's CD drives (as opposed to waiting for a free one).
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_osxGuestMediaIsInDrive(NSString * _Nonnull path);

// YES when a CD switched on now would go straight into an empty drive instead of waiting for one.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_osxGuestMediaHasFreeDrive(void);

// Called on the main thread with the image path whenever a disc leaves the guest on its own
// (ejected in Mac OS X, or an image that could not be opened).
#ifdef __cplusplus
extern "C"
#endif
void objc_osxGuestSetMediaEjectedHandler(void (^ _Nullable handler)(NSString * _Nonnull path));
