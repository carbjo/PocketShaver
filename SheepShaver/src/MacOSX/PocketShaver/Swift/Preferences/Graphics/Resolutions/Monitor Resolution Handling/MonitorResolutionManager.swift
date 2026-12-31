//
//  MonitorResolutions.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-18.
//

import UIKit

enum MonitorResolutionCategory: String, Equatable, CaseIterable, Hashable {
	case pixelAlignedPortrait
	case pixelAlignedLandscape
	case standardResolution
	case standardWidthPortrait
	case standardHeightLandscape
}

struct MonitorResolution: Equatable, Hashable {
	let width: Int
	let height: Int
}

struct MonitorResolutionOption: Equatable, Hashable {
	let category: MonitorResolutionCategory
	let resolution: MonitorResolution
	let auxillaryInformation: String?

	init(category: MonitorResolutionCategory, resolution: MonitorResolution, auxillaryInformation: String? = nil) {
		self.category = category
		self.resolution = resolution
		self.auxillaryInformation = auxillaryInformation
	}
}

private extension MonitorResolutionOption {
	init?(persisted: PersistedMonitorResolutionsV1.Option) {
		guard let category = MonitorResolutionCategory(persisted: persisted.category),
			  let width = persisted.resolution?.width,
			  let height = persisted.resolution?.height else {
			return nil
		}

		self.init(
			category: category,
			resolution: .init(width: width, height: height),
			auxillaryInformation: persisted.auxillaryInformation
		)
	}

	var persisted: PersistedMonitorResolutionsV1.Option {
		.init(
			category: category.rawValue,
			resolution: .init(width: resolution.width, height: resolution.height),
			auxillaryInformation: auxillaryInformation
		)
	}
}

private extension Storage {
	func loadResolutions(from file: File) -> [MonitorResolutionOption]? {
		load(PersistedMonitorResolutionsV1.self, from: file)?.options.compactMap {
			$0.value.flatMap(MonitorResolutionOption.init(persisted:))
		}
	}

	func save(_ resolutions: [MonitorResolutionOption], at file: File) {
		save(PersistedMonitorResolutionsV1(options: resolutions.map { Lossy($0.persisted) }), at: file)
	}
}

@objc
public class SDLVideoMonitorResolutionElement: NSObject {
	@objc public let width: Int
	@objc public let height: Int
	@objc public let index: Int

	init(width: Int, height: Int, index: Int) {
		self.width = width
		self.height = height
		self.index = index
	}
}

@objc @MainActor
public class MonitorResolutionManager: NSObject {
	@MainActor
	struct Margins {
		private let isPortrait: Bool
		private let edgeInsets: UIEdgeInsets

		init(isPortrait: Bool, edgeInsets: UIEdgeInsets) {
			self.isPortrait = isPortrait
			self.edgeInsets = edgeInsets
		}
	}

	@objc
	public static let shared = MonitorResolutionManager()

	static let maxNumberOfSimultaniousResolutions = 10

	private(set) var availableResolutions: [MonitorResolutionCategory: [MonitorResolutionOption]]
	private var maxWidth480HeightWithMarginsResolution: MonitorResolutionOption?

	private var enabledPortraitResolutions: [MonitorResolutionOption] {
		didSet {
			Storage.shared.save(enabledPortraitResolutions, at: .portraitResolutions)
		}
	}

	private var enabledLandscapeResolutions: [MonitorResolutionOption] {
		didSet {
			Storage.shared.save(enabledLandscapeResolutions, at: .landscapeResolutions)
		}
	}

	private var bootFromCDPortraitResolutions: [MonitorResolutionOption] {
		return [availableResolutions[.pixelAlignedPortrait]![0],
				availableResolutions[.standardResolution]![0]]
	}

	private var bootFromCDLandscapeResolutions: [MonitorResolutionOption] {
		return [availableResolutions[.pixelAlignedLandscape]![0],
				maxWidth480HeightWithMarginsResolution ?? availableResolutions[.standardResolution]![0]]
	}

	var willLaunchInPortraitMode: Bool {
		UIScreen.isPortraitMode && !MiscellaneousSettings.current.alwaysLandscapeMode
	}

	var enabledResolutionsCount: Int {
		if willLaunchInPortraitMode {
			return enabledPortraitResolutions.count
		} else {
			return enabledLandscapeResolutions.count
		}
	}

	var isEnabledResolutionsFull: Bool {
		enabledResolutionsCount >= Self.maxNumberOfSimultaniousResolutions
	}

	var is4to3ratioDevice: Bool {
		UIScreen.resolutionPortraitSize.width / UIScreen.resolutionPortraitSize.height == 3/4
	}

	var enabledResolutions: [MonitorResolutionOption] {
		if willLaunchInPortraitMode {
			if DiskManager.shared.willBootFromCD {
				return bootFromCDPortraitResolutions
			} else {
				return enabledPortraitResolutions
			}
		} else {
			if DiskManager.shared.willBootFromCD {
				return bootFromCDLandscapeResolutions
			} else {
				return enabledLandscapeResolutions
			}
		}
	}

	/// The always-on boot resolution (the pixel-aligned mode the UI marks "cannot be
	/// deselected") for the launch orientation, detected from the current display rather
	/// than persisted. `isResolutionAlwaysEnabled` pins this same value.
	private var freshBootResolutionOption: MonitorResolutionOption? {
		let category: MonitorResolutionCategory = willLaunchInPortraitMode ? .pixelAlignedPortrait : .pixelAlignedLandscape
		return availableResolutions[category]?.first
	}

	/// The resolution written to the "screen" pref to boot into. On Catalyst the
	/// pixel-aligned modes already exclude the camera housing (`UIScreen.pixelAligned*Size`).
	var bootScreenResolution: MonitorResolution {
		return freshBootResolutionOption?.resolution
			?? enabledResolutions.first?.resolution
			?? MonitorResolution(width: Int(UIScreen.main.bounds.width), height: Int(UIScreen.main.bounds.height))
	}

	private var hasRegisteredSafeAreaInsets = false
	private var needCompletingPreselectingLandscapeModeResolutions = false

	override init() {
		var availableResolutions = [MonitorResolutionCategory: [MonitorResolutionOption]]()
		for category in MonitorResolutionCategory.allCases {
			availableResolutions[category] = Self.getAvailableResolutions(for: category)
		}

		self.availableResolutions = availableResolutions

		if let persistedEnabledPortraitResolutions = Storage.shared.loadResolutions(from: .portraitResolutions) {
			enabledPortraitResolutions = Self.withRefreshedBootResolution(persistedEnabledPortraitResolutions, category: .pixelAlignedPortrait, available: availableResolutions)
		} else {
			enabledPortraitResolutions = [
				availableResolutions[.pixelAlignedPortrait]![0],
				availableResolutions[.standardResolution]![0],
				availableResolutions[.standardResolution]![1]
			]
		}

		if let persistedEnabledLandscapeResolutions = Storage.shared.loadResolutions(from: .landscapeResolutions) {
			enabledLandscapeResolutions = Self.withRefreshedBootResolution(persistedEnabledLandscapeResolutions, category: .pixelAlignedLandscape, available: availableResolutions)
		} else {
			enabledLandscapeResolutions = [
				availableResolutions[.pixelAlignedLandscape]![0],
				availableResolutions[.standardResolution]![0],
				availableResolutions[.standardResolution]![1]
			]
			needCompletingPreselectingLandscapeModeResolutions = true
		}

		super.init()
	}

	func isResolutionEnabled(_ resolution: MonitorResolutionOption) -> Bool {
		if willLaunchInPortraitMode {
			return enabledPortraitResolutions.contains(resolution)
		} else {
			return enabledLandscapeResolutions.contains(resolution)
		}
	}

	func setIsResolutionEnabled(_ resolution: MonitorResolutionOption, isEnabled: Bool) {
		if willLaunchInPortraitMode {
			if isEnabled,
			   !enabledPortraitResolutions.contains(resolution) {
				enabledPortraitResolutions.append(resolution)
			} else if !isEnabled,
					  let index = enabledPortraitResolutions.firstIndex(where: { $0 == resolution }) {
				enabledPortraitResolutions.remove(at: index)
			}
		} else {
			if isEnabled,
			   !enabledLandscapeResolutions.contains(resolution) {
				enabledLandscapeResolutions.append(resolution)
			} else if !isEnabled,
					  let index = enabledLandscapeResolutions.firstIndex(where: { $0 == resolution }) {
				enabledLandscapeResolutions.remove(at: index)
			}
		}
	}

	func isResolutionAlwaysEnabled(_ resolution: MonitorResolutionOption) -> Bool {
		resolution == availableResolutions[.pixelAlignedPortrait]?.first ||
		resolution == availableResolutions[.pixelAlignedLandscape]?.first
	}

	func registerSafeAreaInsets(_ safeAreaInsets: UIEdgeInsets) {
		let largestInset: CGFloat
		if UIDevice.isIPhoneDuo {
			largestInset = 48 // Adapted for inner screen bezel edges
		} else {
			largestInset = [safeAreaInsets.left, safeAreaInsets.top, safeAreaInsets.right, safeAreaInsets.bottom].max()!
		}

		if largestInset == 0 {
			return
		}

		guard !hasRegisteredSafeAreaInsets else {
			return
		}
		hasRegisteredSafeAreaInsets = true

		let isStatusbarInsetOnly = safeAreaInsets.top == 20 && safeAreaInsets.bottom == 0
		let hasInsets = !isStatusbarInsetOnly && largestInset > 0

		if hasInsets { // status bar alone does not count, since it will be hidden
			let portraitMargins = Margins(isPortrait: true, edgeInsets: .init(top: largestInset, left: 0, bottom: largestInset, right: 0))
			availableResolutions[.pixelAlignedPortrait]!.append(contentsOf: Self.getPixelAlignedResolutions(size: UIScreen.resolutionPortraitSize, margins: portraitMargins))
			availableResolutions[.standardWidthPortrait]!.append(Self.getScaledToFitResolution(forWidth: 640, margins: portraitMargins))
			availableResolutions[.standardWidthPortrait]!.append(Self.getScaledToFitResolution(forWidth: 800, margins: portraitMargins))

			
			let landscapeMargins = Margins(isPortrait: false, edgeInsets: .init(top: 0, left: largestInset, bottom: 0, right: largestInset))
			let maxWidth480HeightWithMarginsResolution = Self.getScaledToFitResolution(forHeight: 480, margins: landscapeMargins)

			availableResolutions[.pixelAlignedLandscape]!.append(contentsOf: Self.getPixelAlignedResolutions(size: UIScreen.resolutionLandscapeSize, margins: landscapeMargins))
			availableResolutions[.standardHeightLandscape]!.append(maxWidth480HeightWithMarginsResolution)
			availableResolutions[.standardHeightLandscape]!.append(Self.getScaledToFitResolution(forHeight: 600, margins: landscapeMargins))
			self.maxWidth480HeightWithMarginsResolution = maxWidth480HeightWithMarginsResolution

			if needCompletingPreselectingLandscapeModeResolutions {
				needCompletingPreselectingLandscapeModeResolutions = false

				enabledLandscapeResolutions.append(maxWidth480HeightWithMarginsResolution)
			}
		} else {
			if needCompletingPreselectingLandscapeModeResolutions {
				needCompletingPreselectingLandscapeModeResolutions = true

				enabledLandscapeResolutions.append(Self.getAvailableResolutions(for: .standardHeightLandscape).first!)
			}
		}

		return
	}

	/// Sanity check purge: drop every enabled resolution that is not one of the options
	/// the resolution picker offers for that orientation (stale sizes from another display,
	/// options of the other orientation, sections hidden on 4:3 devices). Surviving entries
	/// are swapped for the current option, so outdated descriptions don't make them show
	/// up as deselected. Returns whether anything changed.
	@discardableResult
	func purgeUnavailableEnabledResolutions() -> Bool {
		let purgedPortrait = purged(enabledPortraitResolutions, isPortrait: true)
		let purgedLandscape = purged(enabledLandscapeResolutions, isPortrait: false)

		var hasChanged = false
		if purgedPortrait != enabledPortraitResolutions {
			enabledPortraitResolutions = purgedPortrait
			hasChanged = true
		}
		if purgedLandscape != enabledLandscapeResolutions {
			enabledLandscapeResolutions = purgedLandscape
			hasChanged = true
		}
		return hasChanged
	}

	private func purged(_ enabled: [MonitorResolutionOption], isPortrait: Bool) -> [MonitorResolutionOption] {
		var categories: [MonitorResolutionCategory] = isPortrait
			? [.pixelAlignedPortrait, .standardResolution]
			: [.pixelAlignedLandscape, .standardResolution]
		if !is4to3ratioDevice {
			categories.append(isPortrait ? .standardWidthPortrait : .standardHeightLandscape)
		}

		let available = categories.flatMap { availableResolutions[$0] ?? [] }

		var result = [MonitorResolutionOption]()
		for option in enabled {
			let match = available.first {
				$0.category == option.category && $0.resolution == option.resolution
			}

			if let match, !result.contains(match) {
				result.append(match)
			}
		}

		// The boot resolution cannot be deselected
		let bootCategory: MonitorResolutionCategory = isPortrait ? .pixelAlignedPortrait : .pixelAlignedLandscape
		if let boot = availableResolutions[bootCategory]?.first,
		   !result.contains(boot) {
			result.insert(boot, at: 0)
		}

		return result
	}

	@objc
	public func getAllSDLVideoMonitorResolutionElements() -> [SDLVideoMonitorResolutionElement] {
		var resolutions = enabledResolutions.map({ $0.resolution })
		resolutions = Array(resolutions.prefix(10))

		// The first entry is the boot resolution. Force it to match
		// `bootScreenResolution` (the screen pref) so the boot mode is in VModes[].
		if !resolutions.isEmpty {
			resolutions[0] = bootScreenResolution
		}

		var outputResolutions = [SDLVideoMonitorResolutionElement]()
		var index: Int = 0x81 // Lowest monitor index video driver expects

		for resolution in resolutions {
			outputResolutions.append(
				.init(width: resolution.width, height: resolution.height, index: index)
			)
			index += 1
		}

		return outputResolutions
	}

	/// Re-match persisted pixel-aligned entries to the current display's modes and make
	/// sure the always-on boot resolution is present. Persisted entries store pixel sizes
	/// that can be stale (another display, or before the notch was excluded). Entries are
	/// matched on the notch-invariant axis: width in landscape, height in portrait.
	private static func withRefreshedBootResolution(
		_ persisted: [MonitorResolutionOption],
		category: MonitorResolutionCategory,
		available: [MonitorResolutionCategory: [MonitorResolutionOption]]
	) -> [MonitorResolutionOption] {
		guard let freshList = available[category], let freshBoot = freshList.first else { return persisted }
		let isLandscape = category == .pixelAlignedLandscape
		var list = persisted.map { option -> MonitorResolutionOption in
			guard option.category == category else { return option }
			let match = freshList.first {
				isLandscape ? $0.resolution.width == option.resolution.width
							: $0.resolution.height == option.resolution.height
			}
			return match ?? option
		}
		if !list.contains(where: { $0 == freshBoot }) {
			if let index = list.firstIndex(where: { $0.category == category }) {
				list[index] = freshBoot
			} else {
				list.insert(freshBoot, at: 0)
			}
		}
		return list
	}

	private static func getAvailableResolutions(for category: MonitorResolutionCategory) -> [MonitorResolutionOption] {
		switch category {
		case .pixelAlignedPortrait:
			return Self.getPixelAlignedResolutions(size: UIScreen.pixelAlignedPortraitSize)
		case .pixelAlignedLandscape:
			return Self.getPixelAlignedResolutions(size: UIScreen.pixelAlignedLandscapeSize)
		case .standardResolution:
			return [
				.init(
					category: .standardResolution,
					resolution: .init(width: 640, height: 480),
					auxillaryInformation: "Many Mac OS apps are designed for this resolution"
				),
				.init(
					category: .standardResolution,
					resolution: .init(width: 800, height: 600),
					auxillaryInformation: "Many Mac OS apps are designed for this resolution"
				),
				.init(
					category: .standardResolution,
					resolution: .init(width: 1024, height: 768)
				),
				.init(
					category: .standardResolution,
					resolution: .init(width: 1152, height: 870)
				),
			]
		case .standardWidthPortrait:
			return [
				Self.getScaledToFitResolution(forWidth: 640),
				Self.getScaledToFitResolution(forWidth: 800)
			]
		case .standardHeightLandscape:
			return [
				Self.getScaledToFitResolution(forHeight: 480),
				Self.getScaledToFitResolution(forHeight: 600)
				]
		}
	}

	private static func getPixelAlignedResolutions(size: CGSize, margins: Margins? = nil) -> [MonitorResolutionOption] {
		let screenScale = max(1, Int(UIScreen.main.scale))
		let isPortraitSize = size.height > size.width

		var pointSize = size
		if let margins {
			if isPortraitSize {
				pointSize.height = size.width * margins.ratioWithFixedSide()
			} else {
				pointSize.width = size.height * margins.ratioWithFixedSide()
			}
		}

		// Count physical panel pixels, not `points * scale`: they differ on Plus
		// and mini iPhones. A size that doesn't divide by `scale` below (e.g.
		// 1179 / 2) is still offered; the compositor shows it at exactly 2x on a
		// whole-pixel origin with a 1 px border.
		let pixelsPerPoint = UIScreen.pixelsPerPoint(portrait: isPortraitSize)
		let pixelWidth = Int((pointSize.width * pixelsPerPoint.width).rounded())
		let pixelHeight = Int((pointSize.height * pixelsPerPoint.height).rounded())

		let isPortrait = UIScreen.isPortraitMode
		let category: MonitorResolutionCategory = pixelWidth < pixelHeight ? .pixelAlignedPortrait : .pixelAlignedLandscape

		var resolutions = [MonitorResolutionOption]()
		for scale in (1..<screenScale + 1) {
			let height = pixelHeight / scale
			let width = pixelWidth / scale

			let scaleString = "Scale: \(scale)x"

			let nativeScaleString = scale == screenScale ? " (native scale)" : ""

			let neededForBootSequenceString = scale == screenScale && margins == nil ? "\nNeeded for boot sequence. Cannot be deselected." : ""

			let orientationString = isPortrait ? "vertical" : "horizontal"
			let marginString = margins != nil ? "\nWith \(orientationString) margins" : ""

			let auxillaryInformation = scaleString + nativeScaleString + neededForBootSequenceString + marginString

			resolutions.append(
				.init(
					category: category,
					resolution: .init(width: width, height: height),
					auxillaryInformation: auxillaryInformation
				)
			)
		}

		return resolutions.reversed()
	}

	private static func getScaledToFitResolution(forHeight height: Int, margins: Margins? = nil) -> MonitorResolutionOption {
		let screenSize = UIScreen.resolutionLandscapeSize
		let widthToHeightRatio = screenSize.width / screenSize.height
		let width: Int
		if let margins {
			width = Int(CGFloat(height) * margins.ratioWithFixedSide())
		} else {
			width = Int(CGFloat(height) * widthToHeightRatio)
		}

		let auxillaryInformation = margins != nil ? "With horizontal margins" : nil
		return .init(
			category: .standardHeightLandscape,
			resolution: .init(width: width, height: height),
			auxillaryInformation: auxillaryInformation
		)
	}

	private static func getScaledToFitResolution(forWidth width: Int, margins: Margins? = nil) -> MonitorResolutionOption {
		let screenSize = UIScreen.resolutionPortraitSize
		let heightToWidthRatio = screenSize.height / screenSize.width
		let height: Int
		if let margins {
			height = Int(CGFloat(width) * margins.ratioWithFixedSide())
		} else {
			height = Int(CGFloat(width) * heightToWidthRatio)
		}

		let auxillaryInformation = margins != nil ? "With vertical margins" : nil
		return .init(
			category: .standardWidthPortrait,
			resolution: .init(width: width, height: height),
			auxillaryInformation: auxillaryInformation
		)
	}
}

extension MonitorResolutionCategory {
	var description: String {
		switch self {
		case .pixelAlignedPortrait, .pixelAlignedLandscape:
			return "Pixel aligned"
		case .standardResolution:
			return "Common Classic Mac OS"
		case .standardWidthPortrait:
			return "Standard width fullscreen"
		case .standardHeightLandscape:
			return "Standard height fullscreen"
		}
	}
	
	var explanation: String {
		switch self {
		case .pixelAlignedPortrait,
				.pixelAlignedLandscape:
			"Resolutions that are pixel aligned with your device screen, for maximum crispness"
		case .standardResolution:
			"The most common Classic Mac OS resolutions, for maximum compatibility"
		case .standardHeightLandscape:
			"Resolutions with the most common Classic Mac OS screen heights, but fullscreen width"
		case .standardWidthPortrait:
			"Resolutions with the most common Classic Mac OS screen widths, but fullscreen height"
		}
	}
}

extension MonitorResolutionOption {
	var label: String {
		"\(resolution.width) x \(resolution.height)"
	}}

extension MonitorResolutionManager.Margins {
	// Translate what the edge insets means in terms of dimension ratio, assuming the
	// "non-edge inset affected" side takes the full length
	func ratioWithFixedSide() -> CGFloat {
		if isPortrait {
			let portraitScreenSize = UIScreen.resolutionPortraitSize
			let maxInset = max(edgeInsets.top, edgeInsets.bottom)
			let preferedTotalVerticalInset = maxInset*2
			let adjustedHeight = portraitScreenSize.height - preferedTotalVerticalInset
			return adjustedHeight / portraitScreenSize.width
		} else {
			let landscapeScreenSize = UIScreen.resolutionLandscapeSize
			let maxInset = max(edgeInsets.left, edgeInsets.right)
			let preferedTotalHorizontalInset = maxInset*2
			let adjustedWidth = landscapeScreenSize.width - preferedTotalHorizontalInset
			return adjustedWidth / landscapeScreenSize.height
		}
	}
}
