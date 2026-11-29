//
//  PreferencesGraphicsViewController.swift
//  (C) 2026 Sierra Burkhart (sierra760)
//

import UIKit
import Combine

class PreferencesGraphicsViewController: PreferencesTableViewController {
	enum Section {
		case display
		case frameRateSetting
		case monitorResolutions
		case graphicsAcceleration
		case rendering
		case gammaRampSetting
	}

	enum Row: Hashable {
		// display (Mac Catalyst)
		case displayMode
		case displayModeInfo

		// frameRateSetting
		case frameRateSettingToggle
		case frameRateSettingInfo(PreferencesGraphicsModel.FrameRateState)

		// monitorResolutions
		case monitorResolutions(PreferencesGraphicsModel.MonitorResolutionsState)
		case monitorResolutionsInformation(Bool)

		// graphicsAcceleration
		case graphicsAccelerationNqdToggle
		case graphicsAccelerationRaveToggle
		case graphicsAccelerationGlToggle
		case graphicsAccelerationDspToggle
		case graphicsAccelerationInfo

		// rendering
		case renderingFilterModeOption(RenderingFilterMode)
		case renderingFilterModeInfo(RenderingFilterMode)

		// gammaRampSetting
		case gammaRampSetting
		case gammaRampSettingInfo
	}

	private let model: PreferencesGraphicsModel
	private let preferencesResolutionsVC: PreferencesResolutionsViewController
	private let changeSubject: PassthroughSubject<PreferencesChange, Never>

	private var dataSource: TableViewDiffableDataSource<Section, Row>!

	private let feedbackGenerator = UIImpactFeedbackGenerator(style: .medium)

	private var anyCancellables = Set<AnyCancellable>()

	init(
		mode: PreferencesLaunchMode,
		changeSubject: PassthroughSubject<PreferencesChange, Never>
	) {
		self.changeSubject = changeSubject
		model = .init(mode: mode, changeSubject: changeSubject)
		preferencesResolutionsVC = PreferencesResolutionsViewController(changeSubject: changeSubject)

		super.init(nibName: nil, bundle: nil)

		view.backgroundColor = Colors.primaryBackground
	}

	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()

		tableView.showsVerticalScrollIndicator = false
		view.translatesAutoresizingMaskIntoConstraints = false

		setupDataSource()
		listenToChanges()

		#if targetEnvironment(macCatalyst)
		LocalNotification.observe(.catalystFullscreenStateChanged, self, #selector(handleCatalystFullscreenStateChanged))
		#endif
	}

	#if targetEnvironment(macCatalyst)
	@objc private func handleCatalystFullscreenStateChanged() {
		// Fullscreen changed externally (green button, View menu, ⌃⌘F); re-read the pref.
		reloadSection(.display)
	}
	#endif

	private func listenToChanges() {
		changeSubject.sink { [weak self] change in
			guard let self else { return }
			switch change {
			case .frameRateSettingChanged:
				reloadData()
			case .selectedResolutionsChanged:
				reloadSection(.monitorResolutions)
			default:
				break
			}
		}.store(in: &anyCancellables)
	}

	private func reloadSection(_ section: Section) {
		var snapshot = dataSource.snapshot()
		snapshot.reloadSections([section])
		dataSource.apply(snapshot)
	}

	private func reloadRows(_ rows: [Row]) {
		var snapshot = dataSource.snapshot()
		snapshot.reloadItems(rows)
		dataSource.apply(snapshot)
	}

	private func setupDataSource() {
		dataSource = .init(tableView: tableView) { [weak self] tableView, indexPath, itemIdentifier in
			guard let self else { return UITableViewCell() }
			switch itemIdentifier {
			case .frameRateSettingToggle:
				return PreferencesGraphicsFrameRateSettingCell(
					initialFrameRateSetting: model.frameRateSetting
				) { [weak self] newFrameRateSetting in
					guard let self else { return }
					model.frameRateSetting = newFrameRateSetting
					feedbackGenerator.impactOccurred()
				}
			case .frameRateSettingInfo(let frameRateState):
				var text = ""
				if frameRateState.setting == .f120hz {
					text += "At 120 hz, software with uncapped framerate might behave erratic."
				}
				if model.mode == .duringEmulation,
				   frameRateState.hasChanged {
					if !text.isEmpty {
						text += " "
					}
					text += "Changes in frame rate setting requires PocketShaver to restart."
				}
				return PreferencesCardInformationCell(
					text: text
				)
			case .monitorResolutions:
				return PreferencesGraphicsEnabledMonitorResolutionsCell(
					monitorResolutionsState: model.monitorResolutionsState
				) { [weak self] in
					guard let self else { return }
					let vc = preferencesResolutionsVC
					let navVC = UINavigationController()
					navVC.viewControllers = [vc]

					present(navVC, animated: true)
				}
			case .monitorResolutionsInformation(let willBootFromCD):
				var text = "Resolutions made available to Mac OS. "
				if willBootFromCD {
					text += "List is restricted since emulation will boot from an install CD."
				} else {
					text += "Can be edited."
				}
				return PreferencesInformationCell(
					text: text
				)
			case .graphicsAccelerationNqdToggle:
				return PreferencesEnabledSettingCell(
					title: "QuickDraw 2D",
					isOn: model.nqdAccelEnabled
				) { [weak self] isOn in
					self?.model.nqdAccelEnabled = isOn
				}
			case .graphicsAccelerationRaveToggle:
				return PreferencesEnabledSettingCell(
					title: "QuickDraw 3D + RAVE",
					isOn: model.raveAccelEnabled
				) { [weak self] isOn in
					self?.model.raveAccelEnabled = isOn
				}
			case .graphicsAccelerationGlToggle:
				return PreferencesEnabledSettingCell(
					title: "OpenGL",
					isOn: model.glAccelEnabled
				) { [weak self] isOn in
					self?.model.glAccelEnabled = isOn
				}
			case .graphicsAccelerationDspToggle:
				return PreferencesEnabledSettingCell(
					title: "DrawSprocket",
					isOn: model.dspAccelEnabled
				) { [weak self] isOn in
					guard let self else { return }
					model.dspAccelEnabled = isOn
					reloadRows([.graphicsAccelerationInfo])
				}
			case .graphicsAccelerationInfo:
				let dspWarningPrefix = model.shouldShowDspAccelWarning ? "DrawSprocket acceleration can cause touch input misalignment in certain game titles. Try disabling if experiencing cursor misalignment issues.\n\n" : ""
				return PreferencesCardInformationCell(
					text: dspWarningPrefix + "Each accelerator is independent — mix and match per app to find what runs best."
				)
			case .displayMode:
				return PreferencesGraphicsDisplayModeCell(
					initialDisplayMode: model.displayMode
				) { [weak self] newMode in
					guard let self else { return }
					model.displayMode = newMode
					feedbackGenerator.impactOccurred()
				}
			case .displayModeInfo:
				return PreferencesInformationCell(
					text: "Choose whether emulation runs in a window or full screen. You can also use the window's full-screen button or the View menu — this setting stays in sync."
				)
			case .renderingFilterModeOption(let filterMode):
				return PreferencesRadioButtonChoiceCell(
					title: filterMode.label,
					isSelected: filterMode == model.renderingFilterMode
				)
			case .renderingFilterModeInfo(let filterMode):
				let text = switch filterMode {
				case .bilinear:
					"Bilinear produces a smooth image through interpolation."
				case .sharpBilinear:
					"Sharp bilinear keeps pixels crisp and evenly sized at any scale, only blending their edges. Avoids the uneven pixels of Nearest neighbor when the image doesn't scale by a whole number, which makes it a good option for the desktop and text. Low performance penalty."
				case .nearestNeighbor:
					"Nearest neighbor gives a sharp, \"retro\" pixelated look. Low performance penalty."
				case .xbr:
					"xBR works as an upscaling for 2D content. It smooths the edges of pixel art while keeping it crisp. Can be a good option for pixel art content designed for lower resolutions such as 640x480. Combine with setting Classic Mac OS Monitor setting to the games intended resolution for best result. xBR does have higher performance penalty as compared to Nearest neighbor. The filter is not active when displaying RAVE or OpenGL content."
				}
				return PreferencesInformationCell(text: text)
			case .gammaRampSetting:
				return PreferencesGraphicsGammaRampSettingCell(
					initialGammaRampSetting: model.gammaRampSetting
				) { [weak self] newGammaRampSetting in
					guard let self else { return }
					model.gammaRampSetting = newGammaRampSetting
					feedbackGenerator.impactOccurred()
				}
			case .gammaRampSettingInfo:
				return PreferencesInformationCell(
					text: "Linear gamma ramp generally produces a less color distorted image. Higher screen brightness can compensate for a potentially dark picture and, in some instances, produce a higher color dynamic. Takes effect on next resolution change or restart."
				)
			}
		}

		dataSource.sectionTitleProvider = { section in
			switch section {
			case .display:
				return "Display"
			case .frameRateSetting:
				return "Frame rate setting"
			case .monitorResolutions:
				return "Monitor resolutions"
			case .graphicsAcceleration:
				return "Graphics acceleration (experimental)"
			case .rendering:
				return "Rendering filter"
			case .gammaRampSetting:
				return "Gamma ramp"

			}
		}

		dataSource.defaultRowAnimation = .fade
		tableView.dataSource = dataSource

		reloadData()
	}

	private func reloadData() {
		var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()

		if UIDevice.deviceType == .mac {
			snapshot.appendSections([.display])
			snapshot.appendItems([
				.displayMode,
				.displayModeInfo
			])
		}

		if UIScreen.supportsHighRefreshRate {
			snapshot.appendSections([.frameRateSetting])
			snapshot.appendItems([.frameRateSettingToggle])
			if model.frameRateState.setting == .f120hz ||
				(model.mode == .duringEmulation && model.frameRateState.hasChanged) {
				snapshot.appendItems([.frameRateSettingInfo(model.frameRateState)])
			}
		}

		snapshot.appendSections([.monitorResolutions])
		snapshot.appendItems([
			.monitorResolutions(model.monitorResolutionsState),
			.monitorResolutionsInformation(model.monitorResolutionsState.willBootFromCD)
		])

		snapshot.appendSections([.graphicsAcceleration])
		snapshot.appendItems([
			.graphicsAccelerationNqdToggle,
			.graphicsAccelerationRaveToggle,
			.graphicsAccelerationGlToggle,
			.graphicsAccelerationDspToggle,
			.graphicsAccelerationInfo
		])

		snapshot.appendSections([.rendering])
		snapshot.appendItems(RenderingFilterMode.allCases.map { .renderingFilterModeOption($0) })
		snapshot.appendItems([.renderingFilterModeInfo(model.renderingFilterMode)])

		snapshot.appendSections([.gammaRampSetting])
		snapshot.appendItems([
			.gammaRampSetting,
			.gammaRampSettingInfo
		])

		dataSource.apply(snapshot)
	}

	private func updateRenderingFilterModeOptionsCells() {
		for filterMode in RenderingFilterMode.allCases {
			guard let indexPath = dataSource.indexPath(for: .renderingFilterModeOption(filterMode)),
				  let cell = tableView.cellForRow(at: indexPath) as? PreferencesRadioButtonChoiceCell else {
				continue
			}

			cell.configure(isSelected: filterMode == model.renderingFilterMode)
		}

		// The info row's identity carries the mode, so a new snapshot swaps it.
		reloadData()
	}

	override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
		switch dataSource.itemIdentifier(for: indexPath) {
		case .renderingFilterModeOption:
			return true
		default:
			return false
		}
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		guard case .renderingFilterModeOption(let filterMode) = dataSource.itemIdentifier(for: indexPath),
			  filterMode != model.renderingFilterMode else {
			return
		}

		model.renderingFilterMode = filterMode
		feedbackGenerator.impactOccurred()
		updateRenderingFilterModeOptionsCells()
	}
}

private extension RenderingFilterMode {
	var label: String {
		switch self {
		case .bilinear: "Bilinear"
		case .nearestNeighbor: "Nearest neighbor"
		case .sharpBilinear: "Sharp bilinear"
		case .xbr: "xBR"
		}
	}
}
