# Raza for Windows (test)

Joins a Raza meeting, shares the entire screen and shows the team's cursors on top of everything.
Camera, chat and the rest are still only on the website.

- `lib/meeting.dart`: the call. Uses the website's API, cursor messages and attributes, so app and
  website users can be in the same meeting.
- `windows/runner/cursor_overlay.cpp`: the cursors. Each is a small window that lets clicks through
  and that Windows (10 version 2004 or newer) leaves out of the shared video.
- `e2e/windows.cjs`: a real call between the app and the website, run by GitHub Actions.
- `e2e/speed.cjs`: how smooth the shared screen is for viewers, also run there.

`.github/workflows/windows.yml` builds it. The result is the `raza-windows-test` download on the
run's page. To build it yourself on Windows, install Flutter and Visual Studio with "Desktop
development with C++", then run `flutter run -d windows` in this folder.
