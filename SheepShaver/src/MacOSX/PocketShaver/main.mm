//
//  main.m
//  SheepShaveriOS
//
//  Created by Tom Padula on 5/9/22.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

/* Include the SDL main definition header */
#include "my_sdl.h"
#include "utils_ios.h"

#import "PocketShaver-Swift-ObjCHeader.h"

#if USE_SDL3
#define SDL_MAIN_HANDLED
#include <SDL3/SDL_main.h>
#else
#include <SDL2/SDL_main.h>
#endif

extern "C" int main_ios(int argc, char* argv[]);
// Defined in PreferencesViewControllerObjC.mm. No-op off Catalyst.
extern "C" void catalyst_pump_appkit_events(void);


/* UIScene adoption. The iOS 27 SDK requires the scene life cycle, but the
 * bundled SDL2 creates its UIWindow with -initWithFrame: and no windowScene,
 * so it never reaches the screen. Every app-level window created that way is
 * attached to the connected UIWindowScene, or queued until one connects.
 * Info.plist names PocketShaverSceneDelegate in UIApplicationSceneManifest. */

static UIWindowScene *g_window_scene;
static NSHashTable<UIWindow *> *g_sceneless_windows;

// UIKit's private windows (keyboard, text effects, ...) manage their own scene.
static bool is_app_window(UIWindow *window)
{
	Class cls = [window class];
	return cls == [UIWindow class] ||
		[NSBundle bundleForClass:cls] != [NSBundle bundleForClass:[UIWindow class]];
}

static void adopt_window(UIWindow *window)
{
	if (!is_app_window(window))
		return;
	// Queue first: two nil scenes do not mean the window is attached.
	if (!g_window_scene)
		[g_sceneless_windows addObject:window];
	else if (window.windowScene != g_window_scene)
		window.windowScene = g_window_scene;
}

@implementation UIWindow (PocketShaverSceneAdoption)

// Swapped with -initWithFrame:, so this call runs the original implementation.
- (instancetype)initWithFrameAdoptingScene:(CGRect)frame
{
	self = [self initWithFrameAdoptingScene:frame];
	if (self && !self.windowScene)
		adopt_window(self);
	return self;
}

@end

static void install_window_scene_adoption(void)
{
	g_sceneless_windows = [NSHashTable weakObjectsHashTable];
	Class cls = [UIWindow class];
	Method original = class_getInstanceMethod(cls, @selector(initWithFrame:));
	Method adopting = class_getInstanceMethod(cls, @selector(initWithFrameAdoptingScene:));
	// UIWindow may inherit -initWithFrame: from UIView; never swap UIView's.
	if (class_addMethod(cls, @selector(initWithFrame:), method_getImplementation(adopting), method_getTypeEncoding(adopting)))
		class_replaceMethod(cls, @selector(initWithFrameAdoptingScene:), method_getImplementation(original), method_getTypeEncoding(original));
	else
		method_exchangeImplementations(original, adopting);
}

/* Mac menu bar: PocketShaver > Settings… (⌥F6), the same as pressing opt-F6
 * during emulation. SDL's app delegate is an NSObject, not a UIResponder, so
 * UIKit never asks it to build menus or handle commands. UIApplication, the
 * last responder in the chain, is hooked instead. */
#if TARGET_OS_MACCATALYST

@implementation UIApplication (PocketShaverMenu)

// Swapped with -buildMenuWithBuilder:, so this call runs the original implementation.
- (void)pocketshaver_buildMenuWithBuilder:(id<UIMenuBuilder>)builder
{
	[self pocketshaver_buildMenuWithBuilder:builder];
	if (builder.system != UIMenuSystem.mainSystem)
		return;
	UIKeyCommand *preferences = [UIKeyCommand commandWithTitle:@"Settings…"
														 image:nil
														action:@selector(pocketshaver_openPreferences:)
														 input:UIKeyInputF6
												 modifierFlags:UIKeyModifierAlternate
												  propertyList:nil];
	// The app menu has an empty, inline Preferences group; fill it so no extra
	// separator is left behind.
	if ([builder menuForIdentifier:UIMenuPreferences]) {
		[builder replaceChildrenOfMenuForIdentifier:UIMenuPreferences
								  fromChildrenBlock:^NSArray<UIMenuElement *> *(NSArray<UIMenuElement *> *children) {
			return @[preferences];
		}];
		return;
	}
	UIMenu *menu = [UIMenu menuWithTitle:@""
								   image:nil
							  identifier:@"com.carbjo.pocketshaver.menu.preferences"
								 options:UIMenuOptionsDisplayInline
								children:@[preferences]];
	[builder insertSiblingMenu:menu afterMenuForIdentifier:UIMenuAbout];
}

// Swapped with -validateCommand:, so this call runs the original implementation.
- (void)pocketshaver_validateCommand:(UICommand *)command
{
	[self pocketshaver_validateCommand:command];
	if (command.action == @selector(pocketshaver_openPreferences:))
		command.attributes = OverlayViewController.canPresentPreferencesFromMenu ? 0 : UIMenuElementAttributesDisabled;
}

- (void)pocketshaver_openPreferences:(id)sender
{
	[OverlayViewController presentPreferencesFromMenu];
}

@end

// UIApplication may inherit these from UIResponder; never swap UIResponder's.
static void swap_application_method(SEL original_sel, SEL replacement_sel)
{
	Class cls = [UIApplication class];
	Method original = class_getInstanceMethod(cls, original_sel);
	Method replacement = class_getInstanceMethod(cls, replacement_sel);
	if (class_addMethod(cls, original_sel, method_getImplementation(replacement), method_getTypeEncoding(replacement)))
		class_replaceMethod(cls, replacement_sel, method_getImplementation(original), method_getTypeEncoding(original));
	else
		method_exchangeImplementations(original, replacement);
}

static void install_catalyst_menu(void)
{
	swap_application_method(@selector(buildMenuWithBuilder:), @selector(pocketshaver_buildMenuWithBuilder:));
	swap_application_method(@selector(validateCommand:), @selector(pocketshaver_validateCommand:));
}

#endif

@interface PocketShaverSceneDelegate : UIResponder <UIWindowSceneDelegate>
@end

@implementation PocketShaverSceneDelegate
#if USE_SDL3
{
	// SDL 3 starts SDL_main from its own scene delegate, SDLUIKitSceneDelegate,
	// which only new scene sessions get (SDL's app delegate names it in
	// application:configurationForConnectingSceneSession:). A session restored
	// from an earlier launch, e.g. one saved by the SDL2 build, comes back with
	// this Info.plist class instead, and SDL_main would never run: a black
	// screen with no output. So this class wraps SDL's and forwards to it.
	id<UIWindowSceneDelegate> _sdl;
}

- (instancetype)init
{
	if ((self = [super init])) {
		Class cls = NSClassFromString(@"SDLUIKitSceneDelegate");
		if (cls)
			_sdl = [[cls alloc] init];
		else
			fprintf(stderr, "main: SDLUIKitSceneDelegate missing; SDL_main may not start\n");
	}
	return self;
}

- (BOOL)respondsToSelector:(SEL)selector
{
	return [super respondsToSelector:selector] || [_sdl respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector
{
	if ([_sdl respondsToSelector:selector])
		return _sdl;
	return [super forwardingTargetForSelector:selector];
}
#endif

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions
{
	if ([scene isKindOfClass:[UIWindowScene class]]) {
		g_window_scene = (UIWindowScene *)scene;
		for (UIWindow *window in g_sceneless_windows.allObjects)
			adopt_window(window);
		[g_sceneless_windows removeAllObjects];
	}
#if USE_SDL3
	if ([_sdl respondsToSelector:_cmd]) {
		[_sdl scene:scene willConnectToSession:session options:connectionOptions];
		return;
	}
#endif
	[self forwardURLContexts:connectionOptions.URLContexts];
}

- (void)sceneDidDisconnect:(UIScene *)scene
{
	if (scene == g_window_scene) {
		g_window_scene = nil;
		// Keep the windows so a reconnected scene picks them back up.
		for (UIWindow *window in ((UIWindowScene *)scene).windows)
			if (is_app_window(window))
				[g_sceneless_windows addObject:window];
	}
#if USE_SDL3
	if ([_sdl respondsToSelector:_cmd])
		[_sdl sceneDidDisconnect:scene];
#endif
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts
{
#if USE_SDL3
	if ([_sdl respondsToSelector:_cmd]) {
		[_sdl scene:scene openURLContexts:URLContexts];
		return;
	}
#endif
	[self forwardURLContexts:URLContexts];
}

// URL opens arrive at the scene; forward them to SDL's app delegate.
- (void)forwardURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts
{
	UIApplication *app = UIApplication.sharedApplication;
	id<UIApplicationDelegate> delegate = app.delegate;
	if (![delegate respondsToSelector:@selector(application:openURL:options:)])
		return;
	for (UIOpenURLContext *context in URLContexts)
		[delegate application:app openURL:context.URL options:@{}];
}

@end


int SDL_main(int argc, char * argv[]) {
	/* Diagnostic stdio capture: when PS_STDIO_FILE is set (Xcode scheme env
	 * or launchctl setenv), mirror stdout+stderr to that file so emulator
	 * printf/fprintf diagnostics survive launches without an attached
	 * console (LaunchServices `open`, tap-to-launch, resume relaunches). */
	if (const char *stdio_path = getenv("PS_STDIO_FILE")) {
		if (freopen(stdio_path, "a", stderr)) setvbuf(stderr, NULL, _IONBF, 0);
		if (freopen(stdio_path, "a", stdout)) setvbuf(stdout, NULL, _IOLBF, 0);
		fprintf(stderr, "--- PS_STDIO_FILE capture started ---\n");
	}
	/* Must run before the emulator core or Swift touches any files. */
#if TARGET_OS_MACCATALYST
	pocketshaver_migrate_home_if_needed();
	/* Catalyst starts in the bundle's Contents/Resources. Logs and traces are
	 * opened by relative path (osxguest.log, osxhost.log, ...), and writing
	 * them into the bundle breaks its code signature, so work from the
	 * PocketShaver Documents folder instead. */
	chdir(document_directory());
#endif
	/* Install before SDL's run loop starts so the first didEnterBackground
	 * isn't missed. */
	[GfxAccelBackgroundLifecycleObserver.shared install];

	/* The C shim only flags an eviction; the next SubmitFrame performs it. */
	[GfxAccelMemoryWarningObserver.shared install];

	/* Must be installed before the first DSp context goes active. */
	[DSpIdleTimerService.shared install];


	for (int i = 0; i < 500 && !g_window_scene; i++) {
#if TARGET_OS_MACCATALYST
		/* Workaround for getting right tint color on UISwitch directly after app launch */
		catalyst_pump_appkit_events();
#endif
		CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
	}
	if (!g_window_scene)
		fprintf(stderr, "main: no UIWindowScene connected after 5s; windows will attach when it does\n");

	return main_ios(argc, argv);		// This is in SS/Source/Unix/main_Unix.cpp
}

// This is where we turn off the #define of SDL_main. This function is our actual main(), which does here exactly
// what it would do in SDL_uikit_main.c, which cannot be linked in to a dynamic library such as a framework. (Well,
// it can, but main() can't be found when it's in a dynamic library, so the app will not have a main to link with.)
#ifdef main
#undef main
#endif

#if USE_SDL3
// New scene sessions get PocketShaverSceneDelegate too (it forwards to SDL's),
// so the scene adoption above sees every connected scene.
static UISceneConfiguration *scene_configuration(id self, SEL _cmd, UIApplication *application,
	UISceneSession *session, UISceneConnectionOptions *options)
{
	UISceneConfiguration *configuration = [[UISceneConfiguration alloc] initWithName:@"Default Configuration"
		sessionRole:session.role];
	configuration.delegateClass = [PocketShaverSceneDelegate class];
	return configuration;
}

static void install_scene_configuration(void)
{
	// SDL 3.5's app delegate is SDLUIKitSceneDelegate (older SDL 3: SDLUIKitDelegate)
	SEL selector = @selector(application:configurationForConnectingSceneSession:options:);
	int installed = 0;
	for (NSString *name in @[@"SDLUIKitSceneDelegate", @"SDLUIKitDelegate"]) {
		Class cls = NSClassFromString(name);
		Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
		if (method) {
			method_setImplementation(method, (IMP)scene_configuration);
			installed = 1;
		}
	}
	if (!installed)
		fprintf(stderr, "main: no SDL scene configuration to redirect\n");
}
#endif

int
main(int argc, char *argv[])
{
	install_window_scene_adoption();
#if TARGET_OS_MACCATALYST
	install_catalyst_menu();
#endif
#if USE_SDL3
	install_scene_configuration();
	return SDL_RunApp(argc, argv, SDL_main, NULL);
#else
	return SDL_UIKitRunApp(argc, argv, SDL_main);
#endif
}
