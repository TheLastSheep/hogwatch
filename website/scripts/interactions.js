(() => {
  const galleryItems = [
    { id: "obsidian", src: "assets/screens/processes-dark.png", zh: "曜石控制台 · 深空高对比度精密进程视图", en: "Obsidian Deck · High-contrast slate telemetry & heatmaps" },
    { id: "apple", src: "assets/screens/theme-apple-vibrancy-dark.png", zh: "Apple 原生通透 · macOS 毛玻璃穿透材质", en: "Apple HIG Vibrancy · Translucent macOS vibrancy material" },
    { id: "aurora", src: "assets/screens/theme-aurora-glass-dark.png", zh: "极光玻璃态 · 多层径向光晕与高光磨砂卡片", en: "Aurora Glassmorphism · Radial aura glow & frosted glass cards" },
    { id: "carbon", src: "assets/screens/theme-carbon-dark.png", zh: "碳素工业网格 · 2pt 硬朗工程切角与蓝绿仪表色", en: "Carbon Precision · 2pt engineering grid & neutral hierarchy" },
    { id: "material", src: "assets/screens/theme-material-light.png", zh: "质感莫兰迪 · 16pt 有机圆角与无阴影色阶分层", en: "Material You Tonal · 16pt organic curves & tonal surfaces" },
    { id: "swiss", src: "assets/screens/theme-swiss-light.png", zh: "瑞士极简网格 · 0pt 直角、零阴影与信号朱红", en: "Swiss Editorial · 0pt sharp rules, zero shadow & vermilion" },
    { id: "neobrutal", src: "assets/screens/theme-neobrutal-light.png", zh: "新粗野主义 · 2px 粗描边与硬偏移块状阴影", en: "Neo-Brutalism · 2px solid ink borders & hard offset shadows" },
    { id: "gallery", src: "assets/screens/theme-settings-gallery-dark.png", zh: "设置画廊 · 7 套设计体系实时微缩预览", en: "Settings Gallery · Live miniature previews of all 7 styles" }
  ];

  const fileLocks = new Map([
    ["Q4-Design.fig", [
      { proc: "Figma", pid: 61842, path: "~/Documents/Q4-Design.fig (lock)" },
      { proc: "Finder", pid: 58587, path: "QuickLookThumbnailing" }
    ]],
    ["Release-Build.dmg", [
      { proc: "diskimagesiod", pid: 14092, path: "/Volumes/HogWatch" },
      { proc: "hdiutil", pid: 14105, path: "Release-Build.dmg (rw)" }
    ]],
    ["docker-data.img", [
      { proc: "com.docker.virtualization", pid: 2291, path: "~/Library/.../Docker.raw" }
    ]]
  ]);

  const mcpSamples = [
    {
      tool: "tools/call -> history_anomalies + history_snapshot_at",
      zhAnswer: "15:04–15:11 触发高功耗热峰（CPU 94%，封装功耗 44W，核心温度 86°C）。\n主要负载：swift-frontend (PID 48120, 71% CPU), clang (24% CPU)。\n* 隐私已脱敏：命令行、用户名与 IP 均已剥离。",
      enAnswer: "15:04–15:11 thermal spike detected (CPU 94%, 44W package, 86°C die).\nTop processes: swift-frontend (PID 48120, 71% CPU), clang (24% CPU).\n* Redacted: cmdlines, usernames, and IPs omitted."
    },
    {
      tool: "tools/call -> query_processes(sortBy: \"memory\", limit: 5)",
      zhAnswer: "当前统一内存占用 27.4 / 32.0 GiB (86% · 警告压力)：\n1. Docker Desktop — 4.12 GiB\n2. Xcode — 3.42 GiB\n3. Safari — 2.15 GiB\n建议：可对 Xcode 后台索引或 Docker 启用能效核调度。",
      enAnswer: "Unified Memory: 27.4 / 32.0 GiB (86% · Warning Pressure):\n1. Docker Desktop — 4.12 GiB\n2. Xcode — 3.42 GiB\n3. Safari — 2.15 GiB\nTip: Enable Efficiency Mode rules for background indexers."
    },
    {
      tool: "tools/call -> login_and_startup_items + launchd_services(onlyRunning: true)",
      zhAnswer: "已发现 39 个启动项，其中 1 项目标文件缺失（已失效）：\n- com.vendor.legacy.updater (~Library/LaunchAgents) [targetExists: false]\n建议从「启动页」移至废纸篓释放后台轮询开销。",
      enAnswer: "Found 39 startup entries, 1 broken target detected:\n- com.vendor.legacy.updater (~/Library/LaunchAgents) [targetExists: false]\nYou can safely trash this stale plist from the Startup tab."
    }
  ];

  const SUN_SVG = `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M4.93 19.07l1.41-1.41m11.32-11.32 1.41-1.41"/></svg>`;
  const MOON_SVG = `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>`;

  function setupColorSchemeToggle() {
    const meta = document.querySelector('meta[name="color-scheme"]');
    const btn = document.getElementById("themeToggleBtn");
    const resolveEffective = () => {
      const c = meta.getAttribute("content");
      if (c === "dark" || c === "light") return c;
      return window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
    };
    const syncIcon = () => {
      if (btn) {
        const eff = resolveEffective();
        btn.innerHTML = eff === "dark" ? SUN_SVG : MOON_SVG;
        btn.setAttribute("aria-label", eff === "dark" ? "Switch to light mode" : "Switch to dark mode");
      }
      window.dispatchEvent(new CustomEvent("hogwatch:schemechange"));
    };
    if (btn && meta) {
      btn.addEventListener("click", () => {
        const target = resolveEffective() === "dark" ? "light" : "dark";
        const system = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
        if (target === system) {
          localStorage.removeItem("color-scheme");
          meta.setAttribute("content", "light dark");
        } else {
          localStorage.setItem("color-scheme", target);
          meta.setAttribute("content", target);
        }
        syncIcon();
      });
    }
    window.addEventListener("storage", (e) => {
      if (e.key === "color-scheme" && meta) {
        meta.setAttribute("content", e.newValue || "light dark");
        syncIcon();
      }
    });
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", syncIcon);
    syncIcon();
  }

  function setupGallery() {
    const img = document.getElementById("galleryImg");
    const cap = document.getElementById("galleryCaption");
    const stage = img ? img.closest(".gallery-stage") : null;
    let activeId = "obsidian";

    const update = (id) => {
      activeId = id;
      const item = galleryItems.find((g) => g.id === id) || galleryItems[0];
      const lang = window.HogWatchI18n ? window.HogWatchI18n.getLang() : "zh-CN";
      if (img) img.src = item.src;
      if (cap) cap.textContent = lang === "zh-CN" ? item.zh : item.en;
      if (stage) stage.dataset.galleryMood = id;
      document.querySelectorAll("[data-gallery-id]").forEach((t) => {
        t.setAttribute("aria-selected", String(t.getAttribute("data-gallery-id") === id));
      });
    };

    document.querySelectorAll("[data-gallery-id]").forEach((btn) => {
      btn.addEventListener("click", () => update(btn.getAttribute("data-gallery-id")));
    });
    window.addEventListener("hogwatch:langchange", () => update(activeId));
    update(activeId);
  }

  function setupFileLockSimulator() {
    const list = document.getElementById("lockerResults");
    const dropZone = document.getElementById("dropSimZone");
    let currentFile = "Q4-Design.fig";

    const render = (file) => {
      currentFile = file;
      document.querySelectorAll("[data-sample-file]").forEach((b) => {
        b.classList.toggle("is-active", b.getAttribute("data-sample-file") === file);
      });
      if (!list) return;
      const items = fileLocks.get(file) || [];
      const lang = window.HogWatchI18n ? window.HogWatchI18n.getLang() : "zh-CN";
      const relText = window.HogWatchI18n.t("locker.release", lang);
      const doneText = window.HogWatchI18n.t("locker.released", lang);

      list.replaceChildren();
      items.forEach((item) => {
        const row = document.createElement("div");
        row.className = "locker-row";

        const info = document.createElement("div");
        const procStrong = document.createElement("strong");
        procStrong.textContent = item.proc;
        const pidCode = document.createElement("code");
        pidCode.textContent = `PID ${item.pid}`;
        const pathDiv = document.createElement("div");
        pathDiv.style.fontSize = "11px";
        pathDiv.style.color = "var(--ink-3)";
        pathDiv.textContent = item.path;
        info.append(procStrong, document.createTextNode(" "), pidCode, pathDiv);

        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = "btn is-small locker-kill";
        btn.textContent = relText;
        btn.addEventListener("click", () => {
          btn.textContent = doneText;
          btn.disabled = true;
          btn.style.opacity = "0.55";
        });

        row.append(info, btn);
        list.appendChild(row);
      });
    };

    document.querySelectorAll("[data-sample-file]").forEach((btn) => {
      btn.addEventListener("click", () => render(btn.getAttribute("data-sample-file")));
    });

    if (dropZone) {
      dropZone.addEventListener("dragover", (e) => { e.preventDefault(); dropZone.classList.add("is-over"); });
      dropZone.addEventListener("dragleave", () => dropZone.classList.remove("is-over"));
      dropZone.addEventListener("drop", (e) => {
        e.preventDefault();
        dropZone.classList.remove("is-over");
        const f = e.dataTransfer?.files?.[0]?.name || "Release-Build.dmg";
        if (!fileLocks.has(f)) {
          fileLocks.set(f, [{ proc: "Spotlight / mds", pid: 402, path: `~/Desktop/${f}` }]);
        }
        render(f);
      });
    }

    window.addEventListener("hogwatch:langchange", () => render(currentFile));
    render(currentFile);
  }

  function setupMcpSimulator() {
    const toolEl = document.getElementById("mcpToolOut");
    const ansEl = document.getElementById("mcpAnswerOut");
    let activeIdx = 0;

    const render = (idx) => {
      activeIdx = idx;
      const sample = mcpSamples[idx];
      const lang = window.HogWatchI18n ? window.HogWatchI18n.getLang() : "zh-CN";
      if (toolEl) toolEl.textContent = sample.tool;
      if (ansEl) ansEl.textContent = lang === "zh-CN" ? sample.zhAnswer : sample.enAnswer;
      document.querySelectorAll("[data-mcp-prompt]").forEach((b, i) => {
        b.classList.toggle("is-active", i === idx);
      });
    };

    document.querySelectorAll("[data-mcp-prompt]").forEach((btn) => {
      btn.addEventListener("click", () => render(Number(btn.getAttribute("data-mcp-prompt"))));
    });
    window.addEventListener("hogwatch:langchange", () => render(activeIdx));
    render(0);
  }

  function setupCopyButtons() {
    document.querySelectorAll("[data-copy-target]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        const target = document.getElementById(btn.getAttribute("data-copy-target"));
        if (!target) return;
        const original = btn.textContent;
        try {
          await navigator.clipboard.writeText(target.textContent.trim());
          btn.textContent = window.HogWatchI18n ? window.HogWatchI18n.t("mcp.copied") : "Copied";
          setTimeout(() => { btn.textContent = original; }, 1600);
        } catch {
          btn.textContent = original;
        }
      });
    });
  }

  function setupSpotlightAndTilt() {
    const finePointer = window.matchMedia && window.matchMedia("(hover: hover) and (pointer: fine)").matches;
    const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!finePointer) return;

    document.querySelectorAll("[data-spotlight]").forEach((card) => {
      card.addEventListener("pointermove", (e) => {
        const rect = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${(e.clientX - rect.left).toFixed(1)}px`);
        card.style.setProperty("--my", `${(e.clientY - rect.top).toFixed(1)}px`);
      }, { passive: true });
    });

    if (reduced) return;
    document.querySelectorAll("[data-tilt]").forEach((stage) => {
      let rafId = 0;
      let targetX = 0;
      let targetY = 0;
      stage.addEventListener("pointermove", (e) => {
        const rect = stage.getBoundingClientRect();
        const nx = (e.clientX - rect.left) / rect.width - 0.5;
        const ny = (e.clientY - rect.top) / rect.height - 0.5;
        targetY = +(nx * 4.8).toFixed(2);
        targetX = +(-ny * 3.6).toFixed(2);
        stage.style.setProperty("--glare-x", `${((nx + 0.5) * 100).toFixed(1)}%`);
        stage.style.setProperty("--glare-y", `${((ny + 0.5) * 100).toFixed(1)}%`);
        if (!rafId) {
          rafId = requestAnimationFrame(() => {
            rafId = 0;
            stage.style.setProperty("--rx", `${targetX}deg`);
            stage.style.setProperty("--ry", `${targetY}deg`);
          });
        }
      }, { passive: true });
      stage.addEventListener("pointerleave", () => {
        stage.style.setProperty("--rx", "0deg");
        stage.style.setProperty("--ry", "0deg");
      });
    });
  }

  function setupPlatformSwitches() {
    const mcpCode = document.getElementById("mcpConfigCode");
    const mcpTemplates = {
      mac: JSON.stringify({
        mcpServers: {
          hogwatch: {
            command: "/Applications/HogWatch.app/Contents/MacOS/HogWatch",
            args: ["--mcp"]
          }
        }
      }, null, 2),
      win: JSON.stringify({
        mcpServers: {
          hogwatch: {
            command: "C:\\Program Files\\HogWatch\\hogwatch-app.exe",
            args: ["--mcp"]
          }
        }
      }, null, 2),
      linux: JSON.stringify({
        mcpServers: {
          hogwatch: {
            command: "/usr/local/bin/hogwatch-app",
            args: ["--mcp"]
          }
        }
      }, null, 2)
    };
    document.querySelectorAll("[data-mcp-os]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const raw = btn.getAttribute("data-mcp-os");
        const os = raw === "win" || raw === "linux" ? raw : "mac";
        if (mcpCode) mcpCode.textContent = mcpTemplates[os];
        document.querySelectorAll("[data-mcp-os]").forEach((b) => {
          const active = b.getAttribute("data-mcp-os") === os;
          b.setAttribute("aria-pressed", String(active));
          b.classList.toggle("is-active", active);
        });
      });
    });

    const cliCode = document.getElementById("buildCmdCode");
    const cliTemplates = {
      mac: "bash scripts/build-dmg.sh",
      win: "cd windows && .\\scripts\\build-all-windows.ps1",
      linux: "cd windows && cargo build --release -p hogwatch-app"
    };
    document.querySelectorAll("[data-cli-os]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const raw = btn.getAttribute("data-cli-os");
        const os = raw === "win" || raw === "linux" ? raw : "mac";
        if (cliCode) cliCode.textContent = cliTemplates[os];
        document.querySelectorAll("[data-cli-os]").forEach((b) => {
          const active = b.getAttribute("data-cli-os") === os;
          b.setAttribute("aria-pressed", String(active));
          b.classList.toggle("is-active", active);
        });
      });
    });
  }

  function formatStarCount(n) {
    if (!Number.isFinite(n) || n < 0) return "";
    return n >= 1000 ? `${(n / 1000).toFixed(1).replace(/\.0$/, "")}k` : String(n);
  }

  function setupGitHubStarCount() {
    const badge = document.getElementById("githubStarCount");
    if (!badge) return;
    const cacheKey = "hogwatch-gh-stars";
    const apply = (val) => {
      const text = formatStarCount(val);
      if (!text) return;
      badge.textContent = text;
      badge.hidden = false;
    };
    try {
      const cached = JSON.parse(sessionStorage.getItem(cacheKey) || "null");
      if (cached && typeof cached.stars === "number" && Date.now() - cached.ts < 900_000) {
        apply(cached.stars);
        return;
      }
    } catch (_) {}
    fetch("https://api.github.com/repos/TheLastSheep/hogwatch", {
      headers: { Accept: "application/vnd.github+json" }
    })
      .then((r) => (r.ok ? r.json() : null))
      .then((data) => {
        if (!data || typeof data.stargazers_count !== "number") return;
        apply(data.stargazers_count);
        try {
          sessionStorage.setItem(cacheKey, JSON.stringify({ stars: data.stargazers_count, ts: Date.now() }));
        } catch (_) {}
      })
      .catch(() => {});
  }

  window.addEventListener("DOMContentLoaded", () => {
    const langBtn = document.getElementById("langToggleBtn");
    const initLang = window.HogWatchI18n.getLang();
    window.HogWatchI18n.apply(initLang);

    if (langBtn) {
      langBtn.addEventListener("click", () => {
        const next = window.HogWatchI18n.getLang() === "zh-CN" ? "en" : "zh-CN";
        window.HogWatchI18n.apply(next);
      });
    }

    setupColorSchemeToggle();
    setupGallery();
    setupFileLockSimulator();
    setupMcpSimulator();
    setupPlatformSwitches();
    setupCopyButtons();
    setupSpotlightAndTilt();
    setupGitHubStarCount();
  });
})();
