/*
 *  adb.h - ADB emulation (mouse/keyboard)
 *
 *  Basilisk II (C) 1997-2008 Christian Bauer
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#ifndef ADB_H
#define ADB_H

#ifdef __cplusplus
extern "C"
#endif
struct BeginAnimationState {
    int x;
    int y;

    BeginAnimationState(int, int);
};

extern void ADBInit(void);
extern void ADBExit(void);

extern void ADBOp(uint8 op, uint8 *data);

extern void ADBMouseMoved(int x, int y);
extern void ADBMouseDown(int button);
extern void ADBMouseUp(int button);

extern void ADBKeyDown(int code);
extern void ADBKeyUp(int code);

extern void ADBWriteMouseDown(int button);
extern void ADBWriteMouseUp(int button);
extern void ADBMouseClick(int button);

extern void ADBInterrupt(void);
extern void ADBVBL(void);
extern void ADBInstall(void);
extern void ADBReset(void);

extern void ADBConfigure(int new_screen_width, int new_screen_height, int new_double_click_mouse_move_tolerance);
extern void ADBSetRelMouseMode(bool relative);
extern void ADBSetTouchInput(bool is_on);
extern bool ADBGetTouchInput(void);
extern bool ADBHoversOnMouseDown();
extern bool ADBIsHoverModeActive(void);
extern bool ADBIsRelativeMouseMode(void);
extern bool ADBHoverGestureStartWasLeftSide();
extern void ADBEnableHoverModeWith(int offset_x_inp, int offset_y_inp);
extern void ADBDisableHoverMode();

extern BeginAnimationState ADBStartAnimation();
extern void ADBAnimateMove(int x, int y);
extern void ADBEndAnimation();
extern void ADBSetHoverGestureDragging(bool is_on);

// For a host that runs a guest other than the classic Mac OS (the OS X guest).
// The entry points above still filter and queue input (touch tolerance, hover
// offsets, overlay clicks and keys); the host reads the result back with these
// instead of ADBInterrupt delivering it to a classic guest.
extern void ADBHostAttach(void);
extern void ADBHostDetach(void);
// Absolute cursor position, or (returns true) motion accumulated in relative mode
extern bool ADBHostReadPointer(int *x, int *y);
// Next queued key or button edge, oldest first across both queues (a right
// click is modifier down, click, modifier up). For ADB_HOST_BUTTON, x/y is the
// cursor position the button was queued at; for ADB_HOST_KEY, code is a Mac key code.
enum { ADB_HOST_KEY = 0, ADB_HOST_BUTTON = 1 };
extern bool ADBHostReadEdge(int *kind, int *code, bool *down, int *x, int *y);
// Places the absolute cursor (where relative motion left the guest's pointer)
extern void ADBHostSetPointer(int x, int y);
// Window-point cursor moves from the iOS gesture views (hover steering) go here
// while set, instead of to the classic video driver.
extern void (*ADBHostWindowPointHandler)(double winX, double winY);
// Relative mouse mode requests (the overlay's second-finger drag and toggle)
// go here while set, instead of to the classic video driver's mouse grab.
extern void (*ADBHostRelativeMouseHandler)(bool on);
// Scroll wheel steps from the Catalyst scroll recognizer (steps > 0 scrolls
// up) go here while set, instead of to the classic video driver.
extern void (*ADBHostMouseWheelHandler)(int steps);

#endif
