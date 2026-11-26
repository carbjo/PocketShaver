/*
 *  folderiso.h - Host folder presented as a read-only ISO 9660 + Joliet CD
 *
 *	(C) 2026 Carl Björkman
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#ifndef FOLDERISO_H
#define FOLDERISO_H

#define FOLDERISONOTFOLDER 0
#define FOLDERISOOPENED 1
#define FOLDERISOFAILED 2

typedef struct FolderIso FolderIso;

/* Scans the folder once and lays out an ISO image over it. File contents are read from the
   host files on demand, so nothing is copied. Changes made on the host after opening are not
   picked up until the folder is opened again (ejected and reinserted). The volume is named
   volumename, or after the folder itself when that is NULL or empty. */
int FolderIsoOpen(const char *path, const char *volumename, FolderIso **image);
void FolderIsoClose(FolderIso *image);
size_t FolderIsoRead(FolderIso *image, void *buffer, loff_t offset, size_t length);
loff_t FolderIsoSize(FolderIso *image);

#endif
