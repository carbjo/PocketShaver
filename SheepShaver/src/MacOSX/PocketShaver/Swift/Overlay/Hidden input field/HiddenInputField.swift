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

	private let accessoryView: HiddenInputFieldKeyboardAccessoryView

	/// Set while the accessory view is placed in a view of ours, instead of by iOS.
	private weak var accessoryContainer: UIView?
	private var accessoryConstraints = [NSLayoutConstraint]()
	private var hasMovedAccessoryView = false

	init(
		inputInteractionModel: InputInteractionModel,
		didTapClipboardHostToGuestButton: @escaping (() -> Void),
		didTapClipboardGuestToHostButton: @escaping (() -> Void),
		didTapPreferencesButton: @escaping (() -> Void),
		didTapDismissKeyboardButton: @escaping (() -> Void),
		hiddenInputFieldDelegate: HiddenInputFieldDelegate
	) {
		accessoryView = HiddenInputFieldKeyboardAccessoryView(
			inputInteractionModel: inputInteractionModel,
			didTapClipboardHostToGuestButton: didTapClipboardHostToGuestButton,
			didTapClipboardGuestToHostButton: didTapClipboardGuestToHostButton,
			didTapPreferencesButton: didTapPreferencesButton,
			didTapDismissKeyboardButton: didTapDismissKeyboardButton
		)

		super.init(frame: .zero)

		translatesAutoresizingMaskIntoConstraints = false
		autocapitalizationType = .none
		text = " "
		autocorrectionType = .no
		spellCheckingType = .no
		isHidden = true
		delegate = hiddenInputFieldDelegate
		if UIDevice.deviceType != .mac {
			inputAccessoryView = accessoryView
		}
	}
	
	required init?(coder: NSCoder) { fatalError() }

	/// Places the accessory view just below the middle (the fold) of `container`, or lets
	/// iOS place it if nil. On a half closed iPhone Duo iOS keeps it above the fold, where
	/// it would cover the emulated screen. The keyboard frames iOS reports then don't match
	/// the visible keyboard, so they can't be used for placing it.
	func placeAccessoryView(in container: UIView?) {
		// When folding with the keyboard open, iOS can remove the view after it was moved here
		let isRemoved = container != nil && accessoryView.superview !== container

		guard UIDevice.deviceType != .mac,
			  container !== accessoryContainer || isRemoved else {
			return
		}

		// iOS hides the keyboard behind for instance the settings, and crashes when bringing
		// it back if the accessory view has been moved meanwhile.
		guard !isFirstResponder || !isCoveredByModal else {
			return
		}

		accessoryContainer = container
		hasMovedAccessoryView = isFirstResponder
		NSLayoutConstraint.deactivate(accessoryConstraints)
		accessoryConstraints = []
		// There is nothing to avoid on the sides below the fold
		accessoryView.followsSafeArea = container == nil

		if let container {
			inputAccessoryView = nil
			reloadInputViews()

			accessoryView.translatesAutoresizingMaskIntoConstraints = false
			container.addSubview(accessoryView)
			accessoryConstraints = [
				accessoryView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
				accessoryView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
				// The margin iOS keeps to the fold
				accessoryView.topAnchor.constraint(equalTo: container.centerYAnchor, constant: 20),
				accessoryView.heightAnchor.constraint(equalToConstant: 44)
			]
			NSLayoutConstraint.activate(accessoryConstraints)
			accessoryView.alpha = isFirstResponder ? 1 : 0
		} else {
			accessoryView.removeFromSuperview()
			accessoryView.alpha = 1
			inputAccessoryView = accessoryView
			reloadInputViews()
		}
	}

	private var isCoveredByModal: Bool {
		window?.rootViewController?.presentedViewController != nil
	}

	func setAccessoryViewAlpha(_ alpha: CGFloat) {
		accessoryView.alpha = alpha
	}

	func reportKeyboardWillChangePosition(_ keyboardRect: CGRect) {
		guard UIDevice.deviceType != .mac,
			  keyboardRect != lastKeyboardRect else {
			return
		}

		if !isDocked(keyboardRect) {
			// To avoid the user seing a jumping special key bar. Will be faded in again.
			accessoryView.alpha = 0
		} else if keyboardRect.height < 80 {
			// To prevent displaying software keyboard when using hardware keyboard. Will not be faded in again.
			accessoryView.alpha = 0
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
			if accessoryContainer != nil, isFirstResponder, isDocked(keyboardRect) {
				UIView.animate(withDuration: 0.2) {
					self.accessoryView.alpha = 1
				}
			}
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
				  !isCoveredByModal,
				  let lastKeyboardRect,
				  lastKeyboardRect.height <= 80 else {
				return
			}

			if hasMovedToAnotherScreen || hasMovedAccessoryView {
				// Collapsed by the move to another screen, or by turning into or out of the
				// half closed layout, not by a hardware keyboard.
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
			hasMovedAccessoryView = false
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
		let screenSize = currentScreen.bounds.size
		// The keyboard is turned along with our window
		let height = HalfClosedMode.shared.isWindowTurnedSideways ? screenSize.width : screenSize.height
		// Turning it leaves rounding errors
		return abs(keyboardRect.maxY - height) < 0.5
	}
}
