//
//  TwoFingerSteeringSimulator.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// Two finger steering without the emulator: turns touches into cursor moves
/// and mouse button presses, the way `GestureInputView`, `InputInteractionModel`
/// and adb.cpp do together. Drives both the animations and the exercises of the
/// tutorial. Time is passed in, so that animations can be scripted.
@MainActor
final class TwoFingerSteeringSimulator {
	enum Event {
		case cursorMoved
		case mouseDown
		case mouseUp
		case modeChanged
	}

	/// Same share of the screen as in objc_reportVideoSize()
	private static let baseOffsetRatio: CGFloat = 0.33
	/// Same as in ADBMouseMoved()
	private static let largeHorizontalJump: CGFloat = 240

	var onEvent: ((Event) -> Void)?

	private(set) var mode: HoverOffsetMode = .diagonallyAbove
	private(set) var cursor: CGPoint = .zero
	private(set) var size: CGSize = .zero

	var isTransitioning: Bool {
		transition != nil
	}

	/// Whether the second finger holds the mouse button down on its own
	var isSteeringFingerLiftedDuringDrag: Bool {
		isRelative && steeringID == nil
	}

	/// Scale of distances meant for a finger on a real screen
	var distanceScale: CGFloat = 1
	var clickDelayIfStill = HoverSteeringRules.clickDelayIfStill
	var clickDelayIfMoving = HoverSteeringRules.clickDelayIfMoving
	var transitionDuration = HoverSteeringRules.transitionDuration

	private let justAboveModifier: CGFloat

	private var steeringID: AnyHashable?
	private var steeringPoint: CGPoint = .zero
	private var secondID: AnyHashable?
	private var secondPoint: CGPoint = .zero
	private(set) var isOnLeftSide = true

	private var secondFingerStartTime: TimeInterval?
	private var pendingClickTime: TimeInterval?
	private var hasSecondFingerMoved = false
	private var hasSwiped = false
	private var swipeDelta: CGVector = .zero
	private(set) var isMouseDown = false
	/// Set from when the first finger is lifted while the second one is down
	private var isRelative = false

	private var transition: (from: CGVector, startTime: TimeInterval)?

	init(justAboveModifier: CGFloat) {
		self.justAboveModifier = justAboveModifier
	}

	func reset(size: CGSize, mode: HoverOffsetMode, cursor: CGPoint) {
		self.size = size
		self.mode = mode
		self.cursor = cursor
		steeringID = nil
		secondID = nil
		secondFingerStartTime = nil
		pendingClickTime = nil
		hasSwiped = false
		isMouseDown = false
		isRelative = false
		transition = nil
	}

	/// Offset of the cursor from a finger on the given side
	func offset(for mode: HoverOffsetMode, onLeftSide: Bool) -> CGVector {
		let base = CGSize(
			width: size.width * Self.baseOffsetRatio,
			height: size.height * Self.baseOffsetRatio
		)
		let offset = mode.offset(base: base, justAboveModifier: justAboveModifier)
		return .init(dx: onLeftSide ? offset.dx : -offset.dx, dy: offset.dy)
	}

	// MARK: - Touches

	func touchBegan(_ id: AnyHashable, at point: CGPoint, now: TimeInterval) {
		if secondID != nil {
			guard steeringID == nil else { return }
			// First finger is back during a drag
			steeringID = id
			steeringPoint = point
			beginSecondFingerClick(now: now)
		} else if steeringID != nil {
			secondID = id
			secondPoint = point
			swipeDelta = .zero
			hasSwiped = false
			beginSecondFingerClick(now: now)
		} else {
			steeringID = id
			steeringPoint = point
			isOnLeftSide = point.x < size.width / 2
			moveCursorToSteeringFinger(now: now)
		}
	}

	func touchMoved(_ id: AnyHashable, to point: CGPoint, now: TimeInterval) {
		if id == steeringID {
			let previousPoint = steeringPoint
			steeringPoint = point
			if isRelative {
				moveCursor(to: .init(
					x: cursor.x + point.x - previousPoint.x,
					y: cursor.y + point.y - previousPoint.y
				))
			} else {
				moveCursorToSteeringFinger(now: now)
			}
		} else if id == secondID {
			let delta = CGVector(dx: point.x - secondPoint.x, dy: point.y - secondPoint.y)
			secondPoint = point
			if delta != .zero {
				handleSecondFingerMoved(delta, now: now)
			}
		}
	}

	func touchEnded(_ id: AnyHashable) {
		if id == steeringID {
			steeringID = nil
			if secondID != nil {
				isRelative = true
			}
		} else if id == secondID {
			secondID = nil
			isRelative = false
			endSecondFingerClick(mustPerformClick: true)
		}
	}

	func cancelTouches() {
		steeringID = nil
		secondID = nil
		isRelative = false
		endSecondFingerClick(mustPerformClick: false)
	}

	func tick(now: TimeInterval) {
		if let pendingClickTime, now >= pendingClickTime {
			self.pendingClickTime = nil
			pressMouse()
		}

		if let transition {
			if now - transition.startTime >= transitionDuration {
				self.transition = nil
			}
			if steeringID != nil, !isRelative {
				moveCursorToSteeringFinger(now: now)
			}
		}
	}

	// MARK: - Second finger

	private func beginSecondFingerClick(now: TimeInterval) {
		secondFingerStartTime = now
		hasSecondFingerMoved = false
		pendingClickTime = now + clickDelayIfStill
	}

	private func handleSecondFingerMoved(_ delta: CGVector, now: TimeInterval) {
		if pendingClickTime != nil, !hasSecondFingerMoved {
			hasSecondFingerMoved = true
			pendingClickTime = now + clickDelayIfMoving
		}

		guard !hasSwiped else { return }

		swipeDelta += delta
		guard swipeDelta.abs > HoverSteeringRules.swipeThreshold * distanceScale else { return }

		hasSwiped = true
		guard !isRelative,
			  let secondFingerStartTime,
			  now - secondFingerStartTime < HoverSteeringRules.swipeTimeLimit else {
			return
		}

		endSecondFingerClick(mustPerformClick: false)

		if let newMode = mode.mode(
			afterSwipe: .init(swipeDelta: swipeDelta),
			firstFingerSide: isOnLeftSide ? .left : .right
		), newMode != mode {
			transition = (from: currentOffset(now: now), startTime: now)
			mode = newMode
			onEvent?(.modeChanged)
		}
	}

	private func endSecondFingerClick(mustPerformClick: Bool) {
		pendingClickTime = nil

		guard secondFingerStartTime != nil else { return }
		secondFingerStartTime = nil

		if !isMouseDown, mustPerformClick {
			pressMouse()
		}
		if isMouseDown {
			isMouseDown = false
			onEvent?(.mouseUp)
		}
	}

	private func pressMouse() {
		guard !isMouseDown else { return }
		isMouseDown = true
		onEvent?(.mouseDown)
	}

	// MARK: - Cursor

	private func currentOffset(now: TimeInterval) -> CGVector {
		let target = offset(for: mode, onLeftSide: isOnLeftSide)
		guard let transition else { return target }
		let ratio = min(max((now - transition.startTime) / transitionDuration, 0), 1)
		return .init(
			dx: transition.from.dx + (target.dx - transition.from.dx) * ratio,
			dy: transition.from.dy + (target.dy - transition.from.dy) * ratio
		)
	}

	private func moveCursorToSteeringFinger(now: TimeInterval) {
		if transition == nil {
			let targetX = steeringPoint.x + currentOffset(now: now).dx
			if abs(targetX - cursor.x) > Self.largeHorizontalJump * distanceScale {
				isOnLeftSide = steeringPoint.x < size.width / 2
			}
		}
		let offset = currentOffset(now: now)
		moveCursor(to: .init(x: steeringPoint.x + offset.dx, y: steeringPoint.y + offset.dy))
	}

	private func moveCursor(to point: CGPoint) {
		cursor = .init(
			x: min(max(point.x, 0), max(size.width - 1, 0)),
			y: min(max(point.y, 0), max(size.height - 1, 0))
		)
		onEvent?(.cursorMoved)
	}
}
