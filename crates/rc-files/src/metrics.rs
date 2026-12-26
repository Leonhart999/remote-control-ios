use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Phase {
    Preparing,
    Transferring,
    Reconnecting,
    Completed,
    Cancelled,
    Failed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Direction {
    Send,
    Receive,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TransferJobSnapshot {
    pub job_id: String,
    pub peer_id: String,
    pub direction: Direction,
    pub phase: Phase,
    pub title: String,
    pub files_done: u32,
    pub files_total: u32,
    pub bytes_done: u64,
    pub bytes_total: u64,
    pub speed_bps: f64,
    pub eta_secs: Option<u64>,
    pub primary_saved_path: Option<PathBuf>,
    /// Committed files in manifest order, only on successful receive. Not a desktop or wire field.
    #[serde(skip)]
    pub saved_file_paths: Option<Arc<[PathBuf]>>,
    pub saved_dir: Option<PathBuf>,
    pub error_message: Option<String>,
    pub can_retry: bool,
    pub can_cancel: bool,
    pub updated_at_ms: u64,
}

impl TransferJobSnapshot {
    pub fn now_ms() -> u64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_millis() as u64)
    }

    pub fn progress_line(&self) -> String {
        format_progress_line(self.bytes_done, self.bytes_total, self.speed_bps)
    }
}

pub fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = 1024.0 * 1024.0;
    const GB: f64 = 1024.0 * 1024.0 * 1024.0;
    let b = bytes as f64;
    if b >= GB {
        format!("{:.2} GB", b / GB)
    } else if b >= MB {
        if b >= 100.0 * MB {
            format!("{:.0} MB", b / MB)
        } else {
            format!("{:.1} MB", b / MB)
        }
    } else if b >= KB {
        format!("{:.0} KB", b / KB)
    } else {
        format!("{bytes} B")
    }
}

pub fn format_speed(bps: f64) -> String {
    if bps <= 0.0 {
        return String::new();
    }
    const KB: f64 = 1024.0;
    const MB: f64 = 1024.0 * 1024.0;
    if bps >= MB {
        format!("{:.1} MB/s", bps / MB)
    } else if bps >= KB {
        format!("{:.0} KB/s", bps / KB)
    } else {
        format!("{:.0} B/s", bps)
    }
}

/// Formats e.g. `42% · 84 / 200 MB · 8.2 MB/s` (Issue #125).
pub fn format_progress_line(done: u64, total: u64, speed_bps: f64) -> String {
    let pct = if total == 0 {
        100u64
    } else {
        (done.min(total) * 100) / total
    };
    let size_part = format_pair(done.min(total), total);
    let speed = format_speed(speed_bps);
    if speed.is_empty() {
        format!("{pct}% · {size_part}")
    } else {
        format!("{pct}% · {size_part} · {speed}")
    }
}

fn format_pair(done: u64, total: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = 1024.0 * 1024.0;
    const GB: f64 = 1024.0 * 1024.0 * 1024.0;
    let t = total as f64;
    let d = done as f64;
    if t >= GB {
        format!("{:.2} / {:.2} GB", d / GB, t / GB)
    } else if t >= MB {
        if t >= 10.0 * MB {
            format!("{:.0} / {:.0} MB", d / MB, t / MB)
        } else {
            format!("{:.1} / {:.1} MB", d / MB, t / MB)
        }
    } else if t >= KB {
        format!("{:.0} / {:.0} KB", d / KB, t / KB)
    } else {
        format!("{done} / {total} B")
    }
}

#[derive(Default)]
pub struct Meter {
    samples: VecDeque<(Instant, u64)>,
    last: Option<Instant>,
    ewma: f64,
}

impl Meter {
    pub fn reset(&mut self) {
        *self = Self::default();
    }

    pub fn update(&mut self, now: Instant, done: u64, total: u64) -> (f64, Option<u64>) {
        let window = Duration::from_millis(500);
        let first_window = Duration::from_millis(200);
        if self.samples.back().is_some_and(|(_, b)| *b > done) {
            self.reset();
        }
        self.samples.push_back((now, done));
        while self.samples.len() > 1 && now.duration_since(self.samples[1].0) >= window {
            self.samples.pop_front();
        }
        let (start, bytes) = self.samples[0];
        let dt = now - start;
        let ready = if let Some(last) = self.last {
            dt >= window && now - last >= window
        } else {
            dt >= window || (dt >= first_window && done > bytes)
        };
        if ready {
            let rate = (done - bytes) as f64 / dt.as_secs_f64();
            self.ewma = if self.last.is_some() {
                self.ewma * 0.75 + rate * 0.25
            } else {
                rate
            };
            self.last = Some(now);
        }
        let eta = if done >= total {
            Some(0)
        } else if self.ewma > 0.0 {
            Some(((total - done) as f64 / self.ewma).ceil() as u64)
        } else {
            None
        };
        (self.ewma, eta)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ewma_eta_and_progress_format() {
        let t = Instant::now();
        let mut m = Meter::default();
        assert_eq!(m.update(t, 0, 1000), (0.0, None));
        assert_eq!(m.update(t + Duration::from_millis(500), 100, 1000), (200.0, Some(5)));
        assert_eq!(m.update(t + Duration::from_secs(1), 300, 1000), (250.0, Some(3)));
        let line = format_progress_line(84 * 1024 * 1024, 200 * 1024 * 1024, 8.2 * 1024.0 * 1024.0);
        assert_eq!(line, "42% · 84 / 200 MB · 8.2 MB/s");

        let mut fast = Meter::default();
        assert_eq!(fast.update(t, 0, 1000), (0.0, None));
        assert_eq!(fast.update(t + Duration::from_millis(250), 250, 1000), (1000.0, Some(1)));
    }
}
