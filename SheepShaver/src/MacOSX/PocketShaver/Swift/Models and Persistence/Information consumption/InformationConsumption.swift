//
//  InformationConsumption.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-01-24.
//

import Foundation

class InformationConsumption {
	private(set) var hasReadSetupInstructions: Bool
	private(set) var hasDismissedSetupInstructions: Bool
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
	func reportHasReadSetupInstructions() {
		hasReadSetupInstructions = true

		saveAsCurrent()
	}

	@MainActor
	func reportHasDismissedSetupInstructions() {
		hasDismissedSetupInstructions = true

		saveAsCurrent()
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
