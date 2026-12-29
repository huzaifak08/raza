#include "sound.h"

#include <windows.h>

#include <mmdeviceapi.h>
#include <mmsystem.h>
#include <winrt/base.h>

#include <cstring>
#include <fstream>
#include <iterator>
#include <vector>

#include "drawing.h"

namespace {

// From mmddk.h, which is only for drivers: the id that the rest of Windows uses for a speaker.
constexpr UINT kQueryIdSize = 0x0800 + 18;
constexpr UINT kQueryId = 0x0800 + 17;

// The files are our own (sounds/), so they always start with the same 44 bytes.
constexpr size_t kHeader = 44;

UINT FindSpeaker(const std::wstring& id) {
  for (UINT i = 0; !id.empty() && i < ::waveOutGetNumDevs(); i++) {
    const auto device = reinterpret_cast<HWAVEOUT>(static_cast<UINT_PTR>(i));
    ULONG size = 0;
    if (::waveOutMessage(device, kQueryIdSize, reinterpret_cast<DWORD_PTR>(&size), 0) !=
            MMSYSERR_NOERROR ||
        size == 0) {
      continue;
    }
    std::vector<wchar_t> found(size / sizeof(wchar_t) + 1);
    if (::waveOutMessage(device, kQueryId, reinterpret_cast<DWORD_PTR>(found.data()), size) ==
            MMSYSERR_NOERROR &&
        id == found.data()) {
      return i;
    }
  }
  return WAVE_MAPPER;
}

}  // namespace

std::string DefaultSpeaker() {
  winrt::com_ptr<IMMDeviceEnumerator> devices;
  winrt::com_ptr<IMMDevice> device;
  LPWSTR id = nullptr;
  if (FAILED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(devices.put()))) ||
      FAILED(devices->GetDefaultAudioEndpoint(eRender, eCommunications, device.put())) ||
      FAILED(device->GetId(&id))) {
    return "";
  }
  const std::string text = winrt::to_string(id);
  ::CoTaskMemFree(id);
  return text;
}

bool PlaySoundFile(const std::wstring& file, const std::string& speaker) {
  std::ifstream input(file.c_str(), std::ios::binary);
  std::vector<char> sound((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>());
  if (sound.size() <= kHeader) return false;
  WAVEFORMATEX format{};
  std::memcpy(&format, sound.data() + 20, 16);

  UINT device = FindSpeaker(Wide(speaker));
  if (device == WAVE_MAPPER) device = FindSpeaker(Wide(DefaultSpeaker()));
  const HANDLE done = ::CreateEventW(nullptr, FALSE, FALSE, nullptr);
  HWAVEOUT out = nullptr;
  if (::waveOutOpen(&out, device, &format, reinterpret_cast<DWORD_PTR>(done), 0, CALLBACK_EVENT) !=
      MMSYSERR_NOERROR) {
    ::CloseHandle(done);
    return false;
  }
  WAVEHDR header{};
  header.lpData = sound.data() + kHeader;
  header.dwBufferLength = static_cast<DWORD>(sound.size() - kHeader);
  bool played = ::waveOutPrepareHeader(out, &header, sizeof(header)) == MMSYSERR_NOERROR &&
                ::waveOutWrite(out, &header, sizeof(header)) == MMSYSERR_NOERROR;
  // Opening signals it too. Never waits forever, for example if the speaker is unplugged.
  for (int i = 0; played && !(header.dwFlags & WHDR_DONE); i++) {
    ::WaitForSingleObject(done, 100);
    if (i > 50) played = false;
  }
  ::waveOutReset(out);
  ::waveOutUnprepareHeader(out, &header, sizeof(header));
  ::waveOutClose(out);
  ::CloseHandle(done);
  return played;
}
