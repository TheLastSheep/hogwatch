# Privacy Policy · 隐私策略

**English** · [简体中文](#zh-cn)

---

## English

**HogWatch** is designed around strict local-first privacy with **zero telemetry, zero analytics, and zero cloud dependencies**.

### 1. Zero Telemetry & Zero Network Phone-Home
- HogWatch contains **no usage analytics**, **no crash telemetry**, and **no advertising SDKs**.
- All monitoring metrics, SQLite WAL history (`30-day` rolling retention), and preferences stay strictly on your local disk.
- Network telemetry reads kernel socket and interface counters locally without transmitting any packet payload or telemetry off-device.

### 2. Local Read-Only AI MCP Boundary (`--mcp`)
- The built-in Model Context Protocol (`--mcp`) server is **disabled by default** and must be explicitly enabled by the user in Settings.
- **Local-only IPC**:
  - **macOS & Linux**: Binds only to a `0600` local Unix domain socket.
  - **Windows**: Creates a local Named Pipe (`\\.\pipe\HogWatch-MCP-<USER_SID>`) guarded by a current-user SID DACL and `PIPE_REJECT_REMOTE_CLIENTS`.
- **Read-only enforcement**: MCP tools cannot terminate processes, toggle services, modify startup items, or alter settings.
- **Automatic PII & secret redaction**: Responses strip or redact CLI arguments/secrets, local usernames and home paths (`/Users/<user>`, `/home/<user>`, `C:\Users\<user>` -> `~`), IP/MAC addresses, Windows SIDs, hardware serial numbers, and open file paths.
- Once enabled, responses returned to an external AI desktop client are governed by that AI client's own privacy policy.

### 3. Contact & Security Reports
For privacy or security concerns, please submit a private report via [GitHub Security Advisories](https://github.com/TheLastSheep/hogwatch/security/advisories/new) or open a [GitHub Discussion](https://github.com/TheLastSheep/hogwatch/discussions).

---

<a id="zh-cn"></a>

## 简体中文

**HogWatch** 坚持彻底的「本地优先、零遥测」原则，**无任何统计上报、崩溃收集或云端依赖**。

1. **零遥测、无后台联网**：软件不包含任何使用统计或广告 SDK；所有监控曲线、30 天 SQLite WAL 历史数据与配置均仅保存于本机硬盘，绝不向任何外部服务器上报设备状态。
2. **本地只读 AI MCP 安全边界（`--mcp`）**：
   - `--mcp` 服务**默认严格关闭**，仅在用户于设置页手动开启后才启动本地只读响应；
   - **仅限本机安全通信**：macOS 与 Linux 仅绑定权限 `0600` 的本地 Unix Socket；Windows 仅创建受当前用户 SID DACL 与 `PIPE_REJECT_REMOTE_CLIENTS` 保护的本地 Named Pipe；
   - **全程只读 + 自动脱敏**：AI 客户端无法结束进程或改动系统配置；返回数据会自动屏蔽命令行参数与凭据、用户名及主目录路径（`/Users/<user>`、`/home/<user>`、`C:\Users\<user>` 脱敏为 `~`）、IP/MAC 地址、Windows SID、硬件序列号与打开文件列表。
   - 启用后，外部 AI 客户端如何处理查询结果适用该 AI 客户端自身的隐私条款。
3. **问题与漏洞反馈**：请通过 [GitHub Security Advisories](https://github.com/TheLastSheep/hogwatch/security/advisories/new) 私下反馈。
