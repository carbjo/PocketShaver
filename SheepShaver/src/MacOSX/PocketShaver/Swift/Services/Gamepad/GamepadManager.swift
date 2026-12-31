//
//  GamepadManager.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-02-09.
//

import UIKit
import Combine

class GamepadConfig {
	private(set) var name: String
	private(set) var mappings: [GamepadButtonMapping]
	private(set) var sideButtonMappings: [GamepadSideButtonMapping]?
	private(set) var visibilitySetting: GamepadVisibilitySetting


	func getAssignment(for position: GamepadButtonPosition) -> GamepadButtonAssignment? {
		mappings.first(where: { $0.position == position })?.assignment
	}

	func getAssignment(for position: GamepadSideButtonPosition) -> GamepadButtonAssignment? {
		sideButtonMappings?.first(where: { $0.position == position })?.assignment
	}

	// MARK: Main buttons

	@MainActor
	func replace(with key: SDLKey, at position: GamepadButtonPosition) {
		removeAssignment(at: position)
		mappings.append(.init(position: position, assignment: .key(key)))

		saveChanges()
	}

	@MainActor
	func replace(with specialButton: SpecialButton, at position: GamepadButtonPosition) {
		removeAssignment(at: position)
		mappings.append(.init(position: position, assignment: .specialButton(specialButton)))

		saveChanges()
	}

	@MainActor
	func replace(with joystickConfig: JoystickConfig, at position: GamepadButtonPosition) throws {
		if !joystickConfig.isSmallSize {
			guard position.row != 0 else {
				throw GamepadConfigError.joystickAtBottomRow
			}
			if position.side == .right {
				guard position.index > 0 else {
					throw GamepadConfigError.joystickAtRightEdge
				}
			}
			let indexToTheRight = position.side == .left ? 1 : -1
			guard mappings.firstIndex(where: { $0.position == .init(side: position.side, row: position.row - 1, index: position.index) }) == nil,
				  mappings.firstIndex(where: { $0.position == .init(side: position.side, row: position.row, index: position.index + indexToTheRight) }) == nil,
				  mappings.firstIndex(where: { $0.position == .init(side: position.side, row: position.row - 1, index: position.index + indexToTheRight) }) == nil else {
				throw GamepadConfigError.joystickHasNoLayoutSpace
			}
		}

		removeAssignment(at: position)
		mappings.append(.init(position: position, assignment: .joystick(joystickConfig)))

		saveChanges()
	}

	@MainActor
	func replace(with selectionWheelButtonConfig: SelectionWheelButtonConfig, at position: GamepadButtonPosition) {
		removeAssignment(at: position)
		mappings.append(.init(position: position, assignment: .selectionWheelButton(selectionWheelButtonConfig)))

		saveChanges()
	}

	@MainActor
	func replaceWithScrollTrackpad(at position: GamepadButtonPosition) {
		removeAssignment(at: position)
		mappings.append(.init(position: position, assignment: .gamepadScrollTrackpad))

		saveChanges()
	}

	@MainActor
	func removeAssignment(at position: GamepadButtonPosition) {
		if let oldIndex = mappings.firstIndex(where: { $0.position == position }) {
			mappings.remove(at: oldIndex)
		}

		saveChanges()
	}

	// MARK: Side buttons

	@MainActor
	func replace(with key: SDLKey, at position: GamepadSideButtonPosition) {
		removeAssignment(at: position)
		if sideButtonMappings == nil {
			sideButtonMappings = []
		}
		sideButtonMappings!.append(.init(position: position, assignment: .key(key)))

		saveChanges()
	}

	@MainActor
	func replace(with specialButton: SpecialButton, at position: GamepadSideButtonPosition) {
		removeAssignment(at: position)
		if sideButtonMappings == nil {
			sideButtonMappings = []
		}
		sideButtonMappings!.append(.init(position: position, assignment: .specialButton(specialButton)))

		saveChanges()
	}

	@MainActor
	func replaceWithScrollTrackpad(at position: GamepadSideButtonPosition) {
		removeAssignment(at: position)
		if sideButtonMappings == nil {
			sideButtonMappings = []
		}
		sideButtonMappings!.append(.init(position: position, assignment: .gamepadScrollTrackpad))

		saveChanges()
	}

	@MainActor
	func removeAssignment(at position: GamepadSideButtonPosition) {
		guard let sideButtonMappings else {
			return
		}

		if let oldIndex = sideButtonMappings.firstIndex(where: { $0.position == position }) {
			self.sideButtonMappings!.remove(at: oldIndex)
		}

		saveChanges()
	}

	// MARK: Config

	@MainActor
	func set(name: String) {
		self.name = name

		saveChanges()
	}

	@MainActor
	func set(visibilitySetting: GamepadVisibilitySetting) {
		self.visibilitySetting = visibilitySetting

		GamepadManager.shared.updateIndicesForVisibility()
	}

	@MainActor
	func updateSlotPositionsIfNeeded() -> Bool {
		guard let sideButtonMappings else {
			// Nothing needs updating
			return false
		}

		var didPerformChanges = false

		for layout in GamepadSideButtonLayout.allCases {
			let firstIndexPosition = GamepadSideButtonPosition(
				layout: layout,
				index: 0
			)
			let secondIndexPosition = GamepadSideButtonPosition(
				layout: layout,
				index: 1
			)
			if let secondIndex = sideButtonMappings.firstIndex(where: { $0.position == secondIndexPosition }),
			   sideButtonMappings.firstIndex(where: { $0.position == firstIndexPosition }) == nil {
				let assignment = sideButtonMappings[secondIndex].assignment
				removeAssignment(at: secondIndexPosition)

				let newMapping = GamepadSideButtonMapping(
					position: firstIndexPosition,
					assignment: assignment
				)
				self.sideButtonMappings!.append(newMapping)

				didPerformChanges = true
			}
		}

		return didPerformChanges
	}

	@MainActor
	func saveAsCurrent() {
		GamepadManager.shared.setAsCurrentConfig(self)
	}

	@MainActor
	private func saveChanges() {
		if name == Self.emptyLayout.name {
			name = "Saved Layout"
		}

		GamepadManager.shared.save(self)
	}

	init(
		name: String,
		mappings: [GamepadButtonMapping],
		sideButtonMappings: [GamepadSideButtonMapping]? = nil,
		visibilitySetting: GamepadVisibilitySetting
	) {
		self.name = name
		self.mappings = mappings
		self.sideButtonMappings = sideButtonMappings
		self.visibilitySetting = visibilitySetting
	}
}

private class GamepadSettings {
	var portraitConfigIndex: Int
	var landscapeConfigIndex: Int
	var configurations: [GamepadConfig]

	@MainActor
	init(persisted: PersistedGamepadSettingsV1? = nil) {
		portraitConfigIndex = persisted?.portraitConfigIndex ?? 0
		landscapeConfigIndex = persisted?.landscapeConfigIndex ?? 0
		configurations = persisted?.configurations?.map(GamepadConfig.init(persisted:)) ?? Self.exampleConfigurations
	}

	var persisted: PersistedGamepadSettingsV1 {
		.init(
			portraitConfigIndex: portraitConfigIndex,
			landscapeConfigIndex: landscapeConfigIndex,
			configurations: configurations.map(\.persisted)
		)
	}

	@MainActor
	private static var exampleConfigurations: [GamepadConfig] {
		switch SideButtonAvailability.value {
		case .none:
			return [
				.exampleArcadeGameLayout,
				.exampleFpsGameLayout
			]
		case .single:
			return [
				.exampleArcadeGameSideButtonLayout,
				.exampleRpgGameSingleSideButtonLayout
			]
		case .double:
			return [
				.exampleArcadeGameSideButtonLayout,
				.exampleRpgGameDoubleSideButtonLayout,
				.exampleFpsGameDoubleSideButtonLayout,
				.exampleRtsGameDoubleSideButtonLayout
			]
		}
	}

	@MainActor
	func saveAsCurrent() {
		Storage.shared.save(persisted, at: .gamepad)
	}
}

@MainActor
class GamepadManager {

	enum Changes {
		case layoutsDidUpdate
	}

	static let shared = GamepadManager()

	let changeSubject = PassthroughSubject<Changes, Never>()

	private var beginningEmptyLayoutConfig = GamepadConfig.emptyLayout
	private var endEmptyLayoutConfig = GamepadConfig.emptyLayout

	private lazy var settings: GamepadSettings = {
		GamepadSettings(persisted: Storage.shared.load(PersistedGamepadSettingsV1.self, from: .gamepad))
	}()

	private var portraitConfig: GamepadConfig {
		if settings.portraitConfigIndex < 0 {
			return beginningEmptyLayoutConfig
		} else if settings.portraitConfigIndex >= settings.configurations.count {
			return endEmptyLayoutConfig
		} else {
			return settings.configurations[settings.portraitConfigIndex]
		}
	}

	private var landscapeConfig: GamepadConfig {
		if settings.landscapeConfigIndex < 0 {
			return beginningEmptyLayoutConfig
		} else if settings.landscapeConfigIndex >= settings.configurations.count {
			return endEmptyLayoutConfig
		} else {
			return settings.configurations[settings.landscapeConfigIndex]
		}
	}

	var config: GamepadConfig {
		if UIScreen.isPortraitMode {
			portraitConfig
		} else {
			landscapeConfig
		}
	}

	var nextConfig: GamepadConfig {
		if UIScreen.isPortraitMode {
			return savedConfigAfterIndexMatching(settings.portraitConfigIndex) { config in
				config.visibilitySetting != .landscapeOnly
			} ?? endEmptyLayoutConfig
		} else {
			return savedConfigAfterIndexMatching(settings.landscapeConfigIndex) { config in
				config.visibilitySetting != .portraitOnly
			} ?? endEmptyLayoutConfig
		}
	}

	var previousConfig: GamepadConfig {
		if UIScreen.isPortraitMode {
			return savedConfigBeforeIndexMatching(settings.portraitConfigIndex) { config in
				config.visibilitySetting != .landscapeOnly
			} ?? beginningEmptyLayoutConfig
		} else {
			return savedConfigBeforeIndexMatching(settings.landscapeConfigIndex) { config in
				config.visibilitySetting != .portraitOnly
			} ?? beginningEmptyLayoutConfig
		}
	}

	var allConfigs: [GamepadConfig] {
		settings.configurations
	}

	func move(from: Int, to: Int) {
		modifyAndRetainIndices {
			let entry = settings.configurations.remove(at: from)
			settings.configurations.insert(entry, at: to)
		}

		saveChanges()
	}

	func remove(at index: Int) {
		modifyAndRetainIndices {
			settings.configurations.remove(at: index)
		}

		saveChanges()
	}

	func updateIndicesForVisibility() {
		let currentProfileConfig = settings.configurations[settings.portraitConfigIndex]
		let currentLandscapeConfig = settings.configurations[settings.landscapeConfigIndex]

		if currentProfileConfig.visibilitySetting == .landscapeOnly {
			let matchFunction: ((GamepadConfig) -> Bool) = { config in
				config.visibilitySetting == .both || config.visibilitySetting == .portraitOnly
			}
			if let validConfigBefore = savedConfigBeforeIndexMatching(settings.portraitConfigIndex, matchFunction: matchFunction) {
				settings.portraitConfigIndex = settings.configurations.firstIndex(where: { $0 === validConfigBefore })!
			} else if let validConfigAfter = savedConfigAfterIndexMatching(settings.portraitConfigIndex, matchFunction: matchFunction) {
				settings.portraitConfigIndex = settings.configurations.firstIndex(where: { $0 === validConfigAfter })!
			} else {
				settings.portraitConfigIndex = -1
			}
		}

		if currentLandscapeConfig.visibilitySetting == .portraitOnly {
			let matchFunction: ((GamepadConfig) -> Bool) = { config in
				config.visibilitySetting == .both || config.visibilitySetting == .landscapeOnly
			}
			if let validConfigBefore = savedConfigBeforeIndexMatching(settings.landscapeConfigIndex, matchFunction: matchFunction) {
				settings.landscapeConfigIndex = settings.configurations.firstIndex(where: { $0 === validConfigBefore })!
			} else if let validConfigAfter = savedConfigAfterIndexMatching(settings.landscapeConfigIndex, matchFunction: matchFunction) {
				settings.landscapeConfigIndex = settings.configurations.firstIndex(where: { $0 === validConfigAfter })!
			} else {
				settings.landscapeConfigIndex = -1
			}
		}

		saveChanges()
	}

	fileprivate func save(_ config: GamepadConfig) {
		if config === beginningEmptyLayoutConfig {
			modifyAndRetainIndices {
				settings.configurations.insert(beginningEmptyLayoutConfig, at: 0)
				beginningEmptyLayoutConfig = GamepadConfig.emptyLayout
			}

			GamepadThumbnailCache.shared.register(newConfig: config)
		} else if config === endEmptyLayoutConfig {
			modifyAndRetainIndices {
				settings.configurations.append(endEmptyLayoutConfig)
				endEmptyLayoutConfig = GamepadConfig.emptyLayout
			}

			GamepadThumbnailCache.shared.register(newConfig: config)
		} else {
			guard let index = settings.configurations.firstIndex(where: { $0 === config }) else {
				assert(false) // Should never happen
				return
			}

			var oldConfig: GamepadConfig? = nil
			if let oldConfigurations = Storage.shared.load(PersistedGamepadSettingsV1.self, from: .gamepad)?.configurations,
			   index < oldConfigurations.count {
				oldConfig = GamepadConfig(persisted: oldConfigurations[index])
			}

			GamepadThumbnailCache.shared.register(
				oldConfig: oldConfig,
				newConfig: config
			)
		}

		saveChanges()
	}

	private func saveChanges() {
		settings.saveAsCurrent()

		changeSubject.send(.layoutsDidUpdate)
	}

	fileprivate func setAsCurrentConfig(_ config: GamepadConfig) {
		let index: Int
		if config === beginningEmptyLayoutConfig {
			index = -1
		} else if config === endEmptyLayoutConfig {
			index = settings.configurations.count
		} else if let configurationArrayIndex = settings.configurations.firstIndex(where: { $0 === config }) {
			index = configurationArrayIndex
		} else {
			assert(false) // Should never happen
			return
		}

		if UIScreen.isPortraitMode {
			settings.portraitConfigIndex = index
		} else {
			settings.landscapeConfigIndex = index
		}

		saveChanges()
	}

	private func savedConfigBeforeIndexMatching(_ referenceIndex: Int, matchFunction: ((GamepadConfig) -> Bool)) -> GamepadConfig? {
		for index in stride(from: referenceIndex - 1, to: -1, by: -1) {
			let config = settings.configurations[index]
			if matchFunction(config) {
				return config
			}
		}
		return nil
	}

	private func savedConfigAfterIndexMatching(_ referenceIndex: Int, matchFunction: ((GamepadConfig) -> Bool)) -> GamepadConfig? {
		for index in stride(from: referenceIndex + 1, to: settings.configurations.count, by: 1) {
			let config = settings.configurations[index]
			if matchFunction(config) {
				return config
			}
		}
		return nil
	}

	private func isExampleConfig(_ config: GamepadConfig) -> Bool {
		config === beginningEmptyLayoutConfig || config === endEmptyLayoutConfig
	}

	private func modifyAndRetainIndices(_ block: () -> Void) {
		let portraitConfig = portraitConfig
		let landscapeConfig = landscapeConfig

		block()

		if !isExampleConfig(portraitConfig),
		let newPortraitConfigIndex = settings.configurations.firstIndex(where: { $0 === portraitConfig }) {
			settings.portraitConfigIndex = newPortraitConfigIndex
		}

		if !isExampleConfig(landscapeConfig),
		   let newLandscapeConfigIndex = settings.configurations.firstIndex(where: { $0 === landscapeConfig }) {
			settings.landscapeConfigIndex = newLandscapeConfigIndex
		}
	}
}

fileprivate enum SideButtonAvailability {
	case none
	case single
	case double

	@MainActor
	static var value: Self {
		let isSideButtonLayoutSupported = UIScreen.hasNotch && !UIDevice.isIPadIdiom
		if isSideButtonLayoutSupported {
			let hasDoubleSlots = GamepadSideButtonLayout.layoutBasis.numberOfSlots > 1
			return hasDoubleSlots ? .double : .single
		} else {
			return .none
		}
	}
}

extension GamepadConfig: Hashable {
	func hash(into hasher: inout Hasher) {
		hasher.combine(name)
		hasher.combine(mappings)
		hasher.combine(sideButtonMappings)
		hasher.combine(visibilitySetting)
	}
	
	static func == (lhs: GamepadConfig, rhs: GamepadConfig) -> Bool {
		lhs.name == rhs.name &&
		lhs.mappings == rhs.mappings &&
		lhs.sideButtonMappings == rhs.sideButtonMappings &&
		lhs.visibilitySetting == rhs.visibilitySetting
	}
}
