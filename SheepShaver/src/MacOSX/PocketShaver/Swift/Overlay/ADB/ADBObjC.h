//
//  ADBObjC.h
//  PocketShaver
//
//  Created by Carl Björkman on 2025-12-31.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ADBBeginAnimationState : NSObject

@property NSInteger x;
@property NSInteger y;

- (instancetype)initWithX:(NSInteger)x y:(NSInteger)y;

@end

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBKeyDown(NSInteger key);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBKeyUp(NSInteger key);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBWriteMouseDown(NSInteger button);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBWriteMouseUp(NSInteger button);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBMouseClick(NSInteger button);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBMouseMoved(NSInteger x, NSInteger y);

// Moves the guest cursor to a UIWindow-base point via the compositor present
// rect, bypassing SDL (whose Catalyst window transposes on refocus and clamps
// mouse-x).
#ifdef __cplusplus
extern "C"
#endif
void objc_ADBMouseMovedFromWindowPoint(CGFloat winX, CGFloat winY);

// Sends scroll wheel steps to the guest (as keys, per "mousewheelmode").
// steps > 0 scrolls up.
#ifdef __cplusplus
extern "C"
#endif
void objc_ADBMouseWheelSteps(NSInteger steps);

// iPhone mouse mode: a touch made by AssistiveTouch, as the left mouse button.
#ifdef __cplusplus
extern "C"
#endif
void objc_ADBTouchMouseButton(BOOL isDown);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBEnableHoverModeWith(CGFloat offset_x, CGFloat offset_y);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBDisableHoverMode();

#ifdef __cplusplus
extern "C"
#endif
BOOL objc_ADBHoversOnMouseDown();

// The steering finger landed, so its side of the screen is determined anew
#ifdef __cplusplus
extern "C"
#endif
void objc_ADBBeginHoverGesture(void);

#ifdef __cplusplus
extern "C"
#endif
BOOL objc_ADBHoverGestureStartWasLeftSide();

#ifdef __cplusplus
extern "C"
#endif
ADBBeginAnimationState *objc_ADBStartAnimation();

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBAnimateMove(NSInteger x, NSInteger y);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBEndAnimation();

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBSetTouchInput(BOOL isOn);

#ifdef __cplusplus
extern "C"
#endif
void objc_ADBSetHoverGestureDragging(BOOL isOn);

NS_ASSUME_NONNULL_END
