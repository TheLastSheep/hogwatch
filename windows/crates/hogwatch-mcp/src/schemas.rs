//! MCP `tools/list` schema definitions matching `spec/mcp-tools.json`.

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

/// Primary Windows service query tool name advertised in `tools/list`.
pub const WINDOWS_SERVICES_TOOL: &str = "windows_services";
/// macOS alias tool name accepted during `tools/call` dispatch.
pub const LAUNCHD_SERVICES_TOOL: &str = "launchd_services";

/// Tool definition returned by `tools/list` per MCP `2024-11-05`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct McpToolDefinition {
    pub name: String,
    pub description: String,
    pub input_schema: Value,
}

fn schema(properties: Value, required: &[&str]) -> Value {
    json!({
        "type": "object",
        "properties": properties,
        "required": required,
        "additionalProperties": false
    })
}

fn tool(name: &str, description: &str, input_schema: Value) -> McpToolDefinition {
    McpToolDefinition {
        name: name.to_string(),
        description: description.to_string(),
        input_schema,
    }
}

/// Returns all 10 read-only MCP tool schemas matching `spec/mcp-tools.json`,
/// advertising `windows_services` as the primary service tool on Windows.
pub fn all_tools() -> Vec<McpToolDefinition> {
    vec![
        tool(
            "system_overview",
            "Get a redacted live overview of CPU, memory, disks, networks, GPU, battery, thermal sensors, and host specs.",
            schema(json!({}), &[]),
        ),
        tool(
            "query_processes",
            "Query active processes with CPU, memory, disk, thread, and FD/handle metrics (command lines, usernames, and open files redacted; per-process network and gpu counters currently report 0 without privileged telemetry).",
            schema(
                json!({
                    "category": { "type": "string", "description": "Filter by category: application, background, or system" },
                    "search": { "type": "string", "description": "Case-insensitive substring match on process name or bundleId" },
                    "sortBy": { "type": "string", "description": "Sort field: cpu, memory, disk, network, gpu, threads, fds" },
                    "limit": { "type": "integer", "description": "Maximum processes to return (default 50, max 200)" }
                }),
                &[],
            ),
        ),
        tool(
            "inspect_process",
            "Inspect detailed redacted telemetry for a single process by PID.",
            schema(
                json!({
                    "pid": { "type": "integer", "description": "Target process ID" }
                }),
                &["pid"],
            ),
        ),
        tool(
            "history_catalog",
            "Return available persisted history metrics and coverage summary for a time range.",
            schema(
                json!({
                    "from": { "type": "string", "description": "Start timestamp (ISO8601 or Unix epoch seconds; default 24h ago)" },
                    "to": { "type": "string", "description": "End timestamp (ISO8601 or Unix epoch seconds; default now)" }
                }),
                &[],
            ),
        ),
        tool(
            "history_timeseries",
            "Query bucketed min/avg/max historical time series for a specific metric plus recording gaps.",
            schema(
                json!({
                    "metric": { "type": "string", "description": "Metric key from history_catalog (e.g. cpu, memUsedPct, diskWriteBps, netRxBps, cpuTemp)" },
                    "from": { "type": "string", "description": "Start timestamp (ISO8601 or Unix epoch seconds; default 1h ago)" },
                    "to": { "type": "string", "description": "End timestamp (ISO8601 or Unix epoch seconds; default now)" },
                    "buckets": { "type": "integer", "description": "Target number of time buckets (default 60, max 500)" }
                }),
                &["metric"],
            ),
        ),
        tool(
            "history_anomalies",
            "Detect historical CPU, memory, thermal, disk, network, or GPU spike/anomaly events.",
            schema(
                json!({
                    "metric": { "type": "string", "description": "Optional metric filter" },
                    "from": { "type": "string", "description": "Start timestamp (ISO8601 or Unix epoch seconds; default 24h ago)" },
                    "to": { "type": "string", "description": "End timestamp (ISO8601 or Unix epoch seconds; default now)" },
                    "limit": { "type": "integer", "description": "Maximum events to return (default 20)" }
                }),
                &[],
            ),
        ),
        tool(
            "history_top_processes",
            "Get top resource-consuming processes aggregated across a historical time window (note: historical per-process network and gpu fields currently report 0 without privileged telemetry).",
            schema(
                json!({
                    "from": { "type": "string", "description": "Start timestamp (ISO8601 or Unix epoch seconds; default 1h ago)" },
                    "to": { "type": "string", "description": "End timestamp (ISO8601 or Unix epoch seconds; default now)" },
                    "sortBy": { "type": "string", "description": "Sort field: cpu, memory, disk, network, gpu" },
                    "limit": { "type": "integer", "description": "Maximum processes to return (default 20)" }
                }),
                &[],
            ),
        ),
        tool(
            "history_snapshot_at",
            "Inspect the system frame and top processes closest to a specific timestamp.",
            schema(
                json!({
                    "timestamp": { "type": "string", "description": "Target timestamp (ISO8601 or Unix epoch seconds)" },
                    "toleranceSeconds": { "type": "integer", "description": "Search tolerance window in seconds (default 30)" },
                    "processLimit": { "type": "integer", "description": "Maximum processes to return (default 15)" }
                }),
                &["timestamp"],
            ),
        ),
        tool(
            WINDOWS_SERVICES_TOOL,
            "Query OS background services/agents/daemons (user paths redacted). Tool name is `launchd_services` on macOS and `windows_services` on Windows.",
            schema(
                json!({
                    "domain": { "type": "string", "description": "macOS: userAgent, globalAgent, systemAgent, systemDaemon | Windows: win32OwnProcess, win32ShareProcess, kernelDriver, fileSystemDriver, userService" },
                    "status": { "type": "string", "description": "Filter by status: running, stopped, error, disabled, unknown" },
                    "onlyRunning": { "type": "boolean", "description": "Only return currently running services" },
                    "limit": { "type": "integer", "description": "Maximum items to return (default 100)" }
                }),
                &[],
            ),
        ),
        tool(
            "login_and_startup_items",
            "Query OS login/startup items and scheduled startup tasks (user paths redacted).",
            schema(
                json!({
                    "location": { "type": "string", "description": "macOS: loginItem, userLaunchAgent, globalLaunchAgent, globalLaunchDaemon, cronJob, shellProfile | Windows: registryCurrentUserRun, registryLocalMachineRun, startupFolderUser, startupFolderCommon, scheduledTask, appxStartupTask" },
                    "onlyEnabled": { "type": "boolean", "description": "Only return enabled startup items" },
                    "limit": { "type": "integer", "description": "Maximum items to return (default 100)" }
                }),
                &[],
            ),
        ),
    ]
}
