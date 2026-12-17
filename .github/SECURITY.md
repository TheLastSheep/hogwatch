# Security Policy / 安全策略

## Supported Versions · 支持版本

| Version | Supported |
| --- | --- |
| `1.x` | :white_check_mark: |
| `< 1.0` | :x: |

## Security Boundaries · 安全边界

HogWatch operates strictly on the local machine with zero telemetry:

- **`--mcp` Local AI Access**: Disabled by default. When explicitly enabled in Settings:
  - macOS & Linux bind a local Unix domain socket with `0600` permissions.
  - Windows creates a Named Pipe restricted to the current user SID DACL with `PIPE_REJECT_REMOTE_CLIENTS`.
  - All MCP endpoints are strictly read-only and redact CLI credentials, usernames, IPs/MACs, hardware serials, SIDs, and open file paths.
- **Process / File-Lock Actions**: All process termination, priority adjustments, service controls, and file-lock lookups execute with standard OS permissions (`asInvoker` on Windows; unprivileged user space unless escalated explicitly by the OS).

## Reporting a Vulnerability · 私下报告漏洞

Please **do not** open a public GitHub issue for suspected security vulnerabilities (including MCP privilege bypass, Named Pipe ACL issues, or sensitive data leaks).

请**不要**在公开 Issue 中披露疑似安全漏洞（含 MCP 越权、Named Pipe ACL 缺陷或隐私脱敏绕过），请通过 GitHub Security Advisory 私下提交：

- 👉 https://github.com/TheLastSheep/hogwatch/security/advisories/new

We will acknowledge reports within 72 hours and coordinate a fix before public disclosure.
