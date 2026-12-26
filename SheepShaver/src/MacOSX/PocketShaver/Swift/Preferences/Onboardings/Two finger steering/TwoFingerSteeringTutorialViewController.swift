//
//  TwoFingerSteeringTutorialViewController.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-12-24.
//

import UIKit

/// Teaches two finger steering in four steps. Each step first shows what to do
/// with the thumbs, and then lets the user try it. Shown in landscape.
class TwoFingerSteeringTutorialViewController: UIViewController {
	private enum Page {
		case explanation(TwoFingerSteeringExplanationView.Content)
		case exercise(TwoFingerSteeringExercise)
		case finish
	}

	private static let stepCount = 4

	private let pages: [Page] = [
		.explanation(.init(
			step: 1,
			title: "Move the cursor with one thumb",
			text: "Slide either thumb on the screen. The cursor stays diagonally above it, clear of your thumb.",
			animation: .move,
			nextTitle: "Next"
		)),
		.explanation(.init(
			step: 1,
			title: "Click with the other thumb",
			text: "Tap anywhere with your other thumb to click where the cursor is. Tap twice to double-click.",
			animation: .click,
			nextTitle: "Try it"
		)),
		.exercise(.doubleClick),
		.explanation(.init(
			step: 2,
			title: "Swipe to move the cursor to another spot",
			text: "There are four spots around your thumb. Swipe with the other thumb, in the direction that you want the cursor to go.",
			animation: .swipe(firstThumbIsLeft: true),
			nextTitle: "Next"
		)),
		.explanation(.init(
			step: 2,
			title: "Switch thumbs to reach the other side",
			text: "It works the same way with your right thumb. Together, they reach the whole screen.",
			animation: .swipe(firstThumbIsLeft: false),
			nextTitle: "Try it"
		)),
		.exercise(.sixAreas),
		.explanation(.init(
			step: 3,
			title: "Reach the bottom of the screen",
			text: "Swipe down, and the cursor ends up beside your thumb and a bit lower than it. That way you can reach the very bottom.",
			animation: .reachBottom,
			nextTitle: "Try it"
		)),
		.exercise(.reachBottom),
		.explanation(.init(
			step: 4,
			title: "Drag something a long way",
			text: "Hold your second thumb down to drag. While it is down, you can lift the first thumb, move it back and continue.",
			animation: .longDrag,
			nextTitle: "Try it"
		)),
		.exercise(.longDrag),
		.finish
	]

	private var pageIndex = 0
	private var pageView: TwoFingerSteeringTutorialPage?

	/// Shown when the device couldn't be rotated to landscape automatically
	private lazy var rotateView: UIView = {
		let imageView = UIImageView(image: UIImage(
			systemName: "rotate.right",
			withConfiguration: UIImage.SymbolConfiguration(pointSize: 44)
		))
		imageView.tintColor = Colors.primaryText
		imageView.contentMode = .center

		let label = UILabel()
		label.font = .boldSystemFont(ofSize: 20)
		label.textColor = Colors.primaryText
		label.textAlignment = .center
		label.numberOfLines = 0
		label.text = "Rotate to landscape to continue"

		let button = UIButton(configuration: .secondaryActionConfig)
		button.setTitle("Close", for: .normal)
		button.addAction(.init { [weak self] _ in self?.close() }, for: .touchUpInside)

		let stackView = UIStackView(arrangedSubviews: [imageView, label, button])
		stackView.translatesAutoresizingMaskIntoConstraints = false
		stackView.axis = .vertical
		stackView.alignment = .center
		stackView.spacing = 20

		let view = UIView()
		view.backgroundColor = Colors.primaryBackground
		view.addSubview(stackView)
		NSLayoutConstraint.activate([
			stackView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			stackView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
			stackView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
			button.widthAnchor.constraint(equalToConstant: 140),
			button.heightAnchor.constraint(equalToConstant: 44)
		])
		return view
	}()

	override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
		.landscape
	}

	override var prefersStatusBarHidden: Bool {
		true
	}

	override var prefersHomeIndicatorAutoHidden: Bool {
		true
	}

	// The thumbs are often near the edges
	override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
		.all
	}

	init() {
		super.init(nibName: nil, bundle: nil)

		modalPresentationStyle = .fullScreen
	}

	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()

		view.backgroundColor = Colors.primaryBackground

		// Shown if it is still portrait once the presentation, and the rotation
		// that comes with it, is over
		rotateView.isHidden = true
		view.addSubview(rotateView)

		showPage(at: 0, animated: false)
	}

	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)

		updateRotateView()
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()

		pageView?.frame = view.bounds
		rotateView.frame = view.bounds
		if viewIfLoaded?.window != nil, view.bounds.width > view.bounds.height {
			rotateView.isHidden = true
		}
	}

	override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
		super.viewWillTransition(to: size, with: coordinator)

		coordinator.animate(alongsideTransition: nil) { [weak self] _ in
			self?.updateRotateView()
		}
	}

	private func updateRotateView() {
		rotateView.isHidden = view.bounds.width > view.bounds.height
	}

	// MARK: - Pages

	private func showPage(at index: Int, animated: Bool = true) {
		pageIndex = index

		let previousPageView = pageView
		previousPageView?.stop()

		let newPageView = makePageView(for: pages[index], isFirst: index == 0)
		newPageView.frame = view.bounds
		view.addSubview(newPageView)
		view.bringSubviewToFront(rotateView)
		pageView = newPageView
		newPageView.start()

		guard animated else {
			previousPageView?.removeFromSuperview()
			return
		}
		previousPageView?.isUserInteractionEnabled = false
		newPageView.alpha = 0
		UIView.animate(withDuration: 0.25) {
			newPageView.alpha = 1
		} completion: { _ in
			previousPageView?.removeFromSuperview()
		}
	}

	private func makePageView(for page: Page, isFirst: Bool) -> TwoFingerSteeringTutorialPage {
		switch page {
		case .explanation(let content):
			TwoFingerSteeringExplanationView(
				content: content,
				stepCount: Self.stepCount,
				onBack: isFirst ? nil : { [weak self] in self?.showPreviousPage() },
				onClose: { [weak self] in self?.close() },
				onNext: { [weak self] in self?.showNextPage() }
			)
		case .exercise(let exercise):
			TwoFingerSteeringExerciseView(
				exercise: exercise,
				onBack: { [weak self] in self?.showPreviousPage() },
				onClose: { [weak self] in self?.close() },
				onFinish: { [weak self] in self?.showNextPage() }
			)
		case .finish:
			TwoFingerSteeringFinishView(
				onBack: { [weak self] in self?.showPreviousPage() },
				onDone: { [weak self] in self?.close() }
			)
		}
	}

	private func showNextPage() {
		guard pageIndex + 1 < pages.count else { return }
		showPage(at: pageIndex + 1)
	}

	private func showPreviousPage() {
		guard pageIndex > 0 else { return }
		showPage(at: pageIndex - 1)
	}

	private func close() {
		pageView?.stop()
		dismiss(animated: true)
	}
}
