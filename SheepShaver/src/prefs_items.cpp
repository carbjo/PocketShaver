/*
 *  prefs_items.cpp - Common preferences items
 *
 *  SheepShaver (C) 1997-2008 Christian Bauer and Marc Hellwig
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

#include "sysdeps.h"

#include "sys.h"
#include "prefs.h"

#ifdef __APPLE__
#include "TargetConditionals.h"
#endif

// Common preferences items (those which exist on all platforms)
prefs_desc common_prefs_items[] = {
	{"disk", TYPE_STRING, true,         "device/file name of Mac volume"},
	{"floppy", TYPE_STRING, true,       "device/file name of Mac floppy drive"},
	{"cdrom", TYPE_STRING, true,        "device/file names of Mac CD-ROM drive"},
	{"extfs", TYPE_STRING, false,       "root path of ExtFS"},
	{"foldercdname", TYPE_STRING, false, "volume name of folders mounted as CDs (default: folder name)"},
	{"printpath", TYPE_STRING, false,   "directory for printed PDF files"},
	{"scsi0", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 0"},
	{"scsi1", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 1"},
	{"scsi2", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 2"},
	{"scsi3", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 3"},
	{"scsi4", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 4"},
	{"scsi5", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 5"},
	{"scsi6", TYPE_STRING, false,       "SCSI target for Mac SCSI ID 6"},
	{"screen", TYPE_STRING, false,      "video mode"},
	{"windowmodes", TYPE_INT32, false,  "bitmap of allowed window video modes"},
	{"screenmodes", TYPE_INT32, false,  "bitmap of allowed fullscreen video modes"},
	{"seriala", TYPE_STRING, false,     "device name of Mac serial port A, or midi to play through the synthesiser"},
	{"serialb", TYPE_STRING, false,     "device name of Mac serial port B, or midi to play through the synthesiser"},
	{"debugserial", TYPE_INT32, false,  "serial port logging level, 0 for none"},
	{"rom", TYPE_STRING, false,         "path of ROM file"},
	{"bootdrive", TYPE_INT32, false,    "boot drive number"},
	{"bootdriver", TYPE_INT32, false,   "boot driver number"},
	{"ramsize", TYPE_INT32, false,      "size of Mac RAM in bytes"},
	{"osxboot", TYPE_STRING, false,      "Mac OS X boot device, cdrom or disk"},
	{"osxbootargs", TYPE_STRING, false,  "Mac OS X kernel boot arguments"},
	{"osxseconds", TYPE_INT32, false,   "stop the Mac OS X guest after this many seconds"},
	{"osxjit", TYPE_BOOLEAN, false,     "enable the Mac OS X native JIT compiler"},
	{"osxquartz", TYPE_BOOLEAN, false, "accelerate supported Quartz OpenGL contexts"},
#if defined(OSXG5) && OSXG5
	{"osxcpu970", TYPE_BOOLEAN, false,  "run the Mac OS X guest on a PowerPC 970 (G5) CPU"},
	{"osxmodel", TYPE_STRING, false,    "Mac OS X guest device-tree model name"},
#elif defined(OSXSMP) && OSXSMP
	{"osxmodel", TYPE_STRING, false,    "Mac OS X guest device-tree model name"},
#endif
#if (defined(OSXSMP) && OSXSMP) || (defined(CLASSICSMP) && CLASSICSMP)
	{"osxcpus", TYPE_INT32, false,      "number of guest CPUs, each on its own host thread"},
#endif
#if defined(OSXSMP) && OSXSMP
	{"osxsmpinline", TYPE_BOOLEAN, false, "run every Mac OS X guest CPU on the main thread"},
#endif
	{"osxtracestart", TYPE_STRING, false, "kernel symbol that starts instruction tracing"},
	{"osxtracestop", TYPE_STRING, false, "kernel symbol that stops instruction tracing"},
	{"osxlogcalls", TYPE_STRING, false, "kernel symbols whose calls are logged"},
	{"osxdump", TYPE_STRING, false,     "file that receives Mac OS X guest RAM on exit"},
	{"osxlogkext", TYPE_STRING, false,  "kext bundle:symbol+offset locations whose execution is logged"},
	{"osxpatch", TYPE_STRING, true,     "disk image byte patch, [cdrom:]hexoffset:hexbytes, applied to guest reads"},
	{"osxlogxml", TYPE_STRING, false,   "kernel address of the IOKit property copyout helper to log"},
	{"osxbacktracekey", TYPE_STRING, false, "syscall key whose user backtraces are logged"},
	{"osxcputest", TYPE_INT32, false,   "run the Mac OS X CPU lockstep test for this many instructions"},
	{"osxinputscript", TYPE_STRING, false, "file of timed Mac OS X guest input and capture commands"},
	{"osxdeterministic", TYPE_INT32, false, "derive the Mac OS X guest clock from instructions divided by this value and log slice states"},
	{"frameskip", TYPE_INT32, false,    "number of frames to skip in refreshed video modes"},
	{"gfxaccel", TYPE_BOOLEAN, false,   "turn on QuickDraw acceleration"},
	{"nocdrom", TYPE_BOOLEAN, false,    "don't install CD-ROM driver"},
	{"nojoystick", TYPE_BOOLEAN, false, "don't install Joy Manager driver"},
	{"nonet", TYPE_BOOLEAN, false,      "don't use Ethernet"},
	{"nosound", TYPE_BOOLEAN, false,    "don't enable sound output"},
	{"mic", TYPE_BOOLEAN, false,        "record from the host microphone"},
	{"nogui", TYPE_BOOLEAN, false,      "disable GUI"},
	{"noclipconversion", TYPE_BOOLEAN, false, "don't convert clipboard contents"},
	{"ignoresegv", TYPE_BOOLEAN, false, "ignore illegal memory accesses"},
	{"ignoreillegal", TYPE_BOOLEAN, false, "ignore illegal instructions"},
	{"ppcexceptions", TYPE_BOOLEAN, false, "deliver taken PPC traps to the MacOS exception handler chain"},
	{"jit", TYPE_BOOLEAN, false,        "enable JIT compiler"},
	{"benchswitch", TYPE_BOOLEAN, false, "allow SheepBench to switch the JIT off and on while running"},
	{"jit68k", TYPE_BOOLEAN, false,     "enable 68k DR emulator"},
	{"keyboardtype", TYPE_INT32, false, "hardware keyboard type"},
	{"hardcursor", TYPE_BOOLEAN, false, "hardware mouse cursor"},
	{"hotkey", TYPE_INT32, false,       "hotkey modifier"},
	{"scale_nearest",TYPE_BOOLEAN,false,"nearest neighbor scaling"},
	{"scale_integer",TYPE_BOOLEAN,false,"integer scaling"},
	{"cpuclock", TYPE_INT32, 0,			"CPU clock [MHz] of system info"},
	{"yearofs", TYPE_INT32, 0,			"year offset"},
	{"dayofs", TYPE_INT32, 0,			"day offset"},
	{"mag_rate", TYPE_STRING, 0,			"rate of magnification"},
	{"gammaramp", TYPE_STRING, false,	"gamma ramp (on, off or fullscreen)"},
	{"nqdaccel", TYPE_BOOLEAN, false,	"enable NQD Metal compute acceleration"},
	{"raveaccel", TYPE_BOOLEAN, false,	"enable RAVE 3D acceleration"},
	{"glaccel", TYPE_BOOLEAN, false,	"enable OpenGL acceleration"},
	{"dspaccel", TYPE_BOOLEAN, true,	"enable DrawSprocket (DSp) acceleration"},
	{"glideaccel", TYPE_BOOLEAN, false,	"enable 3dfx Glide 2/3 acceleration"},
	{"swap_opt_cmd", TYPE_BOOLEAN, false,	"swap option and command key"},
	{"host_domain", TYPE_STRING, true,	"handle DNS requests for this domain on the host (slirp only)"},
	{"redir", TYPE_STRING, true,		"port forwarding for slirp"},
	{"title", TYPE_STRING, false,	"window title"},
	{"sound_buffer", TYPE_INT32, false,	"sound buffer length"},
	{"name_encoding", TYPE_INT32, false,	"file name encoding"},
	{"init_grab", TYPE_BOOLEAN, false,	"initially grabbing mouse"},
#if TARGET_OS_IPHONE
	// SavePrefs() serializes only the descriptor tables, so without this entry
	// the pref would never persist.
	{"catalystfullscreen", TYPE_BOOLEAN, false,	"Mac Catalyst: launch emulation full screen"},
	{"skiposxstartup", TYPE_BOOLEAN, false,	"Mac Catalyst: skip the startup preferences screen"},
#endif
	{NULL, TYPE_END, false, NULL} // End of list
};

/*
 *  Set default values for preferences items
 */

void AddPrefsDefaults(void)
{
#ifndef PREFS_EDITOR
	SysAddSerialPrefs();
#endif
	PrefsAddInt32("bootdriver", 0);
	PrefsAddInt32("bootdrive", 0);
#if TARGET_OS_IPHONE
	PrefsReplaceInt32("ramsize", 256);
	PrefsReplaceInt32("frameskip", 1);
	// 466 MHz (G3 class). Saved "cpuclock 0" is migrated once in LoadPrefs().
	PrefsAddInt32("cpuclock", 466);
	// Mac Catalyst Windowed/Full Screen choice for the emulation window.
	// Only read on Catalyst.
	PrefsAddBool("catalystfullscreen", true);
	PrefsAddBool("skiposxstartup", false);
#else
	PrefsAddInt32("ramsize", 16 * 1024 * 1024);
	PrefsAddInt32("frameskip", 8);
#endif
	PrefsAddBool("gfxaccel", true);
	PrefsAddBool("osxjit", true);
	PrefsAddBool("osxquartz", true);
	PrefsAddBool("nqdaccel",true);
	PrefsAddBool("raveaccel",true);
	PrefsAddBool("glaccel",true);
	PrefsAddBool("dspaccel",true);
	PrefsAddBool("glideaccel",true);
	PrefsAddBool("nocdrom", false);
	PrefsAddBool("nojoystick", false);
	PrefsAddBool("nonet", false);
	PrefsAddBool("nosound", false);
	PrefsAddBool("mic", false);
	PrefsAddBool("nogui", false);
	PrefsAddBool("noclipconversion", false);
	PrefsAddBool("ignoresegv", true);
	PrefsAddBool("ignoreillegal", false);
	PrefsAddBool("ppcexceptions", true);

#if USE_JIT && !defined(__aarch64__)
	// JIT compiler specific options
	PrefsAddBool("jit", true);
#else
	PrefsAddBool("jit", false);
#endif
	PrefsAddBool("jit68k", false);

	PrefsAddInt32("keyboardtype", 5);

#ifdef __APPLE__
	PrefsAddBool("swap_opt_cmd", false);
#else
	PrefsAddBool("swap_opt_cmd", true);
#endif
}
