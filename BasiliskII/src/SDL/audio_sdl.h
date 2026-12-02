//
//  audio_sdl.h
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-11-17.
//

extern bool open_audio(void);
extern void close_audio(void);

// Switch between host output and a silent sink; the guest keeps its sound device either way
extern void audio_set_host_output_enabled(bool enabled);
// iOS: whether silent mode mutes the emulator (other apps' audio is never lowered)
extern void audio_set_mute_in_silent_mode(bool mute);
