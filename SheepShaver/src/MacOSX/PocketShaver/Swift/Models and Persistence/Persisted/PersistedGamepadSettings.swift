//
//  PersistedGamepadSettings.swift
//  PocketShaver
//

/// Case names of the enums here are part of the file format.
struct PersistedGamepadSettingsV1: PersistedSettings {
	static let version = 1

	let portraitConfigIndex: Int?
	let landscapeConfigIndex: Int?
	let configurations: [Config]?

	struct Config: Codable {
		let name: String?
		let mappings: [Lossy<ButtonMapping>]?
		let sideButtonMappings: [Lossy<SideButtonMapping>]?
		let visibilitySetting: Lossy<Visibility>?
	}

	enum Visibility: Codable {
		case both
		case portraitOnly
		case landscapeOnly
	}

	struct ButtonMapping: Codable {
		let position: ButtonPosition?
		let assignment: Assignment?
	}

	struct ButtonPosition: Codable {
		let side: Side?
		let row: Int?
		let index: Int?
	}

	enum Side: Codable {
		case left
		case right
	}

	struct SideButtonMapping: Codable {
		let position: SideButtonPosition?
		let assignment: Assignment?
	}

	struct SideButtonPosition: Codable {
		let layout: String?
		let index: Int?
	}

	enum Assignment: Codable {
		case key(String)
		case specialButton(SpecialButtonName)
		case joystick(Joystick)
		case selectionWheelButton(SelectionWheelButton)
		case gamepadScrollTrackpad
	}

	enum Joystick: Codable {
		case mouse
		case keys(KeysJoystick)

		// Written by builds from before August 2026
		case wasd4way
		case wasd8way
	}

	struct KeysJoystick: Codable {
		let keys: Keys?
		let directions: Directions?
		let size: Size?

		enum Keys: Codable {
			case wasd
			case arrows
		}

		enum Directions: Codable {
			case fourWay
			case eightWay
		}

		enum Size: Codable {
			case regular
			case small
		}
	}

	struct SelectionWheelButton: Codable {
		let buttonName: String?
		let assignments: [Lossy<SelectionWheelAssignment>]?
	}

	enum SelectionWheelAssignment: Codable {
		case sdlKey(String)
		case specialButton(SpecialButtonName)
	}

	/// The raw value of a `SpecialButton`. Builds up to 8 stored a number.
	struct SpecialButtonName: Codable {
		let rawValue: String

		init(rawValue: String) {
			self.rawValue = rawValue
		}

		init(from decoder: Decoder) throws {
			let container = try decoder.singleValueContainer()

			guard let number = try? container.decode(Int.self) else {
				rawValue = try container.decode(String.self)
				return
			}

			switch number {
			case 0: rawValue = "hoverJustAboveToggle"
			case 1: rawValue = "hoverFarAboveToggle"
			case 2: rawValue = "hoverSidewaysToggle"
			case 3: rawValue = "mouseClick"
			default:
				throw DecodingError.dataCorruptedError(
					in: container,
					debugDescription: "Unknown special button \(number)"
				)
			}
		}

		func encode(to encoder: Encoder) throws {
			var container = encoder.singleValueContainer()
			try container.encode(rawValue)
		}
	}
}
