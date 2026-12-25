#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shobjidl.h>

#include <memory>
#include <optional>
#include <string>

#include "win32_window.h"

// Single-instance coordination primitives shared between main.cpp and
// FlutterWindow. Debug builds use a separate suffix so `flutter run` can
// coexist with an installed Release instance.
#ifdef _DEBUG
inline constexpr const wchar_t* kSingleInstanceMutexName =
    L"Local\\dev.lekis.music.SingleInstance.Debug";
inline constexpr const wchar_t* kSingleInstanceWindowProp =
    L"dev.lekis.music.MainWindow.Debug";
inline constexpr const wchar_t* kSingleInstanceWakeMsgName =
    L"dev.lekis.music.WakeInstance.Debug";
#else
inline constexpr const wchar_t* kSingleInstanceMutexName =
    L"Local\\dev.lekis.music.SingleInstance";
inline constexpr const wchar_t* kSingleInstanceWindowProp =
    L"dev.lekis.music.MainWindow";
inline constexpr const wchar_t* kSingleInstanceWakeMsgName =
    L"dev.lekis.music.WakeInstance";
#endif

inline constexpr WPARAM kWakeActionFocus = 0;
inline constexpr WPARAM kWakeActionPlayPause = 1;
inline constexpr WPARAM kWakeActionNext = 2;
inline constexpr WPARAM kWakeActionFullscreen = 3;

// WM_COPYDATA identifier for forwarding UTF-8 newline-delimited audio file
// paths from a secondary launch (Explorer double-click / Open With).
inline constexpr ULONG_PTR kCopyDataOpenFiles = 0x4C4B4F46u;

// A window that hosts the Flutter view plus Windows desktop integrations
// (dark title bar, drag-and-drop, taskbar thumbnail toolbar & jump list).
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "lekis/window": title bar, compact window, taskbar transport state.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // "lekis/drop": forwards WM_DROPFILES paths to Dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      drop_channel_;

  // "dev.lekis/open_audio": forwards Explorer Open-With files & registers
  // per-user Windows audio file associations.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      open_audio_channel_;

  std::optional<bool> dark_caption_;

  // Registered message sent by secondary launches to wake this window or
  // forward a Windows Jump List action.
  UINT wake_instance_msg_ = 0;

  // Windows Taskbar thumbnail toolbar (ITaskbarList3, PTF-01).
  UINT taskbar_created_msg_ = 0;
  ITaskbarList3* taskbar_list_ = nullptr;
  bool taskbar_buttons_added_ = false;
  bool is_playing_ = false;
  HICON icon_prev_ = nullptr;
  HICON icon_play_ = nullptr;
  HICON icon_pause_ = nullptr;
  HICON icon_next_ = nullptr;
  std::wstring tip_previous_ = L"Previous";
  std::wstring tip_play_ = L"Play";
  std::wstring tip_pause_ = L"Pause";
  std::wstring tip_next_ = L"Next";
  std::wstring jump_play_pause_ = L"Play / Pause";
  std::wstring jump_next_ = L"Next Track";
  std::wstring jump_fullscreen_ = L"Now Playing Stage";

  void ApplyCaptionTheme();
  void InitTaskbarToolbar();
  void UpdateTaskbarToolbar(bool all_buttons = false);
  void DestroyTaskbarIcons();
  void InstallJumpList();
  flutter::EncodableMap QueryPowerStatus() const;
  void HandleDropFiles(HDROP hdrop);
  void HandleCopyDataOpenFiles(const COPYDATASTRUCT* cds);
  bool RegisterAudioFileAssociations();
  bool OpenWindowsDefaultAppsSettings();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
