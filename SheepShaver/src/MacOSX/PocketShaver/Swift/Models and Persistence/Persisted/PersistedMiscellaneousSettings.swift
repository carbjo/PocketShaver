//
//  PersistedMiscellaneousSettings.swift
//  PocketShaver
//

struct PersistedMiscellaneousSettingsV1: PersistedSettings {
	static let version = 1

	let showHints: Bool?
	let iPadMousePassthrough: Bool?
	let gestureHapticFeedback: Bool?
	let mouseHapticFeedback: Bool?
	let keyHapticFeedback: Bool?
	let audioEnabled: Bool?
	let fpsReporting: Bool?
	let networkTransferRateReportingEnabled: Bool?
	let frameRateSetting: String?
	let alwaysLandscapeMode: Bool?
	let twoFingerSteeringSetting: String? // See TwoFingerSteering
	let relativeMouseModeSetting: String?
	let relativeMouseModeClickGestureSetting: String?
	let rightClickSetting: String?
	let keyboardAutoOffsetSetting: String?
	let hoverJustAboveOffsetModifier: Double?
	let gammaRampSetting: String?
	let bootInRelativeMouseMode: Bool?
	let ignoreIllegalInstructions: Bool?
	let altivecEnabled: Bool?
	let ramInMb: Int?
	let jitCompilerEnabled: Bool?
	let clipboardSharing: String?
	let reportClipboardSharingActivity: Bool?
	let keysJoystickHapticFeedback: Bool?
	let keysJoystickDeadZone: Double?
	let skipPreferencesScreenAtLaunch: Bool?
	let enableJitIfSkipPreferencesScreenAtLaunch: Bool?
	let cdromSpeedSetting: String?
	let muteInSilentMode: Bool?
	let gamepadScrollSpeed: Double?
	let gamepadScrollInverted: Bool?

	/// Used to have several "on" variants, which all count as on.
	enum TwoFingerSteering {
		private static let off = "off"
		private static let on = "clickPlusSwipePlusBootInHoverMode"

		static func isEnabled(_ storedValue: String) -> Bool {
			storedValue != off
		}

		static func storedValue(isEnabled: Bool) -> String {
			isEnabled ? on : off
		}
	}
}
