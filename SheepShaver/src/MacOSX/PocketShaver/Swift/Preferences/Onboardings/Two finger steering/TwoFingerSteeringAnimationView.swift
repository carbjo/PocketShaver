//
//  TwoFingerSteeringAnimationView.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// Script of a looping animation, in which two thumbs steer a small device.
/// All positions are shares (0 to 1) of the device's screen size.
struct TwoFingerSteeringAnimation {
	struct Key {
		let time: TimeInterval
		let position: CGPoint
		let isDown: Bool
		let tag: String?

		init(_ time: TimeInterval, _ x: CGFloat, _ y: CGFloat, down: Bool, tag: String? = nil) {
			self.time = time
			self.position = .init(x: x, y: y)
			self.isDown = down
			self.tag = tag
		}
	}

	struct Item {
		let kind: TwoFingerSteeringDesktopView.ItemKind
		let title: String
		let position: CGPoint
		var isDraggable = false
		var sizeRatio: CGFloat = 1
	}

	/// Where the first thumb rests when the spots around it are shown
	struct Spots {
		let thumbPosition: CGPoint
	}

	var mode: HoverOffsetMode = .diagonallyAbove
	var cursor: CGPoint
	var items: [Item] = []
	var spots: Spots?
	/// Shows how much lower than the thumb the cursor is
	var showsHeightGuide = false
	let duration: TimeInterval
	/// Sorted by time
	let leftThumb: [Key]
	let rightThumb: [Key]
}

extension TwoFingerSteeringAnimation {
	static let move = Self(
		cursor: .init(x: 0.47, y: 0.37),
		duration: 10,
		leftThumb: [
			.init(0, 0.14, 0.70, down: false),
			.init(0.5, 0.14, 0.70, down: true, tag: "Slide"),
			.init(1.0, 0.14, 0.70, down: true, tag: "Slide"),
			.init(2.0, 0.26, 0.52, down: true, tag: "Slide"),
			.init(3.0, 0.30, 0.80, down: true, tag: "Slide"),
			.init(4.0, 0.10, 0.60, down: true, tag: "Slide"),
			.init(5.0, 0.14, 0.70, down: true),
			.init(5.2, 0.14, 0.70, down: false)
		],
		rightThumb: [
			.init(0, 0.86, 0.70, down: false),
			.init(5.7, 0.86, 0.70, down: true, tag: "Slide"),
			.init(6.0, 0.86, 0.70, down: true, tag: "Slide"),
			.init(7.0, 0.72, 0.52, down: true, tag: "Slide"),
			.init(8.0, 0.90, 0.80, down: true, tag: "Slide"),
			.init(9.0, 0.86, 0.70, down: true),
			.init(9.2, 0.86, 0.70, down: false)
		]
	)

	static let click = Self(
		cursor: .init(x: 0.45, y: 0.45),
		items: [.init(kind: .document, title: "Read me", position: .init(x: 0.60, y: 0.36))],
		duration: 7,
		leftThumb: [
			.init(0, 0.12, 0.78, down: false),
			.init(0.4, 0.12, 0.78, down: true, tag: "Slide"),
			.init(0.7, 0.12, 0.78, down: true, tag: "Slide"),
			.init(1.8, 0.27, 0.72, down: true, tag: "Keep still"),
			.init(6.3, 0.27, 0.72, down: false),
			.init(7, 0.12, 0.78, down: false)
		],
		rightThumb: [
			.init(0, 0.88, 0.62, down: false),
			.init(2.5, 0.88, 0.62, down: true, tag: "Tap"),
			.init(2.65, 0.88, 0.62, down: false, tag: "Tap"),
			.init(3.4, 0.88, 0.62, down: false),
			.init(4.1, 0.88, 0.62, down: true, tag: "Tap twice"),
			.init(4.23, 0.88, 0.62, down: false, tag: "Tap twice"),
			.init(4.40, 0.88, 0.62, down: true, tag: "Tap twice"),
			.init(4.53, 0.88, 0.62, down: false, tag: "Tap twice"),
			.init(5.4, 0.88, 0.62, down: false)
		]
	)

	/// The second thumb swipes the cursor through all four spots around the first one
	static func swipe(firstThumbIsLeft: Bool) -> Self {
		func x(_ value: CGFloat) -> CGFloat {
			firstThumbIsLeft ? value : 1 - value
		}

		let rest = CGPoint(x: x(0.15), y: 0.64)
		let swipes: [(from: CGPoint, to: CGPoint, tag: String)] = [
			(.init(x: 0.87, y: 0.50), .init(x: 0.87, y: 0.74), "Swipe ↓"),
			(.init(x: 0.91, y: 0.62), .init(x: 0.78, y: 0.62), firstThumbIsLeft ? "Swipe ←" : "Swipe →"),
			(.init(x: 0.87, y: 0.74), .init(x: 0.87, y: 0.50), "Swipe ↑"),
			(.init(x: 0.78, y: 0.62), .init(x: 0.91, y: 0.62), firstThumbIsLeft ? "Swipe →" : "Swipe ←")
		]

		var secondThumb: [Key] = [.init(0, x(0.87), 0.50, down: false)]
		var time: TimeInterval = 1.4
		for swipe in swipes {
			secondThumb += [
				.init(time - 0.2, x(swipe.from.x), swipe.from.y, down: false, tag: swipe.tag),
				.init(time, x(swipe.from.x), swipe.from.y, down: true, tag: swipe.tag),
				.init(time + 0.3, x(swipe.to.x), swipe.to.y, down: true, tag: swipe.tag),
				.init(time + 0.35, x(swipe.to.x), swipe.to.y, down: false, tag: swipe.tag),
				.init(time + 0.95, x(swipe.to.x), swipe.to.y, down: false)
			]
			time += 1.8
		}
		secondThumb.append(.init(time + 0.6, x(0.87), 0.50, down: false))

		let firstThumb: [Key] = [
			.init(0, rest.x, rest.y, down: false),
			.init(0.4, rest.x, rest.y, down: true, tag: "Hold"),
			.init(time, rest.x, rest.y, down: false)
		]

		return .init(
			cursor: .init(x: x(0.48), y: 0.31),
			spots: .init(thumbPosition: rest),
			duration: time + 0.6,
			leftThumb: firstThumbIsLeft ? firstThumb : secondThumb,
			rightThumb: firstThumbIsLeft ? secondThumb : firstThumb
		)
	}

	static let reachBottom = Self(
		cursor: .init(x: 0.63, y: 0.27),
		items: [.init(kind: .document, title: "Read me", position: .init(x: 0.73, y: 0.89), sizeRatio: 0.72)],
		showsHeightGuide: true,
		duration: 7.2,
		leftThumb: [
			.init(0, 0.28, 0.60, down: false),
			.init(0.4, 0.28, 0.60, down: true),
			.init(2.6, 0.28, 0.60, down: true, tag: "Slide"),
			.init(3.8, 0.40, 0.77, down: true),
			.init(6.4, 0.40, 0.77, down: false),
			.init(7.2, 0.28, 0.60, down: false)
		],
		rightThumb: [
			.init(0, 0.88, 0.44, down: false),
			.init(1.0, 0.88, 0.44, down: false, tag: "Swipe ↓"),
			.init(1.2, 0.88, 0.44, down: true, tag: "Swipe ↓"),
			.init(1.5, 0.88, 0.68, down: true, tag: "Swipe ↓"),
			.init(1.55, 0.88, 0.68, down: false, tag: "Swipe ↓"),
			.init(2.2, 0.88, 0.68, down: false),
			.init(2.8, 0.88, 0.56, down: false),
			.init(4.6, 0.88, 0.56, down: true, tag: "Tap"),
			.init(4.75, 0.88, 0.56, down: false, tag: "Tap"),
			.init(5.6, 0.88, 0.56, down: false),
			.init(7.2, 0.88, 0.44, down: false)
		]
	)

	static let longDrag = Self(
		mode: .farAbove,
		cursor: .init(x: 0.12, y: 0.45),
		items: [
			.init(kind: .trash, title: "Trash", position: .init(x: 0.88, y: 0.82)),
			.init(kind: .document, title: "Old file", position: .init(x: 0.12, y: 0.22), isDraggable: true)
		],
		duration: 10.6,
		leftThumb: [
			.init(0, 0.12, 0.84, down: false),
			.init(0.4, 0.12, 0.84, down: true),
			.init(0.6, 0.12, 0.84, down: true),
			.init(1.3, 0.12, 0.65, down: true),
			.init(2.6, 0.12, 0.65, down: true, tag: "Slide"),
			.init(3.6, 0.36, 0.80, down: true),
			.init(3.9, 0.36, 0.80, down: false, tag: "Lift"),
			.init(4.7, 0.12, 0.62, down: false),
			.init(4.9, 0.12, 0.62, down: true, tag: "Slide"),
			.init(6.0, 0.38, 0.82, down: true),
			.init(6.3, 0.38, 0.82, down: false, tag: "Lift"),
			.init(7.1, 0.12, 0.62, down: false),
			.init(7.3, 0.12, 0.62, down: true, tag: "Slide"),
			.init(8.4, 0.38, 0.84, down: true),
			.init(10.0, 0.38, 0.84, down: false),
			.init(10.6, 0.12, 0.84, down: false)
		],
		rightThumb: [
			.init(0, 0.90, 0.48, down: false),
			.init(1.8, 0.90, 0.48, down: true, tag: "Hold"),
			.init(9.1, 0.90, 0.48, down: false, tag: "Release"),
			.init(10.1, 0.90, 0.48, down: false)
		]
	)
}

/// Plays a `TwoFingerSteeringAnimation`. The cursor isn't scripted: the thumbs
/// are fed to the same simulator that the exercises use.
@MainActor
final class TwoFingerSteeringAnimationView: UIView {
	@MainActor
	private struct Thumb {
		let keys: [TwoFingerSteeringAnimation.Key]
		let view = TwoFingerSteeringThumbView()
		let tagView = TagLabel()
		let isLeft: Bool
		var isDown = false
		var latestPoint: CGPoint = .zero
		var lift: CGFloat = 1
	}

	private let animation: TwoFingerSteeringAnimation
	private let simulator: TwoFingerSteeringSimulator
	private let desktopView: TwoFingerSteeringDesktopView
	private let handsLayer = CAShapeLayer()
	private let handsMaskLayer = CAGradientLayer()
	private let deviceView = UIView()
	private let guideLayer = CAShapeLayer()
	private var thumbs: [Thumb]

	private lazy var displayLink = TwoFingerSteeringDisplayLink { [weak self] in
		self?.tick(now: $0)
	}
	private var startTime: TimeInterval?

	/// Size of the real screen, which the small device resembles
	var screenSize: CGSize = .zero {
		didSet {
			if screenSize != oldValue {
				setNeedsLayout()
			}
		}
	}
	/// Scale of the icons on the real screen
	var screenScale: CGFloat = 1

	private var screenFrame: CGRect = .zero

	init(animation: TwoFingerSteeringAnimation) {
		self.animation = animation
		simulator = .init(justAboveModifier: 1)
		// Show swipes and clicks slower than what they need to be, without the
		// swipes being taken for clicks
		simulator.clickDelayIfStill = 0.35
		simulator.clickDelayIfMoving = 0.4
		simulator.transitionDuration = 0.25
		desktopView = .init(simulator: simulator)
		desktopView.areasStayCompleted = false
		thumbs = [
			.init(keys: animation.leftThumb, isLeft: true),
			.init(keys: animation.rightThumb, isLeft: false)
		]

		super.init(frame: .zero)

		isUserInteractionEnabled = false

		handsLayer.fillColor = TwoFingerSteeringThumbView.skinColor.cgColor
		handsLayer.strokeColor = TwoFingerSteeringThumbView.outlineColor.cgColor
		handsLayer.lineWidth = 1.5
		handsMaskLayer.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
		handsMaskLayer.locations = [0, 0.8, 1]
		handsLayer.mask = handsMaskLayer
		layer.addSublayer(handsLayer)

		deviceView.backgroundColor = UIColor(white: 0.12, alpha: 1)
		deviceView.layer.borderColor = UIColor(white: 0.45, alpha: 1).cgColor
		deviceView.layer.borderWidth = 1
		addSubview(deviceView)
		addSubview(desktopView)

		guideLayer.strokeColor = UIColor.white.cgColor
		guideLayer.fillColor = nil
		guideLayer.lineWidth = 1.5
		guideLayer.lineDashPattern = [4, 3]
		desktopView.layer.addSublayer(guideLayer)

		thumbs.forEach { addSubview($0.view) }
		thumbs.forEach { addSubview($0.tagView) }
	}

	required init?(coder: NSCoder) { fatalError() }

	func start() {
		displayLink.start()
	}

	func stop() {
		displayLink.stop()
	}

	override func layoutSubviews() {
		super.layoutSubviews()

		guard screenSize.width > 0, screenSize.height > 0, bounds.width > 0, bounds.height > 0 else { return }

		// Leave room for the hands on both sides
		let aspectRatio = screenSize.width / screenSize.height
		let height = min(bounds.height * 0.88, bounds.width / (aspectRatio + 0.9))
		let size = CGSize(width: height * aspectRatio, height: height)
		let frame = CGRect(
			x: (bounds.width - size.width) / 2,
			y: (bounds.height - size.height) / 2,
			width: size.width,
			height: size.height
		)
		guard frame != screenFrame else { return }
		screenFrame = frame

		let bezel = height * 0.045
		deviceView.frame = frame.insetBy(dx: -bezel, dy: -bezel)
		deviceView.layer.cornerRadius = height * 0.13
		desktopView.frame = frame
		desktopView.layer.cornerRadius = height * 0.09
		thumbs.forEach { $0.view.frame = bounds }

		CATransaction.begin()
		CATransaction.setDisableActions(true)
		let hands = UIBezierPath()
		thumbs.forEach { hands.append(handPath(isLeft: $0.isLeft)) }
		handsLayer.path = hands.cgPath
		handsMaskLayer.frame = bounds
		CATransaction.commit()

		restart()
	}

	private func point(_ position: CGPoint) -> CGPoint {
		.init(x: position.x * screenFrame.width, y: position.y * screenFrame.height)
	}

	/// A hand that grips the device from the side, with the wrist fading out below
	private func handPath(isLeft: Bool) -> UIBezierPath {
		let height = screenFrame.height
		let edge = isLeft ? screenFrame.minX : screenFrame.maxX

		func point(_ outwards: CGFloat, _ down: CGFloat) -> CGPoint {
			.init(
				x: edge + (isLeft ? -outwards : outwards) * height,
				y: screenFrame.minY + down * height
			)
		}

		let path = UIBezierPath()
		path.move(to: point(-0.2, 0.42))
		path.addCurve(to: point(0.26, 0.46), controlPoint1: point(0, 0.34), controlPoint2: point(0.14, 0.36))
		path.addCurve(to: point(0.46, 0.92), controlPoint1: point(0.38, 0.56), controlPoint2: point(0.44, 0.72))
		path.addCurve(to: point(0.62, 1.5), controlPoint1: point(0.48, 1.10), controlPoint2: point(0.56, 1.3))
		path.addLine(to: point(0.16, 1.5))
		path.addCurve(to: point(-0.2, 0.9), controlPoint1: point(0.12, 1.2), controlPoint2: point(-0.1, 1.0))
		path.close()
		return path
	}

	/// The hand follows a bit when the thumb reaches far
	private func thumbBase(isLeft: Bool, tip: CGPoint) -> CGPoint {
		let height = screenFrame.height
		let edge = isLeft ? screenFrame.minX : screenFrame.maxX
		let outwards: CGFloat = isLeft ? -1 : 1
		var base = CGPoint(x: edge + outwards * height * 0.2, y: screenFrame.minY + height * 0.78)
		let reach = abs(tip.x - edge) / height
		base.x -= outwards * max(reach - 0.35, 0) * height * 0.12
		base.y += (tip.y - screenFrame.midY) * 0.1
		return base
	}

	private func restart() {
		startTime = nil
		for index in thumbs.indices {
			thumbs[index].isDown = false
			thumbs[index].lift = 1
		}

		let heightRatio = screenFrame.height / screenSize.height
		simulator.distanceScale = heightRatio
		simulator.reset(size: screenFrame.size, mode: animation.mode, cursor: .zero)

		var areas = [TwoFingerSteeringDesktopView.Area]()
		if let spots = animation.spots {
			let thumbPoint = point(spots.thumbPosition)
			areas = [HoverOffsetMode.farAbove, .justAbove, .diagonallyAbove, .sideways].map { mode in
				let offset = simulator.offset(for: mode, onLeftSide: spots.thumbPosition.x < 0.5)
				return .init(
					center: .init(x: thumbPoint.x + offset.dx, y: thumbPoint.y + offset.dy),
					radius: screenFrame.height * 0.085
				)
			}
		}

		desktopView.reset(
			size: screenFrame.size,
			scale: screenScale * heightRatio * 1.3, // Easier to see when small
			mode: animation.mode,
			cursor: point(animation.cursor),
			items: animation.items.enumerated().map { index, item in
				.init(
					id: "\(index)",
					kind: item.kind,
					title: item.title,
					center: point(item.position),
					isDraggable: item.isDraggable,
					sizeRatio: item.sizeRatio
				)
			},
			areas: areas
		)
	}

	// MARK: - Playback

	private func tick(now: TimeInterval) {
		guard screenFrame != .zero else { return }

		if let startTime, now - startTime >= animation.duration {
			restart()
		}
		let startTime = self.startTime ?? now
		self.startTime = startTime
		let time = now - startTime

		for index in thumbs.indices {
			update(&thumbs[index], id: index, time: time, now: now)
		}
		desktopView.tick(now: now)
		updateGuide()
	}

	private func update(_ thumb: inout Thumb, id: Int, time: TimeInterval, now: TimeInterval) {
		guard let keyIndex = thumb.keys.lastIndex(where: { $0.time <= time }) else { return }
		let key = thumb.keys[keyIndex]
		var position = key.position
		if keyIndex + 1 < thumb.keys.count {
			let nextKey = thumb.keys[keyIndex + 1]
			let ratio = CGFloat((time - key.time) / (nextKey.time - key.time))
			let eased = ratio * ratio * (3 - 2 * ratio)
			position.x += (nextKey.position.x - position.x) * eased
			position.y += (nextKey.position.y - position.y) * eased
		}

		let screenPoint = point(position)
		if key.isDown {
			if thumb.isDown {
				// Like a real finger, only report movement
				if screenPoint != thumb.latestPoint {
					desktopView.touchMoved(id, to: screenPoint, now: now)
				}
			} else {
				desktopView.touchBegan(id, at: screenPoint, now: now)
			}
		} else if thumb.isDown {
			desktopView.touchEnded(id, now: now)
		}
		thumb.isDown = key.isDown
		thumb.latestPoint = screenPoint

		let liftStep: CGFloat = 0.14
		thumb.lift = key.isDown ? max(thumb.lift - liftStep, 0) : min(thumb.lift + liftStep, 1)

		let tip = CGPoint(x: screenFrame.minX + screenPoint.x, y: screenFrame.minY + screenPoint.y)
		thumb.view.update(
			tip: tip,
			base: thumbBase(isLeft: thumb.isLeft, tip: tip),
			radius: screenFrame.height * 0.08,
			lift: thumb.lift
		)
		thumb.tagView.update(
			text: key.tag,
			tip: tip,
			isLeft: thumb.isLeft,
			distance: screenFrame.height * 0.15
		)
	}

	private func updateGuide() {
		guard animation.showsHeightGuide else { return }

		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }

		guard let thumb = thumbs.first(where: { $0.isLeft }),
			  thumb.isDown,
			  simulator.mode == .sideways,
			  !simulator.isTransitioning else {
			guideLayer.path = nil
			return
		}

		// Level with the thumb, then down to the cursor
		let cursor = simulator.cursor
		let offset = simulator.offset(for: .sideways, onLeftSide: true)
		let thumbPoint = CGPoint(x: cursor.x - offset.dx, y: cursor.y - offset.dy)
		let path = UIBezierPath()
		path.move(to: .init(x: thumbPoint.x + screenFrame.height * 0.14, y: thumbPoint.y))
		path.addLine(to: .init(x: cursor.x, y: thumbPoint.y))
		path.addLine(to: .init(x: cursor.x, y: cursor.y - 2))
		guideLayer.path = path.cgPath
	}
}

/// Tells what a thumb is doing, next to its tip
private final class TagLabel: UILabel {
	init() {
		super.init(frame: .zero)

		font = .systemFont(ofSize: 13, weight: .bold)
		textColor = .white
		textAlignment = .center
		backgroundColor = UIColor.black.withAlphaComponent(0.8)
		clipsToBounds = true
		isHidden = true
	}

	required init?(coder: NSCoder) { fatalError() }

	func update(text: String?, tip: CGPoint, isLeft: Bool, distance: CGFloat) {
		isHidden = text == nil
		guard let text else { return }

		if self.text != text {
			self.text = text
			let size = sizeThatFits(.init(width: 200, height: 50))
			bounds = .init(x: 0, y: 0, width: size.width + 16, height: size.height + 6)
			layer.cornerRadius = bounds.height / 2
		}
		center = .init(
			x: tip.x + (isLeft ? 1 : -1) * (distance + bounds.width / 2),
			y: tip.y + distance * 0.5
		)
	}
}

/// A display link that doesn't keep its owner alive
@MainActor
final class TwoFingerSteeringDisplayLink {
	private final class Target {
		let handler: (TimeInterval) -> Void

		init(handler: @escaping (TimeInterval) -> Void) {
			self.handler = handler
		}

		@objc
		func step(_ displayLink: CADisplayLink) {
			handler(displayLink.timestamp)
		}
	}

	private let target: Target
	private var displayLink: CADisplayLink?

	init(handler: @escaping (TimeInterval) -> Void) {
		target = .init(handler: handler)
	}

	deinit {
		displayLink?.invalidate()
	}

	func start() {
		guard displayLink == nil else { return }
		let displayLink = CADisplayLink(target: target, selector: #selector(Target.step))
		displayLink.add(to: .main, forMode: .common)
		self.displayLink = displayLink
	}

	func stop() {
		displayLink?.invalidate()
		displayLink = nil
	}
}
