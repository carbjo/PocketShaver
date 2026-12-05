//
//  MiscellaneousSettingsObjC.mm
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-26.
//

#import "MiscellaneousSettingsObjC.h"
#import "MiscellaneousSettingsObjCCppHeader.h"
#import "PocketShaver-Swift-ObjCHeader.h"
#include "sysdeps.h"
#include "adb.h"
#include "utils_ios.h"

void cpp_setRelativeMouseMode(BOOL isOn) {
	// The OS X guest has no classic video driver (drv) to grab the mouse
	if (ADBHostRelativeMouseHandler) {
		if (!isOn && objc_getRelateiveMouseModeSettingIsAlwaysOn())
			return;
		ADBHostRelativeMouseHandler(isOn);
		return;
	}
	if (isOn) {
		set_relative_mouse_enabled();
	} else {
		set_relative_mouse_disabled();
	}
}

void cpp_setRelativeMouseModeAutomatic() {
	// Automatic follows classic games asking for relative motion (suggest_mouse_grab)
	if (ADBHostRelativeMouseHandler) {
		cpp_setRelativeMouseMode(false);
		return;
	}
	set_relative_mouse_automatic();
}

void cpp_toggle_relative_mouse_on_main() {
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.001 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		// Delay to not be inside event pump when calling
		if (ADBHostRelativeMouseHandler) {
			cpp_setRelativeMouseMode(!ADBIsRelativeMouseMode());
			return;
		}
		toggle_relative_mouse();
	});
}

void cpp_setInputDisabled(bool isDisabled) {
	set_input_disabled(isDisabled);
}

void objc_reportRelativeMouseModeCapability() {
	[LocalNotificationObjCProxy sendRelativeMouseModeCapabilityFound];
}

int objc_getFrameRateSetting(void) {
	return (int)MiscellaneousSettingsObjC.getFrameRateSetting;
}

void cpp_updateFrameRateHz() {
	setup_frame_rate();
}

bool objc_getIPadMousePassthroughOn(void) {
	return MiscellaneousSettingsObjC.isIPadMousePassthroughOn;
}

bool objc_getRelateiveMouseModeSettingIsAlwaysOn(void) {
	return MiscellaneousSettingsObjC.isRelateiveMouseModeSettingAlwaysOn;
}

bool objc_getRelateiveMouseModeSettingIsAutomatic(void) {
	return MiscellaneousSettingsObjC.isRelateiveMouseModeSettingAutomatic;
}

bool objc_getRelativeMouseTapToClick(void) {
	return MiscellaneousSettingsObjC.isRelativeMouseTapToClickOn;
}

bool objc_getSoundDisabled(void) {
	return !MiscellaneousSettingsObjC.isAudioEnabled;
}

bool objc_getMuteInSilentMode(void) {
	return MiscellaneousSettingsObjC.isMuteInSilentModeOn;
}

bool objc_getIsLinearGammaEnabled(void) {
	return MiscellaneousSettingsObjC.isLinearGammaEnabled;
}

bool objc_getShouldBootInRelativeMouseMode(void) {
	return MiscellaneousSettingsObjC.shouldBootInRelativeMouseMode;
}

bool objc_getIgnoreIllegalInstructions(void) {
	return MiscellaneousSettingsObjC.isIgnoreIllegalInstructionsEnabled;
}

bool objc_getAltivec(void) {
	return MiscellaneousSettingsObjC.isAltivecEnabled;
}

int objc_getRamInMb(void) {
	return (int)MiscellaneousSettingsObjC.getRamInMb;
}

bool objc_getIsClipboardSharingAutomatic(void) {
	return MiscellaneousSettingsObjC.isClipboardSharingAutomatic;
}
