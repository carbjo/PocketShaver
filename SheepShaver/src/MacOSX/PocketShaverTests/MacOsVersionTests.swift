//
//  MacOsVersionTests.swift
//  PocketShaverTests
//

import XCTest
@testable import PocketShaver

final class MacOsVersionTests: XCTestCase {
	func testParsesStrings() {
		XCTAssertEqual(MacOsVersion("8.6"), MacOsVersion(major: 8, minor: 6))
		XCTAssertEqual(MacOsVersion("9.0.4"), MacOsVersion(major: 9, minor: 0))
		XCTAssertEqual(MacOsVersion("9.0Z"), MacOsVersion(major: 9, minor: 0))
		XCTAssertEqual(MacOsVersion(MacOsVersion.unknown.description), .unknown)
		XCTAssertNil(MacOsVersion(""))
		XCTAssertNil(MacOsVersion("9"))
	}

	func testOrder() {
		XCTAssertLessThan(MacOsVersion(major: 8, minor: 6), MacOsVersion(major: 9, minor: 0))
		XCTAssertLessThan(MacOsVersion(major: 8, minor: 5), MacOsVersion(major: 8, minor: 6))
	}

	func testReadsResourceFork() {
		// 'vers' 1 of the Finder in Mac OS 8.6
		XCTAssertEqual(
			MacOsVersion(resourceFork: resourceFork(id: 1, version: [0x08, 0x60, 0x80, 0x00])),
			MacOsVersion(major: 8, minor: 6)
		)
		XCTAssertNil(MacOsVersion(resourceFork: resourceFork(id: 2, version: [0x08, 0x60, 0x80, 0x00])))
	}

	/// Disk files can hold anything, so no content may crash the app
	func testDamagedResourceForks() {
		let intact = resourceFork(id: 1, version: [0x08, 0x60, 0x80, 0x00])

		for length in 0..<intact.count {
			_ = MacOsVersion(resourceFork: intact.prefix(length))
		}
		for index in 0..<intact.count {
			var damaged = intact
			damaged[index] = 0xff
			_ = MacOsVersion(resourceFork: damaged)
		}
		XCTAssertNil(MacOsVersion(resourceFork: Data()))
		XCTAssertNil(MacOsVersion(resourceFork: Data(repeating: 0xff, count: 64)))
	}

	private func resourceFork(id: UInt8, version: [UInt8]) -> Data {
		let data: [UInt8] = [0, 0, 0, 4] + version
		let header: [UInt8] = [0, 0, 0, 16, 0, 0, 0, 24, 0, 0, 0, 8, 0, 0, 0, 50]
		let mapHeader = [UInt8](repeating: 0, count: 24) + [0, 28, 0, 50]
		let types: [UInt8] = [0, 0] + Array("vers".utf8) + [0, 0, 0, 10]
		let references: [UInt8] = [0, id, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0]
		return Data(header + data + mapHeader + types + references)
	}
}
