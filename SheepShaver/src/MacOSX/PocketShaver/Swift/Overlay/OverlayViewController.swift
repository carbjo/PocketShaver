//
//  OverlayViewController.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-03.
//

import UIKit
import Combine

enum OverlayState {
	case normal
	case showingKeyboard
	case showingGamepad
	case editingGamepad
}

@objc
public class OverlayViewController: UIViewController {

	// Retain state even if new instances of OverlayViewController is made by SDL
	@MainActor private static var globalState: OverlayState = .normal

	private var state: OverlayState {
		get {
			Self.globalState
		}
		set {
			Self.globalState = newValue
		}
	}

	private lazy var gestureInputView: GestureInputView = {
		let view = GestureInputView(state: state)
		view.translatesAutoresizingMaskIntoConstraints = false
		return view
	}()

	/// Ignores touches on the half without touch input while half closed.
	private lazy var inertTouchView: InertTouchView = {
		let view = InertTouchView.withoutConstraints()
		view.isHidden = true
		return view
	}()

	private lazy var fullScreenConstraints = [
		gestureInputView.topAnchor.constraint(equalTo: view.topAnchor),
		gestureInputView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
	]
	private lazy var upperHalfConstraints = [
		gestureInputView.topAnchor.constraint(equalTo: view.topAnchor),
		gestureInputView.bottomAnchor.constraint(equalTo: view.centerYAnchor)
	]
	private lazy var lowerHalfConstraints = [
		gestureInputView.topAnchor.constraint(equalTo: view.centerYAnchor),
		gestureInputView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
	]

	private lazy var dragInteractionModel: DragInteractionModel = {
		.init(
			fetchState: { [weak self] in
				Self.globalState
			}, fetchFrameSize: { [weak self] in
				self?.inputAreaSize ?? .zero
			}, transformMainGamepadLayoutView: { [weak self] transform in
				self?.transformMainGamepadLayoutView(transform)
			}, transformAllGamepadLayoutViews: { [weak self] transform in
				self?.transformAllGamepadLayoutViews(transform)
			}, transformSDLView: { [weak self] transform in
				self?.transformSDLContainerView(transform)
			}
		)
	}()

	/// Hide the on-screen gamepad on any Mac (Designed-for-iPad or Catalyst).
	private static let hideGamepad: Bool = UIDevice.deviceType == .mac

	// Recreated by rebuildGamepadLayerViews() when the screen size changes (e.g. iPhone Duo fold),
	// since GamepadLayerView computes its layout from the screen size and safe area at init.
	private lazy var gamepadLayerView: GamepadLayerView = makeGamepadLayerView()
	private lazy var previousGamepadLayerView: GamepadLayerView = makeSecondaryGamepadLayerView()
	private lazy var nextGamepadLayerView: GamepadLayerView = makeSecondaryGamepadLayerView()

	private func makeGamepadLayerView() -> GamepadLayerView {
		let view = GamepadLayerView(
			inputInteractionModel: inputInteractionModel,
			didRequestAssignmentForButton: { [weak self] position in
				self?.presentGamepadButtonAssignment(for: position)
			},
			didRequestAssignmentForSideButton: { [weak self] position in
				self?.presentGamepadSideButtonAssignment(for: position)
			},
			didRequestLayoutSettings: { [weak self] in
				self?.presentLayoutSettings()
			}
		)
		view.isUserInteractionEnabled = (state == .showingGamepad || state == .editingGamepad)
		view.alpha = 0
		view.isHidden = Self.hideGamepad
		return view
	}

	private func makeSecondaryGamepadLayerView() -> GamepadLayerView {
		let view = GamepadLayerView()
		view.isHidden = Self.hideGamepad
		return view
	}

	private lazy var hiddenInputField: HiddenInputField = { [weak self] in
		guard let self else { fatalError() }
		return HiddenInputField(
			inputInteractionModel: inputInteractionModel,
			didTapClipboardHostToGuestButton: {
				objc_copyHostClipboardToGuestScrap();
			},
			didTapClipboardGuestToHostButton: {
				objc_copyGuestScrapToHostClipboard();
			},
			didTapPreferencesButton: { [weak self] in
				self?.presentPreferences()
			},
			didTapDismissKeyboardButton: { [weak self] in
				guard let self else { return }
				transition(to: .normal)
				informationView.showInformation(
					for: .normal,
					gamepadSettingsName: gamepadSettingsName,
					showHints: Self.hideGamepad ? false : MiscellaneousSettings.current.showHints
				)
			},
			hiddenInputFieldDelegate: hiddenInputFieldDelegate
		)
	}()

	private let hiddenInputFieldDelegate = HiddenInputFieldDelegate()

	private lazy var informationView: InformationView = {
		let view = InformationView.withoutConstraints()
		view.isHidden = true
		view.alpha = 0
		return view
	}()

	private lazy var performanceLabel: UILabel = {
		let label = UILabel.withoutConstraints()
		label.textColor = .white
		label.isUserInteractionEnabled = false
		label.numberOfLines = 0
		return label
	}()

	private lazy var inputInteractionModel: InputInteractionModel = {
		let model = InputInteractionModel.shared
		model.showWarning = { [weak self] warning in
			guard let self else { return }
			let alertVC = UIAlertController.withMessage(warning)
			present(alertVC, animated: true)
		}
		return model
	}()

	private var anyCancellables = Set<AnyCancellable>()

	private var gamepadConfig = GamepadManager.shared.config
	private var upcomingGamepadConfig: GamepadConfig?
	private var gamepadSettingsName: String {
		upcomingGamepadConfig?.name ?? gamepadConfig.name
	}

	private var performanceCounter: PerformanceCounter?

	private weak var transformedSDLView: UIView?
	private var sdlBaseTransform: CGAffineTransform = .identity
	private var lastAppliedSDLTransform: CGAffineTransform = .identity
	private var sdlOffsetTransform: CGAffineTransform = .identity
	private var laidOutSize: CGSize = .zero
	private var isLaidOutHalfClosed = false
	private var needsKeyboardOffset = false
	private weak var currentScreen: UIScreen?
	/// Not among the windows of our scene. Nil if iOS hasn't told about it.
	private weak var keyboardWindow: UIWindow?
	private var keyboardSettlingTimer: Timer?

	/// Size of the area that takes touch input and shows the gamepad.
	private var inputAreaSize: CGSize {
		HalfClosedMode.shared.isActive ? HalfClosedMode.shared.halfSize : view.bounds.size
	}
	private var informationPositionConstraint: NSLayoutConstraint?

	public override func viewDidLoad() {
		super.viewDidLoad()

		setupViews()

		hiddenInputFieldDelegate.didInputSDLKey = { [weak self] output in
			self?.inputInteractionModel.handle(output)
		}

		hiddenInputFieldDelegate.willEndEditing = { [weak self] in
			self?.handleWillEndHiddenInputEditing()
		}

		setupGestureInputView()

		if state != .normal {
			transition(to: state)
		}

		loadGamepadSettings()

		updatePerformanceCounter()

		listenToChanges()

		if UIDevice.isIPhoneDuo {
			objc_observeHingeState(view) { [weak self] hingeState in
				HalfClosedMode.shared.set(hingeState: hingeState)
				self?.updateHalfClosedMode()
			}
			UIDevice.current.beginGeneratingDeviceOrientationNotifications()
			NotificationCenter.default.addObserver(self, selector: #selector(deviceOrientationDidChange), name: UIDevice.orientationDidChangeNotification, object: nil)
			NotificationCenter.default.addObserver(self, selector: #selector(windowDidBecomeVisible), name: UIWindow.didBecomeVisibleNotification, object: nil)
			NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidShow), name: UIResponder.keyboardDidShowNotification, object: nil)
			NotificationCenter.default.addObserver(self, selector: #selector(textEditingDidBegin), name: UITextField.textDidBeginEditingNotification, object: nil)
			NotificationCenter.default.addObserver(self, selector: #selector(textEditingDidEnd), name: UITextField.textDidEndEditingNotification, object: nil)
		}

		if UIDevice.deviceType == .mac {
			// Needed to avoid macOS "alert sound" at every keystroke
			// OverlayViewController will ignore the actual key input since
			// it will already be handle in SDL event pump in video_sdl2.cpp
			becomeFirstResponder()
		}
	}

	public override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)

		if !Self.hideGamepad {
			if state == .normal || state == .showingKeyboard {
				gamepadLayerView.transform = .init(translationX: 0, y: -inputAreaSize.height)
			}
		}

		if state == .normal {
			informationView.showInformation(
				for: .normal,
				gamepadSettingsName: gamepadSettingsName,
				showHints: Self.hideGamepad ? false : MiscellaneousSettings.current.showHints,
				atBottom: true
			)
		}
		if !Self.hideGamepad, gamepadLayerView.alpha == 0 {
			UIView.animate(withDuration: 0.2, delay: 0.5) {
				self.gamepadLayerView.alpha = 1
			}
		}
	}

	private func setupViews() {
		view.addSubview(inertTouchView)
		view.addSubview(gestureInputView)
		gestureInputView.addSubview(hiddenInputField)
		addGamepadLayerViews()

		view.addSubview(informationView)

		view.addSubview(performanceLabel)

		let informationPosition = informationView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
		informationPositionConstraint = informationPosition
		NSLayoutConstraint.activate(fullScreenConstraints)
		NSLayoutConstraint.activate([
			inertTouchView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			inertTouchView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			inertTouchView.topAnchor.constraint(equalTo: view.topAnchor),
			inertTouchView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

			gestureInputView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			gestureInputView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

			hiddenInputField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			hiddenInputField.bottomAnchor.constraint(equalTo: view.topAnchor, constant: -3000),

			informationView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			informationPosition,
			informationView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
			informationView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -8),

			performanceLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
			performanceLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
		])

		if UIDevice.isSimulator {
			becomeFirstResponder()
		}
	}

	private func addGamepadLayerViews() {
		gestureInputView.insertSubview(gamepadLayerView, belowSubview: hiddenInputField)
		gestureInputView.insertSubview(previousGamepadLayerView, belowSubview: hiddenInputField)
		gestureInputView.insertSubview(nextGamepadLayerView, belowSubview: hiddenInputField)

		NSLayoutConstraint.activate([
			gamepadLayerView.leadingAnchor.constraint(equalTo: gestureInputView.leadingAnchor),
			gamepadLayerView.trailingAnchor.constraint(equalTo: gestureInputView.trailingAnchor),
			gamepadLayerView.topAnchor.constraint(equalTo: gestureInputView.topAnchor),
			gamepadLayerView.bottomAnchor.constraint(equalTo: gestureInputView.bottomAnchor),

			previousGamepadLayerView.widthAnchor.constraint(equalTo: gamepadLayerView.widthAnchor),
			previousGamepadLayerView.heightAnchor.constraint(equalTo: gamepadLayerView.heightAnchor),
			previousGamepadLayerView.centerYAnchor.constraint(equalTo: gamepadLayerView.centerYAnchor),
			previousGamepadLayerView.trailingAnchor.constraint(equalTo: gamepadLayerView.leadingAnchor),

			nextGamepadLayerView.widthAnchor.constraint(equalTo: gamepadLayerView.widthAnchor),
			nextGamepadLayerView.heightAnchor.constraint(equalTo: gamepadLayerView.heightAnchor),
			nextGamepadLayerView.centerYAnchor.constraint(equalTo: gamepadLayerView.centerYAnchor),
			nextGamepadLayerView.leadingAnchor.constraint(equalTo: gamepadLayerView.trailingAnchor),
		])
	}

	// Needed for adapting offsets when an iPhone Duo folds/unfolds
	private func rebuildGamepadLayerViews() {
		let alpha = gamepadLayerView.alpha
		let transform = gamepadLayerView.transform

		gamepadLayerView.removeFromSuperview()
		previousGamepadLayerView.removeFromSuperview()
		nextGamepadLayerView.removeFromSuperview()

		gamepadLayerView = makeGamepadLayerView()
		previousGamepadLayerView = makeSecondaryGamepadLayerView()
		nextGamepadLayerView = makeSecondaryGamepadLayerView()
		addGamepadLayerViews()
		loadGamepadSettings()

		gamepadLayerView.alpha = alpha
		gamepadLayerView.set(isEditing: state == .editingGamepad)
		transformAllGamepadLayoutViews(transform)
	}

	public override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		super.viewWillTransition(to: size, with: coordinator)

		updateFleetingSideButtonAnchorsIfEligible(to: size, with: coordinator)
	}

	private func updateFleetingSideButtonAnchorsIfEligible(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		guard !Self.hideGamepad,
			  size == view.bounds.size,
			  GamepadSideButtonLayout.isAvailable else {
			return
		}

		coordinator.animate(alongsideTransition: { [weak self] _ in
			self?.updateFleetingSideButtonAnchors()
		}, completion: { [weak self] _ in
			// In case the scene orientation wasn't updated yet during the animation
			self?.updateFleetingSideButtonAnchors()
		})
	}

	private func updateFleetingSideButtonAnchors() {
		for gamepadLayerView in [gamepadLayerView, previousGamepadLayerView, nextGamepadLayerView] {
			if gamepadLayerView.updateFleetingSideButtonAnchor() {
				gamepadLayerView.layoutIfNeeded()
			}
		}
	}

	public override var canBecomeFirstResponder: Bool {
		get {
			return UIDevice.isSimulator
		}
	}

	public override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
		if UIDevice.isSimulator,
		   motion == .motionShake {
			// For debugging purposes
//			transition(to: .showingGamepad)
//			transition(to: .showingKeyboard)
		}
	}

	private func listenToChanges() {
		inputInteractionModel.changeSubject.sink{ [weak self] change in
			guard let self else { return }
			switch change {
			case .relativeMouseModeChanged(let isEnabled):
				var hint: String
				if isEnabled {
					hint = "Relative mouse mode on"
					if MiscellaneousSettings.current.showHints,
					   !MiscellaneousSettings.current.iPadMousePassthrough {
						hint += "\nDrag to move mouse"
					}
				} else {
					hint = "Relative mouse mode off"
				}

				informationView.show(
					hintIcon: .arrowUpAndDownAndArrowLeftAndRight,
					hint: hint,
					atBottom: state != .showingKeyboard
				)
			default: break
			}
		}.store(in: &anyCancellables)
		LocalNotification.observe(.performanceCounterSettingChanged, self, #selector(updatePerformanceCounter))
		LocalNotification.observe(.relativeMouseModeCapabilityFound, self, #selector(displayRelativeMouseCapabilityDialogueIfEligible))
		LocalNotification.observe(.gotIpAddress, self, #selector(displayGotIpAddress))
		LocalNotification.observe(.displayPreferencesRequested, self, #selector(presentPreferences))
		LocalNotification.observe(.enteredKeyboardModeWhileUsingHardwareKeyboard, self, #selector(handleEnteredKeyboardModeWhileUsingHardwareKeyboard))
		LocalNotification.observe(.clipboardSharingGuestToHost, self, #selector(displayClipboardSharingGuestToHostPerformed))
		LocalNotification.observe(.clipboardSharingHostToGuest, self, #selector(displayClipboardSharingHostToGuestPerformed))
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChangePosition), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidChangePosition), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
	}

	private func loadGamepadSettings() {
		guard !Self.hideGamepad else { return }
		gamepadLayerView.load(config: gamepadConfig)
		previousGamepadLayerView.load(config: GamepadManager.shared.previousConfig)
		nextGamepadLayerView.load(config: GamepadManager.shared.nextConfig)
	}

	private func transition(
		to state: OverlayState,
		allowHiddenInputFieldResponserResignation: Bool = true
	) {
		// On Mac, only the normal and keyboard states are allowed.
		if Self.hideGamepad && (state == .showingGamepad || state == .editingGamepad) {
			return
		}

		self.state = state
		switch state {
		case .normal:
			gamepadLayerView.alpha = 1
			transformSDLContainerView(.identity)
			dragInteractionModel.resetSdlViewVerticalOffset()
			if allowHiddenInputFieldResponserResignation {
				hiddenInputField.resignFirstResponder()
			}
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -inputAreaSize.height))
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = false
		case .showingGamepad:
			transformAllGamepadLayoutViews(.identity)
			gamepadLayerView.set(isEditing: false)
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = true
		case .showingKeyboard:
			_ = hiddenInputField.becomeFirstResponder()
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -inputAreaSize.height))
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = false
		case .editingGamepad:
			transformAllGamepadLayoutViews(.identity)
			gamepadLayerView.set(isEditing: true)
			gestureInputView.set(state: state)
			gamepadLayerView.isUserInteractionEnabled = true
		}

		applyHalfClosedLayout()

		inputInteractionModel.handleKeyboardShown(state == .showingKeyboard)
	}

	/// When the keyboard is shown or hidden during a rotation or fold, SDL sets the frame of
	/// its view from the orientation before the rotation, leaving width and height swapped,
	/// and without regard to our keyboard offset, leaving the view displaced.
	private func correctSDLViewPlacementIfNeeded() {
		guard UIDevice.isIPhoneDuo,
			  let sdlView = view.superview,
			  let windowSize = view.window?.bounds.size else {
			return
		}

		// Unlike the frame, bounds and center don't depend on the keyboard offset
		if sdlView.bounds.size != windowSize {
			sdlView.bounds.size = windowSize
		}
		let center = CGPoint(x: windowSize.width / 2, y: windowSize.height / 2)
		if sdlView.center != center {
			sdlView.center = center
		}
	}

	/// SDL brings up the keyboard for a text field of its own when it is notified about
	/// keyboard changes, which iOS does when the device is folded or turned.
	private func disableSDLTextFieldIfNeeded() {
		guard UIDevice.isIPhoneDuo else { return }

		for case let textField as UITextField in view.superview?.subviews ?? [] where textField.isEnabled {
			textField.isEnabled = false
		}
	}

	private func updateHalfClosedMode() {
		// Behind the preferences, for instance. Updated again when the view returns.
		guard let window = view.window, let windowScene = window.windowScene else { return }

		let mode = HalfClosedMode.shared
		let wasActive = mode.isActive
		let allowedPortrait = mode.allowsPortrait

		mode.update(
			// When turned sideways, the window doesn't have the size that iOS gave it
			for: window.transform.a == 0 ? windowScene.coordinateSpace.bounds.size : window.bounds.size,
			orientation: windowScene.interfaceOrientation
		)

		if mode.allowsPortrait != allowedPortrait {
			objc_setAllowsPortraitDuringEmulation(mode.allowsPortrait)
			if #available(iOS 16.0, *) {
				window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
				// The landscape request made at boot applies until it is replaced
				windowScene.requestGeometryUpdate(.iOS(
					interfaceOrientations: mode.allowsPortrait ? [.landscape, .portrait] : .landscape
				))
			}
		}

		turnWindowIfNeeded(window, in: windowScene)
		turnKeyboardIfNeeded(in: windowScene)

		if mode.isActive != wasActive {
			// The keyboard doesn't cover the emulated screen when half closed
			transformSDLContainerView(.identity)
			dragInteractionModel.resetSdlViewVerticalOffset()
			applyHalfClosedLayout()
			// The offset depends on the height, so wait for the view to be back in landscape
			needsKeyboardOffset = !mode.isActive && state == .showingKeyboard
		} else if mode.isActive {
			applyHalfClosedLayout()
		}
	}

	/// iOS shows the keyboard, along with what belongs to it, in windows of its own.
	private func turnKeyboardIfNeeded(in windowScene: UIWindowScene) {
		guard UIDevice.isIPhoneDuo else { return }

		// iOS can drop the keyboard if it is turned while being moved to the other screen
		if currentScreen !== windowScene.screen {
			let isFirstScreen = currentScreen == nil
			currentScreen = windowScene.screen
			if !isFirstScreen {
				keyboardSettlingTimer?.invalidate()
				keyboardSettlingTimer = .scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
					MainActor.assumeIsolated {
						self?.keyboardSettlingTimer = nil
						self?.updateHalfClosedMode()
					}
				}
			}
		}
		guard keyboardSettlingTimer == nil else { return }

		// Holds for instance the bar above the keyboard
		let systemWindows = windowScene.windows.filter {
			type(of: $0) != UIWindow.self && Bundle(for: type(of: $0)) == Bundle(for: UIWindow.self)
		}
		// Otherwise it spins into place as part of the keyboard's own animation
		UIView.performWithoutAnimation {
			for window in systemWindows + [keyboardWindow].compactMap({ $0 }) {
				turnWindowIfNeeded(window, in: windowScene)
			}
		}
	}

	/// Turns everything in the window, including dialogs and touch locations.
	private func turnWindowIfNeeded(_ window: UIWindow, in windowScene: UIWindowScene) {
		let mode = HalfClosedMode.shared
		guard window.transform != mode.windowTransform || mode.isWindowTurnedSideways else { return }

		let sceneBounds = windowScene.coordinateSpace.bounds
		let size = mode.isWindowTurnedSideways ?
			CGSize(width: sceneBounds.height, height: sceneBounds.width) : sceneBounds.size
		let center = CGPoint(x: sceneBounds.midX, y: sceneBounds.midY)

		if window.transform != mode.windowTransform {
			window.transform = mode.windowTransform
		}
		if window.bounds.size != size {
			window.bounds.size = size
		}
		if window.center != center {
			window.center = center
		}
	}

	private func applyHalfClosedLayout() {
		let isActive = HalfClosedMode.shared.isActive
		// The keyboard covers most of the lower half, so point directly at the emulated
		// screen while typing.
		let usesUpperHalf = isActive && state == .showingKeyboard
		let constraints = !isActive ? fullScreenConstraints :
			usesUpperHalf ? upperHalfConstraints : lowerHalfConstraints

		if !constraints[0].isActive || !constraints[1].isActive {
			NSLayoutConstraint.deactivate(fullScreenConstraints + upperHalfConstraints + lowerHalfConstraints)
			NSLayoutConstraint.activate(constraints)
		}
		// Keeps a hidden gamepad from showing on top of the emulated screen
		gestureInputView.clipsToBounds = isActive
		inertTouchView.isHidden = !isActive
		placeKeyboardAccessoryView()

		if isActive {
			// iOS doesn't deliver touches where nothing is drawn, as on the lower half
			view.window?.backgroundColor = .black
			objc_enableHalfClosedLayout(usesUpperHalf ? .upperHalf : .lowerHalf)
		} else {
			objc_disableHalfClosedLayout()
		}
	}

	private func placeKeyboardAccessoryView() {
		hiddenInputField.placeAccessoryView(in: HalfClosedMode.shared.isActive ? view : nil)
	}

	private func offsetSDLViewForKeyboard() {
		guard !HalfClosedMode.shared.isActive,
			  MiscellaneousSettings.current.keyboardAutoOffsetSetting != .top else {
			return
		}

		let screenHeight = view.bounds.height
		let offset: CGFloat = MiscellaneousSettings.current.keyboardAutoOffsetSetting == .middle ?
		-screenHeight * (2/5) :
		-screenHeight * (2/3)

		let transform = CGAffineTransform(translationX: 0, y: offset)
		dragInteractionModel.set(sdlViewVerticalOffset: offset)
		UIView.animate(withDuration: 0.11) {
			self.transformSDLContainerView(transform)
		}
	}

	private func transitionToUpcomingGamepadConfig() {
		guard let upcomingGamepadConfig else {
			return
		}
		upcomingGamepadConfig.saveAsCurrent()
		gamepadConfig = upcomingGamepadConfig
		self.upcomingGamepadConfig = nil
		loadGamepadSettings()
		transition(to: .showingGamepad)
	}

	private func setupGestureInputView() {
		gestureInputView.reportThreeFingerDragProgress = { [weak self] delta in
			self?.dragInteractionModel.handleThreeFingerDragProgress(delta)
		}

		gestureInputView.didBeginThreeFingerGesture = { [weak self] in
			guard let self else { return }
			UIImpactFeedbackGenerator(style: .heavy).impactOccurred()

			gamepadLayerView.layer.removeAllAnimations()
			previousGamepadLayerView.layer.removeAllAnimations()
			nextGamepadLayerView.layer.removeAllAnimations()
		}

		gestureInputView.didReleaseThreeFingerGesture = { [weak self] in
			guard let self else { return }

			let result = dragInteractionModel.handleReleaseThreeFingerGesture()

			switch result.gamepadChange {
			case .next:
				upcomingGamepadConfig = GamepadManager.shared.nextConfig
			case .previous:
				upcomingGamepadConfig = GamepadManager.shared.previousConfig
			default: break
			}

			informationView.showInformation(
				for: result.state,
				gamepadSettingsName: gamepadSettingsName,
				showHints: Self.hideGamepad ? false : MiscellaneousSettings.current.showHints
			)

			if result.state == .showingKeyboard {
				gamepadLayerView.alpha = 0
			}

			UIView.animate(
				withDuration: result.willTranslateInLongAxis ? 0.6 : 0.28,
				delay: 0.0,
				usingSpringWithDamping: 0.6,
				initialSpringVelocity: 1.5,
				animations: {
					switch result.gamepadChange {
					case .none:
						self.transition(to: result.state)
					case .next:
						self.transformAllGamepadLayoutViews(.init(translationX: -self.inputAreaSize.width, y: 0))
					case .previous:
						self.transformAllGamepadLayoutViews(.init(translationX: self.inputAreaSize.width, y: 0))
					}
				},
				completion: { [weak self] _ in
					guard let self else { return }
					transitionToUpcomingGamepadConfig()
					if gamepadConfig.updateSlotPositionsIfNeeded() {
						gamepadLayerView.load(config: gamepadConfig)
					}

					if result.state == .showingKeyboard {
						offsetSDLViewForKeyboard()
					}
				}
			)
		}

		gestureInputView.reportTwoFingerDragProgress = { [weak self] delta in
			guard !HalfClosedMode.shared.isActive else { return }
			self?.dragInteractionModel.handleTwoFingerDragProgress(delta)
		}

		gestureInputView.reportSecondFingerDragProgress = { [weak self] delta in
			guard let self else { return }
			dragInteractionModel.handleSecondFingerDragProgress(delta)
			inputInteractionModel.handleSecondFingerDragDuringTwoFingerGesture()
		}

		gestureInputView.didBeginTwoFingerGesture = { [weak self] in
			self?.inputInteractionModel.beginSecondFingerClickIfEligible()
		}

		gestureInputView.didReleaseOneFingerDuringTwoFingerGesture = { [weak self] releaseFinger in
			guard let self else { return }
			if releaseFinger == .firstFinger {
				inputInteractionModel.handleFirstFingerReleaseDuringTwoFingerGesture()
			} else {
				inputInteractionModel.handleFinishTwoFingerGesture()
				dragInteractionModel.handleFinishTwoFingerGesture()
			}
		}

		gestureInputView.didCancelTwoFingerGesture = { [weak self] in
			guard let self else { return }
			// Otherwise the mouse button stays down
			inputInteractionModel.handleFinishTwoFingerGesture(isCancelled: true)
			dragInteractionModel.handleFinishTwoFingerGesture()
		}

		dragInteractionModel.hasDraggedSecondFingerOverThreshold = { [weak self] result in
			self?.inputInteractionModel.handleSecondFingerReleaseResultIfEligible(result)
		}
	}

	private func transformMainGamepadLayoutView(_ transform: CGAffineTransform) {
		gamepadLayerView.transform = transform
	}

	private func transformAllGamepadLayoutViews(_ transform: CGAffineTransform) {
		gamepadLayerView.transform = transform
		previousGamepadLayerView.transform = transform
		nextGamepadLayerView.transform = transform
	}

	private func transformSDLContainerView(_ transform: CGAffineTransform) {
		guard let sdlView = view.superview else {
			return
		}

		correctSDLViewPlacementIfNeeded()

		// UIKit owns the root view's rotation. Apply only our keyboard translation
		// on top of it; returning to normal must never reset that rotation.
		// UIKit can replace the root transform during a rotation while the keyboard
		// is open, so capture that new base instead of restoring the previous one.
		if transformedSDLView !== sdlView || sdlView.transform != lastAppliedSDLTransform {
			transformedSDLView = sdlView
			sdlBaseTransform = sdlView.transform
		}
		sdlView.transform = transform.concatenating(sdlBaseTransform)
		lastAppliedSDLTransform = sdlView.transform
		sdlOffsetTransform = transform
		view.transform = transform.inverted()
	}

	public override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		correctSDLViewPlacementIfNeeded()
		disableSDLTextFieldIfNeeded()
		updateHalfClosedMode()
		informationPositionConstraint?.constant = -view.bounds.height / 4
		if let sdlView = view.superview, transformedSDLView === sdlView {
			let offset: CGAffineTransform
			if state == .showingKeyboard {
				let y = max(-view.bounds.height * (2/3), min(0, sdlOffsetTransform.ty))
				offset = .init(translationX: 0, y: y)
				dragInteractionModel.set(sdlViewVerticalOffset: y)
			} else {
				offset = sdlOffsetTransform
			}
			if sdlView.transform != lastAppliedSDLTransform || offset != sdlOffsetTransform {
				transformSDLContainerView(offset)
			}
		}
		let isHalfClosed = HalfClosedMode.shared.isActive
		guard laidOutSize != view.bounds.size || isLaidOutHalfClosed != isHalfClosed else { return }
		if laidOutSize != .zero, !Self.hideGamepad {
			rebuildGamepadLayerViews()
		}
		laidOutSize = view.bounds.size
		isLaidOutHalfClosed = isHalfClosed
		if UIDevice.isIPhoneDuo {
			objc_reportInputAreaSize(inputAreaSize.width, inputAreaSize.height)
		}
		if state == .normal || state == .showingKeyboard {
			transformAllGamepadLayoutViews(.init(translationX: 0, y: -inputAreaSize.height))
		}
		if state != .showingKeyboard {
			needsKeyboardOffset = false
		} else if needsKeyboardOffset, view.bounds.width > view.bounds.height {
			// Stays set, since closing the device passes the size of the inner screen
			offsetSDLViewForKeyboard()
		}
	}

	

	@objc
	private func presentPreferences() {
		// Both the menu bar's key equivalent and SDL's opt-F6 key-up can request this.
		guard presentedViewController == nil else { return }
		transformSDLContainerView(.identity)
		dragInteractionModel.resetSdlViewVerticalOffset()
		
		let vc = PreferencesViewController(mode: .duringEmulation)
		present(vc, animated: true)
	}

	private func presentGamepadButtonAssignment(for position: GamepadButtonPosition) {
		guard !gestureInputView.isDragging else {
			return
		}

		let vc = GamepadAssignButtonViewController(
			for: .regular,
			editing: gamepadConfig.getAssignment(for: position)
		){ [weak self] vc, result in
			guard let self else { return }

			vc.removeFromParent()
			vc.view.removeFromSuperview()

			switch result {
			case .assignment(let assignment):
				switch assignment {
				case .specialButton(let specialButton):
					gamepadConfig.replace(with: specialButton, at: position)
				case .key(let key):
					gamepadConfig.replace(with: key, at: position)
				case .joystick(let joystickType):
					do {
						try gamepadConfig.replace(with: joystickType, at: position)
					} catch GamepadConfigError.joystickAtBottomRow {
						let alertVc = UIAlertController.withMessage("Regular size joystick must be placed above bottom row")
						present(alertVc, animated: true)
					} catch GamepadConfigError.joystickAtRightEdge {
						let alertVc = UIAlertController.withMessage("Regular size joystick must be placed at least one column left of rightmost column")
						present(alertVc, animated: true)
					} catch GamepadConfigError.joystickHasNoLayoutSpace {
						let alertVc = UIAlertController.withMessage("The slot to the right, below and diagnoally right and below must all be vacant for a joystick to be placed. A regular sized joystick needs 2x2 slots.")
						present(alertVc, animated: true)
					} catch {}
				case .selectionWheelButton(let selectionWheelButtonConfig):
					gamepadConfig.replace(with: selectionWheelButtonConfig, at: position)
				case .gamepadScrollTrackpad:
					gamepadConfig.replaceWithScrollTrackpad(at: position)
				}
			case .unassign:
				gamepadConfig.removeAssignment(at: position)
			default:
				break
			}

			gamepadLayerView.load(config: gamepadConfig)
		}

		embed(vc)
		vc.animatePresent()
	}

	private func presentGamepadSideButtonAssignment(for position: GamepadSideButtonPosition) {
		guard !gestureInputView.isDragging else {
			return
		}

		let vc = GamepadAssignButtonViewController(
			for: .small,
			editing: gamepadConfig.getAssignment(for: position)
		) { [weak self] vc, result in
			guard let self else { return }

			vc.removeFromParent()
			vc.view.removeFromSuperview()

			switch result {
			case .assignment(let assignment):
				switch assignment {
				case .specialButton(let specialButton):
					gamepadConfig.replace(with: specialButton, at: position)
				case .key(let key):
					gamepadConfig.replace(with: key, at: position)
				case .joystick,
						.selectionWheelButton:
					fatalError()
				case .gamepadScrollTrackpad:
					gamepadConfig.replaceWithScrollTrackpad(at: position)
				}
			case .unassign:
				gamepadConfig.removeAssignment(at: position)
			default:
				break
			}

			gamepadLayerView.load(config: gamepadConfig)

			view.layoutIfNeeded()

			UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseInOut]) {
				self.gamepadLayerView.updateSlotVisiblity(afterUpdating: position)
			}
		}

		embed(vc)
		vc.animatePresent()
	}

	private func presentLayoutSettings() {
		guard !gestureInputView.isDragging else {
			return
		}

		let alertVC = UIAlertController(title: "Name layout", message: nil, preferredStyle: .alert)
		alertVC.addTextField() { textField in
			textField.autocapitalizationType = .words
		}
		alertVC.addAction(.init(title: "Cancel", style: .cancel))
		alertVC.addAction(.init(title: "OK", style: .default, handler: { [weak self] _ in
			guard let self,
				  let text = alertVC.textFields?[0].text,
			!text.isEmpty else {
				return
			}

			gamepadConfig.set(name: text)

			gamepadLayerView.load(config: gamepadConfig)
		}))

		present(alertVC, animated: true)
	}


	@objc
	private func updatePerformanceCounter() {
		if MiscellaneousSettings.current.fpsReporting ||
			MiscellaneousSettings.current.networkTransferRateReportingEnabled {
			let performanceCounter = PerformanceCounter()
			performanceCounter.delegate = self
			self.performanceCounter = performanceCounter
			performanceLabel.isHidden = false
		} else {
			self.performanceCounter = nil
			performanceLabel.isHidden = true
		}
	}

	@objc
	private func displayRelativeMouseCapabilityDialogueIfEligible() {
		guard !InformationConsumption.current.hasDisplayedFirstRelativeMouseDetectionDialogue else {
			return
		}
		InformationConsumption.current.reportHasDisplayedFirstRelativeMouseDetectionDialogue()

		let alertVC = UIAlertController(
			title: "Relative mouse mode",
			message: "The software launched might require relative mouse mode to be turned on in order to function. If the software is not responsive to mouse movenents, consider checking Relative mouse mode section in Preferences under Advanced tab. Do not turn on relative mouse mode unless nessecary.\nThis message will not be displayed again.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func handleWillEndHiddenInputEditing() {
		if UIDevice.isIPhoneDuo && state == .showingKeyboard {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
				guard let self,
					  state == .showingKeyboard,
					  !hiddenInputField.isFirstResponder else {
					return
				}
				if hiddenInputField.hasMovedToAnotherScreen {
					hiddenInputField.reacquireKeyboard()
				} else {
					transition(to: .normal, allowHiddenInputFieldResponserResignation: false)
				}
			}
		} else { // Not iPhone Duo showing keyboard
			transition(to: .normal, allowHiddenInputFieldResponserResignation: false)
		}
	}

	@objc
	private func displayGotIpAddress(notification: Notification) {
		guard let ipAddress = notification.object as? IpAddress,
		NetworkSettings.current.reportIpAddressAssignment else {
			return
		}

		informationView.show(
			hint: "Got IP address \(ipAddress.string)",
			atBottom: true
		)
	}

	@objc
	private func handleEnteredKeyboardModeWhileUsingHardwareKeyboard() {
		transition(to: .normal)

		informationView.show(
			hint: "Keyboard mode not available while using hardware keyboard",
			atBottom: true
		)
	}

	@objc
	private func displayClipboardSharingGuestToHostPerformed(notification: Notification) {
		guard MiscellaneousSettings.current.reportClipboardSharingActivity,
			let content = notification.object as? ClipboardSharingContent else {
			return
		}

		let osLabel = UIDevice.deviceType.osLabel
		let hint: String
		switch content {
		case .text:
			hint = "Copied text to \(osLabel) clipboard"
		case .image:
			hint = "Copied image to \(osLabel) clipboard"
		case .alreadyCopied:
			// Will in practive never be executed, since we don't want to ask for host
			// clipboard read permission just to check if contents were the same
			hint = "Clipboard contents were already identical"
		case .empty:
			hint = "Classic Mac OS clipboard was empty or identical"
		}

		informationView.show(
			hintIcon: .arrowLeftPageOnClipboard,
			hint: hint,
			atBottom: state != .showingKeyboard
		)
	}

	@objc
	private func displayClipboardSharingHostToGuestPerformed(notification: Notification) {
		guard MiscellaneousSettings.current.reportClipboardSharingActivity,
			let content = notification.object as? ClipboardSharingContent else {
			return
		}

		let osLabel = UIDevice.deviceType.osLabel
		let hint: String
		switch content {
		case .text:
			hint = "Copied text to Classic Mac OS clipboard"
		case .image:
			hint = "Copied image to Classic Mac OS clipboard"
		case .alreadyCopied:
			hint = "Clipboard contents were already identical"
		case .empty:
			hint = "\(osLabel) clipboard was empty"
		}

		informationView.show(
			hintIcon: .arrowRightPageOnClipboard,
			hint: hint,
			atBottom: state != .showingKeyboard
		)
	}

	@objc
	private func deviceOrientationDidChange() {
		HalfClosedMode.shared.deviceOrientationDidChange()
		updateHalfClosedMode()
	}

	// iOS also notifies about the keyboard when turning the device without it on screen,
	// so go by the text fields.
	@objc
	private func textEditingDidBegin() {
		HalfClosedMode.shared.isEditingText = true
		updateHalfClosedMode()
	}

	@objc
	private func textEditingDidEnd() {
		HalfClosedMode.shared.isEditingText = false
		updateHalfClosedMode()
	}

	@objc
	private func windowDidBecomeVisible(notification: NSNotification) {
		// The keyboard is in a scene that iOS doesn't count as one of ours
		guard let window = notification.object as? UIWindow,
			  let windowScene = window.windowScene,
			  !UIApplication.shared.connectedScenes.contains(windowScene) else {
			return
		}

		keyboardWindow = window
		updateHalfClosedMode()
	}

	@objc
	private func keyboardDidShow(notification: NSNotification) {
		// Without a software keyboard there is nothing to turn
		guard let keyboardFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue,
			  keyboardFrame.cgRectValue.height > 80 else {
			return
		}

		// Can't be checked at other times, since iOS removes the window with the keyboard
		HalfClosedMode.shared.canTurnKeyboard = keyboardWindow != nil
		updateHalfClosedMode()
	}

	@objc
	private func keyboardWillChangePosition(notification: NSNotification) {
		if UIDevice.isIPhoneDuo {
			// iOS creates the window when the keyboard is first shown
			updateHalfClosedMode()
		}

		if let keyboardFrame: NSValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
			hiddenInputField.reportKeyboardWillChangePosition(keyboardFrame.cgRectValue)
		}
	}

	@objc
	private func keyboardDidChangePosition(notification: NSNotification) {
		if let keyboardFrame: NSValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
			hiddenInputField.reportKeyboardDidChangePosition(keyboardFrame.cgRectValue)
		}

		if UIDevice.isIPhoneDuo {
			updateHalfClosedMode()
		}

		// Turned while the keyboard was hidden behind for instance the settings
		if let presentedViewController, presentedViewController.isBeingDismissed {
			presentedViewController.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] _ in
				self?.placeKeyboardAccessoryView()
			}
		} else {
			placeKeyboardAccessoryView()
		}
	}
}

extension OverlayViewController {
	
	public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
		// Intercept Cmd+W (performClose:) to prevent the app from closing.
		// The emulator will receive the keyboard event normally.
		// performClose(_:) was formalized in UIResponderStandardEditActions in iOS 26,
		// but the system sends it on iPadOS 15+ as a private selector. We match both
		// so this builds with earlier versions of Xcode and iOS SDK
		if action == Selector(("_performClose:")) { return true }
		// Intercept Cmd+Q (AppKit's terminate:) on Mac so the app doesn't quit.
		// The keystroke still reaches the guest through SDL, so a Mac app's own
		// Cmd+Q works. On iPad, Cmd-Q is system-reserved and never gets here.
		if action == #selector(OverlayViewController.terminate(_:)) { return true }
		if #available(iOS 26.0, *) {
			#if compiler(>=6.2)
			if action == #selector(UIResponderStandardEditActions.performClose(_:)) { return true }
			#endif
		}
		return super.canPerformAction(action, withSender: sender)
	}

	// No-op implementation so Cmd+W is swallowed on iPadOS 26+ where the system
	// dispatches the formal performClose(_:) action after canPerformAction returns true.
	#if compiler(>=6.2)
	@available(iOS 26.0, *)
	public override func performClose(_ sender: Any?) {}
	#endif

	// No-op so Cmd+Q is swallowed. terminate: is AppKit's selector with no UIKit
	// superclass method, hence a plain @objc func without 'override'.
	@objc public func terminate(_ sender: Any?) {}

	@objc
	public static func injectOverlayViewController() {
		guard let window = UIApplication.shared.delegate?.window,
		let sdlVC = window?.rootViewController else {
			return
		}

		guard !sdlVC.children.contains(where: { $0 is OverlayViewController }) else {
			return
		}

		let vc = OverlayViewController()


		sdlVC.embed(vc)
		current = vc
		lockWindowSize()
		// Emulation has started: enable Preferences… in the Mac menu bar.
		UIMenuSystem.main.setNeedsRebuild()
	}

	private static weak var current: OverlayViewController?

	/// Whether the Mac menu bar's Preferences… item can open preferences now:
	/// only during emulation and while nothing else is presented.
	@objc
	public static var canPresentPreferencesFromMenu: Bool {
		guard let current else { return false }
		return current.presentedViewController == nil
	}

	@objc
	public static func presentPreferencesFromMenu() {
		current?.presentPreferences()
	}

	/// Intentionally leaves the window size unrestricted. Pinning it on Mac
	/// defeats fullscreen, and iPad `sizeRestrictions` can't block resizing.
	private static func lockWindowSize() {
	}

	// No-op implementation so that key strokes on macOS does not result in "alert sound"
	public override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {}
}

private class InertTouchView: UIView {
	// Not forwarding to super keeps the touches from reaching SDL's view
	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}
}

extension OverlayViewController: PerformanceCounterDelegate {

	func performanceCounter(_ counter: PerformanceCounter, didUpdateWithReport report: PerformanceCounterReport) {
		if MiscellaneousSettings.current.fpsReporting && MiscellaneousSettings.current.networkTransferRateReportingEnabled {
			performanceLabel.text = "\(report.framesRendered) FPS\n\(report.bytesTransferredString)"
		} else if MiscellaneousSettings.current.fpsReporting {
			performanceLabel.text = "\(report.framesRendered) FPS"
		} else if MiscellaneousSettings.current.networkTransferRateReportingEnabled {
			performanceLabel.text = "\(report.bytesTransferredString)"
		}
	}
}
