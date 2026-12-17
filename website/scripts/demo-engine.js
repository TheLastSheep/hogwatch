(() => {
  const N = 42;
  const PRESETS = {
    idle: { cpu: 26, gpu: 12, mem: 54, disk: 9, net: 7, watts: 15, temp: 47, proc1: ["Safari", "9 processes", 6.2], proc2: ["HogWatch", "Monitor", 0.9] },
    xcode: { cpu: 84, gpu: 22, mem: 76, disk: 64, net: 15, watts: 39, temp: 79, proc1: ["Xcode", "14 processes", 34.6], proc2: ["Swift / clangd", "Language Server", 26.8] },
    llm: { cpu: 58, gpu: 91, mem: 88, disk: 34, net: 9, watts: 46, temp: 84, proc1: ["mlx.generate", "Metal Weights", 28.4], proc2: ["ollama", "LLM Runner", 18.2] },
    metal: { cpu: 64, gpu: 95, mem: 72, disk: 78, net: 22, watts: 44, temp: 81, proc1: ["Final Cut Pro", "ProRes Export", 29.8], proc2: ["WindowServer", "Compositor", 11.4] }
  };

  const state = {
    tab: "processes",
    style: document.documentElement.dataset.stageMood || "obsidianDeck",
    preset: "xcode",
    sortCol: "cpu",
    sortAsc: false,
    search: "",
    paused: window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches,
    tick: 0,
    watts: 31,
    temp: 64,
    pCores: [76, 68, 54, 49],
    eCores: [42, 38, 35, 31, 27, 22],
    cpuSeries: Array.from({ length: N }, (_, i) => 36 + Math.sin(i * 0.25) * 9 + Math.cos(i * 0.11) * 5),
    memSeries: Array.from({ length: N }, (_, i) => 68 + Math.sin(i * 0.08) * 2.5),
    diskSeries: Array.from({ length: N }, (_, i) => Math.max(2, 16 + Math.sin(i * 0.42) * 14 + (i % 9 === 0 ? 22 : 0))),
    netSeries: Array.from({ length: N }, (_, i) => Math.max(1, 14 + Math.cos(i * 0.35) * 11)),
    gpuSeries: Array.from({ length: N }, (_, i) => 22 + Math.sin(i * 0.31) * 12),
    procs: [
      { pid: 1842, name: "Xcode", sub: "14 processes", cpu: 28.4, memMB: 3420, diskMB: 14.2, netKB: 42 },
      { pid: 904, name: "Swift / clangd", sub: "Language Server", cpu: 14.8, memMB: 1680, diskMB: 6.4, netKB: 0 },
      { pid: 412, name: "Safari", sub: "9 processes", cpu: 6.2, memMB: 2150, diskMB: 1.1, netKB: 840 },
      { pid: 2291, name: "Docker Desktop", sub: "Virtualization", cpu: 4.9, memMB: 4120, diskMB: 4.8, netKB: 310 },
      { pid: 615, name: "HogWatch", sub: "Monitor", cpu: 1.1, memMB: 14.8, diskMB: 0.2, netKB: 0 },
      { pid: 584, name: "WindowServer", sub: "System", cpu: 3.4, memMB: 610, diskMB: 0.0, netKB: 0 },
      { pid: 3120, name: "node (vite)", sub: "Dev Server", cpu: 2.3, memMB: 488, diskMB: 0.9, netKB: 125 }
    ],
    conns: [
      { proc: "node (vite)", pid: 3120, proto: "TCP", local: "127.0.0.1:4321", remote: "0.0.0.0:*", state: "LISTEN" },
      { proc: "Docker Desktop", pid: 2291, proto: "TCP", local: "127.0.0.1:5432", remote: "0.0.0.0:*", state: "LISTEN" },
      { proc: "Safari", pid: 412, proto: "TCP", local: "192.168.1.42:58910", remote: "104.18.32.47:443", state: "ESTABLISHED" },
      { proc: "mDNSResponder", pid: 288, proto: "UDP", local: "0.0.0.0:5353", remote: "0.0.0.0:*", state: "OPEN" },
      { proc: "HogWatch", pid: 615, proto: "UNIX", local: "~/Library/.../mcp.sock", remote: "local-only", state: "LISTEN" }
    ]
  };

  function noise(t, f1, f2) {
    return Math.sin(t * f1) * 0.6 + Math.cos(t * f2 + 1.3) * 0.4;
  }

  function advanceSample(forceInstant = false) {
    state.tick += 1;
    const t = state.tick;
    const cfg = PRESETS[state.preset] || PRESETS.xcode;
    const blend = forceInstant ? 0.58 : 0.24;
    const lerpLast = (arr, target, amp, minV, maxV) => {
      const prev = arr[arr.length - 1];
      const next = prev + (target - prev) * blend + noise(t, 0.37, 0.19) * amp;
      arr.shift();
      arr.push(Math.min(maxV, Math.max(minV, next)));
    };
    lerpLast(state.cpuSeries, cfg.cpu, 7, 8, 98);
    lerpLast(state.memSeries, cfg.mem, 2, 42, 95);
    lerpLast(state.diskSeries, cfg.disk + (t % 11 === 0 ? 18 : 0), 10, 2, 96);
    lerpLast(state.netSeries, cfg.net, 8, 2, 92);
    lerpLast(state.gpuSeries, cfg.gpu, 8, 4, 98);

    state.watts = Math.round(state.watts + (cfg.watts - state.watts) * 0.3 + noise(t, 0.5, 0.2) * 2);
    state.temp = Math.round(state.temp + (cfg.temp - state.temp) * 0.25 + noise(t, 0.3, 0.14) * 1.5);
    state.pCores = state.pCores.map((v, i) => Math.round(Math.min(99, Math.max(10, v * 0.55 + (cfg.cpu * (1.06 - i * 0.08) + noise(t + i, 0.6, 0.3) * 11) * 0.45))));
    state.eCores = state.eCores.map((v, i) => Math.round(Math.min(95, Math.max(8, v * 0.6 + (cfg.cpu * (0.62 - i * 0.04) + noise(t + i * 2, 0.45, 0.22) * 9) * 0.4))));

    state.procs.forEach((p, idx) => {
      const jitter = noise(t + idx * 3, 0.4, 0.23);
      if (p.name === "HogWatch") {
        p.cpu = Math.max(0.6, +(1.0 + jitter * 0.25).toFixed(1));
      } else if (idx === 0) {
        p.name = cfg.proc1[0];
        p.sub = cfg.proc1[1];
        p.cpu = Math.max(1.2, +(p.cpu * 0.65 + (cfg.proc1[2] + jitter * 3.5) * 0.35).toFixed(1));
      } else if (idx === 1) {
        p.name = cfg.proc2[0];
        p.sub = cfg.proc2[1];
        p.cpu = Math.max(0.4, +(p.cpu * 0.65 + (cfg.proc2[2] + jitter * 2.4) * 0.35).toFixed(1));
      } else {
        p.cpu = Math.max(0.2, +(p.cpu * 0.72 + (p.cpu + jitter * 2.2) * 0.28).toFixed(1));
      }
      if (p.netKB > 0) p.netKB = Math.max(4, Math.round(p.netKB + jitter * 45));
    });
  }

  function stepTelemetry() {
    if (state.paused) return;
    advanceSample(false);
    renderAll();
  }

  function drawSpark(canvasId, series, colorVar, maxVal) {
    const canvas = document.getElementById(canvasId);
    if (!canvas) return;
    const dpr = window.devicePixelRatio || 1;
    const w = canvas.clientWidth || 120;
    const h = canvas.clientHeight || 38;
    if (canvas.width !== w * dpr || canvas.height !== h * dpr) {
      canvas.width = w * dpr;
      canvas.height = h * dpr;
    }
    const ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    const win = document.getElementById("kdDemoWindow");
    const stroke = resolveColorVar(win, colorVar);

    ctx.beginPath();
    series.forEach((v, i) => {
      const x = (i / (series.length - 1)) * w;
      const y = h - Math.min(1, Math.max(0, v / maxVal)) * (h - 4) - 2;
      if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
    });
    ctx.strokeStyle = stroke;
    ctx.lineWidth = 1.6;
    ctx.stroke();

    ctx.lineTo(w, h);
    ctx.lineTo(0, h);
    ctx.closePath();
    const grad = ctx.createLinearGradient(0, 0, 0, h);
    grad.addColorStop(0, colorWithAlpha(stroke, 0.28));
    grad.addColorStop(1, colorWithAlpha(stroke, 0.0));
    ctx.fillStyle = grad;
    ctx.fill();
  }

  let colorProbe;
  function resolveColorVar(win, colorVar) {
    if (!colorProbe) {
      colorProbe = document.createElement("span");
      colorProbe.style.display = "none";
    }
    if (win && colorProbe.parentNode !== win) {
      win.appendChild(colorProbe);
    }
    colorProbe.style.color = `var(${colorVar})`;
    const resolved = getComputedStyle(colorProbe).color;
    return resolved && resolved !== "rgba(0, 0, 0, 0)" ? resolved : "#38bdf8";
  }

  function colorWithAlpha(color, alpha) {
    if (color.startsWith("#") && color.length === 7) {
      const r = parseInt(color.slice(1, 3), 16);
      const g = parseInt(color.slice(3, 5), 16);
      const b = parseInt(color.slice(5, 7), 16);
      return `rgba(${r},${g},${b},${alpha})`;
    }
    const rgb = color.match(/^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i);
    if (rgb) {
      return `rgba(${rgb[1]},${rgb[2]},${rgb[3]},${alpha})`;
    }
    if (color.startsWith("color(")) {
      return color.replace(/\)\s*$/, ` / ${alpha})`);
    }
    return color;
  }

  function heatBg(val, warn, high) {
    if (val < warn) return "transparent";
    const t = Math.min(1, (val - warn) / (high - warn));
    return `rgba(245, 158, 11, ${(0.12 + t * 0.28).toFixed(2)})`;
  }

  function renderCards() {
    const cpu = state.cpuSeries[state.cpuSeries.length - 1];
    const memPct = state.memSeries[state.memSeries.length - 1];
    const memGB = (memPct / 100) * 32;
    const disk = state.diskSeries[state.diskSeries.length - 1];
    const net = state.netSeries[state.netSeries.length - 1];
    const gpu = state.gpuSeries[state.gpuSeries.length - 1];

    const set = (id, text) => { const el = document.getElementById(id); if (el) el.textContent = text; };
    set("statCpuVal", `${Math.round(cpu)}%`);
    set("statCpuSub", `${(2.8 + cpu * 0.016).toFixed(2)} GHz · ${Math.round(14 + cpu * 0.35)} W`);
    set("statMemVal", `${memGB.toFixed(1)} GiB`);
    set("statMemSub", `${Math.round(memPct)}% · 32.0 GiB`);
    set("statDiskVal", `${disk.toFixed(1)} MiB/s`);
    set("statDiskSub", `NVMe · ${Math.round(disk * 0.4)}% active`);
    set("statNetVal", `${net.toFixed(1)} MiB/s`);
    set("statNetSub", `Rx ${(net * 0.7).toFixed(1)} · Tx ${(net * 0.3).toFixed(1)}`);
    set("statGpuVal", `${Math.round(gpu)}%`);
    set("statGpuSub", `Apple Silicon 10C · ${Math.round(44 + gpu * 0.25)} °C`);

    drawSpark("sparkCpu", state.cpuSeries, "--dw-accent", 100);
    drawSpark("sparkMem", state.memSeries, "--dw-mem", 100);
    drawSpark("sparkDisk", state.diskSeries, "--dw-disk", 100);
    drawSpark("sparkNet", state.netSeries, "--dw-net", 100);
    drawSpark("sparkGpu", state.gpuSeries, "--dw-gpu", 100);
  }

  function renderBody() {
    const host = document.getElementById("kdDemoContent");
    if (!host) return;
    const q = state.search.trim().toLowerCase();
    const lang = window.HogWatchI18n ? window.HogWatchI18n.getLang() : "en";
    const isZh = lang === "zh-CN";

    if (state.tab === "processes") {
      const rows = state.procs
        .filter((p) => !q || p.name.toLowerCase().includes(q) || String(p.pid).includes(q))
        .slice()
        .sort((a, b) => {
          const k = state.sortCol;
          const cmp = k === "name" ? a.name.localeCompare(b.name) : (a[k] - b[k]);
          return state.sortAsc ? cmp : -cmp;
        });

      const cols = [
        ["name", isZh ? "名称" : "Name"],
        ["pid", "PID"],
        ["cpu", "CPU"],
        ["memMB", isZh ? "内存" : "Memory"],
        ["diskMB", isZh ? "磁盘" : "Disk"],
        ["netKB", isZh ? "网络" : "Net"]
      ];
      host.innerHTML = `
        <div class="kd-table-head">
          ${cols.map(([k, lbl]) => `<button type="button" data-sort="${k}" class="${state.sortCol === k ? "is-sorted" : ""}">${lbl}${state.sortCol === k ? (state.sortAsc ? " ↑" : " ↓") : ""}</button>`).join("")}
        </div>
        ${rows.map((r) => `
          <div class="kd-table-row">
            <div class="kd-proc-name"><span>${r.name}</span><span class="kd-proc-pill">${r.sub}</span></div>
            <div class="kd-num">${r.pid}</div>
            <div class="kd-num" style="background:${heatBg(r.cpu, 4, 30)}">${r.cpu.toFixed(1)}%</div>
            <div class="kd-num" style="background:${heatBg(r.memMB, 1000, 4000)}">${r.memMB >= 1024 ? (r.memMB / 1024).toFixed(2) + " GiB" : r.memMB.toFixed(0) + " MiB"}</div>
            <div class="kd-num">${r.diskMB > 0 ? r.diskMB.toFixed(1) + " MiB/s" : "0"}</div>
            <div class="kd-num">${r.netKB > 0 ? r.netKB + " KiB/s" : "0"}</div>
          </div>
        `).join("")}
      `;
    } else if (state.tab === "performance") {
      const cpu = state.cpuSeries[state.cpuSeries.length - 1];
      const cores = Array.from({ length: 10 }, (_, i) => {
        const isP = i >= 6;
        const val = Math.min(98, Math.max(8, Math.round(cpu * (isP ? 1.15 : 0.85) + Math.sin(state.tick * 0.5 + i) * 14)));
        return { id: i, isP, val };
      });
      host.innerHTML = `
        <div style="padding:12px 12px 4px;display:flex;justify-content:space-between;align-items:center">
          <strong>Apple Silicon · 10 Cores (4 P-Core + 6 E-Core)</strong>
          <span class="kd-proc-pill">${Math.round(cpu)}% · 68 °C</span>
        </div>
        <div class="kd-core-grid">
          ${cores.map((c) => `
            <div class="kd-core-tile">
              <div style="display:flex;justify-content:space-between;align-items:center;font-size:10.5px">
                <span>Core ${c.id} <span class="kd-proc-pill">${c.isP ? "P" : "E"}</span></span>
                <span class="figures">${c.val}%</span>
              </div>
              <div class="kd-core-bar"><span style="width:${c.val}%;background:${c.isP ? "var(--dw-accent)" : "var(--series-e)"}"></span></div>
            </div>
          `).join("")}
        </div>
      `;
    } else if (state.tab === "connections") {
      const list = state.conns.filter((c) => !q || c.proc.toLowerCase().includes(q) || c.local.includes(q));
      host.innerHTML = `
        <div class="kd-table-head">
          <span>${isZh ? "所属进程" : "Process"}</span><span>PID</span><span>${isZh ? "协议" : "Proto"}</span><span>${isZh ? "本地端点" : "Local"}</span><span>${isZh ? "远端" : "Remote"}</span><span>${isZh ? "状态" : "State"}</span>
        </div>
        ${list.map((c) => `
          <div class="kd-table-row">
            <div class="kd-proc-name">${c.proc}</div>
            <div class="kd-num">${c.pid}</div>
            <div class="kd-num"><span class="kd-proc-pill">${c.proto}</span></div>
            <div class="kd-num" style="text-align:start;font-size:10.5px">${c.local}</div>
            <div class="kd-num" style="text-align:start;font-size:10.5px">${c.remote}</div>
            <div class="kd-num"><span class="kd-proc-pill">${c.state}</span></div>
          </div>
        `).join("")}
      `;
    } else {
      host.innerHTML = `
        <div style="padding:14px">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px">
            <strong>${isZh ? "30 天 SQLite WAL 历史追踪" : "30-Day SQLite WAL History"}</strong>
            <span class="kd-proc-pill">${isZh ? "5 秒聚合 · 18.4 MB" : "5s Frames · 18.4 MB"}</span>
          </div>
          <canvas id="historyDemoCanvas" style="width:100%;height:148px"></canvas>
          <div style="margin-top:8px;font-size:11px;color:var(--dw-ink-3)">
            ${isZh ? "任意时刻尖峰归因：15:08 Xcode 编译峰值 94% CPU (38W)" : "Peak Spike Attribution: 15:08 Xcode Build 94% CPU (38W)"}
          </div>
        </div>
      `;
      drawSpark("historyDemoCanvas", state.cpuSeries, "--dw-accent", 100);
    }

    host.querySelectorAll("[data-sort]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const col = btn.getAttribute("data-sort");
        if (state.sortCol === col) state.sortAsc = !state.sortAsc;
        else { state.sortCol = col; state.sortAsc = col === "name"; }
        renderBody();
      });
    });
  }

  function getSnapshot() {
    const cpu = state.cpuSeries[state.cpuSeries.length - 1];
    const memPct = state.memSeries[state.memSeries.length - 1];
    const gpu = state.gpuSeries[state.gpuSeries.length - 1];
    return {
      cpu,
      gpu,
      memPct,
      disk: state.diskSeries[state.diskSeries.length - 1],
      net: state.netSeries[state.netSeries.length - 1],
      watts: state.watts,
      temp: state.temp,
      freqGHz: +(2.8 + cpu * 0.017).toFixed(2),
      pCores: state.pCores.slice(),
      eCores: state.eCores.slice(),
      preset: state.preset,
      style: state.style
    };
  }

  function renderAll() {
    renderCards();
    renderBody();
    window.dispatchEvent(new CustomEvent("hogwatch:telemetry", { detail: getSnapshot() }));
  }

  function setStyle(styleName) {
    state.style = styleName;
    const win = document.getElementById("kdDemoWindow");
    if (win) win.setAttribute("data-demo-style", styleName);
    document.documentElement.dataset.stageMood = styleName;
    document.querySelectorAll("[data-set-style]").forEach((b) => {
      b.setAttribute("aria-pressed", String(b.getAttribute("data-set-style") === styleName));
    });
    renderAll();
    window.dispatchEvent(new CustomEvent("hogwatch:moodchange", { detail: { style: styleName } }));
  }

  function setPreset(name) {
    if (!PRESETS[name]) return;
    state.preset = name;
    advanceSample(true);
    renderAll();
  }

  window.HogWatchTelemetry = {
    getSnapshot,
    setPreset,
    setStyle
  };

  window.addEventListener("DOMContentLoaded", () => {
    const win = document.getElementById("kdDemoWindow");
    const initStyle = (win && win.getAttribute("data-demo-style")) || state.style;
    state.style = initStyle;
    document.documentElement.dataset.stageMood = initStyle;
    const pauseBtn = document.getElementById("demoPauseBtn");
    const searchInput = document.getElementById("demoSearchInput");

    const syncPauseLabel = () => {
      if (!pauseBtn || !window.HogWatchI18n) return;
      pauseBtn.textContent = window.HogWatchI18n.t(state.paused ? "demo.play" : "demo.pause");
    };

    document.querySelectorAll("[data-set-style]").forEach((btn) => {
      btn.addEventListener("click", () => setStyle(btn.getAttribute("data-set-style")));
    });

    document.querySelectorAll("[data-demo-tab]").forEach((tab) => {
      tab.addEventListener("click", () => {
        state.tab = tab.getAttribute("data-demo-tab");
        document.querySelectorAll("[data-demo-tab]").forEach((t) => t.setAttribute("aria-selected", String(t === tab)));
        renderBody();
      });
    });

    if (searchInput) {
      searchInput.addEventListener("input", (e) => {
        state.search = e.target.value;
        renderBody();
      });
    }

    if (pauseBtn) {
      pauseBtn.addEventListener("click", () => {
        state.paused = !state.paused;
        syncPauseLabel();
      });
    }

    window.addEventListener("hogwatch:langchange", () => { syncPauseLabel(); renderAll(); });
    window.addEventListener("hogwatch:schemechange", () => { renderCards(); });
    syncPauseLabel();
    renderAll();
    setInterval(stepTelemetry, 1000);
  });
})();
