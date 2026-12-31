//
//  PersistedGamepadSettings+Domain.swift
//  PocketShaver
//

private typealias Persisted = PersistedGamepadSettingsV1

// The failable initializers return nil for a button this build can't make sense
// of, which leaves its slot empty and the rest of the layout intact.

extension GamepadConfig {
	convenience init(persisted: PersistedGamepadSettingsV1.Config) {
		self.init(
			name: persisted.name ?? "Saved Layout",
			mappings: (persisted.mappings ?? []).compactMap {
				$0.value.flatMap(GamepadButtonMapping.init(persisted:))
			},
			sideButtonMappings: persisted.sideButtonMappings?.compactMap {
				$0.value.flatMap(GamepadSideButtonMapping.init(persisted:))
			},
			visibilitySetting: (persisted.visibilitySetting?.value).map(GamepadVisibilitySetting.init(persisted:)) ?? .both
		)
	}

	var persisted: PersistedGamepadSettingsV1.Config {
		.init(
			name: name,
			mappings: mappings.map { Lossy($0.persisted) },
			sideButtonMappings: sideButtonMappings?.map { Lossy($0.persisted) },
			visibilitySetting: Lossy(visibilitySetting.persisted)
		)
	}
}

private extension GamepadVisibilitySetting {
	init(persisted: Persisted.Visibility) {
		switch persisted {
		case .both: self = .both
		case .portraitOnly: self = .portraitOnly
		case .landscapeOnly: self = .landscapeOnly
		}
	}

	var persisted: Persisted.Visibility {
		switch self {
		case .both: .both
		case .portraitOnly: .portraitOnly
		case .landscapeOnly: .landscapeOnly
		}
	}
}

private extension GamepadButtonMapping {
	init?(persisted: Persisted.ButtonMapping) {
		guard let side = persisted.position?.side,
			  let row = persisted.position?.row,
			  let index = persisted.position?.index,
			  let assignment = persisted.assignment.flatMap(GamepadButtonAssignment.init(persisted:)) else {
			return nil
		}

		self.init(
			position: .init(side: side == .left ? .left : .right, row: row, index: index),
			assignment: assignment
		)
	}

	var persisted: Persisted.ButtonMapping {
		.init(
			position: .init(
				side: position.side == .left ? .left : .right,
				row: position.row,
				index: position.index
			),
			assignment: assignment.persisted
		)
	}
}

private extension GamepadSideButtonMapping {
	init?(persisted: Persisted.SideButtonMapping) {
		guard let layout = GamepadSideButtonLayout(persisted: persisted.position?.layout),
			  let index = persisted.position?.index,
			  let assignment = persisted.assignment.flatMap(GamepadButtonAssignment.init(persisted:)) else {
			return nil
		}

		self.init(position: .init(layout: layout, index: index), assignment: assignment)
	}

	var persisted: Persisted.SideButtonMapping {
		.init(
			position: .init(layout: position.layout.rawValue, index: position.index),
			assignment: assignment.persisted
		)
	}
}

private extension GamepadButtonAssignment {
	init?(persisted: Persisted.Assignment) {
		switch persisted {
		case .key(let rawValue):
			guard let key = SDLKey(rawValue: rawValue) else { return nil }
			self = .key(key)
		case .specialButton(let name):
			guard let specialButton = SpecialButton(rawValue: name.rawValue) else { return nil }
			self = .specialButton(specialButton)
		case .joystick(let joystick):
			guard let config = JoystickConfig(persisted: joystick) else { return nil }
			self = .joystick(config)
		case .selectionWheelButton(let button):
			self = .selectionWheelButton(.init(persisted: button))
		case .gamepadScrollTrackpad:
			self = .gamepadScrollTrackpad
		}
	}

	var persisted: Persisted.Assignment {
		switch self {
		case .key(let key): .key(key.rawValue)
		case .specialButton(let specialButton): .specialButton(.init(rawValue: specialButton.rawValue))
		case .joystick(let config): .joystick(config.persisted)
		case .selectionWheelButton(let config): .selectionWheelButton(config.persisted)
		case .gamepadScrollTrackpad: .gamepadScrollTrackpad
		}
	}
}

private extension JoystickConfig {
	init?(persisted: Persisted.Joystick) {
		switch persisted {
		case .mouse:
			self = .mouse
		case .keys(let keysJoystick):
			guard let config = KeysJoystickConfig(persisted: keysJoystick) else { return nil }
			self = .keys(config)
		case .wasd4way:
			self = .keys(.init(keys: .wasd, directions: .fourWay, size: .regular))
		case .wasd8way:
			self = .keys(.init(keys: .wasd, directions: .eightWay, size: .regular))
		}
	}

	var persisted: Persisted.Joystick {
		switch self {
		case .mouse: .mouse
		case .keys(let config): .keys(config.persisted)
		}
	}
}

private extension KeysJoystickConfig {
	init?(persisted: Persisted.KeysJoystick) {
		guard let keys = persisted.keys else {
			return nil
		}

		self.init(
			keys: keys == .wasd ? .wasd : .arrows,
			directions: persisted.directions == .fourWay ? .fourWay : .eightWay,
			size: persisted.size == .small ? .small : .regular
		)
	}

	var persisted: Persisted.KeysJoystick {
		.init(
			keys: keys == .wasd ? .wasd : .arrows,
			directions: directions == .fourWay ? .fourWay : .eightWay,
			size: size == .small ? .small : .regular
		)
	}
}

private extension SelectionWheelButtonConfig {
	init(persisted: Persisted.SelectionWheelButton) {
		self.init(
			buttonName: persisted.buttonName ?? "",
			assignments: (persisted.assignments ?? []).compactMap {
				$0.value.flatMap(SelectionWheelButtonAssignment.init(persisted:))
			}
		)
	}

	var persisted: Persisted.SelectionWheelButton {
		.init(buttonName: buttonName, assignments: assignments.map { Lossy($0.persisted) })
	}
}

private extension SelectionWheelButtonAssignment {
	init?(persisted: Persisted.SelectionWheelAssignment) {
		switch persisted {
		case .sdlKey(let rawValue):
			guard let key = SDLKey(rawValue: rawValue) else { return nil }
			self = .sdlKey(key)
		case .specialButton(let name):
			guard let specialButton = SpecialButton(rawValue: name.rawValue) else { return nil }
			self = .specialButton(specialButton)
		}
	}

	var persisted: Persisted.SelectionWheelAssignment {
		switch self {
		case .sdlKey(let key): .sdlKey(key.rawValue)
		case .specialButton(let specialButton): .specialButton(.init(rawValue: specialButton.rawValue))
		}
	}
}
