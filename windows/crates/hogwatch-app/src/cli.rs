use thiserror::Error;

/// Command-line flags supported by the `hogwatch-app` desktop & MCP bridge binary.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct CliOptions {
    /// Run the newline-delimited JSON-RPC 2.0 MCP stdio bridge without opening GUI or tray.
    pub mcp: bool,
    /// Launch minimized/hidden directly in the system tray without showing the main window.
    pub hidden: bool,
    /// Print CLI usage text and exit cleanly.
    pub help: bool,
    /// Print application version and exit cleanly.
    pub version: bool,
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum CliError {
    #[error("Unknown command-line argument: {0}")]
    UnknownFlag(String),
    #[error("Cannot combine `--mcp` and `--hidden` in the same invocation")]
    ConflictingFlags,
}

/// Parses CLI arguments (excluding `argv[0]`).
pub fn parse_args<I, S>(args: I) -> Result<CliOptions, CliError>
where
    I: IntoIterator<Item = S>,
    S: AsRef<str>,
{
    let mut opts = CliOptions::default();
    for raw in args {
        let arg = raw.as_ref().trim();
        if arg.is_empty() {
            continue;
        }
        match arg {
            "--mcp" => opts.mcp = true,
            "--hidden" => opts.hidden = true,
            "-h" | "--help" => opts.help = true,
            "-V" | "--version" => opts.version = true,
            other => return Err(CliError::UnknownFlag(other.to_string())),
        }
    }
    if opts.mcp && opts.hidden {
        return Err(CliError::ConflictingFlags);
    }
    Ok(opts)
}

/// Returns concise CLI help text.
pub fn usage_text() -> &'static str {
    "HogWatch Desktop Monitor & MCP Bridge\n\
     Usage:\n\
     \thogwatch-app [OPTIONS]\n\n\
     Options:\n\
     \t--hidden       Start minimized/hidden in the system tray\n\
     \t--mcp          Run JSON-RPC 2.0 MCP stdio bridge (no GUI/tray)\n\
     \t-h, --help     Print this help information\n\
     \t-V, --version  Print version information"
}
