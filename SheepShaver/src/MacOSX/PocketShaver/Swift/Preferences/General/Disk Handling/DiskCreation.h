//
//  DiskCreation.h
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-01.
//

#import <Foundation/Foundation.h>

// Creates an empty, growable qcow2 image in the emulator's Documents directory.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_createDiskWithName(NSString *inName, NSInteger sizeInMb);

// Virtual size in bytes of a qcow2 image in the Documents directory that can be resized,
// or -1 when the file is not qcow2 or cannot be written.
#ifdef __cplusplus
extern "C"
#endif
int64_t objc_resizableDiskSize(NSString *inName);

// Grows or shrinks a qcow2 image. Must not be called while the emulator has it open.
#ifdef __cplusplus
extern "C"
#endif
BOOL objc_resizeDiskWithName(NSString *inName, NSInteger sizeInMb);
