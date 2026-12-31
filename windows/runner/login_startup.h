#ifndef RUNNER_LOGIN_STARTUP_H_
#define RUNNER_LOGIN_STARTUP_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <wrl/client.h>

#include <string>

// A visible shortcut in the current user's Startup folder, controlled by Settings.
inline HRESULT LoginShortcut(const bool* enable, bool* active) {
  PWSTR folder = nullptr;
  HRESULT hr = SHGetKnownFolderPath(FOLDERID_Startup, 0, nullptr, &folder);
  if (FAILED(hr)) return hr;
  const std::wstring path = std::wstring(folder) + L"\\Hello Devswire.lnk";
  CoTaskMemFree(folder);
  *active = GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
  if (!*active && GetLastError() != ERROR_FILE_NOT_FOUND) {
    return HRESULT_FROM_WIN32(GetLastError());
  }
  if (!enable) return S_OK;
  if (!*enable) {
    if (*active && !DeleteFileW(path.c_str())) return HRESULT_FROM_WIN32(GetLastError());
    *active = false;
    return S_OK;
  }
  wchar_t exe[MAX_PATH];
  DWORD length = GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return E_FAIL;
  Microsoft::WRL::ComPtr<IShellLinkW> link;
  hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                        IID_PPV_ARGS(link.GetAddressOf()));
  if (FAILED(hr)) return hr;
  hr = link->SetPath(exe);
  if (FAILED(hr)) return hr;
  hr = link->SetArguments(L"--background");
  if (FAILED(hr)) return hr;
  Microsoft::WRL::ComPtr<IPersistFile> file;
  hr = link.As(&file);
  if (FAILED(hr)) return hr;
  hr = file->Save(path.c_str(), TRUE);
  if (SUCCEEDED(hr)) *active = true;
  return hr;
}

inline void RegisterLoginStartup(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "hello/windows", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "launchAtLogin") {
      result->NotImplemented();
      return;
    }
    bool active = false;
    if (FAILED(LoginShortcut(std::get_if<bool>(call.arguments()), &active))) {
      result->Error("login_item", "Unable to access the Startup folder.");
      return;
    }
    result->Success(flutter::EncodableValue(std::string(active ? "enabled" : "disabled")));
  });
}
#endif
