#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

struct ScopedHandle {
  HANDLE handle = nullptr;
  ~ScopedHandle() {
    if (handle != nullptr) {
      ::CloseHandle(handle);
    }
  }
};

HWND FindExistingLekisWindow() {
  HWND found = nullptr;
  ::EnumWindows(
      [](HWND hwnd, LPARAM lparam) -> BOOL {
        if (::GetPropW(hwnd, kSingleInstanceWindowProp) != nullptr) {
          *reinterpret_cast<HWND*>(lparam) = hwnd;
          return FALSE;
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&found));
  return found;
}

WPARAM ParseWakeAction(const std::vector<std::string>& args) {
  for (const auto& arg : args) {
    if (arg == "--action=play_pause") return kWakeActionPlayPause;
    if (arg == "--action=next") return kWakeActionNext;
    if (arg == "--action=fullscreen") return kWakeActionFullscreen;
  }
  return kWakeActionFocus;
}

std::string JoinOpenFileArguments(const std::vector<std::string>& args) {
  std::string joined;
  for (const auto& arg : args) {
    if (arg.empty() || arg[0] == '-') continue;
    if (!joined.empty()) joined.push_back('\n');
    joined += arg;
  }
  return joined;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Enforce a single Windows instance so a tray-minimized copy cannot coexist
  // with a second launch and lock DLLs during in-app updates. Secondary
  // launches wake the existing window (or forward Jump List playback actions).
  ScopedHandle single_instance_mutex{
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName)};
  if (single_instance_mutex.handle != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = nullptr;
    for (int attempt = 0; attempt < 15 && existing == nullptr; ++attempt) {
      existing = FindExistingLekisWindow();
      if (existing == nullptr) {
        ::Sleep(100);
      }
    }
    if (existing != nullptr) {
      DWORD existing_pid = 0;
      ::GetWindowThreadProcessId(existing, &existing_pid);
      if (existing_pid != 0) {
        ::AllowSetForegroundWindow(existing_pid);
      }
      const std::string open_files_payload =
          JoinOpenFileArguments(command_line_arguments);
      if (!open_files_payload.empty()) {
        COPYDATASTRUCT cds = {};
        cds.dwData = kCopyDataOpenFiles;
        cds.cbData = static_cast<DWORD>(open_files_payload.size());
        cds.lpData = const_cast<char*>(open_files_payload.data());
        ::SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                              reinterpret_cast<LPARAM>(&cds), SMTO_ABORTIFHUNG,
                              3000, nullptr);
      }
      UINT wake_msg = ::RegisterWindowMessageW(kSingleInstanceWakeMsgName);
      if (wake_msg != 0) {
        const WPARAM action = open_files_payload.empty()
                                  ? ParseWakeAction(command_line_arguments)
                                  : kWakeActionFocus;
        ::SendMessageTimeoutW(existing, wake_msg, action, 0, SMTO_ABORTIFHUNG,
                              2000, nullptr);
      }
    }
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // Skia, not Impeller, on Windows. Impeller keeps device-sized GPU surfaces
  // alive for every live gradient, blur and shader: a full-window blurred
  // cover plus the palette gradient cost over a gigabyte of private bytes on
  // Now Playing (flutter#196198), and it also crashed intermittently inside
  // the Intel driver on the reference machine. Revisit when those gradient
  // fixes reach a stable release.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 820);
  const bool is_chinese_ui =
      PRIMARYLANGID(::GetUserDefaultUILanguage()) == LANG_CHINESE;
  const wchar_t* window_title =
      is_chinese_ui ? L"\u6708\u5154\u97f3\u4e50" : L"Lekis Music";
  if (!window.Create(window_title, origin, size)) {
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
