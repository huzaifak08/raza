#include "one_window.h"

#include <winrt/Windows.ApplicationModel.Activation.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.h>

namespace {

constexpr wchar_t kWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";  // win32_window.cpp
constexpr ULONG_PTR kLink = 0x52415a41;  // "RAZA", to know our own messages
constexpr size_t kLongestLink = 2000;

HWND FindOpenWindow() { return ::FindWindowW(kWindowClass, L"Raza"); }

}  // namespace

std::string LinkFromWindows(const std::vector<std::string>& arguments) {
  for (const std::string& argument : arguments) {
    if (argument.rfind("raza:", 0) == 0 || argument.rfind("https:", 0) == 0) return argument;
  }
  // Links to the website only come this way, and only in the version from the Store.
  try {
    namespace activation = winrt::Windows::ApplicationModel::Activation;
    const auto event = winrt::Windows::ApplicationModel::AppInstance::GetActivatedEventArgs();
    if (event && event.Kind() == activation::ActivationKind::Protocol) {
      const auto link = event.as<activation::IProtocolActivatedEventArgs>();
      return winrt::to_string(link.Uri().AbsoluteUri());
    }
  } catch (const winrt::hresult_error&) {
    // Not from the Store.
  }
  return "";
}

bool PassToOpenWindow(const std::string& link) {
  // Kept until the process ends. Says that a Raza is running, also while it has no window yet.
  ::CreateMutexW(nullptr, FALSE, L"Raza is open");
  const bool running = ::GetLastError() == ERROR_ALREADY_EXISTS;
  HWND window = FindOpenWindow();
  for (int i = 0; running && !window && i < 50; i++) {
    ::Sleep(100);
    window = FindOpenWindow();
  }
  if (!window) return false;

  DWORD process = 0;
  ::GetWindowThreadProcessId(window, &process);
  ::AllowSetForegroundWindow(process);
  COPYDATASTRUCT data{};
  data.dwData = kLink;
  data.cbData = static_cast<DWORD>(link.size());
  data.lpData = const_cast<char*>(link.data());
  DWORD_PTR taken = 0;
  // If that one hangs, a new window is better than nothing.
  return ::SendMessageTimeoutW(window, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
                               SMTO_ABORTIFHUNG, 5000, &taken) &&
         taken;
}

std::optional<std::string> LinkFromMessage(LPARAM lparam) {
  const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
  if (!data || data->dwData != kLink || data->cbData > kLongestLink) return std::nullopt;
  if (!data->lpData) return "";
  return std::string(static_cast<const char*>(data->lpData), data->cbData);
}
