use crate::settings::{ByteUnitMode, NetRateUnitMode};

const BYTE_UNITS_IEC: [&str; 6] = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"];
const BYTE_UNITS_SI: [&str; 6] = ["B", "KB", "MB", "GB", "TB", "PB"];
const BIT_RATE_UNITS: [&str; 6] = ["bps", "Kbps", "Mbps", "Gbps", "Tbps", "Pbps"];

/// Formats a byte count using `Binary` (1024, KB), `Iec` (1024, KiB), or `Decimal` (1000, KB).
pub fn format_bytes(bytes: u64, mode: ByteUnitMode) -> String {
    let (base, units) = match mode {
        ByteUnitMode::Binary => (1024.0_f64, &BYTE_UNITS_SI),
        ByteUnitMode::Iec => (1024.0_f64, &BYTE_UNITS_IEC),
        ByteUnitMode::Decimal => (1000.0_f64, &BYTE_UNITS_SI),
    };
    format_scaled_u128(bytes as u128, base, units)
}

/// Formats a throughput in bytes/second as either byte rate (`/s`) or SI bit rate (`bps`..`Pbps`).
pub fn format_rate(
    bytes_per_sec: u64,
    byte_mode: ByteUnitMode,
    rate_mode: NetRateUnitMode,
) -> String {
    match rate_mode {
        NetRateUnitMode::BytesPerSec => format!("{}/s", format_bytes(bytes_per_sec, byte_mode)),
        NetRateUnitMode::BitsPerSec => {
            let bits = (bytes_per_sec as u128) * 8;
            format_scaled_u128(bits, 1000.0, &BIT_RATE_UNITS)
        }
    }
}

/// Formats a Celsius sensor reading in °C or °F.
pub fn format_temp(celsius: f64, fahrenheit: bool) -> String {
    if !celsius.is_finite() {
        return "--".to_string();
    }
    if fahrenheit {
        let f = celsius * 9.0 / 5.0 + 32.0;
        format!("{f:.1}°F")
    } else {
        format!("{celsius:.1}°C")
    }
}

fn format_scaled_u128(value: u128, base: f64, units: &[&str; 6]) -> String {
    if (value as f64) < base {
        return format!("{value} {}", units[0]);
    }
    let mut scaled = value as f64;
    let mut idx = 0_usize;
    while scaled >= base && idx + 1 < units.len() {
        scaled /= base;
        idx += 1;
    }
    if scaled < 10.0 {
        format!("{scaled:.2} {}", units[idx])
    } else if scaled < 100.0 {
        format!("{scaled:.1} {}", units[idx])
    } else {
        format!("{scaled:.0} {}", units[idx])
    }
}
