//
//  PersistedDiskConfig.swift
//  PocketShaver
//

struct PersistedDiskConfigV1: PersistedSettings {
	static let version = 1

	let disks: [Disk]?

	struct Disk: Codable {
		let filename: String?
		let isBootable: Bool?
		let romVersion: String?
		let macOsVersion: String?
		let type: String?
		let shouldReevaluateBootability: Bool?
		let isEnabled: Bool?
	}
}
