//
//  TwoFingerSteeringDesktopView.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// A pretend Mac desktop with a cursor, controlled by a `TwoFingerSteeringSimulator`.
/// Shown full screen in the exercises and inside a small device in the animations.
@MainActor
final class TwoFingerSteeringDesktopView: UIView {
	enum ItemKind {
		case document
		case trash
	}

	struct Item {
		let id: String
		let kind: ItemKind
		let title: String
		let center: CGPoint
		var isDraggable = false
		/// Size relative to other items
		var sizeRatio: CGFloat = 1
		/// Whether a cursor slightly above the icon counts as being on it
		var hasMarginAbove = true
	}

	/// Height of an icon, and of an icon with its title, at scale 1
	static let iconHeight: CGFloat = 46
	static let itemHeight: CGFloat = 64

	struct Area {
		let center: CGPoint
		let radius: CGFloat
	}

	enum Outcome {
		case clicked(String)
		case doubleClicked(String)
		case clickedNothing
		case droppedInTrash(String)
		case droppedElsewhere(String)
	}

	private static let doubleClickInterval: TimeInterval = 0.7

	let simulator: TwoFingerSteeringSimulator

	/// Reports what the user, or the script of an animation, managed to do
	var onOutcome: ((Outcome) -> Void)?
	var onAreaCompleted: ((_ completed: Int, _ total: Int) -> Void)?
	/// How long the cursor has to stay in an area to complete it
	var areaDwellTime: TimeInterval = 0.25
	/// Areas stay completed in the exercise, but only light up in the animations
	var areasStayCompleted = true

	/// Size of icons and cursor, relative to an iPhone screen
	private(set) var scale: CGFloat = 1

	private let backgroundLayer = CAGradientLayer()
	private let cursorView = CursorView()
	private var itemViews = [String: DesktopItemView]()
	private var items = [Item]()
	private var areaViews = [AreaView]()
	private var windowView: DocumentWindowView?

	private var latestClick: (itemID: String, time: TimeInterval)?
	private var drag: (itemID: String, cursorOffset: CGVector)?
	private var areaEntry: (index: Int, time: TimeInterval)?
	private var now: TimeInterval = 0

	init(simulator: TwoFingerSteeringSimulator) {
		self.simulator = simulator

		super.init(frame: .zero)

		clipsToBounds = true
		backgroundLayer.colors = [
			UIColor(red: 0.42, green: 0.49, blue: 0.70, alpha: 1).cgColor,
			UIColor(red: 0.30, green: 0.36, blue: 0.58, alpha: 1).cgColor
		]
		layer.addSublayer(backgroundLayer)
		addSubview(cursorView)

		simulator.onEvent = { [weak self] event in
			self?.handle(event)
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layoutSubviews() {
		super.layoutSubviews()

		CATransaction.begin()
		CATransaction.setDisableActions(true)
		backgroundLayer.frame = bounds
		CATransaction.commit()
	}

	func reset(
		size: CGSize,
		scale: CGFloat,
		mode: HoverOffsetMode,
		cursor: CGPoint,
		items: [Item],
		areas: [Area] = []
	) {
		self.scale = scale
		self.items = items
		latestClick = nil
		drag = nil
		areaEntry = nil

		windowView?.removeFromSuperview()
		windowView = nil
		areaViews.forEach { $0.removeFromSuperview() }
		itemViews.values.forEach { $0.removeFromSuperview() }

		areaViews = areas.map { area in
			let view = AreaView(radius: area.radius, showsCheckmark: areasStayCompleted)
			view.center = area.center
			insertSubview(view, belowSubview: cursorView)
			return view
		}

		itemViews = [:]
		for item in items {
			let view = DesktopItemView(item: item, scale: scale * item.sizeRatio)
			view.setIconCenter(item.center)
			insertSubview(view, belowSubview: cursorView)
			itemViews[item.id] = view
		}

		simulator.reset(size: size, mode: mode, cursor: cursor)
		cursorView.configure(scale: scale)
		cursorView.setHotspot(cursor)
	}

	func tick(now: TimeInterval) {
		self.now = now
		simulator.tick(now: now)
		updateAreas()
	}

	func touchBegan(_ id: AnyHashable, at point: CGPoint, now: TimeInterval) {
		self.now = now
		simulator.touchBegan(id, at: point, now: now)
	}

	func touchMoved(_ id: AnyHashable, to point: CGPoint, now: TimeInterval) {
		self.now = now
		simulator.touchMoved(id, to: point, now: now)
	}

	func touchEnded(_ id: AnyHashable, now: TimeInterval) {
		self.now = now
		simulator.touchEnded(id)
	}

	func cancelTouches() {
		simulator.cancelTouches()
	}

	// MARK: - Cursor events

	private func handle(_ event: TwoFingerSteeringSimulator.Event) {
		switch event {
		case .cursorMoved:
			cursorView.setHotspot(simulator.cursor)
			updateDrag()
		case .mouseDown:
			cursorView.isPressed = true
			showClickRing()
			handleMouseDown()
		case .mouseUp:
			cursorView.isPressed = false
			handleMouseUp()
		case .modeChanged:
			break
		}
	}

	private func item(at point: CGPoint) -> Item? {
		items.first { item in
			itemViews[item.id]?.hitFrame.contains(point) == true
		}
	}

	private func handleMouseDown() {
		itemViews.values.forEach { $0.isSelected = false }

		guard let item = item(at: simulator.cursor) else {
			latestClick = nil
			onOutcome?(.clickedNothing)
			return
		}

		itemViews[item.id]?.isSelected = true

		if item.isDraggable, let itemView = itemViews[item.id] {
			drag = (item.id, .init(
				dx: itemView.iconCenter.x - simulator.cursor.x,
				dy: itemView.iconCenter.y - simulator.cursor.y
			))
			itemView.isDragged = true
		}

		if let latestClick,
		   latestClick.itemID == item.id,
		   now - latestClick.time < Self.doubleClickInterval {
			self.latestClick = nil
			openWindow(from: item)
			onOutcome?(.doubleClicked(item.id))
		} else {
			latestClick = (item.id, now)
			onOutcome?(.clicked(item.id))
		}
	}

	private func updateDrag() {
		guard let drag, let itemView = itemViews[drag.itemID] else { return }
		itemView.setIconCenter(.init(
			x: simulator.cursor.x + drag.cursorOffset.dx,
			y: simulator.cursor.y + drag.cursorOffset.dy
		))
		trashItemView?.isSelected = isCursorOverTrash
	}

	private var trashItemView: DesktopItemView? {
		items.first(where: { $0.kind == .trash }).flatMap { itemViews[$0.id] }
	}

	private var isCursorOverTrash: Bool {
		trashItemView?.hitFrame.contains(simulator.cursor) == true
	}

	private func handleMouseUp() {
		guard let drag, let itemView = itemViews[drag.itemID] else { return }
		self.drag = nil
		itemView.isDragged = false

		guard isCursorOverTrash, let trashItemView else {
			if let item = items.first(where: { $0.id == drag.itemID }),
			   hypot(itemView.iconCenter.x - item.center.x, itemView.iconCenter.y - item.center.y) > 8 * scale {
				UIView.animate(withDuration: 0.35, delay: 0, options: .curveEaseInOut) {
					itemView.setIconCenter(item.center)
				}
				onOutcome?(.droppedElsewhere(drag.itemID))
			} else if let item = items.first(where: { $0.id == drag.itemID }) {
				itemView.setIconCenter(item.center)
			}
			return
		}

		items.removeAll { $0.id == drag.itemID }
		UIView.animate(withDuration: 0.25) {
			itemView.setIconCenter(trashItemView.iconCenter)
			itemView.transform = .init(scaleX: 0.1, y: 0.1)
			itemView.alpha = 0
		} completion: { _ in
			trashItemView.isSelected = false
		}
		onOutcome?(.droppedInTrash(drag.itemID))
	}

	private func openWindow(from item: Item) {
		let window = DocumentWindowView(title: item.title, scale: scale)
		window.center = .init(
			x: min(max(item.center.x, window.bounds.width / 2 + 8), bounds.width - window.bounds.width / 2 - 8),
			y: bounds.height * 0.5
		)
		insertSubview(window, belowSubview: cursorView)
		windowView = window

		let finalCenter = window.center
		window.center = item.center
		window.transform = .init(scaleX: 0.1, y: 0.1)
		UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut) {
			window.center = finalCenter
			window.transform = .identity
		}
	}

	private func showClickRing() {
		let radius = 18 * scale
		let ring = UIView(frame: .init(x: 0, y: 0, width: radius * 2, height: radius * 2))
		ring.center = simulator.cursor
		ring.layer.cornerRadius = radius
		ring.layer.borderColor = UIColor.white.cgColor
		ring.layer.borderWidth = max(2 * scale, 1)
		ring.isUserInteractionEnabled = false
		insertSubview(ring, belowSubview: cursorView)
		ring.transform = .init(scaleX: 0.2, y: 0.2)
		UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseOut) {
			ring.transform = .identity
			ring.alpha = 0
		} completion: { _ in
			ring.removeFromSuperview()
		}
	}

	// MARK: - Areas

	private func updateAreas() {
		guard !areaViews.isEmpty else { return }

		// Passing through an area on the way to another one doesn't count
		let cursor = simulator.cursor
		let index = simulator.isTransitioning ? nil : areaViews.firstIndex { view in
			hypot(view.center.x - cursor.x, view.center.y - cursor.y) <= view.radius
		}

		if !areasStayCompleted {
			for (viewIndex, view) in areaViews.enumerated() {
				view.isCompleted = viewIndex == index
			}
			return
		}

		guard let index, !areaViews[index].isCompleted else {
			areaEntry = nil
			return
		}

		guard let areaEntry, areaEntry.index == index else {
			self.areaEntry = (index, now)
			return
		}

		if now - areaEntry.time >= areaDwellTime {
			self.areaEntry = nil
			areaViews[index].isCompleted = true
			onAreaCompleted?(areaViews.filter(\.isCompleted).count, areaViews.count)
		}
	}
}

// MARK: - Cursor

/// The classic Mac arrow, with its hotspot in the top left corner
private final class CursorView: UIView {
	private let arrowLayer = CAShapeLayer()

	var isPressed = false {
		didSet {
			CATransaction.begin()
			CATransaction.setDisableActions(true)
			arrowLayer.fillColor = isPressed ? UIColor.darkGray.cgColor : UIColor.black.cgColor
			CATransaction.commit()
		}
	}

	init() {
		super.init(frame: .zero)

		isUserInteractionEnabled = false
		arrowLayer.fillColor = UIColor.black.cgColor
		arrowLayer.strokeColor = UIColor.white.cgColor
		arrowLayer.lineJoin = .round
		layer.addSublayer(arrowLayer)
		layer.shadowColor = UIColor.black.cgColor
		layer.shadowOpacity = 0.35
		layer.shadowRadius = 1.5
		layer.shadowOffset = .init(width: 0, height: 1)
	}

	required init?(coder: NSCoder) { fatalError() }

	func configure(scale: CGFloat) {
		let unit = 1.7 * scale
		let points: [(CGFloat, CGFloat)] = [
			(0, 0), (0, 14), (3.2, 11), (5.4, 16), (7.8, 15), (5.7, 10.1), (10, 10.1)
		]
		let path = UIBezierPath()
		for (index, point) in points.enumerated() {
			let point = CGPoint(x: point.0 * unit, y: point.1 * unit)
			if index == 0 {
				path.move(to: point)
			} else {
				path.addLine(to: point)
			}
		}
		path.close()
		arrowLayer.path = path.cgPath
		arrowLayer.lineWidth = max(1.6 * scale, 1)
		isPressed = false
	}

	func setHotspot(_ point: CGPoint) {
		center = point
	}
}

// MARK: - Icons

private final class DesktopItemView: UIView {
	private let iconView = UIImageView()
	private let titleLabel = UILabel()
	private let iconSize: CGFloat
	private let hitMargin: CGFloat
	private let hasMarginAbove: Bool

	private(set) var iconCenter: CGPoint = .zero

	var hitFrame: CGRect {
		// Includes the title, like on a real desktop
		let top = iconCenter.y - iconSize / 2
		return CGRect(
			x: iconCenter.x - iconSize / 2 - hitMargin,
			y: top - (hasMarginAbove ? hitMargin : 0),
			width: iconSize + hitMargin * 2,
			height: bounds.height + (hasMarginAbove ? hitMargin : 0)
		)
	}

	var isSelected = false {
		didSet {
			updateAppearance()
		}
	}

	var isDragged = false {
		didSet {
			alpha = isDragged ? 0.8 : 1
		}
	}

	init(item: TwoFingerSteeringDesktopView.Item, scale: CGFloat) {
		iconSize = TwoFingerSteeringDesktopView.iconHeight * scale
		hitMargin = 7 * scale
		hasMarginAbove = item.hasMarginAbove

		super.init(frame: .zero)

		isUserInteractionEnabled = false

		iconView.contentMode = .scaleAspectFit
		switch item.kind {
		case .document:
			iconView.image = Self.documentImage(size: iconSize)
		case .trash:
			iconView.image = UIImage(systemName: "trash.fill")
			iconView.tintColor = .white
		}

		titleLabel.text = item.title
		titleLabel.font = .systemFont(ofSize: 12 * scale, weight: .medium)
		titleLabel.textAlignment = .center
		titleLabel.layer.cornerRadius = 2 * scale
		titleLabel.clipsToBounds = true

		addSubview(iconView)
		addSubview(titleLabel)

		let labelSize = titleLabel.sizeThatFits(.init(width: 200, height: 50))
		let labelWidth = labelSize.width + 8 * scale
		let width = max(iconSize, labelWidth)
		bounds = .init(x: 0, y: 0, width: width, height: iconSize + labelSize.height + 3 * scale)
		iconView.frame = .init(x: (width - iconSize) / 2, y: 0, width: iconSize, height: iconSize)
		titleLabel.frame = .init(
			x: (width - labelWidth) / 2,
			y: iconSize + 3 * scale,
			width: labelWidth,
			height: labelSize.height
		)

		updateAppearance()
	}

	required init?(coder: NSCoder) { fatalError() }

	private func updateAppearance() {
		iconView.alpha = isSelected ? 0.55 : 1
		titleLabel.backgroundColor = isSelected ? .black : .white
		titleLabel.textColor = isSelected ? .white : .black
	}

	func setIconCenter(_ point: CGPoint) {
		iconCenter = point
		center = .init(x: point.x, y: point.y - iconSize / 2 + bounds.height / 2)
	}

	private static func documentImage(size: CGFloat) -> UIImage {
		UIGraphicsImageRenderer(size: .init(width: size, height: size)).image { _ in
			let rect = CGRect(x: size * 0.14, y: size * 0.03, width: size * 0.72, height: size * 0.94)
			let fold = size * 0.24

			let page = UIBezierPath()
			page.move(to: .init(x: rect.minX, y: rect.minY))
			page.addLine(to: .init(x: rect.maxX - fold, y: rect.minY))
			page.addLine(to: .init(x: rect.maxX, y: rect.minY + fold))
			page.addLine(to: .init(x: rect.maxX, y: rect.maxY))
			page.addLine(to: .init(x: rect.minX, y: rect.maxY))
			page.close()
			UIColor.white.setFill()
			page.fill()

			let corner = UIBezierPath()
			corner.move(to: .init(x: rect.maxX - fold, y: rect.minY))
			corner.addLine(to: .init(x: rect.maxX - fold, y: rect.minY + fold))
			corner.addLine(to: .init(x: rect.maxX, y: rect.minY + fold))
			corner.close()
			UIColor(white: 0.8, alpha: 1).setFill()
			corner.fill()

			UIColor.black.setStroke()
			for path in [page, corner] {
				path.lineWidth = max(size * 0.03, 0.75)
				path.lineJoinStyle = .round
				path.stroke()
			}

			let lines = UIBezierPath()
			for row in 0..<4 {
				let y = rect.minY + size * (0.42 + CGFloat(row) * 0.13)
				lines.move(to: .init(x: rect.minX + size * 0.11, y: y))
				lines.addLine(to: .init(x: rect.maxX - size * (row == 3 ? 0.28 : 0.11), y: y))
			}
			UIColor(white: 0.45, alpha: 1).setStroke()
			lines.lineWidth = max(size * 0.035, 0.75)
			lines.stroke()
		}
	}
}

/// The window that opens when a document is double-clicked
private final class DocumentWindowView: UIView {
	init(title: String, scale: CGFloat) {
		super.init(frame: .init(x: 0, y: 0, width: 230 * scale, height: 150 * scale))

		isUserInteractionEnabled = false
		backgroundColor = .white
		layer.borderColor = UIColor.black.cgColor
		layer.borderWidth = 1
		layer.shadowColor = UIColor.black.cgColor
		layer.shadowOpacity = 0.4
		layer.shadowRadius = 6 * scale
		layer.shadowOffset = .init(width: 0, height: 3 * scale)

		let titleBar = UIView(frame: .init(x: 0, y: 0, width: bounds.width, height: 22 * scale))
		titleBar.backgroundColor = UIColor(white: 0.85, alpha: 1)
		titleBar.layer.borderColor = UIColor.black.cgColor
		titleBar.layer.borderWidth = 1
		addSubview(titleBar)

		let closeBox = UIView(frame: .init(x: 7 * scale, y: 5 * scale, width: 12 * scale, height: 12 * scale))
		closeBox.backgroundColor = .white
		closeBox.layer.borderColor = UIColor.black.cgColor
		closeBox.layer.borderWidth = 1
		titleBar.addSubview(closeBox)

		let titleLabel = UILabel(frame: titleBar.bounds)
		titleLabel.text = title
		titleLabel.font = .boldSystemFont(ofSize: 12 * scale)
		titleLabel.textColor = .black
		titleLabel.textAlignment = .center
		titleBar.addSubview(titleLabel)

		let bodyLabel = UILabel(frame: .init(
			x: 0,
			y: titleBar.bounds.height,
			width: bounds.width,
			height: bounds.height - titleBar.bounds.height
		))
		bodyLabel.text = "Hello!"
		bodyLabel.font = .systemFont(ofSize: 24 * scale, weight: .semibold)
		bodyLabel.textColor = .black
		bodyLabel.textAlignment = .center
		addSubview(bodyLabel)
	}

	required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Area

private final class AreaView: UIView {
	private static let completedColor = UIColor(red: 0.25, green: 0.75, blue: 0.35, alpha: 1)

	private let shapeLayer = CAShapeLayer()
	private let checkmarkView = UIImageView(image: UIImage(
		systemName: "checkmark",
		withConfiguration: UIImage.SymbolConfiguration(weight: .bold)
	))

	let radius: CGFloat
	private let showsCheckmark: Bool

	var isCompleted = false {
		didSet {
			guard isCompleted != oldValue else { return }
			updateAppearance()
			if isCompleted {
				transform = .init(scaleX: 1.15, y: 1.15)
				UIView.animate(withDuration: 0.25) {
					self.transform = .identity
				}
			}
		}
	}

	init(radius: CGFloat, showsCheckmark: Bool) {
		self.radius = radius
		self.showsCheckmark = showsCheckmark

		super.init(frame: .init(x: 0, y: 0, width: radius * 2, height: radius * 2))

		isUserInteractionEnabled = false
		shapeLayer.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).cgPath
		shapeLayer.lineWidth = max(radius * 0.05, 1)
		layer.addSublayer(shapeLayer)

		checkmarkView.tintColor = .white
		checkmarkView.contentMode = .scaleAspectFit
		checkmarkView.frame = bounds.insetBy(dx: radius * 0.6, dy: radius * 0.6)
		addSubview(checkmarkView)

		updateAppearance()
	}

	required init?(coder: NSCoder) { fatalError() }

	private func updateAppearance() {
		shapeLayer.strokeColor = UIColor.white.cgColor
		shapeLayer.lineDashPattern = isCompleted ? nil : [
			NSNumber(value: max(radius * 0.18, 3)),
			NSNumber(value: max(radius * 0.13, 2))
		]
		shapeLayer.fillColor = isCompleted ?
			Self.completedColor.withAlphaComponent(0.8).cgColor :
			UIColor.white.withAlphaComponent(0.15).cgColor
		checkmarkView.isHidden = !isCompleted || !showsCheckmark
	}
}
