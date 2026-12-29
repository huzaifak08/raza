#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

#include "cursor_overlay.h"
#include "island.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // |link| is the meeting link it was opened with, or empty.
  FlutterWindow(const flutter::DartProject& project, const std::string& link);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Draws the team's cursors on the shared screen.
  std::unique_ptr<CursorOverlay> cursor_overlay_;

  // Shows the meeting above other apps while this window is in the background.
  std::unique_ptr<Island> island_;

  // Lets the app fill the screen and keep the display on (lib/window.dart).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  bool full_screen_ = false;
  WINDOWPLACEMENT before_full_screen_ = {sizeof(WINDOWPLACEMENT)};
  void SetFullScreen(bool on);

  // Asks the Store in the background. MessageHandler passes the answer on.
  void FindStoreUpdate(std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> store_result_;

  // A meeting link that Dart has not taken yet.
  std::string link_;

  // Mutes from any app during a call, if no other app uses the same keys.
  bool SetMuteShortcut(bool on);

  // Waits until the Store has installed an update, which normally closes the app.
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> install_result_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
