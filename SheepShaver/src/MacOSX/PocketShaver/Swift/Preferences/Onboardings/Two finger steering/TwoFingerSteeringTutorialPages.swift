//
//  TwoFingerSteeringTutorialPages.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

@MainActor
protocol TwoFingerSteeringTutorialPage: UIView {
	func start()
	func stop()
}

/// Page that explains one thing with an animation
@MainActor
final class TwoFingerSteeringExplanationView: UIView, TwoFingerSteeringTutorialPage {
	struct Content {
		let step: Int
		let title: String
		let text: String
		let animation: TwoFingerSteeringAnimation
		let nextTitle: String
	}

	private let animationView: TwoFingerSteeringAnimationView

	init(
		content: Content,
		stepCount: Int,
		onBack: (() -> Void)?,
		onClose: @escaping () -> Void,
		onNext: @escaping () -> Void
	) {
		animationView = .init(animation: content.animation)

		super.init(frame: .zero)

		backgroundColor = Colors.primaryBackground

		let stepLabel = UILabel.withoutConstraints()
		stepLabel.font = .systemFont(ofSize: 13, weight: .semibold)
		stepLabel.textColor = Colors.primaryButton
		stepLabel.text = "Step \(content.step) of \(stepCount)"

		let titleLabel = UILabel.withoutConstraints()
		titleLabel.font = .boldSystemFont(ofSize: 20)
		titleLabel.textColor = Colors.primaryText
		titleLabel.textAlignment = .center
		titleLabel.adjustsFontSizeToFitWidth = true
		titleLabel.minimumScaleFactor = 0.7
		titleLabel.text = content.title

		let textLabel = UILabel.withoutConstraints()
		textLabel.font = .systemFont(ofSize: 14)
		textLabel.textColor = Colors.secondaryText
		textLabel.textAlignment = .center
		textLabel.numberOfLines = 0
		textLabel.text = content.text
		textLabel.setContentCompressionResistancePriority(.required, for: .vertical)

		let closeButton = TwoFingerSteeringChromeButton(systemName: "xmark", label: "Close", action: onClose)

		let nextButton = UIButton(configuration: .primaryActionConfig)
		nextButton.translatesAutoresizingMaskIntoConstraints = false
		nextButton.setTitle(content.nextTitle, for: .normal)
		nextButton.addAction(.init { _ in onNext() }, for: .touchUpInside)

		let backButton = UIButton(configuration: .secondaryActionConfig)
		backButton.translatesAutoresizingMaskIntoConstraints = false
		backButton.setTitle("Back", for: .normal)
		backButton.isHidden = onBack == nil
		backButton.addAction(.init { _ in onBack?() }, for: .touchUpInside)

		animationView.translatesAutoresizingMaskIntoConstraints = false
		animationView.isAccessibilityElement = true
		animationView.accessibilityLabel = "Animation. \(content.text)"

		for view in [animationView, stepLabel, titleLabel, textLabel, closeButton, nextButton, backButton] {
			addSubview(view)
		}

		let guide = safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			closeButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
			closeButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),

			stepLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
			stepLabel.topAnchor.constraint(equalTo: guide.topAnchor, constant: 10),
			titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
			titleLabel.topAnchor.constraint(equalTo: stepLabel.bottomAnchor, constant: 2),
			titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 12),
			textLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
			textLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
			textLabel.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 12),
			textLabel.widthAnchor.constraint(equalToConstant: 600).withPriority(.defaultHigh),

			animationView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
			animationView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
			animationView.topAnchor.constraint(equalTo: textLabel.bottomAnchor, constant: 8),
			animationView.bottomAnchor.constraint(equalTo: nextButton.topAnchor, constant: -8),

			nextButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
			nextButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8),
			nextButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
			nextButton.heightAnchor.constraint(equalToConstant: 40),
			backButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
			backButton.bottomAnchor.constraint(equalTo: nextButton.bottomAnchor),
			backButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),
			backButton.heightAnchor.constraint(equalTo: nextButton.heightAnchor)
		])
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layoutSubviews() {
		super.layoutSubviews()

		// While in portrait, show what it looks like in landscape
		let size = CGSize(width: max(bounds.width, bounds.height), height: min(bounds.width, bounds.height))
		animationView.screenScale = TwoFingerSteeringExerciseView.iconScale(for: size)
		animationView.screenSize = size
	}

	func start() {
		animationView.start()
	}

	func stop() {
		animationView.stop()
	}
}

/// Last page
@MainActor
final class TwoFingerSteeringFinishView: UIView, TwoFingerSteeringTutorialPage {
	init(onBack: @escaping () -> Void, onDone: @escaping () -> Void) {
		super.init(frame: .zero)

		backgroundColor = Colors.primaryBackground

		let imageView = UIImageView(image: UIImage(
			systemName: "checkmark.circle.fill",
			withConfiguration: UIImage.SymbolConfiguration(pointSize: 52)
		))
		imageView.tintColor = Colors.okColor
		imageView.contentMode = .center

		let titleLabel = UILabel()
		titleLabel.font = .boldSystemFont(ofSize: 24)
		titleLabel.textColor = Colors.primaryText
		titleLabel.textAlignment = .center
		titleLabel.text = "You're ready to steer!"

		let isEnabled = MiscellaneousSettings.current.twoFingerSteeringEnabled
		let textLabel = UILabel()
		textLabel.font = .systemFont(ofSize: 15)
		textLabel.textColor = Colors.secondaryText
		textLabel.textAlignment = .center
		textLabel.numberOfLines = 0
		textLabel.text = (isEnabled ? "" : "Turn on 'Two finger steering enabled' under the General tab to start using it.\n\n")
			+ "Is the cursor too close to your thumb, or too far from it, when it is just above? Adjust the distance under the Advanced tab."

		let doneButton = UIButton(configuration: .primaryActionConfig)
		doneButton.setTitle("Done", for: .normal)
		doneButton.addAction(.init { _ in onDone() }, for: .touchUpInside)

		let backButton = UIButton(configuration: .secondaryActionConfig)
		backButton.setTitle("Back", for: .normal)
		backButton.addAction(.init { _ in onBack() }, for: .touchUpInside)

		let buttonStackView = UIStackView(arrangedSubviews: [backButton, doneButton])
		buttonStackView.spacing = 16
		buttonStackView.distribution = .fillEqually

		let stackView = UIStackView(arrangedSubviews: [imageView, titleLabel, textLabel, buttonStackView])
		stackView.translatesAutoresizingMaskIntoConstraints = false
		stackView.axis = .vertical
		stackView.alignment = .center
		stackView.spacing = 14
		addSubview(stackView)

		NSLayoutConstraint.activate([
			stackView.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
			stackView.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
			stackView.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 24),
			stackView.widthAnchor.constraint(equalToConstant: 560).withPriority(.defaultHigh),
			textLabel.widthAnchor.constraint(equalTo: stackView.widthAnchor),
			buttonStackView.heightAnchor.constraint(equalToConstant: 44),
			doneButton.widthAnchor.constraint(equalToConstant: 140)
		])
	}

	required init?(coder: NSCoder) { fatalError() }

	func start() {}
	func stop() {}
}
