//
//  LocalNotification.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2025-12-13.
//

import NotificationCenter

enum LocalNotification: String {
	case performanceCounterSettingChanged
	case relativeMouseModeEnabled
	case relativeMouseModeDisabled
	case relativeMouseModeSettingChanged
	case relativeMouseModeCapabilityFound
	case iPadMousePassthroughChanged
	case audioEnabledChanged
	case jaggyCursorResolutionSelected
	case gotIpAddress
	case displayPreferencesRequested
	case enteredKeyboardModeWhileUsingHardwareKeyboard
	case catalystFullscreenStateChanged
	case clipboardSharingSettingChanged
	case clipboardSharingGuestToHost
	case clipboardSharingHostToGuest
	case videoSizeChanged

	static func send(_ notification: LocalNotification, object: Any? = nil) {
		NotificationCenter.default.post(
			.init(
				name: NSNotification.Name(notification.rawValue),
				object: object
			)
		)
	}

	static func observe(_ notification: LocalNotification, _ observer: Any, _ selector: Selector) {
		NotificationCenter.default.addObserver(
			observer,
			selector: selector,
			name: NSNotification.Name(notification.rawValue),
			object: nil
		)
	}
}


@objcMembers
class LocalNotificationObjCProxy: NSObject {
	static func sendRelativeMouseModeEnabled() {
		LocalNotification.send(.relativeMouseModeEnabled)
	}

	static func sendRelativeMouseModeDisabled() {
		LocalNotification.send(.relativeMouseModeDisabled)
	}

	static func sendRelativeMouseModeCapabilityFound() {
		LocalNotification.send(.relativeMouseModeCapabilityFound)
	}

	static func sendJaggyCursorResolutionSelected() {
		LocalNotification.send(.jaggyCursorResolutionSelected)
	}

	static func sendDisplayPreferencesRequested() {
		LocalNotification.send(.displayPreferencesRequested)
	}

	/// Posted on the main thread: the guest resolution changes from the
	/// emulator thread, and observers touch UIKit.
	static func sendVideoSizeChanged() {
		DispatchQueue.main.async {
			LocalNotification.send(.videoSizeChanged)
		}
	}

	static func sendCatalystFullscreenStateChanged() {
		LocalNotification.send(.catalystFullscreenStateChanged)
	}

	static func sendClipboardSharingGuestToHost(content: ClipboardSharingContent) {
		LocalNotification.send(.clipboardSharingGuestToHost, object: content)
	}

	static func sendClipboardSharingHostToGuest(content: ClipboardSharingContent) {
		LocalNotification.send(.clipboardSharingHostToGuest, object: content)
	}
}

@objc
enum ClipboardSharingContent: Int {
	case text
	case image
	case alreadyCopied
	case empty
}
