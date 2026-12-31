//
//  DiskManager.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-29.
//

import Foundation

enum DiskType: String {
	case disk
	case cd
}

struct Disk: Equatable, Hashable {
	let filename: String
	var isBootable: Bool
	let romVersion: NewWorldRomVersion?
	/// Version of the Mac OS on the disk. Is nil if the disk isn't bootable.
	private(set) var macOsVersion: MacOsVersion?
	var type: DiskType
	fileprivate var shouldReevaluateBootability: Bool
	var isEnabled: Bool

	var naturalDiskType: DiskType {
		Self.naturalDiskType(forFilename: filename)
	}

	var isNonCompatibleInstallDisc: Bool {
		if let romVersion {
			return !romVersion.isInstallCompatible
		} else {
			return false
		}
	}

	var installDiscString: String? {
		return romVersion?.osString
	}

	init(
		_ pathOrFilename: String,
		isEnabled: Bool
	) {
		let filename = pathOrFilename.lastPathComponent
		let naturalDiskType = Self.naturalDiskType(forFilename: pathOrFilename)

		self.filename = filename
		type = Self.naturalDiskType(forFilename: pathOrFilename)
		macOsVersion = fileMacOsVersion(filename: filename)
		isBootable = macOsVersion != nil
		switch naturalDiskType {
		case .disk:
			romVersion = nil
		case .cd:
			romVersion = fileRomVersion(filename: filename)
		}
		shouldReevaluateBootability = false
		self.isEnabled = isEnabled
	}

	fileprivate init?(persisted: PersistedDiskConfigV1.Disk) {
		guard let filename = persisted.filename else {
			return nil
		}

		self.filename = filename
		type = DiskType(persisted: persisted.type) ?? Self.naturalDiskType(forFilename: filename)
		romVersion = NewWorldRomVersion(persisted: persisted.romVersion)
		isEnabled = persisted.isEnabled ?? false
		let isBootable = persisted.isBootable ?? false
		self.isBootable = isBootable
		let macOsVersion = persisted.macOsVersion.flatMap({ MacOsVersion($0) })
		self.macOsVersion = macOsVersion
		// If it isn't known, find out on the next save
		shouldReevaluateBootability = persisted.isBootable == nil ||
			(isBootable && macOsVersion == nil) ||
			persisted.shouldReevaluateBootability ?? false
	}

	fileprivate var persisted: PersistedDiskConfigV1.Disk {
		.init(
			filename: filename,
			isBootable: isBootable,
			romVersion: romVersion?.rawValue,
			macOsVersion: macOsVersion?.description,
			type: type.rawValue,
			shouldReevaluateBootability: shouldReevaluateBootability,
			isEnabled: isEnabled
		)
	}

	fileprivate mutating func reevaluateBootability() {
		guard shouldReevaluateBootability else {
			return
		}
		macOsVersion = fileMacOsVersion(filename: filename)
		isBootable = macOsVersion != nil
		shouldReevaluateBootability = false
	}

	static func == (lhs: Disk, rhs: Disk) -> Bool {
		lhs.filename == rhs.filename &&
		lhs.type == rhs.type &&
		lhs.isEnabled == rhs.isEnabled
	}

	static func naturalDiskType(forFilename filename: String) -> DiskType {
		let pathExtension = filename.pathExtension.lowercased()
		if DiskManager.assumedCdRomFileExtensions.contains(pathExtension) {
			return .cd
		}
		return .disk
	}
}

struct DiskDataChange {
	let inserted: [Int]
	let updated: [Int]
	let removed: [Int]
}

@MainActor
private struct DiskConfig {
	var disks: [Disk]

	static var current: DiskConfig = {
		let persisted = Storage.shared.load(PersistedDiskConfigV1.self, from: .diskConfig)
		return DiskConfig(disks: persisted?.disks?.compactMap(Disk.init(persisted:)) ?? [])
	}()

	mutating func processAndSaveAsCurrent() {
		sortDisks()
		reevaluateBootabilityOnDisks()
		saveAsCurrent()
	}

	mutating func saveAsCurrent() {
		Storage.shared.save(PersistedDiskConfigV1(disks: disks.map(\.persisted)), at: .diskConfig)
	}

	private mutating func sortDisks() {
		let enabledDisks = disks.filter({ $0.isEnabled })
		let sortedDisabledDisks = disks
			.filter({ !$0.isEnabled })
			.sorted(by: { lhs, rhs in
			if lhs.isEnabled, !rhs.isEnabled {
				return true
			} else if !lhs.isEnabled, rhs.isEnabled {
				return false
			}
			return lhs.filename.lowercased() < rhs.filename.lowercased()
		})

		disks = enabledDisks + sortedDisabledDisks
	}

	private mutating func reevaluateBootabilityOnDisks() {
		var disks = self.disks
		for diskIndex in 0..<disks.count {
			disks[diskIndex].reevaluateBootability()
		}
		self.disks = disks
	}
}


class DiskManager {

	@MainActor
	static let shared = DiskManager()

	static let supportedFileExtensions = ["dsk", "dmg", "cdr", "iso", "cue", "toast", "img"]
	static let assumedCdRomFileExtensions = ["iso", "cdr", "toast", "cue"]

	@MainActor
	private var diskConfig = DiskConfig.current

	@MainActor
	var diskArray: [Disk] {
		diskConfig.disks
	}

	@MainActor
	var willBootFromCD: Bool {
		let selectedDisks = diskArray.filter({ $0.isEnabled })
		guard selectedDisks.contains(where: { $0.type == .cd && $0.isBootable }) else {
			return false
		}
		
		return !selectedDisks.contains(where: { $0.type == .disk && $0.isBootable })
	}

	/// The disk Mac OS is expected to boot from
	@MainActor
	private var bootDisk: Disk? {
		let bootableDisks = diskArray.filter({ $0.isEnabled && $0.isBootable })
		return bootableDisks.first(where: { $0.type == .disk }) ?? bootableDisks.first
	}

	/// The disk that will be booted from, if its Mac OS is older than the one PocketShaver is
	/// bootstrapped with. Such a combination often doesn't boot.
	@MainActor
	var bootDiskOlderThanBootstrap: (disk: Disk, diskVersion: MacOsVersion, bootstrapVersion: MacOsVersion)? {
		guard let bootDisk,
			  let diskVersion = bootDisk.macOsVersion,
			  diskVersion != .unknown,
			  let bootstrapVersion = RomManager.shared.currentRomFileVersion.flatMap({ MacOsVersion($0.osString) }),
			  diskVersion < bootstrapVersion else {
			return nil
		}
		return (bootDisk, diskVersion, bootstrapVersion)
	}

	/// Mounted disks in the order a ROM should be looked for. Mac OS has to be at least as
	/// new as the ROM, so the disk that will be booted from goes first.
	@MainActor
	var romCandidateDiskUrls: [URL] {
		func priority(_ disk: Disk) -> Int {
			switch (disk.isBootable, disk.type) {
			case (true, .disk): 0
			case (true, .cd): 1
			case (false, _): 2
			}
		}

		let mountedDisks = diskArray.filter({ $0.isEnabled })
		return (0...2)
			.flatMap({ wanted in mountedDisks.filter({ priority($0) == wanted }) })
			.map({ Storage.urlForDocumentFile(filename: $0.filename) })
	}

	@MainActor
	init() {
		loadDiskData()
	}

	@MainActor
	@discardableResult
	func loadDiskData(
		requestEnableDiskWithFilename enableDiskWithFilename: String? = nil
	) -> DiskDataChange {

		let oldDiskArray = diskArray
		var diskArray = diskArray

		let allElements = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.documentUrl.path)) ?? []

		let candidateFilePaths = allElements.filter({
			$0.lowercased().hasSuffixMatchingSuffixes(in: Self.supportedFileExtensions)
		})
		let candidateFilenames = candidateFilePaths.map({ $0.lastPathComponent })


		diskArray = diskArray.filter({ candidateFilenames.contains($0.filename) })

		let timestamp = Date()
		var didAddFile = false
		let diskArrayFilenames = diskArray.map({ $0.filename })
		for candidateFilePath in candidateFilePaths {
			let filename = candidateFilePath.lastPathComponent
			if diskArrayFilenames.contains(filename) {
				continue
			}

			let isEnabled = filename == enableDiskWithFilename
			let disk = Disk(filename, isEnabled: isEnabled)
			print("- created \(disk)")
			diskArray.append(disk)
			didAddFile = true
		}

		if didAddFile {
			let time = Date().timeIntervalSince(timestamp)
			print(String(format: "- crating filelist took %.3f s", time))
		}

		diskConfig.disks = diskArray
		diskConfig.processAndSaveAsCurrent()

		let newDiskArray = diskConfig.disks

		return .init(oldArray: oldDiskArray, newArray: newDiskArray)
	}

	@MainActor
	func index(forFilename filename: String) -> Int? {
		diskArray.firstIndex(where: { $0.filename == filename })
	}

	@MainActor
	func set(_ disk: Disk) {
		guard let index = index(forFilename: disk.filename) else {
			return
		}
		diskConfig.disks[index] = disk

		diskConfig.processAndSaveAsCurrent()

		PreferencesManager.shared.writePreferences()
	}

	@MainActor
	func remove(diskWithFilename filename: String) {
		guard let index = index(forFilename: filename) else {
			return
		}

		let url = Storage.urlForDocumentFile(filename: filename)
		Storage.deleteIfExists(url)

		diskConfig.disks.remove(at: index)

		diskConfig.processAndSaveAsCurrent()

		PreferencesManager.shared.writePreferences()
	}

	@MainActor
	func reportWillBoot() {
		let willBootFromCD = willBootFromCD
		// Mac OS might get updated, which would make the warning about it obsolete
		let outdatedDiskFilename = bootDiskOlderThanBootstrap?.disk.filename
		guard willBootFromCD || outdatedDiskFilename != nil else {
			return
		}

		for diskIndex in 0..<diskArray.count {
			var disk = diskArray[diskIndex]
			guard disk.type == .disk,
				  disk.isEnabled,
				  willBootFromCD || disk.filename == outdatedDiskFilename else {
				continue
			}
			disk.shouldReevaluateBootability = true

			diskConfig.disks[diskIndex] = disk
		}

		diskConfig.saveAsCurrent()
	}
}

extension DiskDataChange {
	init(oldArray: [Disk], newArray: [Disk]) {
		var inserted = [Int]()
		let surplusCount = newArray.count - oldArray.count
		if surplusCount > 0 {
			for i in 0..<surplusCount {
				inserted.append(i + oldArray.count)
			}
		}

		var updated = [Int]()
		let maxCount = min(oldArray.count, newArray.count)
		for i in 0..<maxCount {
			if oldArray[i].filename != newArray[i].filename {
				updated.append(i)
			}
		}

		var removed = [Int]()
		let lossCount = oldArray.count - newArray.count
		if lossCount > 0 {
			for i in 0..<lossCount {
				removed.append(i + newArray.count)
			}
		}

		self.inserted = inserted
		self.updated = updated
		self.removed = removed
	}
}

/// Returns nil if the disk isn't bootable
fileprivate func fileMacOsVersion(filename: String) -> MacOsVersion? {
	DiskFileExtractor.finderVersion(
		onDiskUrl: Storage.urlForDocumentFile(filename: filename),
		temporaryFileUrl: Storage.urlForDocumentFile(filename: ".extractedFinder")
	)
}

fileprivate func fileRomVersion(filename: String) -> NewWorldRomVersion? {
	let path = Storage.urlForDocumentFile(filename: filename)
	let destFileUrl = Storage.urlForDocumentFile(filename: ".extractedRom")
	defer {
		Storage.deleteIfExists(destFileUrl)
	}

	Storage.deleteIfExists(destFileUrl)

	var success = DiskFileExtractor.extractFile(fromDiskUrl: path, to: destFileUrl, quarryNameOrPath: ":System Folder:Mac OS ROM")

	if !success {
		success = DiskFileExtractor.extractFile(fromDiskUrl: path, to: destFileUrl, quarryNameOrPath: "Mac OS ROM")
	}

	if !success {
		return nil
	}

	guard let md5Hash = try? Storage.getFileMd5Hash(destFileUrl) else {
		return nil
	}

	return NewWorldRomVersion(md5hash: md5Hash)
}
