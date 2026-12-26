//
//  PersistedSettings.swift
//  PocketShaver
//

import Foundation

/// The on-disk shape of one settings file, separate from the domain object the
/// app works with.
///
/// Rules that keep users' files readable:
/// - Every field is optional. The domain object supplies the default when a
///   field is missing, so adding a setting is one more optional field.
/// - A shipped version only ever gains optional fields. Renaming a field, or
///   changing its type or meaning, takes a new version whose `Previous` is the
///   old one, converting in `init(migratingFrom:)`.
/// - Domain enums are stored as their raw value. A shipped raw value must keep
///   resolving: when renaming a case, give it the old raw value explicitly.
protocol PersistedSettings: Codable {
	associatedtype Previous: PersistedSettings

	static var version: Int { get }

	init(migratingFrom previous: Previous)
}

/// The `Previous` of a first version.
enum NoPreviousVersion: PersistedSettings {
	static let version = 0

	init(migratingFrom previous: NoPreviousVersion) {
		self = previous
	}

	init(from decoder: Decoder) throws {
		throw DecodingError.dataCorrupted(
			.init(codingPath: decoder.codingPath, debugDescription: "No such settings version")
		)
	}

	func encode(to encoder: Encoder) throws {}
}

extension PersistedSettings where Previous == NoPreviousVersion {
	init(migratingFrom previous: NoPreviousVersion) {
		switch previous {}
	}
}

/// A value that decodes to nil if it isn't recognised, instead of failing the
/// file it is part of.
struct Lossy<Value: Codable>: Codable {
	let value: Value?

	init(_ value: Value?) {
		self.value = value
	}

	init(from decoder: Decoder) throws {
		value = try? Value(from: decoder)
	}

	func encode(to encoder: Encoder) throws {
		var container = encoder.singleValueContainer()
		try container.encode(value)
	}
}

extension RawRepresentable where RawValue == String {
	/// Nil if the stored raw value is missing or isn't recognised.
	init?(persisted rawValue: String?) {
		guard let rawValue else {
			return nil
		}
		self.init(rawValue: rawValue)
	}
}

/// Converts settings to and from file data, migrating older versions.
///
/// The version is stored as a `version` key beside the settings' own keys. Files
/// without one are version 1, which is what every file was before versions
/// existed. Version 1 is still written without it, so those builds can read it.
enum PersistedSettingsCoder {
	enum CoderError: Error {
		case fileIsNewerThanApp(fileVersion: Int)
	}

	private struct VersionHeader: Codable {
		let version: Int?
	}

	private struct VersionedFile<Settings: PersistedSettings>: Encodable {
		let settings: Settings

		func encode(to encoder: Encoder) throws {
			try settings.encode(to: encoder)
			if Settings.version > 1 {
				try VersionHeader(version: Settings.version).encode(to: encoder)
			}
		}
	}

	static func encode<Settings: PersistedSettings>(_ settings: Settings) throws -> Data {
		try JSONEncoder().encode(VersionedFile(settings: settings))
	}

	static func decode<Settings: PersistedSettings>(_ type: Settings.Type, from data: Data) throws -> Settings {
		// Fails for files that aren't JSON objects, such as the resolution
		// lists. Those have no version, and broken files fail again below.
		let header = try? JSONDecoder().decode(VersionHeader.self, from: data)
		let fileVersion = header?.version ?? 1

		guard fileVersion <= Settings.version else {
			throw CoderError.fileIsNewerThanApp(fileVersion: fileVersion)
		}
		return try decode(type, from: data, fileVersion: fileVersion)
	}

	private static func decode<Settings: PersistedSettings>(
		_ type: Settings.Type,
		from data: Data,
		fileVersion: Int
	) throws -> Settings {
		if fileVersion < Settings.version {
			let previous = try decode(Settings.Previous.self, from: data, fileVersion: fileVersion)
			return Settings(migratingFrom: previous)
		}
		return try JSONDecoder().decode(Settings.self, from: data)
	}
}
