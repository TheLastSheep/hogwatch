use std::mem::size_of;

use hogwatch_model::{ServiceInfo, ServiceStatus, WindowsServiceDomain};
use windows::core::PCWSTR;
use windows::Win32::Foundation::{
    ERROR_ACCESS_DENIED, ERROR_MORE_DATA, ERROR_SERVICE_ALREADY_RUNNING,
    ERROR_SERVICE_DOES_NOT_EXIST, ERROR_SERVICE_NOT_ACTIVE, WIN32_ERROR,
};
use windows::Win32::System::Services::{
    ControlService, EnumServicesStatusExW, OpenSCManagerW, OpenServiceW, QueryServiceConfig2W,
    QueryServiceConfigW, StartServiceW, ENUM_SERVICE_STATUS_PROCESSW, ENUM_SERVICE_TYPE,
    QUERY_SERVICE_CONFIGW, SC_ENUM_PROCESS_INFO, SC_HANDLE, SC_MANAGER_CONNECT,
    SC_MANAGER_ENUMERATE_SERVICE, SERVICE_AUTO_START, SERVICE_BOOT_START,
    SERVICE_CONFIG_DESCRIPTION, SERVICE_CONTROL_STOP, SERVICE_DEMAND_START, SERVICE_DESCRIPTIONW,
    SERVICE_DISABLED, SERVICE_DRIVER, SERVICE_FILE_SYSTEM_DRIVER, SERVICE_KERNEL_DRIVER,
    SERVICE_PAUSED, SERVICE_PAUSE_PENDING, SERVICE_QUERY_CONFIG, SERVICE_QUERY_STATUS,
    SERVICE_RUNNING, SERVICE_START, SERVICE_START_PENDING, SERVICE_STATE_ALL, SERVICE_STATUS,
    SERVICE_STOP, SERVICE_STOPPED, SERVICE_STOP_PENDING, SERVICE_SYSTEM_START,
    SERVICE_USER_OWN_PROCESS, SERVICE_USER_SHARE_PROCESS, SERVICE_WIN32,
    SERVICE_WIN32_SHARE_PROCESS,
};

use crate::error::WinSysError;
pub use crate::win32::startup_items::{
    list_startup_items, set_launch_at_login, set_startup_enabled,
};
use crate::win32::util::{pwstr_to_string, to_wide_null, AlignedBuf, OwnedScHandle};

/// Enumerates Windows services and kernel drivers via Service Control Manager.
pub fn list_services() -> Result<Vec<ServiceInfo>, WinSysError> {
    // SAFETY: Opens local SCM database for read-only service enumeration.
    let scm = OwnedScHandle(
        unsafe { OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_ENUMERATE_SERVICE) }
            .map_err(|e| WinSysError::from_windows_error("OpenSCManagerW", e))?,
    );

    let mut needed = 0_u32;
    let mut returned = 0_u32;
    let mut buf = AlignedBuf::with_byte_len(64 * 1024);
    loop {
        let res = unsafe {
            EnumServicesStatusExW(
                scm.0,
                SC_ENUM_PROCESS_INFO,
                SERVICE_WIN32 | SERVICE_DRIVER,
                SERVICE_STATE_ALL,
                Some(buf.as_bytes_mut()),
                &mut needed,
                &mut returned,
                None,
                PCWSTR::null(),
            )
        };
        match res {
            Ok(()) => break,
            Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_MORE_DATA) => {
                let next_len = buf.byte_len() + (needed as usize).max(32 * 1024);
                buf.resize_bytes(next_len);
            }
            Err(err) => {
                return Err(WinSysError::from_windows_error(
                    "EnumServicesStatusExW",
                    err,
                ))
            }
        }
    }

    let entries = unsafe {
        std::slice::from_raw_parts(
            buf.as_ptr().cast::<ENUM_SERVICE_STATUS_PROCESSW>(),
            returned as usize,
        )
    };

    let mut services = Vec::with_capacity(entries.len());
    for entry in entries {
        let name = pwstr_to_string(entry.lpServiceName).unwrap_or_default();
        let display_name = pwstr_to_string(entry.lpDisplayName).unwrap_or_else(|| name.clone());
        let st = entry.ServiceStatusProcess;
        let domain = map_service_domain(st.dwServiceType);
        let (startup_type, binary_path, account, description, is_disabled) =
            query_service_details(scm.0, &name);

        let status = if is_disabled && st.dwCurrentState == SERVICE_STOPPED {
            ServiceStatus::Disabled
        } else {
            map_service_status(st.dwCurrentState.0)
        };

        services.push(ServiceInfo {
            name,
            display_name,
            description,
            domain,
            status,
            startup_type,
            pid: (st.dwProcessId > 0).then_some(st.dwProcessId),
            binary_path,
            account,
        });
    }
    Ok(services)
}

fn query_service_details(
    scm: SC_HANDLE,
    name: &str,
) -> (String, Option<String>, Option<String>, Option<String>, bool) {
    let name_w = to_wide_null(name);
    let Ok(raw_svc) = (unsafe { OpenServiceW(scm, PCWSTR(name_w.as_ptr()), SERVICE_QUERY_CONFIG) })
    else {
        return ("Unknown".to_string(), None, None, None, false);
    };
    let svc = OwnedScHandle(raw_svc);

    let mut needed = 0_u32;
    let _ = unsafe { QueryServiceConfigW(svc.0, None, 0, &mut needed) };
    let mut startup = "Unknown".to_string();
    let mut binary_path = None;
    let mut account = None;
    let mut is_disabled = false;

    if needed >= size_of::<QUERY_SERVICE_CONFIGW>() as u32 {
        let mut cfg_buf = AlignedBuf::with_byte_len(needed as usize);
        if unsafe {
            QueryServiceConfigW(
                svc.0,
                Some(cfg_buf.as_mut_ptr().cast::<QUERY_SERVICE_CONFIGW>()),
                cfg_buf.byte_len() as u32,
                &mut needed,
            )
        }
        .is_ok()
        {
            let cfg = unsafe { &*cfg_buf.as_ptr().cast::<QUERY_SERVICE_CONFIGW>() };
            is_disabled = cfg.dwStartType == SERVICE_DISABLED;
            startup = match cfg.dwStartType {
                x if x == SERVICE_AUTO_START => "Automatic",
                x if x == SERVICE_DEMAND_START => "Manual",
                x if x == SERVICE_DISABLED => "Disabled",
                x if x == SERVICE_BOOT_START => "Boot",
                x if x == SERVICE_SYSTEM_START => "System",
                _ => "Unknown",
            }
            .to_string();
            binary_path = pwstr_to_string(cfg.lpBinaryPathName).filter(|s| !s.is_empty());
            account = pwstr_to_string(cfg.lpServiceStartName).filter(|s| !s.is_empty());
        }
    }

    let mut desc_needed = 0_u32;
    let _ =
        unsafe { QueryServiceConfig2W(svc.0, SERVICE_CONFIG_DESCRIPTION, None, &mut desc_needed) };
    let mut description = None;
    if desc_needed >= size_of::<SERVICE_DESCRIPTIONW>() as u32 {
        let mut desc_buf = AlignedBuf::with_byte_len(desc_needed as usize);
        if unsafe {
            QueryServiceConfig2W(
                svc.0,
                SERVICE_CONFIG_DESCRIPTION,
                Some(desc_buf.as_bytes_mut()),
                &mut desc_needed,
            )
        }
        .is_ok()
        {
            let desc = unsafe { &*desc_buf.as_ptr().cast::<SERVICE_DESCRIPTIONW>() };
            description = pwstr_to_string(desc.lpDescription).filter(|s| !s.is_empty());
        }
    }

    (startup, binary_path, account, description, is_disabled)
}

/// Starts a Windows service by SCM service name.
pub fn start_service(name: &str) -> Result<(), WinSysError> {
    let scm = OwnedScHandle(
        unsafe { OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_CONNECT) }
            .map_err(|e| WinSysError::from_windows_error("OpenSCManagerW", e))?,
    );
    let svc = open_service_for_control(scm.0, name, SERVICE_START | SERVICE_QUERY_STATUS)?;
    match unsafe { StartServiceW(svc.0, None) } {
        Ok(()) => Ok(()),
        Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_SERVICE_ALREADY_RUNNING) => Ok(()),
        Err(err) => Err(WinSysError::from_windows_error("StartServiceW", err)),
    }
}

/// Sends `SERVICE_CONTROL_STOP` to a running Windows service.
pub fn stop_service(name: &str) -> Result<(), WinSysError> {
    let scm = OwnedScHandle(
        unsafe { OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_CONNECT) }
            .map_err(|e| WinSysError::from_windows_error("OpenSCManagerW", e))?,
    );
    let svc = open_service_for_control(scm.0, name, SERVICE_STOP | SERVICE_QUERY_STATUS)?;
    let mut status = SERVICE_STATUS::default();
    match unsafe { ControlService(svc.0, SERVICE_CONTROL_STOP, &mut status) } {
        Ok(()) => Ok(()),
        Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_SERVICE_NOT_ACTIVE) => Ok(()),
        Err(err) => Err(WinSysError::from_windows_error("ControlService(STOP)", err)),
    }
}

fn open_service_for_control(
    scm: SC_HANDLE,
    name: &str,
    access: u32,
) -> Result<OwnedScHandle, WinSysError> {
    let name_w = to_wide_null(name);
    let handle = unsafe { OpenServiceW(scm, PCWSTR(name_w.as_ptr()), access) }.map_err(|err| {
        match WIN32_ERROR::from_error(&err) {
            Some(c) if c == ERROR_SERVICE_DOES_NOT_EXIST => {
                WinSysError::ServiceNotFound(name.to_string())
            }
            Some(c) if c == ERROR_ACCESS_DENIED => {
                WinSysError::AccessDenied(format!("service `{name}`: {}", err.message()))
            }
            _ => WinSysError::from_windows_error("OpenServiceW", err),
        }
    })?;
    Ok(OwnedScHandle(handle))
}

fn map_service_domain(raw: ENUM_SERVICE_TYPE) -> WindowsServiceDomain {
    if (raw.0 & 0x40) != 0 || raw == SERVICE_USER_OWN_PROCESS || raw == SERVICE_USER_SHARE_PROCESS {
        WindowsServiceDomain::UserService
    } else if raw == SERVICE_KERNEL_DRIVER {
        WindowsServiceDomain::KernelDriver
    } else if raw == SERVICE_FILE_SYSTEM_DRIVER {
        WindowsServiceDomain::FileSystemDriver
    } else if raw == SERVICE_WIN32_SHARE_PROCESS {
        WindowsServiceDomain::Win32ShareProcess
    } else {
        WindowsServiceDomain::Win32OwnProcess
    }
}

fn map_service_status(state: u32) -> ServiceStatus {
    if state == SERVICE_RUNNING.0 || state == SERVICE_START_PENDING.0 {
        ServiceStatus::Running
    } else if state == SERVICE_STOPPED.0
        || state == SERVICE_STOP_PENDING.0
        || state == SERVICE_PAUSED.0
        || state == SERVICE_PAUSE_PENDING.0
    {
        ServiceStatus::Stopped
    } else {
        ServiceStatus::Unknown
    }
}
