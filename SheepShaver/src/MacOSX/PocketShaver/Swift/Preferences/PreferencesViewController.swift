//
//  PreferencesViewController.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-24.
//

import UIKit
import Combine

@MainActor var prefsWindow : UIWindow = {
	UIWindow(frame: UIScreen.main.bounds)
}()

enum PreferencesLaunchMode {
	case startup
	case duringEmulation
}

@objc
public class PreferencesViewController: UIViewController {
	enum Tab: Int, CaseIterable {
		case general
		case graphics
		case network
		case advanced

		var label: String {
			switch self {
			case .general: "General"
			case .graphics: "Graphics"
			case .network: "Network"
			case .advanced: "Advanced"
			}
		}
	}

	private lazy var tabSegmentedControl: UISegmentedControl = {
		let segmentedControl = UISegmentedControl.withoutConstraints()
		for (index, tab) in Tab.allCases.enumerated() {
			segmentedControl.insertSegment(withTitle: tab.label, at: index, animated: false)
		}
		segmentedControl.selectedSegmentIndex = 0
		segmentedControl.addTarget(self, action: #selector(tabSegmentedControlChanged), for: .valueChanged)
		return segmentedControl
	}()

	private lazy var contentView: UIView = {
		UIView.withoutConstraints()
	}()

	private lazy var bottomButton: UIButton = {
		let button = UIButton.withoutConstraints()
		button.configuration = .defaultConfig
		button.configuration?.baseBackgroundColor = .gray
		if UIDevice.deviceType == .mac {
			button.preferredBehavioralStyle = .pad
			button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
				var attributes = attributes
				attributes.font = .boldSystemFont(ofSize: 20)
				return attributes
			}
		}
		button.addTarget(self, action: #selector(bottomButtonTapped), for: .touchUpInside)
		return button
	}()

	private let model: PreferencesModel

	private lazy var generalVC: PreferencesGeneralViewController = {
		PreferencesGeneralViewController(
			mode: model.mode,
			changeSubject: model.changeSubject
		)
	}()
	
	private lazy var graphicsVC: PreferencesGraphicsViewController = {
		PreferencesGraphicsViewController(
			mode: model.mode,
			changeSubject: model.changeSubject
		)
	}()

	private lazy var networkVC: PreferencesNetworkViewController = {
		PreferencesNetworkViewController(
			mode: model.mode
		)
	}()

	private lazy var advancedVC: PreferencesAdvancedViewController = {
		PreferencesAdvancedViewController(
			mode: model.mode,
			changeSubject: model.changeSubject
		)
	}()

	private var anyCancellables = Set<AnyCancellable>()

	@objc public private(set) var isDone: Bool = false

	private var lockInterfaceOrientationsToLandscape = false
	private var pendingBoot: (() -> Void)?
	private var bootRotationRequestID = UUID()
	private var activeSizeTransition: ObjectIdentifier?
	private var rotateToLandscapePrompt: UIAlertController?

	public override var shouldAutorotate: Bool {
		return true
	}

	public override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
		if lockInterfaceOrientationsToLandscape {
			return .landscape
		} else {
			return UIDevice.isIPadIdiom ? .all : .allButUpsideDown
		}
	}

	init(mode: PreferencesLaunchMode) {
		model = PreferencesModel(mode: mode)

		super.init(nibName: nil, bundle: nil)

		view.backgroundColor = Colors.primaryBackground
	}

	required init?(coder: NSCoder) { fatalError() }

	public override func viewDidLoad() {
		super.viewDidLoad()

		view.backgroundColor = .white

		view.addSubview(tabSegmentedControl)
		view.addSubview(contentView)
		view.addSubview(bottomButton)

		// side constraints smaller on SE
		let tabSegmentedControlSideMargin: CGFloat
		if UIScreen.isSESize {
			tabSegmentedControlSideMargin = 4
		} else {
			tabSegmentedControlSideMargin = 22
		}

		NSLayoutConstraint.activate([
			tabSegmentedControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			tabSegmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
			tabSegmentedControl.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor),
			tabSegmentedControl.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor),
			tabSegmentedControl.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: tabSegmentedControlSideMargin).withPriority(.defaultHigh),
			tabSegmentedControl.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -tabSegmentedControlSideMargin).withPriority(.defaultHigh),
			tabSegmentedControl.widthAnchor.constraint(lessThanOrEqualToConstant: 358),

			contentView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
			contentView.topAnchor.constraint(equalTo: tabSegmentedControl.bottomAnchor, constant: 8),
			contentView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
			contentView.bottomAnchor.constraint(equalTo: bottomButton.topAnchor, constant: -8),

			bottomButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
			bottomButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
			bottomButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
			bottomButton.heightAnchor.constraint(equalToConstant: UIDevice.deviceType == .mac ? 60 : 44)
		])

		embedViewController(generalVC)
		embedViewController(graphicsVC)
		embedViewController(networkVC)
		embedViewController(advancedVC)

		display(tab: .general)

		updateBottomButton()

		listenToChanges()
	}

	public override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)

		if model.mode == .duringEmulation {
			cpp_setInputDisabled(true)
		}
	}

	public override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)

		MonitorResolutionManager.shared.registerSafeAreaInsets(view.safeAreaInsets)

#if !targetEnvironment(macCatalyst)
		probeRotationLock()
#endif
	}

	public override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)

		if model.mode == .duringEmulation {
			cpp_setInputDisabled(false)
		}
	}

	public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)

		MonitorResolutionManager.shared.registerSafeAreaInsets(view.safeAreaInsets)
	}

	public override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		let transition = ObjectIdentifier(coordinator)
		activeSizeTransition = transition
		super.viewWillTransition(to: size, with: coordinator)
		coordinator.animate(alongsideTransition: nil) { [weak self] _ in
			guard let self, activeSizeTransition == transition else { return }
			activeSizeTransition = nil
			updateBottomButton()
			finishBootAfterRotationIfReady()
		}
	}

	public override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		finishBootAfterRotationIfReady()
	}

	private func finishBootAfterRotationIfReady() {
		// Layout can reach landscape during rotation even when transitionCoordinator is nil.
		guard let pendingBoot,
			  activeSizeTransition == nil,
			  view.window?.windowScene?.interfaceOrientation.isLandscape == true,
			  view.bounds.width > view.bounds.height else { return }
		self.pendingBoot = nil
		let prompt = rotateToLandscapePrompt
		rotateToLandscapePrompt = nil
		// Leave UIKit's layout callback before removing the preferences window.
		DispatchQueue.main.async {
			if let prompt {
				prompt.dismiss(animated: false, completion: pendingBoot)
			} else {
				pendingBoot()
			}
		}
	}

	private var needsManualRotationToLandscape: Bool {
		guard UIDevice.isIPhoneDuo,
			  let scene = view.window?.windowScene else { return false }
		return scene.screen != UIScreen.main && !scene.interfaceOrientation.isLandscape
	}

	private func promptRotationToLandscapeThenBoot(_ bootBlock: @escaping () -> Void) {
		pendingBoot = bootBlock
		bootRotationRequestID = UUID()
		bottomButton.isEnabled = false

		let prompt = UIAlertController(
			title: "Rotate to landscape",
			message: "Turn your iPhone to landscape to boot.",
			preferredStyle: .alert
		)
		prompt.addAction(.init(title: "Cancel", style: .cancel) { [weak self] _ in
			guard let self else { return }
			pendingBoot = nil
			rotateToLandscapePrompt = nil
			bottomButton.isEnabled = true
		})
		rotateToLandscapePrompt = prompt
		present(prompt, animated: true)
	}

	private func cancelPendingBootRotation(_ message: String) {
		guard pendingBoot != nil else { return }
		pendingBoot = nil
		lockInterfaceOrientationsToLandscape = false
		bottomButton.isEnabled = true
		if #available(iOS 16.0, *) {
			setNeedsUpdateOfSupportedInterfaceOrientations()
		}
		present(UIAlertController.withMessage(message), animated: true)
	}

	private func display(tab: Tab) {
		switch tab {
		case .general:
			contentView.bringSubviewToFront(generalVC.view)
		case .graphics:
			if model.mode == .startup,
			   MonitorResolutionManager.shared.purgeUnavailableEnabledResolutions() {
				model.changeSubject.send(.selectedResolutionsChanged)
			}
			contentView.bringSubviewToFront(graphicsVC.view)
		case .network:
			contentView.bringSubviewToFront(networkVC.view)
		case .advanced:
			contentView.bringSubviewToFront(advancedVC.view)
			advancedVC.tableView.reloadData()
		}
	}

	private func embedViewController(_ vc: UIViewController) {
		vc.willMove(toParent: self)
		contentView.addSubview(vc.view)

		NSLayoutConstraint.activate([
			vc.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			vc.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			vc.view.topAnchor.constraint(equalTo: contentView.topAnchor),
			vc.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
		])

		addChild(vc)
		vc.didMove(toParent: self)
	}

	private func listenToChanges() {
		model.changeSubject.sink{ [weak self] change in
			guard let self else { return }
			switch change {
			case .changeRequiringRestartBeforeBootMade:
				model.needsRestart = true
				updateBottomButton()
			case .changeRequiringRestartAfterBootMade:
				if model.mode == .duringEmulation {
					model.needsRestart = true
					updateBottomButton()
				}
			case .alwaysLandscapeModeOptionToggled:
				updateBottomButton()
			case .quitAndRelaunchFromStikDebugRequested:
				Task {
					await self.quitAndRelaunchFromStikDebug()
				}
			default:
				break
			}
		}.store(in: &anyCancellables)
	}

	private func updateBottomButton() {
		if model.needsRestart {
			bottomButton.setTitle("Restart", for: .normal)
			return
		}

		switch model.mode {
		case .startup:
			let title: String
			if MiscellaneousSettings.current.alwaysLandscapeMode {
				title = "Boot"
			} else {
				title = UIScreen.isPortraitMode ? "Boot (portrait mode)" : "Boot (landscape mode)"
			}

			bottomButton.setTitle(title, for: .normal)
		case .duringEmulation:
			let title = "Done"
			bottomButton.setTitle(title, for: .normal)
		}
	}

	private func boot() {
        guard pendingBoot == nil else { return }
		do {
			try model.validate()

			let bootBlock = { [weak self] in
				guard let self else { return }

				MonitorResolutionManager.shared.purgeUnavailableEnabledResolutions()
				Self.writePreferences()

				removeFromParent()
				prefsWindow.rootViewController = nil
				prefsWindow.isHidden = true

				isDone = true
			}

			if UIDevice.deviceType != .mac,
			   MiscellaneousSettings.current.alwaysLandscapeMode {
				if needsManualRotationToLandscape {
					promptRotationToLandscapeThenBoot(bootBlock)
					return
				}
				lockInterfaceOrientationsToLandscape = true
				pendingBoot = bootBlock
				let requestID = UUID()
				bootRotationRequestID = requestID
				bottomButton.isEnabled = false
				if #available(iOS 16.0, *) {
					setNeedsUpdateOfSupportedInterfaceOrientations()
					view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { [weak self] error in
						Task { @MainActor in
							guard self?.bootRotationRequestID == requestID else { return }
							self?.cancelPendingBootRotation(error.localizedDescription)
						}
					}
				} else {
					UIViewController.attemptRotationToDeviceOrientation()
				}
				finishBootAfterRotationIfReady()
				DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
					guard self?.bootRotationRequestID == requestID else { return }
					self?.cancelPendingBootRotation("Rotate the device or resize the window to landscape, then tap Boot again.")
				}
			} else {
				bootBlock()
			}
		} catch PreferencesError.romFileMissing {
			bootstrapThenBoot()
		} catch PreferencesError.noMountedDiskFiles {
			if tabSegmentedControl.selectedSegmentIndex != Tab.general.rawValue {
				tabSegmentedControl.selectedSegmentIndex = Tab.general.rawValue
				display(tab: .general)
			}
			generalVC.presentNoDiskFilesError()
		} catch {}
	}

	private func presentRotationLockAlert() {
		let alertVC = UIAlertController(
			title: "Restart recommended",
			message: "If PocketShaver is already running when launched from StikDebug, iOS will refuse to lock screen rotation when booting emulation.\n\nPress 'Quit & open StikDebug' and press Enable JIT in StikDebug dialogue to enable JIT without the rotation issue.",
			preferredStyle: .alert
		)
		alertVC.addAction(.init(title: "Quit & open StikDebug", style: .default, handler: { _ in
			Task { @MainActor in
				await self.quitAndRelaunchFromStikDebug()
			}
		}))
		alertVC.addAction(.init(title: "Don't restart", style: .cancel))
		present(alertVC, animated: true)
	}

	private func bootstrapThenBoot() {
		// No changes to the disks while they are being searched
		view.isUserInteractionEnabled = false

		Task { [weak self, model] in
			let result = await model.bootstrapFromMountedDisks()

			guard let self else { return }
			view.isUserInteractionEnabled = true

			switch result {
			case .success:
				boot()
			case .incompatibleRom(let newWorldRomVersion):
				displayIncompatibleRomFoundDialogue(newWorldRomVersion)
			case .invalidFile:
				displayBootstrapFailedDialogue(
					title: "No Mac OS ROM found",
					message: "The first time you boot, PocketShaver needs to extract a ROM file from a Mac OS install disc, or from a disk with Mac OS installed. None of the mounted disks has a ROM file that PocketShaver recognizes.\n\nMount a compatible Mac OS install disc and boot again."
				)
			case .error(let error):
				present(UIAlertController.withError(error), animated: true)
			}
		}
	}

	private func displayIncompatibleRomFoundDialogue(_ romVersion: NewWorldRomVersion) {
		let message: String
		if romVersion.isInstallCompatible {
			message = "PocketShaver can run this Mac OS version, but the first time you boot it needs to extract a ROM file from a compatible disk. The mounted disk has the ROM file from '\(romVersion.description)', which cannot be used.\n\nMount a compatible Mac OS install disc as well and boot again."
		} else {
			message = "The mounted disk is not compatible with PocketShaver. It has the ROM file from '\(romVersion.description)'."
		}
		displayBootstrapFailedDialogue(title: "Mac OS ROM not compatible", message: message)
	}

	private func displayBootstrapFailedDialogue(title: String, message: String) {
		let alertVC = UIAlertController(
			title: title,
			message: message,
			preferredStyle: .alert
		)
		alertVC.addAction(.init(title: "Compatibility list", style: .default, handler: { [weak self] _ in
			let navVC = UINavigationController(rootViewController: PreferencesCompatibilityListViewController())
			self?.present(navVC, animated: true)
		}))
		alertVC.addAction(.init(title: "Ok", style: .cancel))
		present(alertVC, animated: true)
	}

	private func displayNeedsRestartDialogue() {
		let alertVC = UIAlertController(
			title: "Restart needed",
			message: "PocketShaver needs to restart for the changes to take effect",
			preferredStyle: .alert
		)
		alertVC.addAction(.init(title: "Restart", style: .default, handler: { _ in
			Task { @MainActor in
				await UNUserNotificationCenter.current().scheduleRebootNotificationAndQuit()
			}
		}))
		if model.mode == .duringEmulation {
			alertVC.addAction(.init(title: "Later", style: .cancel, handler: { [weak self] _ in
				self?.dismiss(animated: true)
			}))
		}
		present(alertVC, animated: true)
	}

	@MainActor
	private func quitAndRelaunchFromStikDebug() async {
		switch model.mode {
		case .startup:
			await StikDebugJitManager.relaunchFromStikDebug()
		case .duringEmulation:
			let alertVC = UIAlertController(
				title: "Restart needed",
				message: "To enable JIT, a restart is needed. Press 'Quit & relaunch from StikDebug' to enable JIT.",
				preferredStyle: .alert
			)
			alertVC.addAction(.init(title: "Quit & relaunch from StikDebug", style: .default, handler: { _ in
				Task { @MainActor in
					await StikDebugJitManager.relaunchFromStikDebug()
				}
			}))
			alertVC.addAction(.init(title: "Cancel", style: .cancel))
			present(alertVC, animated: true)
		}
	}

	@objc
	private func tabSegmentedControlChanged() {
		display(tab: Tab.allCases[tabSegmentedControl.selectedSegmentIndex])
	}

	@objc
	private func bottomButtonTapped() {
		PreferencesManager.shared.writePreferences()

		if model.needsRestart {
			displayNeedsRestartDialogue()
			return
		}

		switch model.mode {
		case .startup:
			boot()
		case .duringEmulation:
			dismiss(animated: true)
		}
	}

	@objc
	public static func presentStartup() -> PreferencesViewController {
		StikDebugJitManager.shared.acquireIfLaunchedByDebugger()

		let vc = PreferencesViewController(mode: .startup)

		prefsWindow.windowLevel = .normal
		prefsWindow.makeKeyAndVisible()

		prefsWindow.rootViewController = vc

		#if targetEnvironment(macCatalyst)
		prefsWindow.windowScene?.fixStaleInactiveAppearanceAtLaunch()
		#endif

		return vc
	}

	@objc
	public static func resetPrefsWindow() {
		prefsWindow.rootViewController = nil
		prefsWindow.isHidden = true
	}

	static func writePreferences() {
		PreferencesManager.shared.writePreferences()
		objc_set_emulation_orientation(MonitorResolutionManager.shared.willLaunchInPortraitMode)
		DiskManager.shared.reportWillBoot()
	}

	@objc
	public static func writePreferencesIfEligible() -> Bool {
		let model = PreferencesModel(mode: .startup)

		do {
			try model.validate()
		} catch {
			return false
		}

		writePreferences()

		return true
	}

	@objc
	public static func relaunchFromStikDebugIfEligible() {
		guard StikDebugJitManager.isStikDebugInstalled else {
			return
		}

		Task {
			await StikDebugJitManager.relaunchFromStikDebug()
		}
	}
}

#if !targetEnvironment(macCatalyst)
extension PreferencesViewController {
	// If PocketShaver was already running when StikDebug launched it, iOS refuses every geometry request
	private func probeRotationLock() {
		guard #available(iOS 16.0, *),
			  model.mode == .startup,
			  MiscellaneousSettings.current.alwaysLandscapeMode,
			  StikDebugJitManager.shared.isDebuggerAttached,
			  let windowScene = view.window?.windowScene else { return }

		let currentOrientation = UIInterfaceOrientationMask(rawValue: 1 << UInt(windowScene.interfaceOrientation.rawValue))
		windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: currentOrientation)) { [weak self] error in
			guard (error as NSError).domain == "BSActionErrorDomain" else { return }
			DispatchQueue.main.async {
				self?.presentRotationLockAlert()
			}
		}
	}
}
#endif

#if targetEnvironment(macCatalyst)
@MainActor private var staleInactiveAppearanceObserver: NSObjectProtocol?

private extension UIWindowScene {
	// Workaround for getting right tint color on UISwitch directly after app launch
	func fixStaleInactiveAppearanceAtLaunch() {
		guard #available(macCatalyst 17.0, *),
			  traitCollection.activeAppearance == .inactive,
			  let app = (NSClassFromString("NSApplication") as? NSObject.Type)?
				.value(forKey: "sharedApplication") as? NSObject,
			  (app.value(forKey: "active") as? Bool) == true
		else { return }

		traitOverrides.activeAppearance = .active

		staleInactiveAppearanceObserver = NotificationCenter.default.addObserver(
			forName: Notification.Name("NSApplicationDidResignActiveNotification"),
			object: nil,
			queue: .main
		) { [weak self] _ in
			MainActor.assumeIsolated {
				self?.traitOverrides.remove(UITraitActiveAppearance.self)
				if let observer = staleInactiveAppearanceObserver {
					NotificationCenter.default.removeObserver(observer)
					staleInactiveAppearanceObserver = nil
				}
			}
		}
	}
}
#endif
