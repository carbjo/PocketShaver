//
//  HiddenInputFieldDelegate.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-14.
//

import UIKit

struct HiddenInputFieldOutput {
	let key: SDLKey
	let withShift: Bool
	let keyboard: Keyboard?
	/// Set when the character was mapped by the guest's own layout (German): then this is
	/// the key to press, and `key` is not used.
	var mac: MacKeystroke? = nil

	var value: Int {
		key.value(for: keyboard ?? .en)
	}
}

class HiddenInputFieldDelegate: NSObject, UITextFieldDelegate {
	var didInputSDLKey: ((HiddenInputFieldOutput) -> Void)?
	var willEndEditing: (() -> Void)?

	func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
		handleInput(string, from: textField)

		textField.text = "  " // Needed so that it is always possible to backspace

		return true
	}

	private func handleInput(_ string: String, from textField: UITextField) {
		guard UIDevice.deviceType != .mac else {
			// Actual key input since will already be handle in SDL event pump in video_sdl2.cpp
			return
		}

		// The input mode's language; some input sources report none, so fall back to the device's.
		let keyboard = Keyboard(language: textField.textInputMode?.primaryLanguage)
			?? Keyboard(language: Locale.preferredLanguages.first)

		if let key = sdlKey(for: string, keyboard: keyboard) {
			Task { @MainActor [weak self] in
				self?.didInputSDLKey?(key)
			}
		} else {
			print("Could not find SDLKey for \(string)")
		}
	}

	private func sdlKey(for str: String, keyboard: Keyboard?) -> HiddenInputFieldOutput? {
		if keyboard == .de, str.count == 1, let char = str.first,
		   let stroke = GermanMacLayout.keystroke(for: char) {
			return .init(key: .space, withShift: stroke.shift, keyboard: .de, mac: stroke)
		}

		let key: SDLKey
		switch str {
		case "a": key = .a
		case "b": key = .b
		case "c": key = .c
		case "d": key = .d
		case "e": key = .e
		case "f": key = .f
		case "g": key = .g
		case "h": key = .h
		case "i": key = .i
		case "j": key = .j
		case "k": key = .k
		case "l": key = .l
		case "m": key = .m
		case "n": key = .n
		case "o": key = .o
		case "p": key = .p
		case "q": key = .q
		case "r": key = .r
		case "s": key = .s
		case "t": key = .t
		case "u": key = .u
		case "v": key = .v
		case "w": key = .w
		case "x": key = .x
		case "y": key = .y
		case "z": key = .z
		case "A": key = .a
		case "B": key = .b
		case "C": key = .c
		case "D": key = .d
		case "E": key = .e
		case "F": key = .f
		case "G": key = .g
		case "H": key = .h
		case "I": key = .i
		case "J": key = .j
		case "K": key = .k
		case "L": key = .l
		case "M": key = .m
		case "N": key = .n
		case "O": key = .o
		case "P": key = .p
		case "Q": key = .q
		case "R": key = .r
		case "S": key = .s
		case "T": key = .t
		case "U": key = .u
		case "V": key = .v
		case "W": key = .w
		case "X": key = .x
		case "Y": key = .y
		case "Z": key = .z
		case "1": key = .n1
		case "2": key = .n2
		case "3": key = .n3
		case "4": key = .n4
		case "5": key = .n5
		case "6": key = .n6
		case "7": key = .n7
		case "8": key = .n8
		case "9": key = .n9
		case "0": key = .n0
		case " ": key = .space
		case "\n": key = .enter
		case "": key = .backspace
		case "+": key = .kpPlus
		case "-": key = .minus
		case "=": key = .equals
		case "[": key = .leftsquarebracket
		case "]": key = .rightsquarebracket
		case "/": key = .slash
		case "\\": key = .backslash
		case ";": key = .semicolon
		case ".": key = .period
		case ",": key = .comma
		case "*": key = .kpMultiply
		case "'": key = .quote
		case "`": key = .backquote
		case "å": key = .å
		case "ä": key = .ä
		case "ö": key = .ö
		case "Å": key = .å
		case "Ä": key = .ä
		case "Ö": key = .ö
		case "<": key = .lessThan
		default:
			return nil
		}

		let capitalLetters = "ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ"
		let withShift = capitalLetters.contains(str)

		return .init(key: key, withShift: withShift, keyboard: keyboard)
	}

	func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
		UIView.animate(withDuration: 0.2) {
			textField.inputAccessoryView?.alpha = 1
		}
		return true
	}

	func textFieldShouldEndEditing(_ textField: UITextField) -> Bool {
		if (textField as? HiddenInputField)?.isReacquiringKeyboard == true {
			return true
		}

		UIView.animate(withDuration: 0.2) {
			textField.inputAccessoryView?.alpha = 0
		}
		willEndEditing?()
		return true
	}
}
