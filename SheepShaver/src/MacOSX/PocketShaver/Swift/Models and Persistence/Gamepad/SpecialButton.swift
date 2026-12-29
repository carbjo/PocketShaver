//
//  SpecialButton.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-01-02.
//

import Foundation

enum SpecialButton: String, CaseIterable {
	case mouseClick
	case rightClick
	case cmdW
	case hoverJustAboveToggle
	case hoverDiagonallyToggle
	case hoverSidewaysToggle
	case hoverFarAboveToggle
	case audioEnabled
	case relativeMouseModeEnabled
	case copyClipboardHostToGuest
	case copyClipboardGuestToHost

	var label: String {
		switch self {
		case .hoverJustAboveToggle: "Hover just above (toggle)"
		case .hoverFarAboveToggle: "Hover far above (toggle)"
		case .hoverSidewaysToggle: "Hover sideways (toggle)"
		case .hoverDiagonallyToggle: "Hover diagonally (toggle)"
		case .mouseClick: "Mouse click"
		case .cmdW: "Cmd-W"
		case .rightClick: "Right click"
		case .audioEnabled: "Audio enabled"
		case .relativeMouseModeEnabled: "Relative mouse mode enabled (toggle)"
		case .copyClipboardHostToGuest: "Copy iOS clipboard to Classic Mac OS"
		case .copyClipboardGuestToHost: "Copy Classic Mac OS clipboard to iOS"
		}
	}
}
