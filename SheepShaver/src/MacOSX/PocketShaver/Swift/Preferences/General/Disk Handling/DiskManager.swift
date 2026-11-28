//
//  DiskManager.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-29.
//

import Foundation

enum DiskType: String, Codable {
	case disk
	case cd
}

struct Disk: Codable, Equatable, Hashable {
	let filename: String
	var isBootable: Bool
	let romVersion: NewWorldRomVersion?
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

	/// Image files don't record whether they came from a CD or a DVD, so this goes by size:
	/// the largest CDs (99-minute overburns) hold about 870 MiB, so anything bigger is a DVD.
	/// A .cue sheet is tiny (its data is in a separate .bin) and is only ever a CD.
	var isDVD: Bool {
		guard type == .cd,
			  filename.pathExtension.lowercased() != "cue",
			  let attributes = try? FileManager.default.attributesOfItem(atPath: DiskManager.filePath(forFilename: filename)),
			  let size = attributes[.size] as? UInt64 else {
			return false
		}
		return size > Self.maxCDImageSize
	}

	private static let maxCDImageSize: UInt64 = 900 * 1024 * 1024

	init(
		_ pathOrFilename: String,
		isEnabled: Bool
	) {
		let filename = pathOrFilename.lastPathComponent
		let naturalDiskType = Self.naturalDiskType(forFilename: pathOrFilename)

		self.filename = filename
		type = Self.naturalDiskType(forFilename: pathOrFilename)
		isBootable = fileIsBootable(filename: filename)
		switch naturalDiskType {
		case .disk:
			romVersion = nil
		case .cd:
			romVersion = fileRomVersion(filename: filename)
		}
		shouldReevaluateBootability = false
		self.isEnabled = isEnabled
	}

	fileprivate mutating func reevaluateBootability() {
		guard shouldReevaluateBootability else {
			return
		}
		isBootable = fileIsBootable(filename: filename)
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
private struct DiskConfig: Codable {
	var disks: [Disk]
	/// Documents is shown to the guest as a read-only CD (see DiskManager.shareFolderPath).
	var isShareFolderEnabled = false

	static var current: DiskConfig = {
		if let data = Storage.shared.load(from: .diskConfig),
		   let settings = try? JSONDecoder().decode(DiskConfig.self, from: data) {
			return settings
		}

		return DiskConfig()
	}()

	init() {
		disks = []
	}

	init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		// Entries that no longer decode (such as a disk type from an earlier build) are dropped
		// rather than failing the whole config; loadDiskData lists their files again.
		disks = try container.decode([DecodableDisk].self, forKey: .disks).compactMap { $0.disk }
		isShareFolderEnabled = try container.decodeIfPresent(Bool.self, forKey: .isShareFolderEnabled) ?? false
	}

	private struct DecodableDisk: Decodable {
		let disk: Disk?

		init(from decoder: Decoder) throws {
			disk = try? Disk(from: decoder)
		}
	}

	mutating func processAndSaveAsCurrent() {
		sortDisks()
		reevaluateBootabilityOnDisks()
		saveAsCurrent()
	}

	mutating func saveAsCurrent() {
		do {
			let data = try JSONEncoder().encode(self)
			Storage.shared.save(data, at: .diskConfig)
		} catch {}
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

extension Notification.Name {
	/// Posted on the main thread after the Mac OS X guest ejected a CD and the disk was unmounted to match.
	static let diskManagerGuestEjectedDisk = Notification.Name("DiskManagerGuestEjectedDisk")
}

class DiskManager {

	@MainActor
	static let shared = DiskManager()

	/// The path the emulator prefs use for a disk file.
	static func filePath(forFilename filename: String) -> String {
		(FileManager.documentUrl.path as NSString).appendingPathComponent(filename)
	}

	static let supportedFileExtensions = ["dsk", "dmg", "cdr", "iso", "cue", "toast", "img", "qcow2"]
	static let assumedCdRomFileExtensions = ["iso", "cdr", "toast", "cue"]

	/// The share folder is the whole Documents folder, shown to the guest as a read-only CD
	/// (built on the fly as an ISO 9660 + Joliet image, see folderiso.cpp).
	static var shareFolderPath: String {
		FileManager.documentUrl.path
	}

	/// The share folder CD's name in the guest.
	static let shareFolderVolumeName = "Share"

	@MainActor
	private var diskConfig = DiskConfig.current

	@MainActor
	var diskArray: [Disk] {
		diskConfig.disks
	}

	@MainActor
	var isShareFolderEnabled: Bool {
		diskConfig.isShareFolderEnabled
	}

	@MainActor
	var willBootFromCD: Bool {
		let selectedDisks = diskArray.filter({ $0.isEnabled })
		guard selectedDisks.contains(where: { $0.type == .cd && $0.isBootable }) else {
			return false
		}
		
		return !selectedDisks.contains(where: { $0.type == .disk && $0.isBootable })
	}

	@MainActor
	init() {
		loadDiskData()

		// A disc ejected inside Mac OS X leaves the drive, so unmount it here too. It then stays
		// out on the next boot, and the preferences screen can offer it again.
		objc_osxGuestSetMediaEjectedHandler { [weak self] path in
			Task { @MainActor in
				self?.guestDidEjectDisk(atPath: path)
			}
		}
	}

	@MainActor
	private func guestDidEjectDisk(atPath path: String) {
		if path == Self.shareFolderPath {
			guard isShareFolderEnabled else {
				return
			}
			set(shareFolderEnabled: false)
			NotificationCenter.default.post(name: .diskManagerGuestEjectedDisk, object: nil)
			return
		}

		guard var disk = diskArray.first(where: { Self.filePath(forFilename: $0.filename) == path }),
			  disk.isEnabled else {
			return
		}

		disk.isEnabled = false
		set(disk)
		NotificationCenter.default.post(name: .diskManagerGuestEjectedDisk, object: nil)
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
			$0.lowercased().hasSuffixMatchingSuffixes(in: Self.supportedFileExtensions) &&
			!Self.isDirectory(atPath: Self.filePath(forFilename: $0))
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

	static func isDirectory(atPath path: String) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
	}

	@MainActor
	func set(shareFolderEnabled: Bool) {
		diskConfig.isShareFolderEnabled = shareFolderEnabled
		diskConfig.saveAsCurrent()

		PreferencesManager.shared.writePreferences()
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
		guard willBootFromCD else {
			return
		}

		for diskIndex in 0..<diskArray.count {
			var disk = diskArray[diskIndex]
			guard disk.type == .disk,
				  disk.isEnabled else {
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

fileprivate func fileIsBootable(filename: String) -> Bool {
	let path = Storage.urlForDocumentFile(filename: filename)

	let destFileUrl = Storage.urlForDocumentFile(filename: ".extractedFinder")
	Storage.deleteIfExists(destFileUrl)

	var success = DiskFileExtractor.extractFile(fromDiskUrl: path, to: destFileUrl, quarryNameOrPath: ":System Folder:Finder")

	if !success {
		success = DiskFileExtractor.extractFile(fromDiskUrl: path, to: destFileUrl, quarryNameOrPath: "Finder")
	}

	Storage.deleteIfExists(destFileUrl)

	return success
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
