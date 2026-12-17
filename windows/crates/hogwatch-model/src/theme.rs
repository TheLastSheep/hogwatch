use std::fmt;
use std::sync::OnceLock;

use serde::de::{self, Visitor};
use serde::{Deserialize, Deserializer, Serialize};
use thiserror::Error;

use crate::settings::AppThemeStyle;

const EMBEDDED_THEME_TOKENS_JSON: &str = include_str!("../../../../spec/theme-tokens.json");

#[derive(Debug, Error)]
pub enum ThemeError {
    #[error("Failed to parse theme-tokens.json: {0}")]
    Json(#[from] serde_json::Error),
    #[error("Invalid color literal: {0}")]
    InvalidColor(String),
}

/// Parsed sRGB color with normalized alpha in `[0.0, 1.0]`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RgbaColor {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: f32,
}

impl RgbaColor {
    pub const TRANSPARENT: Self = Self {
        r: 0,
        g: 0,
        b: 0,
        a: 0.0,
    };

    pub const fn from_rgb(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b, a: 1.0 }
    }

    pub const fn from_rgba(r: u8, g: u8, b: u8, a: f32) -> Self {
        Self { r, g, b, a }
    }

    /// Parses `#RRGGBB`, `#RRGGBBAA`, `rgb(r, g, b)`, or `rgba(r, g, b, a)`.
    pub fn parse(input: &str) -> Result<Self, ThemeError> {
        let s = input.trim();
        if let Some(hex) = s.strip_prefix('#') {
            return parse_hex(hex, input);
        }
        if let Some(inner) = s.strip_prefix("rgba(").and_then(|v| v.strip_suffix(')')) {
            return parse_rgba_fn(inner, input);
        }
        if let Some(inner) = s.strip_prefix("rgb(").and_then(|v| v.strip_suffix(')')) {
            return parse_rgb_fn(inner, input);
        }
        Err(ThemeError::InvalidColor(input.to_string()))
    }

    pub fn to_rgba_u8(self) -> [u8; 4] {
        let alpha = (self.a.clamp(0.0, 1.0) * 255.0).round() as u8;
        [self.r, self.g, self.b, alpha]
    }

    pub fn to_normalized_rgba(self) -> [f32; 4] {
        [
            f32::from(self.r) / 255.0,
            f32::from(self.g) / 255.0,
            f32::from(self.b) / 255.0,
            self.a.clamp(0.0, 1.0),
        ]
    }
}

impl<'de> Deserialize<'de> for RgbaColor {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct ColorVisitor;
        impl<'de> Visitor<'de> for ColorVisitor {
            type Value = RgbaColor;

            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a #RRGGBB hex string or rgba(r, g, b, a) string")
            }

            fn visit_str<E: de::Error>(self, value: &str) -> Result<RgbaColor, E> {
                RgbaColor::parse(value).map_err(de::Error::custom)
            }
        }
        deserializer.deserialize_str(ColorVisitor)
    }
}

/// Computes the exact piecewise process-table heatmap cell tint from `spec/theme-tokens.json`.
pub fn heat_color(intensity: f64, is_dark: bool) -> RgbaColor {
    let i = if intensity.is_finite() {
        intensity.clamp(0.0, 1.0)
    } else {
        0.0
    };
    if i < 0.015 {
        return RgbaColor::TRANSPARENT;
    }
    if i < 0.22 {
        let alpha = if is_dark {
            0.08 + i * 0.22
        } else {
            0.09 + i * 0.22
        };
        return RgbaColor::from_rgba(245, 158, 11, alpha as f32);
    }
    if i < 0.55 {
        let alpha = if is_dark {
            0.14 + (i - 0.22) * 0.30
        } else {
            0.16 + (i - 0.22) * 0.30
        };
        return RgbaColor::from_rgba(245, 158, 11, alpha as f32);
    }
    let alpha = if is_dark {
        0.24 + (i - 0.55) * 0.30
    } else {
        0.26 + (i - 0.55) * 0.28
    };
    RgbaColor::from_rgba(234, 88, 12, alpha as f32)
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TypographyRole {
    pub size_pt: f32,
    pub weight: String,
    pub tabular_digits: bool,
    pub monospace: bool,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TypographyRoles {
    pub hero_value: TypographyRole,
    pub card_title: TypographyRole,
    pub metric_label: TypographyRole,
    pub table_cell: TypographyRole,
    pub badge: TypographyRole,
    pub mono_code: TypographyRole,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TypographySpec {
    pub windows_font_stack: Vec<String>,
    pub macos_font_stack: Vec<String>,
    pub roles: TypographyRoles,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CardShadow {
    pub color: RgbaColor,
    pub radius: f32,
    pub x: f32,
    pub y: f32,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeGeometry {
    pub surface_material: String,
    pub card_radius_rule: String,
    pub badge_corner_radius: f32,
    pub card_border_width: f32,
    pub uses_top_specular_rim: bool,
    pub chrome_transparent_backdrop: bool,
    pub windows_backdrop_hint: String,
}

impl ThemeGeometry {
    /// Evaluates `cardRadiusRule` (`"base"`, `"0"`, `"max(base, N)"`, `"min(base, N)"`).
    pub fn card_radius(&self, base: f32) -> f32 {
        let b = if base.is_finite() { base.max(0.0) } else { 0.0 };
        let rule = self.card_radius_rule.trim();
        if rule == "base" {
            return b;
        }
        if let Ok(fixed) = rule.parse::<f32>() {
            return fixed.max(0.0);
        }
        if let Some(inner) = rule.strip_prefix("max(").and_then(|v| v.strip_suffix(')')) {
            if let Some(bound) = parse_rule_bound(inner) {
                return b.max(bound);
            }
        }
        if let Some(inner) = rule.strip_prefix("min(").and_then(|v| v.strip_suffix(')')) {
            if let Some(bound) = parse_rule_bound(inner) {
                return b.min(bound).max(0.0);
            }
        }
        b
    }
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemePalette {
    pub window_bg: RgbaColor,
    pub surface_card: RgbaColor,
    pub elevated: RgbaColor,
    pub border: RgbaColor,
    pub subtle_divider: RgbaColor,
    pub text_primary: RgbaColor,
    pub text_secondary: RgbaColor,
    pub text_muted: RgbaColor,
    pub row_hover: RgbaColor,
    pub row_selected: RgbaColor,
    pub group_header_app: RgbaColor,
    pub group_header_background: RgbaColor,
    pub cpu_cyan: RgbaColor,
    pub e_core_periwinkle: RgbaColor,
    pub lp_e_core_green: RgbaColor,
    pub memory_purple: RgbaColor,
    pub disk_amber: RgbaColor,
    pub network_emerald: RgbaColor,
    pub gpu_rose: RgbaColor,
    pub battery_lime: RgbaColor,
    pub destructive_red: RgbaColor,
    pub card_shadow: CardShadow,
    #[serde(default)]
    pub ambient_colors: Option<Vec<RgbaColor>>,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeStyleSpec {
    pub display_name: String,
    pub geometry: ThemeGeometry,
    pub dark: ThemePalette,
    pub light: ThemePalette,
}

impl ThemeStyleSpec {
    pub fn palette(&self, is_dark: bool) -> &ThemePalette {
        if is_dark {
            &self.dark
        } else {
            &self.light
        }
    }
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeStylesMap {
    pub apple_vibrancy: ThemeStyleSpec,
    pub obsidian_deck: ThemeStyleSpec,
    pub aurora_glass: ThemeStyleSpec,
    pub carbon_precision: ThemeStyleSpec,
    pub material_tonal: ThemeStyleSpec,
    pub swiss_editorial: ThemeStyleSpec,
    pub neo_brutal: ThemeStyleSpec,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeRegistry {
    pub schema_version: u32,
    pub default_style: AppThemeStyle,
    pub color_format: String,
    pub typography: TypographySpec,
    pub styles: ThemeStylesMap,
}

impl ThemeRegistry {
    /// Returns the statically embedded and parsed `spec/theme-tokens.json` registry.
    pub fn embedded() -> &'static Self {
        static CACHE: OnceLock<ThemeRegistry> = OnceLock::new();
        CACHE.get_or_init(|| {
            Self::parse_json(EMBEDDED_THEME_TOKENS_JSON)
                .expect("embedded spec/theme-tokens.json must be valid")
        })
    }

    pub fn parse_json(json: &str) -> Result<Self, ThemeError> {
        Ok(serde_json::from_str(json)?)
    }

    pub fn style(&self, style: AppThemeStyle) -> &ThemeStyleSpec {
        match style {
            AppThemeStyle::AppleVibrancy => &self.styles.apple_vibrancy,
            AppThemeStyle::ObsidianDeck => &self.styles.obsidian_deck,
            AppThemeStyle::AuroraGlass => &self.styles.aurora_glass,
            AppThemeStyle::CarbonPrecision => &self.styles.carbon_precision,
            AppThemeStyle::MaterialTonal => &self.styles.material_tonal,
            AppThemeStyle::SwissEditorial => &self.styles.swiss_editorial,
            AppThemeStyle::NeoBrutal => &self.styles.neo_brutal,
        }
    }

    pub fn palette(&self, style: AppThemeStyle, is_dark: bool) -> &ThemePalette {
        self.style(style).palette(is_dark)
    }
}

fn parse_rule_bound(inner: &str) -> Option<f32> {
    let mut parts = inner.split(',').map(str::trim);
    match (parts.next(), parts.next(), parts.next()) {
        (Some("base"), Some(num), None) => num.parse::<f32>().ok(),
        (Some(num), Some("base"), None) => num.parse::<f32>().ok(),
        _ => None,
    }
}

fn parse_hex(hex: &str, raw: &str) -> Result<RgbaColor, ThemeError> {
    if hex.len() != 6 && hex.len() != 8 {
        return Err(ThemeError::InvalidColor(raw.to_string()));
    }
    let r = u8::from_str_radix(&hex[0..2], 16)
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let g = u8::from_str_radix(&hex[2..4], 16)
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let b = u8::from_str_radix(&hex[4..6], 16)
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let a = if hex.len() == 8 {
        let alpha_u8 = u8::from_str_radix(&hex[6..8], 16)
            .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
        f32::from(alpha_u8) / 255.0
    } else {
        1.0
    };
    Ok(RgbaColor::from_rgba(r, g, b, a))
}

fn parse_rgb_fn(inner: &str, raw: &str) -> Result<RgbaColor, ThemeError> {
    let parts: Vec<&str> = inner.split(',').map(str::trim).collect();
    if parts.len() != 3 {
        return Err(ThemeError::InvalidColor(raw.to_string()));
    }
    let r = parts[0]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let g = parts[1]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let b = parts[2]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    Ok(RgbaColor::from_rgb(r, g, b))
}

fn parse_rgba_fn(inner: &str, raw: &str) -> Result<RgbaColor, ThemeError> {
    let parts: Vec<&str> = inner.split(',').map(str::trim).collect();
    if parts.len() != 4 {
        return Err(ThemeError::InvalidColor(raw.to_string()));
    }
    let r = parts[0]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let g = parts[1]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let b = parts[2]
        .parse::<u8>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    let a = parts[3]
        .parse::<f32>()
        .map_err(|_| ThemeError::InvalidColor(raw.to_string()))?;
    if !a.is_finite() {
        return Err(ThemeError::InvalidColor(raw.to_string()));
    }
    Ok(RgbaColor::from_rgba(r, g, b, a.clamp(0.0, 1.0)))
}

// Re-export Serialize cleanly if consumers inspect parsed color fields; RgbaColor implements Serialize manually.
impl Serialize for RgbaColor {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        if (self.a - 1.0).abs() < f32::EPSILON {
            serializer.serialize_str(&format!("#{:02X}{:02X}{:02X}", self.r, self.g, self.b))
        } else {
            serializer.serialize_str(&format!(
                "rgba({}, {}, {}, {:.3})",
                self.r,
                self.g,
                self.b,
                self.a.clamp(0.0, 1.0)
            ))
        }
    }
}
