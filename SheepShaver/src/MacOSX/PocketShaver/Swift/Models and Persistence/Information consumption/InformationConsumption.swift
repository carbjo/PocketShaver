//
//  InformationConsumption.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-01-24.
//

import Foundation

class InformationConsumption {
	// The setup instructions are gone. These are only kept so that saving doesn't
	// drop them from the file.
	let hasReadSetupInstructions: Bool
	let hasDismissedSetupInstructions: Bool

	private(set) var hasDisplayedFirstRelativeMouseDetectionDialogue: Bool
	private(set) var hasDisplayedJaggyCursorWarningDialogue: Bool

	@MainActor
	static var current: InformationConsumption = {
		InformationConsumption(
			persisted: Storage.shared.load(PersistedInformationConsumptionV1.self, from: .informationConsumption)
		)
	}()

	@MainActor
	init(persisted: PersistedInformationConsumptionV1? = nil) {
		hasReadSetupInstructions = persisted?.hasReadSetupInstructions ?? false
		hasDismissedSetupInstructions = persisted?.hasDismissedSetupInstructions ?? false
		hasDisplayedFirstRelativeMouseDetectionDialogue = persisted?.hasDisplayedFirstRelativeMouseDetectionDialogue ?? false
		hasDisplayedJaggyCursorWarningDialogue = persisted?.hasDisplayedJaggyCursorWarningDialogue ?? false
	}

	var persisted: PersistedInformationConsumptionV1 {
		.init(
			hasReadSetupInstructions: hasReadSetupInstructions,
			hasDismissedSetupInstructions: hasDismissedSetupInstructions,
			hasDisplayedFirstRelativeMouseDetectionDialogue: hasDisplayedFirstRelativeMouseDetectionDialogue,
			hasDisplayedJaggyCursorWarningDialogue: hasDisplayedJaggyCursorWarningDialogue
		)
	}

	@MainActor
	private func saveAsCurrent() {
		Storage.shared.save(persisted, at: .informationConsumption)
	}

	@MainActor
	func reportHasDisplayedFirstRelativeMouseDetectionDialogue() {
		hasDisplayedFirstRelativeMouseDetectionDialogue = true

		saveAsCurrent()
	}

	@MainActor
	func reportHasDisplayedJaggyCursorWarningDialogue() {
		hasDisplayedJaggyCursorWarningDialogue = true

		saveAsCurrent()
	}
}
