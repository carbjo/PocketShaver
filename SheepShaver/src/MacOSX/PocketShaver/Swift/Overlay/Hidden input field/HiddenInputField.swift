//
//  HiddenInputField.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-28.
//

import UIKit

class HiddenInputField: UITextField {
	private var lastKeyboardRect: CGRect?

	private var hardwareKeyboardCheck: DispatchWorkItem?

	private weak var keyboardScreen: UIScreen?

	private(set) var isReacquiringKeyboard = false

	init(
		inputInteractionModel: InputInteractionModel,
		didTapClipboardHostToGuestButton: @escaping (() -> Void),
		didTapClipboardGuestToHostButton: @escaping (() -> Void),
		didTapPreferencesButton: @escaping (() -> Void),
		didTapDismissKeyboardButton: @escaping (() -> Void),
		hiddenInputFieldDelegate: HiddenInputFieldDelegate
	) {
		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false
		autocapitalizationType = .none
		text = " "
		autocorrectionType = .no
		spellCheckingType = .no
		isHidden = true
		delegate = hiddenInputFieldDelegate
		let accessoryView = HiddenInputFieldKeyboardAccessoryView(
			inputInteractionModel: inputInteractionModel,
			didTapClipboardHostToGuestButton: didTapClipboardHostToGuestButton,
			didTapClipboardGuestToHostButton: didTapClipboardGuestToHostButton,
			didTapPreferencesButton: didTapPreferencesButton,
			didTapDismissKeyboardButton: didTapDismissKeyboardButton
		)
		if UIDevice.deviceType != .mac {
			inputAccessoryView = accessoryView
		}
	}
	
	required init?(coder: NSCoder) { fatalError() }

	func reportKeyboardWillChangePosition(_ keyboardRect: CGRect) {
		guard let inputAccessoryView,
			  keyboardRect != lastKeyboardRect else {
			return
		}

		if !isDocked(keyboardRect) {
			// To avoid the user seing a jumping special key bar. Will be faded in again.
			inputAccessoryView.alpha = 0
		} else if keyboardRect.height < 80 {
			// To prevent displaying software keyboard when using hardware keyboard. Will not be faded in again.
			inputAccessoryView.alpha = 0
		}
	}

	func reportKeyboardDidChangePosition(_ keyboardRect: CGRect) {
		lastKeyboardRect = keyboardRect

		guard keyboardRect.height > 80 else {
			scheduleHardwareKeyboardCheck()
			return
		}

		cancelHardwareKeyboardCheck()

		guard let inputAccessoryView else {
			return
		}

		var frame = inputAccessoryView.frame

		if #available(iOS 26.0, *) {
			frame.origin.y = 0
		} else if #available(iOS 17.0, *) {
			// Addresses a bug on iOS 17 and 18 where the inputAccessoryView would hide underneath the keyboard when not docked on iPad
			frame.origin.y = isDocked(keyboardRect) ? 0 : -52
		} else {
			// Bug not present on iOS 15 and 16
			frame.origin.y = 0
		}

		inputAccessoryView.frame = frame

		UIView.animate(withDuration: 0.2) {
			inputAccessoryView.alpha = 1
		}
	}

	// iPhone Duo briefly collapses the keyboard when it moves to another screen, so delay check
	private func scheduleHardwareKeyboardCheck() {
		hardwareKeyboardCheck?.cancel()

		let check = DispatchWorkItem { [weak self] in
			guard let self else { return }
			hardwareKeyboardCheck = nil

			guard isFirstResponder,
				  let lastKeyboardRect,
				  lastKeyboardRect.height <= 80 else {
				return
			}

			if hasMovedToAnotherScreen {
				// Collapsed by the move to another screen, not by a hardware keyboard.
				reacquireKeyboard()
				return
			}

			LocalNotification.send(.enteredKeyboardModeWhileUsingHardwareKeyboard)
		}
		hardwareKeyboardCheck = check
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
	}

	private func cancelHardwareKeyboardCheck() {
		hardwareKeyboardCheck?.cancel()
		hardwareKeyboardCheck = nil
	}

	override func becomeFirstResponder() -> Bool {
		let didBecomeFirstResponder = super.becomeFirstResponder()
		if didBecomeFirstResponder {
			keyboardScreen = currentScreen
		}
		return didBecomeFirstResponder
	}

	var hasMovedToAnotherScreen: Bool {
		guard let keyboardScreen else {
			return false
		}
		return keyboardScreen !== currentScreen
	}

	func reacquireKeyboard() {
		// Frames reported during the move don't describe the keyboard about to be brought up.
		cancelHardwareKeyboardCheck()
		lastKeyboardRect = nil

		if isFirstResponder {
			isReacquiringKeyboard = true
			_ = resignFirstResponder()
			isReacquiringKeyboard = false
		}
		_ = becomeFirstResponder()
	}

	private var currentScreen: UIScreen {
		window?.windowScene?.screen ?? UIScreen.hostScreen
	}

	/// Keyboard frames are in the coordinates of the screen the keyboard is shown on.
	/// That is not necessarily `UIScreen.main`: on the unfolded iPhone Duo, `main` is
	/// the cover screen while the app (and keyboard) is on the inner screen.
	private func isDocked(_ keyboardRect: CGRect) -> Bool {
		return keyboardRect.maxY == currentScreen.bounds.height
	}
}
