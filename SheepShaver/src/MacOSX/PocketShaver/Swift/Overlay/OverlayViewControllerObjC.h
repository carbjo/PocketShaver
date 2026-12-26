//
//  OverlayViewController.h
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-03.
//

#ifdef __cplusplus
extern "C"
#endif
void objc_initOverlayViewController(void);

#ifdef __cplusplus
extern "C"
#endif
void objc_reportVideoSize(unsigned short width, unsigned short height, unsigned int depth);

/// Reports the size of the area that takes touch input, when it isn't the whole screen
/// that `UIScreen` reports.
#ifdef __cplusplus
extern "C"
#endif
void objc_reportInputAreaSize(double width, double height);

#ifdef __cplusplus
extern "C"
#endif
void objc_reportRelativeMouseModeEnabled();

#ifdef __cplusplus
extern "C"
#endif
void objc_reportRelativeMouseModeDisabled();
