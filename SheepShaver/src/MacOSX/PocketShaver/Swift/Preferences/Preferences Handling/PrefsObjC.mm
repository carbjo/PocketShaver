//
//  PrefsObjC.mm
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-29.
//

#define int32 int32_t
#import "prefs.h"
#include "my_sdl.h"
#import "PrefsObjC.h"
#import "audio_sdl.h"
#import <TargetConditionals.h>
#if TARGET_OS_MACCATALYST
#import <objc/message.h>
#endif

void objc_set_emulation_orientation(BOOL portrait) {
#if TARGET_OS_IPHONE && !TARGET_OS_MACCATALYST
	// SDL otherwise infers allowed orientations from its cached desktop mode,
	// which can still have the aspect ratio from before the startup UI rotated.
	SDL_SetHint(SDL_HINT_ORIENTATIONS, portrait ? "Portrait PortraitUpsideDown" :
		"LandscapeLeft LandscapeRight");
#endif
}

#ifndef SDL_HINT_IOS_IPAD_MOUSE_PASSTHROUGH
#define SDL_HINT_IOS_IPAD_MOUSE_PASSTHROUGH "SDL_HINT_IOS_IPAD_MOUSE_PASSTHROUGH"
#endif

NSString* _Nullable objc_findString(NSString * _Nonnull name) {
	const char *paramCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	const char *outputCString = PrefsFindString(paramCString);
	
	if (outputCString) {
		NSString *result = [NSString stringWithCString:outputCString encoding:NSISOLatin1StringEncoding];
		return result;
	} else {
		return nil;
	}
};

NSString* _Nullable objc_findStringWithIndex(NSString * _Nonnull name, int index) {
	const char *paramCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	const char *outputCString = PrefsFindString(paramCString, index);

	if (outputCString) {
		NSString *result = [NSString stringWithCString:outputCString encoding:NSISOLatin1StringEncoding];
		return result;
	} else {
		return nil;
	}
};

void objc_removeItem(NSString * _Nonnull name) {
	const char *paramCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	PrefsRemoveItem(paramCString);
};

void objc_addString(NSString * _Nonnull name, NSString * _Nonnull str) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	const char *strCString = [str cStringUsingEncoding:NSISOLatin1StringEncoding];
	PrefsAddString(nameCString, strCString);
}

void objc_replaceString(NSString * _Nonnull name, NSString * _Nonnull str) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	const char *strCString = [str cStringUsingEncoding:NSISOLatin1StringEncoding];
	PrefsReplaceString(nameCString, strCString);
}

NSInteger objc_findInt32(NSString * _Nonnull name) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	return PrefsFindInt32(nameCString);
}

void objc_replaceInt32(NSString * _Nonnull name, NSInteger value) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	PrefsReplaceInt32(nameCString, (int32_t) value);
}

BOOL objc_findBool(NSString * _Nonnull name) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	return PrefsFindBool(nameCString);
}

void objc_replaceBool(NSString * _Nonnull name, BOOL value) {
	const char *nameCString = [name cStringUsingEncoding:NSISOLatin1StringEncoding];
	PrefsReplaceBool(nameCString, value);
}

BOOL objc_isDebugConfiguration(void) {
#if DEBUG
	return YES;
#else
	return NO;
#endif
}

void objc_update_sdl_ipad_mouse_setting(BOOL isOn) {
	SDL_SetHint(SDL_HINT_IOS_IPAD_MOUSE_PASSTHROUGH, (isOn ? "1" : "0"));
}

// Mac OS X guest audio (osxguest/SDL/osxhost_sdl.cpp): re-reads the settings
// and swaps its host output on the emulator thread
void OsxGuestAudioHostPrefsChanged(void);

void objc_update_audio_enabled_setting(BOOL isEnabled) {
	// Classic audio (no-op unless a classic session is running)
	audio_set_host_output_enabled(isEnabled);
	OsxGuestAudioHostPrefsChanged();
}

void objc_update_audio_mute_in_silent_mode_setting(BOOL mute) {
	audio_set_mute_in_silent_mode(mute);
	OsxGuestAudioHostPrefsChanged();
}

void objc_savePrefs(void) {
	SavePrefs();
}

double catalyst_screen_top_inset(void) {
#if TARGET_OS_MACCATALYST
	// Only NSScreen.safeAreaInsets reports the notch in Catalyst; UIKit's insets
	// are 0. Catalyst has no AppKit headers, so go through the ObjC runtime.
	Class NSScreenClass = NSClassFromString(@"NSScreen");
	if (!NSScreenClass) return 0;
	id screen = ((id (*)(Class, SEL))objc_msgSend)(NSScreenClass, sel_registerName("mainScreen"));
	if (!screen) return 0;
	SEL saiSel = sel_registerName("safeAreaInsets");
	if (![screen respondsToSelector:saiSel]) return 0; // pre-macOS 12 / pre-notch
	// NSEdgeInsets is 4 CGFloats. arm64 returns it in registers (plain
	// objc_msgSend; there is no _stret). x86-64 returns it via a hidden sret
	// pointer, so objc_msgSend_stret is required there or it crashes.
	struct CatalystNSEdgeInsets { CGFloat top; CGFloat left; CGFloat bottom; CGFloat right; };
#if defined(__x86_64__)
	CatalystNSEdgeInsets insets;
	((void (*)(CatalystNSEdgeInsets *, id, SEL))objc_msgSend_stret)(&insets, screen, saiSel);
#else
	CatalystNSEdgeInsets insets =
		((CatalystNSEdgeInsets (*)(id, SEL))objc_msgSend)(screen, saiSel);
#endif
	return (double)insets.top; // 0 on notchless built-ins and external displays
#else
	return 0;
#endif
}


// Mac OS X guest CD swapping (osxguest/osxata.cpp)
int OsxGuestMediaAvailable(void);
int OsxGuestMediaRequest(const char *path, int insert);
int OsxGuestMediaLocation(const char *path);
int OsxGuestMediaHasFreeDrive(void);
extern void (*OsxGuestMediaEjectedHook)(const char *path);

static void (^osxGuestMediaEjectedHandler)(NSString *path);

// Emulator thread
static void OsxGuestMediaEjectedOnEmulatorThread(const char *path)
{
	// Same encoding objc_addString hands the emulator, so paths compare equal on both sides
	NSString *string = [NSString stringWithCString:path encoding:NSISOLatin1StringEncoding];
	if (string == nil)
		return;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (osxGuestMediaEjectedHandler)
			osxGuestMediaEjectedHandler(string);
	});
}

BOOL objc_osxGuestMediaAvailable(void) {
	return OsxGuestMediaAvailable() != 0;
}

BOOL objc_osxGuestMediaRequest(NSString * _Nonnull path, BOOL insert) {
	const char *cpath = [path cStringUsingEncoding:NSISOLatin1StringEncoding];
	return cpath != NULL && OsxGuestMediaRequest(cpath, insert ? 1 : 0) != 0;
}

BOOL objc_osxGuestMediaIsInDrive(NSString * _Nonnull path) {
	const char *cpath = [path cStringUsingEncoding:NSISOLatin1StringEncoding];
	return cpath != NULL && OsxGuestMediaLocation(cpath) == 1;
}

BOOL objc_osxGuestMediaHasFreeDrive(void) {
	return OsxGuestMediaHasFreeDrive() != 0;
}

void objc_osxGuestSetMediaEjectedHandler(void (^ _Nullable handler)(NSString * _Nonnull path)) {
	osxGuestMediaEjectedHandler = [handler copy];
	OsxGuestMediaEjectedHook = handler ? OsxGuestMediaEjectedOnEmulatorThread : NULL;
}
