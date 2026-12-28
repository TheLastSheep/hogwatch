use thiserror::Error;

/// Error returned by platform telemetry collectors and OS control backends.
#[derive(Debug, Error)]
pub enum WinSysError {
    #[error("Win32 API `{operation}` failed (error {code}): {message}")]
    Win32 {
        operation: &'static str,
        code: u32,
        message: String,
    },
    #[error("NTAPI `{operation}` failed with NTSTATUS {status:#010X}")]
    NtStatus {
        operation: &'static str,
        status: i32,
    },
    #[error("COM/DXGI/DWM `{operation}` failed with HRESULT {code:#010X}: {message}")]
    HResult {
        operation: &'static str,
        code: i32,
        message: String,
    },
    #[error("PDH `{operation}` failed with status {status:#010X}")]
    Pdh {
        operation: &'static str,
        status: u32,
    },
    #[error("process {0} was not found")]
    ProcessNotFound(u32),
    #[error("service `{0}` was not found")]
    ServiceNotFound(String),
    #[error("startup item `{0}` was not found")]
    StartupItemNotFound(String),
    #[error("access denied: {0}")]
    AccessDenied(String),
    #[error("invalid handle: {0}")]
    InvalidHandle(String),
    #[error("invalid argument: {0}")]
    InvalidArgument(String),
    #[error("internal state lock poisoned: {0}")]
    LockPoisoned(String),
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("unsupported operation: {0}")]
    Unsupported(String),
}

impl WinSysError {
    /// Builds a [`WinSysError::Win32`] error with an explicit error code and message.
    pub fn win32(operation: &'static str, code: u32, message: impl Into<String>) -> Self {
        if code == 5 {
            return Self::AccessDenied(format!("{operation}: {}", message.into()));
        }
        Self::Win32 {
            operation,
            code,
            message: message.into(),
        }
    }

    /// Builds a [`WinSysError::NtStatus`] error from a native NT status code.
    pub fn ntstatus(operation: &'static str, status: i32) -> Self {
        Self::NtStatus { operation, status }
    }

    /// Builds a [`WinSysError::HResult`] error from a COM/DWM/DXGI HRESULT.
    pub fn hresult(operation: &'static str, code: i32, message: impl Into<String>) -> Self {
        if code as u32 == 0x8007_0005 {
            return Self::AccessDenied(format!("{operation}: {}", message.into()));
        }
        Self::HResult {
            operation,
            code,
            message: message.into(),
        }
    }

    /// Builds a [`WinSysError::Pdh`] error from a Performance Data Helper status code.
    pub fn pdh(operation: &'static str, status: u32) -> Self {
        Self::Pdh { operation, status }
    }
}
