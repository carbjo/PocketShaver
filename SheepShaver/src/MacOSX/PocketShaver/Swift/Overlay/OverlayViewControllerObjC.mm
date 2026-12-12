//
//  OverlayViewController.m
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-03.
//

#import "OverlayViewControllerObjC.h"
#import "PocketShaver-Swift-ObjCHeader.h"
#include "sysdeps.h"
#include "adb.h"
#include "math.h"
#include "video.h"
#import "MiscellaneousSettingsObjC.h"
#import "MouseHapticFeedbackObjC.h"
#import "ADBObjC.h"
#include "utils_ios.h"

static void InitOverlayViewControllerOnMain(void *) {
	@autoreleasepool {
		UIWindow *window = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
		[OverlayViewController injectOverlayViewControllerIn:window];
	}
}

void objc_initOverlayViewController(void) {
	// The OS X guest re-embeds the overlay from the emulator thread when the
	// GL bridge starts; this moves views and drops the touches in flight
	PocketShaverRunOnMainSync(InitOverlayViewControllerOnMain, NULL);
}

void objc_reportVideoSize(unsigned short width, unsigned short height, unsigned int depth) {
	CGSize deviceScreenSize = UIScreen.hostScreen.bounds.size;
	double deviceApsectRatio = deviceScreenSize.width / deviceScreenSize.height;
	double emulatedAspectRatio = ((double) width) / ((double) height);

	double multiplier;
	CGFloat offsetModeX, offsetModeY;

	double offsetMultiplier = 0.33;

	if (emulatedAspectRatio >= deviceApsectRatio) {
		// Screen is bounded by width
		multiplier = width / deviceScreenSize.width;

		offsetModeX = width * offsetMultiplier;
		offsetModeY = offsetModeX / deviceApsectRatio;
	} else {
		// Screen is bounded by height
		multiplier = height / deviceScreenSize.height;

		offsetModeY = height * offsetMultiplier;
		offsetModeX = offsetModeY * deviceApsectRatio;
	}

	int tolerance = round(10 * multiplier);

	ADBConfigure(width, height, tolerance);
	[InputInteractionModelObjC configureWithOffsetX:offsetModeX offsetY:offsetModeY];
	// A resolution change can re-host the overlay's view mid-gesture, after
	// which its touches never end; the overlay drops the gesture in flight
	[LocalNotificationObjCProxy sendVideoSizeChanged];

	BOOL isClassicResolution = (width == 640 && height == 480) ||
								(width == 800 && height == 600) ||
								(width == 1024 && height == 768) ||
								(width == 1152 && height == 870);
	BOOL isJaggyCursorResolution = !isClassicResolution &&
							(depth == APPLE_8_BIT || depth == APPLE_16_BIT);

	if (isJaggyCursorResolution) {
		[LocalNotificationObjCProxy sendJaggyCursorResolutionSelected];
	}
}

void objc_reportRelativeMouseModeEnabled() {
	[LocalNotificationObjCProxy sendRelativeMouseModeEnabled];
}

void objc_reportRelativeMouseModeDisabled() {
	[LocalNotificationObjCProxy sendRelativeMouseModeDisabled];
}

