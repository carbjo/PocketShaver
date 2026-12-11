//
//  GamepadLayerView.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-26.
//

import UIKit

class GamepadLayerView: UIView, ImageDerivable {

	enum Mode {
		case `default`
		case thumbnail
	}

	private let leftCollectionStackView: GamepadButtonStackViewCollectionStackView
	private let rightCollectionStackView: GamepadButtonStackViewCollectionStackView
	private var sideButtonStackViews: [GamepadSideButtonLayout: GamepadSideButtonStackView] = [:]
	private var fleetingSideButtonCenterXConstraint: NSLayoutConstraint?
	private var fleetingSideButtonIsLandscapeLeft = false

	private lazy var settingsButton: GamepadSettingsButton = {
		GamepadSettingsButton()
	}()

	private var isLandscapeLeft: Bool {
		if let scene = window?.windowScene,
		   scene.interfaceOrientation == .landscapeLeft {
			return true
		} else {
			return false
		}
	}

	private let inputInteractionModel: InputInteractionModel?
	private let didRequestAssignmentForSideButton: ((GamepadSideButtonPosition) -> Void)
	private let didRequestLayoutSettings: (() -> Void)

	init(
		mode: Mode = .default,
		inputInteractionModel: InputInteractionModel?,
		didRequestAssignmentForButton: @escaping ((GamepadButtonPosition) -> Void),
		didRequestAssignmentForSideButton: @escaping ((GamepadSideButtonPosition) -> Void),
		didRequestLayoutSettings: @escaping (() -> Void)
	) {
		self.inputInteractionModel = inputInteractionModel
		self.didRequestAssignmentForSideButton = didRequestAssignmentForSideButton
		self.didRequestLayoutSettings = didRequestLayoutSettings

		self.leftCollectionStackView = GamepadButtonStackViewCollectionStackView(
			side: .left,
			mode: mode,
			inputInteractionModel: inputInteractionModel
		) { row, index in
			didRequestAssignmentForButton(.init(side: .left, row: row, index: index))
		}
		self.rightCollectionStackView = GamepadButtonStackViewCollectionStackView(
			side: .right,
			mode: mode,
			inputInteractionModel: inputInteractionModel
		) { row, index in
			didRequestAssignmentForButton(.init(side: .right, row: row, index: index))
		}

		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false

		addSubview(leftCollectionStackView)
		addSubview(rightCollectionStackView)
		addSubview(settingsButton)

		let sideMargin: CGFloat = UIScreen.sideMarginForButtons
		let settingsButtonLength = GamepadSettingsButton.length

		let safeAreaInsets: UIEdgeInsets
		switch mode {
		case .default:
			if UIDevice.isIPhoneDuo {
				safeAreaInsets = .init(
					top: UIApplication.safeAreaInsets.top,
					left: 64,
					bottom: UIApplication.safeAreaInsets.bottom,
					right: 64
				)
			} else if GamepadSideButtonLayout.isSupported {
				safeAreaInsets = .init(
					top: UIApplication.safeAreaInsets.top,
					left: max(62, UIApplication.safeAreaInsets.left),
					bottom: UIApplication.safeAreaInsets.bottom,
					right: max(62, UIApplication.safeAreaInsets.right)
				)
			} else {
				safeAreaInsets = UIApplication.safeAreaInsets
			}
		case .thumbnail:
			if GamepadSideButtonLayout.isSupported {
				safeAreaInsets = .init(top: 0, left: 62, bottom: 0, right: 62)
			} else {
				safeAreaInsets = .zero
			}
		}

		// Capture horizontal insets before insertion to avoid a jump when switching layouts.
		NSLayoutConstraint.activate([
			leftCollectionStackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: sideMargin + safeAreaInsets.left),
			leftCollectionStackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -safeAreaInsets.bottom),

			rightCollectionStackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -sideMargin - safeAreaInsets.right),
			rightCollectionStackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -safeAreaInsets.bottom),

			settingsButton.centerXAnchor.constraint(equalTo: centerXAnchor),
			settingsButton.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -UIScreen.main.bounds.size.height * GamepadSettingsButton.verticalScreenPositionRatio),
			settingsButton.widthAnchor.constraint(equalToConstant: settingsButtonLength),
			settingsButton.heightAnchor.constraint(equalToConstant: settingsButtonLength)
		])

		let showSideButtons: Bool
		switch mode {
		case .default:
			showSideButtons = GamepadSideButtonLayout.isAvailable
		case .thumbnail:
			showSideButtons = GamepadSideButtonLayout.isSupported
		}

		if showSideButtons {
			addStackView(
				for: .topLeft,
				horizontalAnchor: leadingAnchor,
				verticalAnchor: topAnchor
			)
			addStackView(
				for: .topRight,
				horizontalAnchor: trailingAnchor,
				verticalAnchor: topAnchor
			)
			addStackView(
				for: .bottomLeft,
				horizontalAnchor: leadingAnchor,
				verticalAnchor: bottomAnchor
			)
			addStackView(
				for: .bottomRight,
				horizontalAnchor: trailingAnchor,
				verticalAnchor: bottomAnchor
			)
			if UIDevice.isIPhoneDuo {
				addStackView(
					for: .middleLeft,
					horizontalAnchor: leadingAnchor,
					verticalAnchor: centerYAnchor
				)
				addStackView(
					for: .middleRight,
					horizontalAnchor: trailingAnchor,
					verticalAnchor: centerYAnchor
				)
			} else {
				// No window yet, so this starts out as if not landscape left.
				// Corrected in didMoveToWindow() and on rotation via updateFleetingSideButtonAnchor().
				fleetingSideButtonCenterXConstraint = addStackView(
					for: .fleetingMiddle,
					horizontalAnchor: fleetingSideButtonHorizontalAnchor(isLandscapeLeft: fleetingSideButtonIsLandscapeLeft),
					verticalAnchor: centerYAnchor,
					isLandscapeLeft: fleetingSideButtonIsLandscapeLeft
				)
			}

		}

		settingsButton.addTarget(self, action: #selector(didTapSettingsButton), for: .touchUpInside)
	}

	convenience init(
		mode: Mode = .default
	) {
		self.init(
			mode: mode,
			inputInteractionModel: nil,
			didRequestAssignmentForButton: {_ in },
			didRequestAssignmentForSideButton: {_ in },
			didRequestLayoutSettings: {}
		)

		isUserInteractionEnabled = false
	}

	required init?(coder: NSCoder) { fatalError() }

	static func asImage(config: GamepadConfig, size: CGSize) -> UIImage {
		let gamepadLayerView = GamepadLayerView(mode: .thumbnail)
		gamepadLayerView.load(config: config)
		NSLayoutConstraint.activate([
			gamepadLayerView.widthAnchor.constraint(equalToConstant: size.width),
			gamepadLayerView.heightAnchor.constraint(equalToConstant: size.height),
		])
		gamepadLayerView.layoutIfNeeded()

		return gamepadLayerView.asImage()
	}

	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
		for view in subviews {
			let pointInSubviewCoordinateSpace = view.convert(point, from: self)
			if view.point(inside: pointInSubviewCoordinateSpace, with: event) {
				return true
			}
		}

		return false
	}

	func load(config: GamepadConfig) {
		leftCollectionStackView.reset()
		rightCollectionStackView.reset()
		for sideButtonStackView in sideButtonStackViews.values {
			sideButtonStackView.reset()
		}

		for mapping in config.mappings {
			switch mapping.position.side {
			case .left:
				leftCollectionStackView.set(mapping.assignment, row: mapping.position.row, index: mapping.position.index)
			case .right:
				rightCollectionStackView.set(mapping.assignment, row: mapping.position.row, index: mapping.position.index)
			}
		}

		if let sideButtonMappings = config.sideButtonMappings {
			for sideButtonMapping in sideButtonMappings {
				guard let stackView = sideButtonStackViews[sideButtonMapping.position.layout] else {
					continue
				}

				switch sideButtonMapping.assignment {
				case .key(let sdlKey):
					stackView.set(sdlKey, at: sideButtonMapping.position.index)
				case .specialButton(let specialButton):
					stackView.set(specialButton, at: sideButtonMapping.position.index)
				case .joystick,
						.selectionWheelButton:
					fatalError()
				case .gamepadScrollTrackpad:
					stackView.setScrollTrackpad(at: sideButtonMapping.position.index)
				}
			}
		}
	}

	func set(isEditing: Bool) {
		leftCollectionStackView.set(isEditing: isEditing)
		rightCollectionStackView.set(isEditing: isEditing)
		for sideButtonStackView in sideButtonStackViews.values {
			sideButtonStackView.set(isEditing: isEditing)
		}
		settingsButton.isHidden = !isEditing
	}

	func updateSlotVisiblity(afterUpdating position: GamepadSideButtonPosition) {
		guard let stackView = sideButtonStackViews[position.layout] else {
			return
		}
		stackView.updateSlotVisiblity()
	}

	override func didMoveToWindow() {
		super.didMoveToWindow()
		updateFleetingSideButtonAnchor()
	}

	// Moves the fleeting side buttons to the side away from the notch.
	@discardableResult
	func updateFleetingSideButtonAnchor() -> Bool {
		guard window != nil,
			  let oldConstraint = fleetingSideButtonCenterXConstraint,
			  let stackView = sideButtonStackViews[.fleetingMiddle] else {
			return false
		}

		let isLandscapeLeft = self.isLandscapeLeft
		guard isLandscapeLeft != fleetingSideButtonIsLandscapeLeft else {
			return false
		}
		fleetingSideButtonIsLandscapeLeft = isLandscapeLeft

		let newConstraint = stackView.centerXAnchor.constraint(
			equalTo: fleetingSideButtonHorizontalAnchor(isLandscapeLeft: isLandscapeLeft),
			constant: GamepadSideButtonLayout.fleetingMiddle.centerXOffset(isLandscapeLeft: isLandscapeLeft)
		)
		NSLayoutConstraint.deactivate([oldConstraint])
		NSLayoutConstraint.activate([newConstraint])
		fleetingSideButtonCenterXConstraint = newConstraint
		setNeedsLayout()

		return true
	}

	private func fleetingSideButtonHorizontalAnchor(isLandscapeLeft: Bool) -> NSLayoutXAxisAnchor {
		isLandscapeLeft ? leadingAnchor : trailingAnchor
	}

	@discardableResult
	private func addStackView(
		for sideButtonLayout: GamepadSideButtonLayout,
		horizontalAnchor: NSLayoutXAxisAnchor,
		verticalAnchor: NSLayoutYAxisAnchor,
		isLandscapeLeft: Bool = false
	) -> NSLayoutConstraint {
		let stackView = GamepadSideButtonStackView(
			sideButtonLayout: sideButtonLayout,
			horizontalAnchor: horizontalAnchor,
			verticalAnchor: verticalAnchor,
			inputInteractionModel: inputInteractionModel
		) { [weak self] index in
			self?.didRequestAssignmentForSideButton(.init(layout: sideButtonLayout, index: index))
		}

		addSubview(stackView)

		let centerXConstraint = stackView.centerXAnchor.constraint(
			equalTo: horizontalAnchor,
			constant: sideButtonLayout.centerXOffset(isLandscapeLeft: isLandscapeLeft)
		)
		NSLayoutConstraint.activate([
			centerXConstraint,
			stackView.centerYAnchor.constraint(equalTo: verticalAnchor, constant: sideButtonLayout.centerYOffset)
		])

		sideButtonStackViews[sideButtonLayout] = stackView

		return centerXConstraint
	}

	@objc private func didTapSettingsButton() {
		didRequestLayoutSettings()
	}
}
