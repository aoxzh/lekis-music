#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <propkey.h>
#include <propvarutil.h>
#include <shellapi.h>
#include <shlobj.h>

#include <algorithm>
#include <array>
#include <cwchar>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

namespace {

constexpr UINT kThumbBtnPrev = 4001;
constexpr UINT kThumbBtnPlayPause = 4002;
constexpr UINT kThumbBtnNext = 4003;

constexpr std::array<const wchar_t*, 17> kAudioFileExtensions = {
    L".mp3",  L".flac", L".m4a",  L".aac", L".wav", L".ogg",
    L".opus", L".aiff", L".aif",  L".ape", L".wv",  L".tta",
    L".dsf",  L".dff",  L".wma",  L".mka", L".caf",
};

bool WriteHkcuString(const std::wstring& subkey, const wchar_t* value_name,
                     const std::wstring& data) {
  HKEY key = nullptr;
  LONG rc = ::RegCreateKeyExW(HKEY_CURRENT_USER, subkey.c_str(), 0, nullptr,
                              REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr,
                              &key, nullptr);
  if (rc != ERROR_SUCCESS || key == nullptr) return false;
  const DWORD bytes =
      static_cast<DWORD>((data.size() + 1) * sizeof(wchar_t));
  rc = ::RegSetValueExW(key, value_name, 0, REG_SZ,
                        reinterpret_cast<const BYTE*>(data.c_str()), bytes);
  ::RegCloseKey(key);
  return rc == ERROR_SUCCESS;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  int len = ::WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                  static_cast<int>(wide.size()), nullptr, 0,
                                  nullptr, nullptr);
  if (len <= 0) return {};
  std::string utf8(static_cast<size_t>(len), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                        utf8.data(), len, nullptr, nullptr);
  return utf8;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return {};
  std::wstring wide(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), wide.data(), len);
  return wide;
}

template <size_t N>
void CopyThumbTip(wchar_t (&dest)[N], const std::wstring& src) {
  ::wcsncpy_s(dest, N, src.c_str(), _TRUNCATE);
}

// Synthesizes crisp 16x16 white monochrome transport icons for the Windows
// Taskbar thumbnail toolbar (zero external .ico resource files required).
HICON CreateTransportIcon(int kind) {
  constexpr int kSize = 16;
  BITMAPV5HEADER bi = {};
  bi.bV5Size = sizeof(BITMAPV5HEADER);
  bi.bV5Width = kSize;
  bi.bV5Height = -kSize;
  bi.bV5Planes = 1;
  bi.bV5BitCount = 32;
  bi.bV5Compression = BI_BITFIELDS;
  bi.bV5RedMask = 0x00FF0000;
  bi.bV5GreenMask = 0x0000FF00;
  bi.bV5BlueMask = 0x000000FF;
  bi.bV5AlphaMask = 0xFF000000;

  void* bits = nullptr;
  HDC screen_dc = ::GetDC(nullptr);
  HBITMAP color_bmp = ::CreateDIBSection(
      screen_dc, reinterpret_cast<BITMAPINFO*>(&bi), DIB_RGB_COLORS, &bits,
      nullptr, 0);
  ::ReleaseDC(nullptr, screen_dc);
  if (!color_bmp || !bits) {
    if (color_bmp) ::DeleteObject(color_bmp);
    return nullptr;
  }

  auto* px = static_cast<uint32_t*>(bits);
  std::fill(px, px + kSize * kSize, 0x00000000u);
  auto set_px = [&](int x, int y) {
    if (x >= 0 && x < kSize && y >= 0 && y < kSize) {
      px[y * kSize + x] = 0xFFFFFFFFu;
    }
  };
  auto fill_rect = [&](int x0, int y0, int w, int h) {
    for (int y = y0; y < y0 + h; ++y) {
      for (int x = x0; x < x0 + w; ++x) set_px(x, y);
    }
  };
  auto fill_tri_right = [&](int x0, int w) {
    for (int dx = 0; dx < w; ++dx) {
      int half = ((w - 1 - dx) * 5) / std::max(w - 1, 1);
      for (int y = 8 - half; y <= 8 + half; ++y) set_px(x0 + dx, y);
    }
  };
  auto fill_tri_left = [&](int x_right, int w) {
    for (int dx = 0; dx < w; ++dx) {
      int half = ((w - 1 - dx) * 5) / std::max(w - 1, 1);
      for (int y = 8 - half; y <= 8 + half; ++y) set_px(x_right - dx, y);
    }
  };

  if (kind == 0) {
    // Previous: |<
    fill_rect(3, 3, 2, 10);
    fill_tri_left(12, 7);
  } else if (kind == 1) {
    // Play: >
    fill_tri_right(5, 8);
  } else if (kind == 2) {
    // Pause: ||
    fill_rect(4, 3, 3, 10);
    fill_rect(9, 3, 3, 10);
  } else {
    // Next: >|
    fill_tri_right(3, 7);
    fill_rect(11, 3, 2, 10);
  }

  HBITMAP mask_bmp = ::CreateBitmap(kSize, kSize, 1, 1, nullptr);
  ICONINFO ii = {};
  ii.fIcon = TRUE;
  ii.hbmMask = mask_bmp;
  ii.hbmColor = color_bmp;
  HICON icon = ::CreateIconIndirect(&ii);
  ::DeleteObject(color_bmp);
  if (mask_bmp) ::DeleteObject(mask_bmp);
  return icon;
}

IShellLinkW* CreateJumpTask(const wchar_t* exe_path, const wchar_t* args,
                            const wchar_t* title) {
  IShellLinkW* link = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&link)))) {
    return nullptr;
  }
  link->SetPath(exe_path);
  link->SetArguments(args);
  link->SetIconLocation(exe_path, 0);
  IPropertyStore* props = nullptr;
  if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&props)))) {
    PROPVARIANT pv;
    if (SUCCEEDED(::InitPropVariantFromString(title, &pv))) {
      props->SetValue(PKEY_Title, pv);
      props->Commit();
      ::PropVariantClear(&pv);
    }
    props->Release();
  }
  return link;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  DestroyTaskbarIcons();
  if (taskbar_list_) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Enable native Win32 drag-and-drop for audio files & folders, and tag the
  // window so secondary launches can locate and wake it even when hidden to tray.
  wake_instance_msg_ = ::RegisterWindowMessageW(kSingleInstanceWakeMsgName);
  if (HWND hwnd = GetHandle(); hwnd != nullptr) {
    ::DragAcceptFiles(hwnd, TRUE);
    ::SetPropW(hwnd, kSingleInstanceWindowProp, reinterpret_cast<HANDLE>(1));
  }
  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarButtonCreated");
  InstallJumpList();

  drop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "lekis/drop",
          &flutter::StandardMethodCodec::GetInstance());

  open_audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "dev.lekis/open_audio",
          &flutter::StandardMethodCodec::GetInstance());
  open_audio_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "getInitialFiles") {
          result->Success(flutter::EncodableValue(flutter::EncodableList{}));
          return;
        }
        if (call.method_name() == "registerAudioAssociations") {
          result->Success(
              flutter::EncodableValue(RegisterAudioFileAssociations()));
          return;
        }
        if (call.method_name() == "openDefaultAppsSettings") {
          result->Success(
              flutter::EncodableValue(OpenWindowsDefaultAppsSettings()));
          return;
        }
        result->NotImplemented();
      });

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "lekis/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setCompactWindow") {
          const auto* compact = std::get_if<bool>(call.arguments());
          if (compact == nullptr) {
            result->Error("bad-args", "expected a bool");
            return;
          }
          SetCompact(*compact);
          result->Success();
          return;
        }
        if (call.method_name() == "setWindowTitle") {
          const auto* title = std::get_if<std::string>(call.arguments());
          if (title == nullptr || title->empty()) {
            result->Error("bad-args", "expected a non-empty string");
            return;
          }
          std::wstring wide = Utf8ToWide(*title);
          if (!wide.empty()) {
            if (HWND hwnd = GetHandle(); hwnd != nullptr) {
              ::SetWindowTextW(hwnd, wide.c_str());
            }
          }
          result->Success();
          return;
        }
        if (call.method_name() == "setTaskbarLabels") {
          const auto* map =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (map == nullptr) {
            result->Error("bad-args", "expected a map");
            return;
          }
          auto read_label = [&](const char* key, std::wstring& target) {
            auto it = map->find(flutter::EncodableValue(std::string(key)));
            if (it == map->end()) return;
            const auto* val = std::get_if<std::string>(&it->second);
            if (val == nullptr || val->empty()) return;
            std::wstring wide = Utf8ToWide(*val);
            if (!wide.empty()) target = std::move(wide);
          };
          read_label("previous", tip_previous_);
          read_label("play", tip_play_);
          read_label("pause", tip_pause_);
          read_label("next", tip_next_);
          read_label("jumpPlayPause", jump_play_pause_);
          read_label("jumpNext", jump_next_);
          read_label("jumpFullscreen", jump_fullscreen_);
          UpdateTaskbarToolbar(/*all_buttons=*/true);
          InstallJumpList();
          result->Success();
          return;
        }
        if (call.method_name() == "getPowerStatus") {
          result->Success(flutter::EncodableValue(QueryPowerStatus()));
          return;
        }
        if (call.method_name() == "updateTaskbarTransport") {
          const auto* playing = std::get_if<bool>(call.arguments());
          if (playing != nullptr) {
            is_playing_ = *playing;
            UpdateTaskbarToolbar();
          }
          result->Success();
          return;
        }
        if (call.method_name() != "setDarkCaption") {
          result->NotImplemented();
          return;
        }
        const auto* dark = std::get_if<bool>(call.arguments());
        if (dark == nullptr) {
          result->Error("bad-args", "expected a bool");
          return;
        }
        dark_caption_ = *dark;
        ApplyCaptionTheme();
        result->Success();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::ApplyCaptionTheme() {
  HWND window = GetHandle();
  if (!dark_caption_ || window == nullptr) return;
  BOOL dark = *dark_caption_ ? TRUE : FALSE;
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark,
                        sizeof(dark));
}

void FlutterWindow::DestroyTaskbarIcons() {
  if (icon_prev_) ::DestroyIcon(icon_prev_);
  if (icon_play_) ::DestroyIcon(icon_play_);
  if (icon_pause_) ::DestroyIcon(icon_pause_);
  if (icon_next_) ::DestroyIcon(icon_next_);
  icon_prev_ = icon_play_ = icon_pause_ = icon_next_ = nullptr;
}

void FlutterWindow::InitTaskbarToolbar() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  if (!taskbar_list_) {
    if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(&taskbar_list_)))) {
      return;
    }
    if (FAILED(taskbar_list_->HrInit())) {
      taskbar_list_->Release();
      taskbar_list_ = nullptr;
      return;
    }
  }
  if (!icon_prev_) {
    icon_prev_ = CreateTransportIcon(0);
    icon_play_ = CreateTransportIcon(1);
    icon_pause_ = CreateTransportIcon(2);
    icon_next_ = CreateTransportIcon(3);
  }
  THUMBBUTTON buttons[3] = {};
  buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[0].iId = kThumbBtnPrev;
  buttons[0].hIcon = icon_prev_;
  CopyThumbTip(buttons[0].szTip, tip_previous_);
  buttons[0].dwFlags = THBF_ENABLED;

  buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[1].iId = kThumbBtnPlayPause;
  buttons[1].hIcon = is_playing_ ? icon_pause_ : icon_play_;
  CopyThumbTip(buttons[1].szTip, is_playing_ ? tip_pause_ : tip_play_);
  buttons[1].dwFlags = THBF_ENABLED;

  buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  buttons[2].iId = kThumbBtnNext;
  buttons[2].hIcon = icon_next_;
  CopyThumbTip(buttons[2].szTip, tip_next_);
  buttons[2].dwFlags = THBF_ENABLED;

  if (!taskbar_buttons_added_) {
    if (SUCCEEDED(taskbar_list_->ThumbBarAddButtons(hwnd, 3, buttons))) {
      taskbar_buttons_added_ = true;
    }
  } else {
    taskbar_list_->ThumbBarUpdateButtons(hwnd, 3, buttons);
  }
}

void FlutterWindow::UpdateTaskbarToolbar(bool all_buttons) {
  if (!taskbar_list_ || !taskbar_buttons_added_) return;
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  if (all_buttons) {
    THUMBBUTTON buttons[3] = {};
    buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[0].iId = kThumbBtnPrev;
    buttons[0].hIcon = icon_prev_;
    CopyThumbTip(buttons[0].szTip, tip_previous_);
    buttons[0].dwFlags = THBF_ENABLED;

    buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[1].iId = kThumbBtnPlayPause;
    buttons[1].hIcon = is_playing_ ? icon_pause_ : icon_play_;
    CopyThumbTip(buttons[1].szTip, is_playing_ ? tip_pause_ : tip_play_);
    buttons[1].dwFlags = THBF_ENABLED;

    buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[2].iId = kThumbBtnNext;
    buttons[2].hIcon = icon_next_;
    CopyThumbTip(buttons[2].szTip, tip_next_);
    buttons[2].dwFlags = THBF_ENABLED;
    taskbar_list_->ThumbBarUpdateButtons(hwnd, 3, buttons);
    return;
  }
  THUMBBUTTON btn = {};
  btn.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  btn.iId = kThumbBtnPlayPause;
  btn.hIcon = is_playing_ ? icon_pause_ : icon_play_;
  CopyThumbTip(btn.szTip, is_playing_ ? tip_pause_ : tip_play_);
  btn.dwFlags = THBF_ENABLED;
  taskbar_list_->ThumbBarUpdateButtons(hwnd, 1, &btn);
}

flutter::EncodableMap FlutterWindow::QueryPowerStatus() const {
  flutter::EncodableMap out;
  SYSTEM_POWER_STATUS sps = {};
  if (!::GetSystemPowerStatus(&sps)) {
    out[flutter::EncodableValue("available")] = flutter::EncodableValue(false);
    out[flutter::EncodableValue("lowBattery")] = flutter::EncodableValue(false);
    return out;
  }
  const bool no_battery = (sps.BatteryFlag & 128) != 0;
  const bool battery_saver = sps.SystemStatusFlag == 1;
  const bool on_battery = sps.ACLineStatus == 0;
  const bool pct_low =
      sps.BatteryLifePercent != 255 && sps.BatteryLifePercent <= 20;
  const bool flag_low =
      sps.BatteryFlag != 255 && (sps.BatteryFlag & (2 | 4)) != 0;
  const bool low_battery =
      !no_battery && (battery_saver || (on_battery && (pct_low || flag_low)));

  out[flutter::EncodableValue("available")] = flutter::EncodableValue(true);
  out[flutter::EncodableValue("acLineStatus")] =
      flutter::EncodableValue(static_cast<int>(sps.ACLineStatus));
  out[flutter::EncodableValue("batteryFlag")] =
      flutter::EncodableValue(static_cast<int>(sps.BatteryFlag));
  out[flutter::EncodableValue("batteryLifePercent")] =
      flutter::EncodableValue(static_cast<int>(sps.BatteryLifePercent));
  out[flutter::EncodableValue("batterySaver")] =
      flutter::EncodableValue(battery_saver);
  out[flutter::EncodableValue("lowBattery")] =
      flutter::EncodableValue(low_battery);
  return out;
}

void FlutterWindow::InstallJumpList() {
  wchar_t exe_path[MAX_PATH] = {};
  if (::GetModuleFileNameW(nullptr, exe_path, MAX_PATH) == 0) return;
  ICustomDestinationList* cdl = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_DestinationList, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&cdl)))) {
    return;
  }
  UINT max_slots = 0;
  IObjectArray* removed = nullptr;
  if (SUCCEEDED(cdl->BeginList(&max_slots, IID_PPV_ARGS(&removed)))) {
    IObjectCollection* tasks = nullptr;
    if (SUCCEEDED(::CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                                     CLSCTX_INPROC_SERVER,
                                     IID_PPV_ARGS(&tasks)))) {
      if (auto* t1 = CreateJumpTask(exe_path, L"--action=play_pause",
                                    jump_play_pause_.c_str())) {
        tasks->AddObject(t1);
        t1->Release();
      }
      if (auto* t2 = CreateJumpTask(exe_path, L"--action=next",
                                    jump_next_.c_str())) {
        tasks->AddObject(t2);
        t2->Release();
      }
      if (auto* t3 = CreateJumpTask(exe_path, L"--action=fullscreen",
                                    jump_fullscreen_.c_str())) {
        tasks->AddObject(t3);
        t3->Release();
      }
      IObjectArray* array = nullptr;
      if (SUCCEEDED(tasks->QueryInterface(IID_PPV_ARGS(&array)))) {
        cdl->AddUserTasks(array);
        array->Release();
      }
      tasks->Release();
    }
    cdl->CommitList();
    if (removed) removed->Release();
  }
  cdl->Release();
}

void FlutterWindow::HandleDropFiles(HDROP hdrop) {
  if (!drop_channel_) {
    ::DragFinish(hdrop);
    return;
  }
  UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
  flutter::EncodableList list;
  list.reserve(count);
  for (UINT i = 0; i < count; ++i) {
    UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
    if (len == 0) continue;
    std::wstring buf(len + 1, L'\0');
    if (::DragQueryFileW(hdrop, i, buf.data(), len + 1) > 0) {
      buf.resize(len);
      std::string utf8 = WideToUtf8(buf);
      if (!utf8.empty()) {
        list.push_back(flutter::EncodableValue(std::move(utf8)));
      }
    }
  }
  ::DragFinish(hdrop);
  if (!list.empty()) {
    drop_channel_->InvokeMethod(
        "onFilesDropped",
        std::make_unique<flutter::EncodableValue>(std::move(list)));
  }
}

void FlutterWindow::HandleCopyDataOpenFiles(const COPYDATASTRUCT* cds) {
  if (!cds || !cds->lpData || cds->cbData == 0 || !open_audio_channel_) return;
  const std::string payload(static_cast<const char*>(cds->lpData), cds->cbData);
  flutter::EncodableList list;
  size_t start = 0;
  while (start < payload.size()) {
    size_t end = payload.find('\n', start);
    if (end == std::string::npos) end = payload.size();
    std::string item = payload.substr(start, end - start);
    while (!item.empty() && (item.back() == '\r' || item.back() == '\0')) {
      item.pop_back();
    }
    if (!item.empty()) {
      list.push_back(flutter::EncodableValue(std::move(item)));
    }
    start = end + 1;
  }
  if (!list.empty()) {
    open_audio_channel_->InvokeMethod(
        "onOpenAudioFiles",
        std::make_unique<flutter::EncodableValue>(std::move(list)));
  }
}

bool FlutterWindow::RegisterAudioFileAssociations() {
  wchar_t exe_buf[MAX_PATH] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, exe_buf, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return false;
  const std::wstring exe_path(exe_buf, len);
  const size_t slash = exe_path.find_last_of(L"\\/");
  const std::wstring exe_name =
      (slash == std::wstring::npos) ? exe_path : exe_path.substr(slash + 1);
  const std::wstring open_cmd = L"\"" + exe_path + L"\" \"%1\"";
  const std::wstring default_icon = L"\"" + exe_path + L"\",0";

  bool ok = true;
  ok &= WriteHkcuString(L"Software\\Classes\\LekisMusic.Audio", nullptr,
                        L"Lekis Music Audio File");
  ok &= WriteHkcuString(L"Software\\Classes\\LekisMusic.Audio\\DefaultIcon",
                        nullptr, default_icon);
  ok &= WriteHkcuString(L"Software\\Classes\\LekisMusic.Audio\\shell\\open",
                        nullptr, L"Play with Lekis Music");
  ok &= WriteHkcuString(
      L"Software\\Classes\\LekisMusic.Audio\\shell\\open\\command", nullptr,
      open_cmd);

  const std::wstring app_key = L"Software\\Classes\\Applications\\" + exe_name;
  ok &= WriteHkcuString(app_key, L"FriendlyAppName", L"Lekis Music");
  ok &= WriteHkcuString(app_key + L"\\shell\\open\\command", nullptr, open_cmd);

  const std::wstring caps_key = L"Software\\LekisMusic\\Capabilities";
  ok &= WriteHkcuString(caps_key, L"ApplicationName", L"Lekis Music");
  ok &= WriteHkcuString(
      caps_key, L"ApplicationDescription",
      L"Hi-Fi music player for local libraries and media servers");

  for (const wchar_t* ext : kAudioFileExtensions) {
    ok &= WriteHkcuString(app_key + L"\\SupportedTypes", ext, L"");
    ok &= WriteHkcuString(
        std::wstring(L"Software\\Classes\\") + ext + L"\\OpenWithProgids",
        L"LekisMusic.Audio", L"");
    ok &= WriteHkcuString(caps_key + L"\\FileAssociations", ext,
                          L"LekisMusic.Audio");
  }

  ok &= WriteHkcuString(L"Software\\RegisteredApplications", L"Lekis Music",
                        caps_key);
  ::SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
  return ok;
}

bool FlutterWindow::OpenWindowsDefaultAppsSettings() {
  HINSTANCE res = ::ShellExecuteW(
      nullptr, L"open",
      L"ms-settings:defaultapps?registeredAppUser=Lekis%20Music", nullptr,
      nullptr, SW_SHOWNORMAL);
  if (reinterpret_cast<INT_PTR>(res) > 32) return true;
  res = ::ShellExecuteW(nullptr, L"open", L"ms-settings:defaultapps", nullptr,
                        nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(res) > 32;
}

void FlutterWindow::OnDestroy() {
  if (HWND hwnd = GetHandle(); hwnd != nullptr) {
    ::RemovePropW(hwnd, kSingleInstanceWindowProp);
  }
  DestroyTaskbarIcons();
  if (taskbar_list_) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
  taskbar_buttons_added_ = false;
  open_audio_channel_ = nullptr;
  drop_channel_ = nullptr;
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (wake_instance_msg_ != 0 && message == wake_instance_msg_) {
    if (wparam == kWakeActionPlayPause && window_channel_) {
      window_channel_->InvokeMethod(
          "taskbarAction",
          std::make_unique<flutter::EncodableValue>(std::string("play_pause")));
      return 0;
    }
    if (wparam == kWakeActionNext && window_channel_) {
      window_channel_->InvokeMethod(
          "taskbarAction",
          std::make_unique<flutter::EncodableValue>(std::string("next")));
      return 0;
    }
    if (::IsIconic(hwnd)) {
      ::ShowWindow(hwnd, SW_RESTORE);
    } else if (!::IsWindowVisible(hwnd)) {
      ::ShowWindow(hwnd, SW_SHOW);
    }
    ::SetForegroundWindow(hwnd);
    ::BringWindowToTop(hwnd);
    if (flutter_controller_) {
      flutter_controller_->ForceRedraw();
    }
    if (wparam == kWakeActionFullscreen && window_channel_) {
      window_channel_->InvokeMethod(
          "taskbarAction",
          std::make_unique<flutter::EncodableValue>(std::string("fullscreen")));
    }
    return 0;
  }
  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    InitTaskbarToolbar();
    return 0;
  }
  if (message == WM_COPYDATA) {
    const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (cds != nullptr && cds->dwData == kCopyDataOpenFiles) {
      HandleCopyDataOpenFiles(cds);
      return TRUE;
    }
  }
  if (message == WM_DROPFILES) {
    HandleDropFiles(reinterpret_cast<HDROP>(wparam));
    return 0;
  }
  if (message == WM_COMMAND && HIWORD(wparam) == THBN_CLICKED &&
      window_channel_) {
    const char* action = nullptr;
    switch (LOWORD(wparam)) {
      case kThumbBtnPrev:
        action = "previous";
        break;
      case kThumbBtnPlayPause:
        action = "play_pause";
        break;
      case kThumbBtnNext:
        action = "next";
        break;
    }
    if (action != nullptr) {
      window_channel_->InvokeMethod(
          "taskbarAction",
          std::make_unique<flutter::EncodableValue>(std::string(action)));
      return 0;
    }
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED: {
      LRESULT handled =
          Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      ApplyCaptionTheme();
      return handled;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
