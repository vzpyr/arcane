//! Logging module for shellhost.
//!
//! Format, one record per line, always:
//! [2026-11-18T14:03:22.123+01:00] [shellhost] [LEVEL] Message (context): detail

use std::io::Write;
use std::sync::atomic::{AtomicU8, Ordering};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Level {
    Error = 1,
    Warn = 2,
    Info = 3,
    Debug = 4,
    Trace = 5,
}

impl Level {
    pub fn as_str(&self) -> &'static str {
        match self {
            Level::Error => "ERROR",
            Level::Warn => "WARN",
            Level::Info => "INFO",
            Level::Debug => "DEBUG",
            Level::Trace => "TRACE",
        }
    }
}

static MAX_LEVEL: AtomicU8 = AtomicU8::new(Level::Info as u8);

/// Strips ANSI escape codes and unprintable control characters from input.
pub fn strip_ansi(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\x1b' {
            if chars.peek() == Some(&'[') {
                chars.next();
                while let Some(&next) = chars.peek() {
                    chars.next();
                    if (0x40..=0x7e).contains(&(next as u32)) {
                        break;
                    }
                }
            } else if chars.peek() == Some(&']') {
                chars.next();
                while let Some(&next) = chars.peek() {
                    chars.next();
                    if next == '\x07' || next == '\x1b' {
                        break;
                    }
                }
            }
        } else if c == '\r' || (c.is_control() && c != '\n' && c != '\t') {
            continue;
        } else {
            out.push(c);
        }
    }
    out
}

/// Generates a local RFC 3339 timestamp with millisecond precision.
/// Sound in a multithreaded process on Linux via libc::clock_gettime and localtime_r.
pub fn local_rfc3339_timestamp() -> String {
    let mut ts = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    unsafe {
        libc::clock_gettime(libc::CLOCK_REALTIME, &mut ts);
    }
    let mut tm = libc::tm {
        tm_sec: 0,
        tm_min: 0,
        tm_hour: 0,
        tm_mday: 0,
        tm_mon: 0,
        tm_year: 0,
        tm_wday: 0,
        tm_yday: 0,
        tm_isdst: 0,
        tm_gmtoff: 0,
        tm_zone: std::ptr::null(),
    };
    unsafe {
        libc::localtime_r(&ts.tv_sec, &mut tm);
    }
    let year = tm.tm_year + 1900;
    let month = tm.tm_mon + 1;
    let day = tm.tm_mday;
    let hour = tm.tm_hour;
    let min = tm.tm_min;
    let sec = tm.tm_sec;
    let millis = (ts.tv_nsec / 1_000_000).clamp(0, 999) as u32;
    let gmtoff = tm.tm_gmtoff;
    let (sign, off_hours, off_mins) = if gmtoff >= 0 {
        ('+', gmtoff / 3600, (gmtoff % 3600) / 60)
    } else {
        ('-', (-gmtoff) / 3600, ((-gmtoff) % 3600) / 60)
    };
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}{}{:02}:{:02}",
        year, month, day, hour, min, sec, millis, sign, off_hours, off_mins
    )
}

/// Formats a single log line according to the specification.
pub fn format_record(
    timestamp: &str,
    level: Level,
    message: &str,
    context: Option<&str>,
    detail_line: Option<&str>,
) -> String {
    let mut s = format!("[{}] [shellhost] [{}] {}", timestamp, level.as_str(), message);
    if let Some(ctx) = context {
        s.push_str(" (");
        s.push_str(ctx);
        s.push(')');
    }
    if let Some(det) = detail_line {
        s.push_str(": ");
        s.push_str(det);
    }
    s.push('\n');
    s
}

/// Core logging function. Strips ANSI, splits multi-line details with the full prefix on every line,
/// and writes to stderr in a single locked write.
pub fn log(level: Level, message: &str, context: Option<&str>, detail: Option<&str>) {
    if level > get_max_level() {
        return;
    }

    let timestamp = local_rfc3339_timestamp();
    let cleaned_msg = strip_ansi(message);
    let cleaned_ctx = context.map(strip_ansi);
    let cleaned_det = detail.map(strip_ansi);

    let mut buf = String::new();
    if let Some(ref det) = cleaned_det {
        let lines: Vec<&str> = det.lines().collect();
        if lines.is_empty() {
            buf.push_str(&format_record(
                &timestamp,
                level,
                &cleaned_msg,
                cleaned_ctx.as_deref(),
                None,
            ));
        } else {
            for line in lines {
                buf.push_str(&format_record(
                    &timestamp,
                    level,
                    &cleaned_msg,
                    cleaned_ctx.as_deref(),
                    Some(line),
                ));
            }
        }
    } else {
        buf.push_str(&format_record(
            &timestamp,
            level,
            &cleaned_msg,
            cleaned_ctx.as_deref(),
            None,
        ));
    }

    let stderr = std::io::stderr();
    let mut handle = stderr.lock();
    let _ = handle.write_all(buf.as_bytes());
}

pub fn error(message: &str, context: Option<&str>, detail: Option<&str>) {
    log(Level::Error, message, context, detail);
}

pub fn warn(message: &str, context: Option<&str>, detail: Option<&str>) {
    log(Level::Warn, message, context, detail);
}

pub fn info(message: &str, context: Option<&str>, detail: Option<&str>) {
    log(Level::Info, message, context, detail);
}

pub fn debug(message: &str, context: Option<&str>, detail: Option<&str>) {
    log(Level::Debug, message, context, detail);
}

pub fn trace(message: &str, context: Option<&str>, detail: Option<&str>) {
    log(Level::Trace, message, context, detail);
}

pub fn get_max_level() -> Level {
    match MAX_LEVEL.load(Ordering::Relaxed) {
        1 => Level::Error,
        2 => Level::Warn,
        3 => Level::Info,
        4 => Level::Debug,
        _ => Level::Trace,
    }
}

pub fn init(verbose: bool, debug: bool) {
    let max = if debug {
        Level::Trace
    } else if verbose {
        Level::Debug
    } else {
        Level::Info
    };
    MAX_LEVEL.store(max as u8, Ordering::SeqCst);

    std::panic::set_hook(Box::new(|info| {
        let location = info.location().map(|l| format!("{}:{}:{}", l.file(), l.line(), l.column()));
        let msg = if let Some(s) = info.payload().downcast_ref::<&str>() {
            s.to_string()
        } else if let Some(s) = info.payload().downcast_ref::<String>() {
            s.clone()
        } else {
            "Unknown panic payload".to_string()
        };
        error(
            "Panic occurred",
            Some("panic"),
            Some(&format!("{}: {}", location.as_deref().unwrap_or("unknown"), msg)),
        );
        std::process::exit(1);
    }));

    install_tracing_bridge();
}

struct ShellhostTracingLayer;

impl<S: tracing::Subscriber> tracing_subscriber::Layer<S> for ShellhostTracingLayer {
    fn on_event(
        &self,
        event: &tracing::Event<'_>,
        _ctx: tracing_subscriber::layer::Context<'_, S>,
    ) {
        let meta = event.metadata();
        let target = meta.target();

        struct FieldVisitor {
            message: Option<String>,
            context: Option<String>,
            detail: Option<String>,
        }
        impl tracing::field::Visit for FieldVisitor {
            fn record_debug(&mut self, field: &tracing::field::Field, value: &dyn std::fmt::Debug) {
                if field.name() == "message" {
                    self.message = Some(format!("{:?}", value));
                }
            }
            fn record_str(&mut self, field: &tracing::field::Field, value: &str) {
                if field.name() == "message" {
                    self.message = Some(value.to_string());
                } else if field.name() == "context" {
                    self.context = Some(value.to_string());
                } else if field.name() == "detail" {
                    self.detail = Some(value.to_string());
                }
            }
        }
        let mut visitor = FieldVisitor {
            message: None,
            context: None,
            detail: None,
        };
        event.record(&mut visitor);

        let is_shellhost = target.starts_with("shellhost");
        let (level, context) = if is_shellhost {
            let lvl = match *meta.level() {
                tracing::Level::ERROR => Level::Error,
                tracing::Level::WARN => Level::Warn,
                tracing::Level::INFO => Level::Info,
                tracing::Level::DEBUG => Level::Debug,
                tracing::Level::TRACE => Level::Trace,
            };
            (lvl, visitor.context)
        } else {
            // Capped at TRACE for dependencies so they never appear below --debug
            let crate_name = target.split("::").next().unwrap_or(target);
            (Level::Trace, Some(crate_name.to_string()))
        };

        let message = visitor.message.unwrap_or_else(|| meta.name().to_string());
        log(level, &message, context.as_deref(), visitor.detail.as_deref());
    }
}

fn install_tracing_bridge() {
    use tracing_subscriber::prelude::*;
    let subscriber = tracing_subscriber::registry().with(ShellhostTracingLayer);
    let _ = tracing::subscriber::set_global_default(subscriber);
}

/// Executes a subprocess, streaming and capturing output at DEBUG,
/// and replaying the captured output at ERROR if the process fails.
pub fn run_subprocess(
    cmd: &mut std::process::Command,
    subject: &str,
    context: &str,
) -> Result<(), String> {
    debug("Executing command", Some(context), Some(&format!("{:?}", cmd)));

    let output = cmd.output().map_err(|e| format!("Failed to spawn {}: {}", subject, e))?;

    let stdout_str = String::from_utf8_lossy(&output.stdout);
    let stderr_str = String::from_utf8_lossy(&output.stderr);

    if !stdout_str.trim().is_empty() {
        debug(&format!("{} stdout", subject), Some(context), Some(stdout_str.trim()));
    }
    if !stderr_str.trim().is_empty() {
        debug(&format!("{} stderr", subject), Some(context), Some(stderr_str.trim()));
    }

    if !output.status.success() {
        let mut combined = String::new();
        if !stdout_str.trim().is_empty() {
            combined.push_str(&stdout_str);
        }
        if !stderr_str.trim().is_empty() {
            if !combined.is_empty() {
                combined.push('\n');
            }
            combined.push_str(&stderr_str);
        }
        let detail = if combined.trim().is_empty() {
            format!("Process exited with status: {}", output.status)
        } else {
            combined.trim().to_string()
        };
        error(&format!("Failed to execute {}", subject), Some(context), Some(&detail));
        return Err(format!("{} exited with status: {}", subject, output.status));
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_strip_ansi() {
        let input = "\x1b[31mError:\x1b[0m \x1b[1mbold text\x1b[0m\r\n";
        let cleaned = strip_ansi(input);
        assert_eq!(cleaned, "Error: bold text\n");
    }

    #[test]
    fn test_format_record_single_line() {
        let rec = format_record(
            "2026-11-18T14:03:22.123+01:00",
            Level::Error,
            "Failed to load bundle",
            Some("bundle"),
            Some("file not found"),
        );
        assert_eq!(
            rec,
            "[2026-11-18T14:03:22.123+01:00] [shellhost] [ERROR] Failed to load bundle (bundle): file not found\n"
        );
    }

    #[test]
    fn test_format_record_no_context_no_detail() {
        let rec = format_record(
            "2026-11-18T14:03:22.123+01:00",
            Level::Info,
            "Starting engine",
            None,
            None,
        );
        assert_eq!(
            rec,
            "[2026-11-18T14:03:22.123+01:00] [shellhost] [INFO] Starting engine\n"
        );
    }

    #[test]
    fn test_multi_line_detail_prefixing() {
        let timestamp = "2026-11-18T14:03:22.123+01:00";
        let detail = "line one\nline two\nline three";
        let lines: Vec<&str> = detail.lines().collect();
        let mut buf = String::new();
        for line in lines {
            buf.push_str(&format_record(
                timestamp,
                Level::Error,
                "Compilation failed",
                Some("flutter"),
                Some(line),
            ));
        }
        let expected = "\
[2026-11-18T14:03:22.123+01:00] [shellhost] [ERROR] Compilation failed (flutter): line one
[2026-11-18T14:03:22.123+01:00] [shellhost] [ERROR] Compilation failed (flutter): line two
[2026-11-18T14:03:22.123+01:00] [shellhost] [ERROR] Compilation failed (flutter): line three
";
        assert_eq!(buf, expected);
    }

    #[test]
    fn test_level_ordering() {
        assert!(Level::Error < Level::Warn);
        assert!(Level::Warn < Level::Info);
        assert!(Level::Info < Level::Debug);
        assert!(Level::Debug < Level::Trace);
    }

    static LOG_TEST_MUTEX: std::sync::Mutex<()> = std::sync::Mutex::new(());

    #[test]
    fn test_level_filtering_defaults_and_flags() {
        let _lock = LOG_TEST_MUTEX.lock().unwrap();
        // Default: Info (Error, Warn, Info)
        init(false, false);
        assert_eq!(get_max_level(), Level::Info);

        // Verbose: Debug (adds Debug)
        init(true, false);
        assert_eq!(get_max_level(), Level::Debug);

        // Debug: Trace (adds Trace, implies verbose)
        init(false, true);
        assert_eq!(get_max_level(), Level::Trace);

        // Both: Debug wins -> Trace
        init(true, true);
        assert_eq!(get_max_level(), Level::Trace);
    }

    #[test]
    fn test_log_level_none() {
        let _lock = LOG_TEST_MUTEX.lock().unwrap();
        init(false, false);
        assert_eq!(get_max_level(), Level::Info);
    }

    #[test]
    fn test_log_level_verbose() {
        let _lock = LOG_TEST_MUTEX.lock().unwrap();
        init(true, false);
        assert_eq!(get_max_level(), Level::Debug);
    }

    #[test]
    fn test_log_level_debug() {
        let _lock = LOG_TEST_MUTEX.lock().unwrap();
        init(false, true);
        assert_eq!(get_max_level(), Level::Trace);
    }

    #[test]
    fn test_log_level_both() {
        let _lock = LOG_TEST_MUTEX.lock().unwrap();
        init(true, true);
        assert_eq!(get_max_level(), Level::Trace);
    }
}
