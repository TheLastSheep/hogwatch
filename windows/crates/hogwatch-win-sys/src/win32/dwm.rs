use std::ffi::c_void;
use std::mem::size_of;

use hogwatch_model::AppThemeStyle;
use windows::core::BOOL;
use windows::Win32::Foundation::{E_INVALIDARG, HWND};
use windows::Win32::Graphics::Dwm::{
    DwmSetWindowAttribute, DWMSBT_MAINWINDOW, DWMSBT_NONE, DWMSBT_TABBEDWINDOW,
    DWMSBT_TRANSIENTWINDOW, DWMWA_SYSTEMBACKDROP_TYPE, DWMWA_USE_IMMERSIVE_DARK_MODE,
    DWMWINDOWATTRIBUTE, DWM_SYSTEMBACKDROP_TYPE,
};

use crate::compat::{plan_dwm_attributes, WindowsDarkModeAttr};
use crate::error::WinSysError;
use crate::traits::WindowsBackdropKind;
use crate::win32::util::read_windows_build_number;

const DWMWA_USE_IMMERSIVE_DARK_MODE_LEGACY: DWMWINDOWATTRIBUTE = DWMWINDOWATTRIBUTE(19);

/// Applies Windows 10/11 DWM immersive dark mode and Win11 22H2+ backdrop material gracefully.
pub fn apply_backdrop(
    hwnd_raw: isize,
    style: AppThemeStyle,
    is_dark: bool,
) -> Result<(), WinSysError> {
    if hwnd_raw == 0 {
        return Err(WinSysError::InvalidHandle("HWND cannot be 0".into()));
    }
    let hwnd = HWND(hwnd_raw as *mut c_void);
    let plan = plan_dwm_attributes(read_windows_build_number(), style);
    let dark_mode = BOOL::from(is_dark);

    match plan.dark_mode_attr {
        WindowsDarkModeAttr::Official20 => {
            set_dark_attr(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark_mode)?;
        }
        WindowsDarkModeAttr::Legacy19 => {
            set_dark_attr(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE_LEGACY, &dark_mode)?;
        }
        WindowsDarkModeAttr::None => {}
    }

    if !plan.apply_backdrop {
        return Ok(());
    }

    let backdrop = map_backdrop_kind(plan.backdrop);

    // SAFETY: Valid `HWND` and aligned `DWM_SYSTEMBACKDROP_TYPE` attribute buffer of exact size.
    if let Err(err) = unsafe {
        DwmSetWindowAttribute(
            hwnd,
            DWMWA_SYSTEMBACKDROP_TYPE,
            (&backdrop as *const DWM_SYSTEMBACKDROP_TYPE).cast(),
            size_of::<DWM_SYSTEMBACKDROP_TYPE>() as u32,
        )
    } {
        if err.code() != E_INVALIDARG {
            return Err(WinSysError::from_windows_error(
                "DwmSetWindowAttribute(backdrop)",
                err,
            ));
        }
    }

    Ok(())
}

fn set_dark_attr(hwnd: HWND, attr: DWMWINDOWATTRIBUTE, val: &BOOL) -> Result<(), WinSysError> {
    // SAFETY: Valid `HWND` and aligned `BOOL` attribute buffer of exact size.
    match unsafe {
        DwmSetWindowAttribute(
            hwnd,
            attr,
            (val as *const BOOL).cast(),
            size_of::<BOOL>() as u32,
        )
    } {
        Ok(()) => Ok(()),
        Err(err) if err.code() == E_INVALIDARG => Ok(()),
        Err(err) => Err(WinSysError::from_windows_error(
            "DwmSetWindowAttribute(darkMode)",
            err,
        )),
    }
}

const fn map_backdrop_kind(kind: WindowsBackdropKind) -> DWM_SYSTEMBACKDROP_TYPE {
    match kind {
        WindowsBackdropKind::None => DWMSBT_NONE,
        WindowsBackdropKind::Mica => DWMSBT_MAINWINDOW,
        WindowsBackdropKind::Acrylic => DWMSBT_TRANSIENTWINDOW,
        WindowsBackdropKind::MicaAlt => DWMSBT_TABBEDWINDOW,
    }
}
