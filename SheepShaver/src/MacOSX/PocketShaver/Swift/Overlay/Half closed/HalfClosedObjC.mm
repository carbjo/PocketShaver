//
//  HalfClosedObjC.mm
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-26.
//

#import "HalfClosedObjC.h"
#include <SDL2/SDL.h>
#include "metal_compositor.h"

// UIHingeInteraction needs the iOS 27.1 SDK. Older SDKs build without the mode.
#if !TARGET_OS_MACCATALYST && defined(__IPHONE_27_1) && __IPHONE_OS_VERSION_MAX_ALLOWED >= __IPHONE_27_1
#define HAS_HINGE_API 1
#else
#define HAS_HINGE_API 0
#endif

void objc_observeHingeState(UIView *view, void (^handler)(HingeState)) {
#if HAS_HINGE_API
	if (@available(iOS 27.1, *)) {
		UIHingeInteraction *interaction = [[UIHingeInteraction alloc] initWithUpdateHandler:^(UIHingeInteraction *, UIHingeInteractionUpdate *update) {
			// The view is out of the hierarchy, for instance behind the preferences.
			// The state is delivered again when it returns.
			if (!update.hinge) return;

			switch (update.hinge.status) {
				case UIHingeStatusClosed:
					handler(HingeStateClosed);
					break;
				case UIHingeStatusPartiallyOpen:
					handler(HingeStatePartiallyOpen);
					break;
				case UIHingeStatusFullyOpen:
					handler(HingeStateFullyOpen);
					break;
				default:
					handler(HingeStateUnknown);
					break;
			}
		}];
		[view addInteraction:interaction];
	}
#endif
}

void objc_setAllowsPortraitDuringEmulation(BOOL allowsPortrait) {
	SDL_SetHint(SDL_HINT_ORIENTATIONS, allowsPortrait ? "LandscapeLeft LandscapeRight Portrait" :
		"LandscapeLeft LandscapeRight");
}

void objc_enableHalfClosedLayout(HalfClosedTouchArea touchArea) {
	MetalCompositorSetHalfClosedLayout(touchArea == HalfClosedTouchAreaUpperHalf ?
									   kHalfClosedLayoutTouchUpperHalf :
									   kHalfClosedLayoutTouchLowerHalf);
}

void objc_disableHalfClosedLayout(void) {
	MetalCompositorSetHalfClosedLayout(kHalfClosedLayoutOff);
}
