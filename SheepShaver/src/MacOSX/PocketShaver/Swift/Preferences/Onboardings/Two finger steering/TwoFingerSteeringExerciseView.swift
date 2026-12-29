//
//  TwoFingerSteeringExerciseView.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

enum TwoFingerSteeringExercise {
	case doubleClick
	case sixAreas
	case reachBottom
	case longDrag

	var title: String {
		switch self {
		case .doubleClick: "Double-click the file"
		case .sixAreas: "Move the cursor to all six areas"
		case .reachBottom: "Click the file at the bottom"
		case .longDrag: "Drag the file to the trash"
		}
	}

	var instructions: String {
		switch self {
		case .doubleClick: "Move the cursor with one thumb, then tap twice with the other."
		case .sixAreas: "Hold one thumb on the screen and swipe with the other. Then switch thumbs."
		case .reachBottom: "Swipe down to put the cursor lower than your thumb."
		case .longDrag: "Hold with one thumb. Drag with the other, and lift it to get further."
		}
	}

	/// Shown when the user hasn't managed after a while
	var tip: String {
		switch self {
		case .doubleClick: "Steer with your left thumb and tap with your right one."
		case .sixAreas: "Steer with the left thumb for the areas to the left, and the right thumb for those to the right."
		case .reachBottom: "Steer with your right thumb. The cursor ends up far to the left of it."
		case .longDrag: "Steer with your left thumb. Press with the right one when the cursor is on the file."
		}
	}

	var initialMode: HoverOffsetMode {
		switch self {
		case .longDrag: .farAbove
		default: .diagonallyAbove
		}
	}
}

/// Full screen page where the user tries two finger steering on a pretend desktop
@MainActor
final class TwoFingerSteeringExerciseView: UIView {
	private static let tipDelay: TimeInterval = 15

	private let exercise: TwoFingerSteeringExercise
	private let onBack: () -> Void
	private let onClose: () -> Void
	private let onFinish: () -> Void

	private let desktopView: TwoFingerSteeringDesktopView
	private let feedbackGenerator = UIImpactFeedbackGenerator(style: .medium)
	private let successFeedbackGenerator = UINotificationFeedbackGenerator()

	private lazy var displayLink = TwoFingerSteeringDisplayLink { [weak self] in
		self?.tick(now: $0)
	}
	private var startTime: TimeInterval?
	private var isShowingHint = false
	private var isCompleted = false
	private var laidOutSize: CGSize = .zero
	private var laidOutInsets: UIEdgeInsets = .zero

	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.font = .systemFont(ofSize: 17)
		label.textColor = .white
		label.textAlignment = .center
		label.text = exercise.title
		return label
	}()

	private lazy var detailLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.font = .systemFont(ofSize: 13)
		label.textColor = .white
		label.textAlignment = .center
		label.numberOfLines = 0
		label.text = exercise.instructions
		return label
	}()

	private lazy var bannerView: InformationBackgroundView = {
		let view = InformationBackgroundView.withoutConstraints()
		// Easier to read than the light version, since the text is white
		view.overrideUserInterfaceStyle = .dark
		view.isUserInteractionEnabled = false
		return view
	}()

	private lazy var closeButton = TwoFingerSteeringChromeButton(systemName: "xmark", label: "Close") { [weak self] in
		self?.onClose()
	}

	private lazy var backButton = TwoFingerSteeringChromeButton(systemName: "chevron.left", label: "Back") { [weak self] in
		self?.onBack()
	}

	private lazy var skipButton = TwoFingerSteeringChromeButton(title: "Skip") { [weak self] in
		self?.onFinish()
	}

	private lazy var successView: UIView = {
		let imageView = UIImageView(image: UIImage(
			systemName: "checkmark.circle.fill",
			withConfiguration: UIImage.SymbolConfiguration(pointSize: 40)
		))
		imageView.tintColor = Colors.okColor
		imageView.contentMode = .center

		let label = UILabel()
		label.font = .boldSystemFont(ofSize: 20)
		label.textColor = Colors.primaryText
		label.textAlignment = .center
		label.text = "Well done!"

		let button = UIButton(configuration: .primaryActionConfig)
		button.setTitle("Continue", for: .normal)
		button.addAction(.init { [weak self] _ in self?.onFinish() }, for: .touchUpInside)

		let stackView = UIStackView(arrangedSubviews: [imageView, label, button])
		stackView.translatesAutoresizingMaskIntoConstraints = false
		stackView.axis = .vertical
		stackView.spacing = 12

		let view = UIView.withoutConstraints()
		view.backgroundColor = Colors.primaryBackground
		view.layer.cornerRadius = 16
		view.layer.shadowColor = UIColor.black.cgColor
		view.layer.shadowOpacity = 0.4
		view.layer.shadowRadius = 12
		view.layer.shadowOffset = .zero
		view.addSubview(stackView)

		NSLayoutConstraint.activate([
			stackView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
			stackView.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
			stackView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
			stackView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18),
			button.widthAnchor.constraint(equalToConstant: 180),
			button.heightAnchor.constraint(equalToConstant: 44)
		])
		return view
	}()

	init(
		exercise: TwoFingerSteeringExercise,
		onBack: @escaping () -> Void,
		onClose: @escaping () -> Void,
		onFinish: @escaping () -> Void
	) {
		self.exercise = exercise
		self.onBack = onBack
		self.onClose = onClose
		self.onFinish = onFinish
		// The user's own distance for 'just above', so that it feels as it will.
		// When reaching for the bottom it is at least the default one, since a
		// shorter one would leave no room for a file that is out of its reach.
		let justAboveModifier = MiscellaneousSettings.current.hoverJustAboveOffsetModifier
		desktopView = .init(simulator: .init(
			justAboveModifier: exercise == .reachBottom ? max(justAboveModifier, 1) : justAboveModifier
		))

		super.init(frame: .zero)

		isMultipleTouchEnabled = true
		desktopView.isUserInteractionEnabled = false
		desktopView.translatesAutoresizingMaskIntoConstraints = false

		addSubview(desktopView)
		addSubview(bannerView)
		bannerView.contentView.addSubview(titleLabel)
		bannerView.contentView.addSubview(detailLabel)
		addSubview(closeButton)
		addSubview(backButton)
		addSubview(skipButton)

		NSLayoutConstraint.activate([
			desktopView.leadingAnchor.constraint(equalTo: leadingAnchor),
			desktopView.topAnchor.constraint(equalTo: topAnchor),
			desktopView.trailingAnchor.constraint(equalTo: trailingAnchor),
			desktopView.bottomAnchor.constraint(equalTo: bottomAnchor),

			closeButton.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
			closeButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 8),
			backButton.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 8),
			backButton.topAnchor.constraint(equalTo: closeButton.topAnchor),
			skipButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -12),
			skipButton.topAnchor.constraint(equalTo: closeButton.topAnchor),

			bannerView.centerXAnchor.constraint(equalTo: centerXAnchor),
			bannerView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 8),
			bannerView.leadingAnchor.constraint(greaterThanOrEqualTo: backButton.trailingAnchor, constant: 12),
			bannerView.trailingAnchor.constraint(lessThanOrEqualTo: skipButton.leadingAnchor, constant: -12),
			bannerView.widthAnchor.constraint(equalToConstant: 460).withPriority(.defaultHigh),
			// Leaves room for the areas on both sides of it
			bannerView.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.56),
			titleLabel.leadingAnchor.constraint(equalTo: bannerView.leadingAnchor, constant: 16),
			titleLabel.topAnchor.constraint(equalTo: bannerView.topAnchor, constant: 6),
			titleLabel.trailingAnchor.constraint(equalTo: bannerView.trailingAnchor, constant: -16),
			detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
			detailLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
			detailLabel.bottomAnchor.constraint(equalTo: bannerView.bottomAnchor, constant: -6)
		])

		let hasHapticFeedback = MiscellaneousSettings.current.mouseHapticFeedback
		desktopView.onOutcome = { [weak self] in
			if hasHapticFeedback {
				self?.feedbackGenerator.impactOccurred()
			}
			self?.handle($0)
		}
		desktopView.onAreaCompleted = { [weak self] completed, total in
			guard let self else { return }
			if hasHapticFeedback {
				feedbackGenerator.impactOccurred()
			}
			titleLabel.text = "\(exercise.title) (\(completed) of \(total))"
			if completed == total {
				complete()
			}
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layoutSubviews() {
		super.layoutSubviews()

		guard bounds.width > bounds.height,
			  bounds.size != laidOutSize || safeAreaInsets != laidOutInsets,
			  !isCompleted else {
			return
		}
		laidOutSize = bounds.size
		laidOutInsets = safeAreaInsets
		setupDesktop()
	}

	// MARK: - Desktop

	private func setupDesktop() {
		let size = bounds.size
		let scale = Self.iconScale(for: size)
		let sideMargin = max(safeAreaInsets.left, safeAreaInsets.right) + 44 * scale
		let bottomItemY = size.height - max(safeAreaInsets.bottom, 6) - 42 * scale

		desktopView.simulator.reset(size: size, mode: exercise.initialMode, cursor: .zero)
		titleLabel.text = exercise.title

		var cursor = CGPoint(x: size.width * 0.44, y: size.height * 0.72)
		var items = [TwoFingerSteeringDesktopView.Item]()
		var areas = [TwoFingerSteeringDesktopView.Area]()

		switch exercise {
		case .doubleClick:
			items = [.init(
				id: "file",
				kind: .document,
				title: "Read me",
				center: .init(x: size.width * 0.61, y: size.height * 0.34)
			)]
		case .sixAreas:
			areas = sixAreas(size: size)
			cursor = .init(x: size.width * 0.5, y: size.height * 0.52)
		case .reachBottom:
			items = [bottomFile(size: size, scale: scale)]
			cursor = .init(x: size.width * 0.5, y: size.height * 0.4)
		case .longDrag:
			items = [
				.init(
					id: "trash",
					kind: .trash,
					title: "Trash",
					center: .init(x: size.width - sideMargin, y: bottomItemY)
				),
				.init(
					id: "file",
					kind: .document,
					title: "Old file",
					center: .init(x: sideMargin, y: max(size.height * 0.24, safeAreaInsets.top + 76)),
					isDraggable: true
				)
			]
			cursor = .init(x: size.width * 0.3, y: size.height * 0.5)
		}

		desktopView.reset(
			size: size,
			scale: scale,
			mode: exercise.initialMode,
			cursor: cursor,
			items: items,
			areas: areas
		)
	}

	/// A file at the very bottom, so low that with the cursor just above it, the
	/// thumb would have to be below the screen. Only the side offset reaches it.
	private func bottomFile(size: CGSize, scale: CGFloat) -> TwoFingerSteeringDesktopView.Item {
		let bottomMargin: CGFloat = 2
		let thumbMargin: CGFloat = 5
		let justAboveDistance = -desktopView.simulator.offset(for: .justAbove, onLeftSide: true).dy
		let height = min(
			TwoFingerSteeringDesktopView.itemHeight * scale,
			justAboveDistance - bottomMargin - thumbMargin
		)
		let sizeRatio = height / (TwoFingerSteeringDesktopView.itemHeight * scale)
		let iconHeight = TwoFingerSteeringDesktopView.iconHeight * scale * sizeRatio

		return .init(
			id: "file",
			kind: .document,
			title: "Read me",
			center: .init(x: size.width * 0.25, y: size.height - bottomMargin - height + iconHeight / 2),
			sizeRatio: sizeRatio,
			hasMarginAbove: false
		)
	}

	/// The spots around two resting thumbs. The ones near the middle of the screen
	/// are almost the same for both thumbs, so they are merged.
	private func sixAreas(size: CGSize) -> [TwoFingerSteeringDesktopView.Area] {
		let simulator = desktopView.simulator
		let thumb = CGPoint(x: size.width * 0.15, y: size.height * 0.64)

		func y(_ mode: HoverOffsetMode) -> CGFloat {
			thumb.y + simulator.offset(for: mode, onLeftSide: true).dy
		}

		let radius = min(size.height * 0.105, (y(.justAbove) - y(.farAbove)) / 2 - 3)
		return [
			.init(center: .init(x: thumb.x, y: y(.farAbove)), radius: radius),
			.init(center: .init(x: thumb.x, y: y(.justAbove)), radius: radius),
			.init(center: .init(x: size.width / 2, y: y(.diagonallyAbove)), radius: radius),
			.init(center: .init(x: size.width / 2, y: y(.sideways)), radius: radius),
			.init(center: .init(x: size.width - thumb.x, y: y(.farAbove)), radius: radius),
			.init(center: .init(x: size.width - thumb.x, y: y(.justAbove)), radius: radius)
		]
	}

	static func iconScale(for size: CGSize) -> CGFloat {
		min(max(size.height / 390, 0.9), 1.4)
	}

	// MARK: - Progress

	private func tick(now: TimeInterval) {
		let startTime = self.startTime ?? now
		self.startTime = startTime

		desktopView.tick(now: now)

		if !isShowingHint, !isCompleted, now - startTime > Self.tipDelay {
			showHint(exercise.tip)
		}
	}

	private func handle(_ outcome: TwoFingerSteeringDesktopView.Outcome) {
		guard !isCompleted else { return }

		switch (exercise, outcome) {
		case (.doubleClick, .doubleClicked),
			(.reachBottom, .clicked),
			(.longDrag, .droppedInTrash):
			complete()
		case (.doubleClick, .clicked):
			showHint("That was one click. Tap twice, quickly, to double-click.")
		case (.reachBottom, .clickedNothing) where desktopView.simulator.mode != .sideways:
			// Swiping straight down does nothing from 'just above', but this always works
			showHint("Get the cursor lower: Steer with your right thumb and swipe down-left with the other.")
		case (.doubleClick, .clickedNothing),
			(.reachBottom, .clickedNothing):
			showHint("The cursor has to be on the file when you tap.")
		case (.longDrag, .clickedNothing):
			showHint("The cursor has to be on the file when you press.")
		case (.longDrag, .droppedElsewhere):
			showHint("You let go of the file. Hold the thumb that presses until you reach the trash.")
		default:
			break
		}
	}

	private func showHint(_ text: String) {
		isShowingHint = true

		// White like the rest of the information, so the icon tells it apart
		let attachment = NSTextAttachment()
		attachment.image = UIImage(
			systemName: "lightbulb.fill",
			withConfiguration: UIImage.SymbolConfiguration(font: detailLabel.font)
		)?.withTintColor(.white)
		let attributedText = NSMutableAttributedString(attachment: attachment)
		attributedText.append(.init(string: " \(text)"))
		detailLabel.attributedText = attributedText
		detailLabel.accessibilityLabel = "Tip: \(text)"

		bannerView.transform = .init(scaleX: 1.06, y: 1.06)
		UIView.animate(
			withDuration: 0.4,
			delay: 0,
			usingSpringWithDamping: 0.5,
			initialSpringVelocity: 0,
			options: .allowUserInteraction
		) {
			self.bannerView.transform = .identity
		}
	}

	private func complete() {
		guard !isCompleted else { return }
		isCompleted = true
		successFeedbackGenerator.notificationOccurred(.success)

		// Let the user see the result first
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
			self?.showSuccess()
		}
	}

	private func showSuccess() {
		skipButton.isHidden = true
		addSubview(successView)
		NSLayoutConstraint.activate([
			successView.centerXAnchor.constraint(equalTo: centerXAnchor),
			successView.centerYAnchor.constraint(equalTo: centerYAnchor)
		])
		successView.alpha = 0
		UIView.animate(withDuration: 0.25) {
			self.successView.alpha = 1
		}
	}

	// MARK: - Touches

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
			desktopView.touchBegan(ObjectIdentifier(touch), at: touch.location(in: self), now: touch.timestamp)
		}
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			desktopView.touchMoved(ObjectIdentifier(touch), to: touch.location(in: self), now: touch.timestamp)
		}
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			desktopView.touchEnded(ObjectIdentifier(touch), now: touch.timestamp)
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		desktopView.cancelTouches()
	}
}

extension TwoFingerSteeringExerciseView: TwoFingerSteeringTutorialPage {
	func start() {
		displayLink.start()
	}

	func stop() {
		displayLink.stop()
		desktopView.cancelTouches()
	}
}

/// Small button on top of the pretend desktop
final class TwoFingerSteeringChromeButton: UIButton {
	init(
		systemName: String? = nil,
		title: String? = nil,
		label: String? = nil,
		action: @escaping () -> Void
	) {
		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false

		var configuration = UIButton.Configuration.filled()
		configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.6)
		configuration.baseForegroundColor = .white
		configuration.cornerStyle = .capsule
		configuration.contentInsets = .init(top: 0, leading: 10, bottom: 0, trailing: 10)
		if let systemName {
			configuration.image = UIImage(
				systemName: systemName,
				withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
			)
		}
		if let title {
			configuration.attributedTitle = .init(title, attributes: .init([.font: UIFont.boldSystemFont(ofSize: 14)]))
		}
		self.configuration = configuration
		accessibilityLabel = label ?? title
		addAction(.init { _ in action() }, for: .touchUpInside)

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 34),
			widthAnchor.constraint(greaterThanOrEqualToConstant: 34)
		])
	}

	required init?(coder: NSCoder) { fatalError() }
}
