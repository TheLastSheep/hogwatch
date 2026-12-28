//! Linux XDG autostart, user systemd units, crontab startup scanner, and `/proc/<pid>` file-lock lookup.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use hogwatch_model::{FileLockHolder, StartupItem, WindowsStartupLocation};

use crate::error::WinSysError;
use crate::linux_parsers::parse_desktop_entry;

pub(crate) fn list_linux_startup_items() -> Result<Vec<StartupItem>, WinSysError> {
    let mut items = Vec::new();
    if let Some(home) = std::env::var_os("HOME").map(PathBuf::from) {
        scan_autostart_dir(
            &home.join(".config/autostart"),
            WindowsStartupLocation::StartupFolderUser,
            &mut items,
        );
        scan_user_systemd_dir(&home.join(".config/systemd/user"), &mut items);
    }
    scan_autostart_dir(
        Path::new("/etc/xdg/autostart"),
        WindowsStartupLocation::StartupFolderCommon,
        &mut items,
    );
    scan_user_crontab(&mut items);
    Ok(items)
}

fn scan_autostart_dir(dir: &Path, loc: WindowsStartupLocation, out: &mut Vec<StartupItem>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for ent in entries.flatten() {
        let path = ent.path();
        if path.extension().and_then(|e| e.to_str()) != Some("desktop") {
            continue;
        }
        let Ok(raw) = fs::read_to_string(&path) else {
            continue;
        };
        let Some(entry) = parse_desktop_entry(&raw) else {
            continue;
        };
        let bin = entry.exec.split_whitespace().next().map(str::to_string);
        let enabled = !entry.hidden && entry.gnome_enabled.unwrap_or(true);
        out.push(StartupItem {
            id: path.to_string_lossy().into_owned(),
            name: if entry.name.is_empty() {
                path.file_stem()
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_default()
            } else {
                entry.name
            },
            publisher: None,
            location: loc,
            command: entry.exec,
            executable_path: bin,
            enabled,
            impact: None,
        });
    }
}

fn scan_user_systemd_dir(dir: &Path, out: &mut Vec<StartupItem>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for ent in entries.flatten() {
        let path = ent.path();
        if path.extension().and_then(|e| e.to_str()) != Some("service") {
            continue;
        }
        let Ok(raw) = fs::read_to_string(&path) else {
            continue;
        };
        let Some(exec) = raw
            .lines()
            .find_map(|l| l.trim().strip_prefix("ExecStart="))
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
        else {
            continue;
        };
        let bin = exec.split_whitespace().next().map(str::to_string);
        out.push(StartupItem {
            id: format!("systemd-user:{}", path.display()),
            name: path
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default(),
            publisher: None,
            location: WindowsStartupLocation::ScheduledTask,
            command: exec,
            executable_path: bin,
            enabled: true,
            impact: None,
        });
    }
}

fn scan_user_crontab(out: &mut Vec<StartupItem>) {
    let Ok(res) = Command::new("crontab").arg("-l").output() else {
        return;
    };
    if !res.status.success() {
        return;
    }
    for (idx, line) in String::from_utf8_lossy(&res.stdout).lines().enumerate() {
        let t = line.trim();
        if t.is_empty() || t.starts_with('#') {
            continue;
        }
        let cmd_part = t
            .strip_prefix("@reboot")
            .map(str::trim)
            .or_else(|| t.splitn(6, char::is_whitespace).nth(5))
            .unwrap_or(t);
        let bin = cmd_part.split_whitespace().next().map(str::to_string);
        out.push(StartupItem {
            id: format!("crontab:{idx}"),
            name: format!("cron#{idx}"),
            publisher: None,
            location: WindowsStartupLocation::ScheduledTask,
            command: cmd_part.to_string(),
            executable_path: bin,
            enabled: true,
            impact: None,
        });
    }
}

pub(crate) fn toggle_linux_startup_item(id: &str, enabled: bool) -> Result<(), WinSysError> {
    let path = Path::new(id);
    if !path.is_file() {
        return Err(WinSysError::StartupItemNotFound(id.to_string()));
    }
    let raw = fs::read_to_string(path).map_err(|e| {
        if e.kind() == std::io::ErrorKind::PermissionDenied {
            WinSysError::AccessDenied(e.to_string())
        } else {
            WinSysError::Io(e)
        }
    })?;
    let mut lines: Vec<String> = raw
        .lines()
        .filter(|l| {
            let t = l.trim();
            !t.starts_with("Hidden=") && !t.starts_with("X-GNOME-Autostart-enabled=")
        })
        .map(str::to_string)
        .collect();
    lines.push(format!("Hidden={}", if enabled { "false" } else { "true" }));
    lines.push(format!(
        "X-GNOME-Autostart-enabled={}",
        if enabled { "true" } else { "false" }
    ));
    fs::write(path, format!("{}\n", lines.join("\n"))).map_err(|e| {
        if e.kind() == std::io::ErrorKind::PermissionDenied {
            WinSysError::AccessDenied(e.to_string())
        } else {
            WinSysError::Io(e)
        }
    })
}

pub(crate) fn set_hogwatch_autostart(enabled: bool) -> Result<(), WinSysError> {
    let Some(home) = std::env::var_os("HOME").map(PathBuf::from) else {
        return Err(WinSysError::Unsupported("HOME not set".into()));
    };
    let dir = home.join(".config/autostart");
    let desktop = dir.join("hogwatch.desktop");
    if !enabled {
        if desktop.exists() {
            fs::remove_file(&desktop)?;
        }
        return Ok(());
    }
    fs::create_dir_all(&dir)?;
    let exe = std::env::current_exe()
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or_else(|_| "hogwatch-app".to_string());
    let body = format!(
        "[Desktop Entry]\nType=Application\nName=HogWatch\nExec={exe} --hidden\nHidden=false\nX-GNOME-Autostart-enabled=true\n"
    );
    fs::write(&desktop, body)?;
    Ok(())
}

pub(crate) fn find_linux_file_locks(paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
    let targets: Vec<PathBuf> = paths
        .iter()
        .filter(|p| !p.trim().is_empty())
        .map(|p| fs::canonicalize(p).unwrap_or_else(|_| PathBuf::from(p)))
        .collect();
    if targets.is_empty() {
        return Ok(Vec::new());
    }
    let mut holders = Vec::new();
    let Ok(proc_entries) = fs::read_dir("/proc") else {
        return Ok(holders);
    };
    for ent in proc_entries.flatten() {
        let Ok(pid) = ent.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let pdir = ent.path();
        let proc_name = fs::read_to_string(pdir.join("comm"))
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|_| format!("pid-{pid}"));
        let matched = match_proc_fds(&pdir, &targets).or_else(|| match_proc_maps(&pdir, &targets));
        if let Some(target_path) = matched {
            holders.push(FileLockHolder {
                pid,
                process_name: proc_name.clone(),
                app_name: proc_name,
                app_type: "LinuxProcess".to_string(),
                target_path,
                restartable: false,
            });
        }
    }
    Ok(holders)
}

fn match_proc_fds(pdir: &Path, targets: &[PathBuf]) -> Option<String> {
    let fds = fs::read_dir(pdir.join("fd")).ok()?;
    for fd in fds.flatten() {
        let Ok(link) = fs::read_link(fd.path()) else {
            continue;
        };
        let canonical = fs::canonicalize(&link).unwrap_or(link);
        if let Some(matched) = targets
            .iter()
            .find(|t| canonical == **t || canonical.starts_with(t))
        {
            return Some(matched.to_string_lossy().into_owned());
        }
    }
    None
}

fn match_proc_maps(pdir: &Path, targets: &[PathBuf]) -> Option<String> {
    let raw = fs::read_to_string(pdir.join("maps")).ok()?;
    targets.iter().find_map(|t| {
        let s = t.to_string_lossy();
        raw.lines()
            .any(|l| l.contains(s.as_ref()))
            .then(|| s.into_owned())
    })
}
