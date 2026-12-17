//! Linux process enumeration, signal/priority/SCHED_BATCH control, and systemd services.

use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::process::Command;

use hogwatch_model::{ProcessCategory, ProcessInfo, ServiceInfo};

use super::LinuxDeltaState;
use crate::error::WinSysError;
use crate::linux_parsers::{
    parse_proc_pid_io, parse_proc_pid_stat, parse_proc_pid_status, parse_systemctl_unit_line,
};

pub(crate) type ProcessScanOutput = (Vec<ProcessInfo>, u32, u32, HashMap<u64, (u32, String)>);

pub(crate) fn collect_processes_and_socket_owners(
    state: &mut LinuxDeltaState,
    total_cpu_delta: u64,
    logical_cores: u32,
    dt_secs: f64,
    clk_tck: f64,
) -> ProcessScanOutput {
    let mut processes = Vec::new();
    let mut thread_count = 0_u32;
    let mut handle_count = 0_u32;
    let mut socket_owners: HashMap<u64, (u32, String)> = HashMap::new();
    let mut next_ticks = HashMap::new();
    let mut next_io = HashMap::new();

    let Ok(entries) = fs::read_dir("/proc") else {
        return (processes, 0, 0, socket_owners);
    };

    for ent in entries.flatten() {
        let Ok(pid) = ent.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let pdir = ent.path();
        let Ok(stat_raw) = fs::read_to_string(pdir.join("stat")) else {
            continue;
        };
        let Some(st) = parse_proc_pid_stat(&stat_raw) else {
            continue;
        };
        let status_raw = fs::read_to_string(pdir.join("status")).unwrap_or_default();
        let pst = parse_proc_pid_status(&status_raw);
        let io_raw = fs::read_to_string(pdir.join("io")).unwrap_or_default();
        let (r_bytes, w_bytes) = parse_proc_pid_io(&io_raw);

        let cur_total_ticks = st.utime.saturating_add(st.stime);
        next_ticks.insert(pid, (st.starttime_ticks, cur_total_ticks));
        let cpu_percent = if let Some(&(prev_start, prev_ticks)) = state.prev_proc_ticks.get(&pid) {
            if prev_start == st.starttime_ticks && total_cpu_delta > 0 {
                let dp = cur_total_ticks.saturating_sub(prev_ticks) as f64;
                let norm = (dp / total_cpu_delta as f64) * (logical_cores.max(1) as f64) * 100.0;
                norm.clamp(0.0, 100.0 * logical_cores.max(1) as f64)
            } else {
                0.0
            }
        } else {
            0.0
        };

        next_io.insert(pid, (r_bytes, w_bytes));
        let (disk_read_bps, disk_write_bps) = if let Some(&(pr, pw)) = state.prev_proc_io.get(&pid)
        {
            (
                (r_bytes.saturating_sub(pr) as f64 / dt_secs) as u64,
                (w_bytes.saturating_sub(pw) as f64 / dt_secs) as u64,
            )
        } else {
            (0, 0)
        };

        let (fd_cnt, inodes) = scan_proc_fds(&pdir);
        for inode in inodes {
            socket_owners.insert(inode, (pid, st.comm.clone()));
        }

        let threads = pst.threads.max(st.num_threads);
        thread_count = thread_count.saturating_add(threads);
        handle_count = handle_count.saturating_add(fd_cnt);

        let executable_path = fs::read_link(pdir.join("exe"))
            .ok()
            .map(|p| p.to_string_lossy().into_owned());
        let command_line = fs::read(pdir.join("cmdline")).ok().and_then(|bytes| {
            let joined = bytes
                .split(|b| *b == 0)
                .filter(|s| !s.is_empty())
                .map(|s| String::from_utf8_lossy(s).into_owned())
                .collect::<Vec<_>>()
                .join(" ");
            (!joined.is_empty()).then_some(joined)
        });
        let username = state.passwd_cache.get(&pst.uid).cloned();
        let category = classify_linux_process(pst.uid, executable_path.as_deref(), st.ppid);

        processes.push(ProcessInfo {
            pid,
            ppid: st.ppid,
            name: st.comm.clone(),
            display_name: st.comm,
            bundle_id: None,
            executable_path,
            command_line,
            username,
            category,
            cpu_percent,
            cpu_user_seconds: st.utime as f64 / clk_tck,
            cpu_kernel_seconds: st.stime as f64 / clk_tck,
            memory_bytes: pst.vm_rss_bytes,
            private_bytes: pst.rss_anon_bytes,
            disk_read_bps,
            disk_write_bps,
            network_bps: 0,
            gpu_percent: 0.0,
            threads,
            handle_count: fd_cnt,
            priority_nice: st.nice,
            efficiency_mode: st.nice >= 10,
            is_suspended: matches!(st.state, 'T' | 't'),
            is_elevated: pst.uid == 0,
            start_time_unix: None,
        });
    }

    state.prev_proc_ticks = next_ticks;
    state.prev_proc_io = next_io;
    (processes, thread_count, handle_count, socket_owners)
}

fn scan_proc_fds(pdir: &Path) -> (u32, Vec<u64>) {
    let mut count = 0_u32;
    let mut socket_inodes = Vec::new();
    let Ok(fds) = fs::read_dir(pdir.join("fd")) else {
        return (0, socket_inodes);
    };
    for ent in fds.flatten() {
        count = count.saturating_add(1);
        if let Ok(target) = fs::read_link(ent.path()) {
            let s = target.to_string_lossy();
            if let Some(rest) = s.strip_prefix("socket:[") {
                if let Some(num) = rest.strip_suffix(']') {
                    if let Ok(inode) = num.parse::<u64>() {
                        socket_inodes.push(inode);
                    }
                }
            }
        }
    }
    (count, socket_inodes)
}

fn classify_linux_process(uid: u32, exe: Option<&str>, ppid: u32) -> ProcessCategory {
    if uid == 0 || ppid == 2 || exe.is_none() {
        return ProcessCategory::System;
    }
    if let Some(path) = exe {
        if path.starts_with("/usr/bin/") || path.starts_with("/opt/") || path.starts_with("/app/") {
            return ProcessCategory::Application;
        }
    }
    ProcessCategory::Background
}

pub(crate) fn send_signal(pid: u32, sig: libc::c_int, op: &'static str) -> Result<(), WinSysError> {
    if pid <= 1 {
        return Err(WinSysError::AccessDenied(format!(
            "refusing to {op} protected kernel/init pid {pid}"
        )));
    }
    let rc = unsafe { libc::kill(pid as libc::pid_t, sig) };
    if rc == 0 {
        Ok(())
    } else {
        Err(map_last_errno(op, pid))
    }
}

pub(crate) fn set_process_nice(pid: u32, nice: i8) -> Result<(), WinSysError> {
    let clamped = i32::from(nice.clamp(-20, 19));
    let rc = unsafe { libc::setpriority(libc::PRIO_PROCESS, pid as libc::id_t, clamped) };
    if rc == 0 {
        Ok(())
    } else {
        Err(map_last_errno("setpriority", pid))
    }
}

pub(crate) fn set_process_efficiency(pid: u32, enabled: bool) -> Result<(), WinSysError> {
    set_process_nice(pid, if enabled { 15 } else { 0 })?;
    let policy = if enabled {
        libc::SCHED_BATCH
    } else {
        libc::SCHED_OTHER
    };
    let mut param: libc::sched_param = unsafe { std::mem::zeroed() };
    param.sched_priority = 0;
    let _ = unsafe { libc::sched_setscheduler(pid as libc::pid_t, policy, &param) };
    Ok(())
}

fn map_last_errno(op: &'static str, pid: u32) -> WinSysError {
    let err = std::io::Error::last_os_error();
    match err.raw_os_error() {
        Some(libc::EPERM) | Some(libc::EACCES) => {
            WinSysError::AccessDenied(format!("{op} pid {pid}: {err}"))
        }
        Some(libc::ESRCH) => WinSysError::ProcessNotFound(pid),
        _ => WinSysError::Io(err),
    }
}

pub(crate) fn list_systemd_services() -> Result<Vec<ServiceInfo>, WinSysError> {
    let mut services = Vec::new();
    for is_user in [false, true] {
        let mut cmd = Command::new("systemctl");
        if is_user {
            cmd.arg("--user");
        }
        cmd.args([
            "list-units",
            "--type=service",
            "--all",
            "--no-pager",
            "--no-legend",
        ]);
        if let Ok(out) = cmd.output() {
            if out.status.success() {
                for line in String::from_utf8_lossy(&out.stdout).lines() {
                    if let Some(svc) = parse_systemctl_unit_line(line, is_user) {
                        services.push(svc);
                    }
                }
            }
        }
    }
    Ok(services)
}

pub(crate) fn control_systemd_service(name: &str, action: &str) -> Result<(), WinSysError> {
    let clean = name.trim();
    if clean.is_empty() {
        return Err(WinSysError::InvalidArgument("empty service name".into()));
    }
    if let Ok(out) = Command::new("systemctl")
        .args(["--user", action, clean])
        .output()
    {
        if out.status.success() {
            return Ok(());
        }
    }
    let sys = Command::new("systemctl")
        .args([action, clean])
        .output()
        .map_err(WinSysError::Io)?;
    if sys.status.success() {
        Ok(())
    } else {
        let msg = String::from_utf8_lossy(&sys.stderr).trim().to_string();
        if msg.to_ascii_lowercase().contains("access denied")
            || msg
                .to_ascii_lowercase()
                .contains("interactive authentication")
        {
            Err(WinSysError::AccessDenied(msg))
        } else {
            Err(WinSysError::ServiceNotFound(format!("{clean}: {msg}")))
        }
    }
}
