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

// Whether emulation was booted in landscape, which decides the shape of the guest's screen.
// NO until booted.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_is_emulation_landscape(void);

// Catalyst only: apply Windowed (NO) / Full Screen (YES) to the live emulation window.
#ifdef __cplusplus
extern "C"
#endif
void objc_set_catalyst_fullscreen(BOOL enable);

// Apply the scale_nearest / scale_xbr / scale_sharp prefs to the live Metal compositor.
#ifdef __cplusplus
extern "C"
#endif
void objc_apply_rendering_filter(void);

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
