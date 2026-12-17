//! SQLite history MCP tool handlers (`history_*`).

use hogwatch_history::{
    HistoryAnomalyEvent, HistoryGapRow, HistoryProcessRow, HistoryProcessSort, TopHistoricalProcess,
};
use serde::Serialize;
use serde_json::{Map, Value};

use crate::host::McpHostState;
use crate::protocol::{
    JsonRpcResponse, ERR_HISTORY_UNAVAILABLE, ERR_INVALID_METRIC, ERR_INVALID_TIMESTAMP,
};
use crate::redact::PrivacyRedactor;
use crate::tools::{
    optional_clamped_f64_int, optional_clamped_usize, optional_str, parse_metric_key,
    parse_time_range, parse_timestamp_value, validate_allowed_keys,
};

const SECS_1H: f64 = 3_600.0;
const SECS_24H: f64 = 86_400.0;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AnomaliesResponse {
    count: usize,
    events: Vec<HistoryAnomalyEvent>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct TopProcessesResponse {
    count: usize,
    processes: Vec<TopHistoricalProcess>,
}

pub(crate) fn history_catalog(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(store) = state.history_store() else {
        return JsonRpcResponse::tool_error(id, ERR_HISTORY_UNAVAILABLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["from", "to"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let (from_ts, to_ts) = match parse_time_range(args, SECS_24H) {
        Ok(range) => range,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match store.catalog(from_ts, to_ts) {
        Ok(mut summary) => {
            let redactor = state.redactor();
            redact_gaps(&mut summary.gaps, &redactor);
            JsonRpcResponse::tool_success(id, &summary)
        }
        Err(err) => JsonRpcResponse::tool_error(id, format!("History query failed: {err}")),
    }
}

pub(crate) fn history_timeseries(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(store) = state.history_store() else {
        return JsonRpcResponse::tool_error(id, ERR_HISTORY_UNAVAILABLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["metric", "from", "to", "buckets"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let metric = match optional_str(args, "metric") {
        Ok(Some(raw)) => match parse_metric_key(raw) {
            Ok(m) => m,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) | Err(_) => return JsonRpcResponse::tool_error(id, ERR_INVALID_METRIC),
    };

    let (from_ts, to_ts) = match parse_time_range(args, SECS_1H) {
        Ok(range) => range,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let buckets = match optional_clamped_usize(args, "buckets", 60, 1, 500) {
        Ok(b) => b,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match store.timeseries(metric, from_ts, to_ts, buckets) {
        Ok(mut res) => {
            let redactor = state.redactor();
            redact_gaps(&mut res.gaps, &redactor);
            JsonRpcResponse::tool_success(id, &res)
        }
        Err(err) => JsonRpcResponse::tool_error(id, format!("History query failed: {err}")),
    }
}

pub(crate) fn history_anomalies(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(store) = state.history_store() else {
        return JsonRpcResponse::tool_error(id, ERR_HISTORY_UNAVAILABLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["metric", "from", "to", "limit"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let metric_opt = match optional_str(args, "metric") {
        Ok(Some(raw)) => match parse_metric_key(raw) {
            Ok(m) => Some(m),
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => None,
        Err(_) => return JsonRpcResponse::tool_error(id, ERR_INVALID_METRIC),
    };

    let (from_ts, to_ts) = match parse_time_range(args, SECS_24H) {
        Ok(range) => range,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let limit = match optional_clamped_usize(args, "limit", 20, 1, 100) {
        Ok(l) => l,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match store.anomalies(metric_opt, from_ts, to_ts, limit) {
        Ok(mut events) => {
            let redactor = state.redactor();
            for ev in &mut events {
                ev.summary = redactor.redact_text(&ev.summary);
                ev.peak_process = ev.peak_process.as_deref().map(|p| redactor.redact_text(p));
            }
            let count = events.len();
            JsonRpcResponse::tool_success(id, &AnomaliesResponse { count, events })
        }
        Err(err) => JsonRpcResponse::tool_error(id, format!("History query failed: {err}")),
    }
}

pub(crate) fn history_top_processes(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(store) = state.history_store() else {
        return JsonRpcResponse::tool_error(id, ERR_HISTORY_UNAVAILABLE);
    };
    if let Err(msg) = validate_allowed_keys(args, &["from", "to", "sortBy", "limit"]) {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let (from_ts, to_ts) = match parse_time_range(args, SECS_1H) {
        Ok(range) => range,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let sort_by = match optional_str(args, "sortBy") {
        Ok(Some(raw)) => match parse_history_sort(raw) {
            Ok(s) => s,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        Ok(None) => HistoryProcessSort::Cpu,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let limit = match optional_clamped_usize(args, "limit", 20, 1, 100) {
        Ok(l) => l,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match store.top_processes(from_ts, to_ts, sort_by, limit) {
        Ok(mut procs) => {
            let redactor = state.redactor();
            for p in &mut procs {
                p.name = redactor.redact_text(&p.name);
                p.display_name = redactor.redact_text(&p.display_name);
                p.bundle_id = p.bundle_id.as_deref().map(|b| redactor.redact_text(b));
            }
            let count = procs.len();
            JsonRpcResponse::tool_success(
                id,
                &TopProcessesResponse {
                    count,
                    processes: procs,
                },
            )
        }
        Err(err) => JsonRpcResponse::tool_error(id, format!("History query failed: {err}")),
    }
}

pub(crate) fn history_snapshot_at(
    id: Option<Value>,
    state: &McpHostState,
    args: &Map<String, Value>,
) -> JsonRpcResponse {
    let Some(store) = state.history_store() else {
        return JsonRpcResponse::tool_error(id, ERR_HISTORY_UNAVAILABLE);
    };
    if let Err(msg) =
        validate_allowed_keys(args, &["timestamp", "toleranceSeconds", "processLimit"])
    {
        return JsonRpcResponse::tool_error(id, msg);
    }

    let ts = match args.get("timestamp") {
        Some(v) => match parse_timestamp_value(v) {
            Ok(ts) => ts,
            Err(msg) => return JsonRpcResponse::tool_error(id, msg),
        },
        None => return JsonRpcResponse::tool_error(id, ERR_INVALID_TIMESTAMP),
    };

    let tolerance = match optional_clamped_f64_int(args, "toleranceSeconds", 30.0, 1.0, 3600.0) {
        Ok(t) => t,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    let proc_limit = match optional_clamped_usize(args, "processLimit", 15, 1, 100) {
        Ok(l) => l,
        Err(msg) => return JsonRpcResponse::tool_error(id, msg),
    };

    match store.snapshot_at(ts, tolerance, proc_limit) {
        Ok(mut snap) => {
            let redactor = state.redactor();
            redact_history_processes(&mut snap.processes, &redactor);
            if let Some(gap) = &mut snap.gap {
                gap.reason = redactor.redact_text(&gap.reason);
            }
            JsonRpcResponse::tool_success(id, &snap)
        }
        Err(err) => JsonRpcResponse::tool_error(id, format!("History query failed: {err}")),
    }
}

fn parse_history_sort(raw: &str) -> Result<HistoryProcessSort, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "cpu" => Ok(HistoryProcessSort::Cpu),
        "memory" => Ok(HistoryProcessSort::Memory),
        "disk" => Ok(HistoryProcessSort::Disk),
        "network" => Ok(HistoryProcessSort::Network),
        "gpu" => Ok(HistoryProcessSort::Gpu),
        other => Err(format!("Invalid `sortBy` parameter: {other}")),
    }
}

fn redact_gaps(gaps: &mut [HistoryGapRow], redactor: &PrivacyRedactor) {
    for gap in gaps {
        gap.reason = redactor.redact_text(&gap.reason);
    }
}

fn redact_history_processes(procs: &mut [HistoryProcessRow], redactor: &PrivacyRedactor) {
    for p in procs {
        p.name = redactor.redact_text(&p.name);
        p.display_name = redactor.redact_text(&p.display_name);
        p.bundle_id = p.bundle_id.as_deref().map(|b| redactor.redact_text(b));
    }
}
