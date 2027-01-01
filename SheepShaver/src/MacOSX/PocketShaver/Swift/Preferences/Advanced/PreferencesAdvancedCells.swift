//
//  PreferencesAdvancedCells.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-15.
//

import UIKit

class PreferencesAdvancedRamStepperCell: UITableViewCell {
	private lazy var stepperLabel: UILabel = {
		UILabel.withoutConstraints()
	}()

	private let didChangeStepperValue: ((PreferencesGeneralRamSetting) -> Void)

	private lazy var stepperControl: UIStepper = {
		let stepper = UIStepper.withoutConstraints()
		stepper.isContinuous = false
		stepper.minimumValue = 0
		stepper.maximumValue = Double(PreferencesGeneralRamSetting.allCases.count - 1)
		stepper.addTarget(self, action: #selector(stepperValueChanged), for: .valueChanged)
		return stepper
	}()

	init(
		initialRamSettting: PreferencesGeneralRamSetting,
		didChangeStepperValue: @escaping ((PreferencesGeneralRamSetting) -> Void)
	) {
		self.didChangeStepperValue = didChangeStepperValue

		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		hideSeparator()

		stepperControl.value = Double(initialRamSettting.rawValue)

		contentView.addSubview(stepperControl)
		contentView.addSubview(stepperLabel)

		NSLayoutConstraint.activate([
			stepperControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			stepperControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),

			stepperLabel.centerYAnchor.constraint(equalTo: stepperControl.centerYAnchor),
			stepperLabel.leadingAnchor.constraint(equalTo: stepperControl.trailingAnchor, constant: 16),
			stepperLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
		])

		stepperLabel.text = initialRamSettting.label
	}

	required init?(coder: NSCoder) { fatalError() }

	@objc private func stepperValueChanged() {
		let stepperValue = Int(stepperControl.value)
		let ramSetting = PreferencesGeneralRamSetting(rawValue: stepperValue) ?? .n256
		stepperLabel.text = ramSetting.label
		didChangeStepperValue(ramSetting)
	}
}

class PreferencesAdvancedMacRamStepperCell: UITableViewCell {
	private lazy var stepperLabel: UILabel = {
		UILabel.withoutConstraints()
	}()

	private let didChangeStepperValue: ((PreferencesGeneralRamSetting) -> Void)

	private let maxValue = PreferencesGeneralRamSetting.allCases.count - 1
	private var currentValue: Int

	private lazy var decrementButton = Self.makeStepButton(title: "\u{2212}") // Minus sign
	private lazy var incrementButton = Self.makeStepButton(title: "+")

	private lazy var stepperControl: UIStackView = {
		let stack = UIStackView(arrangedSubviews: [decrementButton, incrementButton])
		stack.translatesAutoresizingMaskIntoConstraints = false
		stack.axis = .horizontal
		stack.spacing = 8
		return stack
	}()

	init(
		initialRamSettting: PreferencesGeneralRamSetting,
		didChangeStepperValue: @escaping ((PreferencesGeneralRamSetting) -> Void)
	) {
		self.didChangeStepperValue = didChangeStepperValue
		self.currentValue = initialRamSettting.rawValue

		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		hideSeparator()

		decrementButton.addTarget(self, action: #selector(decrementValue), for: .touchUpInside)
		incrementButton.addTarget(self, action: #selector(incrementValue), for: .touchUpInside)

		contentView.addSubview(stepperControl)
		contentView.addSubview(stepperLabel)

		NSLayoutConstraint.activate([
			stepperControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			stepperControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),

			stepperLabel.centerYAnchor.constraint(equalTo: stepperControl.centerYAnchor),
			stepperLabel.leadingAnchor.constraint(equalTo: stepperControl.trailingAnchor, constant: 16),
			stepperLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
		])

		stepperLabel.text = initialRamSettting.label
	}

	required init?(coder: NSCoder) { fatalError() }

	private static func makeStepButton(title: String) -> UIButton {
		let button = UIButton(type: .system)
		button.translatesAutoresizingMaskIntoConstraints = false
		button.setTitle(title, for: .normal)
		button.titleLabel?.font = .systemFont(ofSize: 24, weight: .medium)
		button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
		return button
	}

	@objc private func decrementValue() { updateValue(currentValue - 1) }
	@objc private func incrementValue() { updateValue(currentValue + 1) }

	private func updateValue(_ newValue: Int) {
		let clamped = min(max(0, newValue), maxValue)
		guard clamped != currentValue else { return }
		currentValue = clamped
		let ramSetting = PreferencesGeneralRamSetting(rawValue: currentValue) ?? .n256
		stepperLabel.text = ramSetting.label
		didChangeStepperValue(ramSetting)
	}
}

class PreferencesAdvancedMiscellaneousCell: UITableViewCell {
	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.numberOfLines = 0
		label.lineBreakMode = .byWordWrapping
		label.textColor = Colors.primaryText
		return label
	}()

	init(
		title: String
	) {
		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		titleLabel.text = title

		contentView.addSubview(titleLabel)

		NSLayoutConstraint.activate([

			titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16).withPriority(.required - 1)
		])
	}

	required init?(coder: NSCoder) { fatalError() }
}

class PreferencesAdvancedRelativeMouseModeSettingCell: UITableViewCell {
	private lazy var segmentedControl: UISegmentedControl = {
		let segmentedControl = UISegmentedControl.withoutConstraints()
		for (index, tab) in RelativeMouseModeSetting.allCases.enumerated() {
			segmentedControl.insertSegment(withTitle: tab.label, at: index, animated: false)
		}
		segmentedControl.addTarget(self, action: #selector(tabSegmentedControlChanged), for: .valueChanged)
		return segmentedControl
	}()

	private let didChangeSelection: ((RelativeMouseModeSetting) -> Void)

	init(
		initialRelativeMouseModeSetting: RelativeMouseModeSetting,
		didChangeSelection: @escaping ((RelativeMouseModeSetting) -> Void)
	) {
		self.didChangeSelection = didChangeSelection

		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		hideSeparator()

		contentView.addSubview(segmentedControl)

		NSLayoutConstraint.activate([
			segmentedControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			segmentedControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			segmentedControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16).withPriority(.defaultHigh),
			segmentedControl.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
			segmentedControl.widthAnchor.constraint(lessThanOrEqualToConstant: 350)
		])

		segmentedControl.selectedSegmentIndex = RelativeMouseModeSetting.allCases.enumerated().first(where: { initialRelativeMouseModeSetting == $1 })!.0
	}

	required init?(coder: NSCoder) { fatalError() }

	@objc private func tabSegmentedControlChanged() {
		let index = segmentedControl.selectedSegmentIndex
		let setting = RelativeMouseModeSetting.allCases.enumerated().first(where: { index == $0.0 })!.1

		didChangeSelection(setting)
	}
}

class PreferencesAdvancedCDROMSpeedSettingCell: UITableViewCell {
	private lazy var segmentedControl: UISegmentedControl = {
		let segmentedControl = UISegmentedControl.withoutConstraints()
		for (index, setting) in CDROMSpeedSetting.allCases.enumerated() {
			segmentedControl.insertSegment(withTitle: setting.label, at: index, animated: false)
		}
		segmentedControl.addTarget(self, action: #selector(segmentedControlChanged), for: .valueChanged)
		return segmentedControl
	}()

	private let didChangeSelection: ((CDROMSpeedSetting) -> Void)

	init(
		initialCDROMSpeedSetting: CDROMSpeedSetting,
		didChangeSelection: @escaping ((CDROMSpeedSetting) -> Void)
	) {
		self.didChangeSelection = didChangeSelection

		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		hideSeparator()

		contentView.addSubview(segmentedControl)

		NSLayoutConstraint.activate([
			segmentedControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			segmentedControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			segmentedControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16).withPriority(.defaultHigh),
			segmentedControl.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
			segmentedControl.widthAnchor.constraint(lessThanOrEqualToConstant: 350)
		])

		segmentedControl.selectedSegmentIndex = CDROMSpeedSetting.allCases.firstIndex(of: initialCDROMSpeedSetting) ?? 0
	}

	required init?(coder: NSCoder) { fatalError() }

	@objc private func segmentedControlChanged() {
		let index = segmentedControl.selectedSegmentIndex
		guard CDROMSpeedSetting.allCases.indices.contains(index) else { return }

		didChangeSelection(CDROMSpeedSetting.allCases[index])
	}
}

class PreferencesAdvancedBootstrapCell: UITableViewCell {
	private lazy var containerView: UIView = {
		let view = UIView.withoutConstraints()
		view.layer.cornerRadius = 8
		view.backgroundColor = Colors.informationCardBackground
		return view
	}()

	private lazy var titleLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.numberOfLines = 0
		label.font = .systemFont(ofSize: 15)
		label.textColor = Colors.secondaryText
		return label
	}()

	private lazy var selectInstallDiskFileButton: UIButton = {
		let button = UIButton.withoutConstraints()
		button.configuration = .primaryActionConfig
		if UIDevice.deviceType == .mac {
			button.preferredBehavioralStyle = .pad
		}
		button.setTitle("Select install disc or ROM file", for: .normal)
		button.addTarget(self, action: #selector(selectInstallDiskFileButtonPushed), for: .touchUpInside)
		return button
	}()

	private let didTapSelectInstallDiskButton: (() -> Void)

	init(
		bootstrapDescription: String?,
		didTapSelectInstallDiskButton: @escaping (() -> Void)
	) {
		self.didTapSelectInstallDiskButton = didTapSelectInstallDiskButton

		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground

		hideSeparator()

		contentView.addSubview(containerView)
		containerView.addSubview(titleLabel)
		containerView.addSubview(selectInstallDiskFileButton)

		NSLayoutConstraint.activate([
			titleLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
			titleLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 16),
			titleLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),


			selectInstallDiskFileButton.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
			selectInstallDiskFileButton.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 16),
			selectInstallDiskFileButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),
			selectInstallDiskFileButton.heightAnchor.constraint(equalToConstant: 44),
			selectInstallDiskFileButton.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -16),

			containerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
			containerView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			containerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8).withPriority(.required - 1),
			containerView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16).withPriority(.required - 1),
			containerView.widthAnchor.constraint(lessThanOrEqualToConstant: 500),
		])

		configure(with: bootstrapDescription)
	}

	required init?(coder: NSCoder) { fatalError() }

	/// The description is nil if PocketShaver isn't bootstrapped yet
	func configure(with bootstrapDescription: String?) {
		let text: String
		if let bootstrapDescription {
			text = "PocketShaver is bootstrapped with <b>\(bootstrapDescription)</b>. Select a Mac OS install disc file or a ROM file if you want to redo bootstrapping."
		} else {
			text = "PocketShaver is <b>not bootstrapped yet</b>. This happens automatically the first time you boot, as long as a Mac OS install disc is mounted. You can also bootstrap now by selecting a Mac OS install disc file or a ROM file."
		}
		titleLabel.attributedText = text
			.withTagsReplaced(by: .init(boldAppearance: .init(font: .boldSystemFont(ofSize: 14), color: Colors.primaryText)))
	}

	@objc
	private func selectInstallDiskFileButtonPushed() {
		didTapSelectInstallDiskButton()
	}
}

extension PreferencesGeneralRamSetting {
	var label: String {
		switch self {
		case .n1024:
			"1 GB"
		default:
			"\(ramInMB) MB"
		}
	}
}

private extension CDROMSpeedSetting {
	var label: String {
		switch self {
		case .uncapped: return "Uncapped"
		case .x2: return "2x"
		case .x4: return "4x"
		case .x8: return "8x"
		}
	}
}

private extension RelativeMouseModeSetting {
	var label: String {
		switch self {
		case .manual: return "Manual"
		case .automatic: return "Automatic"
		case .alwaysOn: return "Always on"
		}
	}
}
