#ifndef RUNNER_DIAL_LINKS_H_
#define RUNNER_DIAL_LINKS_H_

#include <windows.h>
#include <string>

namespace dial_links {
constexpr wchar_t kWindowClass[] = L"Devswire.HelloApp.MainWindow";
constexpr ULONG_PTR kMessage = 0x4844544c;

inline bool IsTel(const std::string& text) {
  return text.size() > 4 && text.size() <= 512 &&
         _strnicmp(text.c_str(), "tel:", 4) == 0 &&
         text.find('\0') == std::string::npos;
}

// Advertise an option under Default Apps. Never change UserChoice.
inline void RegisterHandler() {
  wchar_t buffer[MAX_PATH];
  const DWORD n = GetModuleFileNameW(nullptr, buffer, MAX_PATH);
  if (!n || n >= MAX_PATH) return;
  const std::wstring exe = L"\"" + std::wstring(buffer) + L"\"";
  const std::wstring id = L"Devswire.HelloApp.Tel";
  const std::wstring base = L"Software\\Classes\\" + id;
  const std::wstring caps = L"Software\\Devswire\\HelloApp\\Capabilities";
  auto write = [](const std::wstring& key, const wchar_t* name,
                  const std::wstring& value) {
    return RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ,
        value.c_str(), static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t))) == ERROR_SUCCESS;
  };
  if (!write(base, nullptr, L"URL:Hello Devswire") ||
      !write(base, L"URL Protocol", L"") ||
      !write(base + L"\\DefaultIcon", nullptr, exe + L",0") ||
      !write(base + L"\\shell\\open\\command", nullptr, exe + L" \"%1\"") ||
      !write(caps, L"ApplicationName", L"Hello Devswire") ||
      !write(caps, L"ApplicationDescription", L"Open phone numbers in Hello Devswire") ||
      !write(caps, L"ApplicationIcon", exe + L",0") ||
      !write(caps + L"\\URLAssociations", L"tel", id) ||
      !write(L"Software\\RegisteredApplications", L"Hello Devswire", caps)) {
    OutputDebugStringW(L"Hello Devswire: unable to register TEL handler.");
  }
}
}  // namespace dial_links
#endif
