use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

use chrono::Utc;
use directories::BaseDirs;
use serde_json::Value;
use tempfile::NamedTempFile;
use thiserror::Error;

use crate::settings::{
    AppSettings, ExportableSettings, SettingsExportEnvelope, MAX_IMPORT_BYTES,
    SETTINGS_SCHEMA_VERSION,
};

#[derive(Debug, Error)]
pub enum SettingsError {
    #[error("I/O error while accessing settings: {0}")]
    Io(#[from] std::io::Error),
    #[error("JSON parse/serialize error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("Settings payload size ({size} bytes) exceeds 4 MiB limit ({max} bytes)")]
    PayloadTooLarge { size: usize, max: usize },
    #[error("Unsupported settings schemaVersion: {0}")]
    UnsupportedSchemaVersion(u64),
    #[error("Missing or invalid settings schemaVersion")]
    MissingSchemaVersion,
    #[error("Invalid process rule: {0}")]
    InvalidRule(String),
    #[error("Unable to resolve local application data directory")]
    NoDefaultConfigDir,
}

/// Result returned when loading settings with automatic corrupt-file recovery.
#[derive(Debug, Clone, PartialEq)]
pub struct SettingsLoadResult {
    pub settings: AppSettings,
    pub recovered_from_corrupt: bool,
    pub corrupt_backup_path: Option<PathBuf>,
}

/// Atomic file-backed persistence and portable export/import manager for `AppSettings`.
#[derive(Debug, Clone)]
pub struct SettingsStore {
    path: PathBuf,
}

impl SettingsStore {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self { path: path.into() }
    }

    /// Resolves `%LOCALAPPDATA%\HogWatch\settings.json` on Windows
    /// or `~/Library/Application Support/HogWatch/settings.json` on macOS.
    pub fn default_path() -> Result<PathBuf, SettingsError> {
        let base = BaseDirs::new().ok_or(SettingsError::NoDefaultConfigDir)?;
        Ok(base.data_local_dir().join("HogWatch").join("settings.json"))
    }

    pub fn with_default_path() -> Result<Self, SettingsError> {
        Ok(Self::new(Self::default_path()?))
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Returns the backup path (`settings.json.corrupt` when stored as `settings.json`).
    pub fn corrupt_backup_path(&self) -> PathBuf {
        let mut os = self.path.as_os_str().to_os_string();
        os.push(".corrupt");
        PathBuf::from(os)
    }

    /// Loads settings from disk, moving corrupt/oversized files to `settings.json.corrupt`.
    pub fn load(&self) -> Result<AppSettings, SettingsError> {
        Ok(self.load_with_status()?.settings)
    }

    /// Loads settings and reports whether a corrupt file was backed up and replaced by defaults.
    pub fn load_with_status(&self) -> Result<SettingsLoadResult, SettingsError> {
        if !self.path.exists() {
            return Ok(SettingsLoadResult {
                settings: AppSettings::default(),
                recovered_from_corrupt: false,
                corrupt_backup_path: None,
            });
        }

        let meta = fs::metadata(&self.path)?;
        if meta.len() > MAX_IMPORT_BYTES as u64 {
            let backup = self.backup_corrupt_file()?;
            return Ok(SettingsLoadResult {
                settings: AppSettings::default(),
                recovered_from_corrupt: true,
                corrupt_backup_path: Some(backup),
            });
        }

        let bytes = fs::read(&self.path)?;
        if bytes.len() > MAX_IMPORT_BYTES {
            let backup = self.backup_corrupt_file()?;
            return Ok(SettingsLoadResult {
                settings: AppSettings::default(),
                recovered_from_corrupt: true,
                corrupt_backup_path: Some(backup),
            });
        }

        match serde_json::from_slice::<AppSettings>(&bytes) {
            Ok(mut parsed) => {
                parsed.sanitize();
                Ok(SettingsLoadResult {
                    settings: parsed,
                    recovered_from_corrupt: false,
                    corrupt_backup_path: None,
                })
            }
            Err(_) => {
                let backup = self.backup_corrupt_file()?;
                Ok(SettingsLoadResult {
                    settings: AppSettings::default(),
                    recovered_from_corrupt: true,
                    corrupt_backup_path: Some(backup),
                })
            }
        }
    }

    /// Atomically saves sanitized settings using a sibling temporary file and replace-rename.
    pub fn save(&self, settings: &AppSettings) -> Result<(), SettingsError> {
        let mut sanitized = settings.clone();
        sanitized.sanitize();

        let parent = self
            .path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."));
        fs::create_dir_all(parent)?;

        let json = serde_json::to_vec_pretty(&sanitized)?;
        let mut tmp = NamedTempFile::new_in(parent)?;
        tmp.write_all(&json)?;
        tmp.as_file().sync_all()?;
        tmp.persist(&self.path).map_err(|e| e.error)?;
        Ok(())
    }

    /// Builds a v1 `SettingsExportEnvelope` excluding all 6 machine-local fields.
    pub fn export_envelope(&self, settings: &AppSettings) -> SettingsExportEnvelope {
        SettingsExportEnvelope {
            schema_version: SETTINGS_SCHEMA_VERSION,
            exported_at: Utc::now(),
            settings: ExportableSettings::from(settings),
        }
    }

    /// Serializes `export_envelope(settings)` to formatted JSON.
    pub fn export_json(&self, settings: &AppSettings) -> Result<String, SettingsError> {
        let envelope = self.export_envelope(settings);
        Ok(serde_json::to_string_pretty(&envelope)?)
    }

    /// Validates size (<= 4 MiB), `schemaVersion == 1`, strict envelope schema, and rule invariants,
    /// then merges into `current` while preserving all 6 machine-local fields.
    pub fn import_envelope(
        &self,
        current: &AppSettings,
        json_bytes: &[u8],
    ) -> Result<AppSettings, SettingsError> {
        if json_bytes.len() > MAX_IMPORT_BYTES {
            return Err(SettingsError::PayloadTooLarge {
                size: json_bytes.len(),
                max: MAX_IMPORT_BYTES,
            });
        }

        let raw: Value = serde_json::from_slice(json_bytes)?;
        let version = raw
            .get("schemaVersion")
            .and_then(Value::as_u64)
            .ok_or(SettingsError::MissingSchemaVersion)?;
        if version != u64::from(SETTINGS_SCHEMA_VERSION) {
            return Err(SettingsError::UnsupportedSchemaVersion(version));
        }

        let mut envelope: SettingsExportEnvelope = serde_json::from_value(raw)?;
        for rule in &envelope.settings.process_rules {
            if rule.match_value.trim().is_empty() {
                return Err(SettingsError::InvalidRule(
                    "matchValue must be non-empty".to_string(),
                ));
            }
        }
        envelope.settings.sanitize();
        Ok(current.apply_exported(&envelope.settings))
    }

    fn backup_corrupt_file(&self) -> Result<PathBuf, SettingsError> {
        let backup = self.corrupt_backup_path();
        if backup.exists() {
            let _ = fs::remove_file(&backup);
        }
        fs::rename(&self.path, &backup)?;
        Ok(backup)
    }
}
