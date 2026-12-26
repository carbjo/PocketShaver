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

void objc_initOverlayViewController(void) {
	@autoreleasepool {
		[OverlayViewController injectOverlayViewController];
	}
}

static CGSize inputAreaSize = CGSizeZero;
static unsigned short videoWidth = 0;
static unsigned short videoHeight = 0;

static void configureInput(void) {
	if (videoWidth == 0 || videoHeight == 0) {
		return;
	}
	CGSize touchSize = CGSizeEqualToSize(inputAreaSize, CGSizeZero) ? UIScreen.hostScreen.bounds.size : inputAreaSize;
	double touchAspectRatio = touchSize.width / touchSize.height;
	double emulatedAspectRatio = ((double) videoWidth) / ((double) videoHeight);

	double multiplier;
	CGFloat offsetModeX, offsetModeY;

	double offsetMultiplier = 0.33;

	if (emulatedAspectRatio >= touchAspectRatio) {
		// Screen is bounded by width
		multiplier = videoWidth / touchSize.width;

		offsetModeX = videoWidth * offsetMultiplier;
		offsetModeY = offsetModeX / touchAspectRatio;
	} else {
		// Screen is bounded by height
		multiplier = videoHeight / touchSize.height;

		offsetModeY = videoHeight * offsetMultiplier;
		offsetModeX = offsetModeY * touchAspectRatio;
	}

	int tolerance = round(10 * multiplier);

	ADBConfigure(videoWidth, videoHeight, tolerance);
	[InputInteractionModelObjC configureWithOffsetX:offsetModeX offsetY:offsetModeY];
}

void objc_reportInputAreaSize(double width, double height) {
	inputAreaSize = CGSizeMake(width, height);
	configureInput();
}

void objc_reportVideoSize(unsigned short width, unsigned short height, unsigned int depth) {
	videoWidth = width;
	videoHeight = height;
	configureInput();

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

