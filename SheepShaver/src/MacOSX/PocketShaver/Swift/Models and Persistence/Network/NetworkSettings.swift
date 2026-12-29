//
//  NetworkSettings.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-02-13.
//

import UIKit

enum NetworkServiceType {
	case slirp
	case bonjour
}

class NetworkSettings {
	private(set) var serviceType: NetworkServiceType
	private(set) var bonjourName: String
	private(set) var bonjourRole: BonjourManager.Role
	private(set) var hasDismissedOsWarning: Bool
	private(set) var reportIpAddressAssignment: Bool
	private(set) var autojoinHardwareAddresses: Set<String>
	let hardwareAddress: HardwareAddress // This device as a Classic Mac
	let routerHardwareAddress: HardwareAddress // This device as a router

	@MainActor
	init(persisted: PersistedNetworkSettingsV1? = nil) {
		serviceType = (persisted?.serviceType?.value).map(NetworkServiceType.init(persisted:)) ?? .slirp
		bonjourName = persisted?.bonjourName ?? UIDevice.modelName
		bonjourRole = BonjourManager.Role(persisted: persisted?.bonjourRole) ?? .host
		hasDismissedOsWarning = persisted?.hasDismissedOsWarning ?? false
		reportIpAddressAssignment = persisted?.reportIpAddressAssignment ?? true
		autojoinHardwareAddresses = Set(persisted?.autojoinHardwareAddresses ?? [])
		hardwareAddress = (persisted?.hardwareAddress).flatMap(HardwareAddress.init(persisted:)) ?? .withRandomBytes()
		routerHardwareAddress = (persisted?.routerHardwareAddress).flatMap(HardwareAddress.init(persisted:)) ?? .withRandomBytes()

		updateCachedResponses()
	}

	var persisted: PersistedNetworkSettingsV1 {
		.init(
			serviceType: Lossy(serviceType.persisted),
			bonjourName: bonjourName,
			bonjourRole: bonjourRole.rawValue,
			hasDismissedOsWarning: hasDismissedOsWarning,
			reportIpAddressAssignment: reportIpAddressAssignment,
			autojoinHardwareAddresses: autojoinHardwareAddresses.sorted(),
			hardwareAddress: hardwareAddress.persisted,
			routerHardwareAddress: routerHardwareAddress.persisted
		)
	}

	@MainActor
	static var current: NetworkSettings = {
		NetworkSettings(
			persisted: Storage.shared.load(PersistedNetworkSettingsV1.self, from: .network)
		)
	}()

	@MainActor
	static func initIfNeeded() {
		self.current.saveAsCurrent()
	}

	@MainActor
	func set(serviceType: NetworkServiceType) {
		guard self.serviceType != serviceType else {
			return
		}

		self.serviceType = serviceType

		updateCachedResponses()
		saveAsCurrent()

		switch serviceType {
		case .slirp:
			BonjourManager.shared.stop()
		case .bonjour:
			BonjourManager.shared.start()
		}
	}

	@MainActor
	func set(bonjourName: String) {
		self.bonjourName = bonjourName

		saveAsCurrent()
	}

	@MainActor
	func set(bonjourRole: BonjourManager.Role) {
		self.bonjourRole = bonjourRole

		saveAsCurrent()
	}

	@MainActor
	func set(hasDismissedOsWarning: Bool) {
		self.hasDismissedOsWarning = hasDismissedOsWarning

		saveAsCurrent()
	}

	@MainActor
	func set(reportIpAddressAssignment: Bool) {
		self.reportIpAddressAssignment = reportIpAddressAssignment

		saveAsCurrent()
	}

	@MainActor
	func set(autojoinHardwareAddresses: Set<String>) {
		self.autojoinHardwareAddresses = autojoinHardwareAddresses

		saveAsCurrent()
	}

	@MainActor
	private func saveAsCurrent() {
		Storage.shared.save(persisted, at: .network)
	}

	@MainActor
	func updateCachedResponses() {
		NetworkSettingsCachedSettings.serviceType = serviceType
		NetworkSettingsCachedSettings.hardwareAddress = hardwareAddress
		NetworkSettingsCachedSettings.routerHardwareAddress = routerHardwareAddress
	}
}

private extension NetworkServiceType {
	init(persisted: PersistedNetworkSettingsV1.ServiceType) {
		switch persisted {
		case .slirp: self = .slirp
		case .bonjour: self = .bonjour
		}
	}

	var persisted: PersistedNetworkSettingsV1.ServiceType {
		switch self {
		case .slirp: .slirp
		case .bonjour: .bonjour
		}
	}
}

private extension HardwareAddress {
	init?(persisted: PersistedNetworkSettingsV1.Address) {
		guard let byte0 = persisted.byte0, let byte1 = persisted.byte1, let byte2 = persisted.byte2,
			  let byte3 = persisted.byte3, let byte4 = persisted.byte4, let byte5 = persisted.byte5 else {
			return nil
		}
		self.init(byte0, byte1, byte2, byte3, byte4, byte5)
	}

	var persisted: PersistedNetworkSettingsV1.Address {
		.init(byte0: byte0, byte1: byte1, byte2: byte2, byte3: byte3, byte4: byte4, byte5: byte5)
	}
}

class NetworkSettingsCachedSettings {
	nonisolated(unsafe) static var serviceType: NetworkServiceType = .slirp
	nonisolated(unsafe) static var hardwareAddress:
	HardwareAddress?
	nonisolated(unsafe) static var routerHardwareAddress:
	HardwareAddress?
}

@objcMembers
class NetworkSettingsObjCProxy: NSObject {
	static func getNetworkServiceTypeIsBonjour() -> Bool {
		return NetworkSettingsCachedSettings.serviceType == .bonjour
	}

	static func getHardwareAddressData() -> NSData? {
		guard let hardwareAddress = NetworkSettingsCachedSettings.hardwareAddress else {
			return nil
		}
		return NSData(data: hardwareAddress.asData)
	}

	static func getRouterHardwareAddressData() -> NSData? {
		guard let routerHardwareAddress = NetworkSettingsCachedSettings.routerHardwareAddress else {
			return nil
		}
		return NSData(data: routerHardwareAddress.asData)
	}

	static func reportGotIpAddress(_ ipAddress: IpAddress) {
		LocalNotification.send(.gotIpAddress, object: ipAddress)
	}
}
