//
//  Extensions.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-26.
//

import UIKit

extension UIView {
	static func withoutConstraints() -> Self {
		let view = Self()
		view.translatesAutoresizingMaskIntoConstraints = false
		return view
	}

	static func keyWindowSafeAreaInsets(from view: UIView) -> UIEdgeInsets {
		guard let windows = view.window?.windowScene?.windows,
			  let keyWindow = windows.first(where: \.isKeyWindow) else {
			return .zero
		}

		return keyWindow.safeAreaInsets
	}
}

extension NSObject {
	var ptrString: String {
		"\(Unmanaged.passUnretained(self).toOpaque())"
	}
}

extension UIScreen {
	static var isPortraitMode: Bool {
		// On the unfolded iPhone Duo, `main` doesn't follow the interface orientation. Half
		// closed, the interface is in portrait but each half is laid out as in landscape.
		if objc_is_emulation_landscape(), hostScreen != main {
			return false
		}
		return main.bounds.height > main.bounds.width
	}

	static var hasNotch: Bool {
		let screenHeight = main.nativeBounds.height
		let notchlessDevicesHeights: [CGFloat] = [480, 960, 1136, 1334, 1920, 2208]

		return !notchlessDevicesHeights.contains(screenHeight)
	}

	static let sideMarginForButtons: CGFloat = 8

	static var isSmallSize: Bool {
		if UIDevice.isIPadIdiom {
			return false
		}

		return !hasNotch
	}

	static var isSESize: Bool {
		let deviceWidth = main.nativeBounds.width
		return deviceWidth == 640
	}

	@MainActor
	static var supportsHighRefreshRate: Bool {
		return main.maximumFramesPerSecond > 60
	}

	static var portraitModeSize: CGSize {
		let mainScreen = main
		let screenHeight = mainScreen.bounds.size.height
		let screenWidth = mainScreen.bounds.size.width
		if screenHeight > screenWidth {
			return .init(width: screenWidth, height: screenHeight)
		} else {
			return .init(width: screenHeight, height: screenWidth)
		}
	}

	static var landscapeModeSize: CGSize {
		let portraitModeSize = self.portraitModeSize
		return .init(width: portraitModeSize.height, height: portraitModeSize.width)
	}

	private static let iPhoneDuoInnerPortraitSize = CGSize(width: 669, height: 951)

	/// Portrait-oriented screen size that monitor resolutions are derived from.
	static var resolutionPortraitSize: CGSize {
		UIDevice.isIPhoneDuo ? iPhoneDuoInnerPortraitSize : portraitModeSize
	}

	static var resolutionLandscapeSize: CGSize {
		let size = resolutionPortraitSize
		return .init(width: size.height, height: size.width)
	}

	/// The screen the app is displayed on. Usually `main`, but on the unfolded
	/// iPhone Duo `main` stays the outer screen, with bounds that don't follow
	/// the interface orientation, while the app runs on the inner screen.
	@objc static var hostScreen: UIScreen {
		if UIDevice.isIPhoneDuo,
		   let innerScreen = screens.first(where: { $0 != main }) {
			return innerScreen
		}
		return main
	}

	/// Height in points of the notch / menu-bar strip on Catalyst, where UIKit
	/// doesn't report it as a safe-area inset. Zero off Catalyst and on notchless
	/// or external displays.
	static var macCatalystNotchInset: CGFloat {
		#if targetEnvironment(macCatalyst)
		return CGFloat(catalyst_screen_top_inset())
		#else
		return 0
		#endif
	}

	/// Screen size minus the Catalyst notch strip on the physical-vertical axis,
	/// matching Designed-for-iPad, whose `bounds` already exclude it.
	static var pixelAlignedLandscapeSize: CGSize {
		var size = resolutionLandscapeSize
		size.height -= macCatalystNotchInset
		return size
	}

	static var pixelAlignedPortraitSize: CGSize {
		var size = resolutionPortraitSize
		size.width -= macCatalystNotchInset
		return size
	}

	/// Physical panel pixels per point along the width and height of the given
	/// orientation. Usually `scale` on both axes, but Plus and mini iPhones (and
	/// any iPhone with Display Zoom) have fewer panel pixels than `bounds * scale`:
	/// UIKit renders at `scale` and the display downsamples. Pixel alignment has
	/// to target `nativeBounds` there. Must match the compositor's
	/// `MetalCompositorPixelsPerPoint`.
	static func pixelsPerPoint(portrait: Bool) -> CGSize {
		let screen = main
		let uniform = CGSize(width: screen.scale, height: screen.scale)
		#if targetEnvironment(macCatalyst)
		return uniform
		#else
		if UIDevice.isiOSAppOnMac {
			return uniform
		}
		let points = portrait ? portraitModeSize : landscapeModeSize
		let nativeSize = screen.nativeBounds.size
		let nativeShort = min(nativeSize.width, nativeSize.height)
		let nativeLong = max(nativeSize.width, nativeSize.height)
		let pixels = portrait
			? CGSize(width: nativeShort, height: nativeLong)
			: CGSize(width: nativeLong, height: nativeShort)
		guard points.width > 0, points.height > 0, pixels.width > 0, pixels.height > 0 else {
			return uniform
		}
		return CGSize(width: pixels.width / points.width, height: pixels.height / points.height)
		#endif
	}
}

enum DeviceType {
	case iPhone
	case iPad
	case mac

	var osLabel: String {
		switch self {
		case .iPhone: "iOS"
		case .iPad: "iPadOS"
		case .mac: "macOS"
		}
	}
}

extension UIDevice {
	static var isIPadIdiom: Bool {
		current.userInterfaceIdiom == .pad
	}

	static var deviceType: DeviceType {
		#if targetEnvironment(macCatalyst)
		// isiOSAppOnMac is false under Catalyst (it's only for Designed for iPad).
		return .mac
		#else
		if ProcessInfo.processInfo.isiOSAppOnMac {
			return .mac
		} else if current.userInterfaceIdiom == .pad {
			return .iPad
		} else {
			return .iPhone
		}
		#endif
	}

	/// Matches both device and simulator ("Simulator iPhone Duo"), see `modelName`.
	static var isIPhoneDuo: Bool {
		modelName.hasSuffix("iPhone Duo")
	}

	static var isSimulator: Bool {
#if targetEnvironment(simulator)
		return true
#else
		return false
#endif
	}

	/// True when running as Designed for iPad or Mac Catalyst.
	static let isiOSAppOnMac: Bool = {
		if #available(iOS 14.0, *) {
			return ProcessInfo.processInfo.isiOSAppOnMac
		}
		return false
	}()
}

extension CGVector {
	static func +(lhs: Self, rhs: Self) -> Self {
		.init(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
	}

	static func +=(lhs: inout Self, rhs: Self) {
		lhs = lhs + rhs
	}

	var abs: CGFloat {
		sqrt(dx*dx + dy*dy)
	}
}

extension UIButton.Configuration {
	@MainActor
	static var defaultConfig: Self {
		var configuration = UIButton.Configuration.filled()
		configuration.baseForegroundColor = .white
		configuration.baseBackgroundColor = .lightGray.withAlphaComponent(0.5)
		let horizontalInsets: CGFloat = UIScreen.isSmallSize ? 8 : 16
		configuration.contentInsets = NSDirectionalEdgeInsets(
			top: 0,
			leading: horizontalInsets,
			bottom: 0,
			trailing: horizontalInsets
		)
		configuration.background.cornerRadius = 8
		return configuration
	}

	@MainActor
	static var primaryActionConfig: Self {
		var config = defaultConfig
		config.baseBackgroundColor = Colors.primaryButton
		return config
	}

	@MainActor
	static var secondaryActionConfig: Self {
		var config = defaultConfig
		config.baseBackgroundColor = Colors.secondaryButton
		return config
	}
}

extension UIButton {
   func setTargetWidth(_ width: CGFloat) {
	   let totalMargin: CGFloat = width - image(for: .normal)!.size.width
	   let margin = totalMargin / 2
	   configuration!.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: margin, bottom: 0, trailing: margin)
   }
}

extension FileManager {
	// Catalyst app data lives in ~/Library/Containers/<bundle-id>/Data, out of the
	// user's visible home. Must match pocketshaver_home_directory() in utils_ios.mm.
	// NSHomeDirectory() is the real home because the build is unsandboxed.
	static var pocketShaverHome: URL {
		let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
		let bundleID = Bundle.main.bundleIdentifier ?? "com.carbjo.pocketshaver"
		return home
			.appendingPathComponent("Library/Containers", isDirectory: true)
			.appendingPathComponent(bundleID, isDirectory: true)
			.appendingPathComponent("Data", isDirectory: true)
	}

	@objc
	static var documentUrl: URL {
		#if targetEnvironment(macCatalyst)
		return pocketShaverHome.appendingPathComponent("Documents")
		#else
		return Self.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		#endif
	}

	static var appSupportUrl: URL {
		#if targetEnvironment(macCatalyst)
		return pocketShaverHome.appendingPathComponent("Library/Application Support")
		#else
		return Self.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
		#endif
	}
}

extension UIAlertController {
	static func with(title: String, message: String) -> Self {
		let alertVC = Self(title: title, message: message, preferredStyle: .alert)
		alertVC.addAction(.init(title: "Ok", style: .default))
		return alertVC
	}

	static func withMessage(_ message: String) -> Self {
		let alertVC = Self(title: nil, message: message, preferredStyle: .alert)
		alertVC.addAction(.init(title: "Ok", style: .default))
		return alertVC
	}

	static func withError(_ error: Error) -> Self {
		return withMessage("Something went wrong: \(error.localizedDescription)")
	}
}

extension String {
	var lastPathComponent: String {
		(self as NSString).lastPathComponent
	}

	var pathExtension: String {
		(self as NSString).pathExtension
	}

	func hasSuffixMatchingSuffixes(in suffixes: [String]) -> Bool {
		for fileExtension in suffixes {
			if hasSuffix(fileExtension) {
				return true
			}
		}
		return false
	}

	func substring(from: Int, to: Int) -> String {
		String(self[index(startIndex, offsetBy: from)..<index(startIndex, offsetBy: to)])
	}
}

extension NSLayoutConstraint {
	func withPriority(_ priority: UILayoutPriority) -> Self {
		self.priority = priority

		return self
	}
}

extension UITableViewCell {
	func hideSeparator() {
		separatorInset = .init(top: 0, left: 4000, bottom: 0, right: 0)
	}
}

extension UNUserNotificationCenter {
	func scheduleRebootNotificationAndQuit() async {
		let content = UNMutableNotificationContent()
		content.body = "Tap to restart PocketShaver"

		let oneSecondIntoTheFuture = Date(timeInterval: 1, since: Date())
		let trigger = UNTimeIntervalNotificationTrigger(timeInterval: oneSecondIntoTheFuture.timeIntervalSinceNow, repeats: false)


		let request = UNNotificationRequest(identifier: "reboot", content: content, trigger: trigger)
		do {
			try await self.add(request)
		} catch {
			print("schedule error \(error)")
		}

		exit(0)
	}
}

extension UITableViewCell {
	static var reuseIdentifier: String {
		NSStringFromClass(self)
	}
}

extension UITableViewCell {
	static func register(in tableView: UITableView) {
		tableView.register(self, forCellReuseIdentifier: reuseIdentifier)
	}
}

extension UIApplication {
	static var safeAreaInsets: UIEdgeInsets {
		shared.connectedScenes.compactMap { $0 as? UIWindowScene }
			.flatMap(\.windows).first(where: { $0.isKeyWindow && $0.windowLevel == .normal })?.safeAreaInsets ?? .zero
	}
}

extension ImageResource {
	func asSymbolImage() -> UIImage {
		UIImage(resource: self).asSymbolImage()
	}
}

extension UIImage {
	func asSymbolImage() -> UIImage {
		withRenderingMode(.alwaysTemplate)
			.applyingSymbolConfiguration(.init(pointSize: 12))!
	}
}

extension UIImage {
	func withUltraLightConfiguration() -> UIImage? {
		let symbolConfiguration = UIImage.SymbolConfiguration(weight: .ultraLight)
		return applyingSymbolConfiguration(symbolConfiguration)
	}
}

extension UIViewController {
	func embed(_ childVC: UIViewController) {
		addChild(childVC)
		childVC.view.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(childVC.view)

		NSLayoutConstraint.activate([
			childVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			childVC.view.topAnchor.constraint(equalTo: view.topAnchor),
			childVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			childVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
		])

		childVC.didMove(toParent: self)
	}
}

extension Data {
	func printHexString() {
		for i in 0..<count {
			print(String(format:"%02x", self[i]), terminator: "")
		}
		print("")
	}
}

protocol ImageDerivable: UIView {
	var resolutionMultiplier: CGFloat { get }

	func asImage() -> UIImage
}

extension ImageDerivable {
	var resolutionMultiplier: CGFloat {
		switch UIDevice.deviceType {
			// Will render in quadruple resolution when run on mac due to
			// default resolution being way too blurry
		case .mac:
			return 4
		default:
			return 1
		}
	}

	func asImage() -> UIImage {
		switch UIDevice.deviceType {
		case .mac:
			asQuadrupleResolutionImage()
		default:
			asDefaultResolutionImage()
		}
	}

	private func asDefaultResolutionImage() -> UIImage {
		let renderer = UIGraphicsImageRenderer(bounds: bounds)
		return renderer.image { rendererContext in
			layer.render(in: rendererContext.cgContext)
		}
	}

	private func asQuadrupleResolutionImage() -> UIImage {
		let renderer = UIGraphicsImageRenderer(
			bounds: .init(
				origin: .init(
					x: 0,
					y: bounds.size.height / 2
				),
				size: .init(
					width: bounds.size.width,
					height: bounds.size.height / resolutionMultiplier
			 )
			)
		)

		let height = self.bounds.height

		return renderer.image { rendererContext in
			rendererContext.cgContext.translateBy(x: 0, y: height / 2)
			rendererContext.cgContext.scaleBy(
				x: 1 / resolutionMultiplier,
				y: 1 / resolutionMultiplier
			)
			layer.render(in: rendererContext.cgContext)
		}
	}
}
