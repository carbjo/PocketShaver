/*
 *	utils_ios.mm - iOS utility functions.
 *
 *  Copyright (C) 2011 Alexei Svitkine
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
 
 Additional code by Tom Padula 2022.
 
 */

#include <UIKit/UIKit.h>
#import <QuartzCore/CAMetalLayer.h>
#include "sysdeps.h"
#include "my_sdl.h"
#include "utils_ios.h"
#include "atomic.h"

#if USE_SDL2
#include <SDL2/SDL_syswm.h>
#endif

#include <sys/sysctl.h>
#include <Metal/Metal.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

#if !defined(GFXACCEL_USE_SDLGPU)
void VideoPresentFallback(void) {}
#endif

extern "C" void PocketShaverRunOnMainSync(void (*fn)(void *), void *arg)
{
	if (!fn)
		return;
	if ([NSThread isMainThread]) {
		fn(arg);
		return;
	}
	dispatch_sync(dispatch_get_main_queue(), ^{
		fn(arg);
	});
}

// This is used from video_sdl.cpp.
void NSAutoReleasePool_wrap(void (*fn)(void))
{
//	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	fn();
//	[pool release];
}

#if SDL_VERSION_ATLEAST(2,0,0)

void disable_SDL2_macosx_menu_bar_keyboard_shortcuts() {
#if 0
	for (NSMenuItem * menu_item in [NSApp mainMenu].itemArray) {
		if (menu_item.hasSubmenu) {
			for (NSMenuItem * sub_item in menu_item.submenu.itemArray) {
				sub_item.keyEquivalent = @"";
				sub_item.keyEquivalentModifierMask = 0;
			}
		}
		if ([menu_item.title isEqualToString:@"View"]) {
			[[NSApp mainMenu] removeItem:menu_item];
			break;
		}
	}
#endif
	
}

bool is_fullscreen_osx(SDL_Window * window)
{
	return false;
#if 0
	if (!window) {
		return false;
	}
	
	SDL_SysWMinfo wmInfo;
	SDL_VERSION(&wmInfo.version);
	if (!SDL_GetWindowWMInfo(window, &wmInfo)) {
		return false;
	}

	const NSWindowStyleMask styleMask = [wmInfo.info.cocoa.window styleMask];
	return (styleMask & NSWindowStyleMaskFullScreen) != 0;
#endif
}
#endif

void set_menu_bar_visible_osx(bool visible)
{
//	[NSMenu setMenuBarVisible:(visible ? YES : NO)];
}

void set_current_directory()
{
//	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	chdir([[[[NSBundle mainBundle] bundlePath] stringByDeletingLastPathComponent] UTF8String]);
//	[pool release];
}

#if TARGET_OS_MACCATALYST
// Must match the Swift side (FileManager.pocketShaverHome), fallback included.
static NSString *pocketshaver_bundle_identifier()
{
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
	return bid.length ? bid : @"com.carbjo.pocketshaver";
}

// ~/Library/Containers/<bundle-id>/Data. The build is unsandboxed, so
// NSHomeDirectory() is the real user home.
static NSString *pocketshaver_container_data_path()
{
	NSString *containers = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Containers"];
	NSString *container  = [containers stringByAppendingPathComponent:pocketshaver_bundle_identifier()];
	return [container stringByAppendingPathComponent:@"Data"];
}

void pocketshaver_migrate_home_if_needed()
{
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSFileManager *fm = [NSFileManager defaultManager];
		NSString *newHome = pocketshaver_container_data_path();
		NSString *oldHome = [NSHomeDirectory() stringByAppendingPathComponent:@"PocketShaver Home"];

		// An empty container counts as not migrated, so an interrupted attempt
		// or an early empty mkdir doesn't strand the legacy home.
		NSArray *newContents = [fm contentsOfDirectoryAtPath:newHome error:nil];
		BOOL newHasContent = (newContents.count > 0);
		BOOL oldExists = [fm fileExistsAtPath:oldHome];

		if (!newHasContent && oldExists) {
			// Move and copy both fail if the destination exists, so clear it.
			[fm createDirectoryAtPath:[newHome stringByDeletingLastPathComponent]
				  withIntermediateDirectories:YES attributes:nil error:nil];
			[fm removeItemAtPath:newHome error:nil];

			NSError *err = nil;
			if ([fm moveItemAtPath:oldHome toPath:newHome error:&err]) {
				printf("Migrated app home %s -> %s\n",
					   [oldHome fileSystemRepresentation], [newHome fileSystemRepresentation]);
			} else {
				// Move can fail across volumes; fall back to a copy, keeping the
				// legacy home intact.
				[fm removeItemAtPath:newHome error:nil];
				NSError *cErr = nil;
				if ([fm copyItemAtPath:oldHome toPath:newHome error:&cErr]) {
					printf("Copied app home %s -> %s (move failed: %s)\n",
						   [oldHome fileSystemRepresentation], [newHome fileSystemRepresentation],
						   [[err localizedDescription] UTF8String]);
				} else {
					// Discard any partial copy so the next launch retries from
					// the intact legacy home.
					[fm removeItemAtPath:newHome error:nil];
					printf("WARNING: could not migrate app home %s -> %s (%s)\n",
						   [oldHome fileSystemRepresentation], [newHome fileSystemRepresentation],
						   [[cErr localizedDescription] UTF8String]);
				}
			}
		} else if (newHasContent && oldExists) {
			// Both exist: leave the legacy dir alone rather than risk live data.
			printf("Note: both container home %s and legacy %s exist; leaving legacy dir in place.\n",
				   [newHome fileSystemRepresentation], [oldHome fileSystemRepresentation]);
		}

		[fm createDirectoryAtPath:newHome withIntermediateDirectories:YES attributes:nil error:nil];
	});
}

const char* pocketshaver_home_directory()
{
	// Covers callers that run before main()'s explicit migration call.
	pocketshaver_migrate_home_if_needed();
	NSString *home = pocketshaver_container_data_path();
	// Recreated each call in case it was removed at runtime.
	[[NSFileManager defaultManager] createDirectoryAtPath:home
							  withIntermediateDirectories:YES attributes:nil error:nil];
	static char buf[1024];
	strlcpy(buf, [home fileSystemRepresentation], sizeof(buf));
	return buf;
}
#endif

const char* document_directory()
{
#if TARGET_OS_MACCATALYST
	// Catalyst: Documents (ROM, prefs, disks, extfs root) lives under the
	// PocketShaver home, not the user's ~/Documents.
	static char buf[1024];
	NSString *docs = [[NSString stringWithUTF8String:pocketshaver_home_directory()]
					  stringByAppendingPathComponent:@"Documents"];
	[[NSFileManager defaultManager] createDirectoryAtPath:docs
							  withIntermediateDirectories:YES
											   attributes:nil
													error:nil];
	strlcpy(buf, [docs fileSystemRepresentation], sizeof(buf));
	return buf;
#else
	NSArray* aDirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
	//	NSLog (@"%s Found dirs: %@", __PRETTY_FUNCTION__, aDirs);
	if ([aDirs count]) {
		return [[aDirs firstObject] UTF8String];
	}
	return "";
#endif
}

const char* home_directory()
{
	return [NSHomeDirectory() UTF8String];
}

bool MetalIsAvailable() {
	return true;
#if 0
	const int EL_CAPITAN = 15; // Darwin major version of El Capitan
	char s[16];
	size_t size = sizeof(s);
	int v;
	if (sysctlbyname("kern.osrelease", s, &size, NULL, 0) || sscanf(s, "%d", &v) != 1 || v < EL_CAPITAN) return false;
	id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
	bool r = dev != nil;
	[dev release];
	return r;
#endif
}

extern SDL_Window *sdl_window;
#if TARGET_OS_MACCATALYST
extern "C" bool catalyst_is_window_fullscreen(void);
#endif
static UIImageView *s_cpu_frame_view;
static atomic_uint64 s_present_rect_origin = 0;
static atomic_uint64 s_present_rect_size = 0;

struct CPUFrameJob {
	const void *pixels;
	int w, h, pitch;
	CGBitmapInfo bitmapInfo;
};

static void PocketShaverPresentCPUFrameWithInfo(const void *pixels, int w, int h, int pitch,
	CGBitmapInfo bitmapInfo);

static void PresentCPUFrameOnMain(void *p)
{
	CPUFrameJob *job = (CPUFrameJob *)p;
	PocketShaverPresentCPUFrameWithInfo(job->pixels, job->w, job->h, job->pitch,
		job->bitmapInfo);
}

// Guest pixels a frame may be off a whole multiple of the view, per axis, and
// still be shown at that multiple
#define CPU_FRAME_SLACK 2

// Where the CPU frame view goes in area (points). Core Animation's linear
// magnification blurs a pixel-aligned mode shown 2x or 3x; a frame within a
// few pixels of filling one axis at a whole multiple k of the screen's pixels
// gets a view exactly k times its size, centred on device pixels, with
// nearest-pixel magnification. An edge row or column may fall just outside
// area. Anything else keeps the aspect-fit, linear-filtered area. The view's
// rect is what MetalCompositorGetPresentRect reports, so the pointer mapping
// (aspect fit within that rect) follows either way.
static CGRect PocketShaverCPUFrameWholePixelRect(CGRect area, int w, int h, UIWindow *window)
{
	static int s_logged_scale = -1;
	CGFloat scale = window.screen.scale > 0 ? window.screen.scale : UIScreen.mainScreen.scale;
	CGFloat pxw = area.size.width * scale, pxh = area.size.height * scale;
	int k = (int)lround(MIN(pxw / w, pxh / h));
	BOOL whole = k >= 1 &&
		(CGFloat)w * k <= pxw + CPU_FRAME_SLACK * k && (CGFloat)h * k <= pxh + CPU_FRAME_SLACK * k &&
		(fabs(pxw - (CGFloat)w * k) <= CPU_FRAME_SLACK * k || fabs(pxh - (CGFloat)h * k) <= CPU_FRAME_SLACK * k);
	NSString *filter = whole ? kCAFilterNearest : kCAFilterLinear;
	if (![s_cpu_frame_view.layer.magnificationFilter isEqualToString:filter])
		s_cpu_frame_view.layer.magnificationFilter = filter;
	if (s_logged_scale != (whole ? k : 0)) {
		s_logged_scale = whole ? k : 0;
		fprintf(stderr, "[video] CPU frame %dx%d in %.0fx%.0f px: %s %d\n", w, h, pxw, pxh,
			whole ? "whole-pixel scale" : "aspect fit", s_logged_scale);
	}
	if (!whole)
		return area;
	CGFloat fw = (CGFloat)w * k, fh = (CGFloat)h * k;
	CGRect rect;
	rect.origin.x = (area.origin.x * scale + floor((pxw - fw) / 2)) / scale;
	rect.origin.y = (area.origin.y * scale + floor((pxh - fh) / 2)) / scale;
	rect.size.width = fw / scale;
	rect.size.height = fh / scale;
	return rect;
}

static void PocketShaverPresentCPUFrameWithInfo(const void *pixels, int w, int h, int pitch,
	CGBitmapInfo bitmapInfo)
{
	if (!pixels || w <= 0 || h <= 0 || pitch < w * 4)
		return;
	if (![NSThread isMainThread]) {
		CPUFrameJob job = { pixels, w, h, pitch, bitmapInfo };
		PocketShaverRunOnMainSync(PresentCPUFrameOnMain, &job);
		return;
	}
	const uint8_t *p0 = (const uint8_t *)pixels;
	static int s_logged_size;
	if (s_logged_size != (w << 16 | h)) {
		s_logged_size = w << 16 | h;
		fprintf(stderr, "[video] CPU frame %dx%d pitch=%d px0=%02x%02x%02x%02x\n",
			w, h, pitch, p0[0], p0[1], p0[2], p0[3]);
	}
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(
		(void *)pixels, w, h, 8, pitch, cs,
		bitmapInfo);
	CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
	if (ctx)
		CGContextRelease(ctx);
	if (cs)
		CGColorSpaceRelease(cs);
	if (!img)
		return;
	UIWindow *uiWindow = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	UIView *root = uiWindow.rootViewController.view;
	if (!root)
		root = uiWindow;
	if (!s_cpu_frame_view) {
		s_cpu_frame_view = [[UIImageView alloc] initWithFrame:CGRectZero];
		s_cpu_frame_view.contentMode = UIViewContentModeScaleAspectFit;
		s_cpu_frame_view.clipsToBounds = YES;
		s_cpu_frame_view.opaque = YES;
		s_cpu_frame_view.backgroundColor = [UIColor blackColor];
		s_cpu_frame_view.userInteractionEnabled = NO;
	}
	if (root && s_cpu_frame_view.superview != root) {
		[s_cpu_frame_view removeFromSuperview];
		s_cpu_frame_view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[root addSubview:s_cpu_frame_view];
		fprintf(stderr, "[video] CPU fallback view %p on %p bounds=%.0fx%.0f\n",
			s_cpu_frame_view, root, root.bounds.size.width, root.bounds.size.height);
	}
	if (s_cpu_frame_view.superview) {
		CGRect frame = root.bounds;
#if TARGET_OS_MACCATALYST
		if (!catalyst_is_window_fullscreen())
			frame = UIEdgeInsetsInsetRect(frame, root.safeAreaInsets);
#endif
		frame = PocketShaverCPUFrameWholePixelRect(frame, w, h, uiWindow);
		s_cpu_frame_view.frame = frame;
		CGRect inWindow = [s_cpu_frame_view convertRect:s_cpu_frame_view.bounds toView:nil];
		atomic_store_explicit(&s_present_rect_origin,
			((uint64_t)(uint32_t)lround(inWindow.origin.x) << 32) |
			(uint32_t)lround(inWindow.origin.y), memory_order_relaxed);
		atomic_store_explicit(&s_present_rect_size,
			((uint64_t)(uint32_t)lround(inWindow.size.width) << 32) |
			(uint32_t)lround(inWindow.size.height), memory_order_relaxed);
	}
	if (s_cpu_frame_view.superview) {
		// Stay above SDL's content but below embedded child controllers' views
		// (the overlay), which would otherwise be covered on every frame.
		NSMutableSet<UIView *> *childViews = [NSMutableSet set];
		for (UIViewController *child in uiWindow.rootViewController.childViewControllers) {
			if (child.isViewLoaded)
				[childViews addObject:child.view];
		}
		UIView *firstChildView = nil;
		for (UIView *subview in root.subviews) {
			if ([childViews containsObject:subview]) {
				firstChildView = subview;
				break;
			}
		}
		if (firstChildView)
			[root insertSubview:s_cpu_frame_view belowSubview:firstChildView];
		else
			[s_cpu_frame_view.superview bringSubviewToFront:s_cpu_frame_view];
	}
	s_cpu_frame_view.hidden = NO;
	s_cpu_frame_view.layer.contents = (__bridge id)img;
	CGImageRelease(img);
}

static void HideCPUFrameOnMain(void *)
{
	if (s_cpu_frame_view && !s_cpu_frame_view.hidden) {
		s_cpu_frame_view.hidden = YES;
		fprintf(stderr, "[video] CPU fallback view hidden; GPU compositor presents\n");
	}
}

// The GPU compositor took over presenting (OS X guest GL bridge); the CPU
// frame view would cover its output. The next CPU frame shows it again.
void PocketShaverHideCPUFrame(void)
{
	PocketShaverRunOnMainSync(HideCPUFrameOnMain, NULL);
}

static void RemoveSDLPinchGestures(UIView *view, int *removed)
{
	if ([NSStringFromClass([view class]) hasPrefix:@"SDL"]) {
		for (UIGestureRecognizer *recognizer in [view.gestureRecognizers copy]) {
			if ([recognizer isKindOfClass:[UIPinchGestureRecognizer class]]) {
				[view removeGestureRecognizer:recognizer];
				(*removed)++;
			}
		}
	}
	for (UIView *subview in view.subviews)
		RemoveSDLPinchGestures(subview, removed);
}

static void RemoveSDLPinchGesturesOnMain(void *)
{
	UIWindow *window = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	int removed = 0;
	if (window)
		RemoveSDLPinchGestures(window, &removed);
	if (removed)
		fprintf(stderr, "[video] removed %d SDL pinch recognizer(s)\n", removed);
}

// SDL 3.4+ puts a UIPinchGestureRecognizer on each of its views for
// SDL_EVENT_PINCH_*. The overlay is a subview of SDL's view, so that recognizer
// also claims two-finger steering touches (cancelling them in the overlay),
// and when SDL swaps in its Metal view for the GPU mid-gesture, the cancelled
// recognizer's handler throws (locationOfTouch:inView: with no touches). The
// OS X host never reads pinch events.
void PocketShaverRemoveSDLPinchGestures(void)
{
	PocketShaverRunOnMainSync(RemoveSDLPinchGesturesOnMain, NULL);
}

void PocketShaverPresentCPUFrame(const void *pixels, int w, int h, int pitch)
{
	PocketShaverPresentCPUFrameWithInfo(pixels, w, h, pitch,
		kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
}

void PocketShaverPresentCPUSurface(void *sdl_surface)
{
#if USE_SDL3
	SDL_Surface *src = (SDL_Surface *)sdl_surface;
	if (!src)
		return;
	const SDL_PixelFormatDetails *format = SDL_GetPixelFormatDetails(src->format);
	if (format && format->bits_per_pixel == 32 &&
		format->Rmask == 0xff000000 && format->Gmask == 0x00ff0000 &&
		format->Bmask == 0x0000ff00) {
		PocketShaverPresentCPUFrameWithInfo(src->pixels, src->w, src->h, src->pitch,
			kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Big);
		return;
	}
	SDL_Surface *conv = SDL_ConvertSurface(src, SDL_PIXELFORMAT_XRGB8888);
	if (!conv)
		return;
	if (conv->pixels && conv->pitch >= conv->w * 4)
		PocketShaverPresentCPUFrame(conv->pixels, conv->w, conv->h, conv->pitch);
	SDL_DestroySurface(conv);
#else
	SDL_Surface *src = (SDL_Surface *)sdl_surface;
	if (!src)
		return;
	if (src->format && src->format->BitsPerPixel == 32 &&
		src->format->Rmask == 0xff000000 && src->format->Gmask == 0x00ff0000 &&
		src->format->Bmask == 0x0000ff00) {
		PocketShaverPresentCPUFrameWithInfo(src->pixels, src->w, src->h, src->pitch,
			kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Big);
		return;
	}
	SDL_Surface *conv = SDL_ConvertSurfaceFormat(src, SDL_PIXELFORMAT_XRGB8888, 0);
	if (!conv)
		return;
	if (conv->pixels && conv->pitch >= conv->w * 4)
		PocketShaverPresentCPUFrame(conv->pixels, conv->w, conv->h, conv->pitch);
	SDL_FreeSurface(conv);
#endif
}
static UIView *s_window_content_view = nil;
#if TARGET_OS_MACCATALYST
static NSArray<NSLayoutConstraint *> *s_window_pin_constraints = nil;
#endif

void *PocketShaverGetSDLUIWindow(void)
{
	if (!sdl_window)
		return NULL;
#if USE_SDL3
	SDL_PropertiesID props = SDL_GetWindowProperties(sdl_window);
	return SDL_GetPointerProperty(props, SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, NULL);
#elif USE_SDL2
	SDL_SysWMinfo wmInfo;
	SDL_VERSION(&wmInfo.version);
	if (!SDL_GetWindowWMInfo(sdl_window, &wmInfo))
		return NULL;
	if (wmInfo.subsystem != SDL_SYSWM_UIKIT)
		return NULL;
	return (__bridge void *)wmInfo.info.uikit.window;
#else
	return NULL;
#endif
}

#if TARGET_OS_MACCATALYST
static void PocketShaverPinContentView(void)
{
	UIView *view = s_window_content_view;
	if (!view || !view.superview)
		return;
	if (s_window_pin_constraints) {
		[NSLayoutConstraint deactivateConstraints:s_window_pin_constraints];
		s_window_pin_constraints = nil;
	}
	view.translatesAutoresizingMaskIntoConstraints = NO;
	UIView *superview = view.superview;
	BOOL fullscreen = catalyst_is_window_fullscreen();
	NSLayoutYAxisAnchor *topAnchor = fullscreen ? superview.topAnchor
	                                             : superview.safeAreaLayoutGuide.topAnchor;
	NSArray<NSLayoutConstraint *> *pins = @[
		[view.topAnchor constraintEqualToAnchor:topAnchor],
		[view.leadingAnchor constraintEqualToAnchor:superview.leadingAnchor],
		[view.trailingAnchor constraintEqualToAnchor:superview.trailingAnchor],
		[view.bottomAnchor constraintEqualToAnchor:superview.bottomAnchor],
	];
	[NSLayoutConstraint activateConstraints:pins];
	s_window_pin_constraints = pins;
}

static void PocketShaverApplyLetterboxColor(void)
{
	UIView *view = s_window_content_view;
	if (!view)
		return;
	if (catalyst_is_window_fullscreen()) {
		view.backgroundColor = [UIColor blackColor];
	} else {
		view.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
			return traits.userInterfaceStyle == UIUserInterfaceStyleDark
				? [UIColor colorWithWhite:0.16 alpha:1.0]
				: [UIColor colorWithWhite:0.93 alpha:1.0];
		}];
	}
}
#endif

static UIView *PocketShaverFindMetalView(UIView *root)
{
	if (!root)
		return nil;
	if ([root.layer isKindOfClass:[CAMetalLayer class]])
		return root;
	for (UIView *child in root.subviews) {
		UIView *found = PocketShaverFindMetalView(child);
		if (found)
			return found;
	}
	return nil;
}

static UIView *PocketShaverSDLMetalView(void)
{
	UIWindow *uiWindow = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	if (!uiWindow)
		return nil;
	UIView *root = uiWindow.rootViewController.view;
#if USE_SDL3
	if (sdl_window) {
		SDL_PropertiesID props = SDL_GetWindowProperties(sdl_window);
		NSInteger tag = (NSInteger)SDL_GetNumberProperty(props,
			SDL_PROP_WINDOW_UIKIT_METAL_VIEW_TAG_NUMBER, 0);
		if (tag != 0 && root) {
			UIView *tagged = [root viewWithTag:tag];
			if (tagged)
				return tagged;
		}
	}
#endif
	return PocketShaverFindMetalView(root);
}

static void PocketShaverInsertContentView(UIView *view)
{
	if (!view)
		return;
	UIWindow *uiWindow = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	UIView *sdlContainer = uiWindow.rootViewController.view;
	if (sdlContainer && view != sdlContainer && view.superview != sdlContainer)
		[sdlContainer insertSubview:view atIndex:0];
	else if (!view.superview && uiWindow)
		[uiWindow insertSubview:view atIndex:0];
}

void PocketShaverInstallWindowContentView(void *uiview)
{
	UIView *view = (__bridge UIView *)uiview;
#if TARGET_OS_MACCATALYST
	if (s_window_pin_constraints) {
		[NSLayoutConstraint deactivateConstraints:s_window_pin_constraints];
		s_window_pin_constraints = nil;
	}
#endif
	s_window_content_view = view;
	if (!view)
		return;
	PocketShaverInsertContentView(view);
#if TARGET_OS_MACCATALYST
	PocketShaverPinContentView();
	PocketShaverApplyLetterboxColor();
#else
	view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	if (view.superview)
		view.frame = view.superview.bounds;
#endif
	MetalCompositorRefreshPresentRect();
}

void PocketShaverRehomeWindowContentView(void)
{
	if (!s_window_content_view)
		return;
	PocketShaverInsertContentView(s_window_content_view);
#if TARGET_OS_MACCATALYST
	PocketShaverPinContentView();
#endif
	MetalCompositorRefreshPresentRect();
}

void PocketShaverAdoptSDLWindowContentView(void)
{
	UIView *metal = PocketShaverSDLMetalView();
	if (metal) {
		fprintf(stderr, "[pocketshaver] pinning SDL Metal view %p bounds=%.0fx%.0f\n",
			metal, metal.bounds.size.width, metal.bounds.size.height);
		PocketShaverInstallWindowContentView((__bridge void *)metal);
		return;
	}
	/* Do not Auto Layout-pin SDL's container: that collapses the Metal
	 * drawable on Catalyst. Size the container with the autoresizing mask. */
	UIWindow *uiWindow = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	UIView *root = uiWindow.rootViewController.view;
	if (!root)
		root = uiWindow;
	if (!root)
		return;
	root.translatesAutoresizingMaskIntoConstraints = YES;
	root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	if (root.superview)
		root.frame = root.superview.bounds;
	fprintf(stderr, "[pocketshaver] no Metal view yet; sized SDL container %p to %.0fx%.0f\n",
		root, root.bounds.size.width, root.bounds.size.height);
}

extern "C" void MetalCompositorRefreshPresentRect(void)
{
	if (![NSThread isMainThread])
		return;
	UIView *view = s_window_content_view;
	if (!view || !view.superview)
		return;
	CGRect vb = view.bounds;
	if (vb.size.width <= 0.0 || vb.size.height <= 0.0)
		return;
	CGRect inWindow = [view convertRect:vb toView:nil];
	int x = (int)(inWindow.origin.x + 0.5);
	int y = (int)(inWindow.origin.y + 0.5);
	int w = (int)(inWindow.size.width + 0.5);
	int h = (int)(inWindow.size.height + 0.5);
	if (x < 0) x = 0;
	if (y < 0) y = 0;
	atomic_store_explicit(&s_present_rect_origin,
		((uint64_t)(uint32_t)x << 32) | (uint32_t)y, memory_order_relaxed);
	atomic_store_explicit(&s_present_rect_size,
		((uint64_t)(uint32_t)w << 32) | (uint32_t)h, memory_order_relaxed);
}

extern "C" void MetalCompositorGetPresentRect(int *out_x, int *out_y,
                                              int *out_w, int *out_h)
{
	uint64_t o = atomic_load_explicit(&s_present_rect_origin, memory_order_relaxed);
	uint64_t s = atomic_load_explicit(&s_present_rect_size, memory_order_relaxed);
	if (out_x) *out_x = (int)(uint32_t)(o >> 32);
	if (out_y) *out_y = (int)(uint32_t)(o & 0xffffffffu);
	if (out_w) *out_w = (int)(uint32_t)(s >> 32);
	if (out_h) *out_h = (int)(uint32_t)(s & 0xffffffffu);
}

extern "C" double MetalCompositorWindowedContentInsetTop(void)
{
#if TARGET_OS_MACCATALYST
	if (!s_window_content_view || !s_window_content_view.superview)
		return 0.0;
	return (double)s_window_content_view.superview.safeAreaInsets.top;
#else
	return 0.0;
#endif
}

// Unlike MetalCompositorWindowedContentInsetTop this needs no compositor
// content view: the OS X guest host draws through SDL's window surface,
// which covers SDL's whole view. Returns how much of the top of that view the
// title bar covers (the title bar swallows clicks), so 0 when the view
// already sits below it.
extern "C" double PocketShaverSDLWindowInsetTop(void)
{
#if TARGET_OS_MACCATALYST
	UIWindow *window = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	if (!window)
		return 0.0;
	UIView *view = window.rootViewController.view;
	CGRect inWindow = view ? [view convertRect:view.bounds toView:nil] : window.bounds;
	double covered = (double)(window.safeAreaInsets.top - inWindow.origin.y);
	if (covered < 0.0 || covered >= (double)inWindow.size.height)
		covered = 0.0;
	return covered;
#else
	return 0.0;
#endif
}

// Origin of SDL's view (the coordinate space of SDL's mouse events) in its
// UIWindow, in points
extern "C" void PocketShaverSDLViewOrigin(double *out_x, double *out_y)
{
	*out_x = 0.0;
	*out_y = 0.0;
#if TARGET_OS_MACCATALYST
	UIWindow *window = (__bridge UIWindow *)PocketShaverGetSDLUIWindow();
	UIView *view = window.rootViewController.view;
	if (!view)
		return;
	CGPoint origin = [view convertPoint:CGPointZero toView:nil];
	*out_x = (double)origin.x;
	*out_y = (double)origin.y;
#endif
}

extern "C" void MetalCompositorReapplyWindowPinning(void)
{
#if TARGET_OS_MACCATALYST
	void (^apply)(void) = ^{
		PocketShaverPinContentView();
		PocketShaverApplyLetterboxColor();
		MetalCompositorRefreshPresentRect();
	};
	if ([NSThread isMainThread])
		apply();
	else
		dispatch_async(dispatch_get_main_queue(), apply);
#endif
}

// SDL (2.32, and SDL 3) sets up its iOS audio session as Playback + DuckOthers, which turns
// other apps' audio down for as long as our audio device is open. SDL has no
// hint to avoid that, so rewrite the options it passes: mix with other apps
// instead of ducking them. Playback still plays in silent mode.
typedef BOOL (*SetCategoryModeOptionsIMP)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode,
										  AVAudioSessionCategoryOptions, NSError **);
static SetCategoryModeOptionsIMP original_setCategory_mode_options = NULL;

static BOOL no_duck_setCategory_mode_options(id self, SEL _cmd, AVAudioSessionCategory category,
											 AVAudioSessionMode mode, AVAudioSessionCategoryOptions options,
											 NSError **error)
{
	if ([category isEqualToString:AVAudioSessionCategoryPlayback]) {
		options &= ~AVAudioSessionCategoryOptionDuckOthers;
		options |= AVAudioSessionCategoryOptionMixWithOthers;
	}
	return original_setCategory_mode_options(self, _cmd, category, mode, options, error);
}

void install_audio_session_no_duck_hook(void)
{
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		Method method = class_getInstanceMethod([AVAudioSession class], @selector(setCategory:mode:options:error:));
		if (method) {
			original_setCategory_mode_options =
				(SetCategoryModeOptionsIMP)method_setImplementation(method, (IMP)no_duck_setCategory_mode_options);
		}
	});
}
