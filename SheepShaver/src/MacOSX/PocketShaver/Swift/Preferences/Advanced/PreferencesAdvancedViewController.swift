//
//  PreferencesAdvancedViewController.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-24.
//

import UIKit
import Combine

class PreferencesAdvancedViewController: PreferencesTableViewController {
	enum Section {
		case ramSetting
		case clipboardSharing
		case relateiveMouseMode
		case relateiveMouseModeClickGesture
		case performanceMetrics
		case uiOptions
		case hapticFeedback
		case cpuEmulation
		case cdromSpeed
		case bootstrap
	}

	enum Row: Hashable {
		//ramSetting
		case ramSetting

		//clipboardSharing
		case clipboardSharingOption(ClipboardSharingSetting)
		case clipboardSharingMacToggle
		case clipboardSharingInfo

		//relateiveMouseMode
		case relateiveMouseModeSetting
		case relateiveMouseModeInfo(RelativeMouseModeSetting)
		case relateiveMouseModeBoot
		case relateiveMouseModeBootInfo

		// relateiveMouseModeClickGesture
		case relativeMouseModeClickGestureOption(RelativeMouseModeClickGestureSetting)
		case relativeMouseModeClickGestureSettingInfo

		//performanceMetrics
		case performanceMetricsFpsCounterToggle
		case performanceMetricsNetworkTransferRateToggle

		//uiOptions
		case uiOptionsHoverJustAbove
		case uiOptionsAlwaysBootInLandscapeMode
		case uiOptionsReportIpAddressAssignment
		case uiOptionsReportClipboardSharingActivity
		case uiOptionsKeysJoystickDeadZone
		case uiOptionsGamepadScrollSpeed
		case uiOptionsGamepadScrollInverted
		case uiOptionsShowPreferencesAtLaunch
		case uiOptionsShowPreferencesAtLaunchOffInfo
		case uiOptionsEnableJitIfSkipPreferencesScreenAtLaunch
		case uiOptionsEnableJitIfSkipPreferencesScreenAtLaunchInfo

		// hapticFeedback
		case hapticFeedbackSwipeGesturesToggle
		case hapticFeedbackMouseClicksToggle
		case hapticFeedbackGamepadKeyStrokesToggle
		case hapticFeedbackKeysJoystickToggle

		// cpuEmulation
		case ignoreIllegalInstructions
		case altivec
		case altivecInfo
		case jitCompiler
		case jitCompilerInfo

		// cdromSpeed
		case cdromSpeedSetting
		case cdromSpeedInfo

		//bootstrap
		case bootstrap
	}

	private let model: PreferencesAdvancedModel

	private var anyCancellables = Set<AnyCancellable>()

	private var dataSource: TableViewDiffableDataSource<Section, Row>!

	private let stepFeedbackGenerator = UIImpactFeedbackGenerator(style: .medium)
	private let percentageSliderFeedbackGenerator = UISelectionFeedbackGenerator()

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		model = .init(
			mode: mode,
			changeSubject: changeSubject
		)

		super.init(nibName: nil, bundle: nil)

		view.backgroundColor = Colors.primaryBackground
	}

	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()

		tableView.showsVerticalScrollIndicator = false
		view.translatesAutoresizingMaskIntoConstraints = false

		setupDataSource()
		listenToChanges()
	}

	private func listenToChanges() {
		model.changeSubject.sink{ [weak self] change in
			guard let self else { return }
			switch change {
			case .iPadMouseEnabledChanged:
				reloadData()
			case .didBootstrap:
				updateBootstrapCell()
			default:
				break
			}
		}.store(in: &anyCancellables)
	}

	private func setupDataSource() {
		dataSource = .init(tableView: tableView) { [weak self] tableView, indexPath, itemIdentifier in
			guard let self else { return UITableViewCell() }
			switch itemIdentifier {
			case .ramSetting:
				if UIDevice.deviceType == .mac {
					return PreferencesAdvancedMacRamStepperCell(
						initialRamSettting: model.ramSetting
					) { [weak self] newValue in
						guard let self else { return }
						model.ramSetting = newValue
						stepFeedbackGenerator.impactOccurred()
					}
				} else {
					return PreferencesAdvancedRamStepperCell(
						initialRamSettting: model.ramSetting
					) { [weak self] newValue in
						guard let self else { return }
						model.ramSetting = newValue
						stepFeedbackGenerator.impactOccurred()
					}
				}
			case .clipboardSharingOption(let setting):
				return PreferencesRadioButtonChoiceCell(
					title: setting.label,
					isSelected: setting == model.clipboardSharingSetting
				)
			case .clipboardSharingMacToggle:
				return PreferencesEnabledSettingCell(
					title: "Enable clipboard sharing",
					isOn: model.clipboardSharingSetting == .automatic
				) { [weak self] isOn in
					guard let self else { return }
					model.clipboardSharingSetting = isOn ? .automatic : .manual
					dataSource.reloadItems([.clipboardSharingInfo])
				}
			case .clipboardSharingInfo:
				return PreferencesInformationCell(
					text: model.clipboardSharingSetting.infoString,
					tagConfig: .init(
						images: [
							Assets.arrowRightPageOnClipboard.asSymbolImage(),
							Assets.arrowLeftPageOnClipboard.asSymbolImage(),
						]
					)
				)
			case .relateiveMouseModeSetting:
				return PreferencesAdvancedRelativeMouseModeSettingCell(
					initialRelativeMouseModeSetting: model.relativeMouseModeSetting
				) { [weak self] newFrameRateSetting in
					guard let self else { return }
					model.relativeMouseModeSetting = newFrameRateSetting
					stepFeedbackGenerator.impactOccurred()
					reloadData()
				}
			case .relateiveMouseModeInfo(let relativeMouseModeSetting):
				let duringEmulation = (model.mode == .startup) ? " during emulation" : ""
				var toggleExplanation = ""
				if relativeMouseModeSetting != .alwaysOn {
					switch UIDevice.deviceType {
					case .iPhone:
						toggleExplanation = " Relative mouse mode can be toggled on and off\(duringEmulation) by tapping a <img/> button in a gamepad overlay."
					case .iPad:
						toggleExplanation = " Relative mouse mode can be toggled on and off\(duringEmulation) by tapping a <img/> button in a gamepad overlay. Alternatively by pressing option + F5, if using a hardware keyboard."
					case .mac:
						toggleExplanation = " Relative mouse mode can be toggled on and off\(duringEmulation) by pressing option + F5."
					}
				}
				return PreferencesInformationCell(
					text: "Some games and apps require relative mouse mode to function.\(toggleExplanation) <link>Read more</link>.",
					tagConfig: .init(
						images: [ImageResource.arrowUpAndDownAndArrowLeftAndRight.asSymbolImage()]
					)
				) { [weak self] in
					guard let self else { return }
					let vc = PreferencesRelativeMouseModeOnboardingViewController()
					let navVC = UINavigationController()
					navVC.viewControllers = [vc]

					present(navVC, animated: true)
				}
			case .relateiveMouseModeBoot:
				return PreferencesEnabledSettingCell(
					title: "Boot with relative mouse mode on",
					isOn: model.bootInRelativeMouseMode
				) { [weak self] isOn in
					self?.model.bootInRelativeMouseMode = isOn
				}
			case .relateiveMouseModeBootInfo:
				return PreferencesInformationCell(
					text: "Only has effect when input is set to Mouse."
				)
			case .relativeMouseModeClickGestureOption(let setting):
				return PreferencesRadioButtonChoiceCell(
					title: setting.label,
					isSelected: setting == model.relativeMouseModeClickGestureSetting
				)
			case .relativeMouseModeClickGestureSettingInfo:
				let text: String
				switch model.relativeMouseModeClickGestureSetting {
				case .off:
					text = "Click can only be performed with Gamepad button."
				case .tap:
					text = "A quick tap induces mouse click."
				case .secondFingerClick:
					text = "A second finger control mouse down / up action while the first finger controls the position, as with two finger steering."
				}
				return PreferencesInformationCell(
					text: text
				)
			case .performanceMetricsFpsCounterToggle:
				return PreferencesEnabledSettingCell(
					title: "Show FPS counter",
					isOn: model.fpsReportingEnabled
				) { [weak self] isOn in
					self?.model.fpsReportingEnabled = isOn
				}
			case .performanceMetricsNetworkTransferRateToggle:
				return PreferencesEnabledSettingCell(
					title: "Show network transfer rate",
					isOn: model.networkTransferRateReportingEnabled
				) { [weak self] isOn in
					self?.model.networkTransferRateReportingEnabled = isOn
				}
			case .uiOptionsHoverJustAbove:
				return PreferencesPercentageSliderCell(
					title: "Hover just above offset",
					minimumValue: 0.5,
					maximumValue: 1.5,
					initialOffsetSetting: model.hoverJustAboveOffsetModifier,
					isChangingValue: { [weak self] in
						self?.percentageSliderFeedbackGenerator.selectionChanged()
					}
				) { [weak self] value in
					self?.model.hoverJustAboveOffsetModifier = value
				}
			case .uiOptionsAlwaysBootInLandscapeMode:
				return PreferencesEnabledSettingCell(
					title: "Always boot in landscape mode",
					isOn: model.alwaysLandscapeMode
				) { [weak self] isOn in
					self?.model.alwaysLandscapeMode = isOn
				}
			case .uiOptionsReportIpAddressAssignment:
				return PreferencesEnabledSettingCell(
					title: "Report IP address assignment",
					isOn: model.reportIpAddressAssignment
				) { [weak self] isOn in
					self?.model.reportIpAddressAssignment = isOn
				}
			case .uiOptionsReportClipboardSharingActivity:
				return PreferencesEnabledSettingCell(
					title: "Notify of clipboard sharing events",
					isOn: model.reportClipboardSharingActivity
				) { [weak self] isOn in
					self?.model.reportClipboardSharingActivity = isOn
				}
			case .uiOptionsKeysJoystickDeadZone:
				return PreferencesPercentageSliderCell(
					title: "Joystick (keys) dead zone",
					minimumValue: 0,
					maximumValue: 0.75,
					initialOffsetSetting: model.keysJoystickDeadZone,
					isChangingValue: { [weak self] in
						self?.percentageSliderFeedbackGenerator.selectionChanged()
					}
				) { [weak self] value in
					self?.model.keysJoystickDeadZone = value
				}
			case .uiOptionsGamepadScrollSpeed:
				return PreferencesPercentageSliderCell(
					title: "Scroll trackpad speed",
					minimumValue: 0.5,
					maximumValue: 2,
					initialOffsetSetting: model.gamepadScrollSpeed,
					displayCurve: .custom({ value in
						value * value // quadratic
					}),
					isChangingValue: { [weak self] in
						self?.percentageSliderFeedbackGenerator.selectionChanged()
					}
				) { [weak self] value in
					self?.model.gamepadScrollSpeed = value
				}
			case .uiOptionsGamepadScrollInverted:
				return PreferencesEnabledSettingCell(
					title: "Invert scroll trackpad direction",
					isOn: model.gamepadScrollInverted
				) { [weak self] isOn in
					self?.model.gamepadScrollInverted = isOn
				}
			case .uiOptionsShowPreferencesAtLaunch:
				return PreferencesEnabledSettingCell(
					title: "Show preferences screen at launch",
					isOn: !model.skipPreferencesScreenAtLaunch
				) { [weak self] isOn in
					self?.model.skipPreferencesScreenAtLaunch = !isOn
					self?.reloadData()
				}
			case .uiOptionsShowPreferencesAtLaunchOffInfo:
				return PreferencesCardInformationCell(
					text: "PocketShaver boots immidiately upon launch. If boot is not possible due to the current configuration, preferences will be shown instead."
				)
			case .uiOptionsEnableJitIfSkipPreferencesScreenAtLaunch:
				return PreferencesEnabledSettingCell(
					title: "Always launch with JIT enabled",
					isOn: model.enableJitIfSkipPreferencesScreenAtLaunch
				) { [weak self] isOn in
					self?.model.enableJitIfSkipPreferencesScreenAtLaunch = isOn
					self?.reloadData()
				}
			case .uiOptionsEnableJitIfSkipPreferencesScreenAtLaunchInfo:
				return PreferencesCardInformationCell(
					text: "If PocketShaver is launched without JIT, PocketShaver will try to re-launch itself through StikDebug in order to boot with JIT enabled."
				)
			case .hapticFeedbackSwipeGesturesToggle:
				return PreferencesEnabledSettingCell(
					title: "Two / three finger swipe gestures",
					isOn: model.isGestureHapticFeedbackOn
				) { [weak self] isOn in
					self?.model.isGestureHapticFeedbackOn = isOn
				}
			case .hapticFeedbackMouseClicksToggle:
				return PreferencesEnabledSettingCell(
					title: "Mouse clicks",
					isOn: model.isMouseHapticFeedbackOn
				) { [weak self] isOn in
					self?.model.isMouseHapticFeedbackOn = isOn
				}
			case .hapticFeedbackGamepadKeyStrokesToggle:
				return PreferencesEnabledSettingCell(
					title: "Gamepad key strokes",
					isOn: model.isKeyHapticFeedbackOn
				) { [weak self] isOn in
					self?.model.isKeyHapticFeedbackOn = isOn
				}
			case .hapticFeedbackKeysJoystickToggle:
				return PreferencesEnabledSettingCell(
					title: "Joystick (keys) activity",
					isOn: model.isKeysJoystickHapticFeedbackOn
				) { [weak self] isOn in
					self?.model.isKeysJoystickHapticFeedbackOn = isOn
				}
			case .ignoreIllegalInstructions:
				return PreferencesEnabledSettingCell(
					title: "Ignore illegal CPU instructions",
					isOn: model.ignoreIllegalInstructions
				) { [weak self] isOn in
					self?.model.ignoreIllegalInstructions = isOn
				}
			case .altivec:
				return PreferencesEnabledSettingCell(
					title: "AltiVec",
					isOn: model.altivecEnabled
				) { [weak self] isOn in
					self?.model.altivecEnabled = isOn
				}
			case .altivecInfo:
				return PreferencesInformationCell(
					text: "Experimental. Advertises a G4 processor with AltiVec so vector-aware software can use faster code paths. Toggle this off (reverting to a G3) if you run into conflicts with graphics acceleration."
				)
			case .jitCompiler:
				return PreferencesEnabledSettingCell(
					title: "JIT compiler",
					isOn: model.macJitCompilerEnabled
				) { [weak self] isOn in
					self?.model.macJitCompilerEnabled = isOn
				}
			case .jitCompilerInfo:
				return PreferencesInformationCell(
					text: "Experimental. Translates PowerPC code into native Apple Silicon code as it runs, for a large CPU speedup. Takes effect after the app is fully restarted."
				)
			case .cdromSpeedSetting:
				return PreferencesAdvancedCDROMSpeedSettingCell(
					initialCDROMSpeedSetting: model.cdromSpeedSetting
				) { [weak self] newSetting in
					guard let self else { return }
					model.cdromSpeedSetting = newSetting
					stepFeedbackGenerator.impactOccurred()
				}
			case .cdromSpeedInfo:
				return PreferencesInformationCell(
					text: "Some software relies on CD-ROM data arriving at an expected speed, for example to play video at the right pace. Limiting the speed can also greatly increase loading times."
				)
			case .bootstrap:
				return PreferencesAdvancedBootstrapCell(
					bootstrapDescription: model.bootstrapDescription,
					didTapSelectInstallDiskButton: { [weak self] in
						self?.displayRomPicker()
					}
				)
			}
		}

		dataSource.sectionTitleProvider = { section in
			switch section {
			case .ramSetting:
				return "RAM setting"
			case .clipboardSharing:
				return "Clipboard sharing"
			case .relateiveMouseMode:
				return "Relative mouse mode"
			case .relateiveMouseModeClickGesture:
				return "Relative mouse mode click gesture"
			case .performanceMetrics:
				return "Performance metrics"
			case .uiOptions:
				return "UI options"
			case .hapticFeedback:
				return "Haptic feedback"
			case .cpuEmulation:
				return "CPU emulation"
			case .cdromSpeed:
				return "CD-ROM playback speed"
			case .bootstrap:
				return "Bootstrap"
			}
		}

		dataSource.defaultRowAnimation = .fade
		tableView.dataSource = dataSource

		reloadData()
	}

	private func reloadData() {
		var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()

		snapshot.appendSections([.ramSetting])
		snapshot.appendItems([.ramSetting])


		snapshot.appendSections([.clipboardSharing])
		switch UIDevice.deviceType {
		case .mac:
			snapshot.appendItems([.clipboardSharingMacToggle])
		default:
			snapshot.appendItems([
				.clipboardSharingOption(ClipboardSharingSetting.manual),
				.clipboardSharingOption(ClipboardSharingSetting.automatic)
			])
		}
		snapshot.appendItems([.clipboardSharingInfo])

		// iPhone mouse input always uses relative mouse mode, so there is no choice
		if !MiscellaneousSettings.current.isIPhoneMouseMode {
			snapshot.appendSections([.relateiveMouseMode])
			snapshot.appendItems([
				.relateiveMouseModeSetting,
				.relateiveMouseModeInfo(model.relativeMouseModeSetting)
			])
		}
		if model.relativeMouseModeSetting != .alwaysOn {
			switch UIDevice.deviceType {
			case .iPad:
				guard MiscellaneousSettings.current.iPadMousePassthrough else {
					break
				}
				snapshot.appendItems([
					.relateiveMouseModeBoot,
					.relateiveMouseModeBootInfo
				])
			case .mac:
				snapshot.appendItems([.relateiveMouseModeBoot])
			case .iPhone:
				break
			}
		}

		if !model.isIPadMouseEnabled {
			snapshot.appendSections([.relateiveMouseModeClickGesture])
			snapshot.appendItems(RelativeMouseModeClickGestureSetting.allCases.map({.relativeMouseModeClickGestureOption($0)}))
			snapshot.appendItems([
				.relativeMouseModeClickGestureSettingInfo
			])
		}

		snapshot.appendSections([.performanceMetrics])
		snapshot.appendItems([
			.performanceMetricsFpsCounterToggle,
			.performanceMetricsNetworkTransferRateToggle
		])

		snapshot.appendSections([.uiOptions])
		if UIDevice.deviceType != .mac {
			snapshot.appendItems([.uiOptionsHoverJustAbove])
			if model.shouldDisplayAlwaysLandscapeModeOption {
				snapshot.appendItems([.uiOptionsAlwaysBootInLandscapeMode])
			}
		}
		snapshot.appendItems([.uiOptionsReportIpAddressAssignment])
		snapshot.appendItems([.uiOptionsReportClipboardSharingActivity])
		if UIDevice.deviceType != .mac {
			snapshot.appendItems([
				.uiOptionsKeysJoystickDeadZone,
				.uiOptionsGamepadScrollSpeed,
				.uiOptionsGamepadScrollInverted
			])
		}
		snapshot.appendItems([.uiOptionsShowPreferencesAtLaunch])
		if model.skipPreferencesScreenAtLaunch {
			snapshot.appendItems([
				.uiOptionsShowPreferencesAtLaunchOffInfo
			])

			if UIDevice.deviceType != .mac {
				snapshot.appendItems([.uiOptionsEnableJitIfSkipPreferencesScreenAtLaunch])

				if model.enableJitIfSkipPreferencesScreenAtLaunch {
					snapshot.appendItems([.uiOptionsEnableJitIfSkipPreferencesScreenAtLaunchInfo])
				}
			}
		}

		if model.supportsHaptics {
			snapshot.appendSections([.hapticFeedback])
			snapshot.appendItems([
				.hapticFeedbackSwipeGesturesToggle,
				.hapticFeedbackMouseClicksToggle,
				.hapticFeedbackGamepadKeyStrokesToggle,
				.hapticFeedbackKeysJoystickToggle
			])
		}

		snapshot.appendSections([.cpuEmulation])
		snapshot.appendItems([
			.ignoreIllegalInstructions,
			.altivec,
			.altivecInfo
		])
		if UIDevice.deviceType == .mac {
			snapshot.appendItems([
				.jitCompiler,
				.jitCompilerInfo
			])
		}

		snapshot.appendSections([.cdromSpeed])
		snapshot.appendItems([
			.cdromSpeedSetting,
			.cdromSpeedInfo
		])

		snapshot.appendSections([.bootstrap])
		snapshot.appendItems([
			.bootstrap
		])

		dataSource.apply(snapshot)
	}

	private func displayRomPicker() {
		let pickerVC = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
		pickerVC.delegate = self

		present(pickerVC, animated: true)
	}

	private func displaySuccesfulBoostrapDialogue() {
		let alertVC = UIAlertController(
			title: "Success",
			message: "PocketShaver is now bootstrapped with your file.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func displayNoRomFoundDialogue() {
		let alertVC = UIAlertController(
			title: "File not compatible",
			message: "The provided file is not a compatible Mac OS install disc image or ROM file for bootstrapping PocketShaver. Check 'Bootstrap compatibility list' for guidance.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func displayIncompatibleRomFoundDialogue(_ romType: NewWorldRomVersion) {
		let alertVC = UIAlertController(
			title: "File not compatible",
			message: "The provided file is not compatible for bootstrapping PocketShaver. It is identified as '\(romType.description)'. Check 'Bootstrap compatibility list' for guidance.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func updateBootstrapCell() {
		guard let indexPath = dataSource.indexPath(for: .bootstrap),
			  let cell = tableView.cellForRow(at: indexPath) as? PreferencesAdvancedBootstrapCell else {
			return
		}

		cell.configure(with: model.bootstrapDescription)

		tableView.beginUpdates()
		tableView.endUpdates()
	}

	private func updateClipboardSharingOptionsCells() {
		for setting in ClipboardSharingSetting.allCases {
			guard let indexPath = dataSource.indexPath(for: .clipboardSharingOption(setting)),
				  let cell = tableView.cellForRow(at: indexPath) as? PreferencesRadioButtonChoiceCell else {
				continue
			}

			cell.configure(isSelected: setting == model.clipboardSharingSetting)
		}

		dataSource.reloadItems([.clipboardSharingInfo])
	}

	private func updateRelativeMouseModeClickGestureOptionsCells() {
		for setting in RelativeMouseModeClickGestureSetting.allCases {
			guard let indexPath = dataSource.indexPath(for: .relativeMouseModeClickGestureOption(setting)),
				  let cell = tableView.cellForRow(at: indexPath) as? PreferencesRadioButtonChoiceCell else {
				continue
			}

			cell.configure(isSelected: setting == model.relativeMouseModeClickGestureSetting)
		}

		dataSource.reloadItems([.relativeMouseModeClickGestureSettingInfo])
	}
}

extension PreferencesAdvancedViewController { // UITableViewDataSource, UITableViewDelegate

	override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
		let sectionType = dataSource.sectionIdentifier(for: indexPath.section)
		let itemIdentifier = dataSource.itemIdentifier(for: indexPath)

		switch (sectionType, itemIdentifier) {
		case (.relateiveMouseModeClickGesture, .relativeMouseModeClickGestureOption),
			(.clipboardSharing, .clipboardSharingOption):
			return true
		default:
			return false
		}
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		let sectionType = dataSource.sectionIdentifier(for: indexPath.section)
		let itemIdentifier = dataSource.itemIdentifier(for: indexPath)

		switch (sectionType, itemIdentifier) {
		case (.clipboardSharing, .clipboardSharingOption(let setting)):
			model.clipboardSharingSetting = setting
			updateClipboardSharingOptionsCells()
		case (.relateiveMouseModeClickGesture, .relativeMouseModeClickGestureOption(let setting)):
			model.relativeMouseModeClickGestureSetting = setting
			updateRelativeMouseModeClickGestureOptionsCells()
		default:
			fatalError()
		}
	}
}

extension PreferencesAdvancedViewController: UIDocumentPickerDelegate {
	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else {
			return
		}

		Task { [weak self, model] in
			guard let self else { return }
			let validationResult = await model.didSelectMacOsInstallDiskCandidate(url: url)
			switch validationResult {
			case .success:
				displaySuccesfulBoostrapDialogue()
			case .incompatibleRom(let newWorldRomVersion):
				displayIncompatibleRomFoundDialogue(newWorldRomVersion)
			case .invalidFile:
				displayNoRomFoundDialogue()
			case .error(let error):
				let errorVC = UIAlertController.withError(error)
				present(errorVC, animated: true)
			}
		}
	}
}

private extension RelativeMouseModeClickGestureSetting {
	var label: String {
		switch self {
		case .off: "Off"
		case .tap: "Tap"
		case .secondFingerClick: "Second finger click (recommended)"
		}
	}
}

private extension ClipboardSharingSetting {
	var label: String {
		switch self {
		case .manual: "Manual"
		case .automatic: "Automatic sharing"
		}
	}

	var infoString: String {
		let osLabel = UIDevice.deviceType.osLabel
		switch self {
		case .manual:
			if UIDevice.deviceType == .mac {
				return "Clipboard content will not be shared."
			} else {
				return "Clipboard content is copied between Classic Mac OS and \(osLabel) by pressing <img/> and <img/> buttons, located above software keyboard. Also available as gamepad overlay buttons."
			}
		case .automatic:
			return "Clipboard content is automatically copied between Classic Mac OS and \(osLabel) after each copy action, in either OS."
		}
	}
}
