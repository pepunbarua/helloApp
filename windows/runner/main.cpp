#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"
#include "dial_links.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  for (auto& arg : command_line_arguments) {
    if (!dial_links::IsTel(arg)) continue;
    if (HWND existing = FindWindowW(dial_links::kWindowClass, nullptr)) {
      COPYDATASTRUCT data{dial_links::kMessage, static_cast<DWORD>(arg.size()), &arg[0]};
      DWORD_PTR received = 0;
      DWORD process = 0;
      GetWindowThreadProcessId(existing, &process);
      if (process) AllowSetForegroundWindow(process);
      if (SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                              reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                              3000, &received) && received) {
        CoUninitialize();
        return EXIT_SUCCESS;
      }
    }
    break;
  }
  dial_links::RegisterHandler();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(396, 704);
  if (!window.Create(L"Hello Devswire", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
