#ifndef RUNNER_ONE_WINDOW_H_
#define RUNNER_ONE_WINDOW_H_

#include <windows.h>

#include <optional>
#include <string>
#include <vector>

// The meeting link that Windows opened the app with, or empty.
std::string LinkFromWindows(const std::vector<std::string>& arguments);

// Brings an open Raza to the front and gives it the link. Returns false if there is none, and then
// this process is the one that the next ones find.
bool PassToOpenWindow(const std::string& link);

// The link in a WM_COPYDATA message from another Raza process.
std::optional<std::string> LinkFromMessage(LPARAM lparam);

#endif  // RUNNER_ONE_WINDOW_H_
