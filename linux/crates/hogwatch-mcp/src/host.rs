//! Thread-safe desktop host state shared between the UI loop and local IPC server.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, RwLock};

use hogwatch_history::HistoryStore;
use hogwatch_model::{ServiceInfo, StartupItem, SystemSnapshot};
use serde_json::json;

use crate::protocol::{
    all_tools, err_method_not_found, JsonRpcResponse, WireEnvelope, JSONRPC_METHOD_NOT_FOUND,
};
use crate::redact::PrivacyRedactor;
use crate::tools::dispatch_tool_call;

/// Shared desktop host state exposed to the local MCP IPC bridge.
#[derive(Clone)]
pub struct McpHostState {
    pub ai_access_enabled: Arc<AtomicBool>,
    pub latest_snapshot: Arc<RwLock<Option<SystemSnapshot>>>,
    pub services_cache: Arc<RwLock<Vec<ServiceInfo>>>,
    pub startup_cache: Arc<RwLock<Vec<StartupItem>>>,
    pub history_store: Arc<RwLock<Option<HistoryStore>>>,
    pub redactor: Arc<RwLock<PrivacyRedactor>>,
}

impl std::fmt::Debug for McpHostState {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("McpHostState")
            .field("ai_access_enabled", &self.is_ai_access_enabled())
            .field(
                "has_snapshot",
                &self
                    .latest_snapshot
                    .read()
                    .map(|g| g.is_some())
                    .unwrap_or(false),
            )
            .field("has_history", &self.history_store().is_some())
            .finish()
    }
}

impl Default for McpHostState {
    fn default() -> Self {
        Self::new(false, None)
    }
}

impl McpHostState {
    /// Creates a new host state with initial AI Access toggle and optional [`HistoryStore`].
    pub fn new(ai_access_enabled: bool, history_store: Option<HistoryStore>) -> Self {
        Self {
            ai_access_enabled: Arc::new(AtomicBool::new(ai_access_enabled)),
            latest_snapshot: Arc::new(RwLock::new(None)),
            services_cache: Arc::new(RwLock::new(Vec::new())),
            startup_cache: Arc::new(RwLock::new(Vec::new())),
            history_store: Arc::new(RwLock::new(history_store)),
            redactor: Arc::new(RwLock::new(PrivacyRedactor::from_env())),
        }
    }

    /// Replaces the [`PrivacyRedactor`] in builder style (useful for tests or custom profiles).
    pub fn with_redactor(self, redactor: PrivacyRedactor) -> Self {
        self.set_redactor(redactor);
        self
    }

    /// Updates whether local MCP clients may query telemetry.
    pub fn set_ai_access_enabled(&self, enabled: bool) {
        self.ai_access_enabled.store(enabled, Ordering::SeqCst);
    }

    /// Returns whether local MCP clients are currently permitted.
    pub fn is_ai_access_enabled(&self) -> bool {
        self.ai_access_enabled.load(Ordering::SeqCst)
    }

    /// Updates the latest sampled [`SystemSnapshot`].
    pub fn update_snapshot(&self, snapshot: SystemSnapshot) {
        if let Ok(mut guard) = self.latest_snapshot.write() {
            *guard = Some(snapshot);
        }
    }

    /// Returns a cloned copy of the latest [`SystemSnapshot`], if any.
    pub fn snapshot(&self) -> Option<SystemSnapshot> {
        self.latest_snapshot
            .read()
            .ok()
            .and_then(|guard| guard.clone())
    }

    /// Replaces the cached OS service list.
    pub fn update_services(&self, services: Vec<ServiceInfo>) {
        if let Ok(mut guard) = self.services_cache.write() {
            *guard = services;
        }
    }

    /// Returns a cloned copy of cached OS services.
    pub fn services(&self) -> Vec<ServiceInfo> {
        self.services_cache
            .read()
            .map(|guard| guard.clone())
            .unwrap_or_default()
    }

    /// Replaces the cached login/startup items list.
    pub fn update_startup_items(&self, items: Vec<StartupItem>) {
        if let Ok(mut guard) = self.startup_cache.write() {
            *guard = items;
        }
    }

    /// Returns a cloned copy of cached login/startup items.
    pub fn startup_items(&self) -> Vec<StartupItem> {
        self.startup_cache
            .read()
            .map(|guard| guard.clone())
            .unwrap_or_default()
    }

    /// Updates or clears the active [`HistoryStore`].
    pub fn set_history_store(&self, store: Option<HistoryStore>) {
        if let Ok(mut guard) = self.history_store.write() {
            *guard = store;
        }
    }

    /// Returns a cloned handle to the active [`HistoryStore`], if initialized.
    pub fn history_store(&self) -> Option<HistoryStore> {
        self.history_store
            .read()
            .ok()
            .and_then(|guard| guard.clone())
    }

    /// Updates the active [`PrivacyRedactor`].
    pub fn set_redactor(&self, redactor: PrivacyRedactor) {
        if let Ok(mut guard) = self.redactor.write() {
            *guard = redactor;
        }
    }

    /// Returns a cloned copy of the active [`PrivacyRedactor`].
    pub fn redactor(&self) -> PrivacyRedactor {
        self.redactor
            .read()
            .map(|guard| guard.clone())
            .unwrap_or_default()
    }
}

/// Dispatches any [`WireEnvelope`] received over local IPC.
pub fn dispatch_envelope(state: &McpHostState, envelope: &WireEnvelope) -> JsonRpcResponse {
    match envelope.request.method.as_str() {
        "tools/call" => dispatch_tool_call(state, envelope),
        "ping" => JsonRpcResponse::ok(envelope.request.id.clone(), json!({})),
        "tools/list" => {
            JsonRpcResponse::ok(envelope.request.id.clone(), json!({ "tools": all_tools() }))
        }
        other => JsonRpcResponse::error(
            envelope.request.id.clone(),
            JSONRPC_METHOD_NOT_FOUND,
            err_method_not_found(other),
        ),
    }
}
