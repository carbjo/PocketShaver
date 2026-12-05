//
//  PreferencesGeneralModel.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-24.
//

import UIKit
import Combine

enum PreferencesGeneralError: Error {
	case fileWithFilenameAleadyExists
	case fileCreationFailedOtherError
	case fileCreationInvalidSize
	case fileImportWrongSuffix
	case fileResizeFailed
}

enum PreferencesGeneralRamSetting: Int, CaseIterable {
	case n32
	case n64
	case n128
	case n256
	case n512
	case n1024
	// Mac OS X guest only; the classic core caps RAM at 1 GB.
	case n2048
}

class PreferencesGeneralModel {
	struct DiskSelectionChangeResult {
		let prevIndex: Int
		let newIndex: Int
		let willBootFromCDChanged: Bool
	}

	struct DiskEntry: Hashable {
		let index: Int
		let filename: String
		let type: DiskType
	}

	// MARK: - Variables

	let mode: PreferencesLaunchMode

	let changeSubject: PassthroughSubject<PreferencesChange, Never>
	private var anyCancellables = Set<AnyCancellable>()

	var isDisplayingRomFileMissingError = false
	var isDisplayingNoDiskFilesError = false

	@MainActor
	var hasDismissedSetupInstructions: Bool {
		InformationConsumption.current.hasDismissedSetupInstructions
	}

#if !POCKETSHAVERX
	@MainActor
	var shouldDisplayBootstrapSection = !RomManager.shared.hasRomFile
#endif

	// MARK: - Computed properties

	@MainActor
	private var miscSettings: MiscellaneousSettings {
		.current
	}

	@MainActor
	var hasDskFile: Bool {
		DiskManager.shared.diskArray.contains(where: { $0.filename.pathExtension == "dsk" })
	}

	@MainActor
	var numberOfDisks: Int {
		DiskManager.shared.diskArray.count
	}

	var supportedFileExtensions: [String] {
		DiskManager.supportedFileExtensions
	}

	@MainActor
	var isIPadMouseEnabled: Bool {
		get {
			miscSettings.iPadMousePassthrough
		}
		set {
			miscSettings.set(iPadMousePassthrough: newValue)
			objc_update_sdl_ipad_mouse_setting(newValue)

			changeSubject.send(.iPadMouseEnabledChanged)
		}
	}

	@MainActor
	var gamepadConfigs: [GamepadConfig] {
		GamepadManager.shared.allConfigs
	}

	@MainActor
	var twoFingerSteeringSetting: TwoFingerSteeringSetting {
		get {
			miscSettings.twoFingerSteeringSetting
		}
		set {
			if twoFingerSteeringSetting == .off,
			   newValue != .off {
				miscSettings.set(relativeMouseModeClickGestureSetting: .secondFingerClick)
			} else if twoFingerSteeringSetting != .off,
					  newValue == .off,
					  miscSettings.relativeMouseModeClickGestureSetting == .secondFingerClick {
				miscSettings.set(relativeMouseModeClickGestureSetting: .tap)
			}

			miscSettings.set(twoFingerSteeringSetting: newValue)
		}
	}

	@MainActor
	var rightClickSetting: RightClickSetting {
		get {
			miscSettings.rightClickSetting
		}
		set {
			miscSettings.set(rightClickSetting: newValue)
		}
	}

	@MainActor
	var keyboardAutoOffsetSetting: KeyboardAutoOffsetSetting {
		get {
			miscSettings.keyboardAutoOffsetSetting
		}
		set {
			miscSettings.set(keyboardAutoOffsetSetting: newValue)
		}
	}

	@MainActor
	var audioEnabled: Bool {
		get {
			miscSettings.audioEnabled
		}
		set {
			let previousValue = miscSettings.audioEnabled
			miscSettings.set(audioEnabled: newValue)

			if mode == .duringEmulation,
				newValue != previousValue {
				objc_update_audio_enabled_setting(newValue)
			}
		}
	}

	@MainActor
	var muteInSilentMode: Bool {
		get {
			miscSettings.muteInSilentMode
		}
		set {
			let previousValue = miscSettings.muteInSilentMode
			miscSettings.set(muteInSilentMode: newValue)

			if mode == .duringEmulation,
				newValue != previousValue {
				objc_update_audio_mute_in_silent_mode_setting(newValue)
			}
		}
	}

	@MainActor
	var showHints: Bool {
		get {
			miscSettings.showHints
		}
		set {
			miscSettings.set(showHints: newValue)
		}
	}

	@MainActor
	var isStikDebugInstalled: Bool {
		StikDebugJitManager.isStikDebugInstalled
	}

	// MARK: - Initializer

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		self.mode = mode
		self.changeSubject = changeSubject

		Task { @MainActor in
			listenToChanges()
		}
	}


	// MARK: - Functions

	@MainActor
	private func listenToChanges() {
		GamepadManager.shared.changeSubject.sink { [weak self] change in
			guard let self else { return }
			switch change {
			case .layoutsDidUpdate:
				changeSubject.send(.gamepadLayoutsDidUpdate)
			}
		}.store(in: &anyCancellables)
	}

	@MainActor
	func reportHasDismissedSetupInstructions() {
		InformationConsumption.current.reportHasDismissedSetupInstructions()
	}

	@MainActor
	func didSelectMacOsInstallDiskCandidate(url: URL) async -> RomValidationResult {
		await RomManager.shared.didSelectMacOsInstallDiskCandidate(url: url)
	}

	@MainActor
	func createNewDisk(name: String, sizeInMb: Int) throws -> Disk? {
		guard sizeInMb > 0 else {
			throw PreferencesGeneralError.fileCreationInvalidSize
		}

		let fixedName = name.lowercased().hasSuffix(".qcow2") ? name : "\(name).qcow2"

		let path = Storage.urlForDocumentFile(filename: fixedName).path
		guard !FileManager.default.fileExists(atPath: path) else {
			throw PreferencesGeneralError.fileWithFilenameAleadyExists
		}

		let success = objc_createDiskWithName(fixedName, sizeInMb)
		if !success {
			throw PreferencesGeneralError.fileCreationFailedOtherError
		}

		DiskManager.shared.loadDiskData(
			requestEnableDiskWithFilename: fixedName
		)

		return disk(forFilename: fixedName)
	}

	/// Disks can only be resized before boot: once booted, the emulator holds every disk it
	/// mounted open (even after it is switched off here) and caches its layout.
	var canResizeDisks: Bool {
		mode == .startup
	}

	func isResizableFormat(filename: String) -> Bool {
		filename.lowercased().hasSuffix(".qcow2")
	}

	/// Current size in bytes of a qcow2 disk that can be resized, otherwise nil.
	@MainActor
	func resizableDiskSize(filename: String) -> Int64? {
		guard canResizeDisks, isResizableFormat(filename: filename) else {
			return nil
		}

		let size = objc_resizableDiskSize(filename)
		return size >= 0 ? size : nil
	}

	@MainActor
	func resizeDisk(filename: String, sizeInMb: Int) throws {
		guard sizeInMb > 0 else {
			throw PreferencesGeneralError.fileCreationInvalidSize
		}

		guard canResizeDisks, objc_resizeDiskWithName(filename, sizeInMb) else {
			throw PreferencesGeneralError.fileResizeFailed
		}
	}

	@MainActor
	func didSelectFileImport(url: URL) async throws -> Disk? {
		guard url.path.lowercased().hasSuffixMatchingSuffixes(in: DiskManager.supportedFileExtensions) else {
			throw PreferencesGeneralError.fileImportWrongSuffix
		}

		let docsUrl = FileManager.documentUrl
		let destUrl = docsUrl.appendingPathComponent(url.lastPathComponent)

		if FileManager.default.fileExists(atPath: destUrl.path) {
			throw PreferencesGeneralError.fileWithFilenameAleadyExists
		}

		var error: NSError?
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			NSFileCoordinator().coordinate(readingItemAt: url, error: &error) { srcURL in
				do {
					try FileManager.default.moveItem(at: srcURL, to: destUrl)
					continuation.resume(returning: ())
				} catch {
					print("-- write fail \(error)")
					continuation.resume(throwing: error)
				}
			}
		}

		let filename = url.lastPathComponent

		DiskManager.shared.loadDiskData(
			requestEnableDiskWithFilename: filename
		)

		return disk(forFilename: filename)
	}

	@MainActor
	func didSelectReload() async throws {
		DiskManager.shared.loadDiskData()
	}

	@MainActor
	func disk(forIndex index: Int) -> Disk {
		DiskManager.shared.diskArray[index]
	}

	@MainActor
	func disk(forFilename filename: String) -> Disk? {
		DiskManager.shared.diskArray.first(where: { $0.filename == filename })
	}

	@MainActor
	func diskEntry(for disk: Disk) -> DiskEntry {
		let index = DiskManager.shared.diskArray.firstIndex(of: disk)!
		return .init(index: index, filename: disk.filename, type: disk.type)
	}

	@MainActor
	@discardableResult
	func setDiskEnabled(filename: String, isEnabled: Bool) -> DiskSelectionChangeResult {
		guard var disk = disk(forFilename: filename) else {
			return .init(prevIndex: 0, newIndex: 0, willBootFromCDChanged: false)
		}

		guard let prevIndex = DiskManager.shared.diskArray.firstIndex(where: {$0 == disk}) else {
			fatalError()
		}

		let prevWillBootFromCD = DiskManager.shared.willBootFromCD

		disk.isEnabled = isEnabled
		DiskManager.shared.set(disk)

		guard let newIndex = DiskManager.shared.diskArray.firstIndex(where: {$0 == disk}) else {
			fatalError()
		}

		let newWillBootFromCD = DiskManager.shared.willBootFromCD
		let willBootFromCDChanged = prevWillBootFromCD != newWillBootFromCD

		if !applyDuringEmulation(disk) {
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}

		return .init(
			prevIndex: prevIndex,
			newIndex: newIndex,
			willBootFromCDChanged: willBootFromCDChanged
		)
	}

	/// A running Mac OS X guest takes CDs in and out without a restart: an enabled CD goes in a
	/// free drive (or waits for one), a disabled one comes out of its drive.
	@MainActor
	private func applyDuringEmulation(_ disk: Disk) -> Bool {
		guard disk.type == .cd else {
			return false
		}

		return applyCDDuringEmulation(path: DiskManager.filePath(forFilename: disk.filename), isEnabled: disk.isEnabled)
	}

	@MainActor
	private func applyCDDuringEmulation(path: String, isEnabled: Bool) -> Bool {
		guard mode == .duringEmulation,
			  objc_osxGuestMediaAvailable() else {
			return false
		}

		return objc_osxGuestMediaRequest(path, isEnabled)
	}

	/// True when switching this disk on during Mac OS X emulation finds every CD drive taken, so the
	/// disc waits until one is ejected in the guest.
	@MainActor
	func enablingQueuesDiscInGuest(filename: String) -> Bool {
		guard mode == .duringEmulation,
			  let disk = disk(forFilename: filename),
			  !disk.isEnabled,
			  disk.type == .cd,
			  objc_osxGuestMediaAvailable() else {
			return false
		}

		return !objc_osxGuestMediaHasFreeDrive()
	}

	/// True when switching this disk off pulls a CD out of a running Mac OS X guest's drive.
	@MainActor
	func disablingRemovesDiscFromGuestDrive(filename: String) -> Bool {
		guard mode == .duringEmulation,
			  let disk = disk(forFilename: filename),
			  disk.isEnabled,
			  disk.type == .cd else {
			return false
		}

		return objc_osxGuestMediaIsInDrive(DiskManager.filePath(forFilename: filename))
	}

	// MARK: - Share folder

	/// Documents shown to the guest as a read-only CD.
	@MainActor
	var isShareFolderEnabled: Bool {
		DiskManager.shared.isShareFolderEnabled
	}

	@MainActor
	func setShareFolderEnabled(_ isEnabled: Bool) {
		DiskManager.shared.set(shareFolderEnabled: isEnabled)

		// Mid-emulation the disc goes straight in or out of a Mac OS X guest's drive
		if !applyCDDuringEmulation(path: DiskManager.shareFolderPath, isEnabled: isEnabled) {
			changeSubject.send(.changeRequiringRestartAfterBootMade)
		}
	}

	/// True when switching the share folder on during Mac OS X emulation finds every CD drive
	/// taken, so the disc waits until one is ejected in the guest.
	@MainActor
	var enablingShareFolderQueuesDiscInGuest: Bool {
		guard mode == .duringEmulation,
			  !isShareFolderEnabled,
			  objc_osxGuestMediaAvailable() else {
			return false
		}

		return !objc_osxGuestMediaHasFreeDrive()
	}

	/// True when switching the share folder off pulls its CD out of a running Mac OS X guest's drive.
	@MainActor
	var disablingShareFolderRemovesDiscFromGuestDrive: Bool {
		guard mode == .duringEmulation,
			  isShareFolderEnabled else {
			return false
		}

		return objc_osxGuestMediaIsInDrive(DiskManager.shareFolderPath)
	}

	@MainActor
	func setDiskType(filename: String, diskType: DiskType) {
		guard var disk = disk(forFilename: filename) else {
			return
		}
		
		disk.type = diskType
		DiskManager.shared.set(disk)
		
		changeSubject.send(.changeRequiringRestartAfterBootMade)
	}

	@MainActor
	func deleteDisk(_ disk: Disk) {
		DiskManager.shared.remove(diskWithFilename: disk.filename)
	}
}
