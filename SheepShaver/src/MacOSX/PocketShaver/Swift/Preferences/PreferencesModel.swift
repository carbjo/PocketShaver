//
//  Untitled.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-02.
//

import Combine
import NotificationCenter
import UIKit
import UserNotifications

enum PreferencesError: Error {
	case romFileMissing
	case noMountedDiskFiles
}

enum PreferencesChange {
	case changeRequiringRestartBeforeBootMade
	case changeRequiringRestartAfterBootMade
	case alwaysLandscapeModeOptionToggled
	case selectedResolutionsChanged
	case frameRateSettingChanged
	case iPadMouseEnabledChanged
	case gamepadLayoutsDidUpdate
	case quitAndRelaunchFromStikDebugRequested
	case didBootstrap
}

class PreferencesModel {

	let mode: PreferencesLaunchMode

	let changeSubject = PassthroughSubject<PreferencesChange, Never>()

	var needsRestart = false

	init(
		mode: PreferencesLaunchMode
	) {
		self.mode = mode

		Task { @MainActor in
			_ = MonitorResolutionManager.shared
			NetworkSettings.initIfNeeded()
			objc_update_sdl_ipad_mouse_setting(MiscellaneousSettings.current.iPadMousePassthrough)
			UNUserNotificationCenter.current().removeAllDeliveredNotifications()
			// No on-screen gamepad on Mac, so skip the costly thumbnail preload.
			if UIDevice.deviceType != .mac {
				GamepadThumbnailCache.shared.preloadImages()
			}
		}
	}

	@MainActor
	func validate() throws {
		let hasMountedDiskFiles = !DiskManager.shared.diskArray.filter({ $0.isEnabled }).isEmpty
		guard hasMountedDiskFiles else {
			throw PreferencesError.noMountedDiskFiles
		}

		guard RomManager.shared.hasRomFile else {
			throw PreferencesError.romFileMissing
		}
	}

	/// Extracts the ROM needed for booting from the mounted disks
	@MainActor
	func bootstrapFromMountedDisks() async -> RomValidationResult {
		let result = await RomManager.shared.bootstrap(fromDiskUrls: DiskManager.shared.romCandidateDiskUrls)
		if case .success = result {
			changeSubject.send(.didBootstrap)
		}
		return result
	}
}
