use std::collections::HashMap;
use std::ffi::c_void;
use std::mem::{offset_of, size_of, size_of_val};
use std::net::{Ipv4Addr, Ipv6Addr};
use std::ptr;

use hogwatch_model::{SocketConnection, SocketProtocol, SocketState};
use windows::Win32::Foundation::{ERROR_INSUFFICIENT_BUFFER, ERROR_SUCCESS};
use windows::Win32::NetworkManagement::IpHelper::{
    GetExtendedTcpTable, GetExtendedUdpTable, MIB_TCP6ROW_OWNER_PID, MIB_TCP6TABLE_OWNER_PID,
    MIB_TCPROW_OWNER_PID, MIB_TCPTABLE_OWNER_PID, MIB_TCP_STATE_CLOSED, MIB_TCP_STATE_CLOSE_WAIT,
    MIB_TCP_STATE_CLOSING, MIB_TCP_STATE_ESTAB, MIB_TCP_STATE_FIN_WAIT1, MIB_TCP_STATE_FIN_WAIT2,
    MIB_TCP_STATE_LAST_ACK, MIB_TCP_STATE_LISTEN, MIB_TCP_STATE_SYN_RCVD, MIB_TCP_STATE_SYN_SENT,
    MIB_TCP_STATE_TIME_WAIT, MIB_UDP6ROW_OWNER_PID, MIB_UDP6TABLE_OWNER_PID, MIB_UDPROW_OWNER_PID,
    MIB_UDPTABLE_OWNER_PID, TCP_TABLE_OWNER_PID_ALL, UDP_TABLE_OWNER_PID,
};
use windows::Win32::Networking::WinSock::{AF_INET, AF_INET6};

/// Enumerates active TCP/UDP IPv4 and IPv6 sockets mapped to owning process IDs.
pub(crate) fn sample_connections(proc_names: &HashMap<u32, String>) -> Vec<SocketConnection> {
    let mut out = Vec::new();
    if let Some((buf, valid_bytes)) = fetch_extended_table(|ptr, sz| unsafe {
        GetExtendedTcpTable(
            ptr,
            sz,
            true,
            u32::from(AF_INET.0),
            TCP_TABLE_OWNER_PID_ALL,
            0,
        )
    }) {
        let rows: Vec<MIB_TCPROW_OWNER_PID> =
            parse_mib_rows(&buf, valid_bytes, offset_of!(MIB_TCPTABLE_OWNER_PID, table));
        for r in &rows {
            out.push(make_tcp_conn(
                SocketProtocol::Tcp,
                r.dwState as i32,
                Ipv4Addr::from(r.dwLocalAddr.to_ne_bytes()).to_string(),
                r.dwLocalPort,
                Ipv4Addr::from(r.dwRemoteAddr.to_ne_bytes()).to_string(),
                r.dwRemotePort,
                r.dwOwningPid,
                proc_names,
            ));
        }
    }
    if let Some((buf, valid_bytes)) = fetch_extended_table(|ptr, sz| unsafe {
        GetExtendedTcpTable(
            ptr,
            sz,
            true,
            u32::from(AF_INET6.0),
            TCP_TABLE_OWNER_PID_ALL,
            0,
        )
    }) {
        let rows: Vec<MIB_TCP6ROW_OWNER_PID> = parse_mib_rows(
            &buf,
            valid_bytes,
            offset_of!(MIB_TCP6TABLE_OWNER_PID, table),
        );
        for r in &rows {
            out.push(make_tcp_conn(
                SocketProtocol::Tcp6,
                r.dwState as i32,
                Ipv6Addr::from(r.ucLocalAddr).to_string(),
                r.dwLocalPort,
                Ipv6Addr::from(r.ucRemoteAddr).to_string(),
                r.dwRemotePort,
                r.dwOwningPid,
                proc_names,
            ));
        }
    }
    if let Some((buf, valid_bytes)) = fetch_extended_table(|ptr, sz| unsafe {
        GetExtendedUdpTable(ptr, sz, true, u32::from(AF_INET.0), UDP_TABLE_OWNER_PID, 0)
    }) {
        let rows: Vec<MIB_UDPROW_OWNER_PID> =
            parse_mib_rows(&buf, valid_bytes, offset_of!(MIB_UDPTABLE_OWNER_PID, table));
        for r in &rows {
            out.push(make_udp_conn(
                SocketProtocol::Udp,
                Ipv4Addr::from(r.dwLocalAddr.to_ne_bytes()).to_string(),
                r.dwLocalPort,
                r.dwOwningPid,
                proc_names,
            ));
        }
    }
    if let Some((buf, valid_bytes)) = fetch_extended_table(|ptr, sz| unsafe {
        GetExtendedUdpTable(ptr, sz, true, u32::from(AF_INET6.0), UDP_TABLE_OWNER_PID, 0)
    }) {
        let rows: Vec<MIB_UDP6ROW_OWNER_PID> = parse_mib_rows(
            &buf,
            valid_bytes,
            offset_of!(MIB_UDP6TABLE_OWNER_PID, table),
        );
        for r in &rows {
            out.push(make_udp_conn(
                SocketProtocol::Udp6,
                Ipv6Addr::from(r.ucLocalAddr).to_string(),
                r.dwLocalPort,
                r.dwOwningPid,
                proc_names,
            ));
        }
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn make_tcp_conn(
    protocol: SocketProtocol,
    raw_state: i32,
    local_address: String,
    local_port_raw: u32,
    remote_addr: String,
    remote_port_raw: u32,
    pid: u32,
    proc_names: &HashMap<u32, String>,
) -> SocketConnection {
    let state = map_tcp_state(raw_state);
    let rport = decode_port(remote_port_raw);
    SocketConnection {
        protocol,
        state,
        local_address,
        local_port: decode_port(local_port_raw),
        remote_address: (state != SocketState::Listen).then_some(remote_addr),
        remote_port: (state != SocketState::Listen && rport > 0).then_some(rport),
        pid,
        process_name: proc_names
            .get(&pid)
            .cloned()
            .unwrap_or_else(|| format!("pid:{pid}")),
    }
}

fn make_udp_conn(
    protocol: SocketProtocol,
    local_address: String,
    local_port_raw: u32,
    pid: u32,
    proc_names: &HashMap<u32, String>,
) -> SocketConnection {
    SocketConnection {
        protocol,
        state: SocketState::Unknown,
        local_address,
        local_port: decode_port(local_port_raw),
        remote_address: None,
        remote_port: None,
        pid,
        process_name: proc_names
            .get(&pid)
            .cloned()
            .unwrap_or_else(|| format!("pid:{pid}")),
    }
}

fn parse_mib_rows<Row: Copy>(buf: &[u64], valid_bytes: usize, table_offset: usize) -> Vec<Row> {
    let raw = buf.as_ptr().cast::<u8>();
    let avail = valid_bytes.min(size_of_val(buf));
    if avail < size_of::<u32>() || avail < table_offset {
        return Vec::new();
    }
    // SAFETY: `avail >= size_of::<u32>()` and `dwNumEntries` sits at byte offset 0 of every MIB table.
    let raw_count = unsafe { ptr::read_unaligned(raw.cast::<u32>()) } as usize;
    let max_rows = (avail - table_offset) / size_of::<Row>();
    let count = raw_count.min(max_rows);
    let mut rows = Vec::with_capacity(count);
    for i in 0..count {
        // SAFETY: `table_offset + (i + 1) * size_of::<Row>() <= avail`.
        let row = unsafe {
            ptr::read_unaligned(raw.add(table_offset + i * size_of::<Row>()).cast::<Row>())
        };
        rows.push(row);
    }
    rows
}

fn fetch_extended_table<F>(mut query: F) -> Option<(Vec<u64>, usize)>
where
    F: FnMut(Option<*mut c_void>, *mut u32) -> u32,
{
    let mut size = 0_u32;
    let initial = query(None, &mut size);
    if (initial != ERROR_INSUFFICIENT_BUFFER.0 && initial != ERROR_SUCCESS.0) || size == 0 {
        return None;
    }
    let mut buf = vec![0_u64; (size as usize).div_ceil(size_of::<u64>())];
    loop {
        let mut cap = (buf.len() * size_of::<u64>()) as u32;
        let status = query(Some(buf.as_mut_ptr().cast()), &mut cap);
        if status == ERROR_SUCCESS.0 {
            return Some((buf, cap as usize));
        }
        if status == ERROR_INSUFFICIENT_BUFFER.0 && cap > (buf.len() * size_of::<u64>()) as u32 {
            buf.resize((cap as usize).div_ceil(size_of::<u64>()), 0);
            continue;
        }
        return None;
    }
}

fn decode_port(raw: u32) -> u16 {
    u16::from_be((raw & 0xFFFF) as u16)
}

fn map_tcp_state(raw: i32) -> SocketState {
    if raw == MIB_TCP_STATE_LISTEN.0 {
        SocketState::Listen
    } else if raw == MIB_TCP_STATE_ESTAB.0 {
        SocketState::Established
    } else if raw == MIB_TCP_STATE_SYN_SENT.0 {
        SocketState::SynSent
    } else if raw == MIB_TCP_STATE_SYN_RCVD.0 {
        SocketState::SynReceived
    } else if raw == MIB_TCP_STATE_FIN_WAIT1.0 {
        SocketState::FinWait1
    } else if raw == MIB_TCP_STATE_FIN_WAIT2.0 {
        SocketState::FinWait2
    } else if raw == MIB_TCP_STATE_TIME_WAIT.0 {
        SocketState::TimeWait
    } else if raw == MIB_TCP_STATE_CLOSE_WAIT.0 {
        SocketState::CloseWait
    } else if raw == MIB_TCP_STATE_LAST_ACK.0 {
        SocketState::LastAck
    } else if raw == MIB_TCP_STATE_CLOSING.0 {
        SocketState::Closing
    } else if raw == MIB_TCP_STATE_CLOSED.0 {
        SocketState::Closed
    } else {
        SocketState::Unknown
    }
}
