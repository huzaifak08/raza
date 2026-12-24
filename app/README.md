# Raza for Windows

The same meetings as on the website, plus the team's cursors on top of your entire shared screen.
App and website users can be in the same call.

Download: https://github.com/huzaifak08/raza/releases/latest/download/raza-setup.exe. It installs for
the current user, without administrator rights, and offers later versions by itself.

- `lib/meeting.dart`: the call. Uses the website's API, messages and attributes.
- `lib/call.dart`: the call's screen. `home.dart` and `pre_join.dart` come before it, `theme.dart` has
  the website's colours.
- `lib/shared_screen.dart`: someone else's screen, with cursors.
- `lib/chat.dart`, `lib/connection.dart`, `lib/updates.dart`: chat, internet speed, updates.
- `windows/runner/cursor_overlay.cpp`: the cursors on your own screen. Each is a small window that lets
  clicks through and that Windows (10 version 2004 or newer) leaves out of the shared video.
- `windows/installer.iss`: the installer. `windows/store/`: the Microsoft Store version
  ([what to fill in there](../store/WINDOWS.md)).
- `e2e/`: real calls between the app and the website, run by GitHub Actions: `windows.cjs` for sharing,
  `features.cjs` for everything else, `speed.cjs` for how smooth the shared screen is.

`.github/workflows/windows.yml` builds and tests it, and publishes a release from every push to main
that changes the app and passes. To build it yourself on Windows, install Flutter and Visual Studio
with "Desktop development with C++", then run `flutter run -d windows` in this folder. Such a build
does not look for updates.
