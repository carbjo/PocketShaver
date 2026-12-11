//
//  GamepadScrollTrackpad.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-09.
//

import UIKit

class GamepadScrollTrackpad: UIControl {
	enum InteractionState {
		case collapsed
		case expanded
	}

	private lazy var collapsedTrackpad: CollapsedTrackpad = {
		CollapsedTrackpad(
			gamepadButtonSize: gamepadButtonSize
		)
	}()

	private lazy var expandedTrackpad: ExpandedTrackpad = {
		let view = ExpandedTrackpad(
			length: length,
			expandedHeight: expandedHeight
		)
		view.alpha = 0
		view.transform = .init(scaleX: 1, y: 1/3)
		return view
	}()

	private lazy var length: CGFloat = {
		gamepadButtonSize.length
	}()

	private lazy var expandedHeight: CGFloat = {
		gamepadButtonSize.length * 3
	}()

	private let gamepadButtonSize: GamepadButtonSize
	private var isEditing: Bool
	private let didFire: ((Bool) -> Void)
	private let didRequestAssignment: (() -> Void)

	private var interactionState: InteractionState = .collapsed

	private var ySinceLastScroll: CGFloat? = nil

	private var augmentedBounds: CGRect {
		return bounds.inset(
			by: .init(
				top: -4 - length,
				left: 0,
				bottom: -4 - length,
				right: 0
			)
		)
	}

	private var scrollStep: CGFloat {
		let gamepadScrollSpeed = MiscellaneousSettings.current.gamepadScrollSpeed
		let baseValue = 4 / (gamepadScrollSpeed * gamepadScrollSpeed)
		let multiplier: CGFloat
		switch gamepadButtonSize {
		case .regular:
			multiplier = 1
		case .small:
			multiplier = GamepadButtonSize.small.length / GamepadButtonSize.regular.length
		}
		return baseValue * multiplier
	}

	init(
		gamepadButtonSize: GamepadButtonSize,
		didFire: @escaping ((Bool) -> Void),
		isEditing: Bool,
		didRequestAssignment: @escaping (() -> Void)
	) {
		self.gamepadButtonSize = gamepadButtonSize
		self.isEditing = isEditing
		self.didFire = didFire
		self.didRequestAssignment = didRequestAssignment

		super.init(frame: .zero)

		addSubview(collapsedTrackpad)
		addSubview(expandedTrackpad)

		let expandedHeight = length * 3

		NSLayoutConstraint.activate([
			collapsedTrackpad.centerXAnchor.constraint(equalTo: centerXAnchor),
			collapsedTrackpad.centerYAnchor.constraint(equalTo: centerYAnchor),
			collapsedTrackpad.widthAnchor.constraint(equalToConstant: length),
			collapsedTrackpad.heightAnchor.constraint(equalToConstant: length),

			expandedTrackpad.centerXAnchor.constraint(equalTo: centerXAnchor),
			expandedTrackpad.centerYAnchor.constraint(equalTo: centerYAnchor),
			expandedTrackpad.widthAnchor.constraint(equalToConstant: length),
			expandedTrackpad.heightAnchor.constraint(equalToConstant: expandedHeight),

			widthAnchor.constraint(equalToConstant: length),
			heightAnchor.constraint(equalToConstant: length)
		])
	}

	required init?(coder: NSCoder) { fatalError() }

	func set(isEditing: Bool) {
		self.isEditing = isEditing
	}

	private func updateInteractionState(_ interactionState: InteractionState) {
		guard self.interactionState != interactionState else {
			return
		}

		self.interactionState = interactionState

		switch interactionState {
		case .collapsed:
			UIView.animate(withDuration: 0.1) {
				self.collapsedTrackpad.alpha = 1
				self.collapsedTrackpad.transform = .identity
				self.expandedTrackpad.alpha = 0
				self.expandedTrackpad.transform = .init(scaleX: 1, y: 1/3)
			}
		case .expanded:
			UIView.animate(withDuration: 0.1) {
				self.collapsedTrackpad.alpha = 0
				self.collapsedTrackpad.transform = .init(scaleX: 1, y: 3)
				self.expandedTrackpad.alpha = 1
				self.expandedTrackpad.transform = .identity
			}
		}
	}

	override func point(inside point: CGPoint, with _: UIEvent?) -> Bool {
		switch interactionState {
		case .collapsed:
			bounds.contains(point)
		case .expanded:
			augmentedBounds.contains(point)
		}
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesBegan(touches, with: event)

		if !isEditing {
			updateInteractionState(.expanded)
		}

		guard let touch = touchInside(touches) else {
			return
		}

		ySinceLastScroll = touch.location(in: self).y
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesMoved(touches, with: event)

		guard !isEditing,
			  let touch = touches.first,
			  let ySinceLastScroll else {
			return
		}

		let y = touch.location(in: self).y
		let dy = y - ySinceLastScroll

		// Wheel-style: finger moving down scrolls down the document, unless
		// inverted in Preferences
		let isInverted = MiscellaneousSettings.current.gamepadScrollInverted
		let scrollStep = scrollStep
		if dy < -scrollStep {
			self.ySinceLastScroll = y
			didFire(isInverted)
		} else if dy > scrollStep {
			self.ySinceLastScroll = y
			didFire(!isInverted)
		}
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		super.touchesEnded(touches, with: event)

		if isEditing {
			didRequestAssignment()
		}

		updateInteractionState(.collapsed)

		ySinceLastScroll = nil
	}

	private func touchInside(_ touches: Set<UITouch>) -> UITouch? {
		for touch in touches {
			if bounds.contains(touch.location(in: self)) {
				return touch
			}
		}

		return nil
	}
}

private class CollapsedTrackpad: UIView {
	let gamepadButtonSize: GamepadButtonSize

	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.text = "Scroll"
		if gamepadButtonSize == .small {
			label.font = .systemFont(ofSize: 13)
		}
		label.textColor = .white.withAlphaComponent(0.25)
		label.textAlignment = .center
		return label
	}()

	init(
		gamepadButtonSize: GamepadButtonSize
	) {
		self.gamepadButtonSize = gamepadButtonSize

		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false
		backgroundColor = .lightGray.withAlphaComponent(0.5)
		layer.cornerRadius = 8

		addSubview(titleLabel)

		NSLayoutConstraint.activate([
			titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
			titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
		])
	}

	required init?(coder: NSCoder) { fatalError() }
}

private class ExpandedTrackpad: UIView {
	private let length: CGFloat
	private let expandedHeight: CGFloat

	init(
		length: CGFloat,
		expandedHeight: CGFloat
	) {
		self.length = length
		self.expandedHeight = expandedHeight

		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false
		backgroundColor = .lightGray.withAlphaComponent(0.5)
		layer.cornerRadius = 8

		addLines()
	}

	required init?(coder: NSCoder) { fatalError() }

	private func addLines() {
		let steps = 8
		for i in 1..<8 {
			let line = UIView.withoutConstraints()
			line.backgroundColor = .white.withAlphaComponent(0.25)

			addSubview(line)

			let stepRatio = CGFloat(i) / CGFloat(steps)
			let longerLineMultiplier: CGFloat = [1, 4, 7].contains(i) ? 1 : 2

			NSLayoutConstraint.activate([
				line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: length * longerLineMultiplier / 10),
				line.centerYAnchor.constraint(equalTo: topAnchor, constant: stepRatio * expandedHeight),
				line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -length * longerLineMultiplier / 10),
				line.heightAnchor.constraint(equalToConstant: 0.5)
			])
		}
	}
}
