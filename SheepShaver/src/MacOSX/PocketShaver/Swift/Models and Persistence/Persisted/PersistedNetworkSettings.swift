//
//  PersistedNetworkSettings.swift
//  PocketShaver
//

struct PersistedNetworkSettingsV1: PersistedSettings {
	static let version = 1

	let serviceType: Lossy<ServiceType>?
	let bonjourName: String?
	let bonjourRole: String?
	let hasDismissedOsWarning: Bool?
	let reportIpAddressAssignment: Bool?
	let autojoinHardwareAddresses: [String]?
	let hardwareAddress: Address?
	let routerHardwareAddress: Address?

	enum ServiceType: Codable {
		case slirp
		case bonjour
	}

	struct Address: Codable {
		let byte0: UInt8?
		let byte1: UInt8?
		let byte2: UInt8?
		let byte3: UInt8?
		let byte4: UInt8?
		let byte5: UInt8?
	}
}
