#ifndef RUNNER_SOUND_H_
#define RUNNER_SOUND_H_

#include <string>

// The speaker that Windows uses for calls, or empty if there is none.
std::string DefaultSpeaker();

// Plays a short sound file on a speaker, or on the one for calls if that is empty or not there. Takes
// as long as the sound, so not for the window's thread. Returns whether it was played.
bool PlaySoundFile(const std::wstring& file, const std::string& speaker);

#endif  // RUNNER_SOUND_H_
