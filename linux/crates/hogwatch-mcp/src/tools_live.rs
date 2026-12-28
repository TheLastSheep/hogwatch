//! Live telemetry MCP tool handlers (`system_overview`, `query_processes`, `inspect_process`).

use hogwatch_model::{ProcessCategory, ProcessInfo};
use serde::Serialize;
use serde_json::{Map, Value};

use crate::host::McpHostState;
use crate::protocol::{err_pid_not_found, JsonRpcResponse, ERR_NO_FIRST_SAMPLE};
use crate::redact_dto::{RedactedProcessInfo, RedactedSystemOverview};
use crate::tools::{optional_clamped_usize, optional_str, required_pid, validate_allowed_keys};

const DEFAULT_PROCESS_LIMIT: usize = 50;
const MAX_PROCESS_LIMIT: usize = 200;

#[derive(Clone, Copy)]
enum ProcessSortField {
    Cpu,
    Memory,
    Disk,
    Network,
    Gpu,
    Threads,
    Fds,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct QueryProcessesResponse {
    total_matched: usize,
    returned: usize,
    processes: Vec<RedactedProcessInfo>,
}

pub(crate) fn system_overview(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(snapshot) = state.snapshot() else {
        return JsonRpcResponse::tool_error(id, ERR_NO_FIRST_SAMPLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &[]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let redactor = state.redactor();
    let payload = RedactedSystemOverview::from_snapshot(&snapshot, &redactor);
    JsonRpcResponse::tool_success(id, &payload)
}

pub(crate) fn query_processes(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(snapshot) = state.snapshot() else {
        return JsonRpcResponse::tool_error(id, ERR_NO_FIRST_SAMPLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["category", "search", "sortBy", "limit"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let category_filter = match optional_str(args, "category") {
        Ok(Some(raw)) => match parse_category(raw) {
            Ok(cat) => Some(cat),
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => None,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let search = match optional_str(args, "search") {
        Ok(opt) => opt
            .map(|s| s.trim().to_ascii_lowercase())
            .filter(|s| !s.is_empty()),
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let sort_by = match optional_str(args, "sortBy") {
        Ok(Some(raw)) => match parse_sort_field(raw) {
            Ok(field) => field,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => ProcessSortField::Cpu,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let limit =
        match optional_clamped_usize(args, "limit", DEFAULT_PROCESS_LIMIT, 1, MAX_PROCESS_LIMIT) {
            Ok(n) => n,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        };

    let mut filtered: Vec<&ProcessInfo> = snapshot
        .processes
        .iter()
        .filter(|p| category_filter.is_none_or(|cat| p.category == cat))
        .filter(|p| {
            search.as_ref().is_none_or(|needle| {
                p.name.to_ascii_lowercase().contains(needle)
                    || p.display_name.to_ascii_lowercase().contains(needle)
                    || p.bundle_id
                        .as_deref()
                        .is_some_and(|b| b.to_ascii_lowercase().contains(needle))
            })
        })
        .collect();

    filtered.sort_by(|a, b| compare_processes(a, b, sort_by));

    let total_matched = filtered.len();
    let redactor = state.redactor();
    let processes: Vec<RedactedProcessInfo> = filtered
        .into_iter()
        .take(limit)
        .map(|p| RedactedProcessInfo::from_process(p, &redactor))
        .collect();

    JsonRpcResponse::tool_success(
        id,
        &QueryProcessesResponse {
            total_matched,
            returned: processes.len(),
            processes,
        },
    )
}

pub(crate) fn inspect_process(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(snapshot) = state.snapshot() else {
        return JsonRpcResponse::tool_error(id, ERR_NO_FIRST_SAMPLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["pid"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let pid = match required_pid(args) {
        Ok(pid) => pid,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let Some(proc_info) = snapshot.processes.iter().find(|p| p.pid == pid) else {
        return JsonRpcResponse::tool_error(id, err_pid_not_found(pid));
    };

    let redactor = state.redactor();
    let redacted = RedactedProcessInfo::from_process(proc_info, &redactor);
    JsonRpcResponse::tool_success(id, &redacted)
}

fn parse_category(raw: &str) -> Result<ProcessCategory, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "application" => Ok(ProcessCategory::Application),
        "background" => Ok(ProcessCategory::Background),
        "system" => Ok(ProcessCategory::System),
        other => Err(format!("Invalid `category` parameter: {other}")),
    }
}

fn parse_sort_field(raw: &str) -> Result<ProcessSortField, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "cpu" => Ok(ProcessSortField::Cpu),
        "memory" => Ok(ProcessSortField::Memory),
        "disk" => Ok(ProcessSortField::Disk),
        "network" => Ok(ProcessSortField::Network),
        "gpu" => Ok(ProcessSortField::Gpu),
        "threads" => Ok(ProcessSortField::Threads),
        "fds" => Ok(ProcessSortField::Fds),
        other => Err(format!("Invalid `sortBy` parameter: {other}")),
    }
}

fn compare_processes(
    a: &ProcessInfo,
    b: &ProcessInfo,
    sort_by: ProcessSortField,
) -> std::cmp::Ordering {
    let primary = match sort_by {
        ProcessSortField::Cpu => b.cpu_percent.total_cmp(&a.cpu_percent),
        ProcessSortField::Memory => b.memory_bytes.cmp(&a.memory_bytes),
        ProcessSortField::Disk => (b.disk_read_bps.saturating_add(b.disk_write_bps))
            .cmp(&(a.disk_read_bps.saturating_add(a.disk_write_bps))),
        ProcessSortField::Network => b.network_bps.cmp(&a.network_bps),
        ProcessSortField::Gpu => b.gpu_percent.total_cmp(&a.gpu_percent),
        ProcessSortField::Threads => b.threads.cmp(&a.threads),
        ProcessSortField::Fds => b.handle_count.cmp(&a.handle_count),
    };
    primary
        .then_with(|| b.memory_bytes.cmp(&a.memory_bytes))
        .then_with(|| a.pid.cmp(&b.pid))
}
