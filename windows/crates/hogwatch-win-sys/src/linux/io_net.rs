//! Linux disk I/O, mounted volumes (`statvfs`), network interfaces (`getifaddrs`), and `/proc/net` sockets.

use std::collections::HashMap;
use std::ffi::CStr;
use std::fs;
use std::net::{Ipv4Addr, Ipv6Addr};
use std::path::Path;

use hogwatch_model::{
    DiskTelemetry, DiskVolumeTelemetry, NetworkInterfaceTelemetry, SocketConnection, SocketProtocol,
};

use super::telemetry::read_sys_u64;
use super::LinuxDeltaState;
use crate::linux_parsers::{parse_proc_diskstats, parse_proc_net_dev, parse_proc_net_sockets};

pub(crate) fn collect_disks(state: &mut LinuxDeltaState, dt_secs: f64) -> Vec<DiskTelemetry> {
    let raw = fs::read_to_string("/proc/diskstats").unwrap_or_default();
    let samples = parse_proc_diskstats(&raw);
    let mounts = read_block_mounts();
    let mut out = Vec::new();

    for sample in samples {
        let prev = state
            .prev_disks
            .insert(sample.device_name.clone(), sample.clone());
        let (r_bps, w_bps, r_iops, w_iops, active_pct, latency_ms) = if let Some(p) = prev {
            let dr_sec = sample.sectors_read.saturating_sub(p.sectors_read);
            let dw_sec = sample.sectors_written.saturating_sub(p.sectors_written);
            let dr_ops = sample.reads_completed.saturating_sub(p.reads_completed);
            let dw_ops = sample.writes_completed.saturating_sub(p.writes_completed);
            let dio = sample.io_ms.saturating_sub(p.io_ms);
            let dw_io = sample.weighted_io_ms.saturating_sub(p.weighted_io_ms);
            let tot_ops = dr_ops.saturating_add(dw_ops);
            (
                ((dr_sec.saturating_mul(512)) as f64 / dt_secs) as u64,
                ((dw_sec.saturating_mul(512)) as f64 / dt_secs) as u64,
                (dr_ops as f64 / dt_secs) as u64,
                (dw_ops as f64 / dt_secs) as u64,
                ((dio as f64 / (dt_secs * 1000.0)) * 100.0).clamp(0.0, 100.0),
                if tot_ops > 0 {
                    dw_io as f64 / tot_ops as f64
                } else {
                    0.0
                },
            )
        } else {
            (0, 0, 0, 0, 0.0, 0.0)
        };

        let blk = format!("/sys/block/{}", sample.device_name);
        let capacity_bytes = read_sys_u64(&format!("{blk}/size"))
            .unwrap_or(0)
            .saturating_mul(512);
        let model = fs::read_to_string(format!("{blk}/device/model"))
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| sample.device_name.clone());
        let rotational = read_sys_u64(&format!("{blk}/queue/rotational")).unwrap_or(0);
        let bus_type = if sample.device_name.starts_with("nvme") {
            "NVMe"
        } else if sample.device_name.starts_with("vd") {
            "VirtIO"
        } else if sample.device_name.starts_with("mmc") {
            "MMC"
        } else {
            "SATA"
        };
        let volumes = mounts
            .iter()
            .filter(|(dev, _, _)| dev.contains(&sample.device_name))
            .filter_map(|(_, mnt, fs_type)| statvfs_volume(mnt, fs_type))
            .collect();

        out.push(DiskTelemetry {
            id: sample.device_name.clone(),
            device_name: sample.device_name,
            model,
            bus_type: bus_type.to_string(),
            media_type: if rotational == 0 { "SSD" } else { "HDD" }.to_string(),
            capacity_bytes,
            read_bytes_per_sec: r_bps,
            write_bytes_per_sec: w_bps,
            read_iops: r_iops,
            write_iops: w_iops,
            active_percent: active_pct,
            avg_latency_ms: latency_ms,
            temperature_celsius: None,
            smart_status: None,
            health_percent: None,
            power_on_hours: None,
            data_read_bytes: Some(sample.sectors_read.saturating_mul(512)),
            data_written_bytes: Some(sample.sectors_written.saturating_mul(512)),
            media_errors: None,
            volumes,
        });
    }
    out
}

fn read_block_mounts() -> Vec<(String, String, String)> {
    fs::read_to_string("/proc/mounts")
        .unwrap_or_default()
        .lines()
        .filter_map(|line| {
            let mut cols = line.split_whitespace();
            let dev = cols.next()?;
            let mnt = cols.next()?;
            let fs_type = cols.next()?;
            dev.starts_with("/dev/")
                .then(|| (dev.to_string(), mnt.to_string(), fs_type.to_string()))
        })
        .collect()
}

#[allow(clippy::unnecessary_cast)]
fn statvfs_volume(mount_point: &str, fs_type: &str) -> Option<DiskVolumeTelemetry> {
    let c_path = std::ffi::CString::new(mount_point).ok()?;
    let mut st: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(c_path.as_ptr(), &mut st) } != 0 {
        return None;
    }
    let frsize = (st.f_frsize as u64).max(1);
    let total = (st.f_blocks as u64).saturating_mul(frsize);
    let avail = (st.f_bavail as u64).saturating_mul(frsize);
    let free = (st.f_bfree as u64).saturating_mul(frsize);
    Some(DiskVolumeTelemetry {
        mount_point: mount_point.to_string(),
        label: mount_point.to_string(),
        filesystem: fs_type.to_string(),
        total_bytes: total,
        available_bytes: avail,
        used_bytes: total.saturating_sub(free),
    })
}

pub(crate) fn collect_networks(
    state: &mut LinuxDeltaState,
    dt_secs: f64,
) -> Vec<NetworkInterfaceTelemetry> {
    let raw = fs::read_to_string("/proc/net/dev").unwrap_or_default();
    let iface_ips = collect_interface_ips();
    let mut out = Vec::new();
    for sample in parse_proc_net_dev(&raw) {
        if sample.name == "lo" {
            continue;
        }
        let prev = state.prev_nets.insert(sample.name.clone(), sample.clone());
        let (rx_bps, tx_bps, rx_pps, tx_pps) = if let Some(p) = prev {
            (
                (sample.rx_bytes.saturating_sub(p.rx_bytes) as f64 / dt_secs) as u64,
                (sample.tx_bytes.saturating_sub(p.tx_bytes) as f64 / dt_secs) as u64,
                (sample.rx_packets.saturating_sub(p.rx_packets) as f64 / dt_secs) as u64,
                (sample.tx_packets.saturating_sub(p.tx_packets) as f64 / dt_secs) as u64,
            )
        } else {
            (0, 0, 0, 0)
        };
        let sys = format!("/sys/class/net/{}", sample.name);
        let operstate = fs::read_to_string(format!("{sys}/operstate")).unwrap_or_default();
        let is_up = operstate.trim() == "up" || !operstate.trim().eq_ignore_ascii_case("down");
        let link_speed_bps = read_sys_u64(&format!("{sys}/speed")).map(|mbps| mbps * 1_000_000);
        let mtu = read_sys_u64(&format!("{sys}/mtu")).map(|m| m as u32);
        let mac_address = fs::read_to_string(format!("{sys}/address"))
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty() && s != "00:00:00:00:00:00");
        let is_wifi = Path::new(&format!("{sys}/wireless")).exists();
        out.push(NetworkInterfaceTelemetry {
            id: sample.name.clone(),
            name: sample.name.clone(),
            description: if is_wifi {
                "Wireless"
            } else {
                "Network Interface"
            }
            .to_string(),
            interface_type: if is_wifi { "Wi-Fi" } else { "Ethernet" }.to_string(),
            is_up,
            link_speed_bps,
            rx_bytes_per_sec: rx_bps,
            tx_bytes_per_sec: tx_bps,
            total_rx_bytes: sample.rx_bytes,
            total_tx_bytes: sample.tx_bytes,
            rx_packets_per_sec: rx_pps,
            tx_packets_per_sec: tx_pps,
            mtu,
            ip_addresses: iface_ips.get(&sample.name).cloned().unwrap_or_default(),
            mac_address,
        });
    }
    out
}

fn collect_interface_ips() -> HashMap<String, Vec<String>> {
    let mut map: HashMap<String, Vec<String>> = HashMap::new();
    let mut addrs: *mut libc::ifaddrs = std::ptr::null_mut();
    if unsafe { libc::getifaddrs(&mut addrs) } != 0 || addrs.is_null() {
        return map;
    }
    let mut cur = addrs;
    while !cur.is_null() {
        let ifa = unsafe { &*cur };
        if !ifa.ifa_name.is_null() && !ifa.ifa_addr.is_null() {
            let name = unsafe { CStr::from_ptr(ifa.ifa_name) }
                .to_string_lossy()
                .into_owned();
            let family = unsafe { (*ifa.ifa_addr).sa_family } as i32;
            let ip_str = if family == libc::AF_INET {
                let mut sin: libc::sockaddr_in = unsafe { std::mem::zeroed() };
                unsafe {
                    std::ptr::copy_nonoverlapping(
                        ifa.ifa_addr.cast::<u8>(),
                        std::ptr::from_mut(&mut sin).cast::<u8>(),
                        std::mem::size_of::<libc::sockaddr_in>(),
                    );
                }
                Some(Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr)).to_string())
            } else if family == libc::AF_INET6 {
                let mut sin6: libc::sockaddr_in6 = unsafe { std::mem::zeroed() };
                unsafe {
                    std::ptr::copy_nonoverlapping(
                        ifa.ifa_addr.cast::<u8>(),
                        std::ptr::from_mut(&mut sin6).cast::<u8>(),
                        std::mem::size_of::<libc::sockaddr_in6>(),
                    );
                }
                Some(Ipv6Addr::from(sin6.sin6_addr.s6_addr).to_string())
            } else {
                None
            };
            if let Some(ip) = ip_str {
                map.entry(name).or_default().push(ip);
            }
        }
        cur = ifa.ifa_next;
    }
    unsafe { libc::freeifaddrs(addrs) };
    map
}

pub(crate) fn collect_sockets(owners: &HashMap<u64, (u32, String)>) -> Vec<SocketConnection> {
    let mut out = Vec::new();
    for (path, proto) in [
        ("/proc/net/tcp", SocketProtocol::Tcp),
        ("/proc/net/tcp6", SocketProtocol::Tcp6),
        ("/proc/net/udp", SocketProtocol::Udp),
        ("/proc/net/udp6", SocketProtocol::Udp6),
    ] {
        let Ok(raw) = fs::read_to_string(path) else {
            continue;
        };
        for sock in parse_proc_net_sockets(&raw, proto) {
            let (pid, process_name) = owners
                .get(&sock.inode)
                .cloned()
                .unwrap_or((0, "kernel".to_string()));
            out.push(SocketConnection {
                protocol: sock.protocol,
                state: sock.state,
                local_address: sock.local_address,
                local_port: sock.local_port,
                remote_address: sock.remote_address,
                remote_port: sock.remote_port,
                pid,
                process_name,
            });
        }
    }
    out
}
