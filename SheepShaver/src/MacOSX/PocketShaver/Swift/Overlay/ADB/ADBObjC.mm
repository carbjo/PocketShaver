//
//  ADBObjC.mm
//  PocketShaver
//
//  Created by Carl Björkman on 2025-12-31.
//

#include "ADBObjC.h"
#include "sysdeps.h"
#include "adb.h"

@implementation ADBBeginAnimationState

- (instancetype)initWithX:(NSInteger)x y:(NSInteger)y {
	self.x = x;
	self.y = y;

	return self;
}

@end

void objc_ADBKeyDown(NSInteger key) {
	ADBKeyDown((int)key);
}

void objc_ADBKeyUp(NSInteger key) {
	ADBKeyUp((int)key);
}

void objc_ADBWriteMouseDown(NSInteger button) {
	ADBWriteMouseDown((int)button);
}

void objc_ADBWriteMouseUp(NSInteger button) {
	ADBWriteMouseUp((int)button);
}

void objc_ADBMouseClick(NSInteger button) {
	ADBMouseClick((int)button);
}

void objc_ADBMouseMoved(NSInteger x, NSInteger y) {
	ADBMouseMoved((int)x, (int)y);
}

// Defined in video_sdl2.cpp.
extern "C" void VideoMapWindowPointToGuestAndMove(double winX, double winY);

void objc_ADBMouseMovedFromWindowPoint(CGFloat winX, CGFloat winY) {
	// The OS X guest maps window points itself; the classic driver is not open
	if (ADBHostWindowPointHandler) {
		ADBHostWindowPointHandler((double)winX, (double)winY);
		return;
	}
	VideoMapWindowPointToGuestAndMove((double)winX, (double)winY);
}

// Defined in video_sdl2.cpp / video_sdl3.cpp.
extern "C" void VideoMouseWheelSteps(int steps);

void objc_ADBMouseWheelSteps(NSInteger steps) {
	// The OS X guest has native wheel input; the classic driver is not open
	if (ADBHostMouseWheelHandler) {
		ADBHostMouseWheelHandler((int)steps);
		return;
	}
	VideoMouseWheelSteps((int)steps);
}

void objc_ADBEnableHoverModeWith(CGFloat offset_x, CGFloat offset_y) {
	ADBEnableHoverModeWith((int)offset_x, (int) offset_y);
}

void objc_ADBDisableHoverMode() {
	ADBDisableHoverMode();
}

BOOL objc_ADBHoversOnMouseDown() {
	return ADBHoversOnMouseDown();
}

BOOL objc_ADBHoverGestureStartWasLeftSide() {
	return ADBHoverGestureStartWasLeftSide();
}

ADBBeginAnimationState *objc_ADBStartAnimation() {
	BeginAnimationState beginAnimationState = ADBStartAnimation();
	ADBBeginAnimationState *ret = [[ADBBeginAnimationState alloc] initWithX:beginAnimationState.x y:beginAnimationState.y];
	return ret;
}

void objc_ADBAnimateMove(NSInteger x, NSInteger y) {
	ADBAnimateMove((int)x, (int)y);
}

void objc_ADBEndAnimation() {
	ADBEndAnimation();
}

void objc_ADBSetTouchInput(BOOL isOn) {
	ADBSetTouchInput(isOn);
}

void objc_ADBSetHoverGestureDragging(BOOL isOn) {
	ADBSetHoverGestureDragging(isOn);
}
