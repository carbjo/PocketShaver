/*
 *  Copyright (C) 2002-2010  The DOSBox Team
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
 *  Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
 */

/* Geoffrey Brown 2010
 * Includes ideas from dosbox src/dos/cdrom_image.cpp
 *
 * Limitations:	1) cue files must reference single bin file
 *              2) only supports raw mode1 data and audio
 *              3) no support for audio flags
 *              4) requires SDL audio or OS X core audio
 *              5) limited cue file keyword support
 *
 * Creating cue/bin files:
 * 	cdrdao read-cd --read-raw --paranoia 3 foo.toc
 *  toc2cue foo.toc
 */

#include "sysdeps.h"
#include "vec_data.h"
#include <stdio.h>
#include <stdlib.h>
#include <ctype.h>
#include <string.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <errno.h>
#if defined(_WIN32) || defined(WIN32)
#include <io.h>
#ifndef O_BINARY
#define O_BINARY 0
#endif
#elif !defined(USE_SFL)
#include <unistd.h>
#endif

#if defined(USE_SFL)
#define BINCUE_SEPARATORS "/\\:"
#else
#define BINCUE_SEPARATORS "/\\"
#endif

static size_t BinCueDirectoryLength(const char *path)
{
	size_t length;
	length = strlen(path);
	while (length > 0 && strchr(BINCUE_SEPARATORS, path[length - 1]) == NULL)
		length--;
	return length;
}

#include <list>
#include <vector>

#ifdef OSX_CORE_AUDIO
#include "../MacOSX/MacOSX_sound_if.h"
static int bincue_core_audio_callback(void);
#endif

#ifdef USE_SDL_AUDIO
#include "my_sdl.h"
	#if defined(USE_SDL3)
		#include <SDL3/SDL_audio.h>
	#elif defined(USE_SDL2)
		#include <SDL2/SDL_audio.h>
	#else
		#include <SDL_audio.h>
	#endif
#endif

#ifdef WIN32
#define bzero(b,len) (memset((b), '\0', (len)), (void) 0)
#define bcopy(b1,b2,len) (memmove((b2), (b1), (len)), (void) 0)
#endif

#include "bincue.h"
#include "sys.h"
#if defined(USE_SFL)
#include "main.h"
#include "posix_emu.h"
#endif

#if defined(QD3D_AUDIO_LOGGING_ENABLED) && QD3D_AUDIO_LOGGING_ENABLED
#include "gfx_log.h"
#else
#define QD3D_AUDIO_LOG(...) do { } while (0)
#endif
#define DEBUG 0
#include "debug.h"

#define MAXTRACK 100
#define MAXLINE 512
#define CD_FRAMES 75
//#define RAW_SECTOR_SIZE		2352
//#define COOKED_SECTOR_SIZE	2048

// Bits of Track Control Field -- These are standard for scsi cd players

#define PREMPHASIS 0x1
#define COPY	   0x2
#define DATA	   0x4
#define AUDIO	   0
#define FOURTRACK  0x8

// HACK (TODO put somewhere else): Mac on Mac funcs
#if defined(macintosh)
#include <Files.h>
static int BincueMacOpen(const char *path)
{
	Str255 pascalpath;
	FSSpec spec;
	short reference;
	size_t length;
	length = strlen(path);
	if (length > 255)
		return -1;
	pascalpath[0] = (unsigned char)length;
	memcpy(pascalpath + 1, path, length);
	if (FSMakeFSSpec(0, 0, pascalpath, &spec) != noErr
			|| FSpOpenDF(&spec, fsRdPerm, &reference) != noErr)
		return -1;
	return reference;
}
static long BincueMacRead(int file, void *buffer, size_t length)
{
	long count;
	OSErr error;
	count = (long)length;
	error = FSRead((short)file, &count, buffer);
	if (error != noErr && error != eofErr)
		return -1;
	return count;
}
static long BincueMacSeek(int file, long offset, int origin)
{
	short mode;
	long position;
	mode = fsFromStart;
	if (origin == SEEK_CUR)
		mode = fsFromMark;
	else if (origin == SEEK_END)
		mode = fsFromLEOF;
	if (SetFPos((short)file, mode, offset) != noErr
			|| GetFPos((short)file, &position) != noErr)
		return -1;
	return position;
}
#undef open
#undef read
#undef lseek
#undef close
#define open(path, flags) BincueMacOpen(path)
#define read BincueMacRead
#define lseek BincueMacSeek
#define close(file) FSClose((short)(file))
#endif

// Audio status -- These are standard for scsi cd players
#define CDROM_AUDIO_INVALID    0x00
#define CDROM_AUDIO_PLAY       0x11
#define CDROM_AUDIO_PAUSED     0x12
#define CDROM_AUDIO_COMPLETED  0x13
#define CDROM_AUDIO_ERROR      0x14
#define CDROM_AUDIO_NO_STATUS  0x15

typedef unsigned char uint8;

// cuefiles can be challenging as some information is
// implied.  For example, there may a pregap (also postgap)
// of silence that must be generated.  Here we implement
// only the pregap.

typedef struct {
	int number;
	unsigned int start;	// Track start in frames
	unsigned int length;	// Track length in frames
	loff_t fileoffset;		// Track frame start within file
	unsigned int pregap;	// Silence in frames to generate
	unsigned int postgap;	// Silence in frames to generate at end
	unsigned char tcf;		// Track control field
} Track;

typedef struct {
	char *binfile;			// Binary file name
	unsigned int length;	// file length in frames
	int binfh;				// binary file handle
	int tcnt;				// number of tracks
	Track tracks[MAXTRACK]; // Track management
	int raw_sector_size;	// Raw bytes to read per sector
	int cooked_sector_size; // Actual data bytes per sector (depends on Mode)
	int header_size;		// Number of bytes used in header
	int big_endian_audio;   // Expect raw audio samples in big-endian format
} CueSheet;

typedef struct CDPlayer {
	CueSheet *cs;				// cue sheet to play from
	int audiofh;				// file handle for audio data
	unsigned int audioposition; // current position from audiostart (bytes)
	unsigned int audiostart;	// start position if playing (frame)
	unsigned int audioend;		// end position if playing (frames)
	unsigned int silence;		// pregap (silence) bytes
	unsigned char audiostatus;	// See defines above for status
	uint8 volume_left;			// CD player volume (left)
	uint8 volume_right;			// CD player volume (right)
	uint8 volume_mono;			// CD player single-channel volume
	loff_t fileoffset;			// offset from file beginning to audiostart
	bool audio_enabled;			// audio initialized for this player?
	bool scanning;				// is there currently scanning in progress
	int reverse;                // for scanning, 0=forward, 1=reverse
#ifdef OSX_CORE_AUDIO
	OSXsoundOutput soundoutput;
#endif
#if defined(USE_SDL_AUDIO) && !defined(USE_SDL1)
	SDL_AudioStream *stream;
#endif
#if (defined(USE_SDL_AUDIO) && defined(USE_SDL1)) || defined(USE_SFL)
	uint32 resampleposition;
	int16 previousframe[2];
#endif
} CDPlayer;

// Minute,Second,Frame data type

typedef struct {
	int m, s, f; // note size matters since we scan for %d !
} MSF;

// Parser State

static unsigned int totalPregap;
static unsigned int prestart;

// Current audio output settings

struct OutputSettings {
	int freq;
	int format; // SDL format
	int channels;
	int default_cd_player_volume;
};

static bool have_current_output_settings = false;
static OutputSettings current_output_settings;

// CD Player state; multiple players supported through list

static std::list<CDPlayer*> players;
CDPlayer* currently_playing = NULL;

#if defined(USE_SFL)
static B2_mutex *player_lock;
#define LOCK_PLAYER		B2_lock_mutex(player_lock)
#define UNLOCK_PLAYER	B2_unlock_mutex(player_lock)

void InitBinCue() {
	player_lock = B2_create_mutex();
}

void ExitBinCue() {
	B2_delete_mutex(player_lock);
}
#else
#if SDL_VERSION_ATLEAST(3, 0, 0)
static SDL_Mutex *player_lock;
#else
static SDL_mutex *player_lock;
#endif
#define LOCK_PLAYER		SDL_LockMutex(player_lock)
#define UNLOCK_PLAYER	SDL_UnlockMutex(player_lock)

void InitBinCue() {
	player_lock = SDL_CreateMutex();
}

void ExitBinCue() {
	SDL_DestroyMutex(player_lock);
}
#endif

CDPlayer* CSToPlayer(CueSheet* cs)
{
	for (std::list<CDPlayer*>::iterator it = players.begin(); it != players.end(); ++it)
		if (cs == (*it)->cs) // look for cuesheet matching existing player
			return *it;
	return NULL; // if no player with the cuesheet found, return null player
}

static void FramesToMSF(unsigned int frames, MSF *msf)
{
	msf->m = frames/(60 * CD_FRAMES);
	frames = frames%(60 * CD_FRAMES);
	msf->s = frames/CD_FRAMES;
	msf->f = frames%CD_FRAMES;
}

static int MSFToFrames(MSF msf)
{
	return (msf.m * 60 * CD_FRAMES) + (msf.s * CD_FRAMES) + msf.f;
}


static int PositionToTrack(CueSheet *cs, unsigned int position)
{
	for (int i = 0; i < cs->tcnt; i++) {
		/* Track extents are half-open: the frame at the end of one track is
		 * the first frame of the next track.  Using <= here classified an
		 * exact track start as the preceding track.  On mixed-mode discs this
		 * made the first audio track look like part of the data track. */
		if ((position >= cs->tracks[i].start) &&
			(position - cs->tracks[i].start < cs->tracks[i].length))
			return i;
	}
	return cs->tcnt;
}

static bool AddTrack(CueSheet *cs)
{
	int skip = prestart;
	Track *prev;
	Track *curr = &(cs->tracks[cs->tcnt]);

	prestart = 0;

	if (skip > 0) {
		if (skip > curr->start) {
			D(bug("AddTrack: prestart > start\n"));
			return false;
		}
	}

	curr->fileoffset = curr->start * cs->raw_sector_size;

	// now we patch up the indicated time

	curr->start += totalPregap;

	// curr->pregap is supposed to be part of this track, but it
	// must be generated as silence

	totalPregap += curr->pregap;

	if (cs->tcnt == 0) {
		if (curr->number != 1) {
			D(bug("AddTrack: number != 1\n"));
			return false;
		}
		cs->tcnt++;
		return true;
	}

	prev = &(cs->tracks[cs->tcnt - 1]);

	if (prev->start < skip)
		prev->length = skip - prev->start - curr->pregap;
	else
		prev->length = curr->start - prev->start - curr->pregap;

	// error checks

	if (curr->number <= 1) {
		D(bug("Bad track number %d\n", curr->number));
		return false;
	}
	if ((prev->number + 1 != curr->number) && (curr->number != 0xAA)) {
		D(bug("Bad track number %d\n", curr->number));
		return false;
	}
	if (curr->start < prev->start + prev->length) {
		D(bug("unexpected start %d\n", curr->start));
		return false;
	}

	cs->tcnt++;
	return true;
}

static bool ParseCueSheet(FILE *fh, CueSheet *cs, const char *cuefile)
{
	bool seen1st = false;
	char line[MAXLINE];
	unsigned int i_line=0;
	char *keyword;

	totalPregap = 0;
	prestart = 0;

	// Use Audio CD settings by default, otherwise data mode will be specified
	cs->raw_sector_size = 2352;
	cs->cooked_sector_size = 2352;
	cs->header_size = 0;
	cs->big_endian_audio = false;

	while (fgets(line, MAXLINE, fh) != NULL) {
		Track *curr = &cs->tracks[cs->tcnt];

		// check for CUE file

		if (!i_line && (strncmp("FILE", line, 4) != 0)) {
			return false;
		}
		i_line++;

		// extract keyword

		if (NULL != (keyword = strtok(line, " \t\n\t"))) {
			if (!strcmp("FILE", keyword)) {
				char *filename;
				char *filetype;

				if (i_line > 1) {
					D(bug("More than one FILE token\n"));
					goto fail;
				}
				filename = strtok(NULL, "\"\t\n\r");
				filetype = strtok(NULL, " \"\t\n\r");
				if (!filename || !*filename || !filetype) {
					D(bug("Malformed FILE token\n"));
					goto fail;
				}
				if (strcmp("BINARY", filetype) && strcmp("MOTOROLA", filetype)) {
					D(bug("Not binary file %s\n", filetype));
					goto fail;
				}
				else {
					if (!strcmp("MOTOROLA", filetype))
						cs->big_endian_audio = true;
					bool absolute = filename[0] == '/' || filename[0] == '\\';
#if defined(_WIN32) || defined(WIN32)
					absolute = absolute || (isalpha((unsigned char)filename[0]) && filename[1] == ':');
#endif
					if (absolute) {
						cs->binfile = strdup(filename);
					} else {
						const size_t dir_len = BinCueDirectoryLength(cuefile);
						cs->binfile = (char *)malloc(dir_len + strlen(filename) + 1);
						if (cs->binfile) {
							memcpy(cs->binfile, cuefile, dir_len);
							strcpy(cs->binfile + dir_len, filename);
						}
					}
					if (!cs->binfile) goto fail;
				}
			} else if (!strcmp("TRACK", keyword)) {
				char *field;
				int i_track;

				if (seen1st) {
					if (cs->tcnt >= MAXTRACK - 1) {
						D(bug("Too many tracks\n"));
						goto fail;
					}
					if (!AddTrack(cs)){
						D(bug("AddTrack failed \n"));
						goto fail;
					}
					curr = &cs->tracks[cs->tcnt];
				}

				seen1st = true;

				// parse track number

				field = strtok(NULL, " \t\n\r");
				if (!field || 1 != sscanf(field, "%d", &i_track)) {
					D(bug("Expected  track number\n"));
					goto fail;
				}
				curr->number = i_track;

				// parse track type and update sector size for data discs if applicable

				field = strtok(NULL, " \t\n\r");
				if (!field) {
					D(bug("Expected track type\n"));
					goto fail;
				} else if (!strcmp("MODE1/2352", field)) { // red-book CD-ROM standard
					curr->tcf = DATA;
					cs->raw_sector_size = 2352;
					cs->cooked_sector_size = 2048;
					cs->header_size = 16; // remaining 288 bytes for error detection
				} else if (!strcmp("MODE2/2352", field)) { // yellow-book CD-ROM standard
					curr->tcf = DATA;
					cs->raw_sector_size = 2352;
					cs->cooked_sector_size = 2048;
					cs->header_size = 24;
				} else if (!strcmp("MODE1/2048", field)) { // pure data CD-ROM
					curr->tcf = DATA;
					cs->raw_sector_size = 2048;
					cs->cooked_sector_size = 2048;
					cs->header_size = 0; // no header or error bytes
				} else if (!strcmp("AUDIO", field)) {
					curr->tcf = AUDIO;
				} else {
					D(bug("Unexpected track type %s", field));
					goto fail;
				}

			} else if (!strcmp("INDEX", keyword)) {
				char *field;
				int i_index;
				MSF msf;

				// parse INDEX number

				field = strtok(NULL, " \t\n\r");
				if (!field || 1 != sscanf(field, "%d", &i_index)) {
					D(bug("Expected index number"));
					goto fail;
				}

				// parse INDEX start

				field = strtok(NULL, " \t\n\r");
				if (!field || 3 != sscanf(field, "%d:%d:%d",
								 &msf.m, &msf.s, &msf.f)) {
					D(bug("Expected index start frame\n"));
					goto fail;
				}

				if (i_index == 1)
					curr->start = MSFToFrames(msf);
				else if (i_index == 0)
					prestart = MSFToFrames(msf);
			} else if (!strcmp("PREGAP", keyword)) {
				MSF msf;
				char *field = strtok(NULL, " \t\n\r");
				if (!field || 3 != sscanf(field, "%d:%d:%d",
								 &msf.m, &msf.s, &msf.f)) {
					D(bug("Expected pregap frame\n"));
					goto fail;
				}
				curr->pregap = MSFToFrames(msf);

			} else if (!strcmp("POSTGAP", keyword)) {
				MSF msf;
				char *field = strtok(NULL, " \t\n\r");
				if (!field || 3 != sscanf(field, "%d:%d:%d",
								&msf.m, &msf.s, &msf.f)) {
					D(bug("Expected postgap frame\n"));
					goto fail;
				}
				curr->postgap = MSFToFrames(msf);

				// Ignored directives

			} else if (!strcmp("TITLE", keyword)) {
			} else if (!strcmp("PERFORMER", keyword)) {
			} else if (!strcmp("REM", keyword)) {
			} else if (!strcmp("ISRC", keyword)) {
			} else if (!strcmp("SONGWRITER", keyword)) {
			} else {
				D(bug("Unexpected keyword %s\n", keyword));
				goto fail;
			}
		}
	}

	if (!seen1st || !AddTrack(cs)) // add final track
		goto fail;
	return true;
  fail:
	return false;
}

static bool LoadCueSheet(const char *cuefile, CueSheet *cs)
{
	FILE *fh = NULL;
	int binfh = -1;
	loff_t binlength;
	Track *tlast = NULL;

	if (cs) {
		memset(cs, 0, sizeof(*cs));
		if (!(fh = fopen(cuefile, "r"))) {
			return false;
		}

		if (!ParseCueSheet(fh, cs, cuefile)) {
			goto fail;
		}

		// Open bin file and find length
		#ifdef WIN32
			binfh = open(cs->binfile,O_RDONLY|O_BINARY);
		#else
			binfh = open(cs->binfile,O_RDONLY);
		#endif
		if (binfh < 0) {
			D(bug("Can't read bin file %s\n", cs->binfile));
			goto fail;
		}

		binlength = SysGetDescriptorSize(binfh);
		if (binlength < 0) {
			D(bug("Can't get length of bin file %s\n", cs->binfile));
			goto fail;
		}

		// compute length of final track


		tlast = &cs->tracks[cs->tcnt - 1];
		tlast->length = binlength/cs->raw_sector_size
						- tlast->start + totalPregap;

		if (tlast->length < 0) {
			D(bug("Binary file too short \n"));
 		  	goto fail;
   	    }

		// save bin file length and pointer

		cs->length = (unsigned int)(binlength/cs->raw_sector_size);
		cs->binfh = binfh;

		fclose(fh);
		return true;

	  fail:
		if (binfh >= 0)
			close(binfh);
		if (fh)
			fclose(fh);
		free(cs->binfile);
		cs->binfile = NULL;
		return false;

    }
	return false;
}

#if defined(USE_SDL_AUDIO) || defined(USE_SFL)
	static void OpenPlayerStream(CDPlayer * player);
	static void ClosePlayerStream(CDPlayer * player);
#endif


static bool IsRawSectorSync(const unsigned char *sector)
{
	int byteindex;
	if (sector[0] != 0 || sector[11] != 0)
		return false;
	for (byteindex = 1; byteindex < 11; byteindex++)
	{
		if (sector[byteindex] != 0xff)
			return false;
	}
	return true;
}

static bool LoadImageSheet(const char *imagefile, CueSheet *cs)
{
	loff_t imagelength;
	unsigned char firstsector[16];
	int imagefh;
	Track *datatrack;

	memset(cs, 0, sizeof(*cs));
#ifdef WIN32
	imagefh = open(imagefile, O_RDONLY | O_BINARY);
#else
	imagefh = open(imagefile, O_RDONLY);
#endif
	if (imagefh < 0)
		return false;
	imagelength = SysGetDescriptorSize(imagefh);
	if (imagelength < 0 ||
		read(imagefh, firstsector, sizeof(firstsector)) != (int)sizeof(firstsector))
	{
		close(imagefh);
		return false;
	}

	cs->raw_sector_size = 2048;
	cs->cooked_sector_size = 2048;
	cs->header_size = 0;
	if (imagelength % 2352 == 0 && IsRawSectorSync(firstsector))
	{
		cs->raw_sector_size = 2352;
		cs->header_size = 16;
		if (firstsector[15] == 2)
			cs->header_size = 24;
	}

	cs->length = (unsigned int)(imagelength / cs->raw_sector_size);
	cs->binfile = strdup(imagefile);
	if (cs->length == 0 || !cs->binfile)
	{
		free(cs->binfile);
		cs->binfile = NULL;
		close(imagefh);
		return false;
	}
	cs->binfh = imagefh;
	cs->tcnt = 1;
	datatrack = &cs->tracks[0];
	datatrack->number = 1;
	datatrack->start = 0;
	datatrack->length = cs->length;
	datatrack->fileoffset = 0;
	datatrack->tcf = DATA;
	return true;
}

static void *AttachPlayer(CueSheet *cs)
{
	CDPlayer *player = (CDPlayer *) malloc(sizeof(CDPlayer));
	if (!player) {
		close(cs->binfh);
		free(cs->binfile);
		free(cs);
		return NULL;
	}
	player->cs = cs;
	player->volume_left = 0;
	player->volume_right = 0;
	player->volume_mono = 0;
	player->audioposition = 0;
	player->audiostart = 0;
	player->audioend = 0;
	player->silence = 0;
	player->fileoffset = 0;
	player->audio_enabled = false;
	player->scanning = false;
	player->reverse = 0;
#ifdef OSX_CORE_AUDIO
	player->audio_enabled = true;
#endif
	if (player->audio_enabled)
		player->audiostatus = CDROM_AUDIO_NO_STATUS;
	else
		player->audiostatus = CDROM_AUDIO_INVALID;
	/* dup() shares the underlying file position with cs->binfh.  The SDL
	 * audio callback seeks/reads audio while the emulation thread seeks/reads
	 * data sectors; sharing that cursor lets either thread move it between
	 * the other's lseek() and read(), intermittently returning audio bytes to
	 * a CD data read.  Open the BIN again to obtain an independent cursor. */
#ifdef WIN32
	player->audiofh = open(cs->binfile, O_RDONLY | O_BINARY);
#else
	player->audiofh = open(cs->binfile, O_RDONLY);
#endif
	if (player->audiofh < 0)
		player->audio_enabled = false;

#if defined(USE_SDL_AUDIO) || defined(USE_SFL)
	OpenPlayerStream(player);
#endif

	// add to list of available CD players
	players.push_back(player);

	return cs;
}

bool IsCueSheetPath(const char *path)
{
	const char *extension = strrchr(path, '.');
	if (!extension)
		return false;
	return tolower((unsigned char)extension[1]) == 'c' &&
		tolower((unsigned char)extension[2]) == 'u' &&
		tolower((unsigned char)extension[3]) == 'e' &&
		extension[4] == 0;
}

void *OpenCDImage(const char *path)
{
	bool loaded;
	CueSheet *cs = (CueSheet *) malloc(sizeof(CueSheet));
	if (!cs)
		return NULL;
	if (IsCueSheetPath(path))
		loaded = LoadCueSheet(path, cs);
	else
		loaded = LoadImageSheet(path, cs);
	if (!loaded)
	{
		free(cs);
		return NULL;
	}
	return AttachPlayer(cs);
}

static uint32 ReadBigEndian32(const uint8 *bytes)
{
	return ((uint32)bytes[0] << 24) | ((uint32)bytes[1] << 16) | ((uint32)bytes[2] << 8) | bytes[3];
}

void *OpenCDTrackFile(const char *path, int number, unsigned int startframe, unsigned int lengthframes)
{
	uint8 header[4096];
	CueSheet *cs;
	Track *track;
	int imagefh;
	int headerbytes;
	int position;
	uint32 chunksize;
#ifdef WIN32
	imagefh = open(path, O_RDONLY | O_BINARY);
#else
	imagefh = open(path, O_RDONLY);
#endif
	if (imagefh < 0)
		return NULL;
	headerbytes = (int)read(imagefh, header, sizeof(header));
	if (headerbytes < 12 || memcmp(header, "FORM", 4) != 0) {
		close(imagefh);
		return NULL;
	}
	cs = (CueSheet *)malloc(sizeof(CueSheet));
	if (!cs) {
		close(imagefh);
		return NULL;
	}
	memset(cs, 0, sizeof(CueSheet));
	cs->binfile = strdup(path);
	cs->binfh = imagefh;
	cs->tcnt = 1;
	cs->length = lengthframes;
	cs->raw_sector_size = 2352;
	cs->cooked_sector_size = 2352;
	cs->big_endian_audio = true;
	track = &cs->tracks[0];
	track->number = number;
	track->start = startframe;
	track->length = lengthframes;
	track->tcf = AUDIO;
	position = 12;
	while (position + 8 <= headerbytes) {
		chunksize = ReadBigEndian32(header + position + 4);
		if (memcmp(header + position, "COMM", 4) == 0 && position + 30 <= headerbytes
				&& memcmp(header + position + 26, "sowt", 4) == 0)
			cs->big_endian_audio = false;
		if (memcmp(header + position, "SSND", 4) == 0) {
			track->fileoffset = position + 16 + ReadBigEndian32(header + position + 8);
			return AttachPlayer(cs);
		}
		position += 8 + (int)((chunksize + 1) & ~(uint32)1);
	}
	close(imagefh);
	free(cs->binfile);
	free(cs);
	return NULL;
}

void close_bincue(void *fh)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		if (player == currently_playing) {
			CDStop_bincue(fh);
			assert(currently_playing == NULL);
		}

		players.remove(player);

#if defined(USE_SDL_AUDIO) || defined(USE_SFL)
		ClosePlayerStream(player);
#endif
		if (player->audiofh >= 0)
			close(player->audiofh);
		if (cs->binfh >= 0)
			close(cs->binfh);
		free(cs->binfile);
		free(cs);
		free(player);
	}
}

/*
 * File read (cooked)
 * Data are stored in raw sectors of which only COOKED_SECTOR_SIZE
 * bytes are valid -- the remaining include header bytes at the beginning
 * of each raw sector and RAW_SECTOR_SIZE - COOKED_SECTOR_SIZE - bytes
 * at the end for error correction
 *
 * The actual number of bytes used for header, raw, cooked, error depend
 * on mode specified in the cuesheet
 *
 * We assume that a read request can land in the middle of
 * sector.  We compute the byte address of that sector (sec)
 * and the offset of the first byte we want within that sector (secoff)
 *
 * Reading is performed one raw sector at a time, extracting as many
 * valid bytes as possible from that raw sector (available)
 */

static void EncodeCDParity(uint8 *sector, int majorcount, int minorcount, int majormult, int minorincrement, int offset)
{
	uint8 forward[256];
	uint8 backward[256];
	uint8 first;
	uint8 second;
	uint8 value;
	int index;
	int minor;
	int major;
	int doubled;
	int size;
	for (index = 0; index < 256; index++) {
		doubled = index << 1;
		if (index & 0x80)
			doubled ^= 0x11d;
		forward[index] = (uint8)doubled;
		backward[index ^ doubled] = (uint8)index;
	}
	size = majorcount * minorcount;
	for (major = 0; major < majorcount; major++) {
		index = (major >> 1) * majormult + (major & 1);
		first = 0;
		second = 0;
		for (minor = 0; minor < minorcount; minor++) {
			value = sector[12 + index];
			index += minorincrement;
			if (index >= size)
				index -= size;
			first ^= value;
			second ^= value;
			first = forward[first];
		}
		first = backward[forward[first] ^ second];
		sector[offset + major] = first;
		sector[offset + major + majorcount] = first ^ second;
	}
}

static void EncodeCDMode1(uint8 *sector, uint32 lba)
{
	uint32 checksum;
	uint32 address;
	uint32 value;
	int index;
	int bit;
	memset(sector, 0xff, 12);
	sector[0] = 0;
	sector[11] = 0;
	address = lba + 150;
	value = address / 4500;
	sector[12] = (uint8)((value / 10) * 16 + value % 10);
	value = address / 75 % 60;
	sector[13] = (uint8)((value / 10) * 16 + value % 10);
	value = address % 75;
	sector[14] = (uint8)((value / 10) * 16 + value % 10);
	sector[15] = 1;
	checksum = 0;
	for (index = 0; index < 2064; index++) {
		checksum ^= sector[index];
		for (bit = 0; bit < 8; bit++) {
			if (checksum & 1)
				checksum = (checksum >> 1) ^ 0xd8018001;
			else
				checksum >>= 1;
		}
	}
	for (index = 0; index < 4; index++)
		sector[2064 + index] = (uint8)(checksum >> (index * 8));
	memset(sector + 2068, 0, 8);
	EncodeCDParity(sector, 86, 24, 2, 86, 2076);
	EncodeCDParity(sector, 52, 43, 86, 88, 2248);
}

// Copies the parts of a raw data sector that READ CD's flags byte asks for
static int CopyCDSectorFields(const uint8 *sector, uint8 *output, int type, int useroffset, int userlength,
	int checklength, uint8 flags)
{
	int length = 0;
	int header;
	if (flags & 0x80) {
		memcpy(output, sector, 12);
		length += 12;
	}
	header = (flags >> 5) & 3;
	if (header == 1 || header == 3) {
		memcpy(output + length, sector + 12, 4);
		length += 4;
	}
	if ((header == 2 || header == 3) && type >= 4) {
		memcpy(output + length, sector + 16, 8);
		length += 8;
	}
	if (flags & 0x10) {
		memcpy(output + length, sector + useroffset, userlength);
		length += userlength;
	}
	if (flags & 0x08) {
		memcpy(output + length, sector + useroffset + userlength, checklength);
		length += checklength;
	}
	return length;
}

/* Answers READ CD for a disc that only stores the 2048 bytes of user data per sector (a host
   folder or a qcow2 disc): the rest of the Mode 1 sector is generated around it. */
int ReadCDSectorFromUserData(const uint8 *data, void *buffer, uint32 lba, uint8 expectedtype, uint8 flags)
{
	uint8 sector[2352];
	if (flags & 7 || (expectedtype != 0 && expectedtype != 2))
		return -1;
	if (flags == 0x10) {
		memcpy(buffer, data, 2048);
		return 2048;
	}
	memset(sector, 0, sizeof(sector));
	memcpy(sector + 16, data, 2048);
	EncodeCDMode1(sector, lba);
	return CopyCDSectorFields(sector, (uint8 *)buffer, 2, 16, 2048, 288, flags);
}

int ReadCDSectorBinCue(void *fh, void *buffer, uint32 lba, uint8 expectedtype, uint8 flags)
{
	CueSheet *sheet;
	Track *track;
	uint8 sector[2352];
	uint8 *output;
	loff_t offset;
	uint32 position;
	int trackindex;
	int type;
	int useroffset;
	int userlength;
	int checklength;
	int index;
	sheet = (CueSheet *)fh;
	output = (uint8 *)buffer;
	if (flags & 7 || expectedtype > 5)
		return -1;
	trackindex = PositionToTrack(sheet, lba);
	if (trackindex >= sheet->tcnt)
		return -1;
	track = &sheet->tracks[trackindex];
	position = lba - track->start;
	memset(sector, 0, sizeof(sector));
	if (position >= track->pregap) {
		offset = track->fileoffset + (loff_t)(position - track->pregap) * sheet->raw_sector_size;
		if (SysSeekDescriptor(sheet->binfh, offset, SEEK_SET) < 0)
			return -1;
		if (sheet->raw_sector_size == 2048) {
			if (read(sheet->binfh, sector + 16, 2048) != 2048)
				return -1;
		} else if (read(sheet->binfh, sector, 2352) != 2352) {
			return -1;
		}
	}
	if (track->tcf == AUDIO) {
		if (expectedtype != 0 && expectedtype != 1)
			return -1;
		if (!(flags & 0x10))
			return 0;
		memcpy(output, sector, 2352);
		if (sheet->big_endian_audio) {
			for (index = 0; index < 2352; index += 2) {
				output[index] = sector[index + 1];
				output[index + 1] = sector[index];
			}
		}
		return 2352;
	}
	if (sheet->raw_sector_size == 2048) {
		if (flags == 0x10 && (expectedtype == 0 || expectedtype == 2)) {
			memcpy(output, sector + 16, 2048);
			return 2048;
		}
		EncodeCDMode1(sector, lba);
	}
	if (sector[15] == 1) {
		type = 2;
		useroffset = 16;
		userlength = 2048;
		checklength = 288;
	} else if (sector[15] == 2) {
		type = 3;
		useroffset = 16;
		userlength = 2336;
		checklength = 0;
		if (memcmp(sector + 16, sector + 20, 4) == 0) {
			type = 4;
			useroffset = 24;
			userlength = 2048;
			checklength = 280;
			if (sector[18] & 0x20) {
				type = 5;
				userlength = 2324;
				checklength = 4;
			}
		}
	} else {
		return -1;
	}
	if (expectedtype != 0 && expectedtype != type)
		return -1;
	return CopyCDSectorFields(sector, output, type, useroffset, userlength, checklength, flags);
}

size_t read_bincue(void *fh, void *buffer, loff_t offset, size_t length)
{
	CueSheet *sheet;
	uint8 sector[2352];
	uint8 *output;
	size_t copied;
	size_t available;
	size_t position;
	int count;
	sheet = (CueSheet *)fh;
	if (sheet->raw_sector_size == 2048) {
		if (SysSeekDescriptor(sheet->binfh, offset, SEEK_SET) < 0)
			return 0;
		count = read(sheet->binfh, buffer, length);
		if (count < 0)
			return 0;
		return (size_t)count;
	}
	output = (uint8 *)buffer;
	copied = 0;
	position = (size_t)(offset % 2048);
	while (length > 0) {
		count = ReadCDSectorBinCue(fh, sector, (uint32)(offset / 2048), 0, 0x10);
		if (count != 2048)
			return copied;
		available = 2048 - position;
		if (available > length)
			available = length;
		memcpy(output + copied, sector + position, available);
		copied += available;
		offset += available;
		length -= available;
		position = 0;
	}
	return copied;
}

loff_t size_bincue(void *fh)
{
	if (fh) {
		return (loff_t)((CueSheet *)fh)->length * 2048;
	}
	return 0;
}

bool readtoc_bincue(void *fh, unsigned char *toc)
{
	CueSheet *cs = (CueSheet *) fh;
	if (cs) {

		MSF msf;
		unsigned char *p = toc + 2;
		*p++ = cs->tracks[0].number;
		*p++ = cs->tracks[cs->tcnt - 1].number;
		for (int i = 0; i < cs->tcnt; i++) {

			FramesToMSF(cs->tracks[i].start + 150, &msf);
			*p++ = 0;
			*p++ = 0x10 | cs->tracks[i].tcf;
			*p++ = cs->tracks[i].number;
			*p++ = 0;
			*p++ = 0;
			*p++ = msf.m;
			*p++ = msf.s;
			*p++ = msf.f;
		}
		FramesToMSF(cs->length + 150, &msf);
		if (msf.m > 255) {
			msf.m = 255;
			msf.s = 59;
			msf.f = 74;
		}
		*p++ = 0;
		*p++ = 0x14;
		*p++ = 0xAA;
		*p++ = 0;
		*p++ = 0;
		*p++ = msf.m;
		*p++ = msf.s;
		*p++ = msf.f;

		int tocsize = p - toc - 2;
		*toc++ = tocsize >> 8;
		*toc++ = tocsize & 0xff;
		return true;
	}
	return false;
}

bool GetPosition_bincue(void *fh, uint8 *pos)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		MSF abs, rel;
		int fpos = player->audioposition / cs->raw_sector_size + player->audiostart;
		int trackno = PositionToTrack(cs, fpos);

		if (!(player->audio_enabled))
			return false;

		FramesToMSF(fpos + 150, &abs);
		if (trackno < cs->tcnt) {
			// compute position relative to start of frame

			unsigned int position =  player->audioposition/cs->raw_sector_size +
				player->audiostart - player->cs->tracks[trackno].start;

			FramesToMSF(position, &rel);
		}
		else
			FramesToMSF(0, &rel);

		*pos++ = 0;
		*pos++ = player->audiostatus;
		*pos++ = 0;
		*pos++ = 12; // Sub-Q data length
		*pos++ = 0;
		if (trackno < cs->tcnt)
			*pos++ = 0x10 | cs->tracks[trackno].tcf;
		*pos++ = (trackno < cs->tcnt) ? cs->tracks[trackno].number : 0xAA;
		*pos++ = 1;  // track index
		*pos++ = 0;
		*pos++ = abs.m;
		*pos++ = abs.s;
		*pos++ = abs.f;
		*pos++ = 0;
		*pos++ = rel.m;
		*pos++ = rel.s;
		*pos++ = rel.f;
//		*pos++ = 0;
//		D(bug("CDROM position %02d:%02d:%02d track %02d\n", abs.m, abs.s, abs.f, trackno));
		return true;
	}
	else
		return false;
}

void CDPause_playing(CDPlayer* player) {
	if (currently_playing && currently_playing != player) {
		currently_playing->audiostatus = CDROM_AUDIO_PAUSED;
		currently_playing = NULL;
	}
}

bool CDPause_bincue(void *fh)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		// Pause another player if needed
		CDPause_playing(player);

		player->scanning = false;
		// doesn't matter if it was playing, just ensure it's now paused
		player->audiostatus = CDROM_AUDIO_PAUSED;
		currently_playing = NULL;
		return true;
	}
	return false;
}

bool CDStop_bincue(void *fh)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		// Pause another player if needed
		CDPause_playing(player);

#ifdef OSX_CORE_AUDIO
		player->soundoutput.stop();
#endif
		if (player->audiostatus != CDROM_AUDIO_INVALID)
			player->audiostatus = CDROM_AUDIO_NO_STATUS;

		currently_playing = NULL;
		return true;
	}
	return false;
}

bool CDResume_bincue(void *fh)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		// Pause another player if needed
		CDPause_playing(player);
		player->scanning = false;

		// doesn't matter if it was paused, just ensure this one plays now
		player->audiostatus = CDROM_AUDIO_PLAY;
		currently_playing = player;
		return true;
	}
	return false;
}

bool static PreparePlayOrScanAudio(CDPlayer *player) {
	if (player->audio_enabled) {
		player->audiostatus = CDROM_AUDIO_PLAY;
#ifdef OSX_CORE_AUDIO
		D(bug("starting os x sound\n"));
		player->soundoutput.setCallback(bincue_core_audio_callback);
		// should be from current track !
		player->soundoutput.start(16, 2, 44100);
#endif
		currently_playing = player;
		return true;
	} else {
		D(bug("play but player audio not enabled\n"));
		return false;
	}
}

bool CDPlay_bincue(void *fh, uint8 start_m, uint8 start_s, uint8 start_f,
				   uint8 end_m, uint8 end_s, uint8 end_f)
{
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);
	bool result = false;
	if (cs && player) {
		LOCK_PLAYER;

		// Pause another player if needed
		CDPause_playing(player);
		player->scanning = false;

		int track;
		MSF msf;

		player->audiostatus = CDROM_AUDIO_NO_STATUS;

		int cur_position_frames = (player->audioposition / cs->raw_sector_size) + player->audiostart;

		{
			MSF start_msf = { start_m, start_s, start_f };
			MSF end_msf = { end_m, end_s, end_f };
			player->audiostart = MSFToFrames(start_msf) - 150;
			player->audioend   = MSFToFrames(end_msf) - 150;
		}

		track = PositionToTrack(player->cs, player->audiostart);
		QD3D_AUDIO_LOG("CDPlay request=%02u:%02u:%02u-%02u:%02u:%02u startFrame=%u endFrame=%u trackIndex=%d",
		                start_m, start_s, start_f, end_m, end_s, end_f,
		                player->audiostart, player->audioend, track);

		int cur_track = PositionToTrack(player->cs, cur_position_frames);
		MSF cur_msf;
		FramesToMSF(cur_position_frames, &cur_msf);
		D(bug("Track position check: requested play start %d m %d s %d f == track %d, current pos %d m %d s %d f == track %d\n",
			start_m, start_s, start_f, track, cur_msf.m, cur_msf.s, cur_msf.f, cur_track));

		if (track < player->cs->tcnt) {
			player->audioposition = 0;

			// here we need to compute silence

			if (player->audiostart - player->cs->tracks[track].start >
				player->cs->tracks[track].pregap)
				player->silence = 0;
			else
				player->silence = (player->cs->tracks[track].pregap -
								   player->audiostart +
								   player->cs->tracks[track].start) * cs->raw_sector_size;

			player->fileoffset = player->cs->tracks[track].fileoffset;

			D(bug("file offset %d\n", (unsigned int) player->fileoffset));

			// fix up file offset if beyond the silence bytes

			if (!player->silence) // not at the beginning
				player->fileoffset += (player->audiostart -
									   player->cs->tracks[track].start -
									   player->cs->tracks[track].pregap) * cs->raw_sector_size;

			FramesToMSF(player->cs->tracks[track].start, &msf);
			D(bug("CDPlay_bincue track %02d start %02d:%02d:%02d silence %d",
				player->cs->tracks[track].number, msf.m, msf.s, msf.f,
				player->silence/cs->raw_sector_size));
			D(bug(" Stop %02u:%02u:%02u\n", end_m, end_s, end_f));
		} else {
			D(bug("CDPlay_bincue: play beyond last track !\n"));
			UNLOCK_PLAYER;
			return false;
		}

		if (cs->tracks[track].tcf != AUDIO) {
			D(bug("CDPlay_bincue: not playing data track %d!\n", track));
		} else if (PreparePlayOrScanAudio(player)) {
			result = true;
		}
		UNLOCK_PLAYER;
	}
	return result;
}

bool CDScan_bincue(void *fh, uint8 start_m, uint8 start_s, uint8 start_f, bool reverse) {
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		MSF goto_msf = { start_m, start_s, start_f };
		int goto_frame = MSFToFrames(goto_msf) - 150;

		int scan_starting_track = PositionToTrack(cs, goto_frame);
		if (scan_starting_track >= cs->tcnt ||
			cs->tracks[scan_starting_track].tcf != AUDIO) {
			D(bug(" scan starting from non-audio track\n"));
			return false;
		}

		/* Figure out the bounds of this audio region */
		int first_audio_track = scan_starting_track;
		int last_audio_track = scan_starting_track;

		for (int track = scan_starting_track - 1; track >= 0               && cs->tracks[track].tcf == AUDIO; track--)
			first_audio_track--;
		for (int track = scan_starting_track + 1; track < player->cs->tcnt && cs->tracks[track].tcf == AUDIO; track++)
			last_audio_track++;

		player->audiostart = cs->tracks[first_audio_track].start;
		player->fileoffset = cs->tracks[first_audio_track].fileoffset;
		player->audioend = cs->tracks[last_audio_track].start + cs->tracks[last_audio_track].length;

		player->silence = 0;

		player->audioposition = (goto_frame - player->audiostart) * player->cs->raw_sector_size;
		player->reverse = reverse;
		player->scanning = true;


		if (PreparePlayOrScanAudio(player)) {
			return true;
		}
	}
    return false;
}

void CDSetVol_bincue(void* fh, uint8 left, uint8 right) {
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {
		// Convert from classic Mac's 0-255 to 0-128;
		// calculate mono mix as well in place of panning
		player->volume_left = (left*128)/255;
		player->volume_right = (right*128)/255;
		player->volume_mono = (player->volume_left + player->volume_right)/2; // use avg
	}
}

void CDGetVol_bincue(void* fh, uint8* left, uint8* right) {
	CueSheet *cs = (CueSheet *) fh;
	CDPlayer *player = CSToPlayer(cs);

	if (cs && player) {		// Convert from 0-128 to 0-255 scale
		*left = (player->volume_left*255)/128;
		*right = (player->volume_right*255)/128;
	}
}

static uint8 *fill_buffer(int stream_len, CDPlayer* player)
{
	static uint8 *buf = 0;
	static int bufsize = 0;
	int offset = 0;

	if (bufsize < stream_len) {
		free(buf);
		buf = (uint8 *) malloc(stream_len);
		if (buf) {
			bufsize = stream_len;
		}
		else {
			D(bug("malloc failed \n"));
			return NULL;
		}
	}

	memset(buf, 0, stream_len);

	if (player->audiostatus == CDROM_AUDIO_PLAY) {
		int remaining_silence = player->silence - player->audioposition;

		int current_read_bytes_limit = -1;
		int full_read_bytes_limit = -1;
		int jump_bytes_after = 0;

		if (player->scanning) {
			/* In a scan we alternate playing frames and jumping frames */

			/* These values are from the "ATA Packet Interface for CD-ROMs"
			   SCAN command's "Request to the implementer" */
			int play_frames = 6;
			int jump_frames = player->reverse? -150 : 190;

			/* For testing, use some big values so you can tell what's going on: */
			/*
			int play_frames = 75*2;
			int jump_frames = player->reverse? -75*5 : 75*5;
			*/

			/* Let's call one block of frames to play and one gap in the direction we're seeking a cycle */
			int cycle_size_frames = std::abs(play_frames + jump_frames);

			full_read_bytes_limit = play_frames * player->cs->raw_sector_size;
			jump_bytes_after = jump_frames * player->cs->raw_sector_size;

			/* Let's make the cycles aligned to audiostart for convenience.
			   Handle where we are in the cycle */
			int cycle_size_bytes = cycle_size_frames * player->cs->raw_sector_size;
			int cycle_bytes_offset = player->audioposition % cycle_size_bytes;
			if (cycle_bytes_offset < full_read_bytes_limit) {
				// in a play block
				current_read_bytes_limit = full_read_bytes_limit - cycle_bytes_offset;
			} else {
				// currently in a gap, move to the start of the next play block
				int delta = - cycle_bytes_offset + full_read_bytes_limit + jump_bytes_after;
				if ((int)player->audioposition + delta < 0) {
					player->audiostatus = CDROM_AUDIO_COMPLETED;
					return buf;
				}
				player->audioposition += delta;
				current_read_bytes_limit = full_read_bytes_limit;
			}
		}

		int available;
		do {
			if (player->audiostart + player->audioposition/player->cs->raw_sector_size >= player->audioend) {
				player->audiostatus = CDROM_AUDIO_COMPLETED;
				return buf;
			}

			if (remaining_silence >= stream_len) {
				player->audioposition += stream_len;
				return buf;
			}

			if (remaining_silence > 0) {
				offset += remaining_silence;
				player->audioposition += remaining_silence;
			}

			available = ((player->audioend - player->audiostart) *
						player->cs->raw_sector_size) - player->audioposition;
			if (available > (stream_len - offset))
				available = stream_len - offset;

			bool hit_read_limit = false;
			if (current_read_bytes_limit != -1) {
				if (available >= current_read_bytes_limit) {
					available = current_read_bytes_limit;
					hit_read_limit = true;
				}
			}
			current_read_bytes_limit = full_read_bytes_limit;

			if (SysSeekDescriptor(player->audiofh,
					  player->fileoffset + player->audioposition - player->silence,
						  SEEK_SET) < 0)
				return NULL;

			if (available < 0) {
				player->audioposition += available; // correct end !;
				available = 0;
			}

			ssize_t ret = 0;
			if ((ret = read(player->audiofh, &buf[offset], available)) >= 0) {
				player->audioposition += ret;
				offset += ret;
				available -= ret;
			}

			if ((int)player->audioposition + jump_bytes_after < 0) {
				player->audiostatus = CDROM_AUDIO_COMPLETED;
				return buf;
			}
			if (hit_read_limit)
				player->audioposition += jump_bytes_after;
		} while (player->scanning && offset < stream_len);

		while (offset < stream_len) {
			buf[offset++] = 0;
			if (available-- > 0){
				player->audioposition++;
			}
		}
	}
	return buf;
}


#if defined(USE_SDL_AUDIO) || defined(USE_SFL)

bool HaveAudioToMix_bincue() {
	return currently_playing != NULL;
}

#if !defined(USE_SDL1) && !defined(USE_SFL)
void MixAudio_bincue(uint8 *stream, int dest_stream_len)
{
	if (!dest_stream_len) return;

	if (currently_playing) {
		LOCK_PLAYER;

		CDPlayer *player = currently_playing;

		OutputSettings & o = current_output_settings;

		/** How many bytes do we need in terms of source data (CD audio)? */
		int source_channels_sample = 44100 * 2 * 2;
#if SDL_VERSION_ATLEAST(3, 0, 0)
		int dest_format_bytes = SDL_AUDIO_BYTESIZE((SDL_AudioFormat) o.format);
#else
		int dest_format_bytes = o.format == AUDIO_U8 ? 1 : 2;
#endif
		int dest_channels_sample = o.freq * o.channels * dest_format_bytes;
		int src_stream_len = (int)((uint64) dest_stream_len * source_channels_sample / dest_channels_sample);

		if (player->audiostatus == CDROM_AUDIO_PLAY) {
			//D(bug("MixAudio cd playing, player=0x%p\n", player));
			uint8 *buf = fill_buffer(src_stream_len, player);
#if SDL_VERSION_ATLEAST(3, 0, 0)
			if (buf)
				SDL_PutAudioStreamData(player->stream, buf, src_stream_len);
			int avail = SDL_GetAudioStreamAvailable(player->stream);
			if (avail >= dest_stream_len) {
				//D(bug("have bytes avail %d stream len %d\n", avail, dest_stream_len));
				std::vector<uint8> converted((size_t)dest_stream_len);
				SDL_GetAudioStreamData(player->stream, vec_data(converted), dest_stream_len);
				float volume = (float)player->volume_mono/128;
				// Apply 60% volume while scanning (ff/reverse)
				if (player->scanning) volume *= 0.6f;
				SDL_MixAudio(stream, vec_data(converted), (SDL_AudioFormat) o.format, dest_stream_len, volume);
			}
#else
			if (buf)
				SDL_AudioStreamPut(player->stream, buf, src_stream_len);
			int avail = SDL_AudioStreamAvailable(player->stream);
			if (avail >= dest_stream_len) {
				//D(bug("have bytes avail %d stream len %d\n", avail, dest_stream_len));
				std::vector<uint8> converted((size_t)dest_stream_len);
				SDL_AudioStreamGet(player->stream, vec_data(converted), dest_stream_len);
				int volume = player->volume_mono;
				// Apply 60% volume while scanning (ff/reverse)
				if (player->scanning) volume = volume * 3 / 5;
				SDL_MixAudio(stream, vec_data(converted), dest_stream_len, volume);
			}
#endif
		}
		UNLOCK_PLAYER;
	}
}

static void OpenPlayerStream(CDPlayer * player) {
	if (player->audiofh < 0 || !have_current_output_settings) {
		player->stream = NULL;
		return;
	}
	OutputSettings & o = current_output_settings;

	// set player volume based on SDL volume
	player->volume_left = player->volume_right = player->volume_mono = o.default_cd_player_volume;
	// audio stream handles converting cd audio to destination output
	D(bug("Opening player stream\n"))
#if SDL_VERSION_ATLEAST(3, 0, 0)
	SDL_AudioSpec src = { player->cs->big_endian_audio? SDL_AUDIO_S16BE : SDL_AUDIO_S16LE, 2, 44100 };
	SDL_AudioSpec dst = { (SDL_AudioFormat)o.format, o.channels, o.freq };
	player->stream = SDL_CreateAudioStream(&src, &dst);
#else
	player->stream = SDL_NewAudioStream(player->cs->big_endian_audio? AUDIO_S16MSB : AUDIO_S16LSB, 2, 44100,
										o.format, o.channels, o.freq);
#endif
	if (player->stream == NULL) {
		D(bug("Failed to open CD player audio stream using SDL!\n"));
	}
	else {
		player->audio_enabled = true;
	}
}

static void ClosePlayerStream(CDPlayer * player)
{
#if !SDL_VERSION_ATLEAST(3, 0, 0)
#define SDL_DestroyAudioStream	SDL_FreeAudioStream
#endif
	if (player->stream) // if audiostream has been opened, free it as well
		SDL_DestroyAudioStream(player->stream);
	player->stream = NULL;
}
#else /* SDL1 ----------------------------------------------- */
#define BINCUE_SOURCE_RATE 44100
#define BINCUE_MIX_FRAMES 1024
#define BINCUE_MAX_STEP 4
#if defined(USE_SFL)
#define BINCUE_AUDIO_U8 BINCUE_SFL_AUDIO_U8
#define BINCUE_AUDIO_S16MSB BINCUE_SFL_AUDIO_S16MSB

static void MixCDAudio(uint8 *destination, const uint8 *source, int bytes, int volume, int format)
{
	int index;
	int mixed;
	if (format == BINCUE_AUDIO_U8) {
		for (index = 0; index < bytes; index++) {
			mixed = destination[index] + (((int)source[index] - 128) * volume >> 7);
			if (mixed < 0)
				mixed = 0;
			if (mixed > 255)
				mixed = 255;
			destination[index] = (uint8)mixed;
		}
		return;
	}
	for (index = 0; index + 1 < bytes; index += 2) {
		mixed = (int16)((destination[index] << 8) | destination[index + 1])
			+ ((int16)((source[index] << 8) | source[index + 1]) * volume >> 7);
		if (mixed < -32768)
			mixed = -32768;
		if (mixed > 32767)
			mixed = 32767;
		destination[index] = (uint8)(mixed >> 8);
		destination[index + 1] = (uint8)mixed;
	}
}
#else
#define BINCUE_AUDIO_U8 AUDIO_U8
#define BINCUE_AUDIO_S16MSB AUDIO_S16MSB
#endif

static inline uint8 *WriteCDSample(uint8 *destination, int sample, int format)
{
	if (format == BINCUE_AUDIO_U8) {
		*destination = (uint8)((sample >> 8) + 128);
		return destination + 1;
	}
	if (format == BINCUE_AUDIO_S16MSB) {
		destination[0] = (uint8)(sample >> 8);
		destination[1] = (uint8)sample;
		return destination + 2;
	}
	destination[0] = (uint8)sample;
	destination[1] = (uint8)(sample >> 8);
	return destination + 2;
}

static void ResampleCDAudio(CDPlayer *player, const uint8 *source, int sourceframes,
	uint8 *destination, int destinationframes, uint32 step, const OutputSettings &output)
{
	int16 frames[(BINCUE_MIX_FRAMES * BINCUE_MAX_STEP + 2) * 2];
	uint32 position = player->resampleposition;
	const int samplecount = sourceframes * 2;

	frames[0] = player->previousframe[0];
	frames[1] = player->previousframe[1];
	if (player->cs->big_endian_audio) {
		for (int index = 0; index < samplecount; index++)
			frames[index + 2] = (int16)((source[index * 2] << 8) | source[index * 2 + 1]);
	} else {
		for (int index = 0; index < samplecount; index++)
			frames[index + 2] = (int16)((source[index * 2 + 1] << 8) | source[index * 2]);
	}
	for (int index = 0; index < destinationframes; index++) {
		const int16 *first = frames + (position >> 16) * 2;
		const int weight = (int)((position & 0xffff) >> 1);
		const int left = first[0] + (((first[2] - first[0]) * weight) >> 15);
		const int right = first[1] + (((first[3] - first[1]) * weight) >> 15);
		position += step;
		if (output.channels == 1)
			destination = WriteCDSample(destination, (left + right) >> 1, output.format);
		else {
			destination = WriteCDSample(destination, left, output.format);
			destination = WriteCDSample(destination, right, output.format);
		}
	}
	player->previousframe[0] = frames[samplecount];
	player->previousframe[1] = frames[samplecount + 1];
	player->resampleposition = position - ((uint32)sourceframes << 16);
}

void MixAudio_bincue(uint8 *stream, int dest_stream_len)
{
	uint8 mixbuffer[BINCUE_MIX_FRAMES * 4];
	CDPlayer *player;
	int framebytes;
	int remaining;
	int volume;
	uint32 step;

	if (currently_playing == NULL)
		return;
	LOCK_PLAYER;
	player = currently_playing;
	const OutputSettings &output = current_output_settings;
	framebytes = output.channels;
	if (output.format != BINCUE_AUDIO_U8)
		framebytes *= 2;
	step = (uint32)(((uint64)BINCUE_SOURCE_RATE << 16) / output.freq);
	volume = player->volume_mono;
	if (player->scanning)
		volume = volume * 3 / 5;
	remaining = dest_stream_len / framebytes;
	while (player->audiostatus == CDROM_AUDIO_PLAY && remaining > 0) {
		int frames = remaining;
		int sourceframes;
		uint8 *source;
		if (frames > BINCUE_MIX_FRAMES)
			frames = BINCUE_MIX_FRAMES;
		sourceframes = (int)((player->resampleposition + (uint32)frames * step) >> 16);
		source = fill_buffer(sourceframes * 4, player);
		if (source == NULL)
			break;
		ResampleCDAudio(player, source, sourceframes, mixbuffer, frames, step, output);
#if defined(USE_SFL)
		MixCDAudio(stream, mixbuffer, frames * framebytes, volume, output.format);
#else
		SDL_MixAudio(stream, mixbuffer, frames * framebytes, volume);
#endif
		stream += frames * framebytes;
		remaining -= frames;
	}
	UNLOCK_PLAYER;
}

static void OpenPlayerStream(CDPlayer * player)
{
	player->resampleposition = 0;
	player->previousframe[0] = 0;
	player->previousframe[1] = 0;
	if (player->audiofh < 0 || !have_current_output_settings)
		return;
	player->volume_left = player->volume_right = player->volume_mono = current_output_settings.default_cd_player_volume;
	player->audio_enabled = true;
}

static void ClosePlayerStream(CDPlayer * player)
{
}
#endif /* End SDL1 */

void OpenAudio_bincue(int freq, int format, int channels, uint8 silence, int volume)
{
	// save output audio params
	current_output_settings.freq = freq;
	current_output_settings.format = format;
	current_output_settings.channels = channels;
	current_output_settings.default_cd_player_volume = volume;
	have_current_output_settings = true;
#if defined(USE_SDL3)
	D(bug("OpenAudio_bincue freq %d format %s channels %d volume %d\n",
		current_output_settings.freq, SDL_GetAudioFormatName((SDL_AudioFormat)current_output_settings.format),
		current_output_settings.channels, current_output_settings.default_cd_player_volume));
#else
	D(bug("OpenAudio_bincue freq %d format %d channels %d volume %d\n",
		current_output_settings.freq, current_output_settings.format,
		current_output_settings.channels, current_output_settings.default_cd_player_volume));
#endif
	// init players for these settings
	for (std::list<CDPlayer*>::iterator it = players.begin(); it != players.end(); ++it)
	{
		CDPlayer *player = *it;
		OpenPlayerStream(player);
	}
}

void CloseAudio_bincue() {
	have_current_output_settings = false;
	for (std::list<CDPlayer*>::iterator it = players.begin(); it != players.end(); ++it)
	{
		CDPlayer *player = *it;
		ClosePlayerStream(player);
	}
}
#endif

#ifdef OSX_CORE_AUDIO
static int bincue_core_audio_callback(void)
{
	for (std::list<CDPlayer*>::iterator it = players.begin(); it != players.end(); ++it)
	{
		CDPlayer *player = *it;

		int frames = player->soundoutput.bufferSizeFrames();
		uint8 *buf = fill_buffer(frames*4);

		//  D(bug("Audio request %d\n", stream_len));

		player->soundoutput.sendAudioBuffer((void *) buf, (buf ? frames : 0));

		return 1;
	}
}
#endif
