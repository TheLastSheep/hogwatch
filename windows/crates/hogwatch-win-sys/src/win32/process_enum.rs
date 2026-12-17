use std::collections::HashMap;
use std::mem::size_of;

use hogwatch_model::{ProcessCategory, ProcessInfo};
use windows::core::PWSTR;
use windows::Wdk::System::SystemInformation::{NtQuerySystemInformation, SystemProcessInformation};
use windows::Win32::Foundation::{
    FILETIME, HANDLE, STATUS_BUFFER_TOO_SMALL, STATUS_INFO_LENGTH_MISMATCH,
};
use windows::Win32::Storage::Packaging::Appx::GetPackageFamilyName;
use windows::Win32::System::ProcessStatus::{
    GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS, PROCESS_MEMORY_COUNTERS_EX,
};
use windows::Win32::System::Threading::{
    GetPriorityClass, GetProcessHandleCount, GetProcessInformation, GetProcessIoCounters,
    GetProcessTimes, OpenProcess, ProcessPowerThrottling, QueryFullProcessImageNameW, IO_COUNTERS,
    PROCESS_NAME_WIN32, PROCESS_POWER_THROTTLING_CURRENT_VERSION,
    PROCESS_POWER_THROTTLING_EXECUTION_SPEED, PROCESS_POWER_THROTTLING_STATE,
    PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows::Win32::System::WindowsProgramming::{
    SYSTEM_PROCESS_INFORMATION, SYSTEM_THREAD_INFORMATION,
};

use crate::error::WinSysError;
use crate::traits::WindowsPriorityClass;
use crate::win32::util::{
    filetime_100ns_to_secs, filetime_100ns_to_unix, filetime_to_u64, query_process_token_info,
    wide_slice_to_string, OwnedHandle,
};
use crate::win32::{ProcDeltaBaseline, Win32State};

/// Enumerates live processes via `NtQuerySystemInformation` and enriches accessible PIDs via Win32.
pub(crate) fn sample_processes(
    state: &mut Win32State,
    elapsed_secs: f64,
    logical_cores: u32,
) -> Result<(Vec<ProcessInfo>, u32, u32), WinSysError> {
    let mut cap = 512 * 1024_usize;
    let mut buf = vec![0_u64; cap.div_ceil(size_of::<u64>())];
    loop {
        let mut ret_len = 0_u32;
        let status = unsafe {
            NtQuerySystemInformation(
                SystemProcessInformation,
                buf.as_mut_ptr().cast(),
                (buf.len() * size_of::<u64>()) as u32,
                &mut ret_len,
            )
        };
        if status.is_ok() {
            break;
        }
        if status == STATUS_INFO_LENGTH_MISMATCH || status == STATUS_BUFFER_TOO_SMALL {
            cap = ((ret_len as usize).max(cap * 2)).min(64 * 1024 * 1024);
            buf.resize(cap.div_ceil(size_of::<u64>()), 0);
            continue;
        }
        return Err(WinSysError::ntstatus("NtQuerySystemInformation", status.0));
    }

    let raw_bytes = unsafe {
        std::slice::from_raw_parts(buf.as_ptr().cast::<u8>(), buf.len() * size_of::<u64>())
    };
    let mut offset = 0_usize;
    let mut procs = Vec::new();
    let mut next_baselines = HashMap::new();
    let mut total_threads = 0_u32;
    let mut total_handles = 0_u32;
    let cpu_denom = elapsed_secs.max(0.05) * f64::from(logical_cores.max(1));

    while offset + size_of::<SYSTEM_PROCESS_INFORMATION>() <= raw_bytes.len() {
        let spi = unsafe {
            &*raw_bytes[offset..]
                .as_ptr()
                .cast::<SYSTEM_PROCESS_INFORMATION>()
        };
        let pid = spi.UniqueProcessId.0 as usize as u32;
        let ppid = spi.Reserved2 as usize as u32;
        total_threads = total_threads.saturating_add(spi.NumberOfThreads);
        total_handles = total_handles.saturating_add(spi.HandleCount);

        let name = decode_process_name(pid, spi);
        let is_suspended = detect_all_threads_suspended(raw_bytes, offset, spi.NumberOfThreads);
        procs.push(build_process_entry(
            spi,
            pid,
            ppid,
            name,
            is_suspended,
            state,
            elapsed_secs,
            cpu_denom,
            &mut next_baselines,
        ));

        if spi.NextEntryOffset == 0 {
            break;
        }
        let Some(next) = offset.checked_add(spi.NextEntryOffset as usize) else {
            break;
        };
        offset = next;
    }

    state.prev_procs = next_baselines;
    Ok((procs, total_threads, total_handles))
}

fn decode_process_name(pid: u32, spi: &SYSTEM_PROCESS_INFORMATION) -> String {
    if pid == 0 {
        return "System Idle Process".to_string();
    }
    if !spi.ImageName.Buffer.is_null() && spi.ImageName.Length > 0 {
        let count = usize::from(spi.ImageName.Length / 2);
        let slice = unsafe { std::slice::from_raw_parts(spi.ImageName.Buffer.as_ptr(), count) };
        String::from_utf16_lossy(slice)
    } else {
        format!("pid:{pid}")
    }
}

#[allow(clippy::too_many_arguments)]
fn build_process_entry(
    spi: &SYSTEM_PROCESS_INFORMATION,
    pid: u32,
    ppid: u32,
    name: String,
    is_suspended: bool,
    state: &Win32State,
    elapsed_secs: f64,
    cpu_denom: f64,
    next_baselines: &mut HashMap<u32, ProcDeltaBaseline>,
) -> ProcessInfo {
    let nt_create = i64::from_le_bytes(spi.Reserved1[24..32].try_into().unwrap_or([0; 8]));
    let nt_user = i64::from_le_bytes(spi.Reserved1[32..40].try_into().unwrap_or([0; 8]));
    let nt_kernel = i64::from_le_bytes(spi.Reserved1[40..48].try_into().unwrap_or([0; 8]));

    let mut user_100ns = nt_user.max(0) as u64;
    let mut kernel_100ns = nt_kernel.max(0) as u64;
    let mut start_unix = filetime_100ns_to_unix(nt_create.max(0) as u64);
    let mut working_set = spi.WorkingSetSize as u64;
    let mut private_bytes = spi.PrivatePageCount as u64;
    let mut handle_count = spi.HandleCount;
    let mut read_bytes = spi.Reserved7[3].max(0) as u64;
    let mut write_bytes = spi.Reserved7[4].max(0) as u64;
    let mut executable_path = None;
    let mut bundle_id = None;
    let mut username = None;
    let mut priority_nice = 0_i32;
    let mut efficiency_mode = false;
    let mut is_elevated = false;

    if pid > 0 {
        if let Ok(raw_h) = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) } {
            let h = OwnedHandle(raw_h);
            executable_path = query_image_path(h.0);
            bundle_id = query_appx_family(h.0);
            let (mem_ws, mem_priv) = query_process_mem(h.0);
            if mem_ws > 0 {
                working_set = mem_ws;
            }
            if mem_priv > 0 {
                private_bytes = mem_priv;
            }
            if let Some((r, w)) = query_process_io(h.0) {
                read_bytes = r;
                write_bytes = w;
            }
            let mut hc = 0_u32;
            if unsafe { GetProcessHandleCount(h.0, &mut hc) }.is_ok() {
                handle_count = hc;
            }
            if let Some((st, k, u)) = query_process_times(h.0) {
                start_unix = st.or(start_unix);
                kernel_100ns = k;
                user_100ns = u;
            }
            let prio_flag = unsafe { GetPriorityClass(h.0) };
            if let Some(cls) = WindowsPriorityClass::from_win32_flag(prio_flag) {
                priority_nice = i32::from(cls.canonical_nice());
            }
            efficiency_mode = query_eco_qos(h.0);
            let (elev, user) = query_process_token_info(h.0);
            is_elevated = elev;
            username = user;
        }
    }

    let total_cpu_100ns = user_100ns.saturating_add(kernel_100ns);
    let (cpu_pct, disk_r_bps, disk_w_bps) = if let Some(prev) = state.prev_procs.get(&pid) {
        let d_cpu_secs = filetime_100ns_to_secs(total_cpu_100ns.saturating_sub(prev.cpu_100ns));
        let d_r = read_bytes.saturating_sub(prev.read_bytes);
        let d_w = write_bytes.saturating_sub(prev.write_bytes);
        (
            (d_cpu_secs / cpu_denom * 100.0).clamp(0.0, 100.0),
            (d_r as f64 / elapsed_secs.max(0.05)).round() as u64,
            (d_w as f64 / elapsed_secs.max(0.05)).round() as u64,
        )
    } else {
        (0.0, 0, 0)
    };
    next_baselines.insert(
        pid,
        ProcDeltaBaseline {
            cpu_100ns: total_cpu_100ns,
            read_bytes,
            write_bytes,
        },
    );

    let category = classify_process(pid, &name, executable_path.as_deref(), username.as_deref());
    let display_name = name.strip_suffix(".exe").unwrap_or(&name).to_string();

    ProcessInfo {
        pid,
        ppid,
        name,
        display_name,
        bundle_id,
        executable_path,
        command_line: None,
        username,
        category,
        cpu_percent: cpu_pct,
        cpu_user_seconds: filetime_100ns_to_secs(user_100ns),
        cpu_kernel_seconds: filetime_100ns_to_secs(kernel_100ns),
        memory_bytes: working_set,
        private_bytes,
        disk_read_bps: disk_r_bps,
        disk_write_bps: disk_w_bps,
        network_bps: 0,
        gpu_percent: 0.0,
        threads: spi.NumberOfThreads,
        handle_count,
        priority_nice,
        efficiency_mode,
        is_suspended,
        is_elevated,
        start_time_unix: start_unix,
    }
}

fn detect_all_threads_suspended(raw: &[u8], proc_offset: usize, num_threads: u32) -> bool {
    if num_threads == 0 {
        return false;
    }
    let Some(threads_start) = proc_offset.checked_add(size_of::<SYSTEM_PROCESS_INFORMATION>())
    else {
        return false;
    };
    let needed = (num_threads as usize).saturating_mul(size_of::<SYSTEM_THREAD_INFORMATION>());
    let Some(threads_end) = threads_start.checked_add(needed) else {
        return false;
    };
    if threads_end > raw.len() {
        return false;
    }
    let threads = unsafe {
        std::slice::from_raw_parts(
            raw[threads_start..]
                .as_ptr()
                .cast::<SYSTEM_THREAD_INFORMATION>(),
            num_threads as usize,
        )
    };
    threads
        .iter()
        .all(|t| t.ThreadState == 5 && t.WaitReason == 5)
}

fn query_image_path(handle: HANDLE) -> Option<String> {
    let mut buf = vec![0_u16; 1024];
    let mut len = buf.len() as u32;
    unsafe {
        QueryFullProcessImageNameW(
            handle,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut len,
        )
    }
    .ok()?;
    Some(String::from_utf16_lossy(
        &buf[..(len as usize).min(buf.len())],
    ))
}

fn query_appx_family(handle: HANDLE) -> Option<String> {
    let mut len = 128_u32;
    let mut buf = vec![0_u16; len as usize];
    let err = unsafe { GetPackageFamilyName(handle, &mut len, Some(PWSTR(buf.as_mut_ptr()))) };
    (err.0 == 0 && len > 1).then(|| wide_slice_to_string(&buf[..(len as usize).min(buf.len())]))
}

fn query_process_mem(handle: HANDLE) -> (u64, u64) {
    let mut pmc = PROCESS_MEMORY_COUNTERS_EX {
        cb: size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32,
        ..Default::default()
    };
    let ok = unsafe {
        GetProcessMemoryInfo(
            handle,
            (&mut pmc as *mut PROCESS_MEMORY_COUNTERS_EX).cast::<PROCESS_MEMORY_COUNTERS>(),
            pmc.cb,
        )
    }
    .is_ok();
    if ok {
        (pmc.WorkingSetSize as u64, pmc.PrivateUsage as u64)
    } else {
        (0, 0)
    }
}

fn query_process_io(handle: HANDLE) -> Option<(u64, u64)> {
    let mut io = IO_COUNTERS::default();
    unsafe { GetProcessIoCounters(handle, &mut io) }.ok()?;
    Some((io.ReadTransferCount, io.WriteTransferCount))
}

fn query_process_times(handle: HANDLE) -> Option<(Option<i64>, u64, u64)> {
    let (mut c, mut e, mut k, mut u) = (
        FILETIME::default(),
        FILETIME::default(),
        FILETIME::default(),
        FILETIME::default(),
    );
    unsafe { GetProcessTimes(handle, &mut c, &mut e, &mut k, &mut u) }.ok()?;
    Some((
        filetime_100ns_to_unix(filetime_to_u64(c)),
        filetime_to_u64(k),
        filetime_to_u64(u),
    ))
}

fn query_eco_qos(handle: HANDLE) -> bool {
    let mut pt = PROCESS_POWER_THROTTLING_STATE {
        Version: PROCESS_POWER_THROTTLING_CURRENT_VERSION,
        ..Default::default()
    };
    let ok = unsafe {
        GetProcessInformation(
            handle,
            ProcessPowerThrottling,
            (&mut pt as *mut PROCESS_POWER_THROTTLING_STATE).cast(),
            size_of::<PROCESS_POWER_THROTTLING_STATE>() as u32,
        )
    }
    .is_ok();
    ok && (pt.StateMask & PROCESS_POWER_THROTTLING_EXECUTION_SPEED) != 0
}

fn classify_process(
    pid: u32,
    name: &str,
    exe_path: Option<&str>,
    username: Option<&str>,
) -> ProcessCategory {
    if pid <= 4
        || name.eq_ignore_ascii_case("Registry")
        || name.eq_ignore_ascii_case("Memory Compression")
    {
        return ProcessCategory::System;
    }
    if let Some(user) = username {
        if user.to_ascii_uppercase().starts_with("NT AUTHORITY\\") {
            return ProcessCategory::System;
        }
    }
    if let Some(path) = exe_path {
        let lower = path.to_ascii_lowercase();
        let is_win_sys_dir = lower.contains(r"\windows\system32\")
            || lower.contains(r"\windows\syswow64\")
            || lower.contains(r"\windows\sysarm32\");
        if is_win_sys_dir && !name.eq_ignore_ascii_case("cmd.exe") {
            return ProcessCategory::Background;
        }
    }
    ProcessCategory::Application
}
