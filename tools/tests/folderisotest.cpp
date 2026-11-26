/*
 *  folderisotest - writes the ISO image FolderIso builds for a folder, so it can be checked with
 *  host tools (hdiutil attach, isoinfo, 7z). Reads in odd sized chunks to exercise the boundaries
 *  between directory data, file data and padding.
 *
 *  folderisotest <folder> <output.iso>
 */

#include "sysdeps.h"
#include <stdio.h>
#include <stdlib.h>
#include "folderiso.h"

#define TESTCHUNK 77777

int main(int argc, char **argv)
{
	FolderIso *image;
	FILE *output;
	uint8 *buffer;
	loff_t offset;
	loff_t size;
	if (argc != 3 && argc != 4) {
		fprintf(stderr, "usage: folderisotest <folder> <output.iso> [volume name]\n");
		return 2;
	}
	if (FolderIsoOpen(argv[1], argc == 4 ? argv[3] : NULL, &image) != FOLDERISOOPENED) {
		fprintf(stderr, "could not open %s as a folder image\n", argv[1]);
		return 1;
	}
	output = fopen(argv[2], "wb");
	if (output == NULL) {
		FolderIsoClose(image);
		return 1;
	}
	buffer = (uint8 *)malloc(TESTCHUNK);
	size = FolderIsoSize(image);
	for (offset = 0; offset < size; offset += TESTCHUNK) {
		size_t length = (size_t)(size - offset < TESTCHUNK ? size - offset : TESTCHUNK);
		if (FolderIsoRead(image, buffer, offset, length) != length || fwrite(buffer, 1, length, output) != length) {
			fprintf(stderr, "read failed at %lld\n", (long long)offset);
			return 1;
		}
	}
	if (FolderIsoRead(image, buffer, size, 1) != 0) {
		fprintf(stderr, "read past the end returned data\n");
		return 1;
	}
	printf("%lld bytes, %lld sectors\n", (long long)size, (long long)(size / 2048));
	fclose(output);
	free(buffer);
	FolderIsoClose(image);
	return 0;
}
