//! MCP `tools/call` router, parameter validators, and service/startup query handlers.

use chrono::{DateTime, NaiveDate, NaiveDateTime, Utc};
use hogwatch_model::{
    HistoryMetricKind, ServiceStatus, WindowsServiceDomain, WindowsStartupLocation,
};
use serde::Serialize;
use serde_json::{Map, Value};

use crate::host::McpHostState;
use crate::protocol::{
    err_method_not_found, err_unknown_tool, JsonRpcResponse, WireEnvelope, ERR_AI_ACCESS_OFF,
    ERR_INVALID_METRIC, ERR_INVALID_PID, ERR_INVALID_TIMESTAMP, ERR_MISSING_TOOL_NAME,
    JSONRPC_INVALID_PARAMS, JSONRPC_METHOD_NOT_FOUND,
};
use crate::redact_dto::{RedactedServiceInfo, RedactedStartupItem};
use crate::schemas::{LAUNCHD_SERVICES_TOOL, WINDOWS_SERVICES_TOOL};
use crate::tools_history;
use crate::tools_live;

const DEFAULT_SERVICES_LIMIT: usize = 100;
const MAX_SERVICES_LIMIT: usize = 500;
const DEFAULT_STARTUP_LIMIT: usize = 100;
const MAX_STARTUP_LIMIT: usize = 500;

/// Dispatches an MCP `tools/call` envelope against [`McpHostState`].
pub fn dispatch_tool_call(state: &McpHostState, envelope: &WireEnvelope) -> JsonRpcResponse {
    let req = &envelope.request;
    let id = req.id.clone();

    if req.method != "tools/call" {
        return JsonRpcResponse::error(
            id,
            JSONRPC_METHOD_NOT_FOUND,
            err_method_not_found(&req.method),
        );
    }

    let Some(tool_name) = extract_tool_name(req.params.as_ref()) else {
        return JsonRpcResponse::error(id, JSONRPC_INVALID_PARAMS, ERR_MISSING_TOOL_NAME);
    };

    // Always gate on AI Access BEFORE executing any tool or leaking tool existence/state.
    if !state.is_ai_access_enabled() {
        return JsonRpcResponse::tool_error(id, ERR_AI_ACCESS_OFF);
    }

    let args = match extract_arguments(req.params.as_ref()) {
        Ok(map) => map,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match tool_name {
        "system_overview" => tools_live::system_overview(id, state, &args),
        "query_processes" => tools_live::query_processes(id, state, &args),
        "inspect_process" => tools_live::inspect_process(id, state, &args),
        "history_catalog" => tools_history::history_catalog(id, state, &args),
        "history_timeseries" => tools_history::history_timeseries(id, state, &args),
        "history_anomalies" => tools_history::history_anomalies(id, state, &args),
        "history_top_processes" => tools_history::history_top_processes(id, state, &args),
        "history_snapshot_at" => tools_history::history_snapshot_at(id, state, &args),
        WINDOWS_SERVICES_TOOL | LAUNCHD_SERVICES_TOOL => handle_services(id, state, &args),
        "login_and_startup_items" => handle_startup_items(id, state, &args),
        other => JsonRpcResponse::tool_error(id, err_unknown_tool(other)),
    }
}

fn extract_tool_name(params: Option<&Value>) -> Option<&str> {
    params
        .and_then(Value::as_object)
        .and_then(|obj| obj.get("name"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|name| !name.is_empty())
}

fn extract_arguments(params: Option<&Value>) -> Result<Map<String, Value>, String> {
    let Some(obj) = params.and_then(Value::as_object) else {
        return Ok(Map::new());
    };
    match obj.get("arguments") {
        None | Some(Value::Null) => Ok(Map::new()),
        Some(Value::Object(map)) => Ok(map.clone()),
        Some(_) => Err("Parameter `arguments` must be a JSON object.".to_string()),
    }
}

pub(crate) fn validate_allowed_keys(
    args: &Map<String, Value>,
    allowed: &[&str],
) -> Result<(), String> {
    for key in args.keys() {
        if !allowed.contains(&key.as_str()) {
            return Err(format!("Unexpected parameter `{key}`."));
        }
    }
    Ok(())
}

pub(crate) fn optional_str<'a>(
    args: &'a Map<String, Value>,
    key: &str,
) -> Result<Option<&'a str>, String> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) => Ok(Some(s.as_str())),
        Some(_) => Err(format!("Parameter `{key}` must be a string.")),
    }
}

pub(crate) fn optional_bool(args: &Map<String, Value>, key: &str) -> Result<Option<bool>, String> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Bool(b)) => Ok(Some(*b)),
        Some(_) => Err(format!("Parameter `{key}` must be a boolean.")),
    }
}

pub(crate) fn optional_clamped_usize(
    args: &Map<String, Value>,
    key: &str,
    default: usize,
    min: usize,
    max: usize,
) -> Result<usize, String> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(default),
        Some(v) => {
            let raw = v
                .as_i64()
                .ok_or_else(|| format!("Parameter `{key}` must be an integer."))?;
            let bounded = raw.clamp(min as i64, max as i64) as usize;
            Ok(bounded)
        }
    }
}

pub(crate) fn optional_clamped_f64_int(
    args: &Map<String, Value>,
    key: &str,
    default: f64,
    min: f64,
    max: f64,
) -> Result<f64, String> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(default),
        Some(v) => {
            let raw = v
                .as_i64()
                .ok_or_else(|| format!("Parameter `{key}` must be an integer."))?;
            Ok((raw as f64).clamp(min, max))
        }
    }
}

pub(crate) fn required_pid(args: &Map<String, Value>) -> Result<u32, String> {
    let Some(val) = args.get("pid") else {
        return Err(ERR_INVALID_PID.to_string());
    };
    let Some(raw) = val.as_i64() else {
        return Err(ERR_INVALID_PID.to_string());
    };
    if raw < 0 || raw > i64::from(u32::MAX) {
        return Err(ERR_INVALID_PID.to_string());
    }
    Ok(raw as u32)
}

pub(crate) fn parse_metric_key(raw: &str) -> Result<HistoryMetricKind, String> {
    HistoryMetricKind::from_key(raw.trim()).ok_or_else(|| ERR_INVALID_METRIC.to_string())
}

pub(crate) fn parse_timestamp_value(val: &Value) -> Result<f64, String> {
    if let Some(num) = val.as_f64() {
        if num.is_finite() && num >= 0.0 {
            return Ok(num);
        }
        return Err(ERR_INVALID_TIMESTAMP.to_string());
    }
    let Some(raw) = val.as_str().map(str::trim).filter(|s| !s.is_empty()) else {
        return Err(ERR_INVALID_TIMESTAMP.to_string());
    };

    if let Ok(epoch) = raw.parse::<f64>() {
        if epoch.is_finite() && epoch >= 0.0 {
            return Ok(epoch);
        }
        return Err(ERR_INVALID_TIMESTAMP.to_string());
    }

    if let Ok(dt) = DateTime::parse_from_rfc3339(raw) {
        return Ok(dt.timestamp_millis() as f64 / 1000.0);
    }

    for fmt in [
        "%Y-%m-%dT%H:%M:%S%.f",
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%d %H:%M:%S%.f",
        "%Y-%m-%d %H:%M:%S",
    ] {
        if let Ok(ndt) = NaiveDateTime::parse_from_str(raw, fmt) {
            return Ok(ndt.and_utc().timestamp_millis() as f64 / 1000.0);
        }
    }

    if let Ok(nd) = NaiveDate::parse_from_str(raw, "%Y-%m-%d") {
        if let Some(ndt) = nd.and_hms_opt(0, 0, 0) {
            return Ok(ndt.and_utc().timestamp_millis() as f64 / 1000.0);
        }
    }

    Err(ERR_INVALID_TIMESTAMP.to_string())
}

pub(crate) fn parse_time_range(
    args: &Map<String, Value>,
    default_window_secs: f64,
) -> Result<(f64, f64), String> {
    let now_ts = Utc::now().timestamp_millis() as f64 / 1000.0;
    let to_ts = match args.get("to") {
        None | Some(Value::Null) => now_ts,
        Some(v) => parse_timestamp_value(v)?,
    };
    let from_ts = match args.get("from") {
        None | Some(Value::Null) => (to_ts - default_window_secs).max(0.0),
        Some(v) => parse_timestamp_value(v)?,
    };
    if from_ts > to_ts {
        return Err(ERR_INVALID_TIMESTAMP.to_string());
    }
    Ok((from_ts, to_ts))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ServicesResponse {
    total_matched: usize,
    returned: usize,
    services: Vec<RedactedServiceInfo>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct StartupItemsResponse {
    total_matched: usize,
    returned: usize,
    items: Vec<RedactedStartupItem>,
}

enum DomainFilter {
    Windows(WindowsServiceDomain),
    MacOsOnly,
}

enum StartupLocationFilter {
    Windows(WindowsStartupLocation),
    MacOsOnly,
}

fn handle_services(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    if let Err(msg) = validate_allowed_keys(args, &["domain", "status", "onlyRunning", "limit"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let domain_filter = match optional_str(args, "domain") {
        Ok(Some(raw)) => match parse_service_domain(raw) {
            Ok(d) => Some(d),
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => None,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let status_filter = match optional_str(args, "status") {
        Ok(Some(raw)) => match parse_service_status(raw) {
            Ok(s) => Some(s),
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => None,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let only_running = match optional_bool(args, "onlyRunning") {
        Ok(v) => v.unwrap_or(false),
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let limit = match optional_clamped_usize(
        args,
        "limit",
        DEFAULT_SERVICES_LIMIT,
        1,
        MAX_SERVICES_LIMIT,
    ) {
        Ok(n) => n,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let redactor = state.redactor();
    let services = state.services();
    let matched: Vec<RedactedServiceInfo> = services
        .iter()
        .filter(|svc| match &domain_filter {
            Some(DomainFilter::Windows(d)) => svc.domain == *d,
            Some(DomainFilter::MacOsOnly) => false,
            None => true,
        })
        .filter(|svc| status_filter.is_none_or(|st| svc.status == st))
        .filter(|svc| !only_running || svc.status == ServiceStatus::Running)
        .map(|svc| RedactedServiceInfo::from_service(svc, &redactor))
        .collect();

    let total_matched = matched.len();
    let limited: Vec<RedactedServiceInfo> = matched.into_iter().take(limit).collect();
    JsonRpcResponse::tool_success(
        id,
        &ServicesResponse {
            total_matched,
            returned: limited.len(),
            services: limited,
        },
    )
}

fn handle_startup_items(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    if let Err(msg) = validate_allowed_keys(args, &["location", "onlyEnabled", "limit"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let loc_filter = match optional_str(args, "location") {
        Ok(Some(raw)) => match parse_startup_location(raw) {
            Ok(loc) => Some(loc),
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => None,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let only_enabled = match optional_bool(args, "onlyEnabled") {
        Ok(v) => v.unwrap_or(false),
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let limit =
        match optional_clamped_usize(args, "limit", DEFAULT_STARTUP_LIMIT, 1, MAX_STARTUP_LIMIT) {
            Ok(n) => n,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        };

    let redactor = state.redactor();
    let items = state.startup_items();
    let matched: Vec<RedactedStartupItem> = items
        .iter()
        .filter(|item| match &loc_filter {
            Some(StartupLocationFilter::Windows(loc)) => item.location == *loc,
            Some(StartupLocationFilter::MacOsOnly) => false,
            None => true,
        })
        .filter(|item| !only_enabled || item.enabled)
        .map(|item| RedactedStartupItem::from_item(item, &redactor))
        .collect();

    let total_matched = matched.len();
    let limited: Vec<RedactedStartupItem> = matched.into_iter().take(limit).collect();
    JsonRpcResponse::tool_success(
        id,
        &StartupItemsResponse {
            total_matched,
            returned: limited.len(),
            items: limited,
        },
    )
}

fn parse_service_domain(raw: &str) -> Result<DomainFilter, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "win32ownprocess" => Ok(DomainFilter::Windows(WindowsServiceDomain::Win32OwnProcess)),
        "win32shareprocess" => Ok(DomainFilter::Windows(
            WindowsServiceDomain::Win32ShareProcess,
        )),
        "kerneldriver" => Ok(DomainFilter::Windows(WindowsServiceDomain::KernelDriver)),
        "filesystemdriver" => Ok(DomainFilter::Windows(
            WindowsServiceDomain::FileSystemDriver,
        )),
        "userservice" => Ok(DomainFilter::Windows(WindowsServiceDomain::UserService)),
        "useragent" | "globalagent" | "systemagent" | "systemdaemon" => Ok(DomainFilter::MacOsOnly),
        other => Err(format!("Invalid `domain` parameter: {other}")),
    }
}

fn parse_service_status(raw: &str) -> Result<ServiceStatus, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "running" => Ok(ServiceStatus::Running),
        "stopped" => Ok(ServiceStatus::Stopped),
        "error" => Ok(ServiceStatus::Error),
        "disabled" => Ok(ServiceStatus::Disabled),
        "unknown" => Ok(ServiceStatus::Unknown),
        other => Err(format!("Invalid `status` parameter: {other}")),
    }
}

fn parse_startup_location(raw: &str) -> Result<StartupLocationFilter, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "registrycurrentuserrun" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::RegistryCurrentUserRun,
        )),
        "registrylocalmachinerun" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::RegistryLocalMachineRun,
        )),
        "startupfolderuser" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::StartupFolderUser,
        )),
        "startupfoldercommon" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::StartupFolderCommon,
        )),
        "scheduledtask" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::ScheduledTask,
        )),
        "appxstartuptask" => Ok(StartupLocationFilter::Windows(
            WindowsStartupLocation::AppxStartupTask,
        )),
        "loginitem" | "userlaunchagent" | "globallaunchagent" | "globallaunchdaemon"
        | "cronjob" | "shellprofile" => Ok(StartupLocationFilter::MacOsOnly),
        other => Err(format!("Invalid `location` parameter: {other}")),
    }
}
