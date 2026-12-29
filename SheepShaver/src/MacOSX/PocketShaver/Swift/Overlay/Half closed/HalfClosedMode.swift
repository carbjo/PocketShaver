//
//  HalfClosedMode.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-26.
//

import UIKit

/// iPhone Duo standing half closed like a small laptop: the emulated screen is on
/// the upper half, with touch input, gamepad and keyboard on the lower half.
///
/// The fold only runs horizontally when the inner screen is in portrait. The guest
/// stays in landscape though, since each half has the shape of a landscape screen.
///
/// iOS never turns apps upside down on the iPhone Duo. When it is held that way we
/// turn the window ourselves, from whichever orientation iOS left it in: portrait
/// if the device was flipped over, landscape if it was turned from there. Asking iOS
/// for portrait doesn't help, since the inner screen ignores requests that don't match
/// how the device is held.
@MainActor
final class HalfClosedMode {
	static let shared = HalfClosedMode()

	private(set) var isActive = false

	/// Size of the lower half, while active.
	private(set) var halfSize: CGSize = .zero

	private(set) var allowsPortrait = false

	/// Text is edited with the iOS keyboard.
	var isEditingText = false

	/// Whether the iOS keyboard can be turned along with our window. If not, neither is
	/// turned while editing text.
	var canTurnKeyboard = true

	/// How the window should be turned from how iOS places it.
	private(set) var windowTransform: CGAffineTransform = .identity

	/// Whether the window should have its width and height swapped.
	var isWindowTurnedSideways: Bool {
		windowTransform.a == 0
	}

	private var hingeState: HingeState = .unknown
	private var isOnInnerScreen = false
	private var isHeldUpsideDown = false

	private init() {}

	func deviceOrientationDidChange() {
		// The outer screen has the directions the other way around
		guard isOnInnerScreen else { return }

		// These are a quarter turn from the interface orientations of the inner screen
		switch UIDevice.current.orientation {
		case .landscapeRight:
			isHeldUpsideDown = true
		case .landscapeLeft, .portrait, .portraitUpsideDown:
			isHeldUpsideDown = false
		default:
			break // Lying flat says nothing about the direction
		}
	}

	func set(hingeState: HingeState) {
		self.hingeState = hingeState
	}

	/// Updates the state for how iOS has placed the app.
	func update(for size: CGSize, orientation: UIInterfaceOrientation) {
		let isPortrait = size.height > size.width

		// The hinge opens before the app moves from the cover screen, which is always
		// the main one. Allowing portrait there would turn the cover screen instead.
		let coverSize = UIScreen.main.bounds.size
		let wasOnInnerScreen = isOnInnerScreen
		isOnInnerScreen = max(size.width, size.height) > max(coverSize.width, coverSize.height)
		if isOnInnerScreen && !wasOnInnerScreen {
			deviceOrientationDidChange()
		}

		switch hingeState {
		case .partiallyOpen:
			allowsPortrait = isOnInnerScreen && objc_is_emulation_landscape()
		case .fullyOpen:
			// Opened flat while in use. Forcing landscape on the inner screen while it
			// is held in portrait leaves the picture sideways and cut off, so stay
			// until the user has turned the device.
			allowsPortrait = isActive && (isPortrait || isHeldUpsideDown)
		default:
			allowsPortrait = false
		}

		// Written out to avoid the rounding errors of a rotation
		if !allowsPortrait || !isHeldUpsideDown || (isEditingText && !canTurnKeyboard) {
			windowTransform = .identity
		} else if isPortrait {
			windowTransform = .init(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
		} else if orientation == .landscapeRight {
			windowTransform = .init(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0) // Clockwise
		} else {
			windowTransform = .init(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
		}

		isActive = allowsPortrait && (isPortrait || isWindowTurnedSideways)
		halfSize = isActive ? .init(
			width: min(size.width, size.height),
			height: floor(max(size.width, size.height) / 2)
		) : .zero
	}
}

/// The part of the screen that the gamepad can use.
@MainActor
enum GamepadArea {
	static var size: CGSize {
		HalfClosedMode.shared.isActive ? HalfClosedMode.shared.halfSize : UIScreen.main.bounds.size
	}

	static var safeAreaInsets: UIEdgeInsets {
		let insets = UIApplication.safeAreaInsets
		guard HalfClosedMode.shared.isActive else { return insets }

		// Only the home indicator takes space on the inner screen. Same margins when the
		// window is turned, although the indicator is at another edge then.
		return .init(top: 0, left: 0, bottom: max(insets.top, insets.left, insets.bottom, insets.right), right: 0)
	}
}
