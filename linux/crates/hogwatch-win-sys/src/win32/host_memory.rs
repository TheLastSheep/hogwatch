use std::mem::size_of;

use hogwatch_model::{HostSpecs, MemoryPressureLevel, MemoryTelemetry};
use windows::core::PWSTR;
use windows::Win32::System::ProcessStatus::{GetPerformanceInfo, PERFORMANCE_INFORMATION};
use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;
use windows::Win32::System::SystemInformation::{
    ComputerNameDnsHostname, GetComputerNameExW, GetNativeSystemInfo, GetTickCount64,
    GlobalMemoryStatusEx, MEMORYSTATUSEX, PROCESSOR_ARCHITECTURE_AMD64, PROCESSOR_ARCHITECTURE_ARM,
    PROCESSOR_ARCHITECTURE_ARM64, PROCESSOR_ARCHITECTURE_INTEL, SYSTEM_INFO,
};

use crate::compat::{current_process_arch, format_host_architecture, normalize_windows_os_name};
use crate::error::WinSysError;
use crate::win32::telemetry::CpuTopology;
use crate::win32::util::{read_reg_string, read_windows_build_number};

pub(crate) type PerfCounts = (u32, u32, u32);

pub(crate) fn sample_memory() -> Result<(MemoryTelemetry, Option<PerfCounts>), WinSysError> {
    let mut mem = MEMORYSTATUSEX {
        dwLength: size_of::<MEMORYSTATUSEX>() as u32,
        ..Default::default()
    };
    // SAFETY: `dwLength` is initialized to `size_of::<MEMORYSTATUSEX>()`.
    unsafe { GlobalMemoryStatusEx(&mut mem) }
        .map_err(|e| WinSysError::from_windows_error("GlobalMemoryStatusEx", e))?;

    let mut perf = PERFORMANCE_INFORMATION {
        cb: size_of::<PERFORMANCE_INFORMATION>() as u32,
        ..Default::default()
    };
    let perf_ok = unsafe { GetPerformanceInfo(&mut perf, perf.cb) }.is_ok();

    let total_bytes = mem.ullTotalPhys;
    let available_bytes = mem.ullAvailPhys;
    let used_bytes = total_bytes.saturating_sub(available_bytes);
    let swap_total_bytes = mem.ullTotalPageFile.saturating_sub(total_bytes);
    let commit_total = mem.ullTotalPageFile.saturating_sub(mem.ullAvailPageFile);
    let swap_used_bytes = commit_total
        .saturating_sub(used_bytes)
        .min(swap_total_bytes);
    let used_percent = if total_bytes > 0 {
        (used_bytes as f64 / total_bytes as f64 * 100.0).clamp(0.0, 100.0)
    } else {
        0.0
    };

    let (cached_bytes, committed_bytes, commit_limit_bytes, paged_pool, non_paged_pool, counts) =
        if perf_ok {
            let page = perf.PageSize as u64;
            (
                (perf.SystemCache as u64).saturating_mul(page),
                (perf.CommitTotal as u64).saturating_mul(page),
                (perf.CommitLimit as u64).saturating_mul(page),
                (perf.KernelPaged as u64).saturating_mul(page),
                (perf.KernelNonpaged as u64).saturating_mul(page),
                Some((perf.ProcessCount, perf.ThreadCount, perf.HandleCount)),
            )
        } else {
            (0, commit_total, mem.ullTotalPageFile, 0, 0, None)
        };

    let pressure_level = if used_percent >= 90.0 {
        MemoryPressureLevel::Critical
    } else if used_percent >= 75.0 {
        MemoryPressureLevel::Warning
    } else {
        MemoryPressureLevel::Normal
    };

    Ok((
        MemoryTelemetry {
            total_bytes,
            used_bytes,
            available_bytes,
            cached_bytes,
            committed_bytes,
            commit_limit_bytes,
            paged_pool_bytes: paged_pool,
            non_paged_pool_bytes: non_paged_pool,
            swap_used_bytes,
            swap_total_bytes,
            used_percent,
            pressure_level,
        },
        counts,
    ))
}

pub(crate) fn query_host_specs(topology: &CpuTopology, total_memory_bytes: u64) -> HostSpecs {
    let mut host_buf = [0_u16; 256];
    let mut host_len = host_buf.len() as u32;
    let hostname = if unsafe {
        GetComputerNameExW(
            ComputerNameDnsHostname,
            Some(PWSTR(host_buf.as_mut_ptr())),
            &mut host_len,
        )
    }
    .is_ok()
    {
        String::from_utf16_lossy(&host_buf[..(host_len as usize).min(host_buf.len())])
    } else {
        "WINDOWS-HOST".to_string()
    };

    let mut sys_info = SYSTEM_INFO::default();
    unsafe { GetNativeSystemInfo(&mut sys_info) };
    let arch = unsafe { sys_info.Anonymous.Anonymous.wProcessorArchitecture };
    let native_arch = if arch == PROCESSOR_ARCHITECTURE_AMD64 {
        "x86_64"
    } else if arch == PROCESSOR_ARCHITECTURE_ARM64 {
        "aarch64"
    } else if arch == PROCESSOR_ARCHITECTURE_INTEL {
        "x86"
    } else if arch == PROCESSOR_ARCHITECTURE_ARM {
        "arm"
    } else {
        "unknown"
    };
    let architecture = format_host_architecture(native_arch, current_process_arch());

    let reg_cv = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
    let build_num = read_windows_build_number();
    let raw_product = read_reg_string(HKEY_LOCAL_MACHINE, reg_cv, "ProductName")
        .unwrap_or_else(|| "Windows".to_string());
    let os_name = normalize_windows_os_name(&raw_product, build_num);
    let os_version = read_reg_string(HKEY_LOCAL_MACHINE, reg_cv, "DisplayVersion")
        .or_else(|| read_reg_string(HKEY_LOCAL_MACHINE, reg_cv, "ReleaseId"))
        .unwrap_or_else(|| "Windows".to_string());
    let os_build = if build_num > 0 {
        build_num.to_string()
    } else {
        read_reg_string(HKEY_LOCAL_MACHINE, reg_cv, "CurrentBuildNumber").unwrap_or_default()
    };
    let cpu_reg = r"HARDWARE\DESCRIPTION\System\CentralProcessor\0";
    let cpu_brand = read_reg_string(HKEY_LOCAL_MACHINE, cpu_reg, "ProcessorNameString")
        .or_else(|| read_reg_string(HKEY_LOCAL_MACHINE, cpu_reg, "Identifier"))
        .or_else(|| read_reg_string(HKEY_LOCAL_MACHINE, cpu_reg, "VendorIdentifier"))
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("Windows CPU ({native_arch})"));

    HostSpecs {
        hostname,
        os_name,
        os_version,
        os_build,
        architecture,
        cpu_brand,
        physical_cores: topology.physical_cores,
        logical_cores: topology.logical_cores,
        total_memory_bytes,
        uptime_seconds: unsafe { GetTickCount64() } / 1000,
    }
}
