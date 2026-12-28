use std::collections::HashMap;
use std::mem::{offset_of, size_of};
use std::ptr;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use hogwatch_model::{CoreKind, CoreLoad, CpuTelemetry, SystemSnapshot};
use windows::Wdk::System::SystemInformation::{
    NtQuerySystemInformation, SystemProcessorPerformanceInformation,
};
use windows::Win32::Foundation::FILETIME;
use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;
use windows::Win32::System::SystemInformation::{
    GetLogicalProcessorInformationEx, GetNativeSystemInfo, GetTickCount64, RelationProcessorCore,
    GROUP_AFFINITY, LOGICAL_PROCESSOR_RELATIONSHIP, PROCESSOR_RELATIONSHIP, SYSTEM_INFO,
    SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX,
};
use windows::Win32::System::Threading::GetSystemTimes;
use windows::Win32::System::WindowsProgramming::SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION;

use crate::error::WinSysError;
use crate::win32::hardware::{self, PdhGpuMonitor};
use crate::win32::host_memory::{query_host_specs, sample_memory};
use crate::win32::network_files;
use crate::win32::process_enum::sample_processes;
use crate::win32::util::{
    filetime_to_u64, is_current_process_elevated, read_reg_dword, AlignedBuf,
};
use crate::win32::Win32State;

#[derive(Clone)]
pub(crate) struct CpuTopology {
    pub physical_cores: u32,
    pub logical_cores: u32,
    pub p_core_count: u32,
    pub e_core_count: u32,
    pub core_kinds: Vec<(u8, CoreKind)>,
}

/// Collects a full live [`SystemSnapshot`] from native Windows APIs.
pub(crate) fn collect_snapshot(state: &mut Win32State) -> Result<SystemSnapshot, WinSysError> {
    let now = Instant::now();
    let elapsed_secs = state
        .prev_sample_at
        .map(|prev| now.duration_since(prev).as_secs_f64().max(0.05))
        .unwrap_or(1.0);
    state.prev_sample_at = Some(now);

    if !state.pdh_initialized {
        state.pdh_gpu = PdhGpuMonitor::try_new();
        state.pdh_initialized = true;
    }

    let topology = state
        .topology
        .get_or_insert_with(query_cpu_topology)
        .clone();
    let (memory, perf_counts) = sample_memory()?;
    let (gpus, cpu_perf_pct) = hardware::sample_gpus(state.pdh_gpu.as_mut());
    let cpu = sample_cpu(state, &topology, cpu_perf_pct)?;
    let (processes, proc_threads, proc_handles) =
        sample_processes(state, elapsed_secs, topology.logical_cores)?;

    let proc_names: HashMap<u32, String> =
        processes.iter().map(|p| (p.pid, p.name.clone())).collect();
    let disks = hardware::sample_disks(state, elapsed_secs);
    let networks = network_files::sample_networks(state, elapsed_secs);
    let connections = network_files::sample_connections(&proc_names);
    let battery = hardware::sample_battery();

    // SAFETY: `GetTickCount64` has no preconditions.
    let uptime_seconds = unsafe { GetTickCount64() } / 1000;
    let mut host_specs = state
        .host_specs
        .get_or_insert_with(|| query_host_specs(&topology, memory.total_bytes))
        .clone();
    host_specs.uptime_seconds = uptime_seconds;

    let (process_count, thread_count, handle_count) = match perf_counts {
        Some((p, t, h)) => (p.max(processes.len() as u32), t, h),
        None => (processes.len() as u32, proc_threads, proc_handles),
    };

    let timestamp_unix = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);

    Ok(SystemSnapshot {
        timestamp_unix,
        uptime_seconds,
        cpu,
        memory,
        disks,
        networks,
        gpus,
        battery,
        processes,
        connections,
        process_count,
        thread_count,
        handle_count,
        is_elevated: is_current_process_elevated(),
        host_specs,
    })
}

fn query_cpu_topology() -> CpuTopology {
    let mut len = 0_u32;
    let _ = unsafe { GetLogicalProcessorInformationEx(RelationProcessorCore, None, &mut len) };
    if len == 0 {
        return fallback_topology();
    }
    let mut buf = AlignedBuf::with_byte_len(len as usize);
    if unsafe {
        GetLogicalProcessorInformationEx(
            RelationProcessorCore,
            Some(buf.as_mut_ptr().cast()),
            &mut len,
        )
    }
    .is_err()
    {
        return fallback_topology();
    }

    let mut records: Vec<(u8, u32)> = Vec::new();
    let mut offset = 0_usize;
    let valid_len = (len as usize).min(buf.byte_len());
    let raw = buf.as_bytes();
    let rel_off = offset_of!(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Relationship);
    let size_off = offset_of!(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Size);
    let anon_off = offset_of!(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Anonymous);
    let eff_off = anon_off + offset_of!(PROCESSOR_RELATIONSHIP, EfficiencyClass);
    let gcount_off = anon_off + offset_of!(PROCESSOR_RELATIONSHIP, GroupCount);
    let gmask_off = anon_off + offset_of!(PROCESSOR_RELATIONSHIP, GroupMask);

    while offset.checked_add(anon_off).is_some_and(|e| e <= valid_len) {
        // SAFETY: `raw` is 8-byte aligned and at least `anon_off` bytes remain at `offset`.
        let base = unsafe { raw.as_ptr().add(offset) };
        let rec_size = unsafe { ptr::read_unaligned(base.add(size_off).cast::<u32>()) } as usize;
        let relationship = unsafe {
            ptr::read_unaligned(base.add(rel_off).cast::<LOGICAL_PROCESSOR_RELATIONSHIP>())
        };
        if rec_size < anon_off || offset.checked_add(rec_size).is_none_or(|e| e > valid_len) {
            break;
        }
        if relationship == RelationProcessorCore && rec_size >= gmask_off {
            // SAFETY: Header bytes within `rec_size` are valid for `PROCESSOR_RELATIONSHIP`.
            let eff_class = unsafe { base.add(eff_off).read() };
            let gcount =
                usize::from(unsafe { ptr::read_unaligned(base.add(gcount_off).cast::<u16>()) });
            let Some(masks_end) = gcount
                .checked_mul(size_of::<GROUP_AFFINITY>())
                .and_then(|bytes| gmask_off.checked_add(bytes))
            else {
                break;
            };
            let logical_in_core = if gcount > 0 && masks_end <= rec_size {
                (0..gcount)
                    .map(|idx| {
                        // SAFETY: `gmask_off + idx * size_of::<GROUP_AFFINITY>() + size <= rec_size`.
                        let ga = unsafe {
                            ptr::read_unaligned(
                                base.add(gmask_off + idx * size_of::<GROUP_AFFINITY>())
                                    .cast::<GROUP_AFFINITY>(),
                            )
                        };
                        ga.Mask.count_ones()
                    })
                    .sum::<u32>()
                    .max(1)
            } else {
                1
            };
            records.push((eff_class, logical_in_core));
        }
        let Some(next) = offset.checked_add(rec_size) else {
            break;
        };
        offset = next;
    }
    if records.is_empty() {
        return fallback_topology();
    }

    let min_class = records.iter().map(|(c, _)| *c).min().unwrap_or(0);
    let max_class = records.iter().map(|(c, _)| *c).max().unwrap_or(0);
    let is_hybrid = max_class > min_class;

    let mut p_cores = 0_u32;
    let mut e_cores = 0_u32;
    let mut core_kinds = Vec::new();
    for (eff_class, logical_cnt) in records {
        let kind = if !is_hybrid {
            p_cores += 1;
            CoreKind::Standard
        } else if eff_class > min_class {
            p_cores += 1;
            CoreKind::Performance
        } else {
            e_cores += 1;
            CoreKind::Efficiency
        };
        for _ in 0..logical_cnt {
            core_kinds.push((eff_class, kind));
        }
    }

    CpuTopology {
        physical_cores: p_cores + e_cores,
        logical_cores: core_kinds.len() as u32,
        p_core_count: p_cores,
        e_core_count: e_cores,
        core_kinds,
    }
}

fn fallback_topology() -> CpuTopology {
    let mut sys = SYSTEM_INFO::default();
    unsafe { GetNativeSystemInfo(&mut sys) };
    let logical = sys.dwNumberOfProcessors.max(1);
    CpuTopology {
        physical_cores: logical,
        logical_cores: logical,
        p_core_count: logical,
        e_core_count: 0,
        core_kinds: vec![(0, CoreKind::Standard); logical as usize],
    }
}

fn sample_cpu(
    state: &mut Win32State,
    topology: &CpuTopology,
    cpu_perf_pct: Option<f64>,
) -> Result<CpuTelemetry, WinSysError> {
    let mut idle_ft = FILETIME::default();
    let mut kernel_ft = FILETIME::default();
    let mut user_ft = FILETIME::default();
    unsafe { GetSystemTimes(Some(&mut idle_ft), Some(&mut kernel_ft), Some(&mut user_ft)) }
        .map_err(|e| WinSysError::from_windows_error("GetSystemTimes", e))?;

    let cur = (
        filetime_to_u64(idle_ft),
        filetime_to_u64(kernel_ft),
        filetime_to_u64(user_ft),
    );
    let (user_pct, kernel_pct, total_pct, idle_pct) = match state.prev_sys_times {
        Some(prev) => compute_cpu_deltas(prev, cur),
        None => (0.0, 0.0, 0.0, 100.0),
    };
    state.prev_sys_times = Some(cur);

    let core_loads = sample_per_core_loads(state, topology);
    let base_mhz = read_reg_dword(
        HKEY_LOCAL_MACHINE,
        r"HARDWARE\DESCRIPTION\System\CentralProcessor\0",
        "~MHz",
    );
    let frequency_ghz = base_mhz.map(|mhz| {
        let scale = cpu_perf_pct
            .map(|p| (p / 100.0).clamp(0.1, 3.0))
            .unwrap_or(1.0);
        (f64::from(mhz) * scale) / 1000.0
    });

    Ok(CpuTelemetry {
        total_percent: total_pct,
        user_percent: user_pct,
        kernel_percent: kernel_pct,
        idle_percent: idle_pct,
        frequency_ghz,
        package_watts: None,
        temperature_celsius: None,
        physical_cores: topology.physical_cores,
        logical_cores: topology.logical_cores,
        p_core_count: topology.p_core_count,
        e_core_count: topology.e_core_count,
        core_loads,
    })
}

fn sample_per_core_loads(state: &mut Win32State, topology: &CpuTopology) -> Vec<CoreLoad> {
    let count = topology.logical_cores.max(1) as usize;
    let mut buf = vec![SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION::default(); count];
    let mut ret_len = 0_u32;
    let status = unsafe {
        NtQuerySystemInformation(
            SystemProcessorPerformanceInformation,
            buf.as_mut_ptr().cast(),
            (buf.len() * size_of::<SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION>()) as u32,
            &mut ret_len,
        )
    };
    if status.is_err() {
        return Vec::new();
    }
    let valid =
        (ret_len as usize / size_of::<SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION>()).min(count);
    let mut next_prev = Vec::with_capacity(valid);
    let mut loads = Vec::with_capacity(valid);

    for (idx, item) in buf[..valid].iter().enumerate() {
        let cur = (
            item.IdleTime.max(0) as u64,
            item.KernelTime.max(0) as u64,
            item.UserTime.max(0) as u64,
        );
        let (u_pct, k_pct, t_pct, _) = state
            .prev_core_times
            .get(idx)
            .map(|&prev| compute_cpu_deltas(prev, cur))
            .unwrap_or((0.0, 0.0, 0.0, 100.0));
        next_prev.push(cur);
        let (eff_class, kind) = topology
            .core_kinds
            .get(idx)
            .copied()
            .unwrap_or((0, CoreKind::Standard));
        loads.push(CoreLoad {
            index: idx as u32,
            efficiency_class: eff_class,
            kind,
            percent: t_pct,
            user_percent: u_pct,
            kernel_percent: k_pct,
        });
    }
    state.prev_core_times = next_prev;
    loads
}

fn compute_cpu_deltas(prev: (u64, u64, u64), cur: (u64, u64, u64)) -> (f64, f64, f64, f64) {
    let d_idle = cur.0.saturating_sub(prev.0);
    let d_kernel_inc_idle = cur.1.saturating_sub(prev.1);
    let d_user = cur.2.saturating_sub(prev.2);
    let d_total = d_kernel_inc_idle.saturating_add(d_user);
    if d_total == 0 {
        return (0.0, 0.0, 0.0, 100.0);
    }
    let d_kernel = d_kernel_inc_idle.saturating_sub(d_idle);
    let user_pct = (d_user as f64 / d_total as f64 * 100.0).clamp(0.0, 100.0);
    let kernel_pct = (d_kernel as f64 / d_total as f64 * 100.0).clamp(0.0, 100.0);
    let total_pct = (user_pct + kernel_pct).clamp(0.0, 100.0);
    let idle_pct = (100.0 - total_pct).clamp(0.0, 100.0);
    (user_pct, kernel_pct, total_pct, idle_pct)
}
