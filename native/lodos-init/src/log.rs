// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_LOG_BYTES: u64 = 8 << 20;

pub struct Logger {
    path: PathBuf,
    file: Option<File>,
    to_stderr: bool,
}

impl Logger {
    pub fn open(path: impl AsRef<Path>, to_stderr: bool) -> io::Result<Self> {
        let path = path.as_ref().to_path_buf();
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        // Keep one previous session: the log is appended by every unit and grew to 389 MB across sessions.
        if fs::metadata(&path).map(|m| m.len() > MAX_LOG_BYTES).unwrap_or(false) {
            let _ = fs::rename(&path, path.with_extension("log.1"));
        }
        let file = OpenOptions::new().create(true).append(true).open(&path)?;
        Ok(Self {
            path,
            file: Some(file),
            to_stderr,
        })
    }

    pub fn noop() -> Self {
        Self {
            path: PathBuf::new(),
            file: None,
            to_stderr: false,
        }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn info(&mut self, msg: &str) {
        self.write_line("INFO", msg);
    }

    pub fn warn(&mut self, msg: &str) {
        self.write_line("WARN", msg);
    }

    pub fn error(&mut self, msg: &str) {
        self.write_line("ERROR", msg);
    }

    fn write_line(&mut self, level: &str, msg: &str) {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
        let line = format!(
            "[{}.{:03}] [{}] {}\n",
            now.as_secs(),
            now.subsec_millis(),
            level,
            msg
        );
        // The log lives in the guest's /tmp, where anything may delete it: start a new file instead of writing to a lost one.
        if self.file.is_some() && !self.path.exists() {
            if let Some(parent) = self.path.parent() {
                let _ = fs::create_dir_all(parent);
            }
            if let Ok(f) = OpenOptions::new().create(true).append(true).open(&self.path) {
                self.file = Some(f);
            }
        }
        if let Some(ref mut f) = self.file {
            let _ = f.write_all(line.as_bytes());
            let _ = f.flush();
        }
        if self.to_stderr {
            let _ = io::stderr().write_all(line.as_bytes());
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn oversized_log_rotates_on_open() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("init.log");
        std::fs::write(&log, vec![b'x'; (MAX_LOG_BYTES + 1) as usize]).unwrap();
        let _l = Logger::open(&log, false).unwrap();
        assert_eq!(std::fs::metadata(&log).unwrap().len(), 0);
        assert!(dir.path().join("init.log.1").is_file());
    }

    use super::*;

    #[test]
    fn open_creates_dirs_and_appends_level_prefixed_lines() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("nested/dir/init.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.info("hello");
        logger.warn("careful");
        logger.error("boom");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        let lines: Vec<&str> = content.lines().collect();
        assert_eq!(lines.len(), 3);
        assert!(lines[0].ends_with("] [INFO] hello"));
        assert!(lines[1].ends_with("] [WARN] careful"));
        assert!(lines[2].ends_with("] [ERROR] boom"));
        // timestamp prefix: [secs.millis]
        for l in &lines {
            let rest = l.trim_start_matches('[');
            let end = rest.find(']').unwrap();
            let stamp = &rest[..end];
            let (secs, millis) = stamp.split_once('.').unwrap();
            assert!(secs.parse::<u64>().unwrap() > 1_600_000_000);
            assert!(millis.len() == 3 && millis.chars().all(|c| c.is_ascii_digit()));
        }
    }

    #[test]
    fn open_is_append_across_instances() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("init.log");
        {
            let mut logger = Logger::open(&log, false).unwrap();
            logger.info("first");
        }
        {
            let mut logger = Logger::open(&log, false).unwrap();
            logger.info("second");
        }
        let content = fs::read_to_string(&log).unwrap();
        assert!(content.contains("first"));
        assert!(content.contains("second"));
        assert_eq!(content.lines().count(), 2);
    }

    #[test]
    fn deleted_log_is_created_again() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("desk/init.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.info("before");
        fs::remove_dir_all(log.parent().unwrap()).unwrap();
        logger.info("after");
        let content = fs::read_to_string(&log).unwrap();
        assert!(content.contains("after"));
    }

    #[test]
    fn noop_logger_writes_nowhere_and_path_empty() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("init.log");
        let mut logger = Logger::noop();
        assert!(logger.path().as_os_str().is_empty());
        logger.info("dropped");
        logger.warn("dropped");
        logger.error("dropped");
        assert!(!log.exists());
    }

    #[test]
    fn path_returns_configured_path() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("sub/init.log");
        let logger = Logger::open(&log, false).unwrap();
        assert_eq!(logger.path(), log);
    }

    #[test]
    fn open_missing_parent_creates_all_levels() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("a/b/c/d/init.log");
        let logger = Logger::open(&log, false).unwrap();
        assert_eq!(logger.path(), log);
        assert!(log.parent().unwrap().is_dir());
    }

    #[test]
    fn info_writes_info_level() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("test.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.info("test message");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        assert!(content.contains("[INFO]"));
        assert!(content.contains("test message"));
    }

    #[test]
    fn warn_writes_warn_level() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("test.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.warn("warning message");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        assert!(content.contains("[WARN]"));
        assert!(content.contains("warning message"));
    }

    #[test]
    fn log_multiline_message_kept() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("multi.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.info("line one\nline two");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        // real behaviour: message written verbatim, so the newline splits the line
        // and the continuation carries no level prefix
        assert!(content.contains("line one\nline two"));
        assert_eq!(content.lines().count(), 2);
        assert!(content.lines().next().unwrap().ends_with("[INFO] line one"));
        assert_eq!(content.lines().nth(1).unwrap(), "line two");
    }

    #[test]
    fn log_levels_interleave_in_order() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("order.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.info("a");
        logger.warn("b");
        logger.error("c");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        let lines: Vec<&str> = content.lines().collect();
        assert_eq!(lines.len(), 3);
        assert!(lines[0].ends_with("[INFO] a"));
        assert!(lines[1].ends_with("[WARN] b"));
        assert!(lines[2].ends_with("[ERROR] c"));
    }

    #[test]
    fn error_writes_error_level() {
        let dir = tempfile::tempdir().unwrap();
        let log = dir.path().join("test.log");
        let mut logger = Logger::open(&log, false).unwrap();
        logger.error("error message");
        drop(logger);
        let content = fs::read_to_string(&log).unwrap();
        assert!(content.contains("[ERROR]"));
        assert!(content.contains("error message"));
    }
}
