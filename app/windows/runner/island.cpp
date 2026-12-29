#include "island.h"

#include <flutter/standard_method_codec.h>
#include <shellscalingapi.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <utility>

#include "drawing.h"

namespace {

constexpr wchar_t kClass[] = L"RazaIsland";
constexpr UINT_PTR kFrameTimer = 1;
constexpr UINT_PTR kHoverTimer = 2;
constexpr UINT kFrame = 15;        // ms
constexpr UINT kHoverCheck = 50;   // ms
constexpr double kGrowLasts = 220;  // ms
// Passing over it with the mouse does not open it, and it does not close at the smallest slip.
constexpr ULONGLONG kOpenAfter = 120;
constexpr ULONGLONG kCloseAfter = 300;
constexpr double kEdge = 6;  // from the edge of the screen, in units of 1/96 inch
constexpr int kDragFrom = 5;

}  // namespace

Island::Island(flutter::BinaryMessenger* messenger, HWND app) : app_(app) {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_, &input, nullptr);

  const HINSTANCE instance = ::GetModuleHandle(nullptr);
  WNDCLASSW type{};
  type.lpfnWndProc = WindowProc;
  type.hInstance = instance;
  type.lpszClassName = kClass;
  type.hCursor = ::LoadCursor(nullptr, IDC_ARROW);
  ::RegisterClassW(&type);

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "raza/island", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { OnCall(call, std::move(result)); });
}

Island::~Island() {
  channel_->SetMethodCallHandler(nullptr);
  started_ = false;
  if (window_) {
    ::SetWindowLongPtrW(window_, GWLP_USERDATA, 0);
    ::DestroyWindow(window_);
  }
  Gdiplus::GdiplusShutdown(gdiplus_);
}

void Island::OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "start") {
    DWORD process = 0;
    ::GetWindowThreadProcessId(::GetForegroundWindow(), &process);
    app_active_ = process == ::GetCurrentProcessId();
    started_ = true;
    background_ = false;
    CheckBackground();
  } else if (call.method_name() == "stop") {
    started_ = false;
    Hide();
  } else if (call.method_name() == "show") {
    const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
    return result->Success(flutter::EncodableValue(arguments && Show(*arguments)));
  } else if (call.method_name() == "hide") {
    Hide();
  } else if (call.method_name() == "openApp") {
    OpenApp();
  } else {
    return result->NotImplemented();
  }
  result->Success();
}

bool Island::InBackground() const { return ::IsIconic(app_) || !app_active_; }

void Island::OnAppWindow(UINT message, WPARAM wparam) {
  if (message == WM_ACTIVATEAPP) app_active_ = wparam != FALSE;
  CheckBackground();
}

void Island::CheckBackground() {
  if (!started_ || InBackground() == background_) return;
  background_ = !background_;
  if (background_) {
    // On the monitor where the person is working.
    POINT mouse{};
    ::GetCursorPos(&mouse);
    UseMonitor(::MonitorFromPoint(mouse, MONITOR_DEFAULTTOPRIMARY));
  } else {
    Hide();
  }
  SendState();
}

flutter::EncodableValue Island::State() const {
  using flutter::EncodableValue;
  return EncodableValue(flutter::EncodableMap{
      {EncodableValue("background"), EncodableValue(background_)},
      {EncodableValue("hover"), EncodableValue(hover_)},
      {EncodableValue("scale"), EncodableValue(scale_)},
  });
}

void Island::SendState() {
  channel_->InvokeMethod("state", std::make_unique<flutter::EncodableValue>(State()));
}

void Island::OpenApp() {
  if (::IsIconic(app_)) ::ShowWindow(app_, SW_RESTORE);
  ::SetForegroundWindow(app_);
}

bool Island::UseMonitor(HMONITOR monitor) {
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!::GetMonitorInfoW(monitor, &info)) return false;
  UINT dpi_x = 96, dpi_y = 96;
  ::GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y);
  const bool changed = !::EqualRect(&area_, &info.rcWork) || scale_ != dpi_x / 96.0;
  area_ = info.rcWork;
  scale_ = dpi_x / 96.0;
  return changed;
}

// Returns false if it is not shown, because it would be in the shared video.
bool Island::Show(const flutter::EncodableMap& arguments) {
  using flutter::EncodableValue;
  if (!started_ || !background_) return true;

  Picture next;
  next.width = Get<int>(arguments, "width", 0);
  next.height = Get<int>(arguments, "height", 0);
  next.radius = Get<double>(arguments, "radius", 0);
  next.pixels = Get<std::vector<uint8_t>>(arguments, "pixels", {});
  if (next.width <= 0 || next.height <= 0 ||
      next.pixels.size() != static_cast<size_t>(next.width) * next.height * 4) {
    return true;
  }
  for (size_t i = 0; i < next.pixels.size(); i += 4) std::swap(next.pixels[i], next.pixels[i + 2]);
  for (const EncodableValue& value : Get<flutter::EncodableList>(arguments, "buttons", {})) {
    const auto* button = std::get_if<flutter::EncodableMap>(&value);
    if (!button) continue;
    const LONG left = std::lround(Get<double>(*button, "x", 0));
    const LONG top = std::lround(Get<double>(*button, "y", 0));
    next.buttons.push_back({Get<std::string>(*button, "id", ""),
                            {left, top, left + std::lround(Get<double>(*button, "width", 0)),
                             top + std::lround(Get<double>(*button, "height", 0))}});
  }

  if (!window_) {
    window_ = ::CreateWindowExW(
        WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kClass, L"Raza",
        WS_POPUP, area_.left, area_.top, 1, 1, nullptr, nullptr, ::GetModuleHandle(nullptr),
        nullptr);
    if (!window_) return true;
    ::SetWindowLongPtrW(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  }
  const bool secret = Get<bool>(arguments, "hideFromVideo", true);
  if (!::SetWindowDisplayAffinity(window_, secret ? kExcludeFromCapture : WDA_NONE) && secret) {
    Hide();
    return false;
  }

  const bool appears = !visible_;
  if (!dragging_) x_ = std::clamp(Get<double>(arguments, "x", 0.5), 0.0, 1.0);
  if (appears) {
    before_ = {};
    from_ = {static_cast<double>(next.height), static_cast<double>(next.height), next.radius};
    changed_at_ = ::GetTickCount64();
  } else if (next.width != picture_.width || next.height != picture_.height) {
    from_ = CurrentBox();
    before_ = std::move(picture_);
    changed_at_ = ::GetTickCount64();
  }
  picture_ = std::move(next);
  hot_ = -1;
  visible_ = true;
  Draw();
  if (appears) {
    ::SetWindowPos(window_, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW);
  }
  if (Progress() < 1) ::SetTimer(window_, kFrameTimer, kFrame, nullptr);
  return true;
}

void Island::Hide() {
  if (!visible_) return;
  visible_ = false;
  hover_ = pressed_ = dragging_ = false;
  hover_differs_since_ = 0;
  ::KillTimer(window_, kFrameTimer);
  ::KillTimer(window_, kHoverTimer);
  if (::GetCapture() == window_) ::ReleaseCapture();
  ::ShowWindow(window_, SW_HIDE);
  picture_ = {};
  before_ = {};
}

double Island::Progress() const {
  const double done = std::min(1.0, (::GetTickCount64() - changed_at_) / kGrowLasts);
  return 1 - std::pow(1 - done, 3);  // fast first, then slower
}

Island::Box Island::CurrentBox() const {
  const double p = Progress();
  const auto between = [p](double a, double b) { return a + (b - a) * p; };
  return {between(from_.width, picture_.width), between(from_.height, picture_.height),
          between(from_.radius, picture_.radius)};
}

void Island::Draw() {
  using namespace Gdiplus;
  if (!visible_) return;
  const double progress = Progress();
  const Box box = CurrentBox();
  SIZE size{std::max(1L, std::lround(box.width)), std::max(1L, std::lround(box.height))};
  void* pixels = nullptr;
  const HBITMAP bitmap = CreateBitmap32(size, &pixels);
  if (!bitmap) return;
  {
    Bitmap canvas(size.cx, size.cy, size.cx * 4, PixelFormat32bppPARGB,
                  static_cast<BYTE*>(pixels));
    Graphics graphics(&canvas);
    graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
    const float line = static_cast<float>(std::max(1.0, std::round(scale_)));
    GraphicsPath shape;
    AddRoundedBox(shape,
                  RectF(line / 2, line / 2, static_cast<float>(size.cx) - line,
                        static_cast<float>(size.cy) - line),
                  static_cast<float>(std::min({box.radius, size.cx / 2.0, size.cy / 2.0})) -
                      line / 2);
    const SolidBrush background(Color(255, 13, 12, 19));
    graphics.FillPath(&background, &shape);

    const auto put = [&](Picture& picture, double opacity) {
      if (picture.pixels.empty() || opacity <= 0) return;
      const int left = (size.cx - picture.width) / 2;
      Bitmap image(picture.width, picture.height, picture.width * 4, PixelFormat32bppPARGB,
                   picture.pixels.data());
      ColorMatrix matrix = {{{1, 0, 0, 0, 0},
                             {0, 1, 0, 0, 0},
                             {0, 0, 1, 0, 0},
                             {0, 0, 0, static_cast<float>(opacity), 0},
                             {0, 0, 0, 0, 1}}};
      ImageAttributes attributes;
      attributes.SetColorMatrix(&matrix);
      graphics.DrawImage(&image, Rect(left, 0, picture.width, picture.height), 0, 0, picture.width,
                         picture.height, UnitPixel, opacity < 1 ? &attributes : nullptr);
    };
    // The old one is gone before the new one comes, because two texts at once are hard to read.
    put(before_, 1 - progress * 2);
    put(picture_, before_.pixels.empty() ? progress : progress * 2 - 1);

    if (hot_ >= 0 && hot_ < static_cast<int>(picture_.buttons.size()) && progress >= 1) {
      const RECT& place = picture_.buttons[hot_].place;
      const float height = static_cast<float>(place.bottom - place.top);
      GraphicsPath light;
      AddRoundedBox(light,
                    RectF(static_cast<float>(place.left), static_cast<float>(place.top),
                          static_cast<float>(place.right - place.left), height),
                    std::min(height / 2, static_cast<float>(12 * scale_)));
      const SolidBrush white(Color(30, 255, 255, 255));
      graphics.FillPath(&white, &light);
    }
    const Pen edge(Color(56, 255, 255, 255), line);
    graphics.DrawPath(&edge, &shape);
    graphics.Flush(FlushIntentionSync);
  }

  const LONG gap = std::lround(kEdge * scale_);
  const LONG first = area_.left + gap;
  const LONG last = std::max(first, area_.right - gap - size.cx);
  POINT place{std::clamp(std::lround(area_.left + x_ * (area_.right - area_.left)) - size.cx / 2,
                         first, last),
              area_.top + gap};
  POINT origin{0, 0};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  const HDC memory = ::CreateCompatibleDC(nullptr);
  const HGDIOBJ previous = ::SelectObject(memory, bitmap);
  ::UpdateLayeredWindow(window_, nullptr, &place, &size, memory, &origin, 0, &blend, ULW_ALPHA);
  ::SelectObject(memory, previous);
  ::DeleteDC(memory);
  ::DeleteObject(bitmap);
}

int Island::ButtonAt(POINT point) const {
  if (Progress() < 1) return -1;
  for (size_t i = 0; i < picture_.buttons.size(); i++) {
    if (::PtInRect(&picture_.buttons[i].place, point)) return static_cast<int>(i);
  }
  return -1;
}

std::string Island::NameAt(POINT point) const {
  const int button = ButtonAt(point);
  return button < 0 ? "" : picture_.buttons[button].id;
}

// Runs while the mouse is on it, or was a moment ago.
void Island::CheckHover() {
  POINT mouse{};
  RECT place{};
  ::GetCursorPos(&mouse);
  ::GetWindowRect(window_, &place);
  const bool inside = pressed_ || ::PtInRect(&place, mouse);
  if (!inside && hot_ >= 0) {
    hot_ = -1;
    Draw();
  }
  if (inside == hover_) {
    hover_differs_since_ = 0;
    if (!inside) ::KillTimer(window_, kHoverTimer);
    return;
  }
  const ULONGLONG now = ::GetTickCount64();
  if (!hover_differs_since_) hover_differs_since_ = now;
  if (now - hover_differs_since_ < (inside ? kOpenAfter : kCloseAfter)) return;
  hover_differs_since_ = 0;
  hover_ = inside;
  if (!inside) ::KillTimer(window_, kHoverTimer);
  SendState();
}

LRESULT Island::OnMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  const POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  switch (message) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_TIMER:
      if (wparam == kFrameTimer) {
        if (Progress() >= 1) {
          ::KillTimer(window_, kFrameTimer);
          before_ = {};
        }
        Draw();
      } else if (wparam == kHoverTimer) {
        CheckHover();
      }
      return 0;
    case WM_SETCURSOR:
      ::SetCursor(::LoadCursor(nullptr, hot_ >= 0 ? IDC_HAND : IDC_ARROW));
      return TRUE;
    case WM_MOUSEMOVE: {
      if (!visible_) return 0;
      ::SetTimer(window_, kHoverTimer, kHoverCheck, nullptr);
      POINT mouse{};
      ::GetCursorPos(&mouse);
      if (pressed_ && !dragging_ && std::abs(mouse.x - pressed_at_.x) > kDragFrom * scale_) {
        dragging_ = true;
      }
      if (dragging_) {
        const bool changed = UseMonitor(::MonitorFromPoint(mouse, MONITOR_DEFAULTTONEAREST));
        const double width = area_.right - area_.left;
        x_ = std::clamp((mouse.x - area_.left) / width - pressed_x_, 0.0, 1.0);
        Draw();
        if (changed) SendState();
        return 0;
      }
      const int hot = ButtonAt(point);
      if (hot != hot_) {
        hot_ = hot;
        Draw();
      }
      return 0;
    }
    case WM_LBUTTONDOWN: {
      ::GetCursorPos(&pressed_at_);
      pressed_ = true;
      dragging_ = false;
      hot_ = ButtonAt(point);
      pressed_button_ = NameAt(point);
      // Where it was taken, so that it does not jump under the mouse.
      RECT place{};
      ::GetWindowRect(window_, &place);
      pressed_x_ = (pressed_at_.x - (place.left + place.right) / 2.0) / (area_.right - area_.left);
      ::SetCapture(window_);
      return 0;
    }
    case WM_LBUTTONUP: {
      if (!pressed_) return 0;
      const bool dragged = dragging_;
      // By name, because a new picture may have come since, for example with the next second.
      const std::string button = NameAt(point);
      const bool same = button == pressed_button_;
      pressed_ = dragging_ = false;
      ::ReleaseCapture();
      if (dragged) {
        channel_->InvokeMethod("moved", std::make_unique<flutter::EncodableValue>(x_));
      } else if (same) {
        channel_->InvokeMethod("press", std::make_unique<flutter::EncodableValue>(
                                            button.empty() ? "open" : button));
      }
      return 0;
    }
    case WM_CAPTURECHANGED:
      pressed_ = dragging_ = false;
      return 0;
    case WM_DISPLAYCHANGE:
      if (visible_ && UseMonitor(::MonitorFromWindow(window_, MONITOR_DEFAULTTOPRIMARY))) {
        Draw();
        SendState();
      }
      return 0;
  }
  return ::DefWindowProcW(window_, message, wparam, lparam);
}

LRESULT CALLBACK Island::WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  auto* self = reinterpret_cast<Island*>(::GetWindowLongPtrW(window, GWLP_USERDATA));
  return self ? self->OnMessage(message, wparam, lparam)
              : ::DefWindowProcW(window, message, wparam, lparam);
}
