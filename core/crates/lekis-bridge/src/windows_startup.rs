//! Windows 开机自动启动管理（PTF-01，`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`）。

/// 检查当前是否已注册 Windows 开机自启。
#[cfg(target_os = "windows")]
pub fn is_launch_at_startup_enabled() -> bool {
    use windows_sys::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_CURRENT_USER, KEY_READ,
    };

    let subkey = wide("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
    let value = wide("LekisMusic");
    let mut hkey: HKEY = std::ptr::null_mut();
    let opened =
        unsafe { RegOpenKeyExW(HKEY_CURRENT_USER, subkey.as_ptr(), 0, KEY_READ, &mut hkey) };
    if opened != 0 {
        return false;
    }
    let mut data_len = 0u32;
    let status = unsafe {
        RegQueryValueExW(
            hkey,
            value.as_ptr(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            &mut data_len,
        )
    };
    unsafe { RegCloseKey(hkey) };
    status == 0 && data_len > 0
}

/// 启用或禁用 Windows 开机自启（写入当前可执行文件路径到 HKCU Run）。
#[cfg(target_os = "windows")]
pub fn set_launch_at_startup(enabled: bool) -> Result<(), String> {
    use windows_sys::Win32::System::Registry::{
        RegCloseKey, RegCreateKeyExW, RegDeleteValueW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
        KEY_WRITE, REG_OPTION_NON_VOLATILE, REG_SZ,
    };

    let subkey = wide("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
    let value = wide("LekisMusic");
    let mut hkey: HKEY = std::ptr::null_mut();
    let opened = unsafe {
        RegCreateKeyExW(
            HKEY_CURRENT_USER,
            subkey.as_ptr(),
            0,
            std::ptr::null(),
            REG_OPTION_NON_VOLATILE,
            KEY_WRITE,
            std::ptr::null(),
            &mut hkey,
            std::ptr::null_mut(),
        )
    };
    if opened != 0 {
        return Err(format!("无法打开 Windows 自启注册表项 (code {opened})"));
    }
    let res = if enabled {
        let exe = std::env::current_exe()
            .map_err(|e| format!("无法获取程序路径：{e}"))?
            .to_string_lossy()
            .into_owned();
        let cmd = wide(&format!("\"{exe}\""));
        let bytes = (cmd.len() * std::mem::size_of::<u16>()) as u32;
        let st = unsafe {
            RegSetValueExW(
                hkey,
                value.as_ptr(),
                0,
                REG_SZ,
                cmd.as_ptr().cast::<u8>(),
                bytes,
            )
        };
        if st == 0 {
            Ok(())
        } else {
            Err(format!("写入 Windows 自启注册表失败 (code {st})"))
        }
    } else {
        let st = unsafe { RegDeleteValueW(hkey, value.as_ptr()) };
        // ERROR_FILE_NOT_FOUND (2) 视作已关闭。
        if st == 0 || st == 2 {
            Ok(())
        } else {
            Err(format!("删除 Windows 自启注册表失败 (code {st})"))
        }
    };
    unsafe { RegCloseKey(hkey) };
    res
}

#[cfg(target_os = "windows")]
fn wide(s: &str) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    std::ffi::OsStr::new(s)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

/// 非 Windows 平台占位：始终返回 `false`。
#[cfg(not(target_os = "windows"))]
pub fn is_launch_at_startup_enabled() -> bool {
    false
}

/// 非 Windows 平台占位：返回不支持。
#[cfg(not(target_os = "windows"))]
pub fn set_launch_at_startup(_enabled: bool) -> Result<(), String> {
    Err("Launch at startup via registry is only supported on Windows".to_string())
}
