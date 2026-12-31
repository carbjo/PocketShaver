//
//  PersistedSettingsTests.swift
//  PocketShaverTests
//

import XCTest
@testable import PocketShaver

/// `Fixtures/V1` holds files written by the app before settings had versions.
/// They stand in for the files users have, so never regenerate them: when a file
/// gets a new version, add a folder for it and keep the old one passing.
@MainActor
final class PersistedSettingsTests: XCTestCase {
	private var directory: URL!
	private var storage: Storage!

	override func setUp() async throws {
		directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		storage = Storage(directory: directory)
	}

	override func tearDown() async throws {
		try? FileManager.default.removeItem(at: directory)
	}

	// MARK: - V1 files survive being loaded and saved

	func testMiscellaneous() throws {
		let data = try fixture("miscellaneous")
		let settings = MiscellaneousSettings(persisted: try decode(data))

		XCTAssertEqual(settings.ramInMb, 256)
		XCTAssertEqual(settings.frameRateSetting, .f75hz)
		XCTAssertEqual(settings.cdromSpeedSetting, .x4)
		XCTAssertTrue(settings.twoFingerSteeringEnabled)

		// Newer than the fixture, so it is saved with its default
		var expected = try object(data)
		expected["enableJitIfSkipPreferencesScreenAtLaunch"] = false
		try assertSameJSON(
			PersistedSettingsCoder.encode(settings.persisted),
			JSONSerialization.data(withJSONObject: expected)
		)
	}

	/// Catches a field that is read or written as its default.
	func testMiscellaneousWithEveryToggleFlipped() throws {
		var json = try object(fixture("miscellaneous"))
		for (key, value) in json {
			if let bool = value as? Bool, CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() {
				json[key] = !bool
			}
		}
		json["twoFingerSteeringSetting"] = "off"
		json["enableJitIfSkipPreferencesScreenAtLaunch"] = true
		let data = try JSONSerialization.data(withJSONObject: json)

		let settings = MiscellaneousSettings(persisted: try decode(data))
		try assertSameJSON(PersistedSettingsCoder.encode(settings.persisted), data)
	}

	func testGamepad() throws {
		let data = try fixture("gamepad")
		let persisted: PersistedGamepadSettingsV1 = try decode(data)
		let configurations = try XCTUnwrap(persisted.configurations).map(GamepadConfig.init(persisted:))

		let config = try XCTUnwrap(configurations.last)
		XCTAssertEqual(config.name, "My layout")
		XCTAssertEqual(
			config.getAssignment(for: GamepadButtonPosition(side: .left, row: 1, index: 3)),
			.selectionWheelButton(.init(buttonName: "Wep", assignments: [.sdlKey(.n1), .specialButton(.cmdW)]))
		)

		let saved = PersistedGamepadSettingsV1(
			portraitConfigIndex: persisted.portraitConfigIndex,
			landscapeConfigIndex: persisted.landscapeConfigIndex,
			configurations: configurations.map(\.persisted)
		)
		try assertSameJSON(PersistedSettingsCoder.encode(saved), data)
	}

	func testGamepadThumbnailsKeepTheirNames() throws {
		let persisted: PersistedGamepadSettingsV1 = try decode(fixture("gamepad"))
		let config = GamepadConfig(persisted: try XCTUnwrap(persisted.configurations?.last))
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys]

		XCTAssertEqual(
			GamepadThumbnailCacheKey.stableKey(for: try encoder.encode(config.persisted)),
			"947a9984f2dcbdd1fd646780f8dde433818db5d1197ea5c91bed7983f7a08d6f"
		)
	}

	func testNetwork() throws {
		let data = try fixture("network")
		let settings = NetworkSettings(persisted: try decode(data))
		defer { NetworkSettings.current.updateCachedResponses() }

		XCTAssertEqual(settings.bonjourName, "Test Mac")
		XCTAssertEqual(settings.bonjourRole, .client)
		try assertSameJSON(PersistedSettingsCoder.encode(settings.persisted), data)
	}

	func testInformationConsumption() throws {
		let data = try fixture("informationConsumption")
		let settings = InformationConsumption(persisted: try decode(data))

		XCTAssertTrue(settings.hasReadSetupInstructions)
		try assertSameJSON(PersistedSettingsCoder.encode(settings.persisted), data)
	}

	func testDiskConfig() throws {
		let data = try fixture("diskConfig")
		let persisted: PersistedDiskConfigV1 = try decode(data)

		XCTAssertEqual(persisted.disks?.map(\.filename), ["fixture.dsk", "fixture.iso"])
		try assertSameJSON(PersistedSettingsCoder.encode(persisted), data)
	}

	func testMonitorResolutions() throws {
		let data = try fixture("landscapeResolutions")
		let persisted: PersistedMonitorResolutionsV1 = try decode(data)

		XCTAssertEqual(persisted.options.compactMap(\.value?.resolution?.width), [874, 640, 800, 1024])
		try assertSameJSON(PersistedSettingsCoder.encode(persisted), data)
	}

	/// Renaming an enum case changes its raw value, which would lose the setting.
	func testShippedRawValuesStillResolve() throws {
		let shipped = try XCTUnwrap(object(fixture("rawValues")) as? [String: [String]])
		for value in try XCTUnwrap(shipped["SDLKey"]) {
			XCTAssertNotNil(SDLKey(rawValue: value), value)
		}
		for value in try XCTUnwrap(shipped["SpecialButton"]) {
			XCTAssertNotNil(SpecialButton(rawValue: value), value)
		}

		assertResolve(FrameRateSetting.self, ["f60hz", "f75hz", "f120hz"])
		assertResolve(RelativeMouseModeSetting.self, ["manual", "automatic", "alwaysOn"])
		assertResolve(RelativeMouseModeClickGestureSetting.self, ["off", "tap", "secondFingerClick"])
		assertResolve(RightClickSetting.self, ["control", "command"])
		assertResolve(KeyboardAutoOffsetSetting.self, ["top", "middle", "bottom"])
		assertResolve(GammaRampSetting.self, ["linear", "osDefined"])
		assertResolve(ClipboardSharingSetting.self, ["manual", "automatic"])
		assertResolve(CDROMSpeedSetting.self, ["uncapped", "x2", "x4", "x8"])
		assertResolve(BonjourManager.Role.self, ["host", "client"])
		assertResolve(DiskType.self, ["disk", "cd"])
		assertResolve(GamepadSideButtonLayout.self, [
			"topLeft", "bottomLeft", "topRight", "bottomRight", "fleetingMiddle", "middleLeft", "middleRight"
		])
		assertResolve(MonitorResolutionCategory.self, [
			"pixelAlignedPortrait", "pixelAlignedLandscape", "standardResolution",
			"standardWidthPortrait", "standardHeightLandscape"
		])
	}

	// MARK: - Incomplete and unknown content

	func testMissingSettingsGetDefaultsAndTheRestIsKept() throws {
		var json = try object(fixture("miscellaneous"))
		json["gamepadScrollSpeed"] = nil
		json["cdromSpeedSetting"] = nil
		json["frameRateSetting"] = "f999hz"
		let settings = MiscellaneousSettings(persisted: try decode(JSONSerialization.data(withJSONObject: json)))

		XCTAssertEqual(settings.gamepadScrollSpeed, 1)
		XCTAssertEqual(settings.cdromSpeedSetting, .uncapped)
		XCTAssertEqual(settings.frameRateSetting, .f120hz)
		XCTAssertEqual(settings.ramInMb, 256)
	}

	func testUnknownGamepadButtonsOnlyLoseThemselves() throws {
		let config = try gamepadConfig(mappings: """
			{"position":{"side":{"left":{}},"row":0,"index":0},"assignment":{"key":{"_0":"notAKey"}}},
			{"position":{"side":{"left":{}},"row":0,"index":1},"assignment":{"notAnAssignment":{}}},
			{"position":{"side":{"left":{}},"row":0,"index":2},"assignment":{"key":{"_0":"a"}}}
			""")

		XCTAssertEqual(config.mappings, [
			.init(position: .init(side: .left, row: 0, index: 2), assignment: .key(.a))
		])
	}

	func testGamepadFormatsFromOlderBuilds() throws {
		let config = try gamepadConfig(mappings: """
			{"position":{"side":{"left":{}},"row":1,"index":0},"assignment":{"joystick":{"_0":{"wasd8way":{}}}}},
			{"position":{"side":{"right":{}},"row":0,"index":0},"assignment":{"specialButton":{"_0":2}}}
			""")

		XCTAssertEqual(config.mappings.map(\.assignment), [
			.joystick(.keys(.init(keys: .wasd, directions: .eightWay, size: .regular))),
			.specialButton(.hoverSidewaysToggle)
		])
	}

	// MARK: - Storage

	func testMissingFile() {
		XCTAssertNil(storage.load(ExampleV3.self, from: .miscellaneous))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
	}

	func testUnreadableFileIsKeptAside() throws {
		let broken = Data("{\"name\":\"Q".utf8)
		try write(broken)

		XCTAssertNil(storage.load(ExampleV3.self, from: .miscellaneous))
		storage.save(ExampleV3(names: []), at: .miscellaneous)

		XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("miscellaneous.unreadable")), broken)
		XCTAssertEqual(storage.load(ExampleV3.self, from: .miscellaneous)?.names, [])
	}

	func testFileFromNewerAppIsKeptAside() throws {
		let newer = Data(#"{"version":4,"names":["Quake"]}"#.utf8)
		try write(newer)

		XCTAssertNil(storage.load(ExampleV3.self, from: .miscellaneous))
		XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("miscellaneous.unreadable")), newer)
	}

	// MARK: - Migration

	func testMigratesThroughEveryVersion() throws {
		try write(Data(#"{"name":"Quake"}"#.utf8))
		XCTAssertEqual(storage.load(ExampleV3.self, from: .miscellaneous)?.names, ["Quake"])

		try write(Data(#"{"version":2,"title":"Myst"}"#.utf8))
		XCTAssertEqual(storage.load(ExampleV3.self, from: .miscellaneous)?.names, ["Myst"])
	}

	func testVersionIsWrittenFromVersion2() throws {
		try assertSameJSON(PersistedSettingsCoder.encode(ExampleV1(name: "Quake")), Data(#"{"name":"Quake"}"#.utf8))
		try assertSameJSON(
			PersistedSettingsCoder.encode(ExampleV3(names: ["Quake"])),
			Data(#"{"version":3,"names":["Quake"]}"#.utf8)
		)

		storage.save(ExampleV3(names: ["Quake"]), at: .miscellaneous)
		XCTAssertEqual(storage.load(ExampleV3.self, from: .miscellaneous)?.names, ["Quake"])
	}

	// MARK: - Helpers

	private func fixture(_ name: String) throws -> Data {
		let url = try XCTUnwrap(Bundle(for: Self.self).url(
			forResource: name, withExtension: "json", subdirectory: "Fixtures/V1"
		))
		return try Data(contentsOf: url)
	}

	private func decode<Settings: PersistedSettings>(_ data: Data) throws -> Settings {
		try PersistedSettingsCoder.decode(Settings.self, from: data)
	}

	private func object(_ data: Data) throws -> [String: Any] {
		try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
	}

	private func write(_ data: Data) throws {
		try data.write(to: directory.appendingPathComponent("miscellaneous"))
	}

	private func gamepadConfig(mappings: String) throws -> GamepadConfig {
		let json = #"{"configurations":[{"name":"Test","mappings":["# + mappings + "]}]}"
		let persisted: PersistedGamepadSettingsV1 = try decode(Data(json.utf8))
		return GamepadConfig(persisted: try XCTUnwrap(persisted.configurations?.first))
	}

	private func assertSameJSON(_ lhs: Data, _ rhs: Data, line: UInt = #line) throws {
		let lhs = try JSONSerialization.jsonObject(with: lhs) as? NSObject
		let rhs = try JSONSerialization.jsonObject(with: rhs) as? NSObject
		XCTAssertNotNil(lhs, line: line)
		XCTAssertEqual(lhs, rhs, line: line)
	}

	private func assertResolve<T: RawRepresentable>(_ type: T.Type, _ rawValues: [String]) where T.RawValue == String {
		for rawValue in rawValues {
			XCTAssertNotNil(T(rawValue: rawValue), "\(type).\(rawValue)")
		}
	}
}

private struct ExampleV1: PersistedSettings {
	static let version = 1
	let name: String?
}

private struct ExampleV2: PersistedSettings {
	static let version = 2
	let title: String?

	init(migratingFrom previous: ExampleV1) {
		title = previous.name
	}
}

private struct ExampleV3: PersistedSettings {
	static let version = 3
	let names: [String]?

	init(names: [String]) {
		self.names = names
	}

	init(migratingFrom previous: ExampleV2) {
		names = previous.title.map { [$0] }
	}
}
