//! Pure-Rust parsers for Linux `/proc/diskstats`, `/proc/net/*`, `.desktop`, and `systemctl`.
//! Re-exported through [`crate::linux_parsers`] for offline unit testing on all hosts.

use std::net::{Ipv4Addr, Ipv6Addr};

use hogwatch_model::{
    ServiceInfo, ServiceStatus, SocketProtocol, SocketState, WindowsServiceDomain,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DiskStatSample {
    pub device_name: String,
    pub reads_completed: u64,
    pub sectors_read: u64,
    pub writes_completed: u64,
    pub sectors_written: u64,
    pub io_ms: u64,
    pub weighted_io_ms: u64,
}

pub fn parse_proc_diskstats(content: &str) -> Vec<DiskStatSample> {
    let mut out = Vec::new();
    for line in content.lines() {
        let cols: Vec<&str> = line.split_whitespace().collect();
        if cols.len() < 14 {
            continue;
        }
        let name = cols[2];
        if !is_whole_disk_name(name) {
            continue;
        }
        let parse_col = |i: usize| cols[i].parse::<u64>().unwrap_or(0);
        out.push(DiskStatSample {
            device_name: name.to_string(),
            reads_completed: parse_col(3),
            sectors_read: parse_col(5),
            writes_completed: parse_col(7),
            sectors_written: parse_col(9),
            io_ms: parse_col(12),
            weighted_io_ms: parse_col(13),
        });
    }
    out
}

pub fn is_whole_disk_name(name: &str) -> bool {
    if name.starts_with("loop") || name.starts_with("ram") || name.starts_with("zram") {
        return false;
    }
    if name.starts_with("nvme") || name.starts_with("mmcblk") {
        if let Some((_, tail)) = name.rsplit_once('p') {
            if !tail.is_empty() && tail.chars().all(|c| c.is_ascii_digit()) {
                return false;
            }
        }
        return true;
    }
    if name.starts_with("sd")
        || name.starts_with("vd")
        || name.starts_with("hd")
        || name.starts_with("xvd")
    {
        return !name.chars().last().is_some_and(|c| c.is_ascii_digit());
    }
    false
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetDevSample {
    pub name: String,
    pub rx_bytes: u64,
    pub rx_packets: u64,
    pub tx_bytes: u64,
    pub tx_packets: u64,
}

pub fn parse_proc_net_dev(content: &str) -> Vec<NetDevSample> {
    let mut out = Vec::new();
    for line in content.lines().skip(2) {
        let Some((iface, rest)) = line.split_once(':') else {
            continue;
        };
        let cols: Vec<&str> = rest.split_whitespace().collect();
        if cols.len() < 10 {
            continue;
        }
        out.push(NetDevSample {
            name: iface.trim().to_string(),
            rx_bytes: cols[0].parse::<u64>().unwrap_or(0),
            rx_packets: cols[1].parse::<u64>().unwrap_or(0),
            tx_bytes: cols[8].parse::<u64>().unwrap_or(0),
            tx_packets: cols[9].parse::<u64>().unwrap_or(0),
        });
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RawLinuxSocket {
    pub protocol: SocketProtocol,
    pub state: SocketState,
    pub local_address: String,
    pub local_port: u16,
    pub remote_address: Option<String>,
    pub remote_port: Option<u16>,
    pub inode: u64,
}

pub fn parse_proc_net_sockets(content: &str, protocol: SocketProtocol) -> Vec<RawLinuxSocket> {
    let mut out = Vec::new();
    let is_v6 = matches!(protocol, SocketProtocol::Tcp6 | SocketProtocol::Udp6);
    for line in content.lines().skip(1) {
        let cols: Vec<&str> = line.split_whitespace().collect();
        if cols.len() < 10 {
            continue;
        }
        let Some((local_address, local_port)) = parse_hex_endpoint(cols[1], is_v6) else {
            continue;
        };
        let Some((rem_addr, rem_port)) = parse_hex_endpoint(cols[2], is_v6) else {
            continue;
        };
        let state = map_linux_socket_state(cols[3]);
        let inode = cols[9].parse::<u64>().unwrap_or(0);
        let has_remote = rem_port != 0 && rem_addr != "0.0.0.0" && rem_addr != "::";
        out.push(RawLinuxSocket {
            protocol,
            state,
            local_address,
            local_port,
            remote_address: has_remote.then_some(rem_addr),
            remote_port: has_remote.then_some(rem_port),
            inode,
        });
    }
    out
}

fn parse_hex_endpoint(token: &str, is_v6: bool) -> Option<(String, u16)> {
    let (addr_hex, port_hex) = token.split_once(':')?;
    let port = u16::from_str_radix(port_hex, 16).ok()?;
    let addr = if !is_v6 {
        let raw = u32::from_str_radix(addr_hex, 16).ok()?;
        Ipv4Addr::from(raw.to_ne_bytes()).to_string()
    } else if addr_hex.len() == 32 {
        let mut octets = [0_u8; 16];
        for i in 0..4 {
            let word = u32::from_str_radix(&addr_hex[i * 8..(i + 1) * 8], 16).ok()?;
            octets[i * 4..(i + 1) * 4].copy_from_slice(&word.to_ne_bytes());
        }
        Ipv6Addr::from(octets).to_string()
    } else {
        return None;
    };
    Some((addr, port))
}

fn map_linux_socket_state(hex_state: &str) -> SocketState {
    match u8::from_str_radix(hex_state, 16).unwrap_or(0) {
        0x01 => SocketState::Established,
        0x02 => SocketState::SynSent,
        0x03 => SocketState::SynReceived,
        0x04 => SocketState::FinWait1,
        0x05 => SocketState::FinWait2,
        0x06 => SocketState::TimeWait,
        0x07 => SocketState::Closed,
        0x08 => SocketState::CloseWait,
        0x09 => SocketState::LastAck,
        0x0A => SocketState::Listen,
        0x0B => SocketState::Closing,
        _ => SocketState::Unknown,
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DesktopEntry {
    pub name: String,
    pub exec: String,
    pub hidden: bool,
    pub gnome_enabled: Option<bool>,
    pub no_display: bool,
}

pub fn parse_desktop_entry(content: &str) -> Option<DesktopEntry> {
    let mut in_section = false;
    let mut entry = DesktopEntry {
        name: String::new(),
        exec: String::new(),
        hidden: false,
        gnome_enabled: None,
        no_display: false,
    };
    for line in content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            in_section = trimmed == "[Desktop Entry]";
            continue;
        }
        if !in_section {
            continue;
        }
        let Some((k, v)) = trimmed.split_once('=') else {
            continue;
        };
        let val = v.trim();
        match k.trim() {
            "Name" if entry.name.is_empty() => entry.name = val.to_string(),
            "Exec" => entry.exec = val.to_string(),
            "Hidden" => entry.hidden = val.eq_ignore_ascii_case("true"),
            "NoDisplay" => entry.no_display = val.eq_ignore_ascii_case("true"),
            "X-GNOME-Autostart-enabled" => {
                entry.gnome_enabled = Some(val.eq_ignore_ascii_case("true"));
            }
            _ => {}
        }
    }
    if entry.name.is_empty() && entry.exec.is_empty() {
        None
    } else {
        Some(entry)
    }
}

pub fn parse_systemctl_unit_line(line: &str, is_user: bool) -> Option<ServiceInfo> {
    let trimmed = line
        .trim_start_matches(|c: char| !c.is_ascii_alphanumeric())
        .trim();
    if trimmed.is_empty() {
        return None;
    }
    let mut parts = trimmed.split_whitespace();
    let unit = parts.next()?.to_string();
    let _load = parts.next()?;
    let active = parts.next()?;
    let sub = parts.next()?;
    let desc = parts.collect::<Vec<_>>().join(" ");
    let status = match (active, sub) {
        ("active", "running") | ("active", "exited") | ("active", _) => ServiceStatus::Running,
        ("failed", _) => ServiceStatus::Error,
        ("inactive", _) => ServiceStatus::Stopped,
        _ => ServiceStatus::Unknown,
    };
    Some(ServiceInfo {
        name: unit.clone(),
        display_name: unit,
        description: (!desc.is_empty()).then_some(desc),
        domain: if is_user {
            WindowsServiceDomain::UserService
        } else {
            WindowsServiceDomain::Win32OwnProcess
        },
        status,
        startup_type: if is_user {
            "systemd-user".to_string()
        } else {
            "systemd-system".to_string()
        },
        pid: None,
        binary_path: None,
        account: Some(if is_user { "user" } else { "root" }.to_string()),
    })
}
