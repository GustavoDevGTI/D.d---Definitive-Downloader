#include "link_notice.h"

#include <windows.h>
#include <mmsystem.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.UI.Notifications.h>

#include <chrono>
#include <memory>
#include <string>

namespace {

constexpr wchar_t kAppId[] = L"DefinitiveDownloader.App";
constexpr wchar_t kTag[] = L"link";
constexpr wchar_t kGroup[] = L"capture";
constexpr size_t kMaxText = 300;

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;

std::wstring Wide(const std::string& text) {
  if (text.empty()) return L"";
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                       static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size > 0 ? size : 0, L'\0');
  if (size > 0) {
    MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), size);
  }
  if (wide.size() > kMaxText) wide.resize(kMaxText);
  return wide;
}

std::wstring Escape(const std::wstring& text) {
  std::wstring out;
  for (const wchar_t c : text) {
    switch (c) {
      case L'&': out += L"&amp;"; break;
      case L'<': out += L"&lt;"; break;
      case L'>': out += L"&gt;"; break;
      case L'"': out += L"&quot;"; break;
      case L'\'': out += L"&apos;"; break;
      default:
        if (c >= 0x20) out += c;
    }
  }
  return out;
}

std::wstring AppFolder() {
  wchar_t buffer[MAX_PATH * 2];
  const DWORD length = GetModuleFileNameW(nullptr, buffer, MAX_PATH * 2);
  std::wstring path(buffer, length);
  const size_t slash = path.find_last_of(L"\\/");
  return slash == std::wstring::npos ? L"" : path.substr(0, slash + 1);
}

std::wstring Asset(const wchar_t* relative) {
  return AppFolder() + L"data\\flutter_assets\\" + relative;
}

void SetValue(HKEY key, const wchar_t* name, const std::wstring& value) {
  RegSetValueExW(key, name, 0, REG_SZ,
                 reinterpret_cast<const BYTE*>(value.c_str()),
                 static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

// Unpackaged apps show notifications under a name registered for the user.
bool Register() {
  static bool registered = false;
  if (registered) return true;
  const std::wstring path = std::wstring(L"Software\\Classes\\AppUserModelId\\") + kAppId;
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, path.c_str(), 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  SetValue(key, L"DisplayName", L"Definitive Downloader");
  SetValue(key, L"IconUri", Asset(L"assets\\brand\\dd-mark-primary.png"));
  RegCloseKey(key);
  registered = true;
  return true;
}

void PlayChime() {
  const std::wstring sound = Asset(L"assets\\sounds\\link_notice.wav");
  PlaySoundW(sound.c_str(), nullptr, SND_FILENAME | SND_ASYNC | SND_NODEFAULT);
}

bool ShowNotice(const std::wstring& title, const std::wstring& body) {
  using namespace winrt::Windows::UI::Notifications;
  using winrt::Windows::Data::Xml::Dom::XmlDocument;
  if (!Register()) return false;
  try {
    XmlDocument document;
    document.LoadXml(
        L"<toast duration=\"short\"><visual><binding template=\"ToastGeneric\">"
        L"<text>" + Escape(title) + L"</text><text>" + Escape(body) +
        L"</text></binding></visual><audio silent=\"true\"/></toast>");
    ToastNotification toast(document);
    toast.Tag(kTag);
    toast.Group(kGroup);
    toast.ExpirationTime(winrt::clock::now() + std::chrono::minutes(1));
    // The next link replaces the previous notice instead of piling up.
    try {
      ToastNotificationManager::History().Remove(kTag, kGroup, kAppId);
    } catch (...) {
    }
    ToastNotificationManager::CreateToastNotifier(kAppId).Show(toast);
    return true;
  } catch (...) {
    return false;
  }
}

std::string Text(const flutter::EncodableMap& map, const char* name) {
  const auto found = map.find(flutter::EncodableValue(name));
  if (found == map.end()) return "";
  const auto* value = std::get_if<std::string>(&found->second);
  return value == nullptr ? "" : *value;
}

}  // namespace

void RegisterLinkNotice(flutter::BinaryMessenger* messenger) {
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "br.com.definitivedownloader/notice",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "linkReceived") {
          result->NotImplemented();
          return;
        }
        const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
        if (arguments == nullptr) {
          result->Error("arguments", "Aviso inválido.");
          return;
        }
        const auto sound = arguments->find(flutter::EncodableValue("sound"));
        const bool chime = sound == arguments->end() ||
                           std::get_if<bool>(&sound->second) == nullptr ||
                           std::get<bool>(sound->second);
        if (chime) PlayChime();
        const bool shown = ShowNotice(Wide(Text(*arguments, "title")),
                                      Wide(Text(*arguments, "body")));
        result->Success(flutter::EncodableValue(shown));
      });
}
