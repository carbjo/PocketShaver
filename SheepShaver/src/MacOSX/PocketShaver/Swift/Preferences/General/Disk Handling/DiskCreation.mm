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

BOOL objc_createDiskWithName(NSString *inName, NSInteger sizeInMb)
{
	if (sizeInMb <= 0) {
		return NO;
	}

	// Use the emulator's Documents directory, not the user's real ~/Documents
	// (they differ on Catalyst).
	NSString* aDocsDirectory = [NSString stringWithUTF8String:document_directory()];
	NSString* aFilePath = [aDocsDirectory stringByAppendingPathComponent:inName];

	return QcowCreate(aFilePath.fileSystemRepresentation, (uint64)sizeInMb * 1048576ULL) != 0;
}
