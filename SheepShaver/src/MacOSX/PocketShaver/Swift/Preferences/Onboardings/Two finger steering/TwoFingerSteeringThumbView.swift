//
//  TwoFingerSteeringThumbView.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// The thumb of a hand that holds the device in the tutorial's animations
@MainActor
final class TwoFingerSteeringThumbView: UIView {
	static let skinColor = UIColor(red: 1.0, green: 0.80, blue: 0.42, alpha: 1)
	static let outlineColor = UIColor(red: 0.62, green: 0.41, blue: 0.12, alpha: 1)

	private let contactLayer = CAShapeLayer()
	private let thumbLayer = CAShapeLayer()
	/// Separate from the fill, to leave out the end where the thumb joins the hand
	private let outlineLayer = CAShapeLayer()
	private let nailLayer = CAShapeLayer()

	init() {
		super.init(frame: .zero)

		isUserInteractionEnabled = false

		contactLayer.fillColor = UIColor.white.withAlphaComponent(0.35).cgColor
		contactLayer.strokeColor = UIColor.white.cgColor
		contactLayer.lineWidth = 1.5

		thumbLayer.fillColor = Self.skinColor.cgColor

		outlineLayer.fillColor = nil
		outlineLayer.strokeColor = Self.outlineColor.cgColor
		outlineLayer.lineWidth = 1.5
		outlineLayer.lineCap = .round

		nailLayer.fillColor = UIColor(red: 1, green: 0.93, blue: 0.80, alpha: 1).cgColor
		nailLayer.strokeColor = Self.outlineColor.withAlphaComponent(0.6).cgColor
		nailLayer.lineWidth = 1

		for sublayer in [contactLayer, thumbLayer, outlineLayer, nailLayer] {
			layer.addSublayer(sublayer)
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	/// - Parameters:
	///   - tip: Where the thumb touches the screen
	///   - base: Where the thumb meets the hand
	///   - radius: Half the width of the thumb at its tip
	///   - lift: 0 when touching the screen, 1 when lifted from it
	func update(tip: CGPoint, base: CGPoint, radius: CGFloat, lift: CGFloat) {
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }

		let distance = max(hypot(tip.x - base.x, tip.y - base.y), 1)
		let along = CGVector(dx: (tip.x - base.x) / distance, dy: (tip.y - base.y) / distance)
		let across = CGVector(dx: -along.dy, dy: along.dx)

		// A lifted thumb is pulled back a bit, closer to the eye
		let tip = CGPoint(
			x: tip.x - along.dx * radius * 0.7 * lift,
			y: tip.y - along.dy * radius * 0.7 * lift
		)
		let radius = radius * (1 + 0.12 * lift)
		let baseRadius = radius * 1.65

		func point(_ origin: CGPoint, _ a: CGFloat, _ b: CGFloat) -> CGPoint {
			.init(
				x: origin.x + along.dx * a + across.dx * b,
				y: origin.y + along.dy * a + across.dy * b
			)
		}

		let path = UIBezierPath()
		let angle = atan2(across.dy, across.dx)
		path.move(to: point(base, 0, baseRadius))
		path.addCurve(
			to: point(tip, 0, radius),
			controlPoint1: point(base, distance * 0.35, baseRadius * 1.02),
			controlPoint2: point(tip, -radius * 1.4, radius * 0.88)
		)
		path.addArc(withCenter: tip, radius: radius, startAngle: angle, endAngle: angle - .pi, clockwise: false)
		path.addCurve(
			to: point(base, 0, -baseRadius),
			controlPoint1: point(tip, -radius * 1.4, -radius * 0.88),
			controlPoint2: point(base, distance * 0.35, -baseRadius * 1.02)
		)
		outlineLayer.path = path.cgPath
		path.addArc(withCenter: base, radius: baseRadius, startAngle: angle + .pi, endAngle: angle, clockwise: false)
		path.close()
		thumbLayer.path = path.cgPath

		let nail = UIBezierPath(
			roundedRect: .init(x: -radius * 0.45, y: -radius * 0.55, width: radius * 1.2, height: radius * 1.1),
			cornerRadius: radius * 0.45
		)
		nail.apply(.init(rotationAngle: atan2(along.dy, along.dx)))
		nail.apply(.init(translationX: tip.x, y: tip.y))
		nailLayer.path = nail.cgPath

		let contactRadius = radius * 1.3
		contactLayer.path = UIBezierPath(ovalIn: .init(
			x: tip.x - contactRadius,
			y: tip.y - contactRadius,
			width: contactRadius * 2,
			height: contactRadius * 2
		)).cgPath
		contactLayer.opacity = Float(1 - lift)
	}
}
