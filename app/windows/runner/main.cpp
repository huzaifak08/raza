#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "one_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // The automatic tests, which use "--" options, open several windows.
  const bool testing =
      std::any_of(command_line_arguments.begin(), command_line_arguments.end(),
                  [](const std::string& argument) { return argument.rfind("--", 0) == 0; });
  const std::string link = LinkFromWindows(command_line_arguments);
  if (!testing && PassToOpenWindow(link)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, link);
  // In the middle of the screen, and never larger than it. In units of 1/96 inch.
  RECT area = {0, 0, 1280, 720};
  ::SystemParametersInfo(SPI_GETWORKAREA, 0, &area, 0);
  const int dpi = static_cast<int>(::GetDpiForSystem());
  const int area_width = ::MulDiv(area.right - area.left, 96, dpi);
  const int area_height = ::MulDiv(area.bottom - area.top, 96, dpi);
  const int width = std::min(1100, area_width);
  const int height = std::min(740, area_height);
  Win32Window::Point origin(::MulDiv(area.left, 96, dpi) + (area_width - width) / 2,
                            ::MulDiv(area.top, 96, dpi) + (area_height - height) / 2);
  Win32Window::Size size(width, height);
  if (!window.Create(L"Raza", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
