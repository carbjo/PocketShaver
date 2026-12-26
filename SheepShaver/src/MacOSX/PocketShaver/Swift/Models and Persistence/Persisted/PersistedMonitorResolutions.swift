//
//  PersistedMonitorResolutions.swift
//  PocketShaver
//

/// Stored as a plain JSON array, which has no room for a version. A version 2
/// has to be a JSON object.
struct PersistedMonitorResolutionsV1: PersistedSettings {
	static let version = 1

	let options: [Lossy<Option>]

	init(options: [Lossy<Option>]) {
		self.options = options
	}

	init(from decoder: Decoder) throws {
		options = try [Lossy<Option>](from: decoder)
	}

	func encode(to encoder: Encoder) throws {
		try options.encode(to: encoder)
	}

	struct Option: Codable {
		let category: String?
		let resolution: Resolution?
		let auxillaryInformation: String?
	}

	struct Resolution: Codable {
		let width: Int?
		let height: Int?
	}
}
