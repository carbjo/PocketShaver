//
//  DiskCreation.mm
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-01.
//

#import "DiskCreation.h"
#include "sysdeps.h"
#include "utils_ios.h"
#include "qcow.h"

static NSString *DocumentPath(NSString *inName)
{
	// Use the emulator's Documents directory, not the user's real ~/Documents
	// (they differ on Catalyst).
	NSString* aDocsDirectory = [NSString stringWithUTF8String:document_directory()];
	return [aDocsDirectory stringByAppendingPathComponent:inName];
}

BOOL objc_createDiskWithName(NSString *inName, NSInteger sizeInMb)
{
	if (sizeInMb <= 0) {
		return NO;
	}

	return QcowCreate(DocumentPath(inName).fileSystemRepresentation, (uint64)sizeInMb * 1048576ULL) != 0;
}

int64_t objc_resizableDiskSize(NSString *inName)
{
	QcowImage *image;
	if (QcowOpen(DocumentPath(inName).fileSystemRepresentation, 0, &image) != QCOWOPENED) {
		return -1;
	}

	int64_t size = QcowReadOnly(image) ? -1 : (int64_t)QcowSize(image);
	QcowClose(image);
	return size;
}

BOOL objc_resizeDiskWithName(NSString *inName, NSInteger sizeInMb)
{
	if (sizeInMb <= 0) {
		return NO;
	}

	return QcowResize(DocumentPath(inName).fileSystemRepresentation, (uint64)sizeInMb * 1048576ULL) != 0;
}
