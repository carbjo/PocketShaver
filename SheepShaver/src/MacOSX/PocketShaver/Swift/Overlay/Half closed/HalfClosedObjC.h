//
//  HalfClosedObjC.h
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-26.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, HingeState) {
	HingeStateUnknown,
	HingeStateClosed,
	HingeStatePartiallyOpen,
	HingeStateFullyOpen
};

/// Where touches that move the guest's mouse land while half closed.
typedef NS_ENUM(NSInteger, HalfClosedTouchArea) {
	HalfClosedTouchAreaLowerHalf,
	HalfClosedTouchAreaUpperHalf
};

#ifdef __cplusplus
extern "C" {
#endif

/// Calls the handler with the current hinge state and whenever it changes, for
/// as long as the view exists. Does nothing on devices and OS versions without
/// hinge support.
void objc_observeHingeState(UIView *view, void (^handler)(HingeState));

/// Lets the emulator follow the device to portrait even though it was booted in
/// landscape, or locks it to landscape again. iOS never allows upside down on the
/// iPhone Duo.
void objc_setAllowsPortraitDuringEmulation(BOOL allowsPortrait);

/// Moves the emulated screen to the upper half and maps touches from the given
/// half to it.
void objc_enableHalfClosedLayout(HalfClosedTouchArea touchArea);

/// Shows the emulated screen on, and maps touches from, the whole screen.
void objc_disableHalfClosedLayout(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
