//
//  MiscellaneousSettings.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-17.
//

import NotificationCenter
import UIKit

enum FrameRateSetting: String, Codable, CaseIterable {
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

enum TwoFingerSteeringSetting: String, Codable, CaseIterable, Hashable {
	case off
	case click
	case clickPlusSwipe
	case clickPlusSwipePlusBootInHoverMode
}

enum RelativeMouseModeSetting: String, Codable, CaseIterable {
	case manual
	case automatic
	case alwaysOn
}

enum RelativeMouseModeClickGestureSetting: String, Codable, CaseIterable {
	case off
	case tap
	case secondFingerClick
}

enum RightClickSetting: String, Codable, CaseIterable {
	case control
	case command
}

enum KeyboardAutoOffsetSetting: String, Codable, CaseIterable {
	case top // none
	case middle
	case bottom
}

enum GammaRampSetting: String, Codable, CaseIterable {
	case linear
	case osDefined
}

enum ClipboardSharingSetting: String, Codable, CaseIterable {
	case manual
	case automatic
}

enum CDROMSpeedSetting: String, Codable, CaseIterable {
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

class MiscellaneousSettings: Codable {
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
	private(set) var twoFingerSteeringSetting: TwoFingerSteeringSetting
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

	var secondFingerClick: Bool {
		twoFingerSteeringSetting != .off
	}

	var secondFingerSwipe: Bool {
		twoFingerSteeringSetting == .clickPlusSwipe ||
		twoFingerSteeringSetting == .clickPlusSwipePlusBootInHoverMode
	}

	var shouldBootInHoverMode: Bool {
		twoFingerSteeringSetting == .clickPlusSwipePlusBootInHoverMode
	}

	var relativeMouseModeSecondFingerClick: Bool {
		relativeMouseModeClickGestureSetting == .secondFingerClick
	}

	var shouldBootInRelativeMouseMode: Bool {
		if relativeMouseModeSetting == .alwaysOn {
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

	@MainActor
	init() {
		showHints = true
		iPadMousePassthrough = UIDevice.deviceType == .mac
		gestureHapticFeedback = true
		mouseHapticFeedback = true
		keyHapticFeedback = true
		audioEnabled = true
		fpsReporting = false
		networkTransferRateReportingEnabled = false
		frameRateSetting = .f120hz
		alwaysLandscapeMode = Self.shouldDisplayAlwaysLandscapeModeOption
		twoFingerSteeringSetting = .off
		relativeMouseModeSetting = .manual
		relativeMouseModeClickGestureSetting = .tap
		rightClickSetting = .control
		keyboardAutoOffsetSetting = .middle
		hoverJustAboveOffsetModifier = 1
		gammaRampSetting = .linear
		bootInRelativeMouseMode = false
		ignoreIllegalInstructions = false
		altivecEnabled = true
		ramInMb = 512
		#if targetEnvironment(macCatalyst)
		jitCompilerEnabled = true
		clipboardSharing = .automatic
		reportClipboardSharingActivity = false
		#else
		jitCompilerEnabled = false
		clipboardSharing = .manual
		reportClipboardSharingActivity = true
		#endif
		keysJoystickHapticFeedback = true
		keysJoystickDeadZone = 0.25
		skipPreferencesScreenAtLaunch = false
        enableJitIfSkipPreferencesScreenAtLaunch = false
		cdromSpeedSetting = .uncapped
		muteInSilentMode = false
		gamepadScrollSpeed = 1
		gamepadScrollInverted = false
	}

	@MainActor
	static var current: MiscellaneousSettings = {
		let settings: MiscellaneousSettings
		if let data = Storage.shared.load(from: .miscellaneous),
		   let decoded = try? JSONDecoder().decode(MiscellaneousSettings.self, from: data) {
			settings = decoded
		} else {
			settings = MiscellaneousSettings()
		}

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
		do {
			let data = try JSONEncoder().encode(self)
			Storage.shared.save(data, at: .miscellaneous)
		} catch {}
	}

	@MainActor
	func updateCachedResponses() {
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
	func set(twoFingerSteeringSetting: TwoFingerSteeringSetting) {
		self.twoFingerSteeringSetting = twoFingerSteeringSetting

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

	@MainActor
	static func getFrameRateSetting() -> Int {
		MiscellaneousSettings.current.frameRateSetting.frameRate
	}

	@MainActor
	static func isRelateiveMouseModeSettingAlwaysOn() -> Bool {
		MiscellaneousSettings.current.relativeMouseModeSetting == .alwaysOn
	}

	@MainActor
	static func isRelateiveMouseModeSettingAutomatic() -> Bool {
		MiscellaneousSettings.current.relativeMouseModeSetting == .automatic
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
