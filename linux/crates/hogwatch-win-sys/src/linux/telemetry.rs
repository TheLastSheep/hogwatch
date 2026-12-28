//! Linux CPU, memory, DRM GPU, power_supply, and HostSpecs collectors.

use std::collections::{BTreeSet, HashSet};
use std::ffi::CStr;
use std::fs;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use hogwatch_model::{
    BatteryTelemetry, CoreKind, CoreLoad, CpuTelemetry, GpuTelemetry, HostSpecs, MemoryTelemetry,
    SystemSnapshot,
};

use super::control::collect_processes_and_socket_owners;
use super::io_net::{collect_disks, collect_networks, collect_sockets};
use super::LinuxDeltaState;
use crate::error::WinSysError;
use crate::linux_parsers::{
    parse_cpuinfo_brand, parse_os_release, parse_proc_meminfo, parse_proc_stat, parse_proc_uptime,
    CpuJiffies,
};

pub(crate) fn collect_snapshot(state: &mut LinuxDeltaState) -> Result<SystemSnapshot, WinSysError> {
    let now = Instant::now();
    let dt_secs = state
        .last_sample_at
        .map(|prev| now.duration_since(prev).as_secs_f64().max(0.05))
        .unwrap_or(1.0);
    state.last_sample_at = Some(now);

    let timestamp_unix = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);

    let cpu_raw = fs::read_to_string("/proc/stat").unwrap_or_default();
    let (total_jiffies, core_jiffies) = parse_proc_stat(&cpu_raw);
    let meminfo_raw = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let memory = parse_proc_meminfo(&meminfo_raw);
    let uptime_raw = fs::read_to_string("/proc/uptime").unwrap_or_default();
    let uptime_seconds = parse_proc_uptime(&uptime_raw);
    let clk_tck = unsafe { libc::sysconf(libc::_SC_CLK_TCK) }.max(1) as f64;

    let cpu = build_cpu_telemetry(state, total_jiffies, &core_jiffies, now);
    let total_cpu_delta = state
        .prev_cpu_total
        .map(|p| total_jiffies.total().saturating_sub(p.total()))
        .unwrap_or(0);
    state.prev_cpu_total = Some(total_jiffies);

    let disks = collect_disks(state, dt_secs);
    let networks = collect_networks(state, dt_secs);
    let gpus = collect_gpus();
    let battery = collect_battery();

    let (processes, thread_count, handle_count, socket_owners) =
        collect_processes_and_socket_owners(
            state,
            total_cpu_delta,
            cpu.logical_cores,
            dt_secs,
            clk_tck,
        );
    let connections = collect_sockets(&socket_owners);

    let cpuinfo_raw = fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
    let os_release_raw = fs::read_to_string("/etc/os-release").unwrap_or_default();
    let host_specs = build_host_specs(&cpuinfo_raw, &os_release_raw, &cpu, &memory, uptime_seconds);
    let is_elevated = unsafe { libc::geteuid() == 0 };

    Ok(SystemSnapshot {
        timestamp_unix,
        uptime_seconds,
        cpu,
        memory,
        disks,
        networks,
        gpus,
        battery,
        process_count: processes.len() as u32,
        processes,
        connections,
        thread_count,
        handle_count,
        is_elevated,
        host_specs,
    })
}

fn cpu_percentages(cur: CpuJiffies, prev: Option<CpuJiffies>) -> (f64, f64, f64, f64) {
    let delta = if let Some(p) = prev {
        CpuJiffies {
            user: cur.user.saturating_sub(p.user),
            nice: cur.nice.saturating_sub(p.nice),
            system: cur.system.saturating_sub(p.system),
            idle: cur.idle.saturating_sub(p.idle),
            iowait: cur.iowait.saturating_sub(p.iowait),
            irq: cur.irq.saturating_sub(p.irq),
            softirq: cur.softirq.saturating_sub(p.softirq),
            steal: cur.steal.saturating_sub(p.steal),
        }
    } else {
        cur
    };
    let total = delta.total();
    if total == 0 {
        return (0.0, 0.0, 0.0, 100.0);
    }
    let user = delta.user.saturating_add(delta.nice) as f64 / total as f64 * 100.0;
    let kernel = delta.kernel() as f64 / total as f64 * 100.0;
    let busy = (delta.busy() as f64 / total as f64 * 100.0).clamp(0.0, 100.0);
    let idle = (100.0 - busy).clamp(0.0, 100.0);
    (busy, user.clamp(0.0, 100.0), kernel.clamp(0.0, 100.0), idle)
}

fn build_cpu_telemetry(
    state: &mut LinuxDeltaState,
    total_jiffies: CpuJiffies,
    cores: &[(u32, CpuJiffies)],
    now: Instant,
) -> CpuTelemetry {
    let (total_percent, user_percent, kernel_percent, idle_percent) =
        cpu_percentages(total_jiffies, state.prev_cpu_total);

    let capacities: Vec<Option<u64>> = cores
        .iter()
        .map(|(idx, _)| read_sys_u64(&format!("/sys/devices/system/cpu/cpu{idx}/cpu_capacity")))
        .collect();
    let max_cap = capacities.iter().flatten().copied().max();
    let min_cap = capacities.iter().flatten().copied().min();
    let has_hybrid = matches!((min_cap, max_cap), (Some(lo), Some(hi)) if hi > lo);

    let mut core_loads = Vec::with_capacity(cores.len());
    let mut p_cores = 0_u32;
    let mut e_cores = 0_u32;
    for ((idx, cur), cap) in cores.iter().zip(capacities.iter()) {
        let prev = state.prev_cpu_cores.insert(*idx, *cur);
        let (pct, u_pct, k_pct, _) = cpu_percentages(*cur, prev);
        let (kind, eff_class) = if has_hybrid {
            if *cap == max_cap {
                p_cores += 1;
                (CoreKind::Performance, 1)
            } else {
                e_cores += 1;
                (CoreKind::Efficiency, 0)
            }
        } else {
            (CoreKind::Standard, 0)
        };
        core_loads.push(CoreLoad {
            index: *idx,
            efficiency_class: eff_class,
            kind,
            percent: pct,
            user_percent: u_pct,
            kernel_percent: k_pct,
        });
    }

    let logical_cores = cores.len().max(1) as u32;
    let physical_cores = count_physical_cores(cores).unwrap_or(logical_cores);

    CpuTelemetry {
        total_percent,
        user_percent,
        kernel_percent,
        idle_percent,
        frequency_ghz: read_cpu_freq_ghz(),
        package_watts: read_rapl_watts(state, now),
        temperature_celsius: read_cpu_temperature(),
        physical_cores,
        logical_cores,
        p_core_count: p_cores,
        e_core_count: e_cores,
        core_loads,
    }
}

fn count_physical_cores(cores: &[(u32, CpuJiffies)]) -> Option<u32> {
    let mut uniq = BTreeSet::new();
    for (idx, _) in cores {
        let pkg = read_sys_u64(&format!(
            "/sys/devices/system/cpu/cpu{idx}/topology/physical_package_id"
        ));
        let core_id = read_sys_u64(&format!(
            "/sys/devices/system/cpu/cpu{idx}/topology/core_id"
        ));
        if let (Some(p), Some(c)) = (pkg, core_id) {
            uniq.insert((p, c));
        }
    }
    (!uniq.is_empty()).then_some(uniq.len() as u32)
}

fn read_cpu_freq_ghz() -> Option<f64> {
    for p in [
        "/sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq",
        "/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq",
    ] {
        if let Some(khz) = read_sys_u64(p) {
            return Some(khz as f64 / 1_000_000.0);
        }
    }
    None
}

fn read_rapl_watts(state: &mut LinuxDeltaState, now: Instant) -> Option<f64> {
    let uj = read_sys_u64("/sys/class/powercap/intel-rapl:0/energy_uj")?;
    let prev = state.prev_rapl_uj.replace((now, uj));
    prev.and_then(|(t0, u0)| {
        let dt = now.duration_since(t0).as_secs_f64();
        (dt > 0.01 && uj >= u0).then_some((uj - u0) as f64 / 1_000_000.0 / dt)
    })
}

fn read_cpu_temperature() -> Option<f64> {
    if let Ok(entries) = fs::read_dir("/sys/class/hwmon") {
        for ent in entries.flatten() {
            let dir = ent.path();
            let name = fs::read_to_string(dir.join("name"))
                .unwrap_or_default()
                .trim()
                .to_string();
            if matches!(
                name.as_str(),
                "coretemp" | "k10temp" | "zenpower" | "cpu_thermal" | "acpitz"
            ) {
                if let Some(millic) = read_sys_u64(&dir.join("temp1_input").to_string_lossy()) {
                    if millic > 0 {
                        return Some(millic as f64 / 1000.0);
                    }
                }
            }
        }
    }
    read_sys_u64("/sys/class/thermal/thermal_zone0/temp").map(|m| m as f64 / 1000.0)
}

fn collect_gpus() -> Vec<GpuTelemetry> {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir("/sys/class/drm") else {
        return out;
    };
    for ent in entries.flatten() {
        let name = ent.file_name().to_string_lossy().into_owned();
        if !name.starts_with("card") || name.contains('-') {
            continue;
        }
        let dev = ent.path().join("device");
        if !dev.exists() {
            continue;
        }
        let canonical = fs::canonicalize(&dev).unwrap_or_else(|_| dev.clone());
        if !seen.insert(canonical) {
            continue;
        }
        let vendor_hex = fs::read_to_string(dev.join("vendor")).unwrap_or_default();
        let vendor = match vendor_hex.trim() {
            "0x10de" => "NVIDIA",
            "0x1002" => "AMD",
            "0x8086" => "Intel",
            other => other,
        };
        let util = read_sys_u64(&dev.join("gpu_busy_percent").to_string_lossy()).map(|v| v as f64);
        let vram_used =
            read_sys_u64(&dev.join("mem_info_vram_used").to_string_lossy()).unwrap_or(0);
        let vram_total =
            read_sys_u64(&dev.join("mem_info_vram_total").to_string_lossy()).unwrap_or(0);
        out.push(GpuTelemetry {
            id: name.clone(),
            name: format!("{vendor} {name}"),
            vendor: vendor.to_string(),
            utilization_percent: util,
            temperature_celsius: None,
            dedicated_vram_used_bytes: vram_used,
            dedicated_vram_total_bytes: vram_total,
            shared_vram_used_bytes: 0,
            shared_vram_total_bytes: 0,
            power_watts: None,
            is_integrated: vram_total == 0,
        });
    }
    out
}

fn collect_battery() -> Option<BatteryTelemetry> {
    let entries = fs::read_dir("/sys/class/power_supply").ok()?;
    let mut on_ac = false;
    let mut bat_dir = None;
    for ent in entries.flatten() {
        let name = ent.file_name().to_string_lossy().into_owned();
        if name.starts_with("BAT") && bat_dir.is_none() {
            bat_dir = Some(ent.path());
        } else if (name.starts_with("AC") || name.starts_with("ADP"))
            && read_sys_u64(&ent.path().join("online").to_string_lossy()) == Some(1)
        {
            on_ac = true;
        }
    }
    let dir = bat_dir?;
    let status = fs::read_to_string(dir.join("status")).unwrap_or_default();
    let charge_percent = read_sys_u64(&dir.join("capacity").to_string_lossy())? as f64;
    let power_watts =
        read_sys_u64(&dir.join("power_now").to_string_lossy()).map(|uw| uw as f64 / 1_000_000.0);
    let voltage_mv =
        read_sys_u64(&dir.join("voltage_now").to_string_lossy()).map(|uv| (uv / 1000) as u32);
    let design = read_sys_u64(&dir.join("energy_full_design").to_string_lossy())
        .map(|uwh| (uwh / 1000) as u32);
    let full =
        read_sys_u64(&dir.join("energy_full").to_string_lossy()).map(|uwh| (uwh / 1000) as u32);
    let cycle_count = read_sys_u64(&dir.join("cycle_count").to_string_lossy()).map(|c| c as u32);
    let health_percent = match (full, design) {
        (Some(f), Some(d)) if d > 0 => Some((f as f64 / d as f64 * 100.0).min(100.0)),
        _ => None,
    };
    Some(BatteryTelemetry {
        present: true,
        is_charging: status.trim().eq_ignore_ascii_case("Charging"),
        on_ac_power: on_ac || status.trim().eq_ignore_ascii_case("Full"),
        charge_percent,
        power_watts,
        voltage_mv,
        remaining_minutes: None,
        design_capacity_mwh: design,
        full_charge_capacity_mwh: full,
        cycle_count,
        health_percent,
        temperature_celsius: None,
    })
}

fn build_host_specs(
    cpuinfo: &str,
    os_release: &str,
    cpu: &CpuTelemetry,
    memory: &MemoryTelemetry,
    uptime_seconds: u64,
) -> HostSpecs {
    let hostname = fs::read_to_string("/proc/sys/kernel/hostname")
        .or_else(|_| fs::read_to_string("/etc/hostname"))
        .map(|s| s.trim().to_string())
        .unwrap_or_else(|_| "linux-host".to_string());
    let (os_name, os_version) = parse_os_release(os_release);
    let mut uts: libc::utsname = unsafe { std::mem::zeroed() };
    let os_build = if unsafe { libc::uname(&mut uts) } == 0 {
        unsafe { CStr::from_ptr(uts.release.as_ptr()) }
            .to_string_lossy()
            .into_owned()
    } else {
        String::new()
    };
    let brand = parse_cpuinfo_brand(cpuinfo);
    HostSpecs {
        hostname,
        os_name,
        os_version,
        os_build,
        architecture: std::env::consts::ARCH.to_string(),
        cpu_brand: if brand.is_empty() {
            format!("{} CPU", std::env::consts::ARCH)
        } else {
            brand
        },
        physical_cores: cpu.physical_cores,
        logical_cores: cpu.logical_cores,
        total_memory_bytes: memory.total_bytes,
        uptime_seconds,
    }
}

pub(crate) fn read_sys_u64(path: &str) -> Option<u64> {
    fs::read_to_string(path).ok()?.trim().parse::<u64>().ok()
}
