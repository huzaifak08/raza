#ifndef RUNNER_CLIPBOARD_H_
#define RUNNER_CLIPBOARD_H_

#include <flutter/encodable_value.h>
#include <windows.h>

// What was copied in another app, for the chat: "paths" of files, or a picture as "png". Empty if
// there is text, because Word and Excel add a picture of the text that was copied.
flutter::EncodableMap ReadClipboardFiles(HWND window);

#endif  // RUNNER_CLIPBOARD_H_
