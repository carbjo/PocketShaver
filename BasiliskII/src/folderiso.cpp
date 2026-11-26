/*
 *  folderiso.cpp - Host folder presented as a read-only ISO 9660 + Joliet CD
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

/*
 *  The image is laid out once, when the folder is opened:
 *
 *    sectors 0-15   system area (zeros)
 *    sector 16      primary volume descriptor (ISO 9660 level 2 names)
 *    sector 17      supplementary volume descriptor (Joliet, UCS-2 level 3)
 *    sector 18      volume descriptor set terminator
 *    then           path tables (primary L, primary M, Joliet L, Joliet M)
 *    then           directory extents (primary tree, then Joliet tree)
 *    then           file data, one extent per file, shared by both trees
 *    then           padding
 *
 *  Everything before the file data is built in memory. File data is read from the host
 *  files when the guest asks for it. Mac OS X uses the Joliet tree, so the guest sees the
 *  real (Unicode, mixed case, up to 64 character) names; the primary tree is a fallback
 *  with shortened upper case names for systems without Joliet.
 */

#include "sysdeps.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <dirent.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#include <algorithm>
#include <map>
#include <set>
#include <string>
#include <vector>
#include "folderiso.h"

#define ISOSECTOR 2048
#define ISODESCRIPTOR 16
#define ISOPADSECTORS 150
#define ISOMAXDEPTH 32
#define ISOMAXNODES 1000000
#define ISOMAXMETADATA (512u * 1024u * 1024u)
#define ISOMAXFILESIZE 0xffffffffULL
#define ISOPRIMARYFILE 30
#define ISOPRIMARYDIRECTORY 31
#define ISOPRIMARYEXTENSION 8
#define ISOPRIMARYVOLUME 32
#define ISOJOLIETNAME 64
#define ISOJOLIETEXTENSION 16
#define ISOJOLIETVOLUME 16
#define ISOFDCACHE 4

struct FolderIsoNode {
	std::string path;
	std::string name;
	std::string primary;
	std::vector<uint16> joliet;
	int directory;
	int parent;
	uint64 size;
	time_t mtime;
	uint32 sector;
	std::vector<int> children;
	std::vector<int> jolietchildren;
	uint32 primarysector;
	uint32 primarylength;
	uint32 jolietsector;
	uint32 jolietlength;
	uint16 primarynumber;
	uint16 jolietnumber;
};

struct FolderIso {
	std::vector<FolderIsoNode> nodes;
	std::vector<int> primaryorder;
	std::vector<int> jolietorder;
	std::vector<int> files;
	std::vector<uint64> filestarts;
	std::vector<uint8> metadata;
	uint64 size;
	int fdnode[ISOFDCACHE];
	int fd[ISOFDCACHE];
	int fdnext;
};

static void FolderIsoPut16LE(uint8 *data, uint32 value)
{
	data[0] = (uint8)value;
	data[1] = (uint8)(value >> 8);
}

static void FolderIsoPut16BE(uint8 *data, uint32 value)
{
	data[0] = (uint8)(value >> 8);
	data[1] = (uint8)value;
}

static void FolderIsoPut32LE(uint8 *data, uint32 value)
{
	data[0] = (uint8)value;
	data[1] = (uint8)(value >> 8);
	data[2] = (uint8)(value >> 16);
	data[3] = (uint8)(value >> 24);
}

static void FolderIsoPut32BE(uint8 *data, uint32 value)
{
	data[0] = (uint8)(value >> 24);
	data[1] = (uint8)(value >> 16);
	data[2] = (uint8)(value >> 8);
	data[3] = (uint8)value;
}

static void FolderIsoPutBoth16(uint8 *data, uint32 value)
{
	FolderIsoPut16LE(data, value);
	FolderIsoPut16BE(data + 2, value);
}

static void FolderIsoPutBoth32(uint8 *data, uint32 value)
{
	FolderIsoPut32LE(data, value);
	FolderIsoPut32BE(data + 4, value);
}

static void FolderIsoPutRecordDate(uint8 *data, time_t when)
{
	struct tm parts;
	memset(&parts, 0, sizeof(parts));
	gmtime_r(&when, &parts);
	data[0] = (uint8)parts.tm_year;
	data[1] = (uint8)(parts.tm_mon + 1);
	data[2] = (uint8)parts.tm_mday;
	data[3] = (uint8)parts.tm_hour;
	data[4] = (uint8)parts.tm_min;
	data[5] = (uint8)parts.tm_sec;
	data[6] = 0;
}

static void FolderIsoPutVolumeDate(uint8 *data, time_t when)
{
	char text[32];
	struct tm parts;
	if (when == 0) {
		memset(data, '0', 16);
		data[16] = 0;
		return;
	}
	memset(&parts, 0, sizeof(parts));
	gmtime_r(&when, &parts);
	snprintf(text, sizeof(text), "%04d%02d%02d%02d%02d%02d00", parts.tm_year + 1900, parts.tm_mon + 1,
		parts.tm_mday, parts.tm_hour, parts.tm_min, parts.tm_sec);
	memcpy(data, text, 16);
	data[16] = 0;
}

// Decodes UTF-8 into UCS-2, turning anything Joliet cannot hold into '_'
static std::vector<uint16> FolderIsoUcs2(const std::string &text)
{
	std::vector<uint16> result;
	size_t index = 0;
	while (index < text.size()) {
		uint32 byte = (uint8)text[index];
		uint32 character;
		int extra;
		if (byte < 0x80) {
			character = byte;
			extra = 0;
		} else if ((byte & 0xe0) == 0xc0) {
			character = byte & 0x1f;
			extra = 1;
		} else if ((byte & 0xf0) == 0xe0) {
			character = byte & 0x0f;
			extra = 2;
		} else if ((byte & 0xf8) == 0xf0) {
			character = byte & 0x07;
			extra = 3;
		} else {
			character = '_';
			extra = 0;
		}
		index++;
		for (int count = 0; count < extra; count++) {
			if (index >= text.size() || ((uint8)text[index] & 0xc0) != 0x80) {
				character = '_';
				break;
			}
			character = (character << 6) | ((uint8)text[index] & 0x3f);
			index++;
		}
		if (character > 0xffff || (character >= 0xd800 && character <= 0xdfff))
			character = '_';
		if (character < 0x20 || character == '*' || character == '/' || character == ':' ||
			character == ';' || character == '?' || character == '\\')
			character = '_';
		result.push_back((uint16)character);
	}
	return result;
}

// Upper case d-characters for the primary tree; each non-ASCII character becomes one '_'
static std::string FolderIsoDCharacters(const std::string &text)
{
	std::string result;
	for (size_t index = 0; index < text.size(); index++) {
		uint8 byte = (uint8)text[index];
		if ((byte & 0xc0) == 0x80)
			continue;
		if (byte >= 'a' && byte <= 'z')
			result += (char)(byte - 'a' + 'A');
		else if ((byte >= 'A' && byte <= 'Z') || (byte >= '0' && byte <= '9') || byte == '_')
			result += (char)byte;
		else
			result += '_';
	}
	return result;
}

static std::string FolderIsoPrimaryName(const std::string &name, int directory, int attempt)
{
	std::string stem = name;
	std::string extension;
	size_t dot = directory ? std::string::npos : name.rfind('.');
	if (dot != std::string::npos && dot > 0) {
		stem = name.substr(0, dot);
		extension = name.substr(dot + 1);
	}
	stem = FolderIsoDCharacters(stem);
	extension = FolderIsoDCharacters(extension);
	if (extension.size() > ISOPRIMARYEXTENSION)
		extension.resize(ISOPRIMARYEXTENSION);
	std::string suffix;
	if (attempt) {
		char text[16];
		snprintf(text, sizeof(text), "_%d", attempt);
		suffix = text;
	}
	size_t limit = directory ? ISOPRIMARYDIRECTORY : ISOPRIMARYFILE - 1 - extension.size();
	if (stem.size() + suffix.size() > limit)
		stem.resize(limit - suffix.size());
	stem += suffix;
	if (stem.empty())
		stem = "_";
	if (directory)
		return stem;
	return stem + "." + extension + ";1";
}

static std::vector<uint16> FolderIsoJolietName(const std::string &name, int directory, int attempt)
{
	std::vector<uint16> text = FolderIsoUcs2(name);
	std::vector<uint16> stem = text;
	std::vector<uint16> extension;
	if (!directory) {
		for (size_t index = text.size(); index > 1; index--) {
			if (text[index - 1] == '.') {
				if (text.size() - index <= ISOJOLIETEXTENSION) {
					stem.assign(text.begin(), text.begin() + (index - 1));
					extension.assign(text.begin() + (index - 1), text.end());
				}
				break;
			}
		}
	}
	std::vector<uint16> suffix;
	if (attempt) {
		char digits[16];
		snprintf(digits, sizeof(digits), " %d", attempt + 1);
		for (const char *character = digits; *character; character++)
			suffix.push_back((uint16)*character);
	}
	size_t limit = ISOJOLIETNAME - extension.size();
	if (stem.size() + suffix.size() > limit) {
		stem.resize(limit - suffix.size());
		while (!stem.empty() && (stem.back() == ' ' || stem.back() == '.'))
			stem.pop_back();
	}
	std::vector<uint16> result = stem;
	result.insert(result.end(), suffix.begin(), suffix.end());
	result.insert(result.end(), extension.begin(), extension.end());
	if (result.empty())
		result.push_back('_');
	if (!directory) {
		result.push_back(';');
		result.push_back('1');
	}
	return result;
}

static int FolderIsoScan(FolderIso *image, int index, int depth)
{
	std::vector<int> found;
	DIR *directory;
	struct dirent *entry;
	if (depth >= ISOMAXDEPTH) {
		fprintf(stderr, "folderiso: %s is nested too deep, leaving it empty\n", image->nodes[index].path.c_str());
		return 1;
	}
	directory = opendir(image->nodes[index].path.c_str());
	if (directory == NULL)
		return 1;
	while ((entry = readdir(directory)) != NULL) {
		struct stat status;
		FolderIsoNode node;
		// Hidden host files (.DS_Store, ._ AppleDouble files, .Trashes) stay hidden
		if (entry->d_name[0] == '.')
			continue;
		if (image->nodes.size() >= ISOMAXNODES) {
			closedir(directory);
			fprintf(stderr, "folderiso: more than %d files\n", ISOMAXNODES);
			return 0;
		}
		node.path = image->nodes[index].path + "/" + entry->d_name;
		// Symbolic links are skipped so a link back up the tree cannot loop
		if (lstat(node.path.c_str(), &status) != 0)
			continue;
		if (!S_ISDIR(status.st_mode) && !S_ISREG(status.st_mode))
			continue;
		if (S_ISREG(status.st_mode) && (uint64)status.st_size > ISOMAXFILESIZE) {
			fprintf(stderr, "folderiso: skipping %s, ISO 9660 files must be under 4 GB\n", node.path.c_str());
			continue;
		}
		node.name = entry->d_name;
		node.directory = S_ISDIR(status.st_mode);
		node.parent = index;
		node.size = node.directory ? 0 : (uint64)status.st_size;
		node.mtime = status.st_mtime;
		node.sector = 0;
		node.primarysector = node.primarylength = 0;
		node.jolietsector = node.jolietlength = 0;
		node.primarynumber = node.jolietnumber = 0;
		image->nodes.push_back(node);
		found.push_back((int)image->nodes.size() - 1);
	}
	closedir(directory);
	image->nodes[index].children = found;
	for (size_t child = 0; child < found.size(); child++) {
		if (image->nodes[found[child]].directory && !FolderIsoScan(image, found[child], depth + 1))
			return 0;
	}
	return 1;
}

static bool FolderIsoHostOrder(FolderIsoNode *left, FolderIsoNode *right)
{
	return left->name < right->name;
}

// Gives every child a primary and a Joliet name that is unique within its directory. Names that
// shorten to the same base get numbered; each base remembers its next number so a folder full of
// names with one long common prefix stays linear.
static void FolderIsoNameChildren(FolderIso *image, int index)
{
	std::vector<FolderIsoNode *> sorted;
	std::set<std::string> primaries;
	std::set<std::vector<uint16> > joliets;
	std::map<std::string, int> primarynext;
	std::map<std::vector<uint16>, int> jolietnext;
	FolderIsoNode &parent = image->nodes[index];
	for (size_t child = 0; child < parent.children.size(); child++)
		sorted.push_back(&image->nodes[parent.children[child]]);
	std::sort(sorted.begin(), sorted.end(), FolderIsoHostOrder);
	for (size_t child = 0; child < sorted.size(); child++) {
		FolderIsoNode *node = sorted[child];
		std::string primarybase = FolderIsoPrimaryName(node->name, node->directory, 0);
		std::vector<uint16> jolietbase = FolderIsoJolietName(node->name, node->directory, 0);
		int &primaryattempt = primarynext[primarybase];
		int &jolietattempt = jolietnext[jolietbase];
		do
			node->primary = FolderIsoPrimaryName(node->name, node->directory, primaryattempt++);
		while (!primaries.insert(node->primary).second);
		do
			node->joliet = FolderIsoJolietName(node->name, node->directory, jolietattempt++);
		while (!joliets.insert(node->joliet).second);
	}
}

struct FolderIsoPrimaryLess {
	const FolderIso *image;
	bool operator()(int left, int right) const { return image->nodes[left].primary < image->nodes[right].primary; }
};

struct FolderIsoJolietLess {
	const FolderIso *image;
	bool operator()(int left, int right) const { return image->nodes[left].joliet < image->nodes[right].joliet; }
};

static void FolderIsoSortChildren(FolderIso *image)
{
	FolderIsoPrimaryLess primaryless = { image };
	FolderIsoJolietLess jolietless = { image };
	for (size_t index = 0; index < image->nodes.size(); index++) {
		FolderIsoNode &node = image->nodes[index];
		if (!node.directory)
			continue;
		node.jolietchildren = node.children;
		std::sort(node.children.begin(), node.children.end(), primaryless);
		std::sort(node.jolietchildren.begin(), node.jolietchildren.end(), jolietless);
	}
}

// Path table order: breadth first, so each level is sorted by parent number, then by name
static void FolderIsoDirectoryOrder(FolderIso *image, int joliet, std::vector<int> &order)
{
	order.clear();
	order.push_back(0);
	for (size_t position = 0; position < order.size(); position++) {
		const FolderIsoNode &node = image->nodes[order[position]];
		const std::vector<int> &children = joliet ? node.jolietchildren : node.children;
		for (size_t child = 0; child < children.size(); child++)
			if (image->nodes[children[child]].directory)
				order.push_back(children[child]);
	}
	for (size_t position = 0; position < order.size(); position++) {
		if (joliet)
			image->nodes[order[position]].jolietnumber = (uint16)(position + 1);
		else
			image->nodes[order[position]].primarynumber = (uint16)(position + 1);
	}
}

static uint32 FolderIsoIdentifier(const FolderIsoNode &node, int joliet, uint8 *identifier)
{
	if (joliet) {
		for (size_t index = 0; index < node.joliet.size(); index++)
			FolderIsoPut16BE(identifier + index * 2, node.joliet[index]);
		return (uint32)node.joliet.size() * 2;
	}
	memcpy(identifier, node.primary.data(), node.primary.size());
	return (uint32)node.primary.size();
}

static uint32 FolderIsoRecordLength(uint32 identifierlength)
{
	uint32 length = 33 + identifierlength;
	return (length + 1) & ~1u;
}

static uint32 FolderIsoDirectoryLength(FolderIso *image, int index, int joliet)
{
	const FolderIsoNode &node = image->nodes[index];
	const std::vector<int> &children = joliet ? node.jolietchildren : node.children;
	uint8 identifier[256];
	uint32 offset = 34 + 34;
	for (size_t child = 0; child < children.size(); child++) {
		uint32 length = FolderIsoRecordLength(FolderIsoIdentifier(image->nodes[children[child]], joliet, identifier));
		if (offset % ISOSECTOR + length > ISOSECTOR)
			offset = (offset + ISOSECTOR - 1) / ISOSECTOR * ISOSECTOR;
		offset += length;
	}
	return (offset + ISOSECTOR - 1) / ISOSECTOR * ISOSECTOR;
}

static uint32 FolderIsoPathTableSize(FolderIso *image, const std::vector<int> &order, int joliet)
{
	uint8 identifier[256];
	uint32 size = 0;
	for (size_t position = 0; position < order.size(); position++) {
		uint32 length = position == 0 ? 1 : FolderIsoIdentifier(image->nodes[order[position]], joliet, identifier);
		size += 8 + length + (length & 1);
	}
	return size;
}

static uint32 FolderIsoPutRecord(uint8 *data, uint32 sector, uint32 length, time_t mtime, int directory,
	const uint8 *identifier, uint32 identifierlength)
{
	uint32 recordlength = FolderIsoRecordLength(identifierlength);
	memset(data, 0, recordlength);
	data[0] = (uint8)recordlength;
	FolderIsoPutBoth32(data + 2, sector);
	FolderIsoPutBoth32(data + 10, length);
	FolderIsoPutRecordDate(data + 18, mtime);
	data[25] = directory ? 2 : 0;
	FolderIsoPutBoth16(data + 28, 1);
	data[32] = (uint8)identifierlength;
	memcpy(data + 33, identifier, identifierlength);
	return recordlength;
}

static void FolderIsoDirectoryExtent(const FolderIsoNode &node, int joliet, uint32 *sector, uint32 *length)
{
	*sector = joliet ? node.jolietsector : node.primarysector;
	*length = joliet ? node.jolietlength : node.primarylength;
}

static void FolderIsoWriteDirectory(FolderIso *image, int index, int joliet)
{
	const FolderIsoNode &node = image->nodes[index];
	const FolderIsoNode &parent = image->nodes[node.parent < 0 ? index : node.parent];
	const std::vector<int> &children = joliet ? node.jolietchildren : node.children;
	uint8 identifier[256];
	uint32 sector;
	uint32 length;
	uint32 offset = 0;
	FolderIsoDirectoryExtent(node, joliet, &sector, &length);
	uint8 *base = &image->metadata[(size_t)sector * ISOSECTOR];
	identifier[0] = 0;
	offset += FolderIsoPutRecord(base + offset, sector, length, node.mtime, 1, identifier, 1);
	FolderIsoDirectoryExtent(parent, joliet, &sector, &length);
	identifier[0] = 1;
	offset += FolderIsoPutRecord(base + offset, sector, length, parent.mtime, 1, identifier, 1);
	for (size_t position = 0; position < children.size(); position++) {
		const FolderIsoNode &child = image->nodes[children[position]];
		uint32 identifierlength = FolderIsoIdentifier(child, joliet, identifier);
		if (offset % ISOSECTOR + FolderIsoRecordLength(identifierlength) > ISOSECTOR)
			offset = (offset + ISOSECTOR - 1) / ISOSECTOR * ISOSECTOR;
		if (child.directory)
			FolderIsoDirectoryExtent(child, joliet, &sector, &length);
		else {
			sector = child.sector;
			length = (uint32)child.size;
		}
		offset += FolderIsoPutRecord(base + offset, sector, length, child.mtime, child.directory, identifier, identifierlength);
	}
}

static void FolderIsoWritePathTable(FolderIso *image, const std::vector<int> &order, int joliet, int bigendian, uint8 *data)
{
	uint8 identifier[256];
	for (size_t position = 0; position < order.size(); position++) {
		const FolderIsoNode &node = image->nodes[order[position]];
		const FolderIsoNode &parent = image->nodes[node.parent < 0 ? order[position] : node.parent];
		uint32 sector;
		uint32 length;
		uint32 identifierlength;
		uint32 parentnumber = joliet ? parent.jolietnumber : parent.primarynumber;
		if (position == 0) {
			identifier[0] = 0;
			identifierlength = 1;
		} else
			identifierlength = FolderIsoIdentifier(node, joliet, identifier);
		FolderIsoDirectoryExtent(node, joliet, &sector, &length);
		data[0] = (uint8)identifierlength;
		data[1] = 0;
		if (bigendian) {
			FolderIsoPut32BE(data + 2, sector);
			FolderIsoPut16BE(data + 6, parentnumber);
		} else {
			FolderIsoPut32LE(data + 2, sector);
			FolderIsoPut16LE(data + 6, parentnumber);
		}
		memcpy(data + 8, identifier, identifierlength);
		if (identifierlength & 1)
			data[8 + identifierlength] = 0;
		data += 8 + identifierlength + (identifierlength & 1);
	}
}

static void FolderIsoPutText(uint8 *data, size_t size, const std::string &text, int joliet)
{
	if (joliet) {
		std::vector<uint16> characters = FolderIsoUcs2(text);
		for (size_t index = 0; index + 1 < size; index += 2)
			FolderIsoPut16BE(data + index, index / 2 < characters.size() ? characters[index / 2] : ' ');
		if (size & 1)
			data[size - 1] = 0;
		return;
	}
	memset(data, ' ', size);
	memcpy(data, text.data(), std::min(size, text.size()));
}

static void FolderIsoWriteDescriptor(FolderIso *image, uint8 *data, int joliet, uint32 pathtablesize,
	uint32 lsector, uint32 msector, time_t now)
{
	const FolderIsoNode &root = image->nodes[0];
	uint8 identifier = 0;
	uint32 sector;
	uint32 length;
	std::string volume;
	data[0] = joliet ? 2 : 1;
	memcpy(data + 1, "CD001", 5);
	data[6] = 1;
	FolderIsoPutText(data + 8, 32, "", joliet);
	if (joliet) {
		std::vector<uint16> name = FolderIsoUcs2(root.name);
		if (name.size() > ISOJOLIETVOLUME)
			name.resize(ISOJOLIETVOLUME);
		for (size_t index = 0; index < 16; index++)
			FolderIsoPut16BE(data + 40 + index * 2, index < name.size() ? name[index] : ' ');
	} else {
		volume = FolderIsoDCharacters(root.name);
		if (volume.size() > ISOPRIMARYVOLUME)
			volume.resize(ISOPRIMARYVOLUME);
		FolderIsoPutText(data + 40, 32, volume, 0);
	}
	FolderIsoPutBoth32(data + 80, (uint32)(image->size / ISOSECTOR));
	if (joliet) {
		data[88] = '%';
		data[89] = '/';
		data[90] = 'E';
	}
	FolderIsoPutBoth16(data + 120, 1);
	FolderIsoPutBoth16(data + 124, 1);
	FolderIsoPutBoth16(data + 128, ISOSECTOR);
	FolderIsoPutBoth32(data + 132, pathtablesize);
	FolderIsoPut32LE(data + 140, lsector);
	FolderIsoPut32BE(data + 148, msector);
	FolderIsoDirectoryExtent(root, joliet, &sector, &length);
	FolderIsoPutRecord(data + 156, sector, length, root.mtime, 1, &identifier, 1);
	FolderIsoPutText(data + 190, 128, "", joliet);
	FolderIsoPutText(data + 318, 128, "", joliet);
	FolderIsoPutText(data + 446, 128, "", joliet);
	FolderIsoPutText(data + 574, 128, joliet ? "SheepShaver folder" : "SHEEPSHAVER FOLDER", joliet);
	FolderIsoPutText(data + 702, 37, "", joliet);
	FolderIsoPutText(data + 739, 37, "", joliet);
	FolderIsoPutText(data + 776, 37, "", joliet);
	FolderIsoPutVolumeDate(data + 813, now);
	FolderIsoPutVolumeDate(data + 830, now);
	FolderIsoPutVolumeDate(data + 847, 0);
	FolderIsoPutVolumeDate(data + 864, 0);
	data[881] = 1;
}

static uint32 FolderIsoSectors(uint64 bytes)
{
	return (uint32)((bytes + ISOSECTOR - 1) / ISOSECTOR);
}

static int FolderIsoLayout(FolderIso *image)
{
	uint32 primarytable;
	uint32 joliettable;
	uint64 next;
	time_t now = time(NULL);
	for (size_t index = 0; index < image->nodes.size(); index++)
		if (image->nodes[index].directory)
			FolderIsoNameChildren(image, (int)index);
	FolderIsoSortChildren(image);
	FolderIsoDirectoryOrder(image, 0, image->primaryorder);
	FolderIsoDirectoryOrder(image, 1, image->jolietorder);
	if (image->primaryorder.size() > 0xffff) {
		fprintf(stderr, "folderiso: more than 65535 folders\n");
		return 0;
	}

	primarytable = FolderIsoPathTableSize(image, image->primaryorder, 0);
	joliettable = FolderIsoPathTableSize(image, image->jolietorder, 1);
	next = ISODESCRIPTOR + 3;
	uint32 primaryl = (uint32)next;
	next += FolderIsoSectors(primarytable);
	uint32 primarym = (uint32)next;
	next += FolderIsoSectors(primarytable);
	uint32 jolietl = (uint32)next;
	next += FolderIsoSectors(joliettable);
	uint32 jolietm = (uint32)next;
	next += FolderIsoSectors(joliettable);
	for (size_t position = 0; position < image->primaryorder.size(); position++) {
		FolderIsoNode &node = image->nodes[image->primaryorder[position]];
		node.primarylength = FolderIsoDirectoryLength(image, image->primaryorder[position], 0);
		node.primarysector = (uint32)next;
		next += node.primarylength / ISOSECTOR;
	}
	for (size_t position = 0; position < image->jolietorder.size(); position++) {
		FolderIsoNode &node = image->nodes[image->jolietorder[position]];
		node.jolietlength = FolderIsoDirectoryLength(image, image->jolietorder[position], 1);
		node.jolietsector = (uint32)next;
		next += node.jolietlength / ISOSECTOR;
	}
	if (next * ISOSECTOR > ISOMAXMETADATA) {
		fprintf(stderr, "folderiso: directory data too large\n");
		return 0;
	}
	uint64 metadatasectors = next;

	// File data follows the directories, in primary tree order so a folder's files sit together
	for (size_t position = 0; position < image->primaryorder.size(); position++) {
		const FolderIsoNode &directory = image->nodes[image->primaryorder[position]];
		for (size_t child = 0; child < directory.children.size(); child++) {
			FolderIsoNode &node = image->nodes[directory.children[child]];
			if (node.directory || node.size == 0)
				continue;
			node.sector = (uint32)next;
			image->files.push_back(directory.children[child]);
			image->filestarts.push_back(next * ISOSECTOR);
			next += FolderIsoSectors(node.size);
		}
	}
	next += ISOPADSECTORS;
	if (next > 0xffffffffULL) {
		fprintf(stderr, "folderiso: folder too large for an ISO 9660 image\n");
		return 0;
	}
	image->size = next * ISOSECTOR;

	image->metadata.assign((size_t)(metadatasectors * ISOSECTOR), 0);
	uint8 *metadata = &image->metadata[0];
	FolderIsoWriteDescriptor(image, metadata + ISODESCRIPTOR * ISOSECTOR, 0, primarytable, primaryl, primarym, now);
	FolderIsoWriteDescriptor(image, metadata + (ISODESCRIPTOR + 1) * ISOSECTOR, 1, joliettable, jolietl, jolietm, now);
	uint8 *terminator = metadata + (ISODESCRIPTOR + 2) * ISOSECTOR;
	terminator[0] = 255;
	memcpy(terminator + 1, "CD001", 5);
	terminator[6] = 1;
	FolderIsoWritePathTable(image, image->primaryorder, 0, 0, metadata + (size_t)primaryl * ISOSECTOR);
	FolderIsoWritePathTable(image, image->primaryorder, 0, 1, metadata + (size_t)primarym * ISOSECTOR);
	FolderIsoWritePathTable(image, image->jolietorder, 1, 0, metadata + (size_t)jolietl * ISOSECTOR);
	FolderIsoWritePathTable(image, image->jolietorder, 1, 1, metadata + (size_t)jolietm * ISOSECTOR);
	for (size_t position = 0; position < image->primaryorder.size(); position++)
		FolderIsoWriteDirectory(image, image->primaryorder[position], 0);
	for (size_t position = 0; position < image->jolietorder.size(); position++)
		FolderIsoWriteDirectory(image, image->jolietorder[position], 1);
	return 1;
}

int FolderIsoOpen(const char *path, const char *volumename, FolderIso **image)
{
	struct stat status;
	FolderIsoNode root;
	if (path == NULL || stat(path, &status) != 0 || !S_ISDIR(status.st_mode))
		return FOLDERISONOTFOLDER;
	root.path = path;
	while (root.path.size() > 1 && root.path[root.path.size() - 1] == '/')
		root.path.resize(root.path.size() - 1);
	size_t slash = root.path.rfind('/');
	root.name = slash == std::string::npos ? root.path : root.path.substr(slash + 1);
	if (volumename != NULL && volumename[0] != 0)
		root.name = volumename;
	root.directory = 1;
	root.parent = -1;
	root.size = 0;
	root.mtime = status.st_mtime;
	root.sector = 0;
	root.primarysector = root.primarylength = 0;
	root.jolietsector = root.jolietlength = 0;
	root.primarynumber = root.jolietnumber = 0;

	FolderIso *iso = new FolderIso;
	iso->size = 0;
	iso->fdnext = 0;
	for (int slot = 0; slot < ISOFDCACHE; slot++) {
		iso->fdnode[slot] = -1;
		iso->fd[slot] = -1;
	}
	iso->nodes.push_back(root);
	if (!FolderIsoScan(iso, 0, 0) || !FolderIsoLayout(iso)) {
		delete iso;
		return FOLDERISOFAILED;
	}
	*image = iso;
	return FOLDERISOOPENED;
}

void FolderIsoClose(FolderIso *image)
{
	if (image == NULL)
		return;
	for (int slot = 0; slot < ISOFDCACHE; slot++)
		if (image->fd[slot] >= 0)
			close(image->fd[slot]);
	delete image;
}

static int FolderIsoFileDescriptor(FolderIso *image, int file)
{
	int slot;
	for (slot = 0; slot < ISOFDCACHE; slot++)
		if (image->fdnode[slot] == file)
			return image->fd[slot];
	slot = image->fdnext;
	image->fdnext = (image->fdnext + 1) % ISOFDCACHE;
	if (image->fd[slot] >= 0)
		close(image->fd[slot]);
	image->fd[slot] = open(image->nodes[image->files[file]].path.c_str(), O_RDONLY);
	image->fdnode[slot] = image->fd[slot] >= 0 ? file : -1;
	return image->fd[slot];
}

// A file that shrank or vanished on the host since the folder was opened reads as zeros
static void FolderIsoReadFile(FolderIso *image, int file, uint8 *buffer, uint64 offset, size_t length)
{
	int fd = FolderIsoFileDescriptor(image, file);
	size_t done = 0;
	while (fd >= 0 && done < length) {
		ssize_t actual = pread(fd, buffer + done, length - done, (off_t)(offset + done));
		if (actual <= 0)
			break;
		done += (size_t)actual;
	}
	if (done < length)
		memset(buffer + done, 0, length - done);
}

size_t FolderIsoRead(FolderIso *image, void *buffer, loff_t offset, size_t length)
{
	uint8 *target = (uint8 *)buffer;
	size_t done = 0;
	if (offset < 0 || (uint64)offset >= image->size)
		return 0;
	if ((uint64)offset + length > image->size)
		length = (size_t)(image->size - (uint64)offset);
	while (done < length) {
		uint64 position = (uint64)offset + done;
		size_t chunk = length - done;
		if (position < image->metadata.size()) {
			chunk = (size_t)std::min((uint64)chunk, (uint64)image->metadata.size() - position);
			memcpy(target + done, &image->metadata[(size_t)position], chunk);
		} else {
			size_t file = std::upper_bound(image->filestarts.begin(), image->filestarts.end(), position) - image->filestarts.begin();
			uint64 end;
			if (file > 0 && position < image->filestarts[file - 1] + image->nodes[image->files[file - 1]].size) {
				end = image->filestarts[file - 1] + image->nodes[image->files[file - 1]].size;
				chunk = (size_t)std::min((uint64)chunk, end - position);
				FolderIsoReadFile(image, (int)(file - 1), target + done, position - image->filestarts[file - 1], chunk);
			} else {
				end = file < image->filestarts.size() ? image->filestarts[file] : image->size;
				chunk = (size_t)std::min((uint64)chunk, end - position);
				memset(target + done, 0, chunk);
			}
		}
		done += chunk;
	}
	return done;
}

loff_t FolderIsoSize(FolderIso *image)
{
	return (loff_t)image->size;
}
