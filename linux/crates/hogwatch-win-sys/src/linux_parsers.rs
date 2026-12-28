//! Pure-Rust parsers for Linux `/proc`, `/etc`, `.desktop`, and `systemctl` text formats.
//! Kept platform-unconditional so parser unit tests execute offline on macOS, Windows, and Linux.

use std::collections::HashMap;

use hogwatch_model::{MemoryPressureLevel, MemoryTelemetry};

pub use crate::linux_proc_parsers::{
    is_whole_disk_name, parse_desktop_entry, parse_proc_diskstats, parse_proc_net_dev,
    parse_proc_net_sockets, parse_systemctl_unit_line, DesktopEntry, DiskStatSample, NetDevSample,
    RawLinuxSocket,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct CpuJiffies {
    pub user: u64,
    pub nice: u64,
    pub system: u64,
    pub idle: u64,
    pub iowait: u64,
    pub irq: u64,
    pub softirq: u64,
    pub steal: u64,
}

impl CpuJiffies {
    pub fn total(self) -> u64 {
        self.user
            .saturating_add(self.nice)
            .saturating_add(self.system)
            .saturating_add(self.idle)
            .saturating_add(self.iowait)
            .saturating_add(self.irq)
            .saturating_add(self.softirq)
            .saturating_add(self.steal)
    }

    pub fn busy(self) -> u64 {
        self.user
            .saturating_add(self.nice)
            .saturating_add(self.system)
            .saturating_add(self.irq)
            .saturating_add(self.softirq)
            .saturating_add(self.steal)
    }

    pub fn kernel(self) -> u64 {
        self.system
            .saturating_add(self.irq)
            .saturating_add(self.softirq)
    }
}

pub fn parse_proc_stat(content: &str) -> (CpuJiffies, Vec<(u32, CpuJiffies)>) {
    let mut total = CpuJiffies::default();
    let mut cores = Vec::new();
    for line in content.lines() {
        let mut parts = line.split_whitespace();
        let Some(tag) = parts.next() else {
            continue;
        };
        if tag == "cpu" {
            total = parse_jiffies_fields(parts);
        } else if let Some(rest) = tag.strip_prefix("cpu") {
            if let Ok(idx) = rest.parse::<u32>() {
                cores.push((idx, parse_jiffies_fields(parts)));
            }
        }
    }
    cores.sort_by_key(|(idx, _)| *idx);
    (total, cores)
}

fn parse_jiffies_fields<'a>(mut parts: impl Iterator<Item = &'a str>) -> CpuJiffies {
    let mut next_u64 = || {
        parts
            .next()
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0)
    };
    CpuJiffies {
        user: next_u64(),
        nice: next_u64(),
        system: next_u64(),
        idle: next_u64(),
        iowait: next_u64(),
        irq: next_u64(),
        softirq: next_u64(),
        steal: next_u64(),
    }
}

pub fn parse_proc_meminfo(content: &str) -> MemoryTelemetry {
    let mut map: HashMap<&str, u64> = HashMap::new();
    for line in content.lines() {
        if let Some((key, rest)) = line.split_once(':') {
            if let Some(num_str) = rest.split_whitespace().next() {
                if let Ok(kb) = num_str.parse::<u64>() {
                    map.insert(key.trim(), kb.saturating_mul(1024));
                }
            }
        }
    }
    let total_bytes = map.get("MemTotal").copied().unwrap_or(0);
    let free = map.get("MemFree").copied().unwrap_or(0);
    let buffers = map.get("Buffers").copied().unwrap_or(0);
    let page_cache = map.get("Cached").copied().unwrap_or(0);
    let sreclaimable = map.get("SReclaimable").copied().unwrap_or(0);
    let available_bytes = map
        .get("MemAvailable")
        .copied()
        .unwrap_or_else(|| free.saturating_add(buffers).saturating_add(page_cache))
        .min(total_bytes);
    let used_bytes = total_bytes.saturating_sub(available_bytes);
    let cached_bytes = page_cache
        .saturating_add(buffers)
        .saturating_add(sreclaimable);
    let committed_bytes = map.get("Committed_AS").copied().unwrap_or(0);
    let commit_limit_bytes = map.get("CommitLimit").copied().unwrap_or(0);
    let slab_bytes = map.get("Slab").copied().unwrap_or(0);
    let page_tables = map.get("PageTables").copied().unwrap_or(0);
    let swap_total_bytes = map.get("SwapTotal").copied().unwrap_or(0);
    let swap_free = map.get("SwapFree").copied().unwrap_or(0);
    let swap_used_bytes = swap_total_bytes.saturating_sub(swap_free);
    let used_percent = if total_bytes > 0 {
        (used_bytes as f64 / total_bytes as f64) * 100.0
    } else {
        0.0
    };
    let pressure_level = if used_percent >= 90.0 {
        MemoryPressureLevel::Critical
    } else if used_percent >= 75.0 {
        MemoryPressureLevel::Warning
    } else {
        MemoryPressureLevel::Normal
    };

    MemoryTelemetry {
        total_bytes,
        used_bytes,
        available_bytes,
        cached_bytes,
        committed_bytes,
        commit_limit_bytes,
        paged_pool_bytes: slab_bytes,
        non_paged_pool_bytes: page_tables,
        swap_used_bytes,
        swap_total_bytes,
        used_percent,
        pressure_level,
    }
}

pub fn parse_proc_uptime(content: &str) -> u64 {
    content
        .split_whitespace()
        .next()
        .and_then(|s| s.parse::<f64>().ok())
        .map(|s| s.max(0.0) as u64)
        .unwrap_or(0)
}

pub fn parse_os_release(content: &str) -> (String, String) {
    let mut pretty = String::new();
    let mut name = String::new();
    let mut version_id = String::new();
    for line in content.lines() {
        let trimmed = line.trim();
        let Some((k, v)) = trimmed.split_once('=') else {
            continue;
        };
        let val = v.trim().trim_matches('"').trim_matches('\'').to_string();
        match k.trim() {
            "PRETTY_NAME" => pretty = val,
            "NAME" => name = val,
            "VERSION_ID" => version_id = val,
            _ => {}
        }
    }
    let os_name = if !pretty.is_empty() {
        pretty
    } else if !name.is_empty() {
        name
    } else {
        "Linux".to_string()
    };
    (os_name, version_id)
}

pub fn parse_cpuinfo_brand(content: &str) -> String {
    let mut fallback = String::new();
    for line in content.lines() {
        let Some((k, v)) = line.split_once(':') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();
        if val.is_empty() {
            continue;
        }
        if key == "model name" || key == "Model" {
            return val.to_string();
        }
        if fallback.is_empty() && (key == "Hardware" || key == "cpu model") {
            fallback = val.to_string();
        }
    }
    fallback
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProcStatFields {
    pub pid: u32,
    pub comm: String,
    pub state: char,
    pub ppid: u32,
    pub utime: u64,
    pub stime: u64,
    pub nice: i32,
    pub num_threads: u32,
    pub starttime_ticks: u64,
}

pub fn parse_proc_pid_stat(content: &str) -> Option<ProcStatFields> {
    let open = content.find('(')?;
    let close = content.rfind(')')?;
    if close <= open {
        return None;
    }
    let pid = content[..open].trim().parse::<u32>().ok()?;
    let comm = content[open + 1..close].to_string();
    let rest: Vec<&str> = content[close + 1..].split_whitespace().collect();
    if rest.len() < 20 {
        return None;
    }
    let state = rest[0].chars().next().unwrap_or('?');
    let ppid = rest[1].parse::<u32>().ok()?;
    let utime = rest[11].parse::<u64>().unwrap_or(0);
    let stime = rest[12].parse::<u64>().unwrap_or(0);
    // Field 18 is priority (rest[15]), field 19 is nice (rest[16])
    let nice = rest[16].parse::<i32>().unwrap_or(0);
    let num_threads = rest[17].parse::<u32>().unwrap_or(1);
    let starttime_ticks = rest[19].parse::<u64>().unwrap_or(0);
    Some(ProcStatFields {
        pid,
        comm,
        state,
        ppid,
        utime,
        stime,
        nice,
        num_threads,
        starttime_ticks,
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct ProcStatusFields {
    pub uid: u32,
    pub threads: u32,
    pub vm_rss_bytes: u64,
    pub rss_anon_bytes: u64,
}

pub fn parse_proc_pid_status(content: &str) -> ProcStatusFields {
    let mut out = ProcStatusFields::default();
    for line in content.lines() {
        let Some((k, v)) = line.split_once(':') else {
            continue;
        };
        let first = v.split_whitespace().next().unwrap_or_default();
        match k.trim() {
            "Uid" => out.uid = first.parse::<u32>().unwrap_or(0),
            "Threads" => out.threads = first.parse::<u32>().unwrap_or(0),
            "VmRSS" => out.vm_rss_bytes = first.parse::<u64>().unwrap_or(0).saturating_mul(1024),
            "RssAnon" => {
                out.rss_anon_bytes = first.parse::<u64>().unwrap_or(0).saturating_mul(1024)
            }
            _ => {}
        }
    }
    out
}

pub fn parse_proc_pid_io(content: &str) -> (u64, u64) {
    let mut read_bytes = 0_u64;
    let mut write_bytes = 0_u64;
    for line in content.lines() {
        let Some((k, v)) = line.split_once(':') else {
            continue;
        };
        let val = v.trim().parse::<u64>().unwrap_or(0);
        match k.trim() {
            "read_bytes" => read_bytes = val,
            "write_bytes" => write_bytes = val,
            _ => {}
        }
    }
    (read_bytes, write_bytes)
}

pub fn parse_etc_passwd(content: &str) -> HashMap<u32, String> {
    let mut users = HashMap::new();
    for line in content.lines() {
        if line.trim().is_empty() || line.starts_with('#') {
            continue;
        }
        let mut parts = line.split(':');
        let Some(name) = parts.next() else {
            continue;
        };
        let _pw = parts.next();
        if let Some(uid_str) = parts.next() {
            if let Ok(uid) = uid_str.parse::<u32>() {
                users.insert(uid, name.to_string());
            }
        }
    }
    users
}
