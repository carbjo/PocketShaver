//
//  DiskFileExtractor.swift
//  PocketShaver
//
//  Created by Carl Björkman on 2026-02-15.
//

class DiskFileExtractor {
	private static let supportedFileExtensions = ["dsk", "cdr", "iso", "toast", "img"]

	static func extractFile(fromDiskUrl fromUrl: URL, to toUrl: URL, quarryNameOrPath: String) -> Bool {
		extractor(afterExtractingFrom: fromUrl, to: toUrl, quarryNameOrPath: quarryNameOrPath) != nil
	}

	/// Version of the Finder on the disk, or nil if there is no Finder and the disk hence isn't bootable.
	/// The version is `.unknown` if there is a Finder, but its version can't be read.
	static func finderVersion(onDiskUrl diskUrl: URL, temporaryFileUrl: URL) -> MacOsVersion? {
		for quarryNameOrPath in [":System Folder:Finder", "Finder"] {
			Storage.deleteIfExists(temporaryFileUrl)
			defer {
				Storage.deleteIfExists(temporaryFileUrl)
			}

			if let extractor = extractor(
				afterExtractingFrom: diskUrl,
				to: temporaryFileUrl,
				quarryNameOrPath: quarryNameOrPath,
				shouldReadResourceFork: true
			) {
				return extractor.resourceFork.flatMap(MacOsVersion.init(resourceFork:)) ?? .unknown
			}
		}

		return nil
	}

	/// Returns nil if the extraction failed
	private static func extractor(
		afterExtractingFrom fromUrl: URL,
		to toUrl: URL,
		quarryNameOrPath: String,
		shouldReadResourceFork: Bool = false
	) -> ImpHFSExtractor? {
		let pathExtension = fromUrl.pathExtension.lowercased()
		guard supportedFileExtensions.contains(pathExtension) else {
			return nil
		}

		let extractor = ImpHFSExtractor()
		extractor.sourceDevice = fromUrl
		extractor.quarryNameOrPath = quarryNameOrPath
		extractor.shouldCopyToDestination = true
		extractor.destinationPath = toUrl.path
		extractor.shouldReadResourceFork = shouldReadResourceFork

		var error: NSError?
		extractor.performExtractionOrReturnError(&error)

		if let error {
			print("- Extraction error \(error)")
		}

		return error == nil ? extractor : nil
	}

	static func extractRom(fromDiskUrl fromUrl: URL, to toUrl: URL) -> Bool {
		if extractFile(fromDiskUrl: fromUrl, to: toUrl, quarryNameOrPath: ":System Folder:Mac OS ROM") {
			return true
		}

		print("- Extracting from absolute path failed. Trying full search.")

		return extractFile(fromDiskUrl: fromUrl, to: toUrl, quarryNameOrPath: "Mac OS ROM")
	}
}
