use std::collections::HashMap;
use std::net::{Ipv4Addr, Ipv6Addr};

use hogwatch_model::{FileLockHolder, NetworkInterfaceTelemetry};
use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{ERROR_MORE_DATA, ERROR_SUCCESS, WIN32_ERROR};
use windows::Win32::NetworkManagement::IpHelper::{
    FreeMibTable, GetIfTable2, GetUnicastIpAddressTable, IF_TYPE_ETHERNET_CSMACD,
    IF_TYPE_IEEE80211, MIB_IF_ROW2, MIB_IF_TABLE2, MIB_IF_TYPE_LOOPBACK, MIB_UNICASTIPADDRESS_ROW,
    MIB_UNICASTIPADDRESS_TABLE,
};
use windows::Win32::NetworkManagement::Ndis::{
    IfOperStatusUp, NdisPhysicalMediumNative802_11, NdisPhysicalMediumWirelessLan,
};
use windows::Win32::Networking::WinSock::{AF_INET, AF_INET6, AF_UNSPEC};
use windows::Win32::System::RestartManager::{
    RmConsole, RmCritical, RmEndSession, RmExplorer, RmGetList, RmMainWindow, RmOtherWindow,
    RmRegisterResources, RmService, RmStartSession, CCH_RM_SESSION_KEY, RM_PROCESS_INFO,
};

use crate::error::WinSysError;
pub(crate) use crate::win32::sockets::sample_connections;
use crate::win32::util::{to_wide_null, wide_slice_to_string};
use crate::win32::{NetDeltaBaseline, Win32State};

struct MibTableGuard<T>(*mut T);

impl<T> Drop for MibTableGuard<T> {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                FreeMibTable(self.0.cast());
            }
        }
    }
}

struct RmSessionGuard(u32);

impl Drop for RmSessionGuard {
    fn drop(&mut self) {
        unsafe {
            let _ = RmEndSession(self.0);
        }
    }
}

/// Samples network adapters and throughput rates via IP Helper `GetIfTable2`.
pub(crate) fn sample_networks(
    state: &mut Win32State,
    elapsed_secs: f64,
) -> Vec<NetworkInterfaceTelemetry> {
    let ip_map = collect_unicast_ips();
    let mut raw_table: *mut MIB_IF_TABLE2 = std::ptr::null_mut();
    let err = unsafe { GetIfTable2(&mut raw_table) };
    if err != ERROR_SUCCESS || raw_table.is_null() {
        return Vec::new();
    }
    let _guard = MibTableGuard(raw_table);

    let table = unsafe { &*raw_table };
    let rows: &[MIB_IF_ROW2] =
        unsafe { std::slice::from_raw_parts(table.Table.as_ptr(), table.NumEntries as usize) };

    let dt = elapsed_secs.max(0.05);
    let mut out = Vec::new();
    for row in rows {
        if row.Type == MIB_IF_TYPE_LOOPBACK {
            continue;
        }
        let luid = unsafe { row.InterfaceLuid.Value };
        let cur = NetDeltaBaseline {
            rx_bytes: row.InOctets,
            tx_bytes: row.OutOctets,
            rx_packets: row.InUcastPkts.saturating_add(row.InNUcastPkts),
            tx_packets: row.OutUcastPkts.saturating_add(row.OutNUcastPkts),
        };
        let (rx_bps, tx_bps, rx_pps, tx_pps) = if let Some(prev) = state.prev_nets.get(&luid) {
            (
                (cur.rx_bytes.saturating_sub(prev.rx_bytes) as f64 / dt).round() as u64,
                (cur.tx_bytes.saturating_sub(prev.tx_bytes) as f64 / dt).round() as u64,
                (cur.rx_packets.saturating_sub(prev.rx_packets) as f64 / dt).round() as u64,
                (cur.tx_packets.saturating_sub(prev.tx_packets) as f64 / dt).round() as u64,
            )
        } else {
            (0, 0, 0, 0)
        };
        state.prev_nets.insert(luid, cur);

        let is_up = row.OperStatus.0 == IfOperStatusUp.0;
        let interface_type = if row.Type == IF_TYPE_IEEE80211
            || row.PhysicalMediumType == NdisPhysicalMediumWirelessLan
            || row.PhysicalMediumType == NdisPhysicalMediumNative802_11
        {
            "Wi-Fi"
        } else if row.Type == IF_TYPE_ETHERNET_CSMACD {
            "Ethernet"
        } else {
            "Other"
        };

        let mac_len = (row.PhysicalAddressLength as usize).min(row.PhysicalAddress.len());
        let mac_address = (mac_len > 0).then(|| {
            row.PhysicalAddress[..mac_len]
                .iter()
                .map(|b| format!("{b:02X}"))
                .collect::<Vec<_>>()
                .join(":")
        });
        let link_speed = row.ReceiveLinkSpeed.max(row.TransmitLinkSpeed);

        out.push(NetworkInterfaceTelemetry {
            id: format!("if-{}", row.InterfaceIndex),
            name: wide_slice_to_string(&row.Alias),
            description: wide_slice_to_string(&row.Description),
            interface_type: interface_type.to_string(),
            is_up,
            link_speed_bps: (link_speed > 0 && link_speed != u64::MAX).then_some(link_speed),
            rx_bytes_per_sec: rx_bps,
            tx_bytes_per_sec: tx_bps,
            total_rx_bytes: row.InOctets,
            total_tx_bytes: row.OutOctets,
            rx_packets_per_sec: rx_pps,
            tx_packets_per_sec: tx_pps,
            mtu: (row.Mtu > 0).then_some(row.Mtu),
            ip_addresses: ip_map.get(&luid).cloned().unwrap_or_default(),
            mac_address,
        });
    }
    out
}

fn collect_unicast_ips() -> HashMap<u64, Vec<String>> {
    let mut map: HashMap<u64, Vec<String>> = HashMap::new();
    let mut raw_table: *mut MIB_UNICASTIPADDRESS_TABLE = std::ptr::null_mut();
    let err = unsafe { GetUnicastIpAddressTable(AF_UNSPEC, &mut raw_table) };
    if err != ERROR_SUCCESS || raw_table.is_null() {
        return map;
    }
    let _guard = MibTableGuard(raw_table);
    let table = unsafe { &*raw_table };
    let rows: &[MIB_UNICASTIPADDRESS_ROW] =
        unsafe { std::slice::from_raw_parts(table.Table.as_ptr(), table.NumEntries as usize) };
    for row in rows {
        let luid = unsafe { row.InterfaceLuid.Value };
        let family = unsafe { row.Address.si_family };
        let addr_str = if family == AF_INET {
            Ipv4Addr::from(unsafe { row.Address.Ipv4.sin_addr.S_un.S_addr }.to_ne_bytes())
                .to_string()
        } else if family == AF_INET6 {
            Ipv6Addr::from(unsafe { row.Address.Ipv6.sin6_addr.u.Byte }).to_string()
        } else {
            continue;
        };
        map.entry(luid).or_default().push(addr_str);
    }
    map
}

/// Queries Windows Restart Manager to list processes locking any of `paths`.
pub fn find_locks(paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
    if paths.is_empty() {
        return Ok(Vec::new());
    }
    let mut session = 0_u32;
    let mut key_buf = vec![0_u16; (CCH_RM_SESSION_KEY as usize) + 1];
    let start_err = unsafe { RmStartSession(&mut session, None, PWSTR(key_buf.as_mut_ptr())) };
    if start_err != ERROR_SUCCESS {
        return Err(WinSysError::win32(
            "RmStartSession",
            start_err.0,
            start_err.to_hresult().message(),
        ));
    }
    let _session_guard = RmSessionGuard(session);

    let wide_paths: Vec<Vec<u16>> = paths.iter().map(|p| to_wide_null(p)).collect();
    let ptrs: Vec<PCWSTR> = wide_paths.iter().map(|w| PCWSTR(w.as_ptr())).collect();
    let reg_err = unsafe { RmRegisterResources(session, Some(&ptrs), None, None) };
    if reg_err != ERROR_SUCCESS {
        return Err(WinSysError::win32(
            "RmRegisterResources",
            reg_err.0,
            reg_err.to_hresult().message(),
        ));
    }

    let mut needed = 0_u32;
    let mut count = 0_u32;
    let mut reboot_reasons = 0_u32;
    let mut list_err: WIN32_ERROR =
        unsafe { RmGetList(session, &mut needed, &mut count, None, &mut reboot_reasons) };
    let mut apps: Vec<RM_PROCESS_INFO> = Vec::new();
    while list_err == ERROR_MORE_DATA {
        count = needed;
        apps.resize(count as usize, RM_PROCESS_INFO::default());
        list_err = unsafe {
            RmGetList(
                session,
                &mut needed,
                &mut count,
                Some(apps.as_mut_ptr()),
                &mut reboot_reasons,
            )
        };
    }
    if list_err != ERROR_SUCCESS {
        return Err(WinSysError::win32(
            "RmGetList",
            list_err.0,
            list_err.to_hresult().message(),
        ));
    }

    let target_joined = paths.join("; ");
    Ok(apps[..(count as usize).min(apps.len())]
        .iter()
        .map(|info| {
            let app_name = wide_slice_to_string(&info.strAppName);
            let svc_name = wide_slice_to_string(&info.strServiceShortName);
            let process_name = if !svc_name.is_empty() {
                svc_name
            } else {
                app_name.clone()
            };
            let app_type = match info.ApplicationType {
                x if x == RmMainWindow => "MainWindow",
                x if x == RmOtherWindow => "OtherWindow",
                x if x == RmService => "Service",
                x if x == RmExplorer => "Explorer",
                x if x == RmConsole => "Console",
                x if x == RmCritical => "Critical",
                _ => "Unknown",
            };
            FileLockHolder {
                pid: info.Process.dwProcessId,
                process_name,
                app_name,
                app_type: app_type.to_string(),
                target_path: target_joined.clone(),
                restartable: info.bRestartable.as_bool(),
            }
        })
        .collect())
}
