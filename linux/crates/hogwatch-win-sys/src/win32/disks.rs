use std::collections::BTreeMap;
use std::ffi::CStr;
use std::mem::size_of;

use hogwatch_model::{DiskTelemetry, DiskVolumeTelemetry};
use windows::core::PCWSTR;
use windows::Win32::Foundation::HANDLE;
use windows::Win32::Storage::FileSystem::{
    BusTypeAta, BusTypeAtapi, BusTypeFibre, BusTypeNvme, BusTypeRAID, BusTypeSas, BusTypeSata,
    BusTypeScsi, BusTypeSd, BusTypeSpaces, BusTypeUsb, BusTypeVirtual, CreateFileW,
    FILE_ATTRIBUTE_NORMAL, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING, STORAGE_BUS_TYPE,
};
use windows::Win32::System::Ioctl::{
    PropertyStandardQuery, StorageDeviceProperty, StorageDeviceTemperatureProperty,
    DISK_PERFORMANCE, GET_LENGTH_INFORMATION, IOCTL_DISK_GET_LENGTH_INFO, IOCTL_DISK_PERFORMANCE,
    IOCTL_STORAGE_QUERY_PROPERTY, STORAGE_DEVICE_DESCRIPTOR, STORAGE_PROPERTY_QUERY,
    STORAGE_TEMPERATURE_DATA_DESCRIPTOR,
};
use windows::Win32::System::IO::DeviceIoControl;

use crate::win32::util::{to_wide_null, AlignedBuf, OwnedHandle};
use crate::win32::volumes::collect_fixed_volumes;
use crate::win32::{DiskPerfBaseline, Win32State};

/// Samples physical NVMe/SATA/USB disks and mounted NTFS/ReFS volumes via `DeviceIoControl`.
pub(crate) fn sample_disks(state: &mut Win32State, elapsed_secs: f64) -> Vec<DiskTelemetry> {
    let mut disk_numbers: BTreeMap<u32, Vec<DiskVolumeTelemetry>> = collect_fixed_volumes();
    if disk_numbers.is_empty() {
        for n in 0..4_u32 {
            disk_numbers.entry(n).or_default();
        }
    }

    disk_numbers
        .into_iter()
        .filter_map(|(disk_num, volumes)| {
            inspect_physical_disk(state, disk_num, volumes, elapsed_secs)
        })
        .collect()
}

fn inspect_physical_disk(
    state: &mut Win32State,
    disk_num: u32,
    volumes: Vec<DiskVolumeTelemetry>,
    elapsed_secs: f64,
) -> Option<DiskTelemetry> {
    let dev_id = format!(r"\\.\PhysicalDrive{disk_num}");
    let dev_w = to_wide_null(&dev_id);
    let handle = OwnedHandle(
        unsafe {
            CreateFileW(
                PCWSTR(dev_w.as_ptr()),
                0,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                None,
                OPEN_EXISTING,
                FILE_ATTRIBUTE_NORMAL,
                None,
            )
        }
        .ok()?,
    );

    let (model, bus_type) = query_storage_device_descriptor(handle.0);
    let temperature_celsius = query_storage_temperature(handle.0);
    let mut length_info = GET_LENGTH_INFORMATION::default();
    let mut bytes_ret = 0_u32;
    let capacity_bytes = if unsafe {
        DeviceIoControl(
            handle.0,
            IOCTL_DISK_GET_LENGTH_INFO,
            None,
            0,
            Some((&mut length_info as *mut GET_LENGTH_INFORMATION).cast()),
            size_of::<GET_LENGTH_INFORMATION>() as u32,
            Some(&mut bytes_ret),
            None,
        )
    }
    .is_ok()
    {
        length_info.Length.max(0) as u64
    } else {
        volumes.iter().map(|v| v.total_bytes).sum()
    };

    let mut perf = DISK_PERFORMANCE::default();
    let mut perf_ret = 0_u32;
    let perf_ok = unsafe {
        DeviceIoControl(
            handle.0,
            IOCTL_DISK_PERFORMANCE,
            None,
            0,
            Some((&mut perf as *mut DISK_PERFORMANCE).cast()),
            size_of::<DISK_PERFORMANCE>() as u32,
            Some(&mut perf_ret),
            None,
        )
    }
    .is_ok();

    let (read_bps, write_bps, read_iops, write_iops, active_pct, latency_ms, data_r, data_w) =
        if perf_ok {
            let cur = DiskPerfBaseline {
                read_bytes: perf.BytesRead.max(0) as u64,
                write_bytes: perf.BytesWritten.max(0) as u64,
                read_count: u64::from(perf.ReadCount),
                write_count: u64::from(perf.WriteCount),
                read_time_100ns: perf.ReadTime.max(0) as u64,
                write_time_100ns: perf.WriteTime.max(0) as u64,
                idle_time_100ns: perf.IdleTime.max(0) as u64,
                query_time_100ns: perf.QueryTime.max(0) as u64,
            };
            let metrics = compute_disk_deltas(state.prev_disks.get(&dev_id), &cur, elapsed_secs);
            state.prev_disks.insert(dev_id.clone(), cur);
            metrics
        } else {
            (0, 0, 0, 0, 0.0, 0.0, None, None)
        };

    let media_type = if bus_type == "NVMe" {
        "SSD"
    } else {
        "Fixed Disk"
    }
    .to_string();

    Some(DiskTelemetry {
        id: dev_id,
        device_name: format!("PhysicalDrive{disk_num}"),
        model,
        bus_type,
        media_type,
        capacity_bytes,
        read_bytes_per_sec: read_bps,
        write_bytes_per_sec: write_bps,
        read_iops,
        write_iops,
        active_percent: active_pct,
        avg_latency_ms: latency_ms,
        temperature_celsius,
        smart_status: None,
        health_percent: None,
        power_on_hours: None,
        data_read_bytes: data_r,
        data_written_bytes: data_w,
        media_errors: None,
        volumes,
    })
}

fn compute_disk_deltas(
    prev: Option<&DiskPerfBaseline>,
    cur: &DiskPerfBaseline,
    elapsed_secs: f64,
) -> (u64, u64, u64, u64, f64, f64, Option<u64>, Option<u64>) {
    let Some(p) = prev else {
        return (
            0,
            0,
            0,
            0,
            0.0,
            0.0,
            Some(cur.read_bytes),
            Some(cur.write_bytes),
        );
    };
    let dt = elapsed_secs.max(0.05);
    let dr = cur.read_bytes.saturating_sub(p.read_bytes);
    let dw = cur.write_bytes.saturating_sub(p.write_bytes);
    let dri = cur.read_count.saturating_sub(p.read_count);
    let dwi = cur.write_count.saturating_sub(p.write_count);
    let d_io = dri + dwi;
    let d_busy_100ns = cur.read_time_100ns.saturating_sub(p.read_time_100ns)
        + cur.write_time_100ns.saturating_sub(p.write_time_100ns);
    let d_idle_100ns = cur.idle_time_100ns.saturating_sub(p.idle_time_100ns);
    let d_query_100ns = cur.query_time_100ns.saturating_sub(p.query_time_100ns);

    let active_pct = if d_query_100ns > 0 {
        let idle_ratio = (d_idle_100ns as f64 / d_query_100ns as f64).clamp(0.0, 1.0);
        (1.0 - idle_ratio) * 100.0
    } else {
        ((d_busy_100ns as f64 / 10_000_000.0) / dt * 100.0).clamp(0.0, 100.0)
    };
    let latency_ms = if d_io > 0 {
        (d_busy_100ns as f64 / 10_000.0) / (d_io as f64)
    } else {
        0.0
    };
    (
        (dr as f64 / dt).round() as u64,
        (dw as f64 / dt).round() as u64,
        (dri as f64 / dt).round() as u64,
        (dwi as f64 / dt).round() as u64,
        active_pct,
        latency_ms,
        Some(cur.read_bytes),
        Some(cur.write_bytes),
    )
}

fn query_storage_device_descriptor(handle: HANDLE) -> (String, String) {
    let query = STORAGE_PROPERTY_QUERY {
        PropertyId: StorageDeviceProperty,
        QueryType: PropertyStandardQuery,
        AdditionalParameters: [0],
    };
    let mut buf = AlignedBuf::with_byte_len(1024);
    let mut returned = 0_u32;
    let ok = unsafe {
        DeviceIoControl(
            handle,
            IOCTL_STORAGE_QUERY_PROPERTY,
            Some((&query as *const STORAGE_PROPERTY_QUERY).cast()),
            size_of::<STORAGE_PROPERTY_QUERY>() as u32,
            Some(buf.as_mut_ptr().cast()),
            buf.byte_len() as u32,
            Some(&mut returned),
            None,
        )
    }
    .is_ok();
    if !ok || (returned as usize) < size_of::<STORAGE_DEVICE_DESCRIPTOR>() {
        return ("Physical Disk".to_string(), "Unknown".to_string());
    }
    let desc = unsafe { &*buf.as_ptr().cast::<STORAGE_DEVICE_DESCRIPTOR>() };
    let valid_len = (returned as usize).min(buf.byte_len());
    let raw = buf.as_bytes();
    let vendor = read_cstr_at(&raw[..valid_len], desc.VendorIdOffset as usize);
    let product = read_cstr_at(&raw[..valid_len], desc.ProductIdOffset as usize);
    let model = match (vendor.trim(), product.trim()) {
        ("", "") => "Physical Disk".to_string(),
        ("", p) => p.to_string(),
        (v, "") => v.to_string(),
        (v, p) if p.to_ascii_lowercase().starts_with(&v.to_ascii_lowercase()) => p.to_string(),
        (v, p) => format!("{v} {p}"),
    };
    (model, bus_type_label(desc.BusType).to_string())
}

fn query_storage_temperature(handle: HANDLE) -> Option<f64> {
    let query = STORAGE_PROPERTY_QUERY {
        PropertyId: StorageDeviceTemperatureProperty,
        QueryType: PropertyStandardQuery,
        AdditionalParameters: [0],
    };
    let mut buf = AlignedBuf::with_byte_len(512);
    let mut returned = 0_u32;
    unsafe {
        DeviceIoControl(
            handle,
            IOCTL_STORAGE_QUERY_PROPERTY,
            Some((&query as *const STORAGE_PROPERTY_QUERY).cast()),
            size_of::<STORAGE_PROPERTY_QUERY>() as u32,
            Some(buf.as_mut_ptr().cast()),
            buf.byte_len() as u32,
            Some(&mut returned),
            None,
        )
    }
    .ok()?;
    if (returned as usize) < size_of::<STORAGE_TEMPERATURE_DATA_DESCRIPTOR>() {
        return None;
    }
    let desc = unsafe { &*buf.as_ptr().cast::<STORAGE_TEMPERATURE_DATA_DESCRIPTOR>() };
    if desc.InfoCount == 0 {
        return None;
    }
    let temp_c = f64::from(desc.TemperatureInfo[0].Temperature);
    (temp_c > -40.0 && temp_c < 150.0).then_some(temp_c)
}

fn read_cstr_at(buf: &[u8], offset: usize) -> String {
    if offset == 0 || offset >= buf.len() {
        return String::new();
    }
    CStr::from_bytes_until_nul(&buf[offset..])
        .ok()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default()
}

fn bus_type_label(bus: STORAGE_BUS_TYPE) -> &'static str {
    match bus {
        b if b == BusTypeNvme => "NVMe",
        b if b == BusTypeSata => "SATA",
        b if b == BusTypeScsi => "SCSI",
        b if b == BusTypeSas => "SAS",
        b if b == BusTypeUsb => "USB",
        b if b == BusTypeAta || b == BusTypeAtapi => "ATA",
        b if b == BusTypeRAID => "RAID",
        b if b == BusTypeFibre => "Fibre",
        b if b == BusTypeSd => "SD",
        b if b == BusTypeSpaces => "StorageSpaces",
        b if b == BusTypeVirtual => "Virtual",
        _ => "Unknown",
    }
}
