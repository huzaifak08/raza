#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl_core.h>  // before winrt, so that it knows classic COM
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Services.Store.h>

#include <optional>
#include <string>
#include <thread>
#include <utility>

#include "clipboard.h"
#include "drawing.h"
#include "flutter/generated_plugin_registrant.h"
#include "one_window.h"
#include "sound.h"

namespace {
// wparam: how many updates the Store has. lparam: why it could not say.
constexpr UINT kStoreAnswer = WM_APP + 1;
// wparam: percent.
constexpr UINT kStoreProgress = WM_APP + 2;
// wparam: a StorePackageUpdateState. lparam: why it could not even start.
constexpr UINT kStoreInstalled = WM_APP + 3;

// wparam: whether a sound could be played.
constexpr UINT kSoundPlayed = WM_APP + 4;

constexpr int kMuteShortcut = 1;

namespace store = winrt::Windows::Services::Store;

// The running installation, to cancel it.
winrt::Windows::Foundation::IAsyncInfo store_install{nullptr};

// Has to start on the window's own thread, and co_await comes back to it.
winrt::fire_and_forget InstallStoreUpdate(HWND window) {
  WPARAM state = static_cast<WPARAM>(store::StorePackageUpdateState::OtherError);
  LPARAM error = S_OK;
  try {
    const auto context = store::StoreContext::GetDefault();
    winrt::check_hresult(context.as<IInitializeWithWindow>()->Initialize(window));
    const auto updates = co_await context.GetAppAndOptionalStorePackageUpdatesAsync();
    if (updates.Size() > 0) {
      // Opens the app again afterwards, if Windows allows it.
      RegisterApplicationRestart(nullptr, RESTART_NO_CRASH | RESTART_NO_HANG | RESTART_NO_REBOOT);
      const auto install = context.RequestDownloadAndInstallStorePackageUpdatesAsync(updates);
      store_install = install;
      install.Progress([window](const auto&, const store::StorePackageUpdateStatus& status) {
        PostMessage(window, kStoreProgress,
                    static_cast<WPARAM>(status.PackageDownloadProgress * 100), 0);
      });
      const auto result = co_await install;
      state = static_cast<WPARAM>(result.OverallState());
    }
  } catch (const winrt::hresult_canceled&) {
    state = static_cast<WPARAM>(store::StorePackageUpdateState::Canceled);
  } catch (const winrt::hresult_error& problem) {
    error = problem.code();
  }
  store_install = nullptr;
  UnregisterApplicationRestart();
  PostMessage(window, kStoreInstalled, state, error);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, const std::string& link)
    : project_(project), link_(link) {}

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
  island_ = std::make_unique<Island>(flutter_controller_->engine()->messenger(), GetHandle());
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "raza/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "hasStoreUpdate") {
      return FindStoreUpdate(std::move(result));
    }
    if (call.method_name() == "installStoreUpdate") {
      if (install_result_) {
        return result->Error("busy");
      }
      install_result_ = std::move(result);
      InstallStoreUpdate(GetHandle());
      return;
    }
    if (call.method_name() == "cancelStoreUpdate") {
      if (store_install) {
        store_install.Cancel();
      }
      return result->Success();
    }
    if (call.method_name() == "takeLink") {
      const std::string link = std::exchange(link_, "");
      return result->Success(flutter::EncodableValue(link));
    }
    if (call.method_name() == "clipboardFiles") {
      return result->Success(flutter::EncodableValue(ReadClipboardFiles(GetHandle())));
    }
    if (call.method_name() == "defaultSpeaker") {
      return result->Success(flutter::EncodableValue(DefaultSpeaker()));
    }
    if (call.method_name() == "playSound") {
      const auto* given = std::get_if<flutter::EncodableMap>(call.arguments());
      if (!given) {
        return result->Error("arguments");
      }
      std::thread([file = Wide(Get<std::string>(*given, "file", "")),
                   speaker = Get<std::string>(*given, "speaker", ""), window = GetHandle()] {
        winrt::init_apartment();
        const bool played = PlaySoundFile(file, speaker);
        PostMessage(window, kSoundPlayed, played, 0);
      }).detach();
      return result->Success();
    }
    const bool* on = std::get_if<bool>(call.arguments());
    if (on && call.method_name() == "muteShortcut") {
      return result->Success(flutter::EncodableValue(SetMuteShortcut(*on)));
    }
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

bool FlutterWindow::SetMuteShortcut(bool on) {
  UnregisterHotKey(GetHandle(), kMuteShortcut);
  return on && RegisterHotKey(GetHandle(), kMuteShortcut, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 'M');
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
      const auto context = store::StoreContext::GetDefault();
      updates = context.GetAppAndOptionalStorePackageUpdatesAsync().get().Size();
    } catch (const winrt::hresult_error& problem) {
      error = problem.code();
    }
    PostMessage(window, kStoreAnswer, updates, error);
  }).detach();
}

void FlutterWindow::OnDestroy() {
  store_result_ = nullptr;
  install_result_ = nullptr;
  store_install = nullptr;
  window_channel_ = nullptr;
  island_ = nullptr;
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
  if (island_ && (message == WM_ACTIVATEAPP || message == WM_SIZE)) {
    island_->OnAppWindow(message, wparam);
  }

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
    case WM_COPYDATA:  // Raza was opened again, perhaps with a link
      if (const auto link = LinkFromMessage(lparam)) {
        if (IsIconic(hwnd)) {
          ShowWindow(hwnd, SW_RESTORE);
        }
        SetForegroundWindow(hwnd);
        if (!link->empty()) {
          link_ = *link;
          if (window_channel_) {
            window_channel_->InvokeMethod("link", nullptr);
          }
        }
        return TRUE;
      }
      break;
    case WM_HOTKEY:
      if (wparam == kMuteShortcut && window_channel_) {
        window_channel_->InvokeMethod("mute", nullptr);
      }
      return 0;
    case kSoundPlayed:
      if (window_channel_) {
        window_channel_->InvokeMethod("soundPlayed",
                                      std::make_unique<flutter::EncodableValue>(wparam != 0));
      }
      return 0;
    case kStoreProgress:
      if (install_result_ && window_channel_) {
        window_channel_->InvokeMethod(
            "storeProgress",
            std::make_unique<flutter::EncodableValue>(static_cast<int32_t>(wparam)));
      }
      return 0;
    case kStoreInstalled:
      if (const auto result = std::move(install_result_)) {
        if (lparam == S_OK) {
          result->Success(flutter::EncodableValue(static_cast<int32_t>(wparam)));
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
