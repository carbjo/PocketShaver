//
//  RomManager.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-15.
//

import Foundation

enum RomError: Error {
	case romMissingOnDisk
	case couldNotValidateRom
}

enum RomValidationResult {
	case success
	case incompatibleRom(NewWorldRomVersion)
	case invalidFile
	case error(Error)
}

class RomManager {
	@MainActor
	static let shared = RomManager()

	private let extractedRomUrl = Storage.urlForDocumentFile(filename: ".extracted_rom")
	let romUrl = Storage.urlForDocumentFile(filename: ".rom")

	var hasRomFile: Bool {
		return FileManager.default.fileExists(atPath: romUrl.path)
	}

	var currentRomFileType: RomType {
		return validateROMType(romUrl.path)
	}

	var currentRomFileVersion: NewWorldRomVersion? {
		guard let md5Hash = try? Storage.getFileMd5Hash(romUrl) else {
			return nil
		}
		return NewWorldRomVersion(md5hash: md5Hash)
	}

	var currentOldWorldRom: OldWorldRom? {
		(try? Storage.getFileMd5Hash(romUrl)).flatMap({ OldWorldRom(rawValue: $0) })
	}

	func didSelectMacOsInstallDiskCandidate(url: URL) async -> RomValidationResult {
		return extractAndStoreRom(fromDiskUrl: url)
	}

	/// Bootstraps with the ROM of the first of the given disks that has a compatible one.
	func bootstrap(fromDiskUrls diskUrls: [URL]) async -> RomValidationResult {
		var failure = RomValidationResult.invalidFile

		for diskUrl in diskUrls {
			let result = extractAndStoreRom(fromDiskUrl: diskUrl)
			switch (result, failure) {
			case (.success, _):
				return result
			case (.invalidFile, _):
				break
			case (_, .invalidFile):
				// Report what's wrong with the first disk that does have a ROM
				failure = result
			default:
				break
			}
		}

		return failure
	}

	private func extractAndStoreRom(fromDiskUrl diskUrl: URL) -> RomValidationResult {
		Storage.deleteIfExists(extractedRomUrl)
		defer {
			Storage.deleteIfExists(extractedRomUrl)
		}

		guard copyRom(fromRomFileUrl: diskUrl, to: extractedRomUrl) || DiskFileExtractor.extractRom(fromDiskUrl: diskUrl, to: extractedRomUrl),
			  let md5Hash = try? Storage.getFileMd5Hash(extractedRomUrl),
			  isKnownRom(md5Hash: md5Hash) else {
			return .invalidFile
		}

		if let newWorldRomVersion = NewWorldRomVersion(md5hash: md5Hash),
		   !newWorldRomVersion.isBootstrapCompatible {
			return .incompatibleRom(newWorldRomVersion)
		}

		do {
			if hasRomFile {
				_ = try FileManager.default.replaceItemAt(romUrl, withItemAt: extractedRomUrl)
			} else {
				try FileManager.default.moveItem(at: extractedRomUrl, to: romUrl)
			}
			return .success
		} catch {
			return .error(error)
		}
	}

	/// Is false if the file isn't a known ROM by itself, in which case it might be a disk that has one
	private func copyRom(fromRomFileUrl fileUrl: URL, to toUrl: URL) -> Bool {
		let maxRomFileSize = 4 * 1024 * 1024
		guard let fileSize = try? fileUrl.resourceValues(forKeys: [.fileSizeKey]).fileSize,
			  fileSize <= maxRomFileSize,
			  let md5Hash = try? Storage.getFileMd5Hash(fileUrl),
			  isKnownRom(md5Hash: md5Hash) else {
			return false
		}

		return (try? FileManager.default.copyItem(at: fileUrl, to: toUrl)) != nil
	}

	private func isKnownRom(md5Hash: String) -> Bool {
		NewWorldRomVersion(md5hash: md5Hash) != nil || OldWorldRom(rawValue: md5Hash) != nil
	}
}

extension RomType{
	var description: String {
		switch self {
		case .invalid:
			"Unverified ROM"
		case .oldWorldTnt:
			"Old world ROM type 'TNT' (PowerMac 7200, 7300, 7500, 7600, 8500, 8600, 9500, 9600 versions 1 and 2)"
		case .oldWorldAlchemy:
			"Old world ROM type 'Alchemy' (PowerMac/Performa 6400)"
		case .oldWorldZanzibar:
			"Old world ROM type 'Zanzibar' (PowerMac 4400)"
		case .oldWorldGazelle:
			"Old world ROM type 'Gazelle' (PowerMac 6500)"
		case .oldWorldGossamer:
			"Old world ROM type 'Gossamer' (PowerMac G3)"
		case .newWorld:
			"New world ROM"
		default:
			fatalError()
		}
	}
}

enum NewWorldRomVersion: String {
	case v100b3
	case v100
	case v101a4
	case v101a8c4
	case v110
	case v112
	case v115
	case v120
	case v121
	case v140b2
	case v140d5
	case v140
	case v160
	case v171
	case v181
	case v200d21
	case v200d26c2
	case v220f1c3
	case v231
	case v251
	case v300f3c2
	case v300
	case v311
	case v321
	case v340
	case v350
	case v360
	case v370
	case v380
	case v390
	case v461
	case v491
	case v521
	case v531
	case v551
	case v610
	case v671
	case v701f1
	case v751
	case v781
	case v791
	case v800
	case v831
	case v840
	case v861
	case v870
	case v880
	case v891
	case v901
	case v911
	case v921
	case v921b
	case v931
	case v951
	case v961
	case v971
	case v981
	case v1011
	case v1021
	case v1021memoryPatch1
	case v1021memoryPatch2
	case v1021memoryPatch3
	case v251unsupportedG3G4Patch
	case v961iBookG4Patch
	case v961G4MiniPatch
	case v171chrpPatch
	case v251chrpPatch
	case v1021chrpPatch
	case v1021G4MiniChrpPatch

	init?(md5hash: String) {
		switch md5hash {
		case "e3fd6e72ef7053478b939ed77e9013dd": self = .v100b3
		case "f391d4097031a1d1f484950a320d0711": self = .v100
		case "5e74ade18bdf956148a4c4771d248dc6": self = .v101a4
		case "3d9291a2befc072310686fefd90a6def": self = .v101a8c4
		case "e0fc03faa589ee066c411b4603e0ac89": self = .v110
		case "17b134a0d837518498c06579aa4ff053": self = .v112
		case "133ef27acf2f360341870f212c7207d7": self = .v115
		case "3756f699eadaabf0abf8d3322bed70e5": self = .v120
		case "eca81482d307aa5d811aed9e825b1599": self = .v121
		case "1b137cd132eefb7739d8f6d8b4152ced": self = .v140b2
		case "58935c4279cfaa060937124274ce8fde": self = .v140d5
		case "1bf445c27513dba473cca51219184b07": self = .v140
		case "be65e1c4f04a3f2881d6e8de47d66454": self = .v160
		case "dd26176882d14c39219aca668d7e97cb": self = .v171
		case "02350bfe27c4dea1d2c13008efb3a036": self = .v181
		case "5339457c53720b65f09d829033c4935d": self = .v200d21
		case "7e2799814b17119344aaa167d4b9e9eb": self = .v200d26c2
		case "1325c8b84ec799a1c43530ce067a78c8": self = .v220f1c3
		case "722fe6481b4d5c04e005e5ba000eb00e": self = .v231
		case "4bb3e019c5d7bfd5f3a296c13ad7f08f": self = .v251
		case "15a7542d1054748313bf39dffcb7cb8d": self = .v300f3c2
		case "d387acd4503ce24e941f1131433bbc0f": self = .v300
		case "9e990cde6c30a3ab916c1390b29786c7": self = .v311
		case "bbfbb4c884741dd75e03f3de67bf9370": self = .v321
		case "2aa59e09ccc3d127dabd6cc5b820d624": self = .v340
		case "386ea1c81730f9b06bfc2e6c36be8d59": self = .v350
		case "71d3bd057139e3b0fb152ab905a12d2a": self = .v360
		case "8f388ccf6f96c58bda5ae83d207ca85a": self = .v370
		case "3f182e059a60546f93114ed3798d5751": self = .v380
		case "91313ac92c9a91ce03a34990e710c3a1": self = .v390
		case "bf9f186ba2dcaaa0bc2b9762a4bf0c4a": self = .v461
		case "f66558f3c9416a6bb8d062c0343b3e69": self = .v491
		case "52ea9e30d59796ce8c4822eeeb0f543e": self = .v521
		case "ea03ebbfdff4febbff3a667deb921996": self = .v531
		case "ba420e82e0c69405299d6d72dc9dd735": self = .v551
		case "5e9a959067e1261d19427f983dd10162": self = .v610
		case "19d596fc3028612edb1553e4d2e0f345": self = .v671
		case "8b2e93bee15642964b45883745001af9": self = .v701f1
		case "14cd0b3d8a7e022620b815f4983269ce": self = .v751
		case "28a08b4d5d5e4ab113c5fc1b25955a7c": self = .v781
		case "1486fe0b293e23125c00b9209435365c": self = .v791
		case "8c91510b578bdfce7c5e77822f405478": self = .v800
		case "6fc4679862b2106055b1ce301822ffeb": self = .v831
		case "f97d43821fea307578697a64b1705f8b": self = .v840
		case "d81574f35e97a658eab99df52529251e": self = .v861
		case "97db5e70d05ab7568d8a1f7ddd3b901a": self = .v870
		case "fed4f785146d859d3c1b7fca42c07d9a": self = .v880
		case "65e3bc1fee886bbe1aabe0faa4b8cda2": self = .v891
		case "66210b4f71df8a580eb175f52b9d0f88": self = .v901
		case "c5f7aaaf28d7c7eac746e9f26b183816": self = .v911
		case "13889037360fe1567c7e7f89807453b0": self = .v921
		case "d69b40cf8fe0fa00c98c75dd41e888d4": self = .v921b
		case "e0a643f2cb441955c46b098c8fd1b21f": self = .v931
		case "b36a5f1d814291a22457adfa2331b379": self = .v951
		case "3c08de22aeaa7d7fdb14df848fbaa90d": self = .v961
		case "e74f8c6bb52a641b856d821be7a65275": self = .v971
		case "4e8d07f8e0d4af6d06336688013972c3": self = .v981
		case "1fb3de4d87889c26068dd88779dc20e2": self = .v1011
		case "48fd7a428aaebeaec2dea347795a4910": self = .v1021
		case "78cae5f8cab8e399d1acb1e313459475": self = .v1021memoryPatch1
		case "2a075302488d1ce4f512a76666d065ec": self = .v1021memoryPatch2
		case "5d23dbc477946aab577991f37520dfd6": self = .v1021memoryPatch3
		case "32100dc32c5b1c659dcd37cd900d71f8": self = .v251unsupportedG3G4Patch
		case "9e3ff1e219722f15ac33b8d39b12c392": self = .v961iBookG4Patch
		case "835331aa49c33a6e58fc02ba9348fdc7": self = .v961G4MiniPatch
		case "aa3a0107b6586690975aade338da6acc": self = .v171chrpPatch
		case "6af7ca8aa1d12db93857d8426bceac37": self = .v251chrpPatch
		case "e5e162c5e7469a1b8adba127bb049182": self = .v1021chrpPatch
		case "e2158376f5de9106800a85b2b8186b3a": self = .v1021G4MiniChrpPatch
		default:
			return nil
		}
	}

	var isBootstrapCompatible: Bool {
		switch self {
		case .v100b3, .v100, .v101a4, .v101a8c4, .v110, .v112, .v115, .v120, .v121,
				.v140b2, .v140d5, .v140, .v160, .v171, .v181, .v200d21, .v200d26c2,
				.v220f1c3, .v231, .v251, .v300f3c2, .v300, .v311, .v321, .v340, .v350, .v360,
				.v370, .v380, .v390, .v461, .v491, .v521, .v531, .v551,
				.v171chrpPatch, .v251chrpPatch, .v251unsupportedG3G4Patch:
			return true
		default:
			return false
		}
	}

	var isInstallCompatible: Bool {
		switch self {
		case .v100b3, .v100, .v101a4, .v101a8c4, .v110, .v112, .v115, .v120, .v121,
				.v140b2, .v140d5, .v140, .v160, .v171, .v181, .v200d21, .v200d26c2,
				.v220f1c3, .v231, .v251, .v300f3c2, .v300, .v311, .v321, .v340, .v350, .v360,
				.v370, .v380, .v390, .v461, .v491, .v521, .v531, .v551,
				.v171chrpPatch, .v251chrpPatch, .v251unsupportedG3G4Patch:
			return true
		default:
			return false
		}
	}

	var description: String {
		switch self {
		case .v100b3: return "Mac OS for CHRP 1.1 CD"
		case .v100: return "Mac OS 8 for CHRP CD"
		case .v101a4: return "Mac OS 8.2a2c3 Developer Release"
		case .v101a8c4: return "Mac OS 8.2a4c2 Developer Release"
		case .v110: return "Mac OS 8.1 bundled on iMac, Rev A"
		case .v112: return "Mac OS 8.5 Retail CD, iMac Update 1.0"
		case .v115: return "Mac OS 8.5 bundled on iMac, Rev B"
		case .v120: return "Mac OS 8.5.1 bundled on Power Macintosh G3 (Blue and White), Macintosh Server G3 (Blue and White)"
		case .v121: return "Mac OS 8.5.1 bundled on Colors iMac 266 MHz"
		case .v140b2: return "Mac OS 8.6 betas (various)"
		case .v140d5: return "Mac OS 8.6a5c2 Developer Release"
		case .v140: return "Mac OS 8.6 Retail CD, bundled on Colors iMac 333 MHz, Power Macintosh G3 (Blue and White)"
		case .v160: return "Mac OS 8.6 bundled on PowerBook G3 Series 8.6"
		case .v171: return "Mac OS 8.6 bundled on Power Mac G4 (PCI)"
		case .v181: return "Mac OS 8.6 Power Mac G4 1.8.1 Update CD"
		case .v200d21: return "Mac OS 8.7a4c2 Developer Release"
		case .v200d26c2: return "Mac OS 8.7a6c2 Developer Release"
		case .v220f1c3: return "Mac OS 9.0b7c4 Developer Release"
		case .v231: return "Mac OS 8.6 bundled on iMac (Slot Loading), iBook"
		case .v251: return "Mac OS 8.6 bundled on Power Mac G4 (AGP)"
		case .v300f3c2: return "Mac OS 9.0f4 Developer Release"
		case .v300: return "Mac OS 9.0 Retail CD, bundled on Power Macintosh G3 (Blue and White), iMac, PowerBook G3 Bronze"
		case .v311: return "Mac OS 9.0 bundled on iBook, Power Mac G4 (AGP), iMac (Slot-Loading)"
		case .v321: return "Mac OS 9.0Z bundled on Power Mac G4 (AGP)"
		case .v340: return "Mac OS 9.0.1f1 Developer Release"
		case .v350: return "Mac OS 9.0.2 bundled on Power Mac G4 (AGP), iBook, PowerBook (FireWire)"
		case .v360: return "Mac OS 9.0.3 bundled on iMac (Slot Loading)"
		case .v370: return "Mac OS 9.0.4 Retail/Software Update CD, bundled on PowerBook (FireWire) (Summer 2000)"
		case .v380: return "Mac OS 9.0.4 Ethernet Update 1.0"
		case .v390: return "Mac OS 9.0.4 Internal Edition"
		case .v461: return "Mac OS 9.0.4 bundled on iMac (Summer 2000), Power Mac G4 (Summer 2000)"
		case .v491: return "Mac OS 9.0.4 bundled on Power Mac G4 MP (Summer 2000), Power Mac G4 (Gigabit Ethernet)"
		case .v521: return "Mac OS 9.0.4 bundled on Power Mac G4 Cube"
		case .v531: return "Mac OS 9.0.4 bundled on iBook (Summer 2000)"
		case .v551: return "Mac OS 9.0.4 International bundled on Power Mac G4 Cube"
		case .v610: return "Mac OS 9.1 Update CD"
		case .v671: return "Mac OS 9.1 bundled on Power Mac G4 (Digital Audio)"
		case .v701f1: return "Mac OS 9.1 (2001-02 MacTest Pro G4 CD)"
		case .v751: return "Mac OS 9.1 bundled on iMac (Early 2001), iMac (Summer 2001), PowerBook G4"
		case .v781: return "Mac OS 9.1 bundled on iBook (Dual USB)"
		case .v791: return "Mac OS 9.1 bundled on PowerBook G4"
		case .v800: return "Mac OS 9.2 Install CD for Power Mac G4"
		case .v831: return "Mac OS 9.2 bundled on iMac (Summer 2001), Power Mac G4 (QuickSilver)"
		case .v840: return "Mac OS 9.2.1 Retail CD, bundled on Power Mac G4 (QuickSilver)"
		case .v861: return "Mac OS 9.2.1 bundled on iBook G3 (Late 2001)"
		case .v870: return "Mac OS 9.2.2 Update SMI"
		case .v880: return "Mac OS 9.2.2 Update CD"
		case .v891: return "Mac OS 9.2.2 bundled on iBook"
		case .v901: return "Mac OS 9.2.2 bundled on iMac (Summer 2001), iMac (Flat Panel), Power Mac G4 (QuickSilver 2002)"
		case .v911: return "Mac OS 9.2.2 bundled on iMac G4"
		case .v921: return "Mac OS 9.2.2 bundled on eMac"
		case .v921b: return "Mac OS 9.2.2 bundled on eMac v1"
		case .v931: return "Mac OS 9.2.2 bundled on PowerBook G4"
		case .v951: return "Mac OS 9.2.2 bundled on iMac (17-inch Flat Panel)"
		case .v961: return "Mac OS 9.2.2 Update CD (CPU Software 5.4)"
		case .v971: return "Mac OS 9.2.2 bundled on PowerBook (Titanium)"
		case .v981: return "Mac OS 9.2.2 (691-4571-A MacTest Pro G4 CD)"
		case .v1011: return "Mac OS 9.2.2 bundled on eMac 800MHz"
		case .v1021: return "Mac OS 9.2.2 Retail International CD"
		case .v1021memoryPatch1: return "Mac OS 9.2.2 patched to address more memory, attempt 1"
		case .v1021memoryPatch2: return "Mac OS 9.2.2 patched to address more memory, attempt 2"
		case .v1021memoryPatch3: return "Mac OS 9.2.2 patched to address more memory, attempt 3"
		case .v251unsupportedG3G4Patch: return "Mac OS 8.6 patched for unsupported G3s and G4s"
		case .v961iBookG4Patch: return "Mac OS 9.2.2 patched for iBook G4"
		case .v961G4MiniPatch: return "Mac OS 9.2.2 patched for G4 Mini"
		case .v171chrpPatch: return "Mac OS 7.5+ patched for pre-USB New World Macs"
		case .v251chrpPatch: return "Mac OS 7.5+ patched for early-USB New World Macs"
		case .v1021chrpPatch: return "Mac OS 7.5+ patched for Mac OS 9+ New World Macs"
		case .v1021G4MiniChrpPatch: return "Mac OS 7.5+ patched for G4 Mini"
		}
	}

	var osString: String {
		switch self {
		case .v100b3:
			return "CHRP"
		case .v171chrpPatch, .v251chrpPatch, .v1021chrpPatch, .v1021G4MiniChrpPatch:
			return "7.5+"
		case .v100:
			return "8.0"
		case .v110:
			return "8.1"
		case .v101a4, .v101a8c4:
			return "8.2"
		case .v112, .v115:
			return "8.5"
		case .v120, .v121:
			return "8.5.1"
		case .v140b2, .v140d5, .v140, .v160, .v171, .v181, .v231, .v251, .v251unsupportedG3G4Patch:
			return "8.6"
		case .v200d21, .v200d26c2:
			return "8.7"
		case .v220f1c3, .v300f3c2, .v300, .v311:
			return "9.0"
		case .v321:
			return "9.0Z"
		case .v340:
			return "9.0.1"
		case .v350:
			return "9.0.2"
		case .v360:
			return "9.0.3"
		case .v370, .v380, .v390, .v461, .v491, .v521, .v531, .v551:
			return "9.0.4"
		case .v610, .v671, .v701f1, .v751, .v781, .v791:
			return "9.1"
		case .v800, .v831:
			return "9.2"
		case .v840, .v861:
			return "9.2.1"
		case .v870, .v880, .v891, .v901, .v911, .v921, .v921b, .v931,
				.v951, .v961, .v971, .v981, .v1011, .v1021,
				.v1021memoryPatch1, .v1021memoryPatch2, .v1021memoryPatch3,
				.v961iBookG4Patch, .v961G4MiniPatch:
			return "9.2.2"
		}
	}
}

/// The Old World ROMs that have been seen to boot Mac OS in PocketShaver. The raw value is the MD5
/// hash, the case name ends with the checksum in the ROM header.
/// Power Macintosh G3 v3 (78F57389) hangs before it looks for a disk, so it's left out on purpose.
enum OldWorldRom: String, CaseIterable {
	case tnt96CD923D = "dfebb8fdad4124e02608429d98bf349b"
	case tnt9630C68B = "2623a0c438045ea04d2cc67310c97743"
	case tnt960E4BE9 = "edcf3422d712f61f83c07efc2401cbb8"
	case tnt960FC647 = "88d7bec4daa28028c1fd311cf89ef8ab"
	case alchemy6F5724C0 = "cdc2b21a8991193b856e5a92c6df5c06"
	case gazelle6E92FE08 = "670f3d04b8844cf89aae4391398d4b5c"
	case gossamer79D68D63 = "b8612cc39a56d141feade9dc6361ba20"

	var description: String {
		switch self {
		case .tnt96CD923D: return "Old World ROM of Power Macintosh 7200, 7500, 8500, 9500 (v1)"
		case .tnt9630C68B: return "Old World ROM of Power Macintosh 7200, 7500, 8500, 9500 (v2)"
		case .tnt960E4BE9: return "Old World ROM of Power Macintosh 7300, 7600, 8600, 9600 (v1)"
		case .tnt960FC647: return "Old World ROM of Power Macintosh 8600, 9600 (v2)"
		case .alchemy6F5724C0: return "Old World ROM of Power Macintosh 6400, Performa 6400"
		case .gazelle6E92FE08: return "Old World ROM of Power Macintosh 5500, 6500, 20th Anniversary Macintosh"
		case .gossamer79D68D63: return "Old World ROM of Power Macintosh G3 Desktop (v1)"
		}
	}
}
