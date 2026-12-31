//
//  MacOsVersion.swift
//  PocketShaver
//

import Foundation

/// Major and minor version of Mac OS, for example 8.6.
/// The third number is left out, since files on Mac OS disks don't state it reliably: the Finder of
/// Mac OS 9.0.4 calls itself 9.0.
struct MacOsVersion: Hashable, Comparable {
	static let unknown = MacOsVersion(major: 0, minor: 0)

	let major: Int
	let minor: Int

	var description: String {
		"\(major).\(minor)"
	}

	init(major: Int, minor: Int) {
		self.major = major
		self.minor = minor
	}

	/// Accepts versions such as "8.6", "9.0.4" and "9.0Z"
	init?(_ string: String) {
		let numbers = string.split(separator: ".").map({ Int($0.prefix(while: \.isNumber)) })
		guard numbers.count >= 2,
			  let major = numbers[0],
			  let minor = numbers[1] else {
			return nil
		}
		self.init(major: major, minor: minor)
	}

	/// Reads the 'vers' resource with ID 1
	init?(resourceFork: Data) {
		let bytes = [UInt8](resourceFork)

		func integer(at offset: Int, size: Int) -> Int? {
			guard offset >= 0, offset + size <= bytes.count else {
				return nil
			}
			return bytes[offset..<(offset + size)].reduce(0, { $0 << 8 | Int($1) })
		}

		guard let dataOffset = integer(at: 0, size: 4),
			  let mapOffset = integer(at: 4, size: 4),
			  let typeListOffset = integer(at: mapOffset + 24, size: 2).map({ mapOffset + $0 }),
			  let lastTypeIndex = integer(at: typeListOffset, size: 2),
			  lastTypeIndex != 0xffff else {
			return nil
		}

		for typeIndex in 0...lastTypeIndex {
			let typeOffset = typeListOffset + 2 + typeIndex * 8
			guard let type = integer(at: typeOffset, size: 4),
				  let lastResourceIndex = integer(at: typeOffset + 4, size: 2),
				  let referenceListOffset = integer(at: typeOffset + 6, size: 2) else {
				return nil
			}
			guard type == 0x76657273 else { // 'vers'
				continue
			}

			for resourceIndex in 0...lastResourceIndex {
				let referenceOffset = typeListOffset + referenceListOffset + resourceIndex * 12
				guard let id = integer(at: referenceOffset, size: 2),
					  let resourceOffset = integer(at: referenceOffset + 5, size: 3) else {
					return nil
				}
				guard id == 1 else {
					continue
				}

				// The resource is preceded by its length. It begins with the version in BCD.
				let versionOffset = dataOffset + resourceOffset + 4
				guard let major = integer(at: versionOffset, size: 1),
					  let minorAndBugfix = integer(at: versionOffset + 1, size: 1) else {
					return nil
				}
				self.init(major: (major >> 4) * 10 + (major & 0xf), minor: minorAndBugfix >> 4)
				return
			}
			return nil
		}

		return nil
	}

	static func < (lhs: MacOsVersion, rhs: MacOsVersion) -> Bool {
		(lhs.major, lhs.minor) < (rhs.major, rhs.minor)
	}
}
