/*
 *  osxhost_sdl.cpp - SDL host video, input, audio and clipboard for the Mac OS X guest
 *
 *	(C) 2026 RandoOnSteam (battlemageloveryt@gmail.com)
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
#include "sysdeps.h"
#include "my_sdl.h"
#if defined(_WIN32)
#include <windows.h>
#endif
#include "osxhost.h"
#include "osxmachine.h"
#include "bincue.h"
#include <atomic>
#include <cmath>
#include <chrono>
#include <cstdlib>
#include <mutex>
#include <thread>
#ifdef ENABLE_EMULATOR_MONITOR
#include "emulator_monitor.h"
#endif
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if TARGET_OS_IPHONE
// utils_ios.mm: drops SDL 3's pinch recognizers, which take two-finger touches
// from the overlay and throw when SDL replaces its view during a pinch
extern "C" void PocketShaverRemoveSDLPinchGestures(void);
#include <vector>
#include "MonitorResolutionsObjC.h"
#include "OverlayViewControllerObjC.h"
#include "MiscellaneousSettingsObjCCppHeader.h"
#include "PreferencesViewControllerObjCCppHeader.h"
#include "NetworkSettingsObjCCppHeader.h"
// utils_ios.mm: keeps SDL's Playback audio session from ducking other apps
void install_audio_session_no_duck_hook(void);
#include "adb.h"
#include "prefs.h"
// clip_ios.mm: host clipboard through PocketShaver's clipboard sharing, which
// honors the automatic/manual setting and never polls UIPasteboard (reading it
// shows iOS's paste permission prompt)
char *OsxGuestClipTakeHostText(void);
void OsxGuestClipPublishGuestText(const char *utf8);
int OsxGuestClipUrgent(void);
void OsxGuestClipFetched(void);
#endif
#if TARGET_OS_MACCATALYST
// Defined in PreferencesViewControllerObjC.mm - drains AppKit's NSEvent queue so
// UIKit input stays live while the emulator owns the main thread on Catalyst.
extern "C" void catalyst_pump_appkit_events(void);
// objc_apply_catalyst_emulation_fullscreen (PreferencesViewControllerObjCCppHeader.h):
// the "catalystfullscreen" pref, which classic mode applies from VideoInit (video_sdl3.cpp)
extern "C" void PocketShaverRunOnMainSync(void (*fn)(void *), void *arg);
static void OsxGuestHostApplyFullScreen(void *)
{
	objc_apply_catalyst_emulation_fullscreen();
}
#endif
// iOS devices: frames go to a private XRGB8888 surface shown by a UIImageView
// that aspect-fits it into SDL's window (utils_ios.mm), never through SDL's
// window surface. With SDL2 that surface does not reach the screen; with SDL3
// it is stretched over the whole window, and the renderer behind it would
// hold the window the GL bridge's compositor claims for the GPU.
#if TARGET_OS_IPHONE && !TARGET_OS_MACCATALYST
#define OSXHOSTCPUFRAME 1
#if SDL_VERSION_ATLEAST(3, 0, 0)
#define OsxGuestHostCreateFrame(width, height) SDL_CreateSurface(width, height, SDL_PIXELFORMAT_XRGB8888)
#define OsxGuestHostFreeFrame SDL_DestroySurface
#else
#define OsxGuestHostCreateFrame(width, height) SDL_CreateRGBSurfaceWithFormat(0, width, height, 32, SDL_PIXELFORMAT_RGB888)
#define OsxGuestHostFreeFrame SDL_FreeSurface
#endif
#else
#define OSXHOSTCPUFRAME 0
#endif
// Mac Catalyst with SDL2: SDL's window surface follows the Catalyst window,
// not the size asked for, so a guest frame that doesn't match it is drawn
// into a staging surface and aspect-fit into the window (as SDL3 does).
#if TARGET_OS_MACCATALYST && SDL_VERSION_ATLEAST(2, 0, 0) && !SDL_VERSION_ATLEAST(3, 0, 0)
#define OSXHOSTSTAGING2 1
#include <stdarg.h>
// utils_ios.mm: safe-area top of SDL's UIWindow, in points
extern "C" double PocketShaverSDLWindowInsetTop(void);
#else
#define OSXHOSTSTAGING2 0
#endif
// Mac Catalyst with SDL3: the window surface spans SDL's whole view, whose top
// can sit under the title bar, which swallows clicks (the guest's menu bar
// would be unreachable). The frame is drawn, and the pointer mapped, below it.
#if TARGET_OS_MACCATALYST && SDL_VERSION_ATLEAST(3, 0, 0)
#define OSXHOSTINSET3 1
// utils_ios.mm: points of SDL's view under the title bar, and the view's
// origin in its UIWindow
extern "C" double PocketShaverSDLWindowInsetTop(void);
extern "C" void PocketShaverSDLViewOrigin(double *out_x, double *out_y);
#else
#define OSXHOSTINSET3 0
#endif
#if TARGET_OS_IPHONE && (SDL_VERSION_ATLEAST(3, 0, 0) || OSXHOSTCPUFRAME)
// utils_ios.mm: shows a CPU frame in a UIImageView over SDL's view, the same
// fallback classic mode uses when SDL3 has no window surface.
extern "C" void PocketShaverPresentCPUFrame(const void *pixels, int w, int h, int pitch);
// utils_ios.mm: hides that view until the next CPU frame
extern "C" void PocketShaverHideCPUFrame(void);
#endif
#if OSXHOSTCPUFRAME
// utils_ios.mm: where the CPU frame view sits, in window points
extern "C" void MetalCompositorGetPresentRect(int *out_x, int *out_y, int *out_w, int *out_h);
#endif

SDL_Surface *SDLSetVideoModeQuietly(int width, int height, int depth, Uint32 flags);
#if SDL_VERSION_ATLEAST(2, 0, 0)
extern SDL_Window *sdl_window;
#define OSXVIDEOFLAGS 0
#else
#define OSXVIDEOFLAGS SDL_SWSURFACE
#endif
typedef struct OsxKeyMapping {
	int sdlkey;
	int adbcode;
} OsxKeyMapping;

struct OsxHostVideo {
	SDL_Surface *screen;
	int captured;
	int width;
	int height;
	int rowbytes;
	OsxHostInput input;
	void *context;
	uint8 *capture;
#if TARGET_OS_IPHONE
	// Cursor position last sent to the guest from ADB's state
	int adbx;
	int adby;
	// Whether SDL's window is in relative mouse mode
	int sdlrelative;
	// Sub-pixel motion not yet sent (touch moves by fractions of a point)
	float motionx;
	float motiony;
#endif
#ifdef ENABLE_EMULATOR_MONITOR
	EmulatorMonitor *monitor;
#endif
#if SDL_VERSION_ATLEAST(3, 0, 0) || OSXHOSTSTAGING2
	SDL_Surface *window;
	SDL_Surface *staging;
#endif
#if SDL_VERSION_ATLEAST(3, 0, 0) || OSXHOSTSTAGING2
	// Surface the last frame was drawn into; a different one starts without
	// the frame, so the guest has to resend every row (OSXHOSTREDRAW).
	SDL_Surface *target;
	int targetwidth;
	int targetheight;
#endif
#if SDL_VERSION_ATLEAST(3, 0, 0) && !OSXHOSTCPUFRAME
	// Staged frame copied at a whole-pixel scale (OsxGuestHostPlaceFrame):
	// framesrc of the guest frame lands, framescale times as large, at
	// framedst of the window surface. 0: stretched over the window instead.
	int framescale;
	SDL_Rect framesrc;
	SDL_Rect framedst;
	int surfacewidth;
	int surfaceheight;
	// Window surface the frame was last placed in
	SDL_Surface *placedwindow;
	int placedwidth;
	int placedheight;
#endif
#if OSXHOSTSTAGING2
	SDL_Surface *lastwindow;
	int windowwidth;
	int windowheight;
	int targetlogs;
	int presentlogs;
#endif
#if OSXHOSTSTAGING2 || OSXHOSTINSET3
	// Safe-area top (the title bar when windowed), read per window surface
	SDL_Surface *insetwindow;
	int insetwidth;
	int insetheight;
	int insetpoints;
	int insettop;
#endif
#if OSXHOSTINSET3
	// SDL's view origin in the UIWindow (hover reports UIWindow points)
	double viewx;
	double viewy;
#endif
};

#if OSXHOSTSTAGING2 || TARGET_OS_IPHONE
#define OSXHOSTLOG 1
#include <stdarg.h>
const char *document_directory();
// osxhost.log next to osxguest.log: the app's working directory, or Documents
// where that is read-only (iOS devices run from inside the app bundle's folder)
static void OsxGuestHostLog(const char *format, ...)
{
	static FILE *file;
	static int failed;
	va_list args;
	if (!file && !failed) {
		file = fopen("osxhost.log", "w");
		if (!file) {
			const char *documents = document_directory();
			char path[1024];
			if (documents && documents[0]) {
				snprintf(path, sizeof(path), "%s/osxhost.log", documents);
				file = fopen(path, "w");
			}
		}
		if (!file)
			failed = 1;
	}
	if (!file)
		return;
	va_start(args, format);
	vfprintf(file, format, args);
	va_end(args);
	fflush(file);
}
#endif

#if SDL_VERSION_ATLEAST(2, 0, 0) /* SDL2+ -> SDL1 names we use */
	#define SDLK_KP0 SDLK_KP_0
	#define SDLK_KP1 SDLK_KP_1
	#define SDLK_KP2 SDLK_KP_2
	#define SDLK_KP3 SDLK_KP_3
	#define SDLK_KP4 SDLK_KP_4
	#define SDLK_KP5 SDLK_KP_5
	#define SDLK_KP6 SDLK_KP_6
	#define SDLK_KP7 SDLK_KP_7
	#define SDLK_KP8 SDLK_KP_8
	#define SDLK_KP9 SDLK_KP_9
	#define SDLK_LSUPER SDLK_LGUI
	#define SDLK_RSUPER SDLK_RGUI
#endif /* SDL_VERSION_ATLEAST(2, 0, 0) */
#if SDL_VERSION_ATLEAST(3, 0, 0)
#define OSXSDLSUCCESS true
#define OSXEVENTQUIT SDL_EVENT_QUIT
#define OSXEVENTMOTION SDL_EVENT_MOUSE_MOTION
#define OSXEVENTBUTTONDOWN SDL_EVENT_MOUSE_BUTTON_DOWN
#define OSXEVENTBUTTONUP SDL_EVENT_MOUSE_BUTTON_UP
#define OSXEVENTWHEEL SDL_EVENT_MOUSE_WHEEL
#define OSXEVENTWINDOW SDL_EVENT_WINDOW_EXPOSED
#define OSXEVENTKEYDOWN SDL_EVENT_KEY_DOWN
#define OSXEVENTKEYUP SDL_EVENT_KEY_UP
#define OSXEVENTKEY(event) ((event).key.key)
#define OSXKMODALT SDL_KMOD_ALT
#else
#define OSXSDLSUCCESS 0
#define OSXEVENTQUIT SDL_QUIT
#define OSXEVENTMOTION SDL_MOUSEMOTION
#define OSXEVENTBUTTONDOWN SDL_MOUSEBUTTONDOWN
#define OSXEVENTBUTTONUP SDL_MOUSEBUTTONUP
#define OSXEVENTWHEEL SDL_MOUSEWHEEL
#define OSXEVENTWINDOW SDL_WINDOWEVENT
#define OSXEVENTKEYDOWN SDL_KEYDOWN
#define OSXEVENTKEYUP SDL_KEYUP
#define OSXEVENTKEY(event) ((event).key.keysym.sym)
#define OSXKMODALT KMOD_ALT
#endif
// ADB Command is 0x37 and Option 0x3a. Apple keyboards put Command next to
// the space bar, so it maps straight across; on PC keyboards Alt sits there
// instead and stands in for Command, as with SheepShaver's swap_opt_cmd.
#ifdef __APPLE__
#define OSXKEYALT 0x3a
#define OSXKEYGUI 0x37
#else
#define OSXKEYALT 0x37
#define OSXKEYGUI 0x3a
#endif
static int OsxGuestMapKey(int key)
{
	static const OsxKeyMapping mappings[] = {
		{ 'a', 0x00 }, { 's', 0x01 }, { 'd', 0x02 }, { 'f', 0x03 }, { 'h', 0x04 },
		{ 'g', 0x05 }, { 'z', 0x06 }, { 'x', 0x07 }, { 'c', 0x08 }, { 'v', 0x09 },
		{ 'b', 0x0b }, { 'q', 0x0c }, { 'w', 0x0d }, { 'e', 0x0e }, { 'r', 0x0f },
		{ 'y', 0x10 }, { 't', 0x11 }, { SDLK_1, 0x12 }, { SDLK_2, 0x13 }, { SDLK_3, 0x14 },
		{ SDLK_4, 0x15 }, { SDLK_6, 0x16 }, { SDLK_5, 0x17 }, { SDLK_EQUALS, 0x18 }, { SDLK_9, 0x19 },
		{ SDLK_7, 0x1a }, { SDLK_MINUS, 0x1b }, { SDLK_8, 0x1c }, { SDLK_0, 0x1d }, { SDLK_RIGHTBRACKET, 0x1e },
		{ 'o', 0x1f }, { 'u', 0x20 }, { SDLK_LEFTBRACKET, 0x21 }, { 'i', 0x22 }, { 'p', 0x23 },
		{ SDLK_RETURN, 0x24 }, { 'l', 0x25 }, { 'j', 0x26 }, { '\'', 0x27 }, { 'k', 0x28 },
		{ SDLK_SEMICOLON, 0x29 }, { SDLK_BACKSLASH, 0x2a }, { SDLK_COMMA, 0x2b }, { SDLK_SLASH, 0x2c },
		{ 'n', 0x2d }, { 'm', 0x2e }, { SDLK_PERIOD, 0x2f }, { SDLK_TAB, 0x30 }, { SDLK_SPACE, 0x31 },
		{ '`', 0x32 }, { SDLK_BACKSPACE, 0x33 }, { SDLK_ESCAPE, 0x35 }, { SDLK_LCTRL, 0x36 },
		{ SDLK_RCTRL, 0x36 }, { SDLK_LALT, OSXKEYALT }, { SDLK_RALT, OSXKEYALT }, { SDLK_LSHIFT, 0x38 },
		{ SDLK_RSHIFT, 0x38 }, { SDLK_CAPSLOCK, 0x39 }, { SDLK_LSUPER, OSXKEYGUI }, { SDLK_RSUPER, OSXKEYGUI },
		{ SDLK_LEFT, 0x3b }, { SDLK_RIGHT, 0x3c }, { SDLK_DOWN, 0x3d }, { SDLK_UP, 0x3e },
		{ SDLK_KP_PERIOD, 0x41 }, { SDLK_KP_MULTIPLY, 0x43 }, { SDLK_KP_PLUS, 0x45 }, { SDLK_KP_DIVIDE, 0x4b },
		{ SDLK_KP_ENTER, 0x4c }, { SDLK_KP_MINUS, 0x4e }, { SDLK_KP_EQUALS, 0x51 }, { SDLK_KP0, 0x52 },
		{ SDLK_KP1, 0x53 }, { SDLK_KP2, 0x54 }, { SDLK_KP3, 0x55 }, { SDLK_KP4, 0x56 }, { SDLK_KP5, 0x57 },
		{ SDLK_KP6, 0x58 }, { SDLK_KP7, 0x59 }, { SDLK_KP8, 0x5b }, { SDLK_KP9, 0x5c }, { SDLK_F5, 0x60 },
		{ SDLK_F6, 0x61 }, { SDLK_F7, 0x62 }, { SDLK_F3, 0x63 }, { SDLK_F8, 0x64 }, { SDLK_F9, 0x65 },
		{ SDLK_F11, 0x67 }, { SDLK_F10, 0x6d }, { SDLK_F12, 0x6f }, { SDLK_HOME, 0x73 }, { SDLK_PAGEUP, 0x74 },
		{ SDLK_DELETE, 0x75 }, { SDLK_F4, 0x76 }, { SDLK_END, 0x77 }, { SDLK_F2, 0x78 }, { SDLK_PAGEDOWN, 0x79 },
		{ SDLK_F1, 0x7a }
	};
	int index;
	for (index = 0; index < (int)(sizeof(mappings) / sizeof(mappings[0])); index++)
		if (mappings[index].sdlkey == key)
			return mappings[index].adbcode;
	return -1;
}

#if TARGET_OS_IPHONE
// Opt-F5 toggles relative mouse mode and Opt-F6 opens the preferences, as
// classic's on_sdl_event_generated (video_sdl2.cpp) does. Both edges of the
// F-key are kept from the guest, so it never sees a lone F5/F6 press; the
// action runs on release, posted to the main queue to leave the event pump.
static bool OsxGuestHostHotkey(int key, bool down)
{
	static int held;	// hotkey whose press was kept from the guest
	if (key != (int)SDLK_F5 && key != (int)SDLK_F6)
		return false;
	if (down) {
		if (held != key && !(SDL_GetModState() & OSXKMODALT))
			return false;
		held = key;
		return true;
	}
	if (held != key)
		return false;
	held = 0;
	if (key == (int)SDLK_F5)
		cpp_toggle_relative_mouse_on_main();
	else
		objc_displayPreferencesDuringEmulationOnMain();
	return true;
}
#endif

static int OsxGuestHostButton(int button)
{
	if (button == SDL_BUTTON_LEFT)
		return 0;
	if (button == SDL_BUTTON_RIGHT)
		return 1;
	if (button == SDL_BUTTON_MIDDLE)
		return 2;
#if !SDL_VERSION_ATLEAST(2, 0, 0)
	if (button == SDL_BUTTON_WHEELUP)
		return 3;
	if (button == SDL_BUTTON_WHEELDOWN)
		return 4;
#endif
	return -1;
}
#if SDL_VERSION_ATLEAST(2, 0, 0) && !TARGET_OS_MACCATALYST
static int OsxGuestHostWheelButton(int wheely)
{
	if (wheely > 0)
		return 3; /* up */
	if (wheely < 0)
		return 4; /* down */
	return -1;
}
#endif
#ifdef ENABLE_EMULATOR_MONITOR
static void OsxGuestMonitorInput(void *context, int operation, int first, int second)
{
	OsxHostVideo *video = (OsxHostVideo *)context;
	switch (operation) {
	case EMULATOR_MONITOR_MOUSE:
		video->input(video->context, OSXHOSTMOUSE, first, second);
		break;
	case EMULATOR_MONITOR_MOUSEDOWN:
		video->input(video->context, OSXHOSTBUTTON, first, 1);
		break;
	case EMULATOR_MONITOR_MOUSEUP:
		video->input(video->context, OSXHOSTBUTTON, first, 0);
		break;
	case EMULATOR_MONITOR_WHEEL:
		video->input(video->context, OSXHOSTWHEEL, first, 0);
		break;
	case EMULATOR_MONITOR_KEYDOWN:
		video->input(video->context, OSXHOSTKEY, first, 1);
		break;
	case EMULATOR_MONITOR_KEYUP:
		video->input(video->context, OSXHOSTKEY, first, 0);
		break;
	}
}
#endif

#if OSXHOSTCPUFRAME
// Points to guest pixels through the aspect-fit frame view. A UIWindow point
// (the overlay's steering finger) maps through the frame view's rect in the
// window. A point of SDL's own mouse events is in SDL's view, which the frame
// view fills: the overlay's keyboard mode translates that view up inside the
// window, which moves the window rect but not SDL's coordinates, so those map
// within the view itself, as the classic guest does (video_sdl2.cpp).
static void OsxGuestHostMapPoint(OsxHostVideo *video, Sint32 *x, Sint32 *y, int clamp, int sdlview)
{
	int left = 0, top = 0, width = 0, height = 0;
	if (sdlview)
		SDL_GetWindowSize(sdl_window, &width, &height);
	else
		MetalCompositorGetPresentRect(&left, &top, &width, &height);
	if (width <= 0 || height <= 0 || video->width <= 0 || video->height <= 0)
		return;
	// UIViewContentModeScaleAspectFit centres the frame inside the view
	if (width * video->height > height * video->width) {
		int fitted = height * video->width / video->height;
		left += (width - fitted) / 2;
		width = fitted;
	} else {
		int fitted = width * video->height / video->width;
		top += (height - fitted) / 2;
		height = fitted;
	}
	*x = (Sint32)((int64)(*x - left) * video->width / width);
	*y = (Sint32)((int64)(*y - top) * video->height / height);
	if (!clamp)
		return;
	if (*x < 0) *x = 0;
	if (*y < 0) *y = 0;
	if (*x >= video->width) *x = video->width - 1;
	if (*y >= video->height) *y = video->height - 1;
}
#endif

#if OSXHOSTSTAGING2
// The guest frame aspect-fit and centred in a width x height area, below
// the top rows the title bar covers
static void OsxGuestHostFitRect(OsxHostVideo *video, int width, int height, int top, SDL_Rect *rect)
{
	if (top < 0 || top >= height)
		top = 0;
	height -= top;
	rect->w = width;
	rect->h = (int)((int64)video->height * width / video->width);
	if (rect->h > height) {
		rect->h = height;
		rect->w = (int)((int64)video->width * height / video->height);
	}
	rect->x = (width - rect->w) / 2;
	rect->y = top + (height - rect->h) / 2;
}

// Window points to guest pixels through the same fit the blit uses
static void OsxGuestHostMapWindowPoint(OsxHostVideo *video, Sint32 *x, Sint32 *y, int clamp)
{
	int width, height;
	SDL_Rect rect;
	SDL_GetWindowSize(sdl_window, &width, &height);
	if (width <= 0 || height <= 0 || video->width <= 0 || video->height <= 0 ||
		(width == video->width && height == video->height))
		return;
	OsxGuestHostFitRect(video, width, height, video->insetpoints, &rect);
	if (rect.w <= 0 || rect.h <= 0)
		return;
	*x = (Sint32)((int64)(*x - rect.x) * video->width / rect.w);
	*y = (Sint32)((int64)(*y - rect.y) * video->height / rect.h);
	if (!clamp)
		return;
	if (*x < 0) *x = 0;
	if (*y < 0) *y = 0;
	if (*x >= video->width) *x = video->width - 1;
	if (*y >= video->height) *y = video->height - 1;
}
#endif

#if TARGET_OS_IPHONE
// On iOS the pointer goes through ADB as it does for the classic guest, so
// the touch filtering, hover offsets and overlay buttons/keys all apply; the
// result is read back each event pump (OsxGuestHostDrainAdb).
static OsxHostVideo *osx_adb_video;

// A point in SDL window space (UIWindow points on iOS) to guest pixels.
// sdlview: the point is from SDL's own mouse events, in SDL's view.
static void OsxGuestHostWindowToGuest(OsxHostVideo *video, double wx, double wy, int clamp, int sdlview, int *gx, int *gy)
{
#if SDL_VERSION_ATLEAST(3, 0, 0) && !OSXHOSTCPUFRAME
	int width, height;
	SDL_GetWindowSize(sdl_window, &width, &height);
	*gx = (int)wx;
	*gy = (int)wy;
	if (video->framescale && width > 0 && height > 0) {
		// Window points to surface pixels (the title bar band included in
		// framedst), then down by the frame's whole-pixel scale
		double px = wx * video->surfacewidth / width - video->framedst.x;
		double py = wy * video->surfaceheight / height - video->framedst.y;
		*gx = (int)floor(px / video->framescale) + video->framesrc.x;
		*gy = (int)floor(py / video->framescale) + video->framesrc.y;
	} else {
#if OSXHOSTINSET3
		// Same band OsxGuestHostPresent leaves above the frame
		if (video->insetpoints > 0 && video->insetpoints < height) {
			wy -= video->insetpoints;
			height -= video->insetpoints;
		}
#endif
		if (width > 0 && height > 0) {
			*gx = (int)(wx * video->width / width);
			*gy = (int)(wy * video->height / height);
		}
	}
	if (clamp) {
		if (*gx < 0) *gx = 0;
		if (*gy < 0) *gy = 0;
		if (*gx >= video->width) *gx = video->width - 1;
		if (*gy >= video->height) *gy = video->height - 1;
	}
#else
	Sint32 x = (Sint32)wx, y = (Sint32)wy;
	(void)sdlview;
#if OSXHOSTCPUFRAME
	OsxGuestHostMapPoint(video, &x, &y, clamp, sdlview);
#elif OSXHOSTSTAGING2
	OsxGuestHostMapWindowPoint(video, &x, &y, clamp);
#endif
	*gx = (int)x;
	*gy = (int)y;
#endif
}

// GestureInputView's steering finger while hover mode owns the cursor; outside
// it SDL's own motion drives the cursor, as in video_sdl2.cpp. Unclamped: the
// hover offset is added after this and ADBMouseMoved pins the final position.
static void OsxGuestHostWindowPoint(double winX, double winY)
{
	int x, y;
	if (!osx_adb_video || !ADBIsHoverModeActive())
		return;
#if OSXHOSTINSET3
	// UIWindow points to SDL view points, the space of SDL's own events
	winX -= osx_adb_video->viewx;
	winY -= osx_adb_video->viewy;
#endif
	OsxGuestHostWindowToGuest(osx_adb_video, winX, winY, 0, 0, &x, &y);
	ADBMouseMoved(x, y);
}

// Catalyst: SDL takes wheel input from GCMouse, which gets no scroll events
// there, so GestureInputView's scroll recognizer sends steps here (steps > 0
// scrolls up). Held until the next event pump, which runs the guest's input.
static int osx_pending_wheel;

static void OsxGuestHostMouseWheel(int steps)
{
	if (osx_adb_video && steps)
		__atomic_fetch_add(&osx_pending_wheel, steps, __ATOMIC_RELAXED);
}

static void OsxGuestHostDrainWheel(OsxHostVideo *video)
{
	int steps = __atomic_exchange_n(&osx_pending_wheel, 0, __ATOMIC_RELAXED);
	if (steps)
		video->input(video->context, OSXHOSTWHEEL, steps, 0);
}

static void OsxGuestHostSendPointer(OsxHostVideo *video, int x, int y)
{
	if (x == video->adbx && y == video->adby)
		return;
	video->adbx = x;
	video->adby = y;
	video->input(video->context, OSXHOSTMOUSE, x, y);
}

// ADB's cursor to the guest. In ADB's relative mode (the overlay's
// second-finger drag, or relative mouse turned on) ADB holds motion, which
// moves the guest's absolute pointer unless the guest has captured it.
static void OsxGuestHostDrainPointer(OsxHostVideo *video)
{
	int x, y;
	if (ADBHostReadPointer(&x, &y)) {
		if (!x && !y)
			return;
		if (video->captured) {
			video->input(video->context, OSXHOSTMOTION, x, y);
			return;
		}
		x += video->adbx;
		y += video->adby;
		if (x < 0) x = 0;
		if (y < 0) y = 0;
		if (x >= video->width) x = video->width - 1;
		if (y >= video->height) y = video->height - 1;
		OsxGuestHostSendPointer(video, x, y);
	} else if (!video->captured)
		OsxGuestHostSendPointer(video, x, y);
}

static void OsxGuestHostDrainAdb(OsxHostVideo *video)
{
	int kind, code, x, y;
	bool down;
	while (ADBHostReadEdge(&kind, &code, &down, &x, &y)) {
		if (kind == ADB_HOST_KEY) {
			video->input(video->context, OSXHOSTKEY, code, down ? 1 : 0);
			continue;
		}
		// A button's queued position is a cursor position only in absolute
		// mode; otherwise the motion so far goes out first. A captured pointer
		// moves by SDL's relative motion alone.
		if (video->captured || ADBIsRelativeMouseMode())
			OsxGuestHostDrainPointer(video);
		else
			OsxGuestHostSendPointer(video, x, y);
		video->input(video->context, OSXHOSTBUTTON, code, down ? 1 : 0);
	}
	OsxGuestHostDrainPointer(video);
}

// SDL reports relative motion while the guest captures the pointer or ADB is
// in relative mode, as driver_base::update_mouse_grab does for classic. Only
// for a real pointer (iPad mouse passthrough), though: SDL's mouse events from
// touches are absolute, and SDL 3 drops absolute motion while the window is in
// relative mode, so a captured pointer (a full-screen GL context) or the
// overlay's relative mouse would stop moving. Touch motion already carries
// xrel without it. Called every event pump, since passthrough can change.
static void OsxGuestHostUpdateSdlRelative(OsxHostVideo *video)
{
	int relative = (video->captured || ADBIsRelativeMouseMode()) && !ADBGetTouchInput();
	if (relative == video->sdlrelative)
		return;
	video->sdlrelative = relative;
#if SDL_VERSION_ATLEAST(3, 0, 0)
	SDL_SetWindowRelativeMouseMode(sdl_window, relative != 0);
#else
	SDL_SetRelativeMouseMode(relative ? SDL_TRUE : SDL_FALSE);
#endif
}

// cpp_setRelativeMouseMode in place of driver_base::grab_mouse/ungrab_mouse
static void OsxGuestHostRelativeMouse(bool on)
{
	OsxHostVideo *video = osx_adb_video;
	if (!video || on == ADBIsRelativeMouseMode())
		return;
	// Motion measured in the mode that is ending goes out first
	OsxGuestHostDrainPointer(video);
	ADBSetRelMouseMode(on);
	// ADBSetRelMouseMode zeroes the cursor; absolute mode (and the hover
	// side detection) resumes from where relative motion left the pointer
	if (!on)
		ADBHostSetPointer(video->adbx, video->adby);
	OsxGuestHostUpdateSdlRelative(video);
	// What grab_mouse/ungrab_mouse report. The overlay's model only flips its
	// state (and the toggle button) on the matching notification.
	if (on)
		objc_reportRelativeMouseModeEnabled();
	else
		objc_reportRelativeMouseModeDisabled();
}
#endif

OsxHostVideo *OsxGuestHostOpen(int width, int height, OsxHostInput input, void *context)
{
	OsxHostVideo *video;
	if (SDL_Init(SDL_INIT_VIDEO) != OSXSDLSUCCESS)
		return NULL;
	video = new OsxHostVideo;
	memset(video, 0, sizeof(*video));
	video->width = width;
	video->height = height;
	video->rowbytes = width * 4;
	video->input = input;
	video->context = context;
#if !SDL_VERSION_ATLEAST(2, 0, 0)
	SDL_WM_SetCaption("SheepShaver - Mac OS X", "SheepShaver");
#endif
#if SDL_VERSION_ATLEAST(2, 0, 0) && !defined(__APPLE__)
	// Prefer the native window framebuffer. macOS (Cocoa) has none, so there
	// forcing "0" makes SDL_GetWindowSurface() fail with "Window framebuffer
	// support not available"; let SDL fall back to its renderer-backed one.
	SDL_SetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION, "0");
#elif SDL_VERSION_ATLEAST(2, 0, 0) && defined(GFXACCEL_USE_OPENGL) && !defined(GFXACCEL_USE_SDLGPU)
	// On macOS the window surface is backed by an SDL renderer, Metal by default.
	// The Metal renderer recreates the window without SDL_WINDOW_OPENGL, after which
	// the GL bridge's compositor cannot create its context ("The specified window
	// isn't an OpenGL window") and guest OpenGL falls back to the guest's software
	// renderer. Back the surface with the OpenGL renderer so the window stays GL.
	SDL_SetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION, "opengl");
#endif
#if OSXHOSTCPUFRAME
	// The window is still needed for input; its surface is not
	{
		SDL_Surface *surface = SDLSetVideoModeQuietly(width, height, 32, OSXVIDEOFLAGS);
		if (!sdl_window) {
			OsxGuestHostClose(video);
			return NULL;
		}
#if SDL_VERSION_ATLEAST(3, 0, 0)
		// A plain surface when the window has none (the usual case on a
		// Retina screen); SDL owns a window surface
		if (surface && !SDL_WindowHasSurface(sdl_window))
			SDL_DestroySurface(surface);
#else
		(void)surface;
#endif
	}
	video->screen = OsxGuestHostCreateFrame(width, height);
#else
	video->screen = SDLSetVideoModeQuietly(width, height, 32, OSXVIDEOFLAGS);
#endif
	if (!video->screen) {
		OsxGuestHostClose(video);
		return NULL;
	}
#if SDL_VERSION_ATLEAST(2, 0, 0)
	SDL_SetWindowTitle(sdl_window, "SheepShaver - Mac OS X");
#endif
#if SDL_VERSION_ATLEAST(3, 0, 0)
#if !OSXHOSTCPUFRAME
	if (video->screen != SDL_GetWindowSurface(sdl_window))
		video->staging = video->screen;
#endif
	SDL_HideCursor();
#else
	SDL_ShowCursor(SDL_DISABLE);
#endif
#ifdef ENABLE_EMULATOR_MONITOR
	video->monitor = new EmulatorMonitor();
	if (!video->monitor->Start()) {
		delete video->monitor;
		video->monitor = NULL;
	}
#endif
#if OSXHOSTSTAGING2
	OsxGuestHostLog("open %dx%d: surface %dx%d %s\n", width, height, video->screen->w, video->screen->h,
		SDL_GetPixelFormatName(video->screen->format->format));
	// Windowed: size the window's content to the guest (no-op in full screen)
	objc_resize_catalyst_window_for_guest(width, height);
#endif
#if TARGET_OS_IPHONE
	// The classic path injects the overlay in ClassicSessionStart, which the
	// OS X guest never runs. SDL's view controller exists now that the window
	// is open; a session restart finds the overlay already embedded.
	ADBHostAttach();
	// Classic sets this in its video driver's init (video_sdl2.cpp)
	ADBSetTouchInput(!objc_getIPadMousePassthroughOn());
	osx_adb_video = video;
	ADBHostWindowPointHandler = OsxGuestHostWindowPoint;
	ADBHostRelativeMouseHandler = OsxGuestHostRelativeMouse;
	__atomic_store_n(&osx_pending_wheel, 0, __ATOMIC_RELAXED);
	ADBHostMouseWheelHandler = OsxGuestHostMouseWheel;
	objc_initOverlayViewController();
	PocketShaverRemoveSDLPinchGestures();
	// Touch/ADB mapping and overlay offsets follow the guest size. The depth
	// argument only flags 8/16-bit classic modes, which the OS X guest lacks.
	objc_reportVideoSize((unsigned short)width, (unsigned short)height, 0);
#if TARGET_OS_MACCATALYST
	// Startup leaves the window as the startup menu had it (windowed) for the
	// SDL-GPU build, and classic mode's VideoInit, which then applies the
	// Windowed/Full Screen choice, never runs for the OS X guest. Apply it now
	// that SDL's window exists (no-op if already full screen, as on Metal).
	if (PrefsFindBool("catalystfullscreen")) {
		OsxGuestHostLog("open: entering full screen (catalystfullscreen)\n");
		PocketShaverRunOnMainSync(OsxGuestHostApplyFullScreen, NULL);
	}
#endif
#if SDL_VERSION_ATLEAST(2, 0, 0)
	{
		int windowwidth = 0, windowheight = 0;
		SDL_GetWindowSize(sdl_window, &windowwidth, &windowheight);
		OsxGuestHostLog("open %dx%d (SDL %d.%d): window %dx%d points\n", width, height,
			SDL_MAJOR_VERSION, SDL_MINOR_VERSION, windowwidth, windowheight);
	}
#endif
#endif
	return video;
}

void OsxGuestHostSuspendFrame(OsxHostVideo *video, uint8 *present)
{
	video->capture = present;
#if TARGET_OS_IPHONE && (SDL_VERSION_ATLEAST(3, 0, 0) || OSXHOSTCPUFRAME)
	// The GL bridge's compositor now presents every frame through the SDL
	// window's GPU swapchain; the CPU frame view sits above that and would
	// keep showing the last desktop frame.
	if (present) {
		OsxGuestHostLog("GL bridge started: compositor presents, hiding CPU frame view\n");
		PocketShaverHideCPUFrame();
		// Claiming the window for the GPU made SDL's Metal view the root view
		// controller's view, which drops the overlay's view (and with it touch
		// input in hover mode); put it back on the new view
		objc_initOverlayViewController();
		PocketShaverRemoveSDLPinchGestures();
	}
#endif
}

void OsxGuestHostCapturePointer(OsxHostVideo *video, int capture)
{
	video->captured = capture;
#if TARGET_OS_IPHONE
	// The overlay's relative mode may also be holding SDL relative
	OsxGuestHostUpdateSdlRelative(video);
#elif SDL_VERSION_ATLEAST(3, 0, 0)
	SDL_SetWindowRelativeMouseMode(sdl_window, capture != 0);
#elif SDL_VERSION_ATLEAST(2, 0, 0)
	if (capture)
		SDL_SetRelativeMouseMode(SDL_TRUE);
	else
		SDL_SetRelativeMouseMode(SDL_FALSE);
#else
	if (capture)
		SDL_WM_GrabInput(SDL_GRAB_ON);
	else
		SDL_WM_GrabInput(SDL_GRAB_OFF);
#endif
}

void OsxGuestHostResize(OsxHostVideo *video, int width, int height)
{
	video->width = width;
	video->height = height;
#if OSXHOSTCPUFRAME
	if (video->screen)
		OsxGuestHostFreeFrame(video->screen);
	video->screen = OsxGuestHostCreateFrame(width, height);
#elif SDL_VERSION_ATLEAST(3, 0, 0)
	if (video->staging)
		SDL_DestroySurface(video->staging);
	video->staging = NULL;
	video->target = NULL;
#if OSXHOSTINSET3
	video->insetwindow = NULL;
#endif
#elif OSXHOSTSTAGING2
	// Keep the one SDL window; OsxGuestHostLock picks direct or staged drawing
	if (video->staging)
		SDL_FreeSurface(video->staging);
	video->staging = NULL;
	video->lastwindow = NULL;
	video->target = NULL;
	video->insetwindow = NULL;
	video->targetlogs = 0;
	OsxGuestHostLog("resize %dx%d\n", width, height);
	objc_resize_catalyst_window_for_guest(width, height);
#else
	video->screen = SDLSetVideoModeQuietly(width, height, 32, OSXVIDEOFLAGS);
#endif
#if TARGET_OS_IPHONE
	objc_reportVideoSize((unsigned short)width, (unsigned short)height, 0);
#endif
}

void OsxGuestHostClose(OsxHostVideo *video)
{
#if TARGET_OS_IPHONE
	if (osx_adb_video == video) {
		osx_adb_video = NULL;
		ADBHostDetach();
	}
#endif
#ifdef ENABLE_EMULATOR_MONITOR
	delete video->monitor;
#endif
#if OSXHOSTCPUFRAME
	if (video->screen)
		OsxGuestHostFreeFrame(video->screen);
#elif SDL_VERSION_ATLEAST(3, 0, 0)
	if (video->staging)
		SDL_DestroySurface(video->staging);
#elif OSXHOSTSTAGING2
	if (video->staging)
		SDL_FreeSurface(video->staging);
#endif
	SDL_Quit();
	delete video;
}

#if SDL_VERSION_ATLEAST(3, 0, 0) && !OSXHOSTCPUFRAME
// Window surfaces this many guest pixels or fewer off a whole multiple of the
// guest frame, per axis, get it at that multiple rather than stretched
#define OSXHOSTFRAMESLACK 2

// Decides how OsxGuestHostPresent puts a staged frame into the window
// surface's area below its top rows. On Catalyst the window surface is in
// Retina pixels, twice the guest's point-sized mode on each axis, and a
// full-screen window can come out a row short of the mode derived from the
// screen (1728x1084 points for a 1728x1085 guest). A linear stretch blurs
// every row there; a frame within a few pixels of a whole multiple is copied
// at that multiple with nearest-pixel scaling, from its top-left, losing or
// leaving the odd edge row or column, with the pointer mapped to match.
static void OsxGuestHostPlaceFrame(OsxHostVideo *video, int top)
{
	int areaw = 0, areah = 0, scale = 0;
	if (video->window && video->width > 0 && video->height > 0) {
		areaw = video->window->w;
		areah = video->window->h - top;
		scale = (areaw + video->width / 2) / video->width;
		if (scale < 1 || areah <= 0 ||
		    abs(areaw - video->width * scale) > OSXHOSTFRAMESLACK * scale ||
		    abs(areah - video->height * scale) > OSXHOSTFRAMESLACK * scale)
			scale = 0;
	}
	if (scale) {
		video->framesrc.x = 0;
		video->framesrc.y = 0;
		video->framesrc.w = areaw / scale < video->width ? areaw / scale : video->width;
		video->framesrc.h = areah / scale < video->height ? areah / scale : video->height;
		video->framedst.x = 0;
		video->framedst.y = top;
		video->framedst.w = video->framesrc.w * scale;
		video->framedst.h = video->framesrc.h * scale;
		video->surfacewidth = video->window->w;
		video->surfaceheight = video->window->h;
	}
	if (video->window != video->placedwindow || (video->window && (video->window->w != video->placedwidth ||
	    video->window->h != video->placedheight)) || scale != video->framescale) {
		// Only dirty rows are copied, so a new surface or placement needs
		// the whole frame resent (OSXHOSTREDRAW from OsxGuestHostLock)
		video->target = NULL;
		video->placedwindow = video->window;
		video->placedwidth = video->window ? video->window->w : 0;
		video->placedheight = video->window ? video->window->h : 0;
#if OSXHOSTLOG
		OsxGuestHostLog("guest %dx%d, surface %dx%d below row %d: %s %d\n", video->width, video->height,
			video->placedwidth, video->placedheight, top, scale ? "scale" : "stretched", scale);
#endif
	}
	video->framescale = scale;
}
#endif

uint8 *OsxGuestHostLock(OsxHostVideo *video, int *pitch, int *raw)
{
#if OSXHOSTCPUFRAME
	// video->screen is the frame surface, owned here
#elif SDL_VERSION_ATLEAST(3, 0, 0)
#if TARGET_OS_IPHONE
	static int nowindowsurface;
	video->window = NULL;
	if (!nowindowsurface) {
		video->window = SDL_GetWindowSurface(sdl_window);
		if (!video->window) {
			fprintf(stderr, "osxhost: no SDL window surface (%s); presenting CPU frames\n", SDL_GetError());
			OsxGuestHostLog("no SDL window surface (%s); presenting CPU frames\n", SDL_GetError());
			nowindowsurface = 1;
		}
	}
#else
	video->window = SDL_GetWindowSurface(sdl_window);
	if (!video->window)
		return NULL;
#endif
#if OSXHOSTINSET3
	if (video->window && (video->window != video->insetwindow || video->window->w != video->insetwidth ||
	                      video->window->h != video->insetheight)) {
		// New surface (window resized or full screen toggled): re-read the
		// title bar cover, and convert it from points to surface pixels
		int pointswidth, pointsheight;
		SDL_GetWindowSize(sdl_window, &pointswidth, &pointsheight);
		video->insetwindow = video->window;
		video->insetwidth = video->window->w;
		video->insetheight = video->window->h;
		video->insetpoints = (int)(PocketShaverSDLWindowInsetTop() + 0.5);
		video->insettop = 0;
		if (pointsheight > video->insetpoints)
			video->insettop = (int)((int64)video->insetpoints * video->window->h / pointsheight);
		else
			video->insetpoints = 0;
		PocketShaverSDLViewOrigin(&video->viewx, &video->viewy);
		// The band above the frame stays black
		SDL_FillSurfaceRect(video->window, NULL, 0);
		video->target = NULL;
		OsxGuestHostLog("window %dx%d points, surface %dx%d, view origin %.0f,%.0f, title bar covers %d points (%d rows)\n",
			pointswidth, pointsheight, video->window->w, video->window->h,
			video->viewx, video->viewy, video->insetpoints, video->insettop);
	}
	OsxGuestHostPlaceFrame(video, video->insettop);
	if (video->window && video->window->w == video->width && video->window->h == video->height &&
	    video->insettop == 0)
		video->screen = video->window;
#else
	OsxGuestHostPlaceFrame(video, 0);
	if (video->window && video->window->w == video->width && video->window->h == video->height)
		video->screen = video->window;
#endif
	else {
		if (!video->staging)
			video->staging = SDL_CreateSurface(video->width, video->height, SDL_PIXELFORMAT_XRGB8888);
		video->screen = video->staging;
	}
#elif OSXHOSTSTAGING2
	// Fetched every frame: SDL2 replaces the window surface when the
	// Catalyst window resizes (full screen toggle, auto-resize to the guest).
	video->window = SDL_GetWindowSurface(sdl_window);
	if (!video->window)
		return NULL;
	if (video->window != video->insetwindow || video->window->w != video->insetwidth || video->window->h != video->insetheight) {
		// New surface (window resized or full screen toggled): re-read the
		// safe area, and convert it from points to surface pixels
		int pointswidth, pointsheight;
		SDL_GetWindowSize(sdl_window, &pointswidth, &pointsheight);
		video->insetwindow = video->window;
		video->insetwidth = video->window->w;
		video->insetheight = video->window->h;
		video->insetpoints = (int)(PocketShaverSDLWindowInsetTop() + 0.5);
		video->insettop = 0;
		if (pointsheight > 0)
			video->insettop = (int)((int64)video->insetpoints * video->window->h / pointsheight);
	}
	if (video->window->w == video->width && video->window->h == video->height && video->insettop == 0)
		video->screen = video->window;
	else {
		if (!video->staging) {
			video->staging = SDL_CreateRGBSurfaceWithFormat(0, video->width, video->height, 32, video->window->format->format);
			// The guest leaves the alpha byte at 0; with an alpha format SDL
			// would blend that fully transparent frame onto the black bars.
			if (video->staging)
				SDL_SetSurfaceBlendMode(video->staging, SDL_BLENDMODE_NONE);
		}
		video->screen = video->staging;
	}
#endif
#if (SDL_VERSION_ATLEAST(3, 0, 0) && !OSXHOSTCPUFRAME) || OSXHOSTSTAGING2
	if (video->screen && (video->screen != video->target || video->screen->w != video->targetwidth || video->screen->h != video->targetheight)) {
#if OSXHOSTSTAGING2
		if (video->targetlogs < 16) {
			int pointswidth, pointsheight;
			SDL_GetWindowSize(sdl_window, &pointswidth, &pointsheight);
			OsxGuestHostLog("guest %dx%d, window %dx%d points, surface %dx%d %s, inset top %d, %s\n",
				video->width, video->height, pointswidth, pointsheight, video->window->w, video->window->h,
				SDL_GetPixelFormatName(video->window->format->format), video->insettop, video->screen == video->window ? "direct" : "scaled");
			video->targetlogs++;
			video->presentlogs = 0;
		}
#endif
		video->target = video->screen;
		video->targetwidth = video->screen->w;
		video->targetheight = video->screen->h;
		video->input(video->context, OSXHOSTREDRAW, 0, 0);
	}
#endif
	if (!video->screen || video->screen->w < video->width || video->screen->h < video->height ||
	    SDL_LockSurface(video->screen) != OSXSDLSUCCESS)
		return NULL;
	*pitch = video->screen->pitch;
	*raw = 0;
	return (uint8 *)video->screen->pixels;
}

#if SDL_VERSION_ATLEAST(2, 0, 0)
static void OsxGuestSdlRestoreContext(void)
{
	SDL_GLContext context;
	SDL_Window *window;
	context = SDL_GL_GetCurrentContext();
	window = SDL_GL_GetCurrentWindow();
	if (context) {
		SDL_GL_MakeCurrent(window, NULL);
		SDL_GL_MakeCurrent(window, context);
	}
}
#endif

int OsxGuestHostPresent(OsxHostVideo *video, const uint32 *runstart, const uint32 *runend, int runs)
{
	int index;
#if SDL_VERSION_ATLEAST(2, 0, 0)
	SDL_Rect rects[OSXHOSTRUNS];
#endif
	SDL_UnlockSurface(video->screen);
	if (!runs)
		return 0;
#if OSXHOSTCPUFRAME
	PocketShaverPresentCPUFrame(video->screen->pixels, video->width, video->height, video->screen->pitch);
	return 1;
#endif
#if SDL_VERSION_ATLEAST(2, 0, 0)
	OsxGuestSdlRestoreContext();
#endif
#if SDL_VERSION_ATLEAST(3, 0, 0)
#if TARGET_OS_IPHONE
	if (!video->window) {
		PocketShaverPresentCPUFrame(video->screen->pixels, video->screen->w, video->screen->h, video->screen->pitch);
		return 1;
	}
#endif
#if !OSXHOSTCPUFRAME
	if (video->window != video->screen && video->framescale) {
		// The dirty rows, at the whole-pixel scale OsxGuestHostPlaceFrame chose
		const int scale = video->framescale;
		int count = 0;
		bool ok = true;
		for (index = 0; index < runs; index++) {
			int first = (int)runstart[index], last = (int)runend[index];
			if (last >= video->framesrc.h)
				last = video->framesrc.h - 1;
			if (first > last)
				continue;
			SDL_Rect src = { 0, first, video->framesrc.w, last - first + 1 };
			SDL_Rect dst = { video->framedst.x, video->framedst.y + first * scale,
			                 src.w * scale, src.h * scale };
			if (scale == 1)
				ok = SDL_BlitSurface(video->screen, &src, video->window, &dst) && ok;
			else
				ok = SDL_BlitSurfaceScaled(video->screen, &src, video->window, &dst, SDL_SCALEMODE_NEAREST) && ok;
			rects[count++] = dst;
		}
		return (!count || SDL_UpdateWindowSurfaceRects(sdl_window, rects, count)) && ok;
	}
#endif
	if (video->window != video->screen) {
		SDL_Rect *dst = NULL;
#if OSXHOSTINSET3
		// Stretched over the view below the title bar's band
		SDL_Rect below;
		if (video->insettop > 0) {
			below.x = 0;
			below.y = video->insettop;
			below.w = video->window->w;
			below.h = video->window->h - video->insettop;
			dst = &below;
		}
#endif
		return SDL_BlitSurfaceScaled(video->screen, NULL, video->window, dst, SDL_SCALEMODE_LINEAR) &&
		       SDL_UpdateWindowSurface(sdl_window);
	}
#elif OSXHOSTSTAGING2
	if (video->window != video->screen) {
		SDL_Rect fit;
		// Clear the letterbox bars whenever the window surface changes size
		if (video->window != video->lastwindow || video->window->w != video->windowwidth || video->window->h != video->windowheight) {
			SDL_FillRect(video->window, NULL, SDL_MapRGB(video->window->format, 0, 0, 0));
			video->lastwindow = video->window;
			video->windowwidth = video->window->w;
			video->windowheight = video->window->h;
		}
		OsxGuestHostFitRect(video, video->window->w, video->window->h, video->insettop, &fit);
		int blit = SDL_BlitScaled(video->screen, NULL, video->window, &fit);
		int update = SDL_UpdateWindowSurface(sdl_window);
		if (video->presentlogs < 4) {
			OsxGuestHostLog("present scaled into %d,%d %dx%d: blit %d update %d %s\n",
				fit.x, fit.y, fit.w, fit.h, blit, update, (blit || update) ? SDL_GetError() : "");
			video->presentlogs++;
		}
		return blit == OSXSDLSUCCESS && update == OSXSDLSUCCESS;
	}
#endif
#if SDL_VERSION_ATLEAST(2, 0, 0)
	for (index = 0; index < runs; index++) {
		rects[index].x = 0;
		rects[index].y = (int)runstart[index];
		rects[index].w = video->width;
		rects[index].h = (int)(runend[index] - runstart[index] + 1);
	}
#if OSXHOSTSTAGING2
	{
		int update = SDL_UpdateWindowSurfaceRects(sdl_window, rects, runs);
		if (video->presentlogs < 4) {
			OsxGuestHostLog("present direct %d runs: update %d %s\n", runs, update, update ? SDL_GetError() : "");
			video->presentlogs++;
		}
		return update == OSXSDLSUCCESS;
	}
#endif
	return SDL_UpdateWindowSurfaceRects(sdl_window, rects, runs) == OSXSDLSUCCESS;
#else
	for (index = 0; index < runs; index++)
		SDL_UpdateRect(video->screen, 0, runstart[index], video->width, runend[index] - runstart[index] + 1);
	return 1;
#endif
}

void OsxGuestHostSleep(uint32 milliseconds)
{
	SDL_Delay(milliseconds);
}

int OsxGuestHostFrameRate(void)
{
#if TARGET_OS_IPHONE
	// The Graphics preference (60/75/120 Hz), as classic mode uses
	return objc_getFrameRateSetting();
#else
	return 60;
#endif
}

int OsxGuestHostDisplayModes(uint32 *widths, uint32 *heights, int max)
{
#if TARGET_OS_IPHONE
	// The device resolution list from Preferences, as classic mode advertises
	std::vector<MonitorResolution> resolutions = objc_getAllMonitorResolutions();
	int count = 0;
	for (size_t index = 0; index < resolutions.size() && count < max; index++) {
		if (resolutions[index].width <= 0 || resolutions[index].height <= 0)
			continue;
		widths[count] = (uint32)resolutions[index].width;
		heights[count] = (uint32)resolutions[index].height;
		count++;
	}
	return count;
#else
	(void)widths;
	(void)heights;
	(void)max;
	return 0;
#endif
}

#if OSXSMP || CLASSICSMP
#if SDL_VERSION_ATLEAST(3, 0, 0)
#define OSXSDLSEMAPHORE SDL_Semaphore
#define OSXSDLMUTEX SDL_Mutex
#define OSXSDLRAISE(semaphore) SDL_SignalSemaphore(semaphore)
#define OSXSDLWAIT(semaphore, milliseconds) SDL_WaitSemaphoreTimeout(semaphore, (Sint32)(milliseconds))
#define OSXSDLVALUE(semaphore) SDL_GetSemaphoreValue(semaphore)
#define OSXSDLTRY(mutex) SDL_TryLockMutex(mutex)
#define OSXSDLCURRENT() SDL_GetCurrentThreadID()
#define OSXSDLTHREAD(entry, context) SDL_CreateThread(entry, "cpu", context)
#else
#define OSXSDLSEMAPHORE SDL_sem
#define OSXSDLMUTEX SDL_mutex
#define OSXSDLRAISE(semaphore) SDL_SemPost(semaphore)
#define OSXSDLWAIT(semaphore, milliseconds) (SDL_SemWaitTimeout(semaphore, milliseconds) == 0)
#define OSXSDLVALUE(semaphore) SDL_SemValue(semaphore)
#define OSXSDLCURRENT() SDL_ThreadID()
#if SDL_VERSION_ATLEAST(2, 0, 0)
#define OSXSDLTRY(mutex) (SDL_TryLockMutex(mutex) == 0)
#define OSXSDLTHREAD(entry, context) SDL_CreateThread(entry, "cpu", context)
#else
#define OSXSDLTRY(mutex) 0
#define OSXSDLTHREAD(entry, context) SDL_CreateThread(entry, context)
#endif
#endif

typedef struct OsxSdlThread {
	OsxSmpThreadFunction function;
	void *context;
	SDL_Thread *handle;
	volatile uint64 identifier;
} OsxSdlThread;

OsxSmpSignal *OsxGuestHostSignalCreate(void)
{
	return (OsxSmpSignal *)SDL_CreateSemaphore(0);
}

void OsxGuestHostSignalDestroy(OsxSmpSignal *signal)
{
	SDL_DestroySemaphore((OSXSDLSEMAPHORE *)signal);
}

void OsxGuestHostSignalRaise(OsxSmpSignal *signal)
{
	if (OSXSDLVALUE((OSXSDLSEMAPHORE *)signal) == 0)
		OSXSDLRAISE((OSXSDLSEMAPHORE *)signal);
}

int OsxGuestHostSignalWait(OsxSmpSignal *signal, uint32 milliseconds)
{
	return OSXSDLWAIT((OSXSDLSEMAPHORE *)signal, milliseconds) != 0;
}

static int SDLCALL OsxSdlThreadEntry(void *context)
{
	OsxSdlThread *thread;
	thread = (OsxSdlThread *)context;
	thread->identifier = (uint64)OSXSDLCURRENT();
	thread->function(thread->context);
	return 0;
}

void *OsxGuestHostThreadStart(OsxSmpThreadFunction function, void *context)
{
	OsxSdlThread *thread;
	thread = (OsxSdlThread *)calloc(1, sizeof(OsxSdlThread));
	if (thread == NULL)
		return NULL;
	thread->function = function;
	thread->context = context;
	thread->handle = OSXSDLTHREAD(OsxSdlThreadEntry, thread);
	if (thread->handle == NULL) {
		free(thread);
		return NULL;
	}
	return thread;
}

int OsxGuestHostThreadCurrent(void *thread)
{
	return ((OsxSdlThread *)thread)->identifier == (uint64)OSXSDLCURRENT();
}

void OsxGuestHostThreadJoin(void *thread)
{
	SDL_WaitThread(((OsxSdlThread *)thread)->handle, NULL);
	free(thread);
}

void *OsxGuestHostMutexCreate(void)
{
	return SDL_CreateMutex();
}

void OsxGuestHostMutexDestroy(void *mutex)
{
	SDL_DestroyMutex((OSXSDLMUTEX *)mutex);
}

int OsxGuestHostMutexTry(void *mutex)
{
	return OSXSDLTRY((OSXSDLMUTEX *)mutex) != 0;
}

void OsxGuestHostMutexEnter(void *mutex)
{
	SDL_LockMutex((OSXSDLMUTEX *)mutex);
}

void OsxGuestHostMutexLeave(void *mutex)
{
	SDL_UnlockMutex((OSXSDLMUTEX *)mutex);
}
#endif

void OsxGuestHostEvents(OsxHostVideo *video, const uint8 *vram)
{
	OsxHostInput input = video->input;
	void *context = video->context;
	SDL_Event event;
	int code;
#if SDL_VERSION_ATLEAST(3, 0, 0) && !TARGET_OS_IPHONE
	int width;
	int height;
#endif
#if TARGET_OS_MACCATALYST
	// The OS X guest runs its own loop on the main thread and never goes through
	// the classic HandleInterrupt / external_interrupt paths that pump AppKit.
	// Without this, UIKitMacHelper's NSEvents are never dequeued on Catalyst, so
	// SDL sees no input and the app shows the spinning wheel.
	catalyst_pump_appkit_events();
#endif
#if TARGET_OS_IPHONE
	// Follows iPad mouse passthrough being switched mid-session
	OsxGuestHostUpdateSdlRelative(video);
#endif
	while (SDL_PollEvent(&event)) {
#ifdef ENABLE_EMULATOR_MONITOR
		if (video->monitor) {
			EmulatorMonitorView view;
			view.inputfunction = OsxGuestMonitorInput;
			view.inputcontext = video;
			view.framebuffer = (uint8 *)vram;
			if (video->capture)
				view.framebuffer = video->capture;
			view.palette = NULL;
			view.window = NULL;
			view.width = (int)video->width;
			view.height = (int)video->height;
			view.depth = 32;
			view.rowbytes = (int)video->rowbytes;
			view.hostsurface = video->screen;
			view.hostwidth = view.width;
			view.hostheight = view.height;
			if (video->monitor->HandleEvent(event, view))
				continue;
		}
#endif
		switch (event.type) {
		case OSXEVENTQUIT:
			input(context, OSXHOSTQUIT, 0, 0);
			break;
		case OSXEVENTMOTION:
#if TARGET_OS_IPHONE
			// A captured pointer (full-screen GL) or relative mouse moves by
			// SDL's xrel; whole pixels go out, the remainder carries over
			if (video->captured || ADBIsRelativeMouseMode()) {
				int dx, dy;
				video->motionx += (float)event.motion.xrel;
				video->motiony += (float)event.motion.yrel;
				dx = (int)video->motionx;
				dy = (int)video->motiony;
				video->motionx -= dx;
				video->motiony -= dy;
				if (!dx && !dy)
					break;
				if (video->captured)
					input(context, OSXHOSTMOTION, dx, dy);
				else
					// Second-finger drag / relative mouse, as classic's grab
					ADBMouseMoved(dx, dy);
				break;
			}
#else
			if (video->captured) {
				input(context, OSXHOSTMOTION, (int)event.motion.xrel, (int)event.motion.yrel);
				break;
			}
#endif
#if TARGET_OS_IPHONE
			// Hover mode: SDL synthesizes a cursor from every finger, while
			// the steering finger arrives through OsxGuestHostWindowPoint
			if (!ADBIsHoverModeActive()) {
				int x, y;
				OsxGuestHostWindowToGuest(video, event.motion.x, event.motion.y, 1, 1, &x, &y);
				ADBMouseMoved(x, y);
			}
			break;
#else
#if SDL_VERSION_ATLEAST(3, 0, 0)
			SDL_GetWindowSize(sdl_window, &width, &height);
			event.motion.x = event.motion.x * video->width / width;
			event.motion.y = event.motion.y * video->height / height;
#elif OSXHOSTCPUFRAME
			OsxGuestHostMapPoint(video, &event.motion.x, &event.motion.y, 1, 1);
#elif OSXHOSTSTAGING2
			OsxGuestHostMapWindowPoint(video, &event.motion.x, &event.motion.y, 1);
#endif
			input(context, OSXHOSTMOUSE, (int)event.motion.x, (int)event.motion.y);
			break;
#endif
		case OSXEVENTBUTTONDOWN:
#if TARGET_OS_IPHONE
			code = OsxGuestHostButton(event.button.button);
			// The left button takes ADB's touch path (tolerance, hover, tap to
			// click); the guest has native right/middle buttons, so those skip
			// the classic ctrl-click emulation in ADBMouseUp
			if (code == 0)
				ADBMouseDown(0);
			else if (code > 0)
				ADBWriteMouseDown(code);
#else
			input(context, OSXHOSTBUTTON, OsxGuestHostButton(event.button.button), 1);
#endif
			break;
		case OSXEVENTBUTTONUP:
#if TARGET_OS_IPHONE
			code = OsxGuestHostButton(event.button.button);
			if (code == 0)
				ADBMouseUp(0);
			else if (code > 0)
				ADBWriteMouseUp(code);
#else
			input(context, OSXHOSTBUTTON, OsxGuestHostButton(event.button.button), 0);
#endif
			break;
		#if SDL_VERSION_ATLEAST(2, 0, 0)
		case OSXEVENTWHEEL:
#if !TARGET_OS_MACCATALYST
			// Catalyst scrolling comes from the UIKit recognizer
			// (OsxGuestHostMouseWheel); should GCMouse ever deliver too, this
			// would double every step.
			input(context, OSXHOSTBUTTON, OsxGuestHostWheelButton((int)event.wheel.y), 1);
#endif
			break;
		#if SDL_VERSION_ATLEAST(3, 0, 0)
		case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
		case SDL_EVENT_WINDOW_RESTORED:
		#endif
		case OSXEVENTWINDOW:
#if !SDL_VERSION_ATLEAST(3, 0, 0) && !OSXHOSTCPUFRAME
			video->screen = SDL_GetWindowSurface(sdl_window);
#endif
			input(context, OSXHOSTREDRAW, 0, 0);
			break;
		#endif
		case OSXEVENTKEYDOWN:
#if TARGET_OS_IPHONE
			if (OsxGuestHostHotkey((int)OSXEVENTKEY(event), true))
				break;
#endif
			code = OsxGuestMapKey(OSXEVENTKEY(event));
			if (code >= 0)
				input(context, OSXHOSTKEY, code, 1);
			break;
		case OSXEVENTKEYUP:
#if TARGET_OS_IPHONE
			if (OsxGuestHostHotkey((int)OSXEVENTKEY(event), false))
				break;
#endif
			code = OsxGuestMapKey(OSXEVENTKEY(event));
			if (code >= 0)
				input(context, OSXHOSTKEY, code, 0);
			break;
		}
	}
#if TARGET_OS_IPHONE
	// Overlay gestures and buttons run inside SDL's event pump above
	OsxGuestHostDrainAdb(video);
	OsxGuestHostDrainWheel(video);
#endif
}

void *EtherSlirpOpen(void);
int EtherSlirpReady(void *thread);
void EtherSlirpPoll(void);
int EtherSlirpReceive(uint8 *packet);
void EtherSlirpSend(const uint8 *packet, int length);

#if TARGET_OS_IPHONE
// LAN (Bonjour) networking, chosen in the app's Network preferences
static void *OsxGuestHostNetBonjour;
void *EtherBonjourOpen(void);
void EtherBonjourClose(void);
int EtherBonjourReceive(uint8 *packet);
void EtherBonjourSend(const uint8 *packet, int length);

static bool OsxGuestHostNetIsBonjour(void *network)
{
	return network != NULL && network == OsxGuestHostNetBonjour;
}
#else
static bool OsxGuestHostNetIsBonjour(void *network)
{
	return false;
}
#endif

void OsxGuestHostNetAddress(uint8 *address)
{
#if TARGET_OS_IPHONE
	// Bonjour peers address frames to the hardware address set in the app
	if (objc_getNetworkServiceTypeIsBonjour())
		objc_fetchHardwareAddressData(address);
#endif
}

void *OsxGuestHostNetOpen(const uint8 *address)
{
#if TARGET_OS_IPHONE
	if (objc_getNetworkServiceTypeIsBonjour()) {
		OsxGuestHostNetBonjour = EtherBonjourOpen();
		return OsxGuestHostNetBonjour;
	}
#endif
	return EtherSlirpOpen();
}

void OsxGuestHostNetClose(void *network)
{
#if TARGET_OS_IPHONE
	if (OsxGuestHostNetIsBonjour(network)) {
		EtherBonjourClose();
		OsxGuestHostNetBonjour = NULL;
	}
#endif
}

int OsxGuestHostNetReady(void *network)
{
	if (OsxGuestHostNetIsBonjour(network))
		return 1;
	return EtherSlirpReady(network);
}

void OsxGuestHostNetPoll(void *network)
{
	if (OsxGuestHostNetIsBonjour(network))
		return;
	EtherSlirpPoll();
}

int OsxGuestHostNetReceive(void *network, uint8 *packet)
{
#if TARGET_OS_IPHONE
	if (OsxGuestHostNetIsBonjour(network))
		return EtherBonjourReceive(packet);
#endif
	return EtherSlirpReceive(packet);
}

void OsxGuestHostNetSend(void *network, const uint8 *packet, int length)
{
#if TARGET_OS_IPHONE
	if (OsxGuestHostNetIsBonjour(network)) {
		EtherBonjourSend(packet, length);
		return;
	}
#endif
	EtherSlirpSend(packet, length);
}

#define AUDIOFRAMEBYTES 4
#define AUDIOMARGINDIVISOR 200
#define AUDIOCDVOLUME 128
#define AUDIOCDBLOCK 8192
#define AUDIOSILENTFRAMES 1024
#if SDL_VERSION_ATLEAST(3, 0, 0)
#define AUDIOHOSTFORMAT SDL_AUDIO_S16BE
#else
#define AUDIOHOSTFORMAT AUDIO_S16MSB
#endif

/* Host output preferences (PocketShaver "Audio enabled" and "Mute in silent
 * mode"). With host output off the guest keeps a working sound device: a
 * silent sink drains the ring (and mixes CD audio into nothing) at the sample
 * rate, and no host device, so no iOS audio session, is opened. */
static std::atomic<unsigned> s_audioprefs(0);
static unsigned s_audioopenprefs;
struct OsxSilentSink {
	std::thread thread;
	std::mutex mutex;
	std::atomic<int> quit;
};
static OsxSilentSink s_silentsink;
#define OSXSILENTSTREAM ((void *)&s_silentsink)

void OsxGuestAudioHostPrefsChanged(void)
{
	s_audioprefs.fetch_add(1, std::memory_order_relaxed);
}

int OsxGuestAudioHostStale(OsxAudio *audio)
{
	return audio->stream != NULL && s_audioopenprefs != s_audioprefs.load(std::memory_order_relaxed);
}

static int OsxGuestAudioHostOutputWanted(void)
{
#if TARGET_OS_IPHONE
	return !objc_getSoundDisabled();
#else
	return 1;
#endif
}

static void OsxGuestAudioSilentSink(OsxAudio *audio)
{
	uint8 block[AUDIOSILENTFRAMES * AUDIOFRAMEBYTES];
	uint32 count;
	std::chrono::steady_clock::time_point next;
	std::chrono::steady_clock::time_point now;
	const std::chrono::nanoseconds period((uint64)AUDIOSILENTFRAMES * 1000000000ull / audio->rate);
	next = std::chrono::steady_clock::now();
	while (!s_silentsink.quit.load()) {
		/* Consume like a device would; OsxGuestAudioPoll bounds the level */
		s_silentsink.mutex.lock();
		count = audio->head - audio->tail;
		if (count > sizeof(block))
			count = sizeof(block);
		audio->tail += count;
		s_silentsink.mutex.unlock();
		if (HaveAudioToMix_bincue()) {
			memset(block, 0, sizeof(block));
			MixAudio_bincue(block, sizeof(block));
		}
		next += period;
		now = std::chrono::steady_clock::now();
		if (next > now)
			std::this_thread::sleep_until(next);
		else if (now - next > 4 * period)
			next = now; /* far behind (app suspended?): resync instead of bursting */
	}
}

static void *OsxGuestAudioStartSilent(OsxAudio *audio)
{
	OpenAudio_bincue((int)audio->rate, AUDIOHOSTFORMAT, 2, 0, AUDIOCDVOLUME);
	s_silentsink.quit.store(0);
	try {
		s_silentsink.thread = std::thread(OsxGuestAudioSilentSink, audio);
	} catch (...) {
		CloseAudio_bincue();
		return NULL;
	}
	printf("Using silent audio output (host output disabled)\n");
	return OSXSILENTSTREAM;
}

static int OsxGuestAudioCloseSilent(OsxAudio *audio)
{
	if (audio->stream != OSXSILENTSTREAM)
		return 0;
	s_silentsink.quit.store(1);
	if (s_silentsink.thread.joinable())
		s_silentsink.thread.join();
	CloseAudio_bincue();
	audio->stream = NULL;
	return 1;
}

/* Common part of OsxGuestAudioStartHost: the silent sink when host output is
 * off, else sets up the iOS audio session category. Returns the silent sink,
 * or NULL to go on and open a host device. */
static void *OsxGuestAudioPrepareHost(OsxAudio *audio)
{
	s_audioopenprefs = s_audioprefs.load(std::memory_order_relaxed);
	if (!OsxGuestAudioHostOutputWanted())
		return OsxGuestAudioStartSilent(audio);
#if TARGET_OS_IPHONE
	/* "ambient": muted by silent mode. "playback": plays in silent mode; the
	 * hook turns SDL's DuckOthers into MixWithOthers. Other apps' audio
	 * keeps its volume either way. */
	SDL_SetHint(SDL_HINT_AUDIO_CATEGORY, objc_getMuteInSilentMode() ? "ambient" : "playback");
	install_audio_session_no_duck_hook();
#endif
	return NULL;
}

#if SDL_VERSION_ATLEAST(3, 0, 0)
static void SDLCALL OsxGuestAudioCallback(void *context, SDL_AudioStream *stream, int length, int total)
{
	OsxAudio *audio;
	uint32 count;
	uint32 offset;
	uint32 first;
	audio = (OsxAudio *)context;
	if (length <= 0)
		return;
	count = audio->head - audio->tail;
	if (HaveAudioToMix_bincue()) {
		unsigned char mixed[AUDIOCDBLOCK];
		int total;
		total = length;
		if (total > (int)sizeof(mixed))
			total = (int)sizeof(mixed);
		total &= ~3;
		if (count > (uint32)total)
			count = (uint32)total;
		offset = audio->tail & (OSXAUDIORING - 1);
		first = OSXAUDIORING - offset;
		if (first > count)
			first = count;
		memcpy(mixed, audio->ring + offset, first);
		memcpy(mixed + first, audio->ring, count - first);
		memset(mixed + count, 0, total - count);
		audio->tail += count;
		MixAudio_bincue(mixed, total);
		SDL_PutAudioStreamData(stream, mixed, total);
		return;
	}
	if (count > (uint32)length + audio->rate / AUDIOMARGINDIVISOR * AUDIOFRAMEBYTES)
		count = (uint32)length + audio->rate / AUDIOMARGINDIVISOR * AUDIOFRAMEBYTES;
	offset = audio->tail & (OSXAUDIORING - 1);
	first = OSXAUDIORING - offset;
	if (first > count)
		first = count;
	SDL_PutAudioStreamData(stream, audio->ring + offset, (int)first);
	if (count > first)
		SDL_PutAudioStreamData(stream, audio->ring, (int)(count - first));
	audio->tail += count;
}

void OsxGuestAudioLockHost(OsxAudio *audio)
{
	if (audio->stream == OSXSILENTSTREAM)
		s_silentsink.mutex.lock();
	else
		SDL_LockAudioStream((SDL_AudioStream *)audio->stream);
}

void OsxGuestAudioUnlockHost(OsxAudio *audio)
{
	if (audio->stream == OSXSILENTSTREAM)
		s_silentsink.mutex.unlock();
	else
		SDL_UnlockAudioStream((SDL_AudioStream *)audio->stream);
}

void OsxGuestAudioCloseHost(OsxAudio *audio)
{
	if (OsxGuestAudioCloseSilent(audio))
		return;
	if (audio->stream) {
		SDL_DestroyAudioStream((SDL_AudioStream *)audio->stream);
		CloseAudio_bincue();
	}
	audio->stream = NULL;
}

void *OsxGuestAudioStartHost(OsxAudio *audio)
{
	SDL_AudioSpec spec;
	SDL_AudioStream *stream;
	void *silent;
	silent = OsxGuestAudioPrepareHost(audio);
	if (silent)
		return silent;
	if (!SDL_InitSubSystem(SDL_INIT_AUDIO))
		return OsxGuestAudioStartSilent(audio);
	spec.freq = (int)audio->rate;
	spec.format = SDL_AUDIO_S16BE;
	spec.channels = 2;
	OpenAudio_bincue(spec.freq, spec.format, spec.channels, 0, AUDIOCDVOLUME);
	stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, OsxGuestAudioCallback, audio);
	if (stream == NULL) {
		/* Keep the guest's sound hardware running without the host device */
		fprintf(stderr, "WARNING: Cannot open audio: %s\n", SDL_GetError());
		CloseAudio_bincue();
		return OsxGuestAudioStartSilent(audio);
	}
	SDL_ResumeAudioStreamDevice(stream);
	return stream;
}
#else
static void OsxGuestAudioCallback(void *context, Uint8 *stream, int length)
{
	OsxAudio *audio;
	uint32 available;
	uint32 count;
	uint32 index;
	audio = (OsxAudio *)context;
	available = audio->head - audio->tail;
	count = (uint32)length;
	if (count > available)
		count = available;
	for (index = 0; index < count; index++)
		stream[index] = audio->ring[(audio->tail + index) & (OSXAUDIORING - 1)];
	audio->tail += count;
	memset(stream + count, 0, (uint32)length - count);
	MixAudio_bincue(stream, length);
}

void OsxGuestAudioLockHost(OsxAudio *audio)
{
	if (audio->stream == OSXSILENTSTREAM)
		s_silentsink.mutex.lock();
	else
		SDL_LockAudio();
}

void OsxGuestAudioUnlockHost(OsxAudio *audio)
{
	if (audio->stream == OSXSILENTSTREAM)
		s_silentsink.mutex.unlock();
	else
		SDL_UnlockAudio();
}

void OsxGuestAudioCloseHost(OsxAudio *audio)
{
	if (OsxGuestAudioCloseSilent(audio))
		return;
	if (audio->stream) {
		SDL_CloseAudio();
		CloseAudio_bincue();
	}
	audio->stream = NULL;
}

void *OsxGuestAudioStartHost(OsxAudio *audio)
{
	SDL_AudioSpec spec;
	void *silent;
	silent = OsxGuestAudioPrepareHost(audio);
	if (silent)
		return silent;
	if (SDL_InitSubSystem(SDL_INIT_AUDIO) != 0)
		return OsxGuestAudioStartSilent(audio);
	memset(&spec, 0, sizeof(spec));
	spec.freq = (int)audio->rate;
	spec.format = AUDIO_S16MSB;
	spec.channels = 2;
	spec.samples = 1024;
	spec.callback = OsxGuestAudioCallback;
	spec.userdata = audio;
	OpenAudio_bincue(spec.freq, spec.format, spec.channels, 0, AUDIOCDVOLUME);
	if (SDL_OpenAudio(&spec, NULL) < 0) {
		/* Keep the guest's sound hardware running without the host device */
		fprintf(stderr, "WARNING: Cannot open audio: %s\n", SDL_GetError());
		CloseAudio_bincue();
		return OsxGuestAudioStartSilent(audio);
	}
	SDL_PauseAudio(0);
	return audio;
}
#endif

char *OsxGuestHostClipboardGet(void)
{
#if TARGET_OS_IPHONE
	return OsxGuestClipTakeHostText();
#elif SDL_VERSION_ATLEAST(2, 0, 0)
	char *text;
	char *copy;
	if (!SDL_HasClipboardText())
		return NULL;
	text = SDL_GetClipboardText();
	if (text == NULL)
		return NULL;
	copy = strdup(text);
	SDL_free(text);
	return copy;
#elif defined(_WIN32)
	char *data;
	HANDLE handle;
	const wchar_t *wide;
	char *text;
	int size;
	data = NULL;
	if (!IsClipboardFormatAvailable(CF_UNICODETEXT) || !OpenClipboard(NULL))
		return NULL;
	handle = GetClipboardData(CF_UNICODETEXT);
	wide = NULL;
	if (handle)
		wide = (const wchar_t *)GlobalLock(handle);
	if (wide) {
		size = WideCharToMultiByte(CP_UTF8, 0, wide, -1, NULL, 0, NULL, NULL);
		text = (char *)malloc(size + 1);
		if (text && size > 0 && WideCharToMultiByte(CP_UTF8, 0, wide, -1, text, size, NULL, NULL) > 0)
			data = text;
		else
			free(text);
		GlobalUnlock(handle);
	}
	CloseClipboard();
	return data;
#else
	return NULL;
#endif
}

int OsxGuestHostClipboardUrgent(void)
{
#if TARGET_OS_IPHONE
	return OsxGuestClipUrgent();
#else
	return 0;
#endif
}

void OsxGuestHostClipboardFetched(void)
{
#if TARGET_OS_IPHONE
	OsxGuestClipFetched();
#endif
}

void OsxGuestHostClipboardSet(const char *text)
{
#if !SDL_VERSION_ATLEAST(2, 0, 0) && defined(_WIN32)
	HGLOBAL handle;
	wchar_t *wide;
	int size;
	int index;
	int used;
#endif
#if TARGET_OS_IPHONE
	OsxGuestClipPublishGuestText(text);
#elif SDL_VERSION_ATLEAST(2, 0, 0)
	SDL_SetClipboardText(text);
#elif defined(_WIN32)
	size = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
	handle = GlobalAlloc(GMEM_MOVEABLE, (size_t)size * 2 * sizeof(wchar_t));
	if (handle && OpenClipboard(NULL)) {
		wide = (wchar_t *)GlobalLock(handle);
		MultiByteToWideChar(CP_UTF8, 0, text, -1, wide + size, size);
		used = 0;
		for (index = 0; index < size; index++) {
			if (wide[size + index] == L'\n')
				wide[used++] = L'\r';
			wide[used++] = wide[size + index];
		}
		GlobalUnlock(handle);
		EmptyClipboard();
		if (!SetClipboardData(CF_UNICODETEXT, handle))
			GlobalFree(handle);
		CloseClipboard();
	} else if (handle)
		GlobalFree(handle);
#endif
}
