#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Services.Store.h>

#include <optional>
#include <string>
#include <thread>

#include "flutter/generated_plugin_registrant.h"

namespace {
// wparam: how many updates the Store has. lparam: why it could not say.
constexpr UINT kStoreAnswer = WM_APP + 1;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  cursor_overlay_ = std::make_unique<CursorOverlay>(flutter_controller_->engine()->messenger());
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "raza/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "hasStoreUpdate") {
      return FindStoreUpdate(std::move(result));
    }
    const bool* on = std::get_if<bool>(call.arguments());
    if (on && call.method_name() == "fullScreen") {
      SetFullScreen(*on);
    } else if (on && call.method_name() == "keepAwake") {
      SetThreadExecutionState(*on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED
                                  : ES_CONTINUOUS);
    } else {
      return result->NotImplemented();
    }
    result->Success();
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// Without its frame, the window covers the whole monitor it is on, also the taskbar.
void FlutterWindow::SetFullScreen(bool on) {
  HWND window = GetHandle();
  if (on == full_screen_ || !window) {
    return;
  }
  const LONG_PTR style = GetWindowLongPtr(window, GWL_STYLE);
  if (on) {
    MONITORINFO monitor = {sizeof(MONITORINFO)};
    if (!GetWindowPlacement(window, &before_full_screen_) ||
        !GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor)) {
      return;
    }
    const RECT& all = monitor.rcMonitor;
    SetWindowLongPtr(window, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
    SetWindowPos(window, HWND_TOP, all.left, all.top, all.right - all.left, all.bottom - all.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLongPtr(window, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
    SetWindowPlacement(window, &before_full_screen_);
    SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  full_screen_ = on;
}

void FlutterWindow::FindStoreUpdate(
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (store_result_) {
    return result->Error("busy");
  }
  store_result_ = std::move(result);
  std::thread([window = GetHandle()] {
    WPARAM updates = 0;
    LPARAM error = S_OK;
    try {
      winrt::init_apartment();
      const auto store = winrt::Windows::Services::Store::StoreContext::GetDefault();
      updates = store.GetAppAndOptionalStorePackageUpdatesAsync().get().Size();
    } catch (const winrt::hresult_error& problem) {
      error = problem.code();
    }
    PostMessage(window, kStoreAnswer, updates, error);
  }).detach();
}

void FlutterWindow::OnDestroy() {
  store_result_ = nullptr;
  window_channel_ = nullptr;
  cursor_overlay_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_GETMINMAXINFO: {
      // The call's buttons need this much room.
      const UINT dpi = GetDpiForWindow(hwnd);
      auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
      limits->ptMinTrackSize = {MulDiv(760, dpi, 96), MulDiv(520, dpi, 96)};
      return 0;
    }
    case kStoreAnswer:
      if (const auto result = std::move(store_result_)) {
        if (lparam == S_OK) {
          result->Success(flutter::EncodableValue(wparam > 0));
        } else {
          result->Error("store", std::to_string(lparam));
        }
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
