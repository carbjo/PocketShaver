/*
 *  audio_sdl.cpp - Audio support, SDL implementation
 *
 *  Basilisk II (C) 1997-2008 Christian Bauer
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

#include "my_sdl.h"
#if !SDL_VERSION_ATLEAST(3, 0, 0)

#include "cpu_emulation.h"
#include "main.h"
#include "prefs.h"
#include "user_strings.h"
#include "audio.h"
#include "audio_defs.h"
#include "MiscellaneousSettingsObjCCppHeader.h"
#include "utils_ios.h"

#define DEBUG 0
#include "debug.h"

#if defined(BINCUE)
#include "bincue.h"
#endif


#define MAC_MAX_VOLUME 0x0100

// The currently selected audio parameters (indices in audio_sample_rates[] etc. vectors)
static int audio_sample_rate_index = 0;
static int audio_sample_size_index = 0;
static int audio_channel_count_index = 0;

// Global variables
static SDL_sem *audio_irq_done_sem = NULL;			// Signal from interrupt to streaming thread: data block read
static uint8 silence_byte;							// Byte value to use to fill sound buffers with silence
static uint8 *audio_mix_buf = NULL;
static int main_volume = MAC_MAX_VOLUME;
static int speaker_volume = MAC_MAX_VOLUME;
static bool main_mute = false;
static bool speaker_mute = false;

// Host output state. When host output is off, the guest still gets a working
// sound device: a "silent sink" thread clocks the stream at the real sample
// rate and discards the data, so iOS never activates an audio session and
// other apps' audio is left alone.
static bool host_output_wanted = true;				// User setting "Audio enabled"
static bool mute_in_silent_mode = false;			// User setting "Mute in silent mode"
static bool host_device_open = false;				// SDL device open (vs. silent sink running)
static SDL_Thread *silent_sink_thread = NULL;
static SDL_atomic_t silent_sink_quit;
static int audio_block_bytes = 0;

// Prototypes
static void stream_func(void *arg, uint8 *stream, int stream_len);
static int get_audio_volume();
static void close_backend(void);


/*
 *  Initialization
 */

// Set AudioStatus to reflect current audio stream format
static void set_audio_status_format(void)
{
	AudioStatus.sample_rate = audio_sample_rates[audio_sample_rate_index];
	AudioStatus.sample_size = audio_sample_sizes[audio_sample_size_index];
	AudioStatus.channels = audio_channel_counts[audio_channel_count_index];
}

// Fill in the formats we offer the guest (once)
static void init_audio_formats(void)
{
	// SDL supports a variety of twisted little audio formats, all different
	if (audio_sample_sizes.empty()) {
		audio_sample_rates.push_back(11025 << 16);
		audio_sample_rates.push_back(22050 << 16);
		audio_sample_rates.push_back(44100 << 16);
		audio_sample_sizes.push_back(8);
		audio_sample_sizes.push_back(16);
		audio_channel_counts.push_back(1);
		audio_channel_counts.push_back(2);

		// Default to highest supported values
		audio_sample_rate_index = audio_sample_rates.size() - 1;
		audio_sample_size_index = audio_sample_sizes.size() - 1;
		audio_channel_count_index = audio_channel_counts.size() - 1;
	}
}

// Open the real SDL output device
static bool open_host_device(int freq, SDL_AudioFormat format, int channels, int samples)
{
	SDL_AudioSpec audio_spec;
	memset(&audio_spec, 0, sizeof(audio_spec));
	audio_spec.freq = freq;
	audio_spec.format = format;
	audio_spec.channels = channels;
	audio_spec.samples = samples;
	audio_spec.callback = stream_func;
	audio_spec.userdata = NULL;

	// iOS audio session category. Other apps' audio always keeps full volume:
	// "ambient"  -> Ambient + MixWithOthers: muted by silent mode.
	// "playback" -> Playback: plays in silent mode. SDL 2.32 adds DuckOthers
	//               here (other apps turned down); the hook installed by
	//               install_audio_session_no_duck_hook() swaps that for
	//               MixWithOthers.
#ifdef SDL_HINT_AUDIO_CATEGORY
	SDL_SetHint(SDL_HINT_AUDIO_CATEGORY, mute_in_silent_mode ? "ambient" : "playback");
#endif

	// Open the audio device, forcing the desired format
	if (SDL_OpenAudio(&audio_spec, NULL) < 0) {
		fprintf(stderr, "WARNING: Cannot open audio: %s\n", SDL_GetError());
		return false;
	}

	const char * driver_name = SDL_GetCurrentAudioDriver();
	printf("Using SDL/%s audio output\n", driver_name ? driver_name : "");
	SDL_PauseAudio(0);
	return true;
}

// Stand-in for the SDL device callback thread when host output is off
static int silent_sink_func(void *arg)
{
	const int freq = audio_sample_rates[audio_sample_rate_index] >> 16;
	const Uint64 counter_freq = SDL_GetPerformanceFrequency();
	const Uint64 period = counter_freq * audio_frames_per_block / freq;
	uint8 *scratch = (uint8 *)malloc(audio_block_bytes);

	Uint64 next = SDL_GetPerformanceCounter();
	while (!SDL_AtomicGet(&silent_sink_quit)) {
		// Same handshake with the guest as the real device callback
		stream_func(NULL, scratch, audio_block_bytes);

		// Absolute deadlines, so the average rate matches the sample rate
		next += period;
		Uint64 now = SDL_GetPerformanceCounter();
		if (next > now) {
			SDL_Delay((Uint32)((next - now) * 1000 / counter_freq));
		} else if (now - next > 4 * period) {
			// Far behind (app suspended?): resync instead of bursting
			next = now;
		}
	}

	free(scratch);
	return 0;
}

static bool start_silent_sink(void)
{
	SDL_AtomicSet(&silent_sink_quit, 0);
	silent_sink_thread = SDL_CreateThread(silent_sink_func, "audio silent sink", NULL);
	if (silent_sink_thread == NULL) {
		fprintf(stderr, "WARNING: Cannot start silent audio sink: %s\n", SDL_GetError());
		return false;
	}
	printf("Using silent audio output (host output disabled)\n");
	return true;
}

static void stop_silent_sink(void)
{
	if (silent_sink_thread) {
		SDL_AtomicSet(&silent_sink_quit, 1);
		SDL_WaitThread(silent_sink_thread, NULL);
		silent_sink_thread = NULL;
	}
}

// Open the host device, or the silent sink if host output is off (or the
// device can't be opened), for the currently selected format
static bool open_backend(void)
{
	init_audio_formats();

	const int freq = audio_sample_rates[audio_sample_rate_index] >> 16;
	const int sample_size = audio_sample_sizes[audio_sample_size_index];
	const SDL_AudioFormat format = (sample_size == 8) ? AUDIO_U8 : AUDIO_S16MSB;
	const int channels = audio_channel_counts[audio_channel_count_index];
	const int samples = 4096 >> PrefsFindInt32("sound_buffer");

	// SDL_OpenAudio() with no "obtained" spec converts to exactly this format
	audio_frames_per_block = samples;
	audio_block_bytes = samples * channels * (sample_size >> 3);
	silence_byte = (format == AUDIO_U8) ? 0x80 : 0;
	free(audio_mix_buf);
	audio_mix_buf = (uint8 *)malloc(audio_block_bytes);

#if defined(BINCUE)
	OpenAudio_bincue(freq, format, channels, silence_byte, get_audio_volume());
#endif

	host_device_open = false;
	if (host_output_wanted) {
		if (open_host_device(freq, format, channels, samples)) {
			host_device_open = true;
			return true;
		}
		WarningAlert(GetString(STR_NO_AUDIO_WARN));
	}

	// Keep the guest's sound hardware working even without host output
	if (start_silent_sink())
		return true;

#if defined(BINCUE)
	CloseAudio_bincue();
#endif
	free(audio_mix_buf);
	audio_mix_buf = NULL;
	return false;
}

static void close_backend(void)
{
#if defined(BINCUE)
	CloseAudio_bincue();
#endif
	if (host_device_open) {
		SDL_CloseAudio();
		host_device_open = false;
	}
	stop_silent_sink();
	free(audio_mix_buf);
	audio_mix_buf = NULL;
}

bool open_audio(void)
{
	if (!open_backend())
		return false;

	// Device opened, set AudioStatus
	set_audio_status_format();

	// Everything went fine
	audio_open = true;
	return true;
}

// Apply changed host output settings without the guest noticing: only the
// backend is swapped, the guest-visible sound device stays open.
static void reopen_backend(void)
{
	if (!audio_open) {
		// Nothing could be opened earlier; try again
		open_audio();
		return;
	}
	close_backend();
	if (!open_backend())
		audio_open = false;
}

void audio_set_host_output_enabled(bool enabled)
{
	if (enabled == host_output_wanted)
		return;
	host_output_wanted = enabled;
	reopen_backend();
}

void audio_set_mute_in_silent_mode(bool mute)
{
	if (mute == mute_in_silent_mode)
		return;
	mute_in_silent_mode = mute;
	if (host_device_open)
		reopen_backend();
}

void AudioInit(void)
{
	// Init audio status and feature flags
	AudioStatus.sample_rate = 44100 << 16;
	AudioStatus.sample_size = 16;
	AudioStatus.channels = 2;
	AudioStatus.mixer = 0;
	AudioStatus.num_sources = 0;
	audio_component_flags = cmpWantsRegisterMessage | kStereoOut | k16BitOut;

	// "Audio enabled" off only silences host output; the guest still gets a
	// sound device, since a lot of software refuses to run without one.
	host_output_wanted = !objc_getSoundDisabled();
	mute_in_silent_mode = objc_getMuteInSilentMode();
	install_audio_session_no_duck_hook();

	// Init semaphore
	audio_irq_done_sem = SDL_CreateSemaphore(0);
#ifdef BINCUE
	InitBinCue();
#endif
	// Open and initialize audio device
	open_audio();
}


/*
 *  Deinitialization
 */

void close_audio(void)
{
	close_backend();
	audio_open = false;
}

void AudioExit(void)
{
	// Close audio device
	close_audio();
#ifdef BINCUE
	ExitBinCue();
#endif
	// Delete semaphore
	if (audio_irq_done_sem)
		SDL_DestroySemaphore(audio_irq_done_sem);
}


/*
 *  First source added, start audio stream
 */

void audio_enter_stream()
{
}


/*
 *  Last source removed, stop audio stream
 */

void audio_exit_stream()
{
}


/*
 *  Streaming function
 */

static void stream_func(void *arg, uint8 *stream, int stream_len)
{
	if (AudioStatus.num_sources) {
		// Trigger audio interrupt to get new buffer
		D(bug("stream: triggering irq\n"));
		SetInterruptFlag(INTFLAG_AUDIO);
		TriggerInterrupt();
		D(bug("stream: waiting for ack\n"));
		SDL_SemWait(audio_irq_done_sem);
		D(bug("stream: ack received\n"));

		// Get size of audio data
		uint32 apple_stream_info = ReadMacInt32(audio_data + adatStreamInfo);
		if (apple_stream_info && !main_mute && !speaker_mute) {
			int work_size = ReadMacInt32(apple_stream_info + scd_sampleCount) * (AudioStatus.sample_size >> 3) * AudioStatus.channels;
			D(bug("stream: work_size %d\n", work_size));
			if (work_size > stream_len)
				work_size = stream_len;
			if (work_size == 0)
				goto silence;

			// Send data to audio device
			bool dbl = AudioStatus.channels == 2 &&
				ReadMacInt16(apple_stream_info + scd_numChannels) == 1 &&
				ReadMacInt16(apple_stream_info + scd_sampleSize) == 8;
			uint8 *src = Mac2HostAddr(ReadMacInt32(apple_stream_info + scd_buffer));
			if (dbl)
				for (int i = 0; i < work_size; i += 2)
					audio_mix_buf[i] = audio_mix_buf[i + 1] = src[i >> 1];
			else memcpy(audio_mix_buf, src, work_size);
			memset((uint8 *)stream, silence_byte, stream_len);
			SDL_MixAudio(stream, audio_mix_buf, work_size, get_audio_volume());

			D(bug("stream: data written\n"));

		} else
			goto silence;

	} else {

		// Audio not active, play silence
		silence: memset(stream, silence_byte, stream_len);
	}
	
#if defined(BINCUE)
	MixAudio_bincue(stream, stream_len);
#endif
	
}


/*
 *  MacOS audio interrupt, read next data block
 */

void AudioInterrupt(void)
{
	D(bug("AudioInterrupt\n"));

	// Get data from apple mixer
	if (AudioStatus.mixer) {
		M68kRegisters r;
		r.a[0] = audio_data + adatStreamInfo;
		r.a[1] = AudioStatus.mixer;
		Execute68k(audio_data + adatGetSourceData, &r);
		D(bug(" GetSourceData() returns %08lx\n", r.d[0]));
	} else
		WriteMacInt32(audio_data + adatStreamInfo, 0);

	// Signal stream function
	SDL_SemPost(audio_irq_done_sem);
	D(bug("AudioInterrupt done\n"));
}


/*
 *  Set sampling parameters
 *  "index" is an index into the audio_sample_rates[] etc. vectors
 *  It is guaranteed that AudioStatus.num_sources == 0
 */

bool audio_set_sample_rate(int index)
{
	close_audio();
	audio_sample_rate_index = index;
	return open_audio();
}

bool audio_set_sample_size(int index)
{
	close_audio();
	audio_sample_size_index = index;
	return open_audio();
}

bool audio_set_channels(int index)
{
	close_audio();
	audio_channel_count_index = index;
	return open_audio();
}


/*
 *  Get/set volume controls (volume values received/returned have the left channel
 *  volume in the upper 16 bits and the right channel volume in the lower 16 bits;
 *  both volumes are 8.8 fixed point values with 0x0100 meaning "maximum volume"))
 */

bool audio_get_main_mute(void)
{
	return main_mute;
}

uint32 audio_get_main_volume(void)
{
	uint32 chan = main_volume;
	return (chan << 16) + chan;
}

bool audio_get_speaker_mute(void)
{
	return speaker_mute;
}

uint32 audio_get_speaker_volume(void)
{
	uint32 chan = speaker_volume;
	return (chan << 16) + chan;
}

void audio_set_main_mute(bool mute)
{
	main_mute = mute;
}

void audio_set_main_volume(uint32 vol)
{
	// We only have one-channel volume right now.
	main_volume = ((vol >> 16) + (vol & 0xffff)) / 2;
	if (main_volume > MAC_MAX_VOLUME)
		main_volume = MAC_MAX_VOLUME;
}

void audio_set_speaker_mute(bool mute)
{
	speaker_mute = mute;
}

void audio_set_speaker_volume(uint32 vol)
{
	// We only have one-channel volume right now.
	speaker_volume = ((vol >> 16) + (vol & 0xffff)) / 2;
	if (speaker_volume > MAC_MAX_VOLUME)
		speaker_volume = MAC_MAX_VOLUME;
}

static int get_audio_volume() {
	return main_volume * speaker_volume * SDL_MIX_MAXVOLUME / (MAC_MAX_VOLUME * MAC_MAX_VOLUME);
}

#if SDL_VERSION_ATLEAST(2,0,0)
static int play_startup(void *arg) {
	SDL_AudioSpec wav_spec;
	Uint8 *wav_buffer;
	Uint32 wav_length;
	if (SDL_LoadWAV("startup.wav", &wav_spec, &wav_buffer, &wav_length)) {
		SDL_AudioSpec obtained;
		SDL_AudioDeviceID deviceId = SDL_OpenAudioDevice(NULL, 0, &wav_spec, &obtained, 0);
		if (deviceId) {
			SDL_QueueAudio(deviceId, wav_buffer, wav_length);
			SDL_PauseAudioDevice(deviceId, 0);
			while (SDL_GetQueuedAudioSize(deviceId)) SDL_Delay(10);
			SDL_Delay(500);
			SDL_CloseAudioDevice(deviceId);
		}
		else printf("play_startup: Audio driver failed to initialize\n");
		SDL_FreeWAV(wav_buffer);
	}
	return 0;
}

void PlayStartupSound() {
	// Opening a device would activate the iOS audio session
	if (!host_output_wanted)
		return;
	SDL_CreateThread(play_startup, "", NULL);
}
#else
void PlayStartupSound() {
    // Not implemented
}
#endif
#endif	// SDL_VERSION_ATLEAST

