/*
 *  osxglprofile.h - opt-in timing counters for the Mac OS X guest OpenGL bridge
 *
 *  Enable at runtime with the environment variable OSXGLPROFILE=1. Once a
 *  second the main loop prints one block of "GLPROF" lines to stderr (and to
 *  the machine log when one is open) showing where host time went: GL trap
 *  handling, GPU readbacks, window composition, presents and texture uploads.
 *  With the variable unset every hook is a single predictable branch.
 */
#ifndef OSXGLPROFILE_H
#define OSXGLPROFILE_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#ifdef __APPLE__
#include <time.h>
#include <mach/mach_time.h>
#else
#include <chrono>
#endif

enum {
	OSXGLPROFTRAP,          /* one quartz trap handled by the bridge (outer level) */
	OSXGLPROFIDLEGEOMETRY,  /* idle-geometry check on every user-mode syscall */
	OSXGLPROFGEOMETRYCHAIN, /* window geometry chain started (guest CGS calls) */
	OSXGLPROFENGINECALL,    /* GL entry dispatched into the host engine */
	OSXGLPROFFASTCALL,      /* immediate-mode vertex/color/normal/texcoord fast path */
	OSXGLPROFCOPYIN,        /* guest -> host byte copy (texture/pixel uploads), bytes */
	OSXGLPROFDRAWATTRIBUTES,/* vertex-program attribute draws, bytes = vertices */
	OSXGLPROFFLUSH,         /* host glFlush for a GL context */
	OSXGLPROFREADPIXELS,    /* synchronous GPU readback, bytes = pixels * 4 */
	OSXGLPROFADOPT,         /* full-screen frame adopted by the compositor (no readback) */
	OSXGLPROFPUBLISH,       /* full-screen readback + flip into guest VRAM */
	OSXGLPROFWINDOWCAPTURE, /* windowed context readback for host composition */
	OSXGLPROFOFFSCREEN,     /* offscreen context readback + store into guest memory */
	OSXGLPROFAPPFLUSH,      /* app-level buffer flush (CGLFlushDrawable / glFlush / glFinish) */
	OSXGLPROFPRESENTFRAME,  /* whole host present step in the main loop */
	OSXGLPROFCOMPOSE,       /* CPU composition of windowed GL pixels over VRAM */
	OSXGLPROFPRESENTGPU,    /* compositor present call */
	OSXGLPROFPRESENTSKIP,   /* present skipped, frame identical to the last one */
	OSXGLPROFGPUENCODE,     /* SDL-GPU: queued draws encoded into the command buffer, bytes = draws */
	OSXGLPROFGPUPASS,       /* SDL-GPU: render passes begun while encoding queued draws */
	OSXGLPROFGPUSUBMIT,     /* SDL-GPU: command buffers submitted */
	OSXGLPROFGPUWAIT,       /* SDL-GPU: CPU blocked in SDL_WaitForGPUIdle (glFinish, buffer throttle) */
	OSXGLPROFGPUACQUIRE,    /* SDL-GPU: CPU blocked acquiring the swapchain texture */
	OSXGLPROFIDLESLEEP,     /* run loop asleep because the guest CPU is halted (idle) */
	OSXGLPROFCOUNT
};

#define OSXGLPROFSLOTS 1024

typedef struct OsxGlProfStat {
	uint64_t count;
	uint64_t ns;
	uint64_t max;
	uint64_t bytes;
} OsxGlProfStat;

typedef struct OsxGlProfState {
	int enabled;
	uint64_t windowstart;
	uint64_t guestinstructions;
	OsxGlProfStat stats[OSXGLPROFCOUNT];
	uint64_t slotcount[OSXGLPROFSLOTS];
	uint64_t slotns[OSXGLPROFSLOTS];
} OsxGlProfState;

static inline uint64_t OsxGlProfNow(void)
{
#if defined(__APPLE__) && defined(__aarch64__)
	/* Read the generic timer directly: the hooks run around every GL trap (about
	 * 2M reads a second), where clock_gettime_nsec_np cost ~6% of the emulator
	 * thread on a Mac and ~10% on an iPhone. Only differences are used, so the
	 * counter's offset from mach_absolute_time does not matter.
	 * The counter's own frequency comes from cntfrq_el0: mach_timebase_info
	 * describes mach_absolute_time, not this register, and the two differ on
	 * newer iPhones (24 MHz timebase, ~1 GHz counter), which made every
	 * GLPROF duration ~41.7x too long there. */
	static uint64_t frequency = 0;
	uint64_t ticks;
	if (!frequency) {
		__asm__ volatile("mrs %0, cntfrq_el0" : "=r"(frequency));
		if (!frequency)
			frequency = 24000000;
	}
	__asm__ volatile("mrs %0, cntvct_el0" : "=r"(ticks));
	return (ticks / frequency) * 1000000000ull + (ticks % frequency) * 1000000000ull / frequency;
#elif defined(__APPLE__)
	return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#else
	return (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();
#endif
}

inline OsxGlProfState *OsxGlProf(void)
{
	static OsxGlProfState *state = NULL;
	static int checked = 0;
	const char *value;
	if (!checked) {
		checked = 1;
		value = getenv("OSXGLPROFILE");
		if (value && *value && strcmp(value, "0") != 0) {
			state = (OsxGlProfState *)calloc(1, sizeof(OsxGlProfState));
			if (state) {
				state->enabled = 1;
				state->windowstart = OsxGlProfNow();
			}
		}
	}
	return state;
}

static inline uint64_t OsxGlProfStart(void)
{
	if (!OsxGlProf())
		return 0;
	return OsxGlProfNow();
}

static inline void OsxGlProfEnd(int which, uint64_t start, uint64_t bytes)
{
	OsxGlProfState *state;
	OsxGlProfStat *stat;
	uint64_t elapsed;
	state = OsxGlProf();
	if (!state)
		return;
	stat = &state->stats[which];
	elapsed = 0;
	if (start)
		elapsed = OsxGlProfNow() - start;
	stat->count++;
	stat->ns += elapsed;
	stat->bytes += bytes;
	if (elapsed > stat->max)
		stat->max = elapsed;
}

static inline void OsxGlProfSlot(uint32_t slot, uint64_t start)
{
	OsxGlProfState *state;
	state = OsxGlProf();
	if (!state || slot >= OSXGLPROFSLOTS)
		return;
	state->slotcount[slot]++;
	if (start)
		state->slotns[slot] += OsxGlProfNow() - start;
}

static inline double OsxGlProfMs(uint64_t ns)
{
	return (double)ns / 1000000.0;
}

static inline void OsxGlProfLine(FILE *file, const char *name, const OsxGlProfStat *stat, int countbytes)
{
	if (!stat->count)
		return;
	fprintf(file, "GLPROF   %-16s n %7llu  total %8.2f ms  avg %7.3f ms  max %7.3f ms", name,
		(unsigned long long)stat->count, OsxGlProfMs(stat->ns), OsxGlProfMs(stat->ns) / (double)stat->count, OsxGlProfMs(stat->max));
	if (stat->bytes && countbytes)
		fprintf(file, "  items %llu", (unsigned long long)stat->bytes);
	else if (stat->bytes)
		fprintf(file, "  bytes %.2f MB", (double)stat->bytes / (1024.0 * 1024.0));
	fprintf(file, "\n");
}

static inline void OsxGlProfWrite(FILE *file, OsxGlProfState *state, uint64_t elapsed, uint64_t instructions)
{
	static const char *const names[OSXGLPROFCOUNT] = {
		"trap", "idlegeometry", "geometrychain", "enginecall", "fastcall", "copyin", "drawattributes",
		"flush", "readpixels", "adopt", "publish", "windowcapture", "offscreen", "appflush",
		"presentframe", "compose", "presentgpu", "presentskip",
		"gpuencode", "gpupass", "gpusubmit", "gpuwait", "gpuacquire", "idlesleep"
	};
	uint32_t top[12];
	uint32_t count;
	uint32_t slot;
	uint32_t index;
	uint32_t place;
	uint64_t accounted;
	accounted = state->stats[OSXGLPROFTRAP].ns + state->stats[OSXGLPROFIDLEGEOMETRY].ns + state->stats[OSXGLPROFPRESENTFRAME].ns;
	fprintf(file, "GLPROF window %.0f ms  guest MIPS %.1f  host-side GL/present %.1f ms (%.0f%%)  app flushes %llu\n",
		OsxGlProfMs(elapsed), elapsed ? (double)instructions * 1000.0 / (double)elapsed : 0.0,
		OsxGlProfMs(accounted), elapsed ? 100.0 * (double)accounted / (double)elapsed : 0.0,
		(unsigned long long)state->stats[OSXGLPROFAPPFLUSH].count);
	for (index = 0; index < OSXGLPROFCOUNT; index++)
		OsxGlProfLine(file, names[index], &state->stats[index], index == OSXGLPROFDRAWATTRIBUTES || index == OSXGLPROFGPUENCODE);
	count = 0;
	for (slot = 0; slot < OSXGLPROFSLOTS; slot++) {
		if (!state->slotcount[slot])
			continue;
		for (place = 0; place < count; place++)
			if (state->slotns[slot] > state->slotns[top[place]])
				break;
		if (place >= 12)
			continue;
		if (count < 12)
			count++;
		memmove(&top[place + 1], &top[place], (count - 1 - place) * sizeof(top[0]));
		top[place] = slot;
	}
	if (count) {
		fprintf(file, "GLPROF   top slots (slot:calls/ms):");
		for (index = 0; index < count; index++)
			fprintf(file, " %u:%llu/%.2f", top[index], (unsigned long long)state->slotcount[top[index]], OsxGlProfMs(state->slotns[top[index]]));
		fprintf(file, "\n");
	}
}

/* Called from the main loop; prints and resets roughly once per second. */
/* Optional path of a small file rewritten with only the latest window, so
 * current numbers stay readable however large osxguest.log grows (on iOS,
 * devicectl copies at most the first 10 MB of a file). Set by the caller. */
inline const char *&OsxGlProfLatestPath(void)
{
	static const char *path = NULL;
	return path;
}

static inline void OsxGlProfReport(FILE *log, uint64_t instructions, const char *extra = NULL)
{
	FILE *latest;
	OsxGlProfState *state;
	uint64_t now;
	uint64_t elapsed;
	state = OsxGlProf();
	if (!state)
		return;
	now = OsxGlProfNow();
	elapsed = now - state->windowstart;
	if (elapsed < 1000000000ull)
		return;
	if (state->guestinstructions > instructions)
		state->guestinstructions = instructions;
	OsxGlProfWrite(stderr, state, elapsed, instructions - state->guestinstructions);
	if (log)
		OsxGlProfWrite(log, state, elapsed, instructions - state->guestinstructions);
	if (extra) {
		fprintf(stderr, "GLPROF   %s\n", extra);
		if (log)
			fprintf(log, "GLPROF   %s\n", extra);
	}
	if (OsxGlProfLatestPath()) {
		latest = fopen(OsxGlProfLatestPath(), "w");
		if (latest) {
			OsxGlProfWrite(latest, state, elapsed, instructions - state->guestinstructions);
			if (extra)
				fprintf(latest, "GLPROF   %s\n", extra);
			fclose(latest);
		}
	}
	memset(state->stats, 0, sizeof(state->stats));
	memset(state->slotcount, 0, sizeof(state->slotcount));
	memset(state->slotns, 0, sizeof(state->slotns));
	state->windowstart = now;
	state->guestinstructions = instructions;
}

#endif
