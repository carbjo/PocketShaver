//
//  PreferencesGraphicsModel.swift
//  (C) 2026 Sierra Burkhart (sierra760)
//

import UIKit
import Combine

enum RenderingFilterMode: String, Codable, CaseIterable {
	case bilinear
	case nearestNeighbor
	case sharpBilinear
	case xbr
}

enum CatalystDisplayMode: String, Codable, CaseIterable {
	case windowed
	case fullScreen
}

class PreferencesGraphicsModel {

	struct FrameRateState: Hashable {
		let setting: FrameRateSetting
		let hasChanged: Bool
	}

	struct MonitorResolutionsState: Hashable {
		let enabledResolutions: [MonitorResolutionOption]
		let willBootFromCD: Bool
	}

	private let changeSubject: PassthroughSubject<PreferencesChange, Never>

	let mode: PreferencesLaunchMode

	// MARK: - Monitor Resolutions

	@MainActor
	var monitorResolutionsState: MonitorResolutionsState {
		return .init(
			enabledResolutions: MonitorResolutionManager.shared.enabledResolutions,
			willBootFromCD: DiskManager.shared.willBootFromCD
		)
	}

	// MARK: - Frame Rate Setting

	@MainActor
	private let originalFrameRateSetting = MiscellaneousSettings.current.frameRateSetting

	@MainActor
	var frameRateSetting: FrameRateSetting {
		get {
			MiscellaneousSettings.current.frameRateSetting
		}
		set {
			MiscellaneousSettings.current.set(frameRateSetting: newValue)

			if mode == .startup {
				cpp_updateFrameRateHz()
			}

			changeSubject.send(.frameRateSettingChanged)
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	@MainActor
	var frameRateState: FrameRateState {
		.init(
			setting: frameRateSetting,
			hasChanged: frameRateSetting != originalFrameRateSetting
		)
	}

	// MARK: - Gamma Ramp Setting

	@MainActor
	var gammaRampSetting: GammaRampSetting {
		get {
			MiscellaneousSettings.current.gammaRampSetting
		}
		set {
			MiscellaneousSettings.current.set(gammaRampSetting: newValue)
		}
	}

	// MARK: - Graphics Acceleration

	var nqdAccelEnabled: Bool {
		get {
			objc_findBool("nqdaccel")
		}
		set {
			objc_replaceBool("nqdaccel", newValue)
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	var raveAccelEnabled: Bool {
		get {
			objc_findBool("raveaccel")
		}
		set {
			objc_replaceBool("raveaccel", newValue)
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	var glAccelEnabled: Bool {
		get {
			objc_findBool("glaccel")
		}
		set {
			objc_replaceBool("glaccel", newValue)
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	var dspAccelEnabled: Bool {
		get {
			objc_findBool("dspaccel")
		}
		set {
			objc_replaceBool("dspaccel", newValue)
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	@MainActor
	var shouldShowDspAccelWarning: Bool {
		guard UIDevice.deviceType != .mac,
			  !MiscellaneousSettings.current.iPadMousePassthrough else {
			return false // Only affects touch input
		}

		return dspAccelEnabled
	}

	// MARK: - Rendering Filter Mode

	var renderingFilterMode: RenderingFilterMode {
		get {
			if objc_findBool("scale_xbr") {
				return .xbr
			}
			if objc_findBool("scale_sharp") {
				return .sharpBilinear
			}
			let useNearest = objc_findBool("scale_nearest")
			return useNearest ? .nearestNeighbor : .bilinear
		}
		set {
			objc_replaceBool("scale_nearest", newValue == .nearestNeighbor)
			objc_replaceBool("scale_xbr", newValue == .xbr)
			objc_replaceBool("scale_sharp", newValue == .sharpBilinear)

			if mode == .duringEmulation {
				objc_apply_rendering_filter()
			}
		}
	}

	// MARK: - Display Mode (Mac Catalyst)

	// Backed by the `catalystfullscreen` pref. Persisted immediately so launch
	// honors it, and applied to the live window during emulation.
	var displayMode: CatalystDisplayMode {
		get {
			objc_findBool("catalystfullscreen") ? .fullScreen : .windowed
		}
		set {
			let wantFullscreen = newValue == .fullScreen
			objc_replaceBool("catalystfullscreen", wantFullscreen)
			objc_savePrefs()
			#if targetEnvironment(macCatalyst)
			if mode == .duringEmulation {
				objc_set_catalyst_fullscreen(wantFullscreen)
			}
			#endif
		}
	}

	// MARK: - Initialization

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		self.mode = mode
		self.changeSubject = changeSubject
	}
}
