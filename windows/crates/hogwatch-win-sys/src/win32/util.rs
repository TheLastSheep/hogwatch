use std::mem::size_of;

use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{CloseHandle, ERROR_SUCCESS, FILETIME, HANDLE};
use windows::Win32::Security::{
    GetTokenInformation, LookupAccountSidW, TokenElevation, TokenUser, SID_NAME_USE,
    TOKEN_ELEVATION, TOKEN_QUERY, TOKEN_USER,
};
use windows::Win32::System::Com::CoTaskMemFree;
use windows::Win32::System::Environment::ExpandEnvironmentStringsW;
use windows::Win32::System::Registry::{
    RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_LOCAL_MACHINE, KEY_READ,
    KEY_WOW64_64KEY, REG_DWORD, REG_EXPAND_SZ, REG_SAM_FLAGS, REG_SZ, REG_VALUE_TYPE,
};
use windows::Win32::System::Services::{CloseServiceHandle, SC_HANDLE};
use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};

/// 8-byte aligned Win32 struct buffer safe across x86, x64, ARM32, and ARM64 strict alignment.
pub(crate) struct AlignedBuf {
    words: Vec<u64>,
    byte_len: usize,
}

impl AlignedBuf {
    pub fn with_byte_len(byte_len: usize) -> Self {
        let count = byte_len.max(1).div_ceil(size_of::<u64>());
        Self {
            words: vec![0_u64; count],
            byte_len,
        }
    }

    pub fn resize_bytes(&mut self, byte_len: usize) {
        let count = byte_len.max(1).div_ceil(size_of::<u64>());
        if self.words.len() < count {
            self.words.resize(count, 0);
        }
        self.byte_len = byte_len;
    }

    pub fn byte_len(&self) -> usize {
        self.byte_len
    }

    pub fn as_ptr(&self) -> *const u8 {
        self.words.as_ptr().cast()
    }

    pub fn as_mut_ptr(&mut self) -> *mut u8 {
        self.words.as_mut_ptr().cast()
    }

    pub fn as_bytes(&self) -> &[u8] {
        // SAFETY: `words` covers at least `byte_len` initialized zeroed/written bytes.
        unsafe { std::slice::from_raw_parts(self.as_ptr(), self.byte_len) }
    }

    pub fn as_bytes_mut(&mut self) -> &mut [u8] {
        // SAFETY: `words` covers at least `byte_len` initialized bytes under exclusive borrow.
        unsafe { std::slice::from_raw_parts_mut(self.as_mut_ptr(), self.byte_len) }
    }
}

pub(crate) fn read_windows_build_number() -> u32 {
    read_reg_string(
        windows::Win32::System::Registry::HKEY_LOCAL_MACHINE,
        r"SOFTWARE\Microsoft\Windows NT\CurrentVersion",
        "CurrentBuildNumber",
    )
    .and_then(|s| s.trim().parse::<u32>().ok())
    .unwrap_or(0)
}

/// RAII wrapper for a Win32 kernel `HANDLE`.
pub(crate) struct OwnedHandle(pub HANDLE);

impl Drop for OwnedHandle {
    fn drop(&mut self) {
        if !self.0.is_invalid() {
            // SAFETY: `self.0` is an owned non-invalid Win32 handle.
            unsafe {
                let _ = CloseHandle(self.0);
            }
        }
    }
}

/// RAII wrapper for a Service Control Manager `SC_HANDLE`.
pub(crate) struct OwnedScHandle(pub SC_HANDLE);

impl Drop for OwnedScHandle {
    fn drop(&mut self) {
        if !self.0.is_invalid() {
            // SAFETY: `self.0` is an owned non-invalid SCM handle.
            unsafe {
                let _ = CloseServiceHandle(self.0);
            }
        }
    }
}

/// RAII wrapper for an open registry `HKEY`.
pub(crate) struct OwnedHKey(pub HKEY);

impl Drop for OwnedHKey {
    fn drop(&mut self) {
        if !self.0.is_invalid() {
            // SAFETY: `self.0` is an owned registry handle opened by RegOpenKeyExW/RegCreateKeyExW.
            unsafe {
                let _ = RegCloseKey(self.0);
            }
        }
    }
}

/// RAII wrapper for a UTF-16 string allocated via COM task memory (`SHGetKnownFolderPath`).
pub(crate) struct OwnedCoTaskPwstr(pub PWSTR);

impl Drop for OwnedCoTaskPwstr {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: Pointer was allocated by Shell/COM task allocator.
            unsafe {
                CoTaskMemFree(Some(self.0.as_ptr().cast()));
            }
        }
    }
}

pub(crate) fn to_wide_null(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

pub(crate) fn wide_slice_to_string(slice: &[u16]) -> String {
    let end = slice.iter().position(|&c| c == 0).unwrap_or(slice.len());
    String::from_utf16_lossy(&slice[..end])
}

pub(crate) fn pwstr_to_string(ptr: PWSTR) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    // SAFETY: Caller ensures `ptr` points to a valid NUL-terminated UTF-16 buffer.
    let wide = unsafe { ptr.as_wide() };
    Some(String::from_utf16_lossy(wide))
}

pub(crate) fn filetime_to_u64(ft: FILETIME) -> u64 {
    (u64::from(ft.dwHighDateTime) << 32) | u64::from(ft.dwLowDateTime)
}

pub(crate) fn filetime_100ns_to_secs(ticks: u64) -> f64 {
    (ticks as f64) / 10_000_000.0
}

pub(crate) fn filetime_100ns_to_unix(ticks: u64) -> Option<i64> {
    const WINDOWS_TO_UNIX_EPOCH_100NS: u64 = 116_444_736_000_000_000;
    let since_unix = ticks.checked_sub(WINDOWS_TO_UNIX_EPOCH_100NS)?;
    Some((since_unix / 10_000_000) as i64)
}

pub(crate) fn expand_env_strings(input: &str) -> String {
    if !input.contains('%') {
        return input.to_string();
    }
    let src_w = to_wide_null(input);
    // SAFETY: NUL-terminated UTF-16 source string; first call queries required length including NUL.
    let needed = unsafe { ExpandEnvironmentStringsW(PCWSTR(src_w.as_ptr()), None) };
    if needed == 0 {
        return input.to_string();
    }
    let mut dst_w = vec![0_u16; needed as usize];
    // SAFETY: `dst_w` has length `needed` UTF-16 code units.
    let written = unsafe { ExpandEnvironmentStringsW(PCWSTR(src_w.as_ptr()), Some(&mut dst_w)) };
    if written == 0 {
        return input.to_string();
    }
    let valid = (written as usize).min(dst_w.len());
    wide_slice_to_string(&dst_w[..valid])
}

fn hklm_read_sam(root: HKEY) -> REG_SAM_FLAGS {
    if root == HKEY_LOCAL_MACHINE {
        KEY_READ | KEY_WOW64_64KEY
    } else {
        KEY_READ
    }
}

pub(crate) fn read_reg_string(root: HKEY, subkey: &str, value_name: &str) -> Option<String> {
    let subkey_w = to_wide_null(subkey);
    let value_w = to_wide_null(value_name);
    let mut raw_key = HKEY::default();
    // SAFETY: NUL-terminated UTF-16 paths and valid output pointer.
    let open_err = unsafe {
        RegOpenKeyExW(
            root,
            PCWSTR(subkey_w.as_ptr()),
            None,
            hklm_read_sam(root),
            &mut raw_key,
        )
    };
    if open_err != ERROR_SUCCESS {
        return None;
    }
    let _key = OwnedHKey(raw_key);

    let mut reg_type = REG_VALUE_TYPE::default();
    let mut byte_len = 0_u32;
    // SAFETY: Queries required byte size for registry string value.
    let size_err = unsafe {
        RegQueryValueExW(
            raw_key,
            PCWSTR(value_w.as_ptr()),
            None,
            Some(&mut reg_type),
            None,
            Some(&mut byte_len),
        )
    };
    if size_err != ERROR_SUCCESS
        || byte_len == 0
        || (reg_type != REG_SZ && reg_type != REG_EXPAND_SZ)
    {
        return None;
    }

    let mut buf = vec![0_u8; byte_len as usize];
    // SAFETY: `buf` has exact `byte_len` bytes reported by `RegQueryValueExW`.
    let read_err = unsafe {
        RegQueryValueExW(
            raw_key,
            PCWSTR(value_w.as_ptr()),
            None,
            Some(&mut reg_type),
            Some(buf.as_mut_ptr()),
            Some(&mut byte_len),
        )
    };
    if read_err != ERROR_SUCCESS {
        return None;
    }
    let wide: Vec<u16> = buf[..byte_len as usize]
        .as_chunks::<2>()
        .0
        .iter()
        .map(|chunk| u16::from_le_bytes(*chunk))
        .collect();
    Some(wide_slice_to_string(&wide))
}

pub(crate) fn read_reg_dword(root: HKEY, subkey: &str, value_name: &str) -> Option<u32> {
    let subkey_w = to_wide_null(subkey);
    let value_w = to_wide_null(value_name);
    let mut raw_key = HKEY::default();
    // SAFETY: NUL-terminated UTF-16 paths and valid output pointer.
    let open_err = unsafe {
        RegOpenKeyExW(
            root,
            PCWSTR(subkey_w.as_ptr()),
            None,
            hklm_read_sam(root),
            &mut raw_key,
        )
    };
    if open_err != ERROR_SUCCESS {
        return None;
    }
    let _key = OwnedHKey(raw_key);

    let mut reg_type = REG_VALUE_TYPE::default();
    let mut val = 0_u32;
    let mut byte_len = size_of::<u32>() as u32;
    // SAFETY: Output buffer holds `size_of::<u32>()` bytes.
    let read_err = unsafe {
        RegQueryValueExW(
            raw_key,
            PCWSTR(value_w.as_ptr()),
            None,
            Some(&mut reg_type),
            Some((&mut val as *mut u32).cast()),
            Some(&mut byte_len),
        )
    };
    if read_err == ERROR_SUCCESS && reg_type == REG_DWORD {
        Some(val)
    } else {
        None
    }
}

pub(crate) fn query_process_token_info(handle: HANDLE) -> (bool, Option<String>) {
    let mut raw_tok = HANDLE::default();
    if unsafe { OpenProcessToken(handle, TOKEN_QUERY, &mut raw_tok) }.is_err() {
        return (false, None);
    }
    let tok = OwnedHandle(raw_tok);
    (token_is_elevated(tok.0), token_username(tok.0))
}

pub(crate) fn is_current_process_elevated() -> bool {
    let mut raw_tok = HANDLE::default();
    if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut raw_tok) }.is_err() {
        return false;
    }
    let tok = OwnedHandle(raw_tok);
    token_is_elevated(tok.0)
}

fn token_is_elevated(tok: HANDLE) -> bool {
    let mut elev = TOKEN_ELEVATION::default();
    let mut ret = 0_u32;
    unsafe {
        GetTokenInformation(
            tok,
            TokenElevation,
            Some((&mut elev as *mut TOKEN_ELEVATION).cast()),
            size_of::<TOKEN_ELEVATION>() as u32,
            &mut ret,
        )
    }
    .is_ok()
        && elev.TokenIsElevated != 0
}

fn token_username(tok: HANDLE) -> Option<String> {
    let mut needed = 0_u32;
    let _ = unsafe { GetTokenInformation(tok, TokenUser, None, 0, &mut needed) };
    if needed < size_of::<TOKEN_USER>() as u32 {
        return None;
    }
    let mut buf = AlignedBuf::with_byte_len(needed as usize);
    unsafe {
        GetTokenInformation(
            tok,
            TokenUser,
            Some(buf.as_mut_ptr().cast()),
            needed,
            &mut needed,
        )
    }
    .ok()?;
    let tu = unsafe { &*buf.as_ptr().cast::<TOKEN_USER>() };
    let mut name = [0_u16; 128];
    let mut domain = [0_u16; 128];
    let mut name_len = name.len() as u32;
    let mut dom_len = domain.len() as u32;
    let mut use_kind = SID_NAME_USE::default();
    unsafe {
        LookupAccountSidW(
            PCWSTR::null(),
            tu.User.Sid,
            Some(PWSTR(name.as_mut_ptr())),
            &mut name_len,
            Some(PWSTR(domain.as_mut_ptr())),
            &mut dom_len,
            &mut use_kind,
        )
    }
    .ok()?;
    let n = String::from_utf16_lossy(&name[..(name_len as usize).min(name.len())]);
    let d = String::from_utf16_lossy(&domain[..(dom_len as usize).min(domain.len())]);
    Some(if d.is_empty() { n } else { format!(r"{d}\{n}") })
}
