use std::fs;
use std::path::Path;
use std::sync::Arc;

use egui::epaint::{CornerRadius, Shadow};
use egui::{
    Color32, FontData, FontDefinitions, FontFamily, Painter, Pos2, Rect, Stroke, Vec2, Visuals,
};
use hogwatch_model::{
    AppThemeMode, AppThemeStyle, RgbaColor, ThemeGeometry, ThemePalette, ThemeRegistry,
    ThemeStyleSpec,
};

const DEFAULT_CARD_BASE_RADIUS: f32 = 10.0;

const WINDOWS_FONT_CANDIDATES: &[(&str, &str, bool)] = &[
    ("msyh", r"C:\Windows\Fonts\msyh.ttc", false),
    ("segoeui", r"C:\Windows\Fonts\segoeui.ttf", false),
    ("cascadia_mono", r"C:\Windows\Fonts\CascadiaMono.ttf", true),
    ("consola", r"C:\Windows\Fonts\consola.ttf", true),
];

const MACOS_FONT_CANDIDATES: &[(&str, &str, bool)] = &[
    ("pingfang", "/System/Library/Fonts/PingFang.ttc", false),
    ("stheiti", "/System/Library/Fonts/STHeiti Medium.ttc", false),
    ("menlo", "/System/Library/Fonts/Menlo.ttc", true),
];

const LINUX_FONT_CANDIDATES: &[(&str, &str, bool)] = &[
    (
        "noto_cjk",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        false,
    ),
    (
        "wqy_zenhei",
        "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
        false,
    ),
    (
        "dejavu_sans",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        false,
    ),
    (
        "dejavu_mono",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        true,
    ),
];

/// Resolved theme tokens and `egui::Visuals` for a given `AppThemeStyle` + dark/light mode.
#[derive(Debug, Clone)]
pub struct ResolvedTheme {
    pub style: AppThemeStyle,
    pub is_dark: bool,
    pub spec: &'static ThemeStyleSpec,
    pub palette: &'static ThemePalette,
    pub visuals: Visuals,
}

impl ResolvedTheme {
    pub fn resolve(style: AppThemeStyle, mode: AppThemeMode, system_is_dark: bool) -> Self {
        let is_dark = resolve_is_dark(mode, system_is_dark);
        let registry = ThemeRegistry::embedded();
        let spec = registry.style(style);
        let palette = spec.palette(is_dark);
        let visuals = build_egui_visuals(style, is_dark);
        Self {
            style,
            is_dark,
            spec,
            palette,
            visuals,
        }
    }

    pub fn geometry(&self) -> &'static ThemeGeometry {
        &self.spec.geometry
    }

    pub fn card_radius_px(&self, base: f32) -> f32 {
        self.spec.geometry.card_radius(base)
    }

    pub fn card_corner_radius(&self, base: f32) -> CornerRadius {
        f32_to_corner_radius(self.card_radius_px(base))
    }

    pub fn badge_corner_radius(&self) -> CornerRadius {
        f32_to_corner_radius(self.spec.geometry.badge_corner_radius)
    }

    pub fn card_shadow(&self) -> Shadow {
        palette_card_shadow(self.style, self.palette)
    }

    pub fn card_frame(&self, base_radius: f32) -> egui::Frame {
        egui::Frame::NONE
            .fill(rgba_to_color32(self.palette.surface_card))
            .stroke(Stroke::new(
                self.spec.geometry.card_border_width,
                rgba_to_color32(self.palette.border),
            ))
            .corner_radius(self.card_corner_radius(base_radius))
            .shadow(self.card_shadow())
            .inner_margin(egui::Margin::same(12))
    }

    pub fn elevated_frame(&self, base_radius: f32) -> egui::Frame {
        egui::Frame::NONE
            .fill(rgba_to_color32(self.palette.elevated))
            .stroke(Stroke::new(
                self.spec.geometry.card_border_width.min(1.0),
                rgba_to_color32(self.palette.subtle_divider),
            ))
            .corner_radius(self.card_corner_radius(base_radius))
            .inner_margin(egui::Margin::same(10))
    }

    pub fn paint_window_backdrop(&self, painter: &Painter, rect: Rect) {
        paint_theme_backdrop(painter, rect, self.style, self.palette, self.is_dark);
    }

    pub fn paint_top_specular_rim(&self, painter: &Painter, rect: Rect) {
        if !self.spec.geometry.uses_top_specular_rim || rect.width() < 8.0 {
            return;
        }
        let radius = self.card_radius_px(DEFAULT_CARD_BASE_RADIUS);
        let inset = (radius * 0.45).clamp(2.0, 12.0);
        let y = rect.top() + 0.5;
        let alpha = if self.is_dark { 52 } else { 150 };
        let color = Color32::from_rgba_unmultiplied(255, 255, 255, alpha);
        painter.line_segment(
            [
                Pos2::new(rect.left() + inset, y),
                Pos2::new(rect.right() - inset, y),
            ],
            Stroke::new(1.0_f32, color),
        );
    }
}

/// Resolves whether dark mode is active given `AppThemeMode` and current OS/egui dark preference.
pub const fn resolve_is_dark(mode: AppThemeMode, system_is_dark: bool) -> bool {
    match mode {
        AppThemeMode::System => system_is_dark,
        AppThemeMode::Dark => true,
        AppThemeMode::Light => false,
    }
}

/// Detects whether the current `egui::Context` prefers dark appearance.
pub fn context_system_is_dark(ctx: &egui::Context) -> bool {
    match ctx.theme() {
        egui::Theme::Dark => true,
        egui::Theme::Light => false,
    }
}

/// Converts a `hogwatch_model::RgbaColor` into an `egui::Color32` (non-premultiplied sRGBA).
pub fn rgba_to_color32(c: RgbaColor) -> Color32 {
    let [r, g, b, a] = c.to_rgba_u8();
    Color32::from_rgba_unmultiplied(r, g, b, a)
}

/// Scales an `RgbaColor` alpha by `alpha_override` in `[0.0, 1.0]`.
pub fn with_alpha(c: RgbaColor, alpha_override: f32) -> Color32 {
    let a = (alpha_override.clamp(0.0, 1.0) * 255.0).round() as u8;
    Color32::from_rgba_unmultiplied(c.r, c.g, c.b, a)
}

/// Maps any of the 7 `AppThemeStyle`s × Dark/Light into `egui::Visuals` from `spec/theme-tokens.json`.
pub fn build_egui_visuals(style: AppThemeStyle, is_dark: bool) -> Visuals {
    let registry = ThemeRegistry::embedded();
    let spec = registry.style(style);
    let palette = spec.palette(is_dark);
    let geom = &spec.geometry;

    let mut visuals = if is_dark {
        Visuals::dark()
    } else {
        Visuals::light()
    };

    let window_bg = rgba_to_color32(palette.window_bg);
    let surface_card = rgba_to_color32(palette.surface_card);
    let elevated = rgba_to_color32(palette.elevated);
    let border = rgba_to_color32(palette.border);
    let divider = rgba_to_color32(palette.subtle_divider);
    let text_primary = rgba_to_color32(palette.text_primary);
    let text_secondary = rgba_to_color32(palette.text_secondary);
    let row_hover = rgba_to_color32(palette.row_hover);
    let row_selected = rgba_to_color32(palette.row_selected);
    let accent = rgba_to_color32(palette.cpu_cyan);

    let card_radius = f32_to_corner_radius(geom.card_radius(DEFAULT_CARD_BASE_RADIUS));
    let control_radius = f32_to_corner_radius(geom.card_radius(6.0).min(8.0));
    let border_w = geom.card_border_width;
    let shadow = palette_card_shadow(style, palette);

    visuals.dark_mode = is_dark;
    visuals.override_text_color = Some(text_primary);
    visuals.window_fill = window_bg;
    visuals.panel_fill = window_bg;
    visuals.faint_bg_color = surface_card;
    visuals.extreme_bg_color = elevated;
    visuals.code_bg_color = elevated;
    visuals.hyperlink_color = accent;
    visuals.warn_fg_color = rgba_to_color32(palette.disk_amber);
    visuals.error_fg_color = rgba_to_color32(palette.destructive_red);
    visuals.window_corner_radius = card_radius;
    visuals.menu_corner_radius = control_radius;
    visuals.window_shadow = shadow;
    visuals.popup_shadow = shadow;
    visuals.window_stroke = Stroke::new(border_w, border);
    visuals.selection.bg_fill = row_selected;
    visuals.selection.stroke = Stroke::new(1.0_f32, accent);
    visuals.striped = true;

    visuals.widgets.noninteractive.bg_fill = surface_card;
    visuals.widgets.noninteractive.weak_bg_fill = surface_card;
    visuals.widgets.noninteractive.bg_stroke = Stroke::new(border_w, divider);
    visuals.widgets.noninteractive.fg_stroke = Stroke::new(1.0_f32, text_secondary);
    visuals.widgets.noninteractive.corner_radius = control_radius;

    visuals.widgets.inactive.bg_fill = elevated;
    visuals.widgets.inactive.weak_bg_fill = surface_card;
    visuals.widgets.inactive.bg_stroke = Stroke::new(border_w, border);
    visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, text_primary);
    visuals.widgets.inactive.corner_radius = control_radius;

    visuals.widgets.hovered.bg_fill = row_hover;
    visuals.widgets.hovered.weak_bg_fill = row_hover;
    visuals.widgets.hovered.bg_stroke = Stroke::new(border_w.max(1.0), accent);
    visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, text_primary);
    visuals.widgets.hovered.corner_radius = control_radius;

    visuals.widgets.active.bg_fill = row_selected;
    visuals.widgets.active.weak_bg_fill = row_selected;
    visuals.widgets.active.bg_stroke = Stroke::new(border_w.max(1.0), accent);
    visuals.widgets.active.fg_stroke = Stroke::new(1.2_f32, text_primary);
    visuals.widgets.active.corner_radius = control_radius;

    visuals.widgets.open.bg_fill = elevated;
    visuals.widgets.open.weak_bg_fill = elevated;
    visuals.widgets.open.bg_stroke = Stroke::new(border_w, accent);
    visuals.widgets.open.fg_stroke = Stroke::new(1.0_f32, text_primary);
    visuals.widgets.open.corner_radius = control_radius;

    visuals
}

/// Paints style-specific ambient backgrounds (`AuroraGlass` 3 radial orbs, `AppleVibrancy`
/// top-leading `cpuCyan` wash, or solid `windowBg` for all others).
pub fn paint_theme_backdrop(
    painter: &Painter,
    rect: Rect,
    style: AppThemeStyle,
    palette: &ThemePalette,
    is_dark: bool,
) {
    painter.rect_filled(rect, CornerRadius::ZERO, rgba_to_color32(palette.window_bg));

    match style {
        AppThemeStyle::AuroraGlass => {
            let defaults = [
                RgbaColor::from_rgb(14, 165, 233),
                RgbaColor::from_rgb(147, 51, 234),
                RgbaColor::from_rgb(20, 184, 166),
            ];
            let colors = palette.ambient_colors.as_deref().unwrap_or(&defaults);
            let orbs = [
                (
                    0.15_f32,
                    0.14_f32,
                    if is_dark { 0.24_f32 } else { 0.16_f32 },
                    0.42_f32,
                ),
                (
                    0.85_f32,
                    0.22_f32,
                    if is_dark { 0.22_f32 } else { 0.14_f32 },
                    0.40_f32,
                ),
                (
                    0.52_f32,
                    0.92_f32,
                    if is_dark { 0.16_f32 } else { 0.11_f32 },
                    0.45_f32,
                ),
            ];
            let span = rect.width().max(rect.height()).max(200.0);
            for (idx, (nx, ny, alpha, radius_scale)) in orbs.iter().enumerate() {
                let color = colors.get(idx).copied().unwrap_or(defaults[idx % 3]);
                let center = Pos2::new(
                    rect.left() + rect.width() * nx,
                    rect.top() + rect.height() * ny,
                );
                paint_soft_orb(painter, center, span * radius_scale, color, *alpha);
            }
        }
        AppThemeStyle::AppleVibrancy => {
            let alpha = if is_dark { 0.05 } else { 0.04 };
            let center = Pos2::new(
                rect.left() + rect.width() * 0.12,
                rect.top() + rect.height() * 0.08,
            );
            let radius = rect.width().max(rect.height()).max(200.0) * 0.55;
            paint_soft_orb(painter, center, radius, palette.cpu_cyan, alpha);
        }
        AppThemeStyle::ObsidianDeck
        | AppThemeStyle::CarbonPrecision
        | AppThemeStyle::MaterialTonal
        | AppThemeStyle::SwissEditorial
        | AppThemeStyle::NeoBrutal => {}
    }
}

/// Loads available Windows and macOS system CJK + monospace fonts without panicking if missing.
pub fn configure_fonts(ctx: &egui::Context) {
    let mut defs = FontDefinitions::default();
    let loaded = load_available_system_fonts(&mut defs);
    if loaded > 0 {
        ctx.set_fonts(defs);
    }
}

/// Populates `FontDefinitions` from existing Windows/macOS system font files, returning count loaded.
pub fn load_available_system_fonts(defs: &mut FontDefinitions) -> usize {
    let mut loaded = 0_usize;
    for &(name, path, is_mono) in WINDOWS_FONT_CANDIDATES
        .iter()
        .chain(MACOS_FONT_CANDIDATES.iter())
        .chain(LINUX_FONT_CANDIDATES.iter())
    {
        let p = Path::new(path);
        if !p.is_file() {
            continue;
        }
        if let Ok(bytes) = fs::read(p) {
            if bytes.is_empty() {
                continue;
            }
            defs.font_data
                .insert(name.to_string(), Arc::new(FontData::from_owned(bytes)));
            let family = if is_mono {
                FontFamily::Monospace
            } else {
                FontFamily::Proportional
            };
            defs.families
                .entry(family)
                .or_default()
                .push(name.to_string());
            if !is_mono {
                defs.families
                    .entry(FontFamily::Monospace)
                    .or_default()
                    .push(name.to_string());
            }
            loaded += 1;
        }
    }
    loaded
}

fn palette_card_shadow(style: AppThemeStyle, palette: &ThemePalette) -> Shadow {
    match style {
        AppThemeStyle::SwissEditorial | AppThemeStyle::MaterialTonal => Shadow::NONE,
        AppThemeStyle::NeoBrutal => Shadow {
            offset: [3, 3],
            blur: 0,
            spread: 0,
            color: rgba_to_color32(palette.card_shadow.color),
        },
        _ => {
            let s = &palette.card_shadow;
            if s.color.a <= 0.001 && s.radius <= 0.0 {
                Shadow::NONE
            } else {
                Shadow {
                    offset: [
                        s.x.round().clamp(-127.0, 127.0) as i8,
                        s.y.round().clamp(-127.0, 127.0) as i8,
                    ],
                    blur: s.radius.round().clamp(0.0, 255.0) as u8,
                    spread: 0,
                    color: rgba_to_color32(s.color),
                }
            }
        }
    }
}

fn paint_soft_orb(painter: &Painter, center: Pos2, radius: f32, color: RgbaColor, peak_alpha: f32) {
    const RINGS: usize = 6;
    for step in (1..=RINGS).rev() {
        let t = step as f32 / RINGS as f32;
        let r = radius * t;
        let ring_alpha = peak_alpha * (1.0 - t * 0.72) / (RINGS as f32 * 0.48);
        painter.circle_filled(center, r, with_alpha(color, ring_alpha));
    }
}

fn f32_to_corner_radius(r: f32) -> CornerRadius {
    let clamped = if r.is_finite() {
        r.round().clamp(0.0, 255.0) as u8
    } else {
        0
    };
    CornerRadius::same(clamped)
}

pub fn stroke_from_vec(start: Pos2, delta: Vec2, stroke: Stroke, painter: &Painter) {
    painter.line_segment([start, start + delta], stroke);
}
