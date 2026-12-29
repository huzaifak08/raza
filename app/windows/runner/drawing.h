#ifndef RUNNER_DRAWING_H_
#define RUNNER_DRAWING_H_

// What the windows that are drawn without Flutter share: the cursors and the island.

#include <flutter/encodable_value.h>
#include <objidl.h>
#include <windows.h>

#include <algorithm>
#include <string>

// GDI+ needs min and max, which NOMINMAX removes.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#include <gdiplus.h>

// Newer than some versions of the Windows SDK.
inline constexpr DWORD kExcludeFromCapture = 0x00000011;  // WDA_EXCLUDEFROMCAPTURE

inline std::wstring Wide(const std::string& text) {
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

// An empty bitmap with transparency, as UpdateLayeredWindow wants it.
inline HBITMAP CreateBitmap32(SIZE size, void** pixels) {
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = size.cx;
  info.bmiHeader.biHeight = -size.cy;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  return ::CreateDIBSection(nullptr, &info, DIB_RGB_COLORS, pixels, nullptr, 0);
}

inline void AddRoundedBox(Gdiplus::GraphicsPath& path, const Gdiplus::RectF& box, float radius) {
  const float d = radius * 2;
  path.AddArc(box.X, box.Y, d, d, 180, 90);
  path.AddArc(box.GetRight() - d, box.Y, d, d, 270, 90);
  path.AddArc(box.GetRight() - d, box.GetBottom() - d, d, d, 0, 90);
  path.AddArc(box.X, box.GetBottom() - d, d, d, 90, 90);
  path.CloseFigure();
}

#endif  // RUNNER_DRAWING_H_
