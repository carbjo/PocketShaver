//
//  MiscellaneousSettings.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-17.
//

import NotificationCenter
import UIKit

enum FrameRateSetting: String, CaseIterable {
	case f60hz
	case f75hz
	case f120hz

	var frameRate: Int {
		switch self {
		case .f60hz: return 60
		case .f75hz: return 75
		case .f120hz: return 120
		}
	}
}

enum RelativeMouseModeSetting: String, CaseIterable {
	case manual
	case automatic
	case alwaysOn
}

enum RelativeMouseModeClickGestureSetting: String, CaseIterable {
	case off
	case tap
	case secondFingerClick
}

enum RightClickSetting: String, CaseIterable {
	case control
	case command
}

enum KeyboardAutoOffsetSetting: String, CaseIterable {
	case top // none
	case middle
	case bottom
}

enum GammaRampSetting: String, CaseIterable {
	case linear
	case osDefined
}

enum ClipboardSharingSetting: String, CaseIterable {
	case manual
	case automatic
}

enum CDROMSpeedSetting: String, CaseIterable {
	case uncapped
	case x2
	case x4
	case x8

	/// Sustained read rate in KB/s (1x = 150 KB/s); 0 means no limit.
	var kilobytesPerSecond: Int {
		switch self {
		case .uncapped: return 0
		case .x2: return 300
		case .x4: return 600
		case .x8: return 1200
		}
	}
}

class MiscellaneousSettings {
	private(set) var showHints: Bool
	private(set) var iPadMousePassthrough: Bool
	private(set) var gestureHapticFeedback: Bool
	private(set) var mouseHapticFeedback: Bool
	private(set) var keyHapticFeedback: Bool
	private(set) var audioEnabled: Bool {
		didSet {
			LocalNotification.send(.audioEnabledChanged)
		}
	}
	private(set) var fpsReporting: Bool {
		didSet {
			LocalNotification.send(.performanceCounterSettingChanged)
		}
	}
	private(set) var networkTransferRateReportingEnabled: Bool {
		didSet {
			LocalNotification.send(.performanceCounterSettingChanged)
		}
	}
	private(set) var frameRateSetting: FrameRateSetting
	private(set) var alwaysLandscapeMode: Bool
	private(set) var twoFingerSteeringEnabled: Bool
	private(set) var relativeMouseModeSetting: RelativeMouseModeSetting
	private(set) var relativeMouseModeClickGestureSetting: RelativeMouseModeClickGestureSetting
	private(set) var rightClickSetting: RightClickSetting
	private(set) var keyboardAutoOffsetSetting: KeyboardAutoOffsetSetting
	private(set) var hoverJustAboveOffsetModifier: CGFloat
	private(set) var gammaRampSetting: GammaRampSetting
	private(set) var bootInRelativeMouseMode: Bool
	private(set) var ignoreIllegalInstructions: Bool
	private(set) var altivecEnabled: Bool
	private(set) var ramInMb: Int
	private(set) var jitCompilerEnabled: Bool
	private(set) var clipboardSharing: ClipboardSharingSetting {
		didSet {
			LocalNotification.send(.clipboardSharingSettingChanged)
		}
	}
	private(set) var reportClipboardSharingActivity: Bool
	private(set) var keysJoystickHapticFeedback: Bool
	private(set) var keysJoystickDeadZone: CGFloat
	private(set) var skipPreferencesScreenAtLaunch: Bool
    private(set) var enableJitIfSkipPreferencesScreenAtLaunch: Bool
	private(set) var cdromSpeedSetting: CDROMSpeedSetting
	private(set) var muteInSilentMode: Bool

	private(set) var gamepadScrollSpeed: CGFloat
	private(set) var gamepadScrollInverted: Bool

	var relativeMouseModeSecondFingerClick: Bool {
		relativeMouseModeClickGestureSetting == .secondFingerClick
	}

	/// Mouse input on iPhone. iOS only passes on a mouse there while AssistiveTouch
	/// is on, and then reports its movement but not a dependable pointer position.
	var isIPhoneMouseMode: Bool {
		UIDevice.deviceType == .iPhone && iPadMousePassthrough
	}

	/// The relative mouse mode setting to act on. iPhone mouse mode only works
	/// with relative movement, so it overrides the user's choice.
	var effectiveRelativeMouseModeSetting: RelativeMouseModeSetting {
		isIPhoneMouseMode ? .alwaysOn : relativeMouseModeSetting
	}

	var shouldBootInRelativeMouseMode: Bool {
		if effectiveRelativeMouseModeSetting == .alwaysOn {
			return true
		}

		if UIDevice.deviceType == .mac ||
			(UIDevice.deviceType == .iPad && iPadMousePassthrough),
		   bootInRelativeMouseMode {
			return true
		}
		return false
	}

	private static var shouldDisplayAlwaysLandscapeModeOption: Bool {
		if #available(iOS 16, *) {
			return true
		} else {
			// Solution does not work in iOS 15.x
			return false
		}
	}

	var shouldDisplayAlwaysLandscapeModeOption: Bool {
		Self.shouldDisplayAlwaysLandscapeModeOption
	}

	/// Settings missing from `persisted` get their default value.
	@MainActor
	init(persisted: PersistedMiscellaneousSettingsV1? = nil) {
		#if targetEnvironment(macCatalyst)
		let isMac = true
		#else
		let isMac = false
		#endif

		showHints = persisted?.showHints ?? true
		iPadMousePassthrough = persisted?.iPadMousePassthrough ?? (UIDevice.deviceType == .mac)
		gestureHapticFeedback = persisted?.gestureHapticFeedback ?? true
		mouseHapticFeedback = persisted?.mouseHapticFeedback ?? true
		keyHapticFeedback = persisted?.keyHapticFeedback ?? true
		audioEnabled = persisted?.audioEnabled ?? true
		fpsReporting = persisted?.fpsReporting ?? false
		networkTransferRateReportingEnabled = persisted?.networkTransferRateReportingEnabled ?? false
		frameRateSetting = FrameRateSetting(persisted: persisted?.frameRateSetting) ?? .f120hz
		alwaysLandscapeMode = persisted?.alwaysLandscapeMode ?? Self.shouldDisplayAlwaysLandscapeModeOption
		twoFingerSteeringEnabled = persisted?.twoFingerSteeringSetting
			.map(PersistedMiscellaneousSettingsV1.TwoFingerSteering.isEnabled) ?? false
		relativeMouseModeSetting = RelativeMouseModeSetting(persisted: persisted?.relativeMouseModeSetting) ?? .manual
		relativeMouseModeClickGestureSetting = RelativeMouseModeClickGestureSetting(persisted: persisted?.relativeMouseModeClickGestureSetting) ?? .tap
		rightClickSetting = RightClickSetting(persisted: persisted?.rightClickSetting) ?? .control
		keyboardAutoOffsetSetting = KeyboardAutoOffsetSetting(persisted: persisted?.keyboardAutoOffsetSetting) ?? .middle
		hoverJustAboveOffsetModifier = persisted?.hoverJustAboveOffsetModifier.map { CGFloat($0) } ?? 1
		gammaRampSetting = GammaRampSetting(persisted: persisted?.gammaRampSetting) ?? .linear
		bootInRelativeMouseMode = persisted?.bootInRelativeMouseMode ?? false
		ignoreIllegalInstructions = persisted?.ignoreIllegalInstructions ?? false
		altivecEnabled = persisted?.altivecEnabled ?? true
		ramInMb = persisted?.ramInMb ?? 512
		jitCompilerEnabled = persisted?.jitCompilerEnabled ?? isMac
		clipboardSharing = ClipboardSharingSetting(persisted: persisted?.clipboardSharing) ?? (isMac ? .automatic : .manual)
		reportClipboardSharingActivity = persisted?.reportClipboardSharingActivity ?? !isMac
		keysJoystickHapticFeedback = persisted?.keysJoystickHapticFeedback ?? true
		keysJoystickDeadZone = persisted?.keysJoystickDeadZone.map { CGFloat($0) } ?? 0.25
		skipPreferencesScreenAtLaunch = persisted?.skipPreferencesScreenAtLaunch ?? false
		enableJitIfSkipPreferencesScreenAtLaunch = persisted?.enableJitIfSkipPreferencesScreenAtLaunch ?? false
		cdromSpeedSetting = CDROMSpeedSetting(persisted: persisted?.cdromSpeedSetting) ?? .uncapped
		muteInSilentMode = persisted?.muteInSilentMode ?? false
		gamepadScrollSpeed = persisted?.gamepadScrollSpeed.map { CGFloat($0) } ?? 1
		gamepadScrollInverted = persisted?.gamepadScrollInverted ?? false
	}

	var persisted: PersistedMiscellaneousSettingsV1 {
		.init(
			showHints: showHints,
			iPadMousePassthrough: iPadMousePassthrough,
			gestureHapticFeedback: gestureHapticFeedback,
			mouseHapticFeedback: mouseHapticFeedback,
			keyHapticFeedback: keyHapticFeedback,
			audioEnabled: audioEnabled,
			fpsReporting: fpsReporting,
			networkTransferRateReportingEnabled: networkTransferRateReportingEnabled,
			frameRateSetting: frameRateSetting.rawValue,
			alwaysLandscapeMode: alwaysLandscapeMode,
			twoFingerSteeringSetting: PersistedMiscellaneousSettingsV1.TwoFingerSteering
				.storedValue(isEnabled: twoFingerSteeringEnabled),
			relativeMouseModeSetting: relativeMouseModeSetting.rawValue,
			relativeMouseModeClickGestureSetting: relativeMouseModeClickGestureSetting.rawValue,
			rightClickSetting: rightClickSetting.rawValue,
			keyboardAutoOffsetSetting: keyboardAutoOffsetSetting.rawValue,
			hoverJustAboveOffsetModifier: Double(hoverJustAboveOffsetModifier),
			gammaRampSetting: gammaRampSetting.rawValue,
			bootInRelativeMouseMode: bootInRelativeMouseMode,
			ignoreIllegalInstructions: ignoreIllegalInstructions,
			altivecEnabled: altivecEnabled,
			ramInMb: ramInMb,
			jitCompilerEnabled: jitCompilerEnabled,
			clipboardSharing: clipboardSharing.rawValue,
			reportClipboardSharingActivity: reportClipboardSharingActivity,
			keysJoystickHapticFeedback: keysJoystickHapticFeedback,
			keysJoystickDeadZone: Double(keysJoystickDeadZone),
			skipPreferencesScreenAtLaunch: skipPreferencesScreenAtLaunch,
			enableJitIfSkipPreferencesScreenAtLaunch: enableJitIfSkipPreferencesScreenAtLaunch,
			cdromSpeedSetting: cdromSpeedSetting.rawValue,
			muteInSilentMode: muteInSilentMode,
			gamepadScrollSpeed: Double(gamepadScrollSpeed),
			gamepadScrollInverted: gamepadScrollInverted
		)
	}

	@MainActor
	static var current: MiscellaneousSettings = {
		let settings = MiscellaneousSettings(
			persisted: Storage.shared.load(PersistedMiscellaneousSettingsV1.self, from: .miscellaneous)
		)

		// Macs have no touch input, so mouse passthrough is always on there.
		// The toggle is iPad-only UI, so a stale persisted `false` would leave
		// ADB in touch semantics with no way to fix it from Preferences.
		if UIDevice.deviceType == .mac {
			settings.iPadMousePassthrough = true
		}

		settings.migrateGammaRampDefaultIfNeeded()
		settings.updateCachedResponses()
		return settings
	}()

	/// The `.osDefined` correction lifts midtones (classic-Mac 1.8 -> sRGB 2.2)
	/// and reads as too bright / washed-out at launch on modern displays
	/// One-time migration of the persisted gamma-ramp default from `.osDefined`
	/// to `.linear`. The marker is set unconditionally so a later explicit
	/// `.osDefined` choice is preserved.
	@MainActor
	private func migrateGammaRampDefaultIfNeeded() {
		let marker = "MiscellaneousSettings.gammaRampDefaultLinearMigration.v1"
		let defaults = UserDefaults.standard
		guard !defaults.bool(forKey: marker) else { return }
		defaults.set(true, forKey: marker)

		if gammaRampSetting == .osDefined {
			set(gammaRampSetting: .linear)
		}
	}

	@MainActor
	func saveAsCurrent() {
		Storage.shared.save(persisted, at: .miscellaneous)
	}

	@MainActor
	func updateCachedResponses() {
		MiscellaneousCachedSettings.isIPhoneMouseModeOn = isIPhoneMouseMode
		MiscellaneousCachedSettings.isRelativeMouseTapToClickOn = relativeMouseModeClickGestureSetting == .tap
		MiscellaneousCachedSettings.framesPerSecond = frameRateSetting.frameRate
		MiscellaneousCachedSettings.isMouseHapticFeedbackOn = mouseHapticFeedback
		MiscellaneousCachedSettings.rightClickSetting = rightClickSetting
		MiscellaneousCachedSettings.cdromSpeedKilobytesPerSecond = cdromSpeedSetting.kilobytesPerSecond
		MiscellaneousCachedSettings.muteInSilentMode = muteInSilentMode
	}

	@MainActor
	func set(showHints: Bool) {
		self.showHints = showHints

		saveAsCurrent()
	}

	@MainActor
	func set(iPadMousePassthrough: Bool) {
		self.iPadMousePassthrough = iPadMousePassthrough
		updateCachedResponses()

		LocalNotification.send(.iPadMousePassthroughChanged)

		objc_ADBSetTouchInput(!iPadMousePassthrough)

		saveAsCurrent()
	}

	@MainActor
	func set(gestureHapticFeedback: Bool) {
		self.gestureHapticFeedback = gestureHapticFeedback

		saveAsCurrent()
	}

	@MainActor
	func set(mouseHapticFeedback: Bool) {
		self.mouseHapticFeedback = mouseHapticFeedback

		updateCachedResponses()
		saveAsCurrent()
	}

	@MainActor
	func set(keyHapticFeedback: Bool) {
		self.keyHapticFeedback = keyHapticFeedback

		saveAsCurrent()
	}

	@MainActor
	func set(audioEnabled: Bool) {
		self.audioEnabled = audioEnabled

		saveAsCurrent()
	}

	@MainActor
	func set(muteInSilentMode: Bool) {
		self.muteInSilentMode = muteInSilentMode

		updateCachedResponses()
		saveAsCurrent()
	}

	@MainActor
	func set(fpsCounterEnabled: Bool) {
		self.fpsReporting = fpsCounterEnabled

		saveAsCurrent()
	}

	@MainActor
	func set(networkTransferRateReportingEnabled: Bool) {
		self.networkTransferRateReportingEnabled = networkTransferRateReportingEnabled

		saveAsCurrent()
	}

	@MainActor
	func set(frameRateSetting: FrameRateSetting) {
		self.frameRateSetting = frameRateSetting

		updateCachedResponses()
		saveAsCurrent()
	}

	@MainActor
	func set(alwaysLandscapeMode: Bool) {
		self.alwaysLandscapeMode = alwaysLandscapeMode

		saveAsCurrent()
	}

	@MainActor
	func set(relativeMouseModeSetting: RelativeMouseModeSetting) {
		self.relativeMouseModeSetting = relativeMouseModeSetting
		
		if relativeMouseModeSetting != .manual {
			InformationConsumption.current.reportHasDisplayedFirstRelativeMouseDetectionDialogue()
		}

		saveAsCurrent()
	}

	@MainActor
	func set(relativeMouseModeClickGestureSetting: RelativeMouseModeClickGestureSetting) {
		self.relativeMouseModeClickGestureSetting = relativeMouseModeClickGestureSetting

		updateCachedResponses()
		saveAsCurrent()
	}

	@MainActor
	func set(twoFingerSteeringEnabled: Bool) {
		self.twoFingerSteeringEnabled = twoFingerSteeringEnabled

		LocalNotification.send(.twoFingerSteeringEnabledChanged)

		saveAsCurrent()
	}

	@MainActor
	func set(rightClickSetting: RightClickSetting) {
		self.rightClickSetting = rightClickSetting

		updateCachedResponses()
		saveAsCurrent()
	}

	@MainActor
	func set(keyboardAutoOffsetSetting: KeyboardAutoOffsetSetting) {
		self.keyboardAutoOffsetSetting = keyboardAutoOffsetSetting

		saveAsCurrent()
	}

	@MainActor
	func set(hoverJustAboveOffsetModifier: CGFloat) {
		self.hoverJustAboveOffsetModifier = hoverJustAboveOffsetModifier

		saveAsCurrent()
	}

	@MainActor
	func set(gammaRampSetting: GammaRampSetting) {
		self.gammaRampSetting = gammaRampSetting

		saveAsCurrent()
	}

	@MainActor
	func set(bootInRelativeMouseMode: Bool) {
		self.bootInRelativeMouseMode = bootInRelativeMouseMode

		saveAsCurrent()
	}

	@MainActor
	func set(ignoreIllegalInstructions: Bool) {
		self.ignoreIllegalInstructions = ignoreIllegalInstructions

		saveAsCurrent()
	}

	@MainActor
	func set(altivecEnabled: Bool) {
		self.altivecEnabled = altivecEnabled

		saveAsCurrent()
	}

	@MainActor
	func set(jitCompilerEnabled: Bool) {
		self.jitCompilerEnabled = jitCompilerEnabled

		saveAsCurrent()
	}

	@MainActor
	func set(ramInMb: Int) {
		self.ramInMb = ramInMb

		saveAsCurrent()
	}

	@MainActor
	func set(clipboardSharing: ClipboardSharingSetting) {
		self.clipboardSharing = clipboardSharing

		saveAsCurrent()
	}

	@MainActor
	func set(reportClipboardSharingActivity: Bool) {
		self.reportClipboardSharingActivity = reportClipboardSharingActivity

		saveAsCurrent()
	}

	@MainActor
	func set(keysJoystickHapticFeedback: Bool) {
		self.keysJoystickHapticFeedback = keysJoystickHapticFeedback

		saveAsCurrent()
	}

	@MainActor
	func set(keysJoystickDeadZone: CGFloat) {
		self.keysJoystickDeadZone = keysJoystickDeadZone

		saveAsCurrent()
	}

	@MainActor
	func set(gamepadScrollSpeed: CGFloat) {
		self.gamepadScrollSpeed = gamepadScrollSpeed

		saveAsCurrent()
	}

	@MainActor
	func set(gamepadScrollInverted: Bool) {
		self.gamepadScrollInverted = gamepadScrollInverted

		saveAsCurrent()
	}

	@MainActor
	func set(skipPreferencesScreenAtLaunch: Bool) {
		self.skipPreferencesScreenAtLaunch = skipPreferencesScreenAtLaunch

		saveAsCurrent()
	}

	@MainActor
	func set(enableJitIfSkipPreferencesScreenAtLaunch: Bool) {
		self.enableJitIfSkipPreferencesScreenAtLaunch = enableJitIfSkipPreferencesScreenAtLaunch

		saveAsCurrent()
	}

	@MainActor
	func set(cdromSpeedSetting: CDROMSpeedSetting) {
		self.cdromSpeedSetting = cdromSpeedSetting

		updateCachedResponses()
		saveAsCurrent()
	}
}

class MiscellaneousCachedSettings {
	// Read for every mouse event, also off the main thread.
	nonisolated(unsafe) static var isIPhoneMouseModeOn = false
	nonisolated(unsafe) static var isRelativeMouseTapToClickOn = true
	nonisolated(unsafe) static var framesPerSecond: Int = 75
	nonisolated(unsafe) static var isMouseHapticFeedbackOn = false
	nonisolated(unsafe) static var rightClickSetting: RightClickSetting = .control
	// Read by the emulator thread on every CD-ROM read.
	nonisolated(unsafe) static var cdromSpeedKilobytesPerSecond: Int = 0
	// Read by the audio backend whenever it opens the host device.
	nonisolated(unsafe) static var muteInSilentMode = false
}

@objcMembers
public class MiscellaneousSettingsObjC: NSObject {
	@MainActor
	static func isIPadMousePassthroughOn() -> Bool {
		MiscellaneousSettings.current.iPadMousePassthrough
	}

	static func isIPhoneMouseModeOn() -> Bool {
		MiscellaneousCachedSettings.isIPhoneMouseModeOn
	}

	@MainActor
	static func getFrameRateSetting() -> Int {
		MiscellaneousSettings.current.frameRateSetting.frameRate
	}

	@MainActor
	static func isRelateiveMouseModeSettingAlwaysOn() -> Bool {
		MiscellaneousSettings.current.effectiveRelativeMouseModeSetting == .alwaysOn
	}

	@MainActor
	static func isRelateiveMouseModeSettingAutomatic() -> Bool {
		MiscellaneousSettings.current.effectiveRelativeMouseModeSetting == .automatic
	}

	@MainActor
	static func isAudioEnabled() -> Bool {
		MiscellaneousSettings.current.audioEnabled
	}

	static func isMuteInSilentModeOn() -> Bool {
		MiscellaneousCachedSettings.muteInSilentMode
	}

	static func isRelativeMouseTapToClickOn() -> Bool {
		MiscellaneousCachedSettings.isRelativeMouseTapToClickOn
	}

	static func isMouseHapticFeedbackOn() -> Bool {
		MiscellaneousCachedSettings.isMouseHapticFeedbackOn
	}

	@MainActor
	static func isLinearGammaEnabled() -> Bool {
		MiscellaneousSettings.current.gammaRampSetting == .linear
	}

	@MainActor
	static func shouldBootInRelativeMouseMode() -> Bool {
		MiscellaneousSettings.current.shouldBootInRelativeMouseMode
	}

	@MainActor
	static func isIgnoreIllegalInstructionsEnabled() -> Bool {
		MiscellaneousSettings.current.ignoreIllegalInstructions
	}

	@MainActor
	static func isAltivecEnabled() -> Bool {
		MiscellaneousSettings.current.altivecEnabled
	}

	@MainActor
	static func getRamInMb() -> Int {
		MiscellaneousSettings.current.ramInMb
	}

	@MainActor
	static func isClipboardSharingAutomatic() -> Bool {
		MiscellaneousSettings.current.clipboardSharing == .automatic
	}

	@MainActor
	static func shouldSkipPreferencesScreenAtLaunch() -> Bool {
		MiscellaneousSettings.current.skipPreferencesScreenAtLaunch
	}

	@MainActor
	static func enableJitIfSkipPreferencesScreenAtLaunch() -> Bool {
		MiscellaneousSettings.current.enableJitIfSkipPreferencesScreenAtLaunch
	}

	static func getCDROMSpeedKilobytesPerSecond() -> Int {
		MiscellaneousCachedSettings.cdromSpeedKilobytesPerSecond
	}
}
