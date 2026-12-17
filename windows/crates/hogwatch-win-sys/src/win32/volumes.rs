use std::collections::BTreeMap;
use std::mem::size_of;

use hogwatch_model::DiskVolumeTelemetry;
use windows::core::PCWSTR;
use windows::Win32::Storage::FileSystem::{
    CreateFileW, GetDiskFreeSpaceExW, GetDriveTypeW, GetLogicalDriveStringsW,
    GetVolumeInformationW, FILE_ATTRIBUTE_NORMAL, FILE_SHARE_READ, FILE_SHARE_WRITE,
    IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS, OPEN_EXISTING,
};
use windows::Win32::System::Ioctl::VOLUME_DISK_EXTENTS;
use windows::Win32::System::WindowsProgramming::DRIVE_FIXED;
use windows::Win32::System::IO::DeviceIoControl;

use crate::win32::util::{to_wide_null, wide_slice_to_string, OwnedHandle};

pub(crate) fn collect_fixed_volumes() -> BTreeMap<u32, Vec<DiskVolumeTelemetry>> {
    let mut grouped: BTreeMap<u32, Vec<DiskVolumeTelemetry>> = BTreeMap::new();
    let mut buf = vec![0_u16; 512];
    let len = unsafe { GetLogicalDriveStringsW(Some(&mut buf)) };
    if len == 0 {
        return grouped;
    }
    let slice = &buf[..(len as usize).min(buf.len())];
    for root_u16 in slice.split(|&c| c == 0).filter(|s| !s.is_empty()) {
        let root_str = String::from_utf16_lossy(root_u16);
        let root_w = to_wide_null(&root_str);
        if unsafe { GetDriveTypeW(PCWSTR(root_w.as_ptr())) } != DRIVE_FIXED {
            continue;
        }
        let mut total_bytes = 0_u64;
        let mut free_avail = 0_u64;
        let space_ok = unsafe {
            GetDiskFreeSpaceExW(
                PCWSTR(root_w.as_ptr()),
                Some(&mut free_avail),
                Some(&mut total_bytes),
                None,
            )
        }
        .is_ok();
        if !space_ok {
            continue;
        }

        let mut label_buf = [0_u16; 128];
        let mut fs_buf = [0_u16; 64];
        let vol_ok = unsafe {
            GetVolumeInformationW(
                PCWSTR(root_w.as_ptr()),
                Some(&mut label_buf),
                None,
                None,
                None,
                Some(&mut fs_buf),
            )
        }
        .is_ok();
        let label = if vol_ok {
            wide_slice_to_string(&label_buf)
        } else {
            String::new()
        };
        let filesystem = if vol_ok {
            wide_slice_to_string(&fs_buf)
        } else {
            "NTFS".to_string()
        };
        let disk_num = resolve_volume_disk_number(&root_str).unwrap_or(0);
        grouped
            .entry(disk_num)
            .or_default()
            .push(DiskVolumeTelemetry {
                mount_point: root_str,
                label,
                filesystem,
                total_bytes,
                available_bytes: free_avail,
                used_bytes: total_bytes.saturating_sub(free_avail),
            });
    }
    grouped
}

fn resolve_volume_disk_number(root: &str) -> Option<u32> {
    let trimmed = root.trim_end_matches('\\');
    let dev_path = to_wide_null(&format!(r"\\.\{trimmed}"));
    let handle = OwnedHandle(
        unsafe {
            CreateFileW(
                PCWSTR(dev_path.as_ptr()),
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
    let mut extents = VOLUME_DISK_EXTENTS::default();
    let mut returned = 0_u32;
    unsafe {
        DeviceIoControl(
            handle.0,
            IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS,
            None,
            0,
            Some((&mut extents as *mut VOLUME_DISK_EXTENTS).cast()),
            size_of::<VOLUME_DISK_EXTENTS>() as u32,
            Some(&mut returned),
            None,
        )
    }
    .ok()?;
    (extents.NumberOfDiskExtents > 0).then_some(extents.Extents[0].DiskNumber)
}
