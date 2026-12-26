//
//  PersistedInformationConsumption.swift
//  PocketShaver
//

struct PersistedInformationConsumptionV1: PersistedSettings {
	static let version = 1

	let hasReadSetupInstructions: Bool?
	let hasDismissedSetupInstructions: Bool?
	let hasDisplayedFirstRelativeMouseDetectionDialogue: Bool?
	let hasDisplayedJaggyCursorWarningDialogue: Bool?
}
