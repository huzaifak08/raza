#include "cursor_overlay.h"

#include <flutter/standard_method_codec.h>
#include <objidl.h>
#include <shellscalingapi.h>

#include <algorithm>
#include <cmath>

// GDI+ needs min and max, which NOMINMAX removes.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#include <gdiplus.h>

namespace {

constexpr wchar_t kSpriteClass[] = L"RazaCursor";
constexpr wchar_t kTimerClass[] = L"RazaCursorTimer";
constexpr UINT_PTR kTimer = 1;
constexpr UINT kFrame = 15;  // ms

// The same timing as on the website.
constexpr double kMoveLasts = 60;
constexpr double kIdleAfter = 3000;
constexpr double kFadeLasts = 300;
constexpr double kPingLasts = 600;
constexpr int kPingTimes = 2;
constexpr double kPingSize = 64;

// Newer than some versions of the Windows SDK.
constexpr DWORD kExcludeFromCapture = 0x00000011;  // WDA_EXCLUDEFROMCAPTURE

std::wstring Wide(const std::string& text) {
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), wide.data(), length);
  return wide;
}

template <typename T>
T Get(const flutter::EncodableMap& map, const char* key, T fallback) {
  const auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) return fallback;
  const T* value = std::get_if<T>(&found->second);
  return value ? *value : fallback;
}

Gdiplus::Color Opaque(COLORREF colour) {
  return Gdiplus::Color(255, GetRValue(colour), GetGValue(colour), GetBValue(colour));
}

// An empty bitmap with transparency, as UpdateLayeredWindow wants it.
HBITMAP CreateBitmap32(SIZE size, void** pixels) {
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = size.cx;
  info.bmiHeader.biHeight = -size.cy;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  return ::CreateDIBSection(nullptr, &info, DIB_RGB_COLORS, pixels, nullptr, 0);
}

void AddRoundedBox(Gdiplus::GraphicsPath& path, const Gdiplus::RectF& box, float radius) {
  const float d = radius * 2;
  path.AddArc(box.X, box.Y, d, d, 180, 90);
  path.AddArc(box.GetRight() - d, box.Y, d, d, 270, 90);
  path.AddArc(box.GetRight() - d, box.GetBottom() - d, d, d, 0, 90);
  path.AddArc(box.X, box.GetBottom() - d, d, d, 90, 90);
  path.CloseFigure();
}

}  // namespace

CursorOverlay::CursorOverlay(flutter::BinaryMessenger* messenger) {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_, &input, nullptr);

  const HINSTANCE instance = ::GetModuleHandle(nullptr);
  WNDCLASSW sprite{};
  sprite.lpfnWndProc = ::DefWindowProcW;
  sprite.hInstance = instance;
  sprite.lpszClassName = kSpriteClass;
  ::RegisterClassW(&sprite);
  WNDCLASSW timer{};
  timer.lpfnWndProc = TimerProc;
  timer.hInstance = instance;
  timer.lpszClassName = kTimerClass;
  ::RegisterClassW(&timer);
  timer_window_ = ::CreateWindowExW(0, kTimerClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
                                    instance, nullptr);
  ::SetWindowLongPtrW(timer_window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "raza/cursors", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { OnCall(call, std::move(result)); });
}

CursorOverlay::~CursorOverlay() {
  channel_->SetMethodCallHandler(nullptr);
  Stop();
  ::DestroyWindow(timer_window_);
  Gdiplus::GdiplusShutdown(gdiplus_);
}

void CursorOverlay::OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* given = std::get_if<flutter::EncodableMap>(call.arguments());
  const flutter::EncodableMap arguments = given ? *given : flutter::EncodableMap();
  const auto id = Get<std::string>(arguments, "id", "");

  if (call.method_name() == "start") {
    if (!Start(Get<int>(arguments, "screen", 0), Get<bool>(arguments, "inVideo", false))) {
      return result->Error("no_screen", "The shared monitor was not found.");
    }
    return result->Success(flutter::EncodableValue(hidden_));
  }
  if (call.method_name() == "stop") {
    Stop();
  } else if (call.method_name() == "point") {
    const int rgb = Get<int>(arguments, "colour", 0);
    Point(id, Wide(Get<std::string>(arguments, "name", "")),
          RGB((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255), Get<double>(arguments, "x", 0),
          Get<double>(arguments, "y", 0), Get<bool>(arguments, "ping", false));
  } else if (call.method_name() == "leave") {
    Leave(id);
  } else if (call.method_name() == "probe") {
    return result->Success(flutter::EncodableValue(Probe(id)));
  } else {
    return result->NotImplemented();
  }
  result->Success();
}

// The capture library numbers the screens like EnumDisplayDevices does.
bool CursorOverlay::FindMonitor(int screen) {
  DISPLAY_DEVICEW device{};
  device.cb = sizeof(device);
  if (!::EnumDisplayDevicesW(nullptr, screen, &device, 0)) return false;
  device_ = device.DeviceName;

  struct Search {
    CursorOverlay* overlay;
    bool found;
  } search{this, false};
  ::EnumDisplayMonitors(
      nullptr, nullptr,
      [](HMONITOR monitor, HDC, LPRECT, LPARAM data) -> BOOL {
        auto* search = reinterpret_cast<Search*>(data);
        MONITORINFOEXW info{};
        info.cbSize = sizeof(info);
        if (!::GetMonitorInfoW(monitor, &info) || search->overlay->device_ != info.szDevice) {
          return TRUE;
        }
        UINT dpi_x = 96, dpi_y = 96;
        ::GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y);
        search->overlay->monitor_ = info.rcMonitor;
        search->overlay->scale_ = dpi_x / 96.0;
        search->found = true;
        return FALSE;
      },
      reinterpret_cast<LPARAM>(&search));
  return search.found;
}

bool CursorOverlay::Start(int screen, bool in_video) {
  Stop();
  if (!FindMonitor(screen)) return false;
  in_video_ = in_video;
  started_ = true;
  // Try it now, because the viewers must know whether the cursors are in the video.
  hidden_ = !in_video;
  Sprite test = CreateSprite();
  if (!test.window) hidden_ = false;
  Destroy(test);
  return true;
}

void CursorOverlay::Stop() {
  started_ = false;
  ::KillTimer(timer_window_, kTimer);
  for (auto& [id, cursor] : cursors_) Destroy(cursor.sprite);
  for (auto& ping : pings_) Destroy(ping.sprite);
  cursors_.clear();
  pings_.clear();
}

CursorOverlay::Sprite CursorOverlay::CreateSprite() {
  Sprite sprite;
  sprite.window = ::CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
      kSpriteClass, L"", WS_POPUP, monitor_.left, monitor_.top, 1, 1, nullptr, nullptr,
      ::GetModuleHandle(nullptr), nullptr);
  if (sprite.window && !in_video_ &&
      !::SetWindowDisplayAffinity(sprite.window, kExcludeFromCapture)) {
    hidden_ = false;
  }
  return sprite;
}

void CursorOverlay::Destroy(Sprite& sprite) {
  if (sprite.window) ::DestroyWindow(sprite.window);
  if (sprite.bitmap) ::DeleteObject(sprite.bitmap);
  sprite = {};
}

void CursorOverlay::Point(const std::string& id, const std::wstring& name, COLORREF colour,
                          double x, double y, bool ping) {
  if (!started_) return;
  const ULONGLONG now = ::GetTickCount64();
  const auto [found, is_new] = cursors_.try_emplace(id);
  Cursor& cursor = found->second;
  if (is_new) cursor.sprite = CreateSprite();
  if (is_new || cursor.name != name || cursor.colour != colour) {
    cursor.name = name;
    cursor.colour = colour;
    DrawCursor(cursor);
  }
  if (cursor.resting) {
    // Do not glide in from the old place. Other apps may have moved in front of us since.
    cursor.from_x = x;
    cursor.from_y = y;
    ::SetWindowPos(cursor.sprite.window, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
  } else {
    const double done = std::min(1.0, (now - cursor.moved_at) / kMoveLasts);
    cursor.from_x += (cursor.to_x - cursor.from_x) * done;
    cursor.from_y += (cursor.to_y - cursor.from_y) * done;
  }
  cursor.to_x = x;
  cursor.to_y = y;
  cursor.moved_at = now;
  cursor.resting = false;

  if (ping && pings_.size() < 20) {
    Ping ring;
    ring.sprite = CreateSprite();
    ring.colour = colour;
    ring.x = x;
    ring.y = y;
    ring.started_at = now;
    pings_.push_back(ring);
  }
  Animate();
}

void CursorOverlay::Leave(const std::string& id) {
  const auto found = cursors_.find(id);
  if (found == cursors_.end()) return;
  Destroy(found->second.sprite);
  cursors_.erase(found);
}

// Draws one frame, and asks for the next one only while something is changing.
void CursorOverlay::Animate() {
  const ULONGLONG now = ::GetTickCount64();
  UINT next = 0;
  const auto within = [&next](double ms) {
    const UINT wait = std::max(kFrame, static_cast<UINT>(ms));
    next = next ? std::min(next, wait) : wait;
  };

  for (auto& [id, cursor] : cursors_) {
    if (cursor.resting) continue;
    const double age = static_cast<double>(now - cursor.moved_at);
    const double done = std::min(1.0, age / kMoveLasts);
    const double opacity = std::clamp(1 - (age - kIdleAfter) / kFadeLasts, 0.0, 1.0);
    if (opacity <= 0) {
      cursor.resting = true;
      ::ShowWindow(cursor.sprite.window, SW_HIDE);
      continue;
    }
    Show(cursor.sprite, cursor.from_x + (cursor.to_x - cursor.from_x) * done,
         cursor.from_y + (cursor.to_y - cursor.from_y) * done, opacity);
    within(done < 1 || age >= kIdleAfter ? 0 : kIdleAfter - age);
  }

  for (auto ping = pings_.begin(); ping != pings_.end();) {
    const double age = (now - ping->started_at) / kPingLasts;
    if (age >= kPingTimes) {
      Destroy(ping->sprite);
      ping = pings_.erase(ping);
      continue;
    }
    const double progress = age - std::floor(age);
    DrawPing(*ping, progress);
    Show(ping->sprite, ping->x, ping->y, 1 - progress);
    within(0);
    ++ping;
  }

  if (next) {
    ::SetTimer(timer_window_, kTimer, next, nullptr);
  } else {
    ::KillTimer(timer_window_, kTimer);
  }
}

LRESULT CALLBACK CursorOverlay::TimerProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_TIMER && wparam == kTimer) {
    auto* self = reinterpret_cast<CursorOverlay*>(::GetWindowLongPtrW(window, GWLP_USERDATA));
    if (self) self->Animate();
    return 0;
  }
  return ::DefWindowProcW(window, message, wparam, lparam);
}

void CursorOverlay::Show(const Sprite& sprite, double x, double y, double opacity) const {
  if (!sprite.window || !sprite.bitmap) return;
  POINT place{
      monitor_.left + std::lround(x * (monitor_.right - monitor_.left)) - sprite.anchor.x,
      monitor_.top + std::lround(y * (monitor_.bottom - monitor_.top)) - sprite.anchor.y,
  };
  POINT origin{0, 0};
  SIZE size = sprite.size;
  BLENDFUNCTION blend{AC_SRC_OVER, 0, static_cast<BYTE>(std::lround(opacity * 255)), AC_SRC_ALPHA};
  const HDC memory = ::CreateCompatibleDC(nullptr);
  const HGDIOBJ before = ::SelectObject(memory, sprite.bitmap);
  ::UpdateLayeredWindow(sprite.window, nullptr, &place, &size, memory, &origin, 0, &blend,
                        ULW_ALPHA);
  ::SelectObject(memory, before);
  ::DeleteDC(memory);
  if (!::IsWindowVisible(sprite.window)) ::ShowWindow(sprite.window, SW_SHOWNOACTIVATE);
}

// The same arrow and name label as on the website.
void CursorOverlay::DrawCursor(Cursor& cursor) const {
  using namespace Gdiplus;
  const float s = static_cast<float>(scale_);
  const Font font(L"Segoe UI", 13 * s, FontStyleRegular, UnitPixel);
  RectF text;
  {
    const HDC screen = ::GetDC(nullptr);
    Graphics measure(screen);
    measure.MeasureString(cursor.name.c_str(), static_cast<int>(cursor.name.size()), &font,
                          PointF(0, 0), &text);
    ::ReleaseDC(nullptr, screen);
  }
  const RectF label(14 * s, 18 * s, text.Width + 6 * s, text.Height + 4 * s);

  Sprite& sprite = cursor.sprite;
  if (sprite.bitmap) ::DeleteObject(sprite.bitmap);
  sprite.size = {static_cast<LONG>(std::ceil(label.GetRight())) + 1,
                 static_cast<LONG>(std::ceil(label.GetBottom())) + 1};
  sprite.anchor = {std::lround(s), std::lround(s)};
  void* pixels = nullptr;
  sprite.bitmap = CreateBitmap32(sprite.size, &pixels);
  if (!sprite.bitmap) return;

  Bitmap canvas(sprite.size.cx, sprite.size.cy, sprite.size.cx * 4, PixelFormat32bppPARGB,
                static_cast<BYTE*>(pixels));
  Graphics graphics(&canvas);
  graphics.SetSmoothingMode(SmoothingModeAntiAlias);
  graphics.SetTextRenderingHint(TextRenderingHintAntiAlias);
  const SolidBrush fill(Opaque(cursor.colour));
  const SolidBrush white(Color(255, 255, 255, 255));

  PointF arrow[] = {{1, 1}, {1, 18}, {5.6f, 13.8f}, {8.7f, 21}, {11.9f, 19.6f}, {8.9f, 12.8f}, {16, 12.8f}};
  for (PointF& point : arrow) {
    point.X *= s;
    point.Y *= s;
  }
  const Pen outline(Color(255, 255, 255, 255), 1.5f * s);
  graphics.FillPolygon(&fill, arrow, 7);
  graphics.DrawPolygon(&outline, arrow, 7);

  GraphicsPath box;
  AddRoundedBox(box, label, 6 * s);
  graphics.FillPath(&fill, &box);
  graphics.DrawString(cursor.name.c_str(), static_cast<int>(cursor.name.size()), &font,
                      PointF(label.X + 3 * s, label.Y + 2 * s), &white);
  graphics.Flush(FlushIntentionSync);
}

void CursorOverlay::DrawPing(Ping& ping, double progress) const {
  using namespace Gdiplus;
  const float s = static_cast<float>(scale_);
  Sprite& sprite = ping.sprite;
  const LONG side = std::lround(kPingSize * scale_);
  if (sprite.bitmap) ::DeleteObject(sprite.bitmap);
  sprite.size = {side, side};
  sprite.anchor = {side / 2, side / 2};
  void* pixels = nullptr;
  sprite.bitmap = CreateBitmap32(sprite.size, &pixels);
  if (!sprite.bitmap) return;

  Bitmap canvas(side, side, side * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(pixels));
  Graphics graphics(&canvas);
  graphics.SetSmoothingMode(SmoothingModeAntiAlias);
  const float size = static_cast<float>(side * (0.1 + 0.9 * progress));
  const float line = std::max(1.0f, 4 * s * size / side);
  const float edge = (side - size + line) / 2;
  const Pen ring(Opaque(ping.colour), line);
  graphics.DrawEllipse(&ring, edge, edge, size - line, size - line);
  graphics.Flush(FlushIntentionSync);
}

// What Windows really did, for the automatic test.
flutter::EncodableMap CursorOverlay::Probe(const std::string& id) {
  using flutter::EncodableValue;
  const auto found = cursors_.find(id);
  if (found == cursors_.end()) return {{EncodableValue("exists"), EncodableValue(false)}};
  const HWND window = found->second.sprite.window;
  RECT place{};
  ::GetWindowRect(window, &place);
  DWORD affinity = 0;
  ::GetWindowDisplayAffinity(window, &affinity);
  const POINT middle{place.left + 5, place.top + 8};  // inside the arrow
  return {
      {EncodableValue("exists"), EncodableValue(true)},
      {EncodableValue("visible"), EncodableValue(::IsWindowVisible(window) != FALSE)},
      {EncodableValue("x"), EncodableValue(static_cast<int>(place.left + found->second.sprite.anchor.x))},
      {EncodableValue("y"), EncodableValue(static_cast<int>(place.top + found->second.sprite.anchor.y))},
      {EncodableValue("screenWidth"), EncodableValue(static_cast<int>(monitor_.right - monitor_.left))},
      {EncodableValue("screenHeight"), EncodableValue(static_cast<int>(monitor_.bottom - monitor_.top))},
      {EncodableValue("hiddenFromVideo"), EncodableValue(affinity == kExcludeFromCapture)},
      {EncodableValue("clicksPassThrough"), EncodableValue(::WindowFromPoint(middle) != window)},
  };
}
