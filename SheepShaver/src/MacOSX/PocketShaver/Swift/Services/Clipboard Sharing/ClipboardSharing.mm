//
//  ClipboardSharing.mm
//  PocketShaver
//
//  Created by Carl Björkman on 2026-07-19.
//

#import "utils_ios.h"
#import "ClipboardSharing.h"

void objc_copyHostClipboardToGuestScrap() {
	SyncHostPasteboardToPending();
}

void objc_copyGuestScrapToHostClipboard() {
	// The OS X guest first needs a fresh read of its clipboard; the write to
	// the host follows when that is done
	if (!OsxGuestClipRequestGuestToHost())
		WritePendingGuestScrapToHostPasteboard();
}
