//
//  GestureInputView.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-26.
//

import UIKit

class GestureInputView: UIView {
	enum DraggingMode {
		case none
		case twoFingers
		case threeFingers
	}

	enum TwoFingerGestureFingerRelease {
		case firstFinger
		case secondFinger
		case both
	}

	private var touchDictionary = [UITouch: CGPoint]()
	/// Touches of a cancelled gesture. They are ignored until they end, so the
	/// fingers still down don't resume the gesture or count toward a new one.
	private var cancelledTouches = Set<UITouch>()
	private var draggingMode: DraggingMode = .none
	private var secondFingerTouch: UITouch?
	private var state: OverlayState

	var isDragging: Bool {
		draggingMode != .none
	}

	/// The fingers down now, as this view tracks them
	var heldTouches: Set<UITouch> {
		Set(touchDictionary.keys)
	}

	var reportTwoFingerDragProgress: ((CGFloat) -> Void)?
	var reportThreeFingerDragProgress: ((CGVector) -> Void)?
	var reportSecondFingerDragProgress: ((CGVector) -> Void)?
	var didBeginThreeFingerGesture: (() -> Void)?
	var didReleaseThreeFingerGesture: (() -> Void)?
	var didBeginTwoFingerGesture: (() -> Void)?
	var didReleaseTwoFingerGesture: (() -> Void)?
	var didReleaseOneFingerDuringTwoFingerGesture: ((TwoFingerGestureFingerRelease) -> Void)?

	init(state: OverlayState) {
		self.state = state

		super.init(frame: .zero)

		isMultipleTouchEnabled = true
		backgroundColor = .darkGray.withAlphaComponent(0)

	}

#if targetEnvironment(macCatalyst)
	// Catalyst: SDL's window transposes on refocus and clamps mouse-x, so the
	// guest cursor follows the UIKit pointer instead. Buttons still go through
	// SDL. Hover covers button-up moves; touchesMoved covers drags.
	private weak var catalystHover: UIHoverGestureRecognizer?

	override func didMoveToWindow() {
		super.didMoveToWindow()
		// Attach to the window, not this view: SDL's transposed view geometry
		// can shrink this view and clip the pointer at the wrong edge.
		if let window, catalystHover == nil {
			let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleCatalystPointerHover(_:)))
			window.addGestureRecognizer(hover)
			catalystHover = hover
		}
		if let window {
			installCatalystScrollRecognizer(on: window)
		}
	}

	@objc private func handleCatalystPointerHover(_ recognizer: UIHoverGestureRecognizer) {
		guard state != .editingGamepad, let window else { return }
		let p = recognizer.location(in: window)
		objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
	}

	// Catalyst: SDL takes wheel input from GCMouse, which gets no scroll events
	// here. A pan recognizer that accepts only scroll input (no touch types)
	// sees mouse wheel and trackpad scrolling without taking clicks or drags.
	private weak var catalystScroll: UIPanGestureRecognizer?
	private var catalystScrollRemainder: CGFloat = 0
	// Points of scroll per wheel step.
	private static let catalystScrollStep: CGFloat = 12

	private func installCatalystScrollRecognizer(on window: UIWindow) {
		guard catalystScroll == nil else { return }
		let scroll = UIPanGestureRecognizer(target: self, action: #selector(handleCatalystScroll(_:)))
		scroll.allowedScrollTypesMask = .all
		scroll.allowedTouchTypes = []
		scroll.cancelsTouchesInView = false
		window.addGestureRecognizer(scroll)
		catalystScroll = scroll
	}

	@objc private func handleCatalystScroll(_ recognizer: UIPanGestureRecognizer) {
		switch recognizer.state {
		case .began:
			catalystScrollRemainder = 0
		case .changed:
			break
		default:
			catalystScrollRemainder = 0
			return
		}
		guard state != .editingGamepad else { return }
		// Translation follows the content, already adjusted for the user's
		// natural scrolling setting: positive y shows content above, which is
		// a wheel-up step.
		let dy = recognizer.translation(in: recognizer.view).y
		recognizer.setTranslation(.zero, in: recognizer.view)
		catalystScrollRemainder += dy
		let steps = Int(catalystScrollRemainder / Self.catalystScrollStep)
		guard steps != 0 else { return }
		catalystScrollRemainder -= CGFloat(steps) * Self.catalystScrollStep
		objc_ADBMouseWheelSteps(steps)
	}
#endif
	
	required init?(coder: NSCoder) { fatalError() }

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		if state != .editingGamepad {
			super.touchesBegan(touches, with: event)
		}

		if touchDictionary.count == 1,
		   secondFingerTouch == nil {
			secondFingerTouch = Array(touches).first!
		}

		for touch in touches {
			touchDictionary[touch] = touch.location(in: self)
		}

		if touchDictionary.count >= 3 {
			draggingMode = .threeFingers
			didBeginThreeFingerGesture?()
		} else if touchDictionary.count >= 2 {
			draggingMode = .twoFingers
			didBeginTwoFingerGesture?()
		 }

#if !targetEnvironment(macCatalyst)
		// iOS: snap the cursor to the steering finger as it lands. draggingMode
		// must be set first for the three-finger guard. No-op outside hover mode.
		forwardSteeringTouchPosition(from: touches)
#endif
	}

#if !targetEnvironment(macCatalyst)
	// Sole cursor driver during two-finger steering: forwards the steering
	// finger's window position. The steering finger is the tracked touch that
	// isn't secondFingerTouch, picked by min hashValue so the choice is stable
	// within a gesture (a simultaneous two-finger landing never sets
	// secondFingerTouch). Three-finger gestures don't move the cursor.
	private func forwardSteeringTouchPosition(from touches: Set<UITouch>) {
		guard state != .editingGamepad, draggingMode != .threeFingers, let window else {
			return
		}
		let steeringTouch = touchDictionary.keys
			.filter { $0 != secondFingerTouch }
			.min { $0.hashValue < $1.hashValue }
		guard let steeringTouch, touches.contains(steeringTouch) else {
			return
		}
		let p = steeringTouch.location(in: window)
		objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
	}
#endif

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesMoved(touches, with: event)

		let touches = touches.subtracting(cancelledTouches)
		guard !touches.isEmpty else {
			return
		}

#if targetEnvironment(macCatalyst)
		// A Catalyst mouse drag arrives as a single touch. Route it through the
		// same bypass, since hover only fires with no button pressed.
		if state != .editingGamepad, touchDictionary.count == 1,
		   let touch = touches.first, let window {
			let p = touch.location(in: window)
			objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
		}
#endif

#if !targetEnvironment(macCatalyst)
		// iOS: only the steering finger drives the cursor.
		forwardSteeringTouchPosition(from: touches)
#endif

		if let secondFingerTouch,
		   let prevSecondFingerPos = touchDictionary[secondFingerTouch] {
			let newSecondFingerPos = secondFingerTouch.location(in: self)
			let secondFingerTouchDelta = CGVector(
				dx: newSecondFingerPos.x - prevSecondFingerPos.x,
				dy: newSecondFingerPos.y - prevSecondFingerPos.y
			)
			if secondFingerTouchDelta != .zero {
				reportSecondFingerDragProgress?(secondFingerTouchDelta)
			}
		}

		if draggingMode != .none {
			var totalDeltaXUp: CGFloat = 0
			var totalDeltaXDown: CGFloat = 0
			var totalDeltaYUp: CGFloat = 0
			var totalDeltaYDown: CGFloat = 0

			for touch in touches {
				guard let previousPos = touchDictionary[touch] else {
					print("-- unexpected")
					continue
				}
				let newXPos = touch.location(in: self).x
				let deltaX = newXPos - previousPos.x
				if deltaX < 0 {
					totalDeltaXUp = min(deltaX, totalDeltaXUp)
				} else {
					totalDeltaXDown = max(deltaX, totalDeltaXDown)
				}

				let newYPos = touch.location(in: self).y
				let deltaY = newYPos - previousPos.y
				if deltaY < 0 {
					totalDeltaYUp = min(deltaY, totalDeltaYUp)
				} else {
					totalDeltaYDown = max(deltaY, totalDeltaYDown)
				}

				touchDictionary[touch] = .init(x: newXPos, y: newYPos)
			}
			
			let totalDeltaX = totalDeltaXUp + totalDeltaXDown
			let totalDeltaY = totalDeltaYUp + totalDeltaYDown

			switch draggingMode {
			case .twoFingers:
				reportTwoFingerDragProgress?(totalDeltaY)
			case .threeFingers:
				reportThreeFingerDragProgress?(.init(dx: totalDeltaX, dy: totalDeltaY))
			default:
				fatalError()
			}
		}
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesEnded(touches, with: event)

		let touches = removingCancelledTouches(from: touches)
		guard !touches.isEmpty else {
			return
		}

		for touch in touches {
			touchDictionary[touch] = nil
		}

		if draggingMode == .twoFingers {
			let fingerRelease: TwoFingerGestureFingerRelease
			if touches.count > 1 || touchDictionary.isEmpty {
				fingerRelease = .both
			} else if touches.first == secondFingerTouch {
				fingerRelease = .secondFinger
			} else {
				fingerRelease = .firstFinger
			}
			didReleaseOneFingerDuringTwoFingerGesture?(fingerRelease)
		}

		if (secondFingerTouch != nil && touches.contains(secondFingerTouch!)) || touchDictionary.isEmpty {
			self.secondFingerTouch = nil
		}

		if touchDictionary.isEmpty {
			let draggingModeAtRelease = draggingMode
			draggingMode = .none
			switch draggingModeAtRelease {
			case .threeFingers:
				didReleaseThreeFingerGesture?()
			case .twoFingers:
				didReleaseTwoFingerGesture?()
			default: break
			}
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesCancelled(touches, with: event)

		let touches = removingCancelledTouches(from: touches)
		guard !touches.isEmpty else {
			return
		}

		for touch in touches {
			touchDictionary[touch] = nil
		}
		if touchDictionary.count <= 1 {
			secondFingerTouch = nil
		}
		if touchDictionary.isEmpty {
			let wasThreeFingerDragging = draggingMode == .threeFingers
			draggingMode = .none
			if wasThreeFingerDragging {
				didReleaseThreeFingerGesture?()
			}
		}
	}

	/// Drops the gesture in flight without reporting a release, for when the
	/// view is re-hosted mid-gesture and its touches may never end here.
	/// Returns the dragging mode the gesture was in.
	@discardableResult
	func cancelGesture() -> DraggingMode {
		// A touch whose end never reached this view stays here until now
		cancelledTouches = cancelledTouches.filter { $0.phase != .ended && $0.phase != .cancelled }
		cancelledTouches.formUnion(touchDictionary.keys)
		touchDictionary.removeAll()
		secondFingerTouch = nil

		let draggingModeAtCancel = draggingMode
		draggingMode = .none
		return draggingModeAtCancel
	}

	/// Forgets the cancelled touches among `touches`, which have now ended,
	/// and returns the rest
	private func removingCancelledTouches(from touches: Set<UITouch>) -> Set<UITouch> {
		let cancelled = touches.intersection(cancelledTouches)
		cancelledTouches.subtract(cancelled)
		return touches.subtracting(cancelled)
	}

	func set(state: OverlayState) {
		let previousState = self.state
		self.state = state

		if previousState != .editingGamepad && state == .editingGamepad {
			UIView.animate(withDuration: 0.3) {
				self.backgroundColor = .darkGray.withAlphaComponent(0.8)
			}
		} else if previousState == .editingGamepad && state != .editingGamepad {
			UIView.animate(withDuration: 0.3) {
				self.backgroundColor = .darkGray.withAlphaComponent(0)
			}
		}
	}
}
