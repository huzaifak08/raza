#ifndef RUNNER_ISLAND_H_
#define RUNNER_ISLAND_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

// A small dark window at the top of the screen with the state of the meeting, for when the app is
// minimized or behind another app. lib/island.dart draws what is in it; this moves it, animates it
// and passes the mouse on. It never takes the keyboard from the app in use.
class Island {
 public:
  Island(flutter::BinaryMessenger* messenger, HWND app);
  ~Island();

  Island(const Island&) = delete;
  Island& operator=(const Island&) = delete;

  // WM_ACTIVATEAPP and WM_SIZE of the app's own window.
  void OnAppWindow(UINT message, WPARAM wparam);

 private:
  struct Button {
    std::string id;
    RECT place{};  // in the picture
  };
  struct Picture {
    int width = 0, height = 0;
    double radius = 0;
    std::vector<uint8_t> pixels;  // blue, green, red, alpha
    std::vector<Button> buttons;
  };
  struct Box {
    double width = 0, height = 0, radius = 0;
  };

  void OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  bool Show(const flutter::EncodableMap& arguments);
  void Hide();
  void OpenApp();
  bool InBackground() const;
  void CheckBackground();
  flutter::EncodableValue State() const;
  void SendState();

  // Whether the monitor or its scale changed.
  bool UseMonitor(HMONITOR monitor);
  Box CurrentBox() const;
  double Progress() const;
  void Draw();
  void CheckHover();
  int ButtonAt(POINT point) const;
  std::string NameAt(POINT point) const;
  LRESULT OnMessage(UINT message, WPARAM wparam, LPARAM lparam);
  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ULONG_PTR gdiplus_ = 0;
  HWND app_ = nullptr;
  HWND window_ = nullptr;
  bool started_ = false;
  bool app_active_ = true;
  bool background_ = false;
  bool visible_ = false;

  RECT area_{};  // of the monitor, without the taskbar
  double scale_ = 1;
  double x_ = 0.5;  // the middle of the island, as a fraction of the area

  Picture picture_;
  Picture before_;  // fades out
  Box from_;
  ULONGLONG changed_at_ = 0;

  bool hover_ = false;
  ULONGLONG hover_differs_since_ = 0;  // 0 if the mouse is where hover_ says
  int hot_ = -1;                       // the button under the mouse
  bool pressed_ = false;
  bool dragging_ = false;
  POINT pressed_at_{};
  std::string pressed_button_;
  double pressed_x_ = 0;
};

#endif  // RUNNER_ISLAND_H_
