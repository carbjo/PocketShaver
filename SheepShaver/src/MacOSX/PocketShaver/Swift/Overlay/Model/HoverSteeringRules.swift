//
//  HoverSteeringRules.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// The rules behind two finger steering, shared by the emulator input
/// (`InputInteractionModel` and `DragInteractionModel`) and the tutorial, so
/// that what the user practices behaves like the real thing.
enum HoverSteeringRules {
	/// Distance the second finger has to travel to count as a swipe.
	static let swipeThreshold: CGFloat = 50
	/// A swipe has to happen within this time after the second finger landed.
	static let swipeTimeLimit: TimeInterval = 0.4
	/// Delay before a resting second finger presses the mouse button.
	static let clickDelayIfStill: TimeInterval = 0.03
	/// Delay before a moving second finger, which might be swiping, presses it.
	static let clickDelayIfMoving: TimeInterval = 0.1
	/// Duration of the cursor's move to the offset of a new mode.
	static let transitionDuration: TimeInterval = 0.107
}

extension HoverOffsetModeTransition {
	init(swipeDelta: CGVector) {
		let twoPi = CGFloat.pi * 2
		let angle = atan2(swipeDelta.dy, swipeDelta.dx)

		var swipeResult: HoverOffsetModeTransition = .none
		if angle > twoPi * (-1/16),
		   angle < twoPi * (1/16) {
			swipeResult = .right
		} else if angle >= twoPi * (1/16),
				  angle < twoPi * (3/16) {
			swipeResult = .downRight
		} else if angle >= twoPi * (3/16),
				  angle < twoPi * (5/16) {
			swipeResult = .down
		} else if angle >= twoPi * (5/16),
				  angle < twoPi * (7/16) {
			swipeResult = .downLeft
		} else if angle > twoPi * (7/16) ||
					angle < twoPi * (-7/16) {
			swipeResult = .left
		} else if angle > twoPi * (-7/16) &&
					angle < twoPi * (-5/16) {
			swipeResult = .upLeft
		} else if angle > twoPi * (-5/16) &&
					angle < twoPi * (-3/16) {
			swipeResult = .up
		} else if angle > twoPi * (-3/16) &&
					angle < twoPi * (-1/16) {
			swipeResult = .upRight
		}
		self = swipeResult
	}
}

extension HoverOffsetMode {
	/// Cursor offset from the first finger. `x` points away from the screen side
	/// that the finger is on, `y` points down.
	func offset(base: CGSize, justAboveModifier: CGFloat) -> CGVector {
		switch self {
		case .diagonallyAbove:
			return .init(dx: base.width, dy: -base.height)
		case .farAbove:
			return .init(dx: 0, dy: -base.height * 1.25)
		case .justAbove:
			return .init(dx: 0, dy: -base.height * 0.43 * justAboveModifier)
		case .sideways:
			return .init(dx: base.width, dy: base.height * 0.4)
		case .off:
			return .zero
		}
	}

	/// The mode that a second finger swipe leads to, or nil if the swipe has no
	/// effect in this mode.
	func mode(
		afterSwipe swipe: HoverOffsetModeTransition,
		firstFingerSide: SecondFingerReleaseResult.FirstFingerSide
	) -> HoverOffsetMode? {
		switch swipe {
		case .up:
			switch self {
			case .justAbove: return .farAbove
			case .sideways: return .diagonallyAbove
			default: return nil
			}
		case .down:
			switch self {
			case .farAbove: return .justAbove
			case .diagonallyAbove: return .sideways
			default: return nil
			}
		case .right:
			switch (firstFingerSide, self) {
			case (.left, .justAbove): return .sideways
			case (.left, .farAbove): return .diagonallyAbove
			case (.right, .sideways): return .justAbove
			case (.right, .diagonallyAbove): return .farAbove
			default: return nil
			}
		case .left:
			switch (firstFingerSide, self) {
			case (.left, .sideways): return .justAbove
			case (.left, .diagonallyAbove): return .farAbove
			case (.right, .justAbove): return .sideways
			case (.right, .farAbove): return .diagonallyAbove
			default: return nil
			}
		case .upRight:
			switch (firstFingerSide, self) {
			case (.left, .justAbove), (.left, .farAbove), (.left, .sideways): return .diagonallyAbove
			case (.right, .sideways), (.right, .diagonallyAbove), (.right, .justAbove): return .farAbove
			default: return nil
			}
		case .upLeft:
			switch (firstFingerSide, self) {
			case (.left, .sideways), (.left, .justAbove), (.left, .diagonallyAbove): return .farAbove
			case (.right, .justAbove), (.right, .sideways), (.right, .farAbove): return .diagonallyAbove
			default: return nil
			}
		case .downRight:
			switch (firstFingerSide, self) {
			case (.left, .farAbove), (.left, .justAbove), (.left, .diagonallyAbove): return .sideways
			case (.right, .diagonallyAbove), (.right, .farAbove), (.right, .sideways): return .justAbove
			default: return nil
			}
		case .downLeft:
			switch (firstFingerSide, self) {
			case (.left, .diagonallyAbove), (.left, .farAbove), (.left, .sideways): return .justAbove
			case (.right, .farAbove), (.right, .justAbove), (.right, .diagonallyAbove): return .sideways
			default: return nil
			}
		case .none:
			return nil
		}
	}
}
