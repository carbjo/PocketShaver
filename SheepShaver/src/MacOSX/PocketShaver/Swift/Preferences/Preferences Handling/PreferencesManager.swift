//
//  PreferencesManager.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-30.
//

import Foundation
import UIKit

@MainActor
class PreferencesManager {

	public static let shared = PreferencesManager()

	func writePreferences() {
		writeDiskPrefs()

		objc_addString("seriala", "/dev/null")
		objc_addString("serialb", "/dev/null")
		objc_addString("ether", "slirp")

		// Take the boot resolution from MonitorResolutionManager, which also fills
		// VModes[], so "screen" always matches a registered mode. The live UIScreen
		// size diverges when launch and device orientation differ.
		let bootResolution = MonitorResolutionManager.shared.bootScreenResolution
		let screenString = "dga/\(bootResolution.width)/\(bootResolution.height)"
		objc_replaceString("screen", screenString)

		objc_replaceString("sdlrender", "metal")
		objc_replaceString("extfs", FileManager.documentUrl.path)

		// PowerPC JIT (ignored on hosts built without the compiler)
		if UIDevice.deviceType == .mac {
			objc_replaceBool("jit", MiscellaneousSettings.current.jitCompilerEnabled)
		} else {
			objc_replaceBool("jit", objc_isDebugConfiguration())
		}

		objc_savePrefs()
	}

	private func writeDiskPrefs() {
		let diskArray = DiskManager.shared.diskArray

		// Clear the prefs and rewrite them. If there is but one real disk and no remaining prefs disks, we should just
		// set the one as the prefs disk without bothering the user.
		while objc_findString("disk") != nil {
			objc_removeItem("disk")
		}
		while objc_findString("cdrom") != nil {
			objc_removeItem("cdrom")
		}

		for disk in diskArray {
			guard disk.isEnabled else {
				continue
			}

			let filePath = DiskManager.filePath(forFilename: disk.filename)
			let name = disk.type == .cd ? "cdrom" : "disk"
			objc_addString(name, filePath)
		}

		// The share folder goes in as a CD path; the emulator sees it is a folder and builds the disc
		if DiskManager.shared.isShareFolderEnabled {
			objc_addString("cdrom", DiskManager.shareFolderPath)
		}
		objc_replaceString("foldercdname", DiskManager.shareFolderVolumeName)

		// Ensure that /dev/poll/cdrom is present exactly once.
		var hasPollCdRom = false
		var index = 0
		while let diskString = objc_findStringWithIndex("cdrom", Int32(index)) {
			if diskString == "/dev/poll/cdrom" {
				hasPollCdRom = true
				break
			}

			index += 1
		}
		if !hasPollCdRom {
			objc_addString("cdrom", "/dev/poll/cdrom")
		}
	}
}
