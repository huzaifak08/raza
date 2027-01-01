#include "clipboard.h"

#include <shellapi.h>

#include <cstdint>
#include <string>
#include <vector>

#include "drawing.h"
#include "utils.h"

namespace {
using Bytes = std::vector<uint8_t>;

Bytes Copy(HGLOBAL memory) {
  const auto* data = static_cast<const uint8_t*>(::GlobalLock(memory));
  if (!data) {
    return {};
  }
  Bytes bytes(data, data + ::GlobalSize(memory));
  ::GlobalUnlock(memory);
  return bytes;
}

Bytes ToPng(HBITMAP picture) {
  Bytes png;
  ULONG_PTR gdiplus = 0;
  Gdiplus::GdiplusStartupInput input;
  if (Gdiplus::GdiplusStartup(&gdiplus, &input, nullptr) != Gdiplus::Ok) {
    return png;
  }
  IStream* stream = nullptr;
  if (SUCCEEDED(::CreateStreamOnHGlobal(nullptr, TRUE, &stream))) {
    // Windows' own PNG encoder.
    const CLSID encoder = {
        0x557cf406, 0x1a04, 0x11d3, {0x9a, 0x73, 0x00, 0x00, 0xf8, 0x1e, 0xf3, 0x2e}};
    bool saved = false;
    {
      Gdiplus::Bitmap bitmap(picture, nullptr);
      saved = bitmap.Save(stream, &encoder, nullptr) == Gdiplus::Ok;
    }
    HGLOBAL memory = nullptr;
    STATSTG about{};
    if (saved && SUCCEEDED(::GetHGlobalFromStream(stream, &memory)) &&
        SUCCEEDED(stream->Stat(&about, STATFLAG_NONAME))) {
      png = Copy(memory);
      // The memory can be larger than what was written.
      if (about.cbSize.QuadPart < png.size()) {
        png.resize(static_cast<size_t>(about.cbSize.QuadPart));
      }
    }
    stream->Release();
  }
  Gdiplus::GdiplusShutdown(gdiplus);
  return png;
}
}  // namespace

flutter::EncodableMap ReadClipboardFiles(HWND window) {
  flutter::EncodableMap found;
  // Another app, such as a clipboard manager, may be reading it right now.
  for (int tries = 1; !::OpenClipboard(window); tries++) {
    if (tries == 10) {
      found[flutter::EncodableValue("error")] =
          flutter::EncodableValue(static_cast<int32_t>(::GetLastError()));
      return found;
    }
    ::Sleep(20);
  }
  if (auto drop = static_cast<HDROP>(::GetClipboardData(CF_HDROP))) {
    flutter::EncodableList paths;
    const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; i++) {
      std::wstring path(::DragQueryFileW(drop, i, nullptr, 0) + 1, L'\0');
      ::DragQueryFileW(drop, i, path.data(), static_cast<UINT>(path.size()));
      paths.emplace_back(Utf8FromUtf16(path.c_str()));
    }
    found[flutter::EncodableValue("paths")] = flutter::EncodableValue(paths);
  } else if (!::IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    Bytes png;
    // Browsers also copy the picture as it is.
    if (HANDLE data = ::GetClipboardData(::RegisterClipboardFormatW(L"PNG"))) {
      png = Copy(data);
    } else if (HANDLE bitmap = ::GetClipboardData(CF_BITMAP)) {
      png = ToPng(static_cast<HBITMAP>(bitmap));
    }
    found[flutter::EncodableValue("png")] = flutter::EncodableValue(png);
  }
  ::CloseClipboard();
  return found;
}
