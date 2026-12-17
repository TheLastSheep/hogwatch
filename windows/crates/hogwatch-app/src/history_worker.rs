use std::sync::mpsc::{self, Receiver, Sender};
use std::thread::{self, JoinHandle};
use std::time::Instant;

use hogwatch_history::{
    HistoryAnomalyEvent, HistoryCatalogSummary, HistoryProcessSort, HistorySnapshotResult,
    HistoryStore, HistoryTimeseriesResult, HourlyHeatmapCell, TopHistoricalProcess,
};
use hogwatch_model::{HistoryMetricKind, HistoryRangePreset};

use crate::app_state::range_preset_seconds;

const HEATMAP_REFRESH_INTERVAL_SECS: f64 = 60.0;

#[derive(Debug, Clone)]
pub struct HistoryQueryRequest {
    pub now_ts: f64,
    pub range_preset: HistoryRangePreset,
    pub custom_hours: f64,
    pub selected_metric: HistoryMetricKind,
    pub process_sort: HistoryProcessSort,
    pub snapshot_target_ts: Option<f64>,
    pub force_heatmap: bool,
    pub egui_ctx: Option<egui::Context>,
}

#[derive(Debug)]
pub struct HistoryQueryResult {
    pub catalog: Option<HistoryCatalogSummary>,
    pub timeseries: Option<HistoryTimeseriesResult>,
    pub heatmap: Option<Vec<HourlyHeatmapCell>>,
    pub top_processes: Vec<TopHistoricalProcess>,
    pub anomalies: Vec<HistoryAnomalyEvent>,
    pub snapshot_result: Option<HistorySnapshotResult>,
    pub error: Option<String>,
}

/// Dedicated background worker for SQLite history queries so the UI thread never blocks.
pub struct HistoryQueryWorker {
    tx: Option<Sender<HistoryQueryRequest>>,
    rx: Receiver<HistoryQueryResult>,
    worker: Option<JoinHandle<()>>,
}

impl HistoryQueryWorker {
    pub fn spawn(store: HistoryStore) -> Self {
        let (req_tx, req_rx) = mpsc::channel::<HistoryQueryRequest>();
        let (res_tx, res_rx) = mpsc::channel::<HistoryQueryResult>();
        let worker = thread::Builder::new()
            .name("hogwatch-history-query".into())
            .spawn(move || worker_loop(store, req_rx, res_tx))
            .expect("failed to spawn hogwatch-history-query thread");
        Self {
            tx: Some(req_tx),
            rx: res_rx,
            worker: Some(worker),
        }
    }

    pub fn request(&self, req: HistoryQueryRequest) {
        if let Some(tx) = &self.tx {
            let _ = tx.send(req);
        }
    }

    pub fn try_recv_latest(&self) -> Option<HistoryQueryResult> {
        let mut latest = None;
        while let Ok(res) = self.rx.try_recv() {
            latest = Some(res);
        }
        latest
    }
}

impl Drop for HistoryQueryWorker {
    fn drop(&mut self) {
        drop(self.tx.take());
        if let Some(handle) = self.worker.take() {
            let _ = handle.join();
        }
    }
}

fn worker_loop(
    store: HistoryStore,
    req_rx: Receiver<HistoryQueryRequest>,
    res_tx: Sender<HistoryQueryResult>,
) {
    let mut last_heatmap_at: Option<Instant> = None;

    while let Ok(mut req) = req_rx.recv() {
        let mut any_force_heatmap = req.force_heatmap;
        // Coalesce bursty UI requests down to the newest state.
        while let Ok(newer) = req_rx.try_recv() {
            any_force_heatmap |= newer.force_heatmap;
            req = newer;
        }

        let refresh_heatmap = any_force_heatmap
            || last_heatmap_at
                .is_none_or(|t| t.elapsed().as_secs_f64() >= HEATMAP_REFRESH_INTERVAL_SECS);
        let result = execute_queries(&store, &req, refresh_heatmap);
        if refresh_heatmap && result.heatmap.is_some() {
            last_heatmap_at = Some(Instant::now());
        }

        if res_tx.send(result).is_err() {
            break;
        }
        if let Some(ctx) = &req.egui_ctx {
            ctx.request_repaint();
        }
    }
}

fn execute_queries(
    store: &HistoryStore,
    req: &HistoryQueryRequest,
    refresh_heatmap: bool,
) -> HistoryQueryResult {
    let span = range_preset_seconds(req.range_preset, req.custom_hours);
    let from_ts = (req.now_ts - span).max(0.0);
    let to_ts = req.now_ts;

    let (catalog, error) = match store.catalog(from_ts, to_ts) {
        Ok(c) => (Some(c), None),
        Err(err) => (None, Some(err.to_string())),
    };
    let timeseries = store
        .timeseries(req.selected_metric, from_ts, to_ts, 120)
        .ok();
    let heatmap = if refresh_heatmap {
        let heatmap_start = (req.now_ts - 30.0 * 86_400.0).max(0.0);
        store.hourly_heatmap(heatmap_start, to_ts).ok()
    } else {
        None
    };
    let top_processes = store
        .top_processes(from_ts, to_ts, req.process_sort, 25)
        .unwrap_or_default();
    let anomalies = store
        .anomalies(None, from_ts, to_ts, 30)
        .unwrap_or_default();
    let snapshot_result = req
        .snapshot_target_ts
        .and_then(|target_ts| store.snapshot_at(target_ts, 60.0, 20).ok());

    HistoryQueryResult {
        catalog,
        timeseries,
        heatmap,
        top_processes,
        anomalies,
        snapshot_result,
        error,
    }
}
