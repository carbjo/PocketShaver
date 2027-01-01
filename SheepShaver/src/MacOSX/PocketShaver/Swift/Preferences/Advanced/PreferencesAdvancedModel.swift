//
//  PreferencesAdvancedModel.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-15.
//

import Foundation
import Combine
import CoreHaptics

class PreferencesAdvancedModel {
	let changeSubject: PassthroughSubject<PreferencesChange, Never>

	let mode: PreferencesLaunchMode

	@MainActor
	private var miscSettings: MiscellaneousSettings {
		.current
	}

	@MainActor
	var ramSetting: PreferencesGeneralRamSetting {
		get {
			PreferencesGeneralRamSetting.current
		}
		set {
			PreferencesGeneralRamSetting.current = newValue

			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	@MainActor
	var clipboardSharingSetting: ClipboardSharingSetting {
		get {
			miscSettings.clipboardSharing
		}
		set {
			miscSettings.set(clipboardSharing: newValue)
		}
	}

	@MainActor
	var reportClipboardSharingActivity: Bool {
		get {
			miscSettings.reportClipboardSharingActivity
		}
		set {
			miscSettings.set(reportClipboardSharingActivity: newValue)
		}
	}

	@MainActor
	var skipPreferencesScreenAtLaunch: Bool {
		get {
			miscSettings.skipPreferencesScreenAtLaunch
		}
		set {
			miscSettings.set(skipPreferencesScreenAtLaunch: newValue)
		}
	}

	@MainActor
	var enableJitIfSkipPreferencesScreenAtLaunch: Bool {
		get {
			miscSettings.enableJitIfSkipPreferencesScreenAtLaunch
		}
		set {
			miscSettings.set(enableJitIfSkipPreferencesScreenAtLaunch: newValue)
		}
	}

	@MainActor
	var keysJoystickDeadZone: CGFloat {
		get {
			miscSettings.keysJoystickDeadZone
		}
		set {
			miscSettings.set(keysJoystickDeadZone: newValue)
		}
	}

	@MainActor
	var gamepadScrollSpeed: CGFloat {
		get {
			miscSettings.gamepadScrollSpeed
		}
		set {
			miscSettings.set(gamepadScrollSpeed: newValue)
		}
	}

	@MainActor
	var gamepadScrollInverted: Bool {
		get {
			miscSettings.gamepadScrollInverted
		}
		set {
			miscSettings.set(gamepadScrollInverted: newValue)
		}
	}

	@MainActor
	var fpsReportingEnabled: Bool {
		get {
			miscSettings.fpsReporting
		}
		set {
			miscSettings.set(fpsCounterEnabled: newValue)
		}
	}

	@MainActor
	var networkTransferRateReportingEnabled: Bool {
		get {
			miscSettings.networkTransferRateReportingEnabled
		}
		set {
			miscSettings.set(networkTransferRateReportingEnabled: newValue)
		}
	}

	@MainActor
	var alwaysLandscapeMode: Bool {
		get {
			miscSettings.alwaysLandscapeMode
		}
		set {
			miscSettings.set(alwaysLandscapeMode: newValue)

			changeSubject.send(.alwaysLandscapeModeOptionToggled)
		}
	}

	@MainActor
	var hoverJustAboveOffsetModifier: CGFloat {
		get {
			miscSettings.hoverJustAboveOffsetModifier
		}
		set {
			miscSettings.set(hoverJustAboveOffsetModifier: newValue)
		}
	}

	@MainActor
	var shouldDisplayAlwaysLandscapeModeOption: Bool {
		miscSettings.shouldDisplayAlwaysLandscapeModeOption
	}

	@MainActor
	var reportIpAddressAssignment: Bool {
		get {
			NetworkSettings.current.reportIpAddressAssignment
		}
		set {
			NetworkSettings.current.set(reportIpAddressAssignment: newValue)
		}
	}

	@MainActor
	var relativeMouseModeSetting: RelativeMouseModeSetting {
		get {
			miscSettings.relativeMouseModeSetting
		}
		set {
			miscSettings.set(relativeMouseModeSetting: newValue)

			switch newValue {
			case .automatic:
				cpp_setRelativeMouseModeAutomatic();
			case .alwaysOn:
				cpp_setRelativeMouseMode(true);
			default: break
			}

			LocalNotification.send(.relativeMouseModeSettingChanged)
		}
	}

	@MainActor
	var isIPadMouseEnabled: Bool {
		miscSettings.iPadMousePassthrough
	}

	@MainActor
	var bootInRelativeMouseMode: Bool {
		get {
			miscSettings.bootInRelativeMouseMode
		}
		set {
			miscSettings.set(bootInRelativeMouseMode: newValue)
		}
	}

	@MainActor
	var relativeMouseModeClickGestureSetting: RelativeMouseModeClickGestureSetting {
		get {
			miscSettings.relativeMouseModeClickGestureSetting
		}
		set {
			miscSettings.set(relativeMouseModeClickGestureSetting: newValue)
		}
	}

	/// What PocketShaver is bootstrapped with. Is nil if it isn't bootstrapped yet.
	@MainActor
	var bootstrapDescription: String? {
		guard RomManager.shared.hasRomFile else {
			return nil
		}
		return RomManager.shared.currentRomFileVersion?.description ?? RomManager.shared.currentOldWorldRom?.description ?? "Unknown Mac OS version"
	}

	lazy var supportsHaptics: Bool = {
		CHHapticEngine.capabilitiesForHardware().supportsHaptics
	}()

	@MainActor
	var isGestureHapticFeedbackOn: Bool {
		get {
			miscSettings.gestureHapticFeedback
		}
		set {
			miscSettings.set(gestureHapticFeedback: newValue)
		}
	}

	@MainActor
	var isMouseHapticFeedbackOn: Bool {
		get {
			miscSettings.mouseHapticFeedback
		}
		set {
			miscSettings.set(mouseHapticFeedback: newValue)
		}
	}

	@MainActor
	var isKeyHapticFeedbackOn: Bool {
		get {
			miscSettings.keyHapticFeedback
		}
		set {
			miscSettings.set(keyHapticFeedback: newValue)
		}
	}

	@MainActor
	var isKeysJoystickHapticFeedbackOn: Bool {
		get {
			miscSettings.keysJoystickHapticFeedback
		}
		set {
			miscSettings.set(keysJoystickHapticFeedback: newValue)
		}
	}

	@MainActor
	var ignoreIllegalInstructions: Bool {
		get {
			miscSettings.ignoreIllegalInstructions
		}
		set {
			miscSettings.set(ignoreIllegalInstructions: newValue)
		}
	}

	@MainActor
	var altivecEnabled: Bool {
		get {
			miscSettings.altivecEnabled
		}
		set {
			miscSettings.set(altivecEnabled: newValue)

			// Read once at emulator init (PVR setup in init_emul_ppc), so only
			// a mid-emulation change needs a restart.
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	@MainActor
	var macJitCompilerEnabled: Bool {
		get {
			miscSettings.jitCompilerEnabled
		}
		set {
			miscSettings.set(jitCompilerEnabled: newValue)

			// Read once when the emulated CPU is created, so only a
			// mid-emulation change needs a restart.
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	@MainActor
	var cdromSpeedSetting: CDROMSpeedSetting {
		get {
			miscSettings.cdromSpeedSetting
		}
		set {
			miscSettings.set(cdromSpeedSetting: newValue)
		}
	}

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		self.mode = mode
		self.changeSubject = changeSubject
	}

	@MainActor
	func didSelectMacOsInstallDiskCandidate(url: URL) async -> RomValidationResult {
		let result = await RomManager.shared.didSelectMacOsInstallDiskCandidate(url: url)
		changeSubject.send(.changeRequiringRestartAfterBootMade)
		if case .success = result {
			changeSubject.send(.didBootstrap)
		}
		return result
	}
}

extension PreferencesGeneralRamSetting {

	@MainActor
	static var current: Self {
		get {
			return .init(ramInMB: MiscellaneousSettings.current.ramInMb)
		}
		set {
			MiscellaneousSettings.current.set(ramInMb: newValue.ramInMB)
		}
	}

	var ramInMB: Int {
		switch self {
		case .n32: 32
		case .n64: 64
		case .n128: 128
		case .n256: 256
		case .n512: 512
		case .n1024: 1024
		}
	}

	init(ramInMB: Int) {
		if ramInMB >= Self.n1024.ramInMB {
			self = .n1024
		} else if ramInMB >= Self.n512.ramInMB {
			self = .n512
		} else if ramInMB >= Self.n256.ramInMB {
			self = .n256
		} else if ramInMB >= Self.n128.ramInMB {
			self = .n128
		} else if ramInMB >= Self.n64.ramInMB {
			self = .n64
		} else {
			self = .n32
		}
	}
}
