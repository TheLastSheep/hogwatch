use std::collections::HashMap;
use std::mem::size_of;

use hogwatch_model::{BatteryTelemetry, GpuTelemetry};
use windows::core::{Interface, PCWSTR};
use windows::Win32::Foundation::{ERROR_SUCCESS, LUID, S_FALSE, S_OK};
use windows::Win32::Graphics::Dxgi::{
    CreateDXGIFactory1, IDXGIAdapter1, IDXGIAdapter3, IDXGIFactory1, IDXGIFactory6,
    DXGI_ADAPTER_FLAG_SOFTWARE, DXGI_GPU_PREFERENCE_UNSPECIFIED, DXGI_MEMORY_SEGMENT_GROUP_LOCAL,
    DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL, DXGI_QUERY_VIDEO_MEMORY_INFO,
};
use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_MULTITHREADED};
use windows::Win32::System::Performance::{
    PdhAddEnglishCounterW, PdhCloseQuery, PdhCollectQueryData, PdhGetFormattedCounterArrayW,
    PdhGetFormattedCounterValue, PdhOpenQueryW, PDH_FMT_COUNTERVALUE, PDH_FMT_COUNTERVALUE_ITEM_W,
    PDH_FMT_DOUBLE, PDH_HCOUNTER, PDH_HQUERY, PDH_MORE_DATA,
};
use windows::Win32::System::Power::{
    CallNtPowerInformation, GetSystemPowerStatus, SystemBatteryState, SYSTEM_BATTERY_STATE,
    SYSTEM_POWER_STATUS,
};

pub(crate) use crate::win32::disks::sample_disks;
use crate::win32::util::{pwstr_to_string, to_wide_null, wide_slice_to_string};

/// PDH query wrapper tracking GPU engine utilization and CPU processor performance.
pub(crate) struct PdhGpuMonitor {
    query: PDH_HQUERY,
    gpu_counter: Option<PDH_HCOUNTER>,
    cpu_perf_counter: Option<PDH_HCOUNTER>,
}

// SAFETY: `PdhGpuMonitor` is exclusively owned inside `Mutex<Win32State>` and PDH queries are thread-safe under external synchronization.
unsafe impl Send for PdhGpuMonitor {}

impl Drop for PdhGpuMonitor {
    fn drop(&mut self) {
        if !self.query.is_invalid() {
            // SAFETY: Valid PDH query handle opened via `PdhOpenQueryW`.
            unsafe {
                let _ = PdhCloseQuery(self.query);
            }
        }
    }
}

impl PdhGpuMonitor {
    pub fn try_new() -> Option<Self> {
        let mut query = PDH_HQUERY::default();
        // SAFETY: Opens an empty live PDH query.
        if unsafe { PdhOpenQueryW(PCWSTR::null(), 0, &mut query) } != ERROR_SUCCESS.0 {
            return None;
        }
        let gpu_path = to_wide_null(r"\GPU Engine(*)\Utilization Percentage");
        let mut gpu_counter = PDH_HCOUNTER::default();
        let gpu_ok =
            unsafe { PdhAddEnglishCounterW(query, PCWSTR(gpu_path.as_ptr()), 0, &mut gpu_counter) }
                == ERROR_SUCCESS.0;

        let cpu_path = to_wide_null(r"\Processor Information(_Total)\% Processor Performance");
        let mut cpu_counter = PDH_HCOUNTER::default();
        let cpu_ok =
            unsafe { PdhAddEnglishCounterW(query, PCWSTR(cpu_path.as_ptr()), 0, &mut cpu_counter) }
                == ERROR_SUCCESS.0;

        if !gpu_ok && !cpu_ok {
            unsafe {
                let _ = PdhCloseQuery(query);
            }
            return None;
        }
        unsafe {
            let _ = PdhCollectQueryData(query);
        }
        Some(Self {
            query,
            gpu_counter: gpu_ok.then_some(gpu_counter),
            cpu_perf_counter: cpu_ok.then_some(cpu_counter),
        })
    }

    pub fn collect(&mut self) -> (HashMap<(i32, u32), f64>, Option<f64>) {
        let mut gpu_by_luid = HashMap::new();
        // SAFETY: Collects latest PDH sample for all counters in `self.query`.
        if unsafe { PdhCollectQueryData(self.query) } != ERROR_SUCCESS.0 {
            return (gpu_by_luid, None);
        }
        if let Some(counter) = self.gpu_counter {
            gpu_by_luid = read_pdh_gpu_luid_totals(counter);
        }
        let cpu_perf_pct = self.cpu_perf_counter.and_then(|counter| {
            let mut val = PDH_FMT_COUNTERVALUE::default();
            let status =
                unsafe { PdhGetFormattedCounterValue(counter, PDH_FMT_DOUBLE, None, &mut val) };
            if status == ERROR_SUCCESS.0 && val.CStatus == 0 {
                let pct = unsafe { val.Anonymous.doubleValue };
                pct.is_finite().then_some(pct)
            } else {
                None
            }
        });
        (gpu_by_luid, cpu_perf_pct)
    }
}

fn read_pdh_gpu_luid_totals(counter: PDH_HCOUNTER) -> HashMap<(i32, u32), f64> {
    let mut result = HashMap::new();
    let mut buf_bytes = 0_u32;
    let mut item_count = 0_u32;
    let status = unsafe {
        PdhGetFormattedCounterArrayW(
            counter,
            PDH_FMT_DOUBLE,
            &mut buf_bytes,
            &mut item_count,
            None,
        )
    };
    if status != PDH_MORE_DATA || buf_bytes == 0 {
        return result;
    }
    let u64_words = (buf_bytes as usize).div_ceil(size_of::<u64>());
    let mut aligned_buf = vec![0_u64; u64_words];
    let items_ptr = aligned_buf
        .as_mut_ptr()
        .cast::<PDH_FMT_COUNTERVALUE_ITEM_W>();
    let status2 = unsafe {
        PdhGetFormattedCounterArrayW(
            counter,
            PDH_FMT_DOUBLE,
            &mut buf_bytes,
            &mut item_count,
            Some(items_ptr),
        )
    };
    if status2 != ERROR_SUCCESS.0 || item_count == 0 {
        return result;
    }
    let items = unsafe { std::slice::from_raw_parts(items_ptr, item_count as usize) };
    for item in items {
        if item.FmtValue.CStatus != 0 {
            continue;
        }
        let util = unsafe { item.FmtValue.Anonymous.doubleValue };
        if !util.is_finite() || util <= 0.0 {
            continue;
        }
        if let Some(name) = pwstr_to_string(item.szName) {
            if let Some(luid) = parse_pdh_gpu_luid(&name) {
                let entry = result.entry(luid).or_insert(0.0_f64);
                *entry = (*entry + util).min(100.0);
            }
        }
    }
    result
}

fn parse_pdh_gpu_luid(instance_name: &str) -> Option<(i32, u32)> {
    let idx = instance_name.find("luid_0x")?;
    let rest = &instance_name[idx + 7..];
    let mut parts = rest.split('_');
    let high_hex = parts.next()?;
    let low_hex = parts.next()?.strip_prefix("0x")?;
    let high = u32::from_str_radix(high_hex, 16).ok()? as i32;
    let low = u32::from_str_radix(low_hex, 16).ok()?;
    Some((high, low))
}

struct ComGuard(bool);

impl Drop for ComGuard {
    fn drop(&mut self) {
        if self.0 {
            // SAFETY: Matches a successful `CoInitializeEx` (`S_OK` / `S_FALSE`) on this thread.
            unsafe {
                CoUninitialize();
            }
        }
    }
}

/// Enumerates DXGI hardware GPUs (IDXGIFactory6 on Win10 1803+/Win11, IDXGIFactory1 fallback on Win10 1507–1709).
pub(crate) fn sample_gpus(pdh_gpu: Option<&mut PdhGpuMonitor>) -> (Vec<GpuTelemetry>, Option<f64>) {
    let (gpu_util_map, cpu_perf_pct) = pdh_gpu.map(PdhGpuMonitor::collect).unwrap_or_default();

    // SAFETY: Balanced COM initialization per-thread; ignores `RPC_E_CHANGED_MODE` if thread already uses STA.
    let hr = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
    let _com_guard = ComGuard(hr == S_OK || hr == S_FALSE);

    let mut adapters: Vec<IDXGIAdapter1> = Vec::new();
    if let Ok(factory6) = unsafe { CreateDXGIFactory1::<IDXGIFactory6>() } {
        for idx in 0..16_u32 {
            let Ok(adapter) = (unsafe {
                factory6.EnumAdapterByGpuPreference::<IDXGIAdapter1>(
                    idx,
                    DXGI_GPU_PREFERENCE_UNSPECIFIED,
                )
            }) else {
                break;
            };
            adapters.push(adapter);
        }
    } else if let Ok(factory1) = unsafe { CreateDXGIFactory1::<IDXGIFactory1>() } {
        for idx in 0..16_u32 {
            let Ok(adapter) = (unsafe { factory1.EnumAdapters1(idx) }) else {
                break;
            };
            adapters.push(adapter);
        }
    } else {
        return (Vec::new(), cpu_perf_pct);
    }

    let mut gpus = Vec::new();
    for (idx, adapter1) in adapters.into_iter().enumerate() {
        let Ok(desc) = (unsafe { adapter1.GetDesc1() }) else {
            continue;
        };
        if (desc.Flags & (DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32)) != 0 {
            continue;
        }
        let mut local_mem = DXGI_QUERY_VIDEO_MEMORY_INFO::default();
        let mut shared_mem = DXGI_QUERY_VIDEO_MEMORY_INFO::default();
        if let Ok(adapter3) = adapter1.cast::<IDXGIAdapter3>() {
            let _ = unsafe {
                adapter3.QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &mut local_mem)
            };
            let _ = unsafe {
                adapter3.QueryVideoMemoryInfo(
                    0,
                    DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL,
                    &mut shared_mem,
                )
            };
        }

        let name = wide_slice_to_string(&desc.Description);
        let luid: LUID = desc.AdapterLuid;
        let utilization_percent = gpu_util_map.get(&(luid.HighPart, luid.LowPart)).copied();
        let is_integrated = desc.DedicatedVideoMemory <= 512 * 1024 * 1024;

        gpus.push(GpuTelemetry {
            id: format!("dxgi-{idx}-{:08x}{:08x}", luid.HighPart, luid.LowPart),
            name,
            vendor: vendor_name(desc.VendorId).to_string(),
            utilization_percent,
            temperature_celsius: None,
            dedicated_vram_used_bytes: local_mem.CurrentUsage,
            dedicated_vram_total_bytes: desc.DedicatedVideoMemory as u64,
            shared_vram_used_bytes: shared_mem.CurrentUsage,
            shared_vram_total_bytes: desc.SharedSystemMemory as u64,
            power_watts: None,
            is_integrated,
        });
    }
    (gpus, cpu_perf_pct)
}

fn vendor_name(vendor_id: u32) -> &'static str {
    match vendor_id {
        0x10DE => "NVIDIA",
        0x1002 | 0x1022 => "AMD",
        0x8086 => "Intel",
        0x1414 => "Microsoft",
        0x5143 => "Qualcomm",
        0x13B5 => "ARM",
        _ => "GPU",
    }
}

/// Samples Windows battery charge, AC state, and power draw.
pub(crate) fn sample_battery() -> Option<BatteryTelemetry> {
    let mut status = SYSTEM_POWER_STATUS::default();
    // SAFETY: Standard Win32 power status query.
    unsafe { GetSystemPowerStatus(&mut status) }.ok()?;
    if (status.BatteryFlag & 128) != 0 || status.BatteryLifePercent == 255 {
        return None;
    }

    let mut nt_batt = SYSTEM_BATTERY_STATE::default();
    let nt_ok = unsafe {
        CallNtPowerInformation(
            SystemBatteryState,
            None,
            0,
            Some((&mut nt_batt as *mut SYSTEM_BATTERY_STATE).cast()),
            size_of::<SYSTEM_BATTERY_STATE>() as u32,
        )
    }
    .is_ok();

    let power_watts = if nt_ok && nt_batt.Rate != 0 && nt_batt.Rate != u32::MAX {
        let mw = (nt_batt.Rate as i32).unsigned_abs();
        Some(f64::from(mw) / 1000.0)
    } else {
        None
    };

    let remaining_minutes = if status.BatteryLifeTime != u32::MAX {
        Some(status.BatteryLifeTime / 60)
    } else if nt_ok && nt_batt.EstimatedTime != u32::MAX && nt_batt.EstimatedTime > 0 {
        Some(nt_batt.EstimatedTime / 60)
    } else {
        None
    };

    Some(BatteryTelemetry {
        present: true,
        is_charging: (status.BatteryFlag & 8) != 0 || (nt_ok && nt_batt.Charging != 0),
        on_ac_power: status.ACLineStatus == 1 || (nt_ok && nt_batt.AcOnLine != 0),
        charge_percent: f64::from(status.BatteryLifePercent.min(100)),
        power_watts,
        voltage_mv: None,
        remaining_minutes,
        design_capacity_mwh: None,
        full_charge_capacity_mwh: nt_ok.then_some(nt_batt.MaxCapacity).filter(|&v| v > 0),
        cycle_count: None,
        health_percent: None,
        temperature_celsius: None,
    })
}
