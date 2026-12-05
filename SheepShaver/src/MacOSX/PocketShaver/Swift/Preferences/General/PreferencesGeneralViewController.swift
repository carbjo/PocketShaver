//
//  PreferencesGeneralCreateDiskViewController.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-08-24.
//

import UIKit
import Combine

class PreferencesGeneralViewController: PreferencesTableViewController {
	enum Section {
		case setupInstructions
		case bootstrap
		case welcome
		case disks
		case shareFolder
		case gamepadOverlays
		case iPadMouse
		case twoFingerSteering
		case rightClick
		case keyboardAutoOffset
		case audio
		case hints
		case resources
	}

	enum Row: Hashable {
		// setupInstructions
		case setupInstructions

		// bootstrap
		case bootstrap
		case bootstrapError

		// welcome
		case welcome

		// disks
		case diskActionBar
		case disksEmptyState
		case disksDisk(PreferencesGeneralModel.DiskEntry)
		case disksError

		// Share folder
		case shareFolderToggle(Bool)
		case shareFolderInformation

		// gamepadOverlays
		case gamepadOverlays

		// iPadMouse
		case iPadMouse

		// twoFingerSteering
		case twoFingerSteeringInformation
		case twoFingerSteeringEnabledToggle(Bool)
		case twoFingerSteeringSettings(TwoFingerSteeringSetting)

		// rightClick
		case rightClick
		case rightClickInformation

		// keyboardAutoOffset
		case keyboardAutoOffset
		case keyboardAutoOffsetInformation

		// audio
		case audioEnabledToggle
		case audioMuteInSilentModeToggle
		case audioSilentModeInformation

		// hints
		case hintsToggle
		case hintsInformation

		// resources
		case resourcesSetupInstuctions
		case resourcesBootstrapCompatiblityList
		case resourcesTwoFingerSteeringOnboarding
		case resourcesRelativeMouseModeOnboarding
		case resourcesLicenses
	}

	enum FilePickerSource: Int {
		case romSelection
		case fileImport
	}

	private let model: PreferencesGeneralModel
	private var anyCancellables = Set<AnyCancellable>()
	private let createDiskDialogueFactory = PreferencesGeneralCreateDiskDialogueFactory()

	private var dataSource: TableViewDiffableDataSource<Section, Row>!

	private let feedbackGenerator = UIImpactFeedbackGenerator(style: .medium)

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		model = .init(
			mode: mode,
			changeSubject: changeSubject
		)

		super.init(nibName: nil, bundle: nil)

		view.backgroundColor = Colors.primaryBackground
	}

	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()

		view.translatesAutoresizingMaskIntoConstraints = false

		tableView.showsVerticalScrollIndicator = false
		tableView.delaysContentTouches = false
		PreferencesGeneralDiskCell.register(in: tableView)

		setupDataSource()
		listenToChanges()
	}

	private func listenToChanges() {
		model.changeSubject.sink { [weak self] change in
			guard let self else { return }
			switch change {
			case .gamepadLayoutsDidUpdate:
				dataSource.reloadSection(.gamepadOverlays)
			default: break
			}

		}.store(in: &anyCancellables)

		StikDebugJitManager.shared.changeSubject.sink { [weak self] change in
			switch change {
			case .statusChanged(let status):
				self?.updateJitEnabledStatus(status)
			}
		}.store(in: &anyCancellables)

		NotificationCenter.default.addObserver(self, selector: #selector(appDidResume), name: UIScene.didActivateNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(guestDidEjectDisk), name: .diskManagerGuestEjectedDisk, object: nil)
	}

	private func setupDataSource() {
		dataSource = .init(tableView: tableView) { [weak self] tableView, indexPath, itemIdentifier in
			guard let self else { return UITableViewCell() }
			switch itemIdentifier {
			case .setupInstructions:
				return PreferencesGeneralSetupInstructionsCell(
					didTapReadButton: { [weak self] in
						self?.displaySetupInstructions()
					},
					didTapCloseButton: { [weak self] in
						self?.handleSetupInstructionsDimissButtonPressed()
					}
				)
			case .bootstrap:
#if !POCKETSHAVERX
				return PreferencesGeneralBootstrapCell(
					didTapSelectInstallDiskButton: { [weak self] in
						self?.displayMacOsInstallDiskPicker()
					},
					didTapCompatibilityListButton: { [weak self] in
						guard let self else { return }

						let vc = PreferencesCompatibilityListViewController()
						let navVC = UINavigationController()
						navVC.viewControllers = [vc]

						present(navVC, animated: true)
					},
					didTapDoneButton: { [weak self] in
						guard let self else { return }

						model.shouldDisplayBootstrapSection = false

						reloadData()
					}
				)
#else
				fatalError()
#endif
			case .bootstrapError:
				return PreferencesGeneralErrorCell(
					title: "You need to bootstrap PocketShaver"
				)
			case .welcome:
				return PreferencesGeneralWelcomeCell()
			case .diskActionBar:
				return PreferencesGeneralDiskActionBarCell(
					stikDebugJitStatus: StikDebugJitManager.shared.status,
					didTapOpenShareFolderButton: { [weak self] in
						self?.openDocumentsFolder()
					},
					didTapReloadButton: { [weak self] in
						self?.reloadFileList()

						UINotificationFeedbackGenerator().notificationOccurred(.success)
					},
					didTapCreateAction: { [weak self] in
						self?.displayCreateDiskDialogue()
					},
					didTapImportAction: { [weak self] in
						self?.displayFileImport()
					},
					didTapJitEnabledAction: { [weak self] in
						self?.displayJitEnabledDialogue()
					},
					didTapJitDisabledAction: { [weak self] in
						guard let self else { return }
						if model.isStikDebugInstalled {
							model.changeSubject.send(.quitAndRelaunchFromStikDebugRequested)
						} else {
							displayStikDebugSetupInstructions()
						}
					}
				)
			case .disksEmptyState:
				let subtitles: [(String, StringTagConfig)]
				switch UIDevice.deviceType {
				case .iPhone,
						.iPad:
					subtitles = [
						(
							"Tap <img/> to create or import a disk file",
							.init(
								images: [
									Assets.plus.asSymbolImage()
								]
							)
						),
						(
							"Alternatively, add a file manually to PocketShaver share folder and tap <img/>",
							.init(
								images: [
									ImageResource.arrowTriangleheadCounterclockwiseRotate90.asSymbolImage()
								]
							)
						)
					]
				case .mac:
					subtitles = [
						(
							"Click <img/> to create or import a disk file",
							.init(
								images: [
									Assets.plus.asSymbolImage()
								]
							)
						),
						(
							"Alternatively, add a file manually to PocketShaver share folder and click <img/>",
							.init(
								images: [
									ImageResource.arrowTriangleheadCounterclockwiseRotate90.asSymbolImage()
								]
							)
						),
						(
							"Click <img/> to open the share folder in Finder",
							.init(
								images: [
									Assets.folder
								]
							)
						)
					]
				}

				return PreferencesEmptyStateCell(
					title: "No disk files found",
					subtitles: subtitles
				)
			case .disksDisk(let diskEntry):
				let cell = tableView.dequeueReusableCell(withIdentifier: PreferencesGeneralDiskCell.reuseIdentifier, for: indexPath) as! PreferencesGeneralDiskCell
				let disk = model.disk(forFilename: diskEntry.filename)!
				cell.configure(
					disk: disk,
					didSetIsEnabled: { [weak self] filename, isOn in
						guard let self else { return }

						if !isOn && model.disablingRemovesDiscFromGuestDrive(filename: filename) {
							confirmRemovingDiscFromGuest(filename: filename)
							return
						}

						let willWaitForDrive = isOn && model.enablingQueuesDiscInGuest(filename: filename)
						applyDiskEnabled(filename: filename, isOn: isOn)
						if willWaitForDrive {
							displayAllDrivesInUseAlert(filename: filename)
						}
					},
					didSetDiskType: { [weak self] filename, diskType in
						guard let self else { return }

						model.setDiskType(filename: filename, diskType:diskType)
						reloadData()
						UINotificationFeedbackGenerator().notificationOccurred(.success)
					}
				)
				return cell
			case .disksError:
				return PreferencesGeneralErrorCell(
					title: "Must select to mount at least one disk file"
				)
			case .shareFolderToggle(let isOn):
				return PreferencesEnabledSettingCell(
					title: "Share Documents folder",
					isOn: isOn
				) { [weak self] isOn in
					self?.didSetShareFolderEnabled(isOn)
				}
			case .shareFolderInformation:
				let filesApp = UIDevice.deviceType == .mac ? "Finder" : "the Files app"
				return PreferencesCardInformationCell(
					text: "PocketShaver's Documents folder appears in Mac OS as a read-only CD named <b>\(DiskManager.shareFolderVolumeName)</b>. Put files in the folder with \(filesApp) to copy them into Mac OS. The CD shows the folder as it was when it was inserted: to see later changes, switch this off and on again."
				)
			case .gamepadOverlays:
				return PreferencesGeneralGamepadOverlaysCell(
					containerVC: self,
					gamepadConfigs: model.gamepadConfigs
				) { [weak self] in
						guard let self else { return }
						let vc = PreferencesGamepadManageViewController(changeSubject: model.changeSubject)
						let navVC = UINavigationController()
						navVC.viewControllers = [vc]

						present(navVC, animated: true)
					}
			case .iPadMouse:
				return PreferencesGeneralIPadMouseCell(
					initialIPadMouseSetting: model.isIPadMouseEnabled
				) { [weak self] newValue in
					guard let self else { return }

					model.isIPadMouseEnabled = newValue
					reloadData()
					feedbackGenerator.impactOccurred()
				}
			case .twoFingerSteeringInformation:
				return PreferencesInformationCell(
					text: "Two finger steering is an alternative way to control the mouse without obscuring the cursor with your finger. Read the <link>onboarding</link> to get started.",
					upperMargin: .medium,
					separatorHidden: false
				) { [weak self] in
					guard let self else { return }
					let vc = PreferencesTwoFingerSteeringOnboardingViewController()
					let navVC = UINavigationController()
					navVC.viewControllers = [vc]

					present(navVC, animated: true)
				}
			case .twoFingerSteeringEnabledToggle(let secondFingerClickIsEnabled):
				return PreferencesEnabledSettingCell(
					title: "Two finger steering enabled",
					isOn: secondFingerClickIsEnabled
				) { [weak self] isOn in
					guard let self else { return }

					model.twoFingerSteeringSetting = isOn ? .clickPlusSwipePlusBootInHoverMode : .off
					reloadData()
				}
			case .twoFingerSteeringSettings(let twoFingerSteeringSetting):
				return PreferencesGeneralTwoFingerSteeringDetailsCell(
					twoFingerSteeringSetting: twoFingerSteeringSetting
				) { [weak self] in
					guard let self else { return }

					let vc = PreferencesTwoFingerSteeringDetailsViewController { [weak self] in
						self?.reloadData()
					}
					let navVC = UINavigationController()
					navVC.viewControllers = [vc]

					present(navVC, animated: true)
				}
			case .rightClick:
				return PreferencesGeneralRightClickCell(
					initialRightClickSetting: model.rightClickSetting
				) { [weak self] newSetting in
					guard let self else { return }

					model.rightClickSetting = newSetting
					feedbackGenerator.impactOccurred()
				}
			case .rightClickInformation:
				let text: String
				switch UIDevice.deviceType {
				case .iPhone:
					text = "Right click can be performed with a gamepad button."
				case .iPad:
					text = "If using bluetooth mouse, right click has to explicitly be enabled in iOS settings under General > Trackpad and Mouse > Secondary click.\nRight click can also be performed with a gamepad button."
				case .mac:
					text = "Controls what a right mouse click does."
				}

				return PreferencesInformationCell(
					text: text
				)
			case .keyboardAutoOffset:
				return PreferencesGeneralKeyboardAutoOffsetCell(initialKeyboardAutoOffsetSetting: model.keyboardAutoOffsetSetting) { [weak self] newSetting in
					guard let self else { return }
					
					model.keyboardAutoOffsetSetting = newSetting
					feedbackGenerator.impactOccurred()
				}
			case .keyboardAutoOffsetInformation:
				return PreferencesInformationCell(
					text: "Controls how the screen scrolls when you three finger swipe up to present keyboard."
				)
			case .audioEnabledToggle:
				return PreferencesEnabledSettingCell(
					title: "Audio enabled",
					isOn: model.audioEnabled
				) { [weak self] newValue in
					self?.model.audioEnabled = newValue
					self?.reloadData()
				}
			case .audioMuteInSilentModeToggle:
				return PreferencesEnabledSettingCell(
					title: "Mute in silent mode",
					isOn: model.muteInSilentMode
				) { [weak self] newValue in
					self?.model.muteInSilentMode = newValue
					self?.reloadData()
				}
			case .audioSilentModeInformation:
				return PreferencesInformationCell(
					text: "PocketShaver will be muted in silent mode if audio output is speaker."
				)
			case .hintsToggle:
				return PreferencesEnabledSettingCell(
					title: "Show hints",
					isOn: model.showHints
				) { [weak self] newValue in
					self?.model.showHints = newValue
				}
			case .hintsInformation:
				return PreferencesInformationCell(
					text: "Gamepad overlay names are shown even when hints are turned off."
				)
			case .resourcesSetupInstuctions:
				return PreferencesAdvancedMiscellaneousCell(
					title: "Setup instructions"
				)
			case .resourcesBootstrapCompatiblityList:
				return PreferencesAdvancedMiscellaneousCell(
					title: "Bootstrap compatibility list"
				)
			case .resourcesTwoFingerSteeringOnboarding:
				return PreferencesAdvancedMiscellaneousCell(
					title: "Two finger steering onboarding"
				)
			case .resourcesRelativeMouseModeOnboarding:
				return PreferencesAdvancedMiscellaneousCell(
					title: "Relative mouse mode onboarding"
				)
			case .resourcesLicenses:
				return PreferencesAdvancedMiscellaneousCell(
					title: "Licenses"
				)
			}
		}

		dataSource.sectionTitleProvider = { section in
			switch section {
			case .setupInstructions:
				return nil
			case .bootstrap:
				return nil
			case .welcome:
				return nil
			case .disks:
				// iPhone stays unlabeled for space; iPad and Mac get the heading.
				return UIDevice.deviceType == .iPhone ? nil : "Disks"
			case .shareFolder:
				return "Share folder"
			case .gamepadOverlays:
				return "Gamepad overlays"
			case .iPadMouse:
				return "Input mode"
			case .twoFingerSteering:
				return "Two finger steering"
			case .rightClick:
				return "Right click"
			case .keyboardAutoOffset:
				return "Software keyboard screen offset"
			case .audio:
				return "Audio"
			case .hints:
				return "Hints"
			case .resources:
				return "Resources"
			}
		}

		dataSource.canEditProvider = { [weak self] identifier in
			guard let self,
				  case .disksDisk(let diskEntry) = identifier else {
				return false
			}

			let disk = model.disk(forFilename: diskEntry.filename)!

			return !disk.isEnabled
		}

		dataSource.commitEditProvider = { [weak self] identifier, editingStyle in
			guard let self,
				  case .disksDisk(let diskEntry) = identifier,
				  editingStyle == .delete else {
				return
			}

			let disk = model.disk(forFilename: diskEntry.filename)!
			model.deleteDisk(disk)

			reloadData()
		}

		dataSource.defaultRowAnimation = .fade
		tableView.dataSource = dataSource

		reloadData()
	}

	private func applyDiskEnabled(filename: String, isOn: Bool) {
		if #unavailable(iOS 16.0) {
			// iOS 15 can't handle code below
			model.setDiskEnabled(filename: filename, isEnabled: isOn)
			reloadData()
			return
		}

		// The following muddle instead of a simple call to reloadData() is to make the
		// cell do a _move_ animation rather than fade when switching the mount toggle.
		let baselineDisk = model.disk(forIndex: 0)
		let baselineDiskEntry = model.diskEntry(for: baselineDisk)
		let baselineDiskIndexPath = dataSource.indexPath(for: .disksDisk(baselineDiskEntry))!
		let baselineDiskRowIndex = baselineDiskIndexPath.row
		let diskSectionIndex = baselineDiskIndexPath.section

		let change = model.setDiskEnabled(filename: filename, isEnabled: isOn)

		let prevIndexPath = IndexPath(row: baselineDiskRowIndex + change.prevIndex, section: diskSectionIndex)
		let newIndexPath = IndexPath(row: baselineDiskRowIndex + change.newIndex, section: diskSectionIndex)

		tableView.performBatchUpdates {
			self.dataSource.tableView(self.tableView, moveRowAt: prevIndexPath, to: newIndexPath) { [weak self] in
				self?.reloadData(animatingDifferences: false) // To update snapshot
			}
		}
	}

	private func displayAllDrivesInUseAlert(filename: String) {
		let alertVC = UIAlertController(
			title: "All CD drives in use",
			message: "\(filename) will go in as soon as a drive is free. Eject a disc in Mac OS X (drag it to the Trash), and \(filename) is inserted a few seconds later.",
			preferredStyle: .alert
		)
		alertVC.addAction(.init(title: "OK", style: .default))
		present(alertVC, animated: true)
	}

	private func confirmRemovingDiscFromGuest(filename: String) {
		confirmRemovingDiscFromGuest(
			discName: filename,
			remove: { [weak self] in
				self?.applyDiskEnabled(filename: filename, isOn: false)
			},
			cancel: { [weak self] in
				self?.reloadDiskRow(filename: filename)
			}
		)
	}

	private func confirmRemovingDiscFromGuest(discName: String, remove: @escaping () -> Void, cancel: @escaping () -> Void) {
		// Mac OS X locks a mounted disc in its drive and never notices it vanishing, so pulling it
		// from here leaves a dead volume on the guest desktop. Ejecting in the guest is the clean way.
		let alertVC = UIAlertController(
			title: "Eject in Mac OS X first",
			message: "\(discName) is in a drive. To swap it, eject it in Mac OS X (drag it to the Trash); this switch then turns off by itself.\n\nRemoving it from here instead leaves a broken disc icon in Mac OS X, and files open on it may be lost.",
			preferredStyle: .alert
		)
		alertVC.addAction(.init(title: "Remove Anyway", style: .destructive, handler: { _ in
			remove()
		}))
		alertVC.addAction(.init(title: "OK", style: .cancel, handler: { _ in
			cancel()
		}))
		present(alertVC, animated: true)
	}

	private func didSetShareFolderEnabled(_ isOn: Bool) {
		let discName = DiskManager.shareFolderVolumeName

		if !isOn && model.disablingShareFolderRemovesDiscFromGuestDrive {
			confirmRemovingDiscFromGuest(
				discName: discName,
				remove: { [weak self] in
					self?.applyShareFolderEnabled(false)
				},
				cancel: { [weak self] in
					self?.reloadShareFolderToggle()
				}
			)
			return
		}

		let willWaitForDrive = isOn && model.enablingShareFolderQueuesDiscInGuest
		applyShareFolderEnabled(isOn)
		if willWaitForDrive {
			displayAllDrivesInUseAlert(filename: discName)
		}
	}

	private func applyShareFolderEnabled(_ isOn: Bool) {
		model.setShareFolderEnabled(isOn)
		reloadData()
	}

	/// Flips the share folder switch back to the model's state after a cancelled change.
	private func reloadShareFolderToggle() {
		var snapshot = dataSource.snapshot()
		snapshot.reloadItems([.shareFolderToggle(model.isShareFolderEnabled)])
		dataSource.apply(snapshot, animatingDifferences: false)
	}

	/// Redraws disk rows from the model (all of them when filename is nil), e.g. to flip a switch
	/// back after a cancelled change. Rows are identified by position and name, not by the switch.
	private func reloadDiskRow(filename: String?) {
		var snapshot = dataSource.snapshot()
		let rows = snapshot.itemIdentifiers.filter {
			if case .disksDisk(let entry) = $0 {
				return filename == nil || entry.filename == filename
			}
			return false
		}
		snapshot.reloadItems(rows)
		dataSource.apply(snapshot, animatingDifferences: false)
	}

	@objc
	private func guestDidEjectDisk() {
		reloadData(animatingDifferences: false, reloadingDiskRows: true)
	}

	private func reloadData(
		animatingDifferences: Bool = true,
		reloadingDiskRows: Bool = false,
		completion: (() -> Void)? = nil
	) {
		var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()

		if !model.hasDismissedSetupInstructions {
			snapshot.appendSections([.setupInstructions])
			snapshot.appendItems([.setupInstructions])
		}

#if !POCKETSHAVERX
		if model.shouldDisplayBootstrapSection {
			snapshot.appendSections([.bootstrap])
			snapshot.appendItems([.bootstrap])
			if model.isDisplayingRomFileMissingError {
				snapshot.appendItems([.bootstrapError])
			}
		} else if UIDevice.deviceType == .mac,
		   model.mode == .startup {
			snapshot.appendSections([.welcome])
			snapshot.appendItems([.welcome])
		}
#else
		if UIDevice.deviceType == .mac,
		   model.mode == .startup {
			snapshot.appendSections([.welcome])
			snapshot.appendItems([.welcome])
		}
#endif

		snapshot.appendSections([.disks])
		snapshot.appendItems([.diskActionBar])
		if model.numberOfDisks == 0 {
			snapshot.appendItems([.disksEmptyState])
		} else {
			for diskIndex in 0..<model.numberOfDisks {
				let disk = model.disk(forIndex: diskIndex)
				let diskEntry = PreferencesGeneralModel.DiskEntry(
					index: diskIndex,
					filename: disk.filename,
					type: disk.type
				)
				snapshot.appendItems([.disksDisk(diskEntry)])
			}
		}

		if model.isDisplayingNoDiskFilesError {
			snapshot.appendItems([.disksError])
		}

		snapshot.appendSections([.shareFolder])
		snapshot.appendItems([.shareFolderToggle(model.isShareFolderEnabled)])
		if model.isShareFolderEnabled {
			snapshot.appendItems([.shareFolderInformation])
		}

		if UIDevice.deviceType != .mac {
			snapshot.appendSections([.gamepadOverlays])
			snapshot.appendItems([.gamepadOverlays])

			if UIDevice.deviceType == .iPad {
				snapshot.appendSections([.iPadMouse])
				snapshot.appendItems([.iPadMouse])
			}

			if !model.isIPadMouseEnabled {
				let isTwoFingerSteeringEnabled = model.twoFingerSteeringSetting != .off
				snapshot.appendSections([.twoFingerSteering])
				snapshot.appendItems([
					.twoFingerSteeringInformation,
					.twoFingerSteeringEnabledToggle(isTwoFingerSteeringEnabled)
				])
				if isTwoFingerSteeringEnabled {
					snapshot.appendItems([
						.twoFingerSteeringSettings(model.twoFingerSteeringSetting)
					])
				}
			}
		}

#if !POCKETSHAVERX
		// Mac OS X gets a real secondary click; the modifier choice is classic only
		snapshot.appendSections([.rightClick])
		snapshot.appendItems([
			.rightClick,
			.rightClickInformation
		])
#endif

		if UIDevice.deviceType != .mac {
			snapshot.appendSections([.keyboardAutoOffset])
			snapshot.appendItems([
				.keyboardAutoOffset,
				.keyboardAutoOffsetInformation
			])
		}

		snapshot.appendSections([.audio])
		snapshot.appendItems([.audioEnabledToggle])
		let showsMuteInSilentModeToggle = UIDevice.deviceType != .mac && model.audioEnabled
		if showsMuteInSilentModeToggle {
			snapshot.appendItems([.audioMuteInSilentModeToggle])
		}
		if showsMuteInSilentModeToggle && model.muteInSilentMode {
			snapshot.appendItems([.audioSilentModeInformation])
		}

		if UIDevice.deviceType != .mac {
			snapshot.appendSections([.hints])
			snapshot.appendItems([.hintsToggle])
			if UIDevice.deviceType != .mac {
				snapshot.appendItems([.hintsInformation])
			}
		}

		snapshot.appendSections([.resources])
#if !POCKETSHAVERX
		snapshot.appendItems([
			.resourcesSetupInstuctions,
			.resourcesBootstrapCompatiblityList
		])
#endif
		if UIDevice.deviceType != .mac {
			snapshot.appendItems([.resourcesTwoFingerSteeringOnboarding])
		}
		snapshot.appendItems([
			.resourcesRelativeMouseModeOnboarding,
			.resourcesLicenses
		])

		if reloadingDiskRows {
			let currentItems = Set(dataSource.snapshot().itemIdentifiers)
			let diskRows = snapshot.itemIdentifiers.filter {
				if case .disksDisk = $0 {
					return currentItems.contains($0)
				}
				return false
			}
			snapshot.reloadItems(diskRows)
		}

		dataSource.apply(
			snapshot,
			animatingDifferences: animatingDifferences,
			completion: completion
		)
	}

	func presentRomFileMissingError() {
		let bootstrapCellIndexPath = dataSource.indexPath(for: .bootstrap)!

		model.isDisplayingRomFileMissingError = true

		tableView.scrollToRow(at: bootstrapCellIndexPath, at: .top, animated: true)

		reloadData()
	}

	func presentNoDiskFilesError() {
		let sectionAfterDiskIndex = dataSource.snapshot().indexOfSection(.disks)! + 1
		let afterDiskIndexPath = IndexPath(row: 0, section: sectionAfterDiskIndex)

		model.isDisplayingNoDiskFilesError = true

		tableView.scrollToRow(at: afterDiskIndexPath, at: .bottom, animated: true)

		reloadData()
	}

	private func displaySetupInstructions() {
		let vc = PreferencesSetupInstructionsViewController()
		let navVC = UINavigationController()
		navVC.viewControllers = [vc]

		present(navVC, animated: true)
	}

	// MARK: - JIT

	private func updateJitEnabledStatus(_ status: StikDebugJitStatus) {
		guard let indexPath = dataSource.indexPath(for: .diskActionBar),
			  let cell = tableView.cellForRow(at: indexPath) as? PreferencesGeneralDiskActionBarCell else {
			return
		}

		cell.configure(stikDebugJitStatus: status)
	}

	private func displayJitEnabledDialogue() {
		let alertVC = UIAlertController(
			title: "Congratulations",
			message: "PocketShaver \(model.mode == .startup ? "will boot" : "has booted") with JIT. Enjoy!",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func displayStikDebugSetupInstructions() {
		let vc = StikDebugSetupInstructionsViewController()
		let navVc = UINavigationController()
		navVc.viewControllers = [vc]
		present(navVc, animated: true)
	}

	// MARK: - Bootstrapping

	private func displayMacOsInstallDiskPicker() {
		let pickerVC = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
		pickerVC.delegate = self
		pickerVC.view.tag = FilePickerSource.romSelection.rawValue

		present(pickerVC, animated: true)
	}

	private func animateBootstrapCompleted() {
		guard let cell = tableView.visibleCells.first(where: { $0 is PreferencesGeneralBootstrapCell }) as? PreferencesGeneralBootstrapCell else {
			return
		}

		cell.displayBootstrapCompleted()
		tableView.beginUpdates()
		tableView.endUpdates()
	}

	private func displayNoRomFoundDialogue() {
		let alertVC = UIAlertController(
			title: "Mac OS install disc image not compatible",
			message: "The provided file is not a compatible Mac OS install disc image for bootstrapping PocketShaver. Check 'Compatibility list' for guidence.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	private func displayIncompatibleRomFoundDialogue(_ romType: NewWorldRomVersion) {
		let alertVC: UIAlertController
		if romType.isInstallCompatible {
			alertVC = UIAlertController(
				title: "Almost.. but cannot bootrap with this file",
				message: "PocketShaver can run this OS version, and you can use this disc for installing Mac OS onto a disk drive later. But the disc file cannot be used for bootstrapping.\nThe file is identified as belonging to category '\(romType.description)'. Check 'Bootstrap compatibility list' for guidence.",
				preferredStyle: .alert
			)
		} else {
			alertVC = UIAlertController(
				title: "Not compatible",
				message: "The provided file is a Mac OS disc install image, but not compatible with PocketShaver. The file is identified as belonging to category '\(romType.description)'. Check 'Bootstrap compatibility list' for guidence.",
				preferredStyle: .alert
			)
		}

		alertVC.addAction(.init(title: "Ok", style: .default))

		present(alertVC, animated: true)
	}

	// MARK: - Create disk

	private func displayCreateDiskDialogue() {
		let alertVC = createDiskDialogueFactory.create { [weak self] specification in
			guard let self else { return }

			do {
				let newDisk = try model.createNewDisk(
					name: specification.name,
					sizeInMb: specification.size
				)
				reloadData { [weak self] in
					guard let self,
						  let newDisk else {
						return
					}

					scrollToDiskIfNotVisible(newDisk)
				}
			} catch PreferencesGeneralError.fileCreationInvalidSize {
				let invalidSizeAlertVC = UIAlertController.withMessage("An invalid file size was given")
				present(invalidSizeAlertVC, animated: true)
			} catch PreferencesGeneralError.fileWithFilenameAleadyExists {
				let fileExistsAlertVC = UIAlertController.withMessage("A file with that name already exists")
				present(fileExistsAlertVC, animated: true)
			} catch {
				let otherErrorAlertVC = UIAlertController.withMessage("Something went wrong when trying to create the file")
				present(otherErrorAlertVC, animated: true)
			}
		}

		present(alertVC, animated: true)
	}

	// MARK: - Resize disk

	private func resizeDiskMenu(filename: String) -> UIMenu? {
		guard model.isResizableFormat(filename: filename) else {
			return nil
		}

		let action = UIAction(
			title: "Resize…",
			image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")
		) { [weak self] _ in
			self?.displayResizeDiskDialogue(filename: filename)
		}

		if !model.canResizeDisks {
			action.attributes = .disabled
			if #available(iOS 16.0, *) {
				action.subtitle = "Only possible before the emulator boots"
			}
		}

		return UIMenu(children: [action])
	}

	private func displayResizeDiskDialogue(filename: String) {
		guard let currentSize = model.resizableDiskSize(filename: filename) else {
			present(UIAlertController.withMessage("This disk file can't be resized"), animated: true)
			return
		}

		let bytesPerMb: Int64 = 1048576
		let currentSizeInMb = Int(currentSize / bytesPerMb)

		let alertVC = UIAlertController(
			title: "Resize disk",
			message: "\(filename) is \(currentSizeInMb) MB.\n\nThis changes the size of the disk, not of the volume on it. After making the disk larger, expand the volume from within Mac OS X (Disk Utility, or diskutil resizeVolume in Terminal) to use the new space.",
			preferredStyle: .alert
		)
		alertVC.addTextField { textField in
			textField.text = "\(currentSizeInMb)"
			textField.keyboardType = .numberPad

			let unitLabel = UILabel()
			unitLabel.text = "MB"
			unitLabel.font = textField.font
			unitLabel.textColor = .gray
			textField.rightView = unitLabel
			textField.rightViewMode = .always
		}

		alertVC.addAction(.init(title: "Cancel", style: .cancel))
		alertVC.addAction(.init(title: "Resize", style: .default) { [weak self, weak alertVC] _ in
			guard let self else { return }

			let newSizeInMb = Int(alertVC?.textFields?.first?.text ?? "") ?? 0
			guard newSizeInMb > 0 else {
				present(UIAlertController.withMessage("An invalid file size was given"), animated: true)
				return
			}

			let newSize = Int64(newSizeInMb) * bytesPerMb
			if newSize == currentSize {
				return
			}

			if newSize < currentSize {
				confirmShrinkingDisk(filename: filename, sizeInMb: newSizeInMb)
			} else {
				resizeDisk(filename: filename, sizeInMb: newSizeInMb)
			}
		})

		present(alertVC, animated: true)
	}

	private func confirmShrinkingDisk(filename: String, sizeInMb: Int) {
		let alertVC = UIAlertController(
			title: "Make disk smaller?",
			message: "Everything stored past \(sizeInMb) MB on the disk is permanently removed. Unless the volume on it has first been shrunk to fit from within Mac OS X, the volume will be damaged and its data lost.",
			preferredStyle: .alert
		)

		alertVC.addAction(.init(title: "Cancel", style: .cancel))
		alertVC.addAction(.init(title: "Make smaller", style: .destructive) { [weak self] _ in
			self?.resizeDisk(filename: filename, sizeInMb: sizeInMb)
		})

		present(alertVC, animated: true)
	}

	private func resizeDisk(filename: String, sizeInMb: Int) {
		do {
			try model.resizeDisk(filename: filename, sizeInMb: sizeInMb)
			UINotificationFeedbackGenerator().notificationOccurred(.success)
		} catch {
			present(UIAlertController.withMessage("Something went wrong when trying to resize the disk"), animated: true)
		}
	}

	private func reloadFileList() {
		Task { [weak self] in
			guard let self else { return }
			try await model.didSelectReload()
			reloadData()
		}
	}

	// MARK: - File import

	private func displayFileImport() {
		let pickerVC = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
		pickerVC.delegate = self
		pickerVC.view.tag = FilePickerSource.fileImport.rawValue

		present(pickerVC, animated: true)
	}

	private func handleSetupInstructionsDimissButtonPressed() {
		if InformationConsumption.current.hasReadSetupInstructions {
			let alertVC = UIAlertController(
				title: "Information",
				message: "Setup instructions will still be accessible from the Resources section at the bottom of this tab.",
				preferredStyle: .alert
			)

			alertVC.addAction(.init(title: "Ok", style: .default, handler: { [weak self] _ in
				guard let self else { return }
				model.reportHasDismissedSetupInstructions()
				reloadData()
			}))

			present(alertVC, animated: true)
		} else {
			let alertVC = UIAlertController(
				title: "Warning",
				message: "Step 5 & 8 of setup instructions are non-trivial and must be follwed for succesful setup.\nIf setup instructions is dismissed from here, it can still be accessed from the Resources section at the bottom of this tab.",
				preferredStyle: .alert
			)

			alertVC.addAction(.init(title: "Dismiss", style: .default, handler: { [weak self] _ in
				guard let self else { return }
				model.reportHasDismissedSetupInstructions()
				reloadData()
			}))

			alertVC.addAction(.init(title: "Cancel", style: .cancel))

			present(alertVC, animated: true)
		}
	}

	private func scrollToDiskIfNotVisible(_ disk: Disk) {
		let diskEntry = model.diskEntry(for: disk)
		guard let cellIndexPath = dataSource.indexPath(for: .disksDisk(diskEntry)) else { return }

		let cell = dataSource.tableView(tableView, cellForRowAt: cellIndexPath)
		if !tableView.visibleCells.contains(cell) {
			tableView.scrollToRow(at: cellIndexPath, at: .middle, animated: true)
		}
	}

	// MARK: - Open documents folder

	private func openDocumentsFolder() {
		// Only works on mac. And is only needed there, too.
		UIApplication.shared.open(FileManager.documentUrl)
	}

	// MARK: - Actions

	@objc
	private func appDidResume() {
		Task { @MainActor [weak self] in
			self?.reloadFileList()
		}
	}
}

// MARK: - UITableViewDelegate

extension PreferencesGeneralViewController {
	override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
		let sectionType = dataSource.sectionIdentifier(for: indexPath.section)

		switch sectionType {
		case .resources:
			return true
		default:
			return false
		}
	}

	override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
		guard case .disksDisk(let diskEntry) = dataSource.itemIdentifier(for: indexPath),
			  let menu = resizeDiskMenu(filename: diskEntry.filename) else {
			return nil
		}

		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
			menu
		}
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		let sectionType = dataSource.sectionIdentifier(for: indexPath.section)
		let itemIdentifier = dataSource.itemIdentifier(for: indexPath)

		switch (sectionType, itemIdentifier) {
		case (.resources, .resourcesSetupInstuctions):
			let vc = PreferencesSetupInstructionsViewController()
			let navVC = UINavigationController()
			navVC.viewControllers = [vc]

			present(navVC, animated: true)
		case (.resources, .resourcesBootstrapCompatiblityList):
			let vc = PreferencesCompatibilityListViewController()
			let navVC = UINavigationController()
			navVC.viewControllers = [vc]

			present(navVC, animated: true)
		case (.resources, .resourcesTwoFingerSteeringOnboarding):
			let vc = PreferencesTwoFingerSteeringOnboardingViewController()
			let navVC = UINavigationController()
			navVC.viewControllers = [vc]

			present(navVC, animated: true)
		case (.resources, .resourcesRelativeMouseModeOnboarding):
			let vc = PreferencesRelativeMouseModeOnboardingViewController()
			let navVC = UINavigationController()
			navVC.viewControllers = [vc]

			present(navVC, animated: true)
		case (.resources, .resourcesLicenses):
			let vc = PreferencesLicensesViewController()
			let navVC = UINavigationController()
			navVC.viewControllers = [vc]

			present(navVC, animated: true)
		default:
			fatalError()
		}
	}
}

// MARK: - UIDocumentPickerDelegate

extension PreferencesGeneralViewController: UIDocumentPickerDelegate {
	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else {
			return
		}

		switch FilePickerSource(rawValue: controller.view.tag)! {
		case .romSelection:
			Task { [weak self, model] in
				guard let self else { return }
				let validationResult = await model.didSelectMacOsInstallDiskCandidate(url: url)
				switch validationResult {
				case .success:
					animateBootstrapCompleted()
				case .incompatibleRom(let newWorldRomVersion):
					displayIncompatibleRomFoundDialogue(newWorldRomVersion)
				case .invalidFile:
					displayNoRomFoundDialogue()
				case .error(let error):
					let errorVC = UIAlertController.withError(error)
					present(errorVC, animated: true)
				}
			}
		case .fileImport:
			Task { [weak self, model] in
				guard let self else { return }
				do {
					let newDisk = try await model.didSelectFileImport(url: url)
					reloadData { [weak self] in
						guard let self,
							  let newDisk else {
							return
						}

						scrollToDiskIfNotVisible(newDisk)
					}
				} catch PreferencesGeneralError.fileImportWrongSuffix {
					let supportedFormatsString = DiskManager.supportedFileExtensions.map({ ".\($0)" }).joined(separator: ", ")
					let wrongSuffixAlertVC = UIAlertController.withMessage("The file has an unsupported suffix. The supported suffixes are \(supportedFormatsString).")
					present(wrongSuffixAlertVC, animated: true)
				} catch PreferencesGeneralError.fileWithFilenameAleadyExists {
					let fileExistsAlertVC = UIAlertController.withMessage("A file with that name already exists")
					present(fileExistsAlertVC, animated: true)
				} catch {
					let errorVC = UIAlertController.withError(error)
					present(errorVC, animated: true)
				}
			}
		}
	}
}
