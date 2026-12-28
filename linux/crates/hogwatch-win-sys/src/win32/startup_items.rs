use std::collections::HashSet;
use std::path::Path;

use hogwatch_model::{StartupItem, WindowsStartupLocation};
use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{
    ERROR_FILE_NOT_FOUND, ERROR_INSUFFICIENT_BUFFER, ERROR_MORE_DATA, ERROR_NO_MORE_ITEMS,
    ERROR_SUCCESS,
};
use windows::Win32::System::Registry::{
    RegCreateKeyExW, RegDeleteValueW, RegEnumValueW, RegOpenKeyExW, RegQueryValueExW,
    RegSetValueExW, HKEY, HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_READ, KEY_SET_VALUE,
    KEY_WOW64_32KEY, KEY_WOW64_64KEY, REG_BINARY, REG_EXPAND_SZ, REG_OPTION_NON_VOLATILE,
    REG_SAM_FLAGS, REG_SZ, REG_VALUE_TYPE,
};
use windows::Win32::UI::Shell::{
    FOLDERID_CommonStartup, FOLDERID_Startup, SHGetKnownFolderPath, KF_FLAG_DEFAULT,
};

use crate::error::WinSysError;
use crate::win32::util::{
    pwstr_to_string, to_wide_null, wide_slice_to_string, OwnedCoTaskPwstr, OwnedHKey,
};

const RUN_KEY_PATH: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
const RUN_ONCE_KEY_PATH: &str = r"Software\Microsoft\Windows\CurrentVersion\RunOnce";
const APPROVED_RUN_PATH: &str =
    r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
const APPROVED_RUN32_PATH: &str =
    r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32";
const APPROVED_FOLDER_PATH: &str =
    r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder";

/// Lists Windows Registry `Run`/`RunOnce` (both native 64-bit & WOW6432 views) and Startup folder items.
pub fn list_startup_items() -> Result<Vec<StartupItem>, WinSysError> {
    let mut items = Vec::new();
    let mut seen_reg: HashSet<(String, String, String)> = HashSet::new();
    let reg_sources = [
        (
            HKEY_CURRENT_USER,
            "hkcu",
            "Run",
            RUN_KEY_PATH,
            APPROVED_RUN_PATH,
            KEY_READ,
            WindowsStartupLocation::RegistryCurrentUserRun,
        ),
        (
            HKEY_CURRENT_USER,
            "hkcu",
            "RunOnce",
            RUN_ONCE_KEY_PATH,
            APPROVED_RUN_PATH,
            KEY_READ,
            WindowsStartupLocation::RegistryCurrentUserRun,
        ),
        (
            HKEY_LOCAL_MACHINE,
            "hklm",
            "Run",
            RUN_KEY_PATH,
            APPROVED_RUN_PATH,
            KEY_READ | KEY_WOW64_64KEY,
            WindowsStartupLocation::RegistryLocalMachineRun,
        ),
        (
            HKEY_LOCAL_MACHINE,
            "hklm",
            "RunOnce",
            RUN_ONCE_KEY_PATH,
            APPROVED_RUN_PATH,
            KEY_READ | KEY_WOW64_64KEY,
            WindowsStartupLocation::RegistryLocalMachineRun,
        ),
        (
            HKEY_LOCAL_MACHINE,
            "hklm32",
            "Run",
            RUN_KEY_PATH,
            APPROVED_RUN32_PATH,
            KEY_READ | KEY_WOW64_32KEY,
            WindowsStartupLocation::RegistryLocalMachineRun,
        ),
        (
            HKEY_LOCAL_MACHINE,
            "hklm32",
            "RunOnce",
            RUN_ONCE_KEY_PATH,
            APPROVED_RUN32_PATH,
            KEY_READ | KEY_WOW64_32KEY,
            WindowsStartupLocation::RegistryLocalMachineRun,
        ),
    ];
    for (root, hive_tag, sub_tag, path, approved_path, sam, location) in reg_sources {
        collect_registry_run(
            root,
            hive_tag,
            sub_tag,
            path,
            approved_path,
            sam,
            location,
            &mut seen_reg,
            &mut items,
        );
    }

    collect_startup_folder(
        &FOLDERID_Startup,
        HKEY_CURRENT_USER,
        "user",
        WindowsStartupLocation::StartupFolderUser,
        &mut items,
    );
    collect_startup_folder(
        &FOLDERID_CommonStartup,
        HKEY_LOCAL_MACHINE,
        "common",
        WindowsStartupLocation::StartupFolderCommon,
        &mut items,
    );
    Ok(items)
}

#[allow(clippy::too_many_arguments)]
fn collect_registry_run(
    root: HKEY,
    hive_tag: &str,
    sub_tag: &str,
    subkey: &str,
    approved_subkey: &str,
    sam: REG_SAM_FLAGS,
    location: WindowsStartupLocation,
    seen: &mut HashSet<(String, String, String)>,
    out: &mut Vec<StartupItem>,
) {
    let subkey_w = to_wide_null(subkey);
    let mut raw_key = HKEY::default();
    if unsafe { RegOpenKeyExW(root, PCWSTR(subkey_w.as_ptr()), None, sam, &mut raw_key) }
        != ERROR_SUCCESS
    {
        return;
    }
    let _key = OwnedHKey(raw_key);

    let mut index = 0_u32;
    let mut name_buf = vec![0_u16; 512];
    let mut data_buf = vec![0_u8; 4096];
    loop {
        let mut name_len = name_buf.len() as u32;
        let mut data_len = data_buf.len() as u32;
        let mut val_type = 0_u32;
        let err = unsafe {
            RegEnumValueW(
                raw_key,
                index,
                Some(PWSTR(name_buf.as_mut_ptr())),
                &mut name_len,
                None,
                Some(&mut val_type),
                Some(data_buf.as_mut_ptr()),
                Some(&mut data_len),
            )
        };
        if err == ERROR_NO_MORE_ITEMS {
            break;
        }
        index += 1;
        if err == ERROR_MORE_DATA {
            data_buf.resize(data_len as usize + 64, 0);
            continue;
        }
        if err != ERROR_SUCCESS {
            break;
        }
        let vt = REG_VALUE_TYPE(val_type);
        if vt != REG_SZ && vt != REG_EXPAND_SZ {
            continue;
        }
        let name = String::from_utf16_lossy(&name_buf[..(name_len as usize).min(name_buf.len())]);
        let wide: Vec<u16> = data_buf[..(data_len as usize).min(data_buf.len())]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| u16::from_le_bytes(*c))
            .collect();
        let command = wide_slice_to_string(&wide);
        let dedup_key = (
            sub_tag.to_string(),
            name.to_ascii_lowercase(),
            command.to_ascii_lowercase(),
        );
        if hive_tag == "hklm32" && seen.contains(&dedup_key) {
            continue;
        }
        seen.insert(dedup_key);
        let enabled = read_startup_approved(root, approved_subkey, &name, sam).unwrap_or(true);
        out.push(StartupItem {
            id: format!("reg:{hive_tag}:{sub_tag}:{name}"),
            name,
            publisher: None,
            location,
            executable_path: extract_executable_path(&command),
            command,
            enabled,
            impact: None,
        });
    }
}

fn collect_startup_folder(
    folder_id: &windows::core::GUID,
    approved_root: HKEY,
    scope_tag: &str,
    location: WindowsStartupLocation,
    out: &mut Vec<StartupItem>,
) {
    let Ok(raw_path) = (unsafe { SHGetKnownFolderPath(folder_id, KF_FLAG_DEFAULT, None) }) else {
        return;
    };
    let _guard = OwnedCoTaskPwstr(raw_path);
    let Some(dir_str) = pwstr_to_string(raw_path) else {
        return;
    };
    let Ok(entries) = std::fs::read_dir(Path::new(&dir_str)) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let Some(file_name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if file_name.eq_ignore_ascii_case("desktop.ini") {
            continue;
        }
        let display_name = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or(file_name)
            .to_string();
        let full_path = path.to_string_lossy().into_owned();
        let approved_sam = if approved_root == HKEY_LOCAL_MACHINE {
            KEY_READ | KEY_WOW64_64KEY
        } else {
            KEY_READ
        };
        let enabled =
            read_startup_approved(approved_root, APPROVED_FOLDER_PATH, file_name, approved_sam)
                .unwrap_or(true);
        out.push(StartupItem {
            id: format!("folder:{scope_tag}:{file_name}"),
            name: display_name,
            publisher: None,
            location,
            command: full_path.clone(),
            executable_path: Some(full_path),
            enabled,
            impact: None,
        });
    }
}

fn read_startup_approved(root: HKEY, subkey: &str, name: &str, sam: REG_SAM_FLAGS) -> Option<bool> {
    let subkey_w = to_wide_null(subkey);
    let name_w = to_wide_null(name);
    let mut raw_key = HKEY::default();
    if unsafe { RegOpenKeyExW(root, PCWSTR(subkey_w.as_ptr()), None, sam, &mut raw_key) }
        != ERROR_SUCCESS
    {
        return None;
    }
    let _key = OwnedHKey(raw_key);
    let mut buf = [0_u8; 32];
    let mut len = buf.len() as u32;
    let mut reg_type = REG_VALUE_TYPE::default();
    let err = unsafe {
        RegQueryValueExW(
            raw_key,
            PCWSTR(name_w.as_ptr()),
            None,
            Some(&mut reg_type),
            Some(buf.as_mut_ptr()),
            Some(&mut len),
        )
    };
    if (err == ERROR_SUCCESS || err == ERROR_INSUFFICIENT_BUFFER) && len > 0 {
        Some((buf[0] & 1) == 0)
    } else {
        None
    }
}

/// Toggles a Windows startup entry by writing its `Explorer\StartupApproved` state.
pub fn set_startup_enabled(id: &str, enabled: bool) -> Result<(), WinSysError> {
    let (root, approved_subkey, value_name, sam) = if let Some(rest) = id.strip_prefix("reg:hkcu:")
    {
        let (_, name) = rest
            .split_once(':')
            .ok_or_else(|| WinSysError::StartupItemNotFound(id.to_string()))?;
        (HKEY_CURRENT_USER, APPROVED_RUN_PATH, name, KEY_SET_VALUE)
    } else if let Some(rest) = id.strip_prefix("reg:hklm:") {
        let (_, name) = rest
            .split_once(':')
            .ok_or_else(|| WinSysError::StartupItemNotFound(id.to_string()))?;
        (
            HKEY_LOCAL_MACHINE,
            APPROVED_RUN_PATH,
            name,
            KEY_SET_VALUE | KEY_WOW64_64KEY,
        )
    } else if let Some(rest) = id.strip_prefix("reg:hklm32:") {
        let (_, name) = rest
            .split_once(':')
            .ok_or_else(|| WinSysError::StartupItemNotFound(id.to_string()))?;
        (
            HKEY_LOCAL_MACHINE,
            APPROVED_RUN32_PATH,
            name,
            KEY_SET_VALUE | KEY_WOW64_32KEY,
        )
    } else if let Some(name) = id.strip_prefix("folder:user:") {
        (HKEY_CURRENT_USER, APPROVED_FOLDER_PATH, name, KEY_SET_VALUE)
    } else if let Some(name) = id.strip_prefix("folder:common:") {
        (
            HKEY_LOCAL_MACHINE,
            APPROVED_FOLDER_PATH,
            name,
            KEY_SET_VALUE | KEY_WOW64_64KEY,
        )
    } else {
        return Err(WinSysError::StartupItemNotFound(id.to_string()));
    };

    let subkey_w = to_wide_null(approved_subkey);
    let name_w = to_wide_null(value_name);
    let mut raw_key = HKEY::default();
    let open_err = unsafe {
        RegCreateKeyExW(
            root,
            PCWSTR(subkey_w.as_ptr()),
            None,
            PCWSTR::null(),
            REG_OPTION_NON_VOLATILE,
            sam,
            None,
            &mut raw_key,
            None,
        )
    };
    if open_err != ERROR_SUCCESS {
        return Err(WinSysError::win32(
            "RegCreateKeyExW",
            open_err.0,
            open_err.to_hresult().message(),
        ));
    }
    let _key = OwnedHKey(raw_key);
    let payload: [u8; 12] = [
        if enabled { 0x02 } else { 0x03 },
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
    ];
    let set_err = unsafe {
        RegSetValueExW(
            raw_key,
            PCWSTR(name_w.as_ptr()),
            None,
            REG_BINARY,
            Some(&payload),
        )
    };
    if set_err != ERROR_SUCCESS {
        return Err(WinSysError::win32(
            "RegSetValueExW",
            set_err.0,
            set_err.to_hresult().message(),
        ));
    }
    Ok(())
}

/// Registers or removes HogWatch in `HKCU\...\Run` for automatic hidden startup at user login.
pub fn set_launch_at_login(enabled: bool) -> Result<(), WinSysError> {
    let subkey_w = to_wide_null(RUN_KEY_PATH);
    let val_w = to_wide_null("HogWatch");

    if enabled {
        let exe = std::env::current_exe()?;
        let cmd = format!("\"{}\" --hidden", exe.display());
        let wide = to_wide_null(&cmd);
        let bytes: Vec<u8> = wide.iter().flat_map(|u| u.to_le_bytes()).collect();

        let mut raw_key = HKEY::default();
        let open_err = unsafe {
            RegCreateKeyExW(
                HKEY_CURRENT_USER,
                PCWSTR(subkey_w.as_ptr()),
                None,
                PCWSTR::null(),
                REG_OPTION_NON_VOLATILE,
                KEY_SET_VALUE,
                None,
                &mut raw_key,
                None,
            )
        };
        if open_err != ERROR_SUCCESS {
            return Err(WinSysError::win32(
                "RegCreateKeyExW",
                open_err.0,
                open_err.to_hresult().message(),
            ));
        }
        let _key = OwnedHKey(raw_key);
        let set_err =
            unsafe { RegSetValueExW(raw_key, PCWSTR(val_w.as_ptr()), None, REG_SZ, Some(&bytes)) };
        if set_err != ERROR_SUCCESS {
            return Err(WinSysError::win32(
                "RegSetValueExW",
                set_err.0,
                set_err.to_hresult().message(),
            ));
        }
        Ok(())
    } else {
        let mut raw_key = HKEY::default();
        let open_err = unsafe {
            RegOpenKeyExW(
                HKEY_CURRENT_USER,
                PCWSTR(subkey_w.as_ptr()),
                None,
                KEY_SET_VALUE,
                &mut raw_key,
            )
        };
        if open_err == ERROR_FILE_NOT_FOUND {
            return Ok(());
        }
        if open_err != ERROR_SUCCESS {
            return Err(WinSysError::win32(
                "RegOpenKeyExW",
                open_err.0,
                open_err.to_hresult().message(),
            ));
        }
        let _key = OwnedHKey(raw_key);
        let del_err = unsafe { RegDeleteValueW(raw_key, PCWSTR(val_w.as_ptr())) };
        if del_err != ERROR_SUCCESS && del_err != ERROR_FILE_NOT_FOUND {
            return Err(WinSysError::win32(
                "RegDeleteValueW",
                del_err.0,
                del_err.to_hresult().message(),
            ));
        }
        Ok(())
    }
}

fn extract_executable_path(cmd: &str) -> Option<String> {
    let trimmed = cmd.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(after_quote) = trimmed.strip_prefix('"') {
        return after_quote
            .split('"')
            .next()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
    }
    trimmed.split_whitespace().next().map(str::to_string)
}
