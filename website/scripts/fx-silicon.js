(() => {
  const canvas = document.getElementById("siliconCanvas");
  const ctx = canvas ? canvas.getContext("2d") : null;
  const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  let width = 0;
  let height = 0;
  let dpr = 1;
  let traces = [];
  let pulses = [];
  let pointer = { x: -999, y: -999 };
  let palette = { c1: "rgb(56, 189, 248)", c2: "rgb(129, 140, 248)", isLight: false };
  let colorProbe;

  function resolveStageColors() {
    if (!colorProbe) {
      colorProbe = document.createElement("span");
      colorProbe.style.display = "none";
      document.body.appendChild(colorProbe);
    }
    const readColor = (prop, fallback) => {
      colorProbe.style.color = `var(${prop})`;
      const c = getComputedStyle(colorProbe).color;
      return c && c !== "rgba(0, 0, 0, 0)" ? c : fallback;
    };
    const meta = document.querySelector('meta[name="color-scheme"]');
    const content = meta ? meta.getAttribute("content") : "light dark";
    const isLight = content === "light" || (content !== "dark" && !window.matchMedia("(prefers-color-scheme: dark)").matches);
    palette = {
      c1: readColor("--stage-c1", "#38bdf8"),
      c2: readColor("--stage-c2", "#818cf8"),
      isLight
    };
  }

  function rgba(rgbStr, a) {
    const m = rgbStr.match(/\d+/g);
    if (!m || m.length < 3) return `rgba(56,189,248,${a})`;
    return `rgba(${m[0]},${m[1]},${m[2]},${a})`;
  }

  function buildCircuitGrid() {
    const step = width < 720 ? 52 : 64;
    const cols = Math.ceil(width / step) + 1;
    const rows = Math.ceil(height / step) + 1;
    traces = [];

    for (let r = 1; r < rows; r += 2) {
      const y = r * step;
      const startX = ((r * 3) % 4) * step;
      const span = Math.max(2, cols - 2 - (r % 3));
      traces.push({ x1: startX, y1: y, x2: startX + span * step, y2: y, axis: "h" });
    }
    for (let c = 1; c < cols; c += 2) {
      const x = c * step;
      const startY = ((c * 2) % 3) * step;
      const span = Math.max(2, rows - 2 - (c % 2));
      traces.push({ x1: x, y1: startY, x2: x, y2: startY + span * step, axis: "v" });
    }

    const pulseCount = Math.min(26, Math.max(12, Math.floor(traces.length * 0.75)));
    pulses = Array.from({ length: pulseCount }, (_, i) => ({
      traceIdx: i % Math.max(1, traces.length),
      pos: (i * 0.17) % 1,
      dir: i % 2 === 0 ? 1 : -1,
      speed: 0.0022 + (i % 5) * 0.00075,
      alt: i % 3 === 0
    }));
  }

  function resizeCanvas() {
    if (!canvas || !ctx) return;
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    width = window.innerWidth;
    height = window.innerHeight;
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    buildCircuitGrid();
    drawFrame(false);
  }

  function drawFrame(advance) {
    if (!canvas || !ctx) return;
    ctx.clearRect(0, 0, width, height);
    const snap = window.HogWatchTelemetry ? window.HogWatchTelemetry.getSnapshot() : { cpu: 45, watts: 28 };
    const intensity = Math.min(1.6, Math.max(0.55, snap.cpu / 55));

    const traceAlpha = palette.isLight ? 0.095 : 0.075;
    const nodeAlpha = palette.isLight ? 0.16 : 0.14;
    ctx.lineWidth = 1;

    traces.forEach((tr) => {
      ctx.strokeStyle = rgba(tr.axis === "h" ? palette.c1 : palette.c2, traceAlpha);
      ctx.beginPath();
      ctx.moveTo(tr.x1, tr.y1);
      ctx.lineTo(tr.x2, tr.y2);
      ctx.stroke();

      const dx = (tr.x1 + tr.x2) * 0.5 - pointer.x;
      const dy = (tr.y1 + tr.y2) * 0.5 - pointer.y;
      const near = Math.hypot(dx, dy) < 220;
      ctx.fillStyle = rgba(palette.c1, near ? nodeAlpha * 1.9 : nodeAlpha);
      ctx.beginPath();
      ctx.arc(tr.x1, tr.y1, 1.8, 0, Math.PI * 2);
      ctx.arc(tr.x2, tr.y2, 1.8, 0, Math.PI * 2);
      ctx.fill();
    });

    pulses.forEach((p) => {
      const tr = traces[p.traceIdx];
      if (!tr) return;
      if (advance && !reduced) {
        p.pos += p.dir * p.speed * (0.75 + intensity * 0.85);
        if (p.pos > 1 || p.pos < 0) {
          p.dir = -p.dir;
          p.pos = Math.max(0, Math.min(1, p.pos));
        }
      }
      const x = tr.x1 + (tr.x2 - tr.x1) * p.pos;
      const y = tr.y1 + (tr.y2 - tr.y1) * p.pos;
      const tailLen = 58 * intensity;
      const col = p.alt ? palette.c2 : palette.c1;

      const grad = tr.axis === "h"
        ? ctx.createLinearGradient(x - p.dir * tailLen, y, x, y)
        : ctx.createLinearGradient(x, y - p.dir * tailLen, x, y);
      grad.addColorStop(0, rgba(col, 0));
      grad.addColorStop(1, rgba(col, palette.isLight ? 0.45 : 0.72));

      ctx.strokeStyle = grad;
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      if (tr.axis === "h") {
        ctx.moveTo(x - p.dir * tailLen, y);
        ctx.lineTo(x, y);
      } else {
        ctx.moveTo(x, y - p.dir * tailLen);
        ctx.lineTo(x, y);
      }
      ctx.stroke();

      ctx.fillStyle = rgba(col, palette.isLight ? 0.7 : 0.95);
      ctx.beginPath();
      ctx.arc(x, y, 2.1, 0, Math.PI * 2);
      ctx.fill();
    });
  }

  let rafId = 0;
  function tick() {
    rafId = 0;
    if (!document.hidden && !reduced) {
      drawFrame(true);
      rafId = requestAnimationFrame(tick);
    }
  }

  function initSiliconDieUI() {
    const host = document.getElementById("siliconDieGrid");
    if (!host) return;
    host.innerHTML = `
      <div class="die-cluster-head">
        <span data-i18n="die.pcores">性能核 · P-Core × 4</span>
        <span>FIRE-P</span>
      </div>
      <div class="die-p-grid" id="diePCores">
        ${[0, 1, 2, 3].map((i) => `
          <div class="die-core is-p" data-p-core="${i}">
            <div class="die-core-top"><span>P${i}</span><span>4.4 GHz</span></div>
            <div class="die-core-pct figures" id="diePVal${i}">76%</div>
            <div class="die-bar"><span id="diePBar${i}" style="width:76%;background:var(--stage-c1)"></span></div>
          </div>
        `).join("")}
      </div>
      <div class="die-cluster-head">
        <span data-i18n="die.ecores">能效核 · E-Core × 6</span>
        <span>ICESTORM-E</span>
      </div>
      <div class="die-e-grid" id="dieECores">
        ${[0, 1, 2, 3, 4, 5].map((i) => `
          <div class="die-core is-e" data-e-core="${i}">
            <div class="die-core-top"><span>E${i}</span></div>
            <div class="die-core-pct figures" id="dieEVal${i}">36%</div>
            <div class="die-bar"><span id="dieEBar${i}" style="width:36%;background:var(--stage-c2)"></span></div>
          </div>
        `).join("")}
      </div>
    `;
    if (window.HogWatchI18n) {
      window.HogWatchI18n.apply(window.HogWatchI18n.getLang());
    }

    const syncPresetButtons = (active) => {
      document.querySelectorAll("[data-workload-preset]").forEach((btn) => {
        btn.setAttribute("aria-pressed", String(btn.getAttribute("data-workload-preset") === active));
      });
    };

    document.querySelectorAll("[data-workload-preset]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const preset = btn.getAttribute("data-workload-preset");
        if (window.HogWatchTelemetry) window.HogWatchTelemetry.setPreset(preset);
        syncPresetButtons(preset);
      });
    });

    const updateDieMetrics = (snap) => {
      if (!snap) return;
      const set = (id, text) => { const el = document.getElementById(id); if (el) el.textContent = text; };
      set("dieWattsVal", `${snap.watts} W`);
      set("dieTempVal", `${snap.temp} °C`);
      set("dieFreqVal", `${snap.freqGHz.toFixed(2)} GHz`);
      snap.pCores.forEach((v, i) => {
        set(`diePVal${i}`, `${v}%`);
        const bar = document.getElementById(`diePBar${i}`);
        if (bar) {
          bar.style.width = `${v}%`;
          bar.style.background = v > 85 ? "var(--danger)" : "var(--stage-c1)";
        }
      });
      snap.eCores.forEach((v, i) => {
        set(`dieEVal${i}`, `${v}%`);
        const bar = document.getElementById(`dieEBar${i}`);
        if (bar) bar.style.width = `${v}%`;
      });
      syncPresetButtons(snap.preset);
    };

    window.addEventListener("hogwatch:telemetry", (e) => updateDieMetrics(e.detail));
    if (window.HogWatchTelemetry) updateDieMetrics(window.HogWatchTelemetry.getSnapshot());
  }

  window.addEventListener("DOMContentLoaded", () => {
    resolveStageColors();
    initSiliconDieUI();
    resizeCanvas();
    if (!reduced) rafId = requestAnimationFrame(tick);

    window.addEventListener("resize", resizeCanvas, { passive: true });
    window.addEventListener("pointermove", (e) => {
      pointer.x = e.clientX;
      pointer.y = e.clientY;
    }, { passive: true });
    window.addEventListener("hogwatch:schemechange", () => { resolveStageColors(); drawFrame(false); });
    window.addEventListener("hogwatch:moodchange", () => { resolveStageColors(); drawFrame(false); });
    document.addEventListener("visibilitychange", () => {
      if (!document.hidden && !reduced && !rafId) rafId = requestAnimationFrame(tick);
    });
  });
})();
