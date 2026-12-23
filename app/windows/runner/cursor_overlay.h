#ifndef RUNNER_CURSOR_OVERLAY_H_
#define RUNNER_CURSOR_OVERLAY_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

// Draws the team's cursors above everything on one monitor. Every cursor is its own small window
// that lets all clicks through and that Windows leaves out of screen recordings, so that viewers do
// not see it twice. Nothing runs while no cursor is moving.
class CursorOverlay {
 public:
  explicit CursorOverlay(flutter::BinaryMessenger* messenger);
  ~CursorOverlay();

  CursorOverlay(const CursorOverlay&) = delete;
  CursorOverlay& operator=(const CursorOverlay&) = delete;

 private:
  struct Sprite {
    HWND window = nullptr;
    HBITMAP bitmap = nullptr;
    SIZE size{};
    POINT anchor{};  // the point of the bitmap that is put on the position
  };
  struct Cursor {
    Sprite sprite;
    std::wstring name;
    COLORREF colour = 0;
    double from_x = 0, from_y = 0, to_x = 0, to_y = 0;  // fractions of the monitor
    ULONGLONG moved_at = 0;
    bool resting = true;  // faded out
  };
  struct Ping {
    Sprite sprite;
    COLORREF colour = 0;
    double x = 0, y = 0;
    ULONGLONG started_at = 0;
  };

  void OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  bool Start(int screen, bool in_video);
  void Stop();
  void Point(const std::string& id, const std::wstring& name, COLORREF colour, double x, double y,
             bool ping);
  void Leave(const std::string& id);
  flutter::EncodableMap Probe(const std::string& id);

  bool FindMonitor(int screen);
  Sprite CreateSprite();
  static void Destroy(Sprite& sprite);
  void Show(const Sprite& sprite, double x, double y, double opacity) const;
  void DrawCursor(Cursor& cursor) const;
  void DrawPing(Ping& ping, double progress) const;
  void Animate();
  static LRESULT CALLBACK TimerProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ULONG_PTR gdiplus_ = 0;
  HWND timer_window_ = nullptr;
  std::wstring device_;
  RECT monitor_{};
  double scale_ = 1;
  bool started_ = false;
  bool in_video_ = false;  // only for testing: do not hide the cursors from recordings
  bool hidden_ = false;    // Windows agreed to leave the cursors out of recordings
  std::map<std::string, Cursor> cursors_;
  std::vector<Ping> pings_;
};

#endif  // RUNNER_CURSOR_OVERLAY_H_
