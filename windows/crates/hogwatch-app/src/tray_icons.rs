use std::f64::consts::TAU;

use hogwatch_model::TrayStyle;

pub const TRAY_ICON_SIZE: u32 = 32;
pub const TRAY_RGBA_BYTES: usize = (TRAY_ICON_SIZE as usize) * (TRAY_ICON_SIZE as usize) * 4;
pub const RUNNING_CAT_FRAME_COUNT: usize = 4;

/// Live metrics rendered into dynamic system tray icons.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct TrayMetrics {
    pub cpu_percent: f32,
    pub memory_percent: f32,
    pub cpu_history: Vec<f32>,
    pub mem_history: Vec<f32>,
}

/// Monotonic animation step cadence (Hz) for `TrayStyle::RunningCat` vs CPU load.
///
/// Always strictly increasing across `0.0..=100.0` (`2.0 Hz` at 0% -> `16.0 Hz` at 100%).
pub fn running_cat_step_hz(cpu_percent: f64) -> f64 {
    let clamped = if cpu_percent.is_finite() {
        cpu_percent.clamp(0.0, 100.0)
    } else {
        0.0
    };
    2.0 + (clamped / 100.0) * 14.0
}

/// Advances the `RunningCat` animation phase by `dt_seconds` using `running_cat_step_hz`.
pub fn advance_running_cat_phase(phase: f64, cpu_percent: f64, dt_seconds: f64) -> f64 {
    let base = if phase.is_finite() { phase } else { 0.0 };
    let dt = if dt_seconds.is_finite() {
        dt_seconds.max(0.0)
    } else {
        0.0
    };
    (base + running_cat_step_hz(cpu_percent) * dt).rem_euclid(RUNNING_CAT_FRAME_COUNT as f64)
}

/// Converts a continuous animation phase into a `0..RUNNING_CAT_FRAME_COUNT` frame index.
pub fn running_cat_frame_index(phase: f64) -> usize {
    if !phase.is_finite() {
        return 0;
    }
    (phase.rem_euclid(RUNNING_CAT_FRAME_COUNT as f64).floor() as usize) % RUNNING_CAT_FRAME_COUNT
}

/// Generates a 32x32 RGBA (`4096` byte) bitmap for any of the 5 `TrayStyle`s without OS handles.
pub fn render_tray_rgba(
    style: TrayStyle,
    metrics: &TrayMetrics,
    phase: f64,
    is_dark: bool,
) -> Vec<u8> {
    let mut canvas = Canvas32::new();
    match style {
        TrayStyle::AppIcon => draw_app_icon(&mut canvas, is_dark),
        TrayStyle::SparkColumns => draw_spark_columns(&mut canvas, metrics, is_dark),
        TrayStyle::RingGauge => draw_ring_gauge(&mut canvas, metrics, is_dark),
        TrayStyle::PercentNumber => draw_percent_number(&mut canvas, metrics, is_dark),
        TrayStyle::RunningCat => draw_running_cat(&mut canvas, metrics, phase, is_dark),
    }
    canvas.buf
}

struct Canvas32 {
    buf: Vec<u8>,
}

impl Canvas32 {
    fn new() -> Self {
        Self {
            buf: vec![0_u8; TRAY_RGBA_BYTES],
        }
    }

    fn blend_px(&mut self, x: i32, y: i32, color: [u8; 4]) {
        if !(0..32).contains(&x) || !(0..32).contains(&y) || color[3] == 0 {
            return;
        }
        let idx = ((y as usize) * 32 + (x as usize)) * 4;
        let src_a = f32::from(color[3]) / 255.0;
        let dst_a = f32::from(self.buf[idx + 3]) / 255.0;
        let out_a = src_a + dst_a * (1.0 - src_a);
        if out_a <= 0.0001 {
            return;
        }
        for (c, &src_u8) in color.iter().enumerate().take(3) {
            let src_c = f32::from(src_u8) * src_a;
            let dst_c = f32::from(self.buf[idx + c]) * dst_a * (1.0 - src_a);
            self.buf[idx + c] = ((src_c + dst_c) / out_a).round().clamp(0.0, 255.0) as u8;
        }
        self.buf[idx + 3] = (out_a * 255.0).round().clamp(0.0, 255.0) as u8;
    }

    fn fill_rect(&mut self, x0: i32, y0: i32, w: i32, h: i32, color: [u8; 4]) {
        for y in y0..(y0 + h) {
            for x in x0..(x0 + w) {
                self.blend_px(x, y, color);
            }
        }
    }

    fn fill_rounded_box(&mut self, x0: i32, y0: i32, x1: i32, y1: i32, r: i32, color: [u8; 4]) {
        for y in y0..=y1 {
            for x in x0..=x1 {
                let dx = if x < x0 + r {
                    x0 + r - x
                } else if x > x1 - r {
                    x - (x1 - r)
                } else {
                    0
                };
                let dy = if y < y0 + r {
                    y0 + r - y
                } else if y > y1 - r {
                    y - (y1 - r)
                } else {
                    0
                };
                if dx * dx + dy * dy <= r * r {
                    self.blend_px(x, y, color);
                }
            }
        }
    }
}

/// Clean-room geometric cyber-hog emblem honoring `TRADEMARKS.md`.
fn draw_app_icon(canvas: &mut Canvas32, is_dark: bool) {
    let shell = if is_dark {
        [30, 36, 48, 255]
    } else {
        [24, 30, 44, 255]
    };
    let rim = [90, 200, 250, 255];
    let snout = [191, 90, 242, 255];
    let visor = [56, 232, 255, 255];
    let ear = [72, 84, 108, 255];

    // Outer hexagonal/rounded geometric crest
    canvas.fill_rounded_box(3, 4, 28, 28, 6, shell);
    // Left and right angular cyber-ears
    for row in 0..5 {
        canvas.fill_rect(5 + row / 2, 2 + row, 5 - row / 2, 1, ear);
        canvas.fill_rect(22, 2 + row, 5 - row / 2, 1, ear);
    }
    // Top rim accent
    canvas.fill_rect(9, 4, 14, 2, rim);
    // Glowing cyan visor slit
    canvas.fill_rect(7, 11, 18, 4, visor);
    canvas.fill_rect(14, 11, 4, 4, shell);
    // Geometric faceted snout
    canvas.fill_rounded_box(9, 17, 22, 25, 3, snout);
    // Twin snout indicator ports
    canvas.fill_rect(12, 20, 2, 3, shell);
    canvas.fill_rect(18, 20, 2, 3, shell);
}

fn draw_spark_columns(canvas: &mut Canvas32, metrics: &TrayMetrics, is_dark: bool) {
    let bg = if is_dark {
        [22, 26, 36, 235]
    } else {
        [238, 242, 248, 240]
    };
    let border = if is_dark {
        [70, 82, 102, 220]
    } else {
        [150, 165, 185, 220]
    };
    let cpu_col = load_color(metrics.cpu_percent, is_dark);
    let mem_col = if is_dark {
        [191, 90, 242, 235]
    } else {
        [147, 51, 234, 235]
    };

    canvas.fill_rounded_box(1, 1, 30, 30, 4, bg);
    // Thin top/bottom frame lines
    canvas.fill_rect(2, 1, 28, 1, border);
    canvas.fill_rect(2, 30, 28, 1, border);

    let samples = recent_8(&metrics.cpu_history, metrics.cpu_percent);
    for (idx, pct) in samples.into_iter().enumerate() {
        let x = 3 + (idx as i32) * 3;
        let h = ((pct.clamp(0.0, 100.0) / 100.0) * 19.0).round() as i32;
        let h = h.max(2);
        canvas.fill_rect(x, 23 - h, 2, h, cpu_col);
    }

    // Bottom memory bar spanning across all 8 columns
    let mem_w = ((metrics.memory_percent.clamp(0.0, 100.0) / 100.0) * 26.0).round() as i32;
    canvas.fill_rect(3, 25, 26, 3, [90, 96, 114, 90]);
    canvas.fill_rect(3, 25, mem_w.max(2), 3, mem_col);
}

fn draw_ring_gauge(canvas: &mut Canvas32, metrics: &TrayMetrics, is_dark: bool) {
    let track = if is_dark {
        [58, 66, 84, 180]
    } else {
        [195, 204, 218, 200]
    };
    let cpu_col = load_color(metrics.cpu_percent, is_dark);
    let mem_col = if is_dark {
        [191, 90, 242, 255]
    } else {
        [124, 58, 237, 255]
    };
    let cpu_frac = f64::from(metrics.cpu_percent.clamp(0.0, 100.0)) / 100.0;
    let mem_frac = f64::from(metrics.memory_percent.clamp(0.0, 100.0)) / 100.0;

    let cx = 15.5_f64;
    let cy = 15.5_f64;

    for y in 0..32 {
        for x in 0..32 {
            let dx = f64::from(x) - cx;
            let dy = f64::from(y) - cy;
            let dist = (dx * dx + dy * dy).sqrt();
            // Clockwise angle starting at 12 o'clock (0..1)
            let angle = (dx.atan2(-dy)).rem_euclid(TAU) / TAU;

            if (10.0..=14.2).contains(&dist) {
                let col = if angle <= cpu_frac { cpu_col } else { track };
                canvas.blend_px(x, y, col);
            } else if (4.8..=8.0).contains(&dist) {
                let col = if angle <= mem_frac { mem_col } else { track };
                canvas.blend_px(x, y, col);
            }
        }
    }
}

fn draw_percent_number(canvas: &mut Canvas32, metrics: &TrayMetrics, is_dark: bool) {
    let pct = metrics.cpu_percent.clamp(0.0, 100.0).round() as u32;
    let bg = if is_dark {
        [22, 26, 36, 240]
    } else {
        [245, 247, 252, 245]
    };
    let fg = if is_dark {
        [248, 250, 252, 255]
    } else {
        [15, 23, 42, 255]
    };
    let accent = load_color(metrics.cpu_percent, is_dark);

    canvas.fill_rounded_box(1, 3, 30, 28, 5, bg);
    canvas.fill_rect(
        4,
        25,
        ((pct as f32 / 100.0) * 24.0).round() as i32,
        2,
        accent,
    );

    let text = if pct >= 100 {
        "100".to_string()
    } else {
        format!("{pct}%")
    };
    let char_w = 5_i32;
    let spacing = 1_i32;
    let total_w = (text.len() as i32) * char_w + ((text.len() as i32 - 1).max(0)) * spacing;
    let mut cursor_x = (32 - total_w) / 2;
    let top_y = 9;

    for ch in text.chars() {
        draw_glyph_5x7(canvas, cursor_x, top_y, ch, fg);
        cursor_x += char_w + spacing;
    }
}

fn draw_running_cat(canvas: &mut Canvas32, metrics: &TrayMetrics, phase: f64, is_dark: bool) {
    let idx = running_cat_frame_index(phase);
    let cat_col = if is_dark {
        [244, 248, 255, 255]
    } else {
        [20, 24, 34, 255]
    };
    let accent = load_color(metrics.cpu_percent, is_dark);

    // Subtle ground track & speed lines scaling with CPU
    canvas.fill_rect(2, 27, 28, 2, [accent[0], accent[1], accent[2], 140]);
    if metrics.cpu_percent > 35.0 {
        canvas.fill_rect(1, 10 + (idx as i32 % 2) * 2, 4, 1, accent);
        canvas.fill_rect(2, 16, 3, 1, accent);
    }
    if metrics.cpu_percent > 70.0 {
        canvas.fill_rect(1, 13, 6, 1, accent);
    }

    let sprite = CAT_FRAMES[idx];
    for (sy, row) in sprite.iter().enumerate() {
        for (sx, byte) in row.as_bytes().iter().enumerate() {
            if *byte == b'#' {
                let px = 4 + (sx as i32) * 2;
                let py = 4 + (sy as i32) * 2;
                canvas.fill_rect(px, py, 2, 2, cat_col);
            }
        }
    }
}

fn recent_8(history: &[f32], fallback: f32) -> [f32; 8] {
    let mut out = [fallback; 8];
    if history.is_empty() {
        return out;
    }
    let len = history.len();
    for (slot, dst) in out.iter_mut().enumerate() {
        let pos = len.saturating_sub(8) + slot;
        if pos < history.len() {
            *dst = history[pos];
        }
    }
    out
}

fn load_color(pct: f32, is_dark: bool) -> [u8; 4] {
    if pct >= 85.0 {
        if is_dark {
            [255, 69, 58, 255]
        } else {
            [220, 38, 38, 255]
        }
    } else if pct >= 60.0 {
        if is_dark {
            [245, 158, 11, 255]
        } else {
            [217, 119, 6, 255]
        }
    } else if is_dark {
        [56, 232, 255, 255]
    } else {
        [2, 132, 199, 255]
    }
}

fn draw_glyph_5x7(canvas: &mut Canvas32, x0: i32, y0: i32, ch: char, color: [u8; 4]) {
    let rows: [u8; 7] = match ch {
        '0' => [
            0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110,
        ],
        '1' => [
            0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110,
        ],
        '2' => [
            0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111,
        ],
        '3' => [
            0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110,
        ],
        '4' => [
            0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010,
        ],
        '5' => [
            0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110,
        ],
        '6' => [
            0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110,
        ],
        '7' => [
            0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000,
        ],
        '8' => [
            0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110,
        ],
        '9' => [
            0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110,
        ],
        '%' => [
            0b11001, 0b11010, 0b00010, 0b00100, 0b01000, 0b01011, 0b10011,
        ],
        _ => [0; 7],
    };
    for (dy, bits) in rows.iter().enumerate() {
        for dx in 0..5 {
            if (bits >> (4 - dx)) & 1 == 1 {
                canvas.blend_px(x0 + dx, y0 + dy as i32, color);
            }
        }
    }
}

const CAT_FRAMES: [[&str; 12]; 4] = [
    [
        "........#.#.",
        "........###.",
        "........###.",
        "...######...",
        "..########..",
        ".########...",
        ".##.....##..",
        "#.........#.",
        "#..........#",
        "............",
        "............",
        "............",
    ],
    [
        "............",
        ".......#.#..",
        ".......###..",
        "..######....",
        ".########...",
        "########....",
        "..##..##....",
        "...#...#....",
        "....#...#...",
        "............",
        "............",
        "............",
    ],
    [
        ".......#.#..",
        ".......###..",
        "...#######..",
        "..########..",
        ".########...",
        "###.....##..",
        "..........#.",
        ".........#..",
        "............",
        "............",
        "............",
        "............",
    ],
    [
        "........#.#.",
        "........###.",
        "..#######...",
        ".########...",
        "########....",
        ".##...##....",
        ".#.....#....",
        "#.......#...",
        "............",
        "............",
        "............",
        "............",
    ],
];
