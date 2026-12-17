# HogWatch for macOS

**HogWatch** 是一款专为 macOS（原生适配 Apple Silicon 与 Intel）打造的高密度实时系统监视与性能诊断工作台，采用 SwiftUI + AppKit + Darwin / Mach / IOKit 原生底层采集构建。

**HogWatch** is a high-density, real-time system monitor and performance diagnostic workbench built natively for macOS (Apple Silicon & Intel) using SwiftUI, AppKit, and Darwin/Mach/IOKit collectors.

---

## 核心特性 / Key Features

- **进程管理 (Processes)**
  - 三种视图模式：按应用分组（合并多进程与可见窗口）、进程树、平铺列表；支持按名称排序时自动按「应用 / 后台进程 / 系统进程」分类汇总。
  - 实时热力图单元格着色、60 秒单进程 CPU/内存迷你曲线、持续 FD/内存增长泄漏检测。
  - 完整进程控制：安全终止 (`SIGTERM`)、强制退出 (`SIGKILL`)、结束进程树、暂停/恢复、调整 `Nice` 优先级、开启 Apple Silicon 能效模式 (`PRIO_DARWIN_BG`)、前置窗口、访达定位、诊断报告导出、自动化规则 (`ProcessRule`)。
  - 悬停或按住 `⌥ Option` 冻结行顺序，防止列表抖动误点。

- **性能监控 (Performance)**
  - 原生 Apple Silicon P/E 核心拓扑网格、CPU 频率/功耗/温度、HID 散热传感器阵列。
  - 内存组成条（活跃/联动、斜线压缩页、缓存、可用与 Swap）、物理磁盘 I/O 与 NVMe S.M.A.R.T. 健康度、网络接口上下行（支持 `B/s` 与 `bps`）、GPU 利用率/显存、电池充放电功率与健康度。

- **服务、启动项与连接 (Services, Startup & Connections)**
  - `launchd` 用户/全局/系统代理与守护进程浏览及启停重启；支持登录项、LaunchAgents、Crontab 检测缺失目标文件。
  - 实时 TCP/TCPv6/UDP/UDPv6 端口与连接表，支持窗口内拖放文件/文件夹排查占用句柄 (`FileLockInspector`)。

- **历史数据库与时间回溯 (History)**
  - SQLite WAL 持久化（默认 5 秒聚合、30 天保留），支持多指标双轴阶梯图、休眠未记录区间标记、30×24 小时负载热力图、异常峰值检测及任意时刻进程快照回放。

- **常驻菜单栏与桌面悬浮窗 (Menu Bar & Desktop HUD)**
  - 5 种托盘图标样式（HogWatch 小猪侦探徽标、实时柱状图、双环仪表、CPU 百分比、CPU 速率驱动奔跑小猫）+ 快速监控弹出面板 + 可拖拽透明悬浮 HUD。

- **本地 AI 只读接入 (`--mcp`)**
  - 默认关闭、仅本地开关控制的只读 MCP 服务（10 个诊断工具），严格脱敏（不暴露命令行、用户名、IP、序列号或打开文件列表）。

---

## 构建与运行 / Build & Run

环境要求 / Requirements: macOS 14.0+, Xcode 16+ (Swift 6 toolchain).

```bash
# 运行全部单元测试与硬件集成测试
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# 构建并打包签名 dist/HogWatch.app
bash scripts/build-app.sh

# 启动应用
open dist/HogWatch.app

# 仅在菜单栏后台启动
dist/HogWatch.app/Contents/MacOS/HogWatch --hidden
```

---

## 键盘快捷键 / Keyboard Shortcuts

| 快捷键 / Shortcut | 功能 / Action |
|---|---|
| `⌘1` – `⌘9` | 切换 9 个主功能页面 / Switch between the 9 pages |
| `⌃Tab` / `⌃⇧Tab` | 下一个 / 上一个页面 / Next / Previous page |
| `⌃⌥⎋` | 全局唤醒 / 隐藏 HogWatch 窗口 / Global show/hide window |
| `⌘F` | 聚焦搜索框 / Focus search box |
| `⌘N` | 运行新任务 / Run new task |
| `⌘⌫` / `Delete` | 结束选中进程 (`SIGTERM`) / Terminate process |
| `⇧⌘⌫` | 强制退出选中进程 (`SIGKILL`) / Force quit process |
| `Return` | 展开分组或前置应用窗口 / Expand row or focus window |
| 按住 `⌥` | 冻结进程列表顺序 / Freeze process table row order |
| `Esc` | 关闭弹窗、清空搜索或取消选中 / Dismiss / Clear / Deselect |

---

## AI MCP 集成 / AI MCP Integration

1. 在 HogWatch **设置 → AI 访问 (MCP)** 中开启本地开关（默认关闭）。
2. 复制配置添加到 MCP 客户端（例如 Claude Desktop / Cursor / Codex）：

```json
{
  "mcpServers": {
    "hogwatch": {
      "command": "/Applications/HogWatch.app/Contents/MacOS/HogWatch",
      "args": ["--mcp"]
    }
  }
}
```

可用只读工具：`system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`。

---

## 致谢 / Acknowledgments

HogWatch 的产品定位与部分功能交互灵感参考了优秀的开源系统监视器社区项目（包括 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 及经典 Unix `top`/`htop` 诊断工作流）。macOS 版的全部 Darwin / Mach / IOKit 原生采集器、SwiftUI 多主题体系、SQLite WAL 历史引擎与本地只读 MCP 实现均基于上述公开协议重制编写并回馈开源社区。

---

## 开源许可与商标 / License & Trademarks

- **源码许可 / Code License**：[GNU Affero General Public License v3.0 (GNU AGPL-3.0)](LICENSE) — Copyright © 2026 HogWatch Authors。任何人均可自由审计、编译或基于 AGPL-3.0 衍生分发；官方同步提供已完成 Apple Developer ID 签名/公证与企业支持服务的便捷发行版本。
- **品牌与商标 / Trademarks**：**HogWatch** 名称及原创吉祥物图标的商标权归作者保留，修改版或第三方重打包分发请更换独立名称与图标，详情见 [TRADEMARKS.md](TRADEMARKS.md)。
