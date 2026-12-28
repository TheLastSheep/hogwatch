//! Privacy redaction engine for paths, SIDs, and sensitive telemetry fields.

use serde_json::{Map, Value};

/// Redacts user profile paths, other-user profile segments, SIDs, and sensitive fields
/// before telemetry leaves `hogwatch-mcp`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PrivacyRedactor {
    user_profile: String,
}

impl Default for PrivacyRedactor {
    fn default() -> Self {
        Self::from_env()
    }
}

impl PrivacyRedactor {
    /// Creates a redactor configured for a specific `user_profile` directory
    /// (e.g. `C:\Users\alice` or `/Users/alice`).
    pub fn new(user_profile: impl Into<String>) -> Self {
        let trimmed = trim_trailing_seps(user_profile.into().trim());
        Self {
            user_profile: trimmed,
        }
    }

    /// Creates a redactor initialized from `%USERPROFILE%`, `$HOME`, or `BaseDirs::home_dir()`.
    pub fn from_env() -> Self {
        let profile = std::env::var("USERPROFILE")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .or_else(|| std::env::var("HOME").ok().filter(|s| !s.trim().is_empty()))
            .or_else(|| {
                directories::BaseDirs::new()
                    .map(|b| b.home_dir().to_string_lossy().into_owned())
                    .filter(|s| !s.trim().is_empty())
            })
            .unwrap_or_default();
        Self::new(profile)
    }

    /// Returns the configured `user_profile` string (without trailing separators).
    pub fn user_profile(&self) -> &str {
        &self.user_profile
    }

    /// Redacts a single filesystem path string per `spec/mcp-tools.json`.
    pub fn redact_path(&self, raw: &str) -> String {
        self.redact_text(raw)
    }

    /// Redacts embedded profile paths, `<Drive>:\Users\<other>`, `/Users/<other>`,
    /// and Windows SID literals inside free-form text.
    pub fn redact_text(&self, input: &str) -> String {
        if input.is_empty() {
            return String::new();
        }
        let mut out = String::with_capacity(input.len());
        let mut idx = 0;

        while idx < input.len() {
            let slice = &input[idx..];
            let prev = if idx == 0 {
                None
            } else {
                input[..idx].chars().next_back()
            };

            if is_path_boundary(prev) && !self.user_profile.is_empty() {
                if let Some((matched_len, has_sep)) =
                    match_profile_prefix(slice, &self.user_profile)
                {
                    out.push_str(if has_sep { r"~\" } else { "~" });
                    idx += matched_len;
                    continue;
                }
            }

            if is_path_boundary(prev) {
                if let Some(matched_len) = match_drive_users_segment(slice) {
                    out.push_str(r"C:\Users\<user>");
                    idx += matched_len;
                    continue;
                }
            }

            if is_unix_users_boundary(prev) {
                if let Some(matched_len) = match_unix_users_segment(slice) {
                    out.push_str(r"C:\Users\<user>");
                    idx += matched_len;
                    continue;
                }
                if let Some(matched_len) = match_unix_home_segment(slice) {
                    out.push_str("/home/<user>");
                    idx += matched_len;
                    continue;
                }
            }

            if is_sid_boundary(prev) {
                if let Some(matched_len) = match_windows_sid(slice) {
                    out.push_str("<sid>");
                    idx += matched_len;
                    continue;
                }
            }

            let ch = slice.chars().next().expect("non-empty slice");
            out.push(ch);
            idx += ch.len_utf8();
        }

        out
    }

    /// Recursively strips sensitive JSON keys and redacts remaining string values.
    pub fn redact_json_value(&self, value: Value) -> Value {
        match value {
            Value::String(s) => Value::String(self.redact_text(&s)),
            Value::Array(items) => Value::Array(
                items
                    .into_iter()
                    .map(|v| self.redact_json_value(v))
                    .collect(),
            ),
            Value::Object(map) => {
                let mut clean = Map::with_capacity(map.len());
                for (k, v) in map {
                    if is_forbidden_json_key(&k) {
                        continue;
                    }
                    clean.insert(k, self.redact_json_value(v));
                }
                Value::Object(clean)
            }
            other => other,
        }
    }
}

fn trim_trailing_seps(raw: &str) -> String {
    if raw.len() <= 1 {
        return raw.to_string();
    }
    let trimmed = raw.trim_end_matches(['\\', '/']);
    if trimmed.is_empty() {
        return raw
            .chars()
            .next()
            .map(|c| c.to_string())
            .unwrap_or_default();
    }
    if trimmed.len() == 2 && trimmed.as_bytes()[1] == b':' {
        return format!("{trimmed}\\");
    }
    trimmed.to_string()
}

fn is_path_boundary(prev: Option<char>) -> bool {
    match prev {
        None => true,
        Some(c) => !c.is_ascii_alphanumeric(),
    }
}

fn is_unix_users_boundary(prev: Option<char>) -> bool {
    match prev {
        None => true,
        Some(c) => matches!(
            c,
            ' ' | '\t' | '\r' | '\n' | '"' | '\'' | '(' | '[' | '=' | ',' | ';' | ':'
        ),
    }
}

fn is_sid_boundary(prev: Option<char>) -> bool {
    match prev {
        None => true,
        Some(c) => !c.is_ascii_alphanumeric() && c != '-',
    }
}

fn match_profile_prefix(slice: &str, profile: &str) -> Option<(usize, bool)> {
    let mut s_iter = slice.char_indices();
    let mut p_chars = profile.chars();
    let mut matched_end = 0_usize;

    for p_ch in &mut p_chars {
        let (offset, s_ch) = s_iter.next()?;
        let chars_match = if is_sep(p_ch) && is_sep(s_ch) {
            true
        } else {
            chars_eq_ignore_case(p_ch, s_ch)
        };
        if !chars_match {
            return None;
        }
        matched_end = offset + s_ch.len_utf8();
    }

    let rest = &slice[matched_end..];
    if rest.is_empty() {
        return Some((matched_end, false));
    }
    let next_ch = rest.chars().next()?;
    if is_sep(next_ch) {
        Some((matched_end + next_ch.len_utf8(), true))
    } else if is_path_delimiter(next_ch) {
        Some((matched_end, false))
    } else {
        None
    }
}

fn match_drive_users_segment(slice: &str) -> Option<usize> {
    let bytes = slice.as_bytes();
    if bytes.len() < 9
        || !bytes[0].is_ascii_alphabetic()
        || bytes[1] != b':'
        || !is_sep_byte(bytes[2])
    {
        return None;
    }
    if !slice
        .get(3..8)
        .is_some_and(|s| s.eq_ignore_ascii_case("users"))
    {
        return None;
    }
    if !is_sep_byte(bytes[8]) {
        return None;
    }
    let seg_len = segment_char_len(&slice[9..]);
    if seg_len == 0 {
        return None;
    }
    Some(9 + seg_len)
}

fn match_unix_users_segment(slice: &str) -> Option<usize> {
    if slice.len() < 8 || !slice.starts_with('/') {
        return None;
    }
    if !slice
        .get(1..6)
        .is_some_and(|s| s.eq_ignore_ascii_case("users"))
    {
        return None;
    }
    if slice.as_bytes()[6] != b'/' {
        return None;
    }
    let seg_len = segment_char_len(&slice[7..]);
    if seg_len == 0 {
        return None;
    }
    Some(7 + seg_len)
}

fn match_unix_home_segment(slice: &str) -> Option<usize> {
    if slice.len() < 7 || !slice.starts_with('/') {
        return None;
    }
    if !slice
        .get(1..5)
        .is_some_and(|s| s.eq_ignore_ascii_case("home"))
    {
        return None;
    }
    if slice.as_bytes()[5] != b'/' {
        return None;
    }
    let seg_len = segment_char_len(&slice[6..]);
    if seg_len == 0 {
        return None;
    }
    Some(6 + seg_len)
}

fn match_windows_sid(slice: &str) -> Option<usize> {
    let bytes = slice.as_bytes();
    if bytes.len() < 6 || !bytes.starts_with(b"S-1-") {
        return None;
    }
    let mut pos = 4_usize;
    let first_digits = count_ascii_digits(&bytes[pos..]);
    if first_digits == 0 {
        return None;
    }
    pos += first_digits;
    let mut subauth_count = 0_usize;
    while pos < bytes.len() && bytes[pos] == b'-' {
        let digits = count_ascii_digits(&bytes[pos + 1..]);
        if digits == 0 {
            break;
        }
        pos += 1 + digits;
        subauth_count += 1;
    }
    if subauth_count == 0 {
        return None;
    }
    if pos < bytes.len() && bytes[pos].is_ascii_alphanumeric() {
        return None;
    }
    Some(pos)
}

fn count_ascii_digits(bytes: &[u8]) -> usize {
    bytes.iter().take_while(|b| b.is_ascii_digit()).count()
}

fn segment_char_len(rest: &str) -> usize {
    let mut len = 0_usize;
    for ch in rest.chars() {
        if is_sep(ch) || is_path_delimiter(ch) {
            break;
        }
        len += ch.len_utf8();
    }
    len
}

fn is_sep(ch: char) -> bool {
    ch == '\\' || ch == '/'
}

fn is_sep_byte(b: u8) -> bool {
    b == b'\\' || b == b'/'
}

fn is_path_delimiter(ch: char) -> bool {
    matches!(
        ch,
        ' ' | '\t' | '\r' | '\n' | '"' | '\'' | ',' | ';' | ')' | '>' | ']'
    )
}

fn chars_eq_ignore_case(a: char, b: char) -> bool {
    if a.is_ascii() && b.is_ascii() {
        a.eq_ignore_ascii_case(&b)
    } else {
        a.to_lowercase().eq(b.to_lowercase())
    }
}

fn is_forbidden_json_key(key: &str) -> bool {
    let normalized: String = key
        .chars()
        .filter(|c| *c != '_' && *c != '-')
        .flat_map(|c| c.to_lowercase())
        .collect();
    matches!(
        normalized.as_str(),
        "cmdline"
            | "commandline"
            | "command"
            | "username"
            | "user"
            | "uid"
            | "sid"
            | "account"
            | "ipaddress"
            | "ipaddresses"
            | "localaddress"
            | "remoteaddress"
            | "macaddress"
            | "macaddresses"
            | "serial"
            | "serialnumber"
            | "hardwareserial"
            | "diskserial"
            | "volumeserial"
            | "openfiles"
            | "openfilehandles"
            | "filelocks"
            | "filelockpaths"
            | "windowtitle"
            | "windowtitles"
    )
}
