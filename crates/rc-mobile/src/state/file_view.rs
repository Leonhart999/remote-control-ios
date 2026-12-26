use rc_files::{Phase, TransferJobSnapshot};
use std::{cmp::Reverse, collections::HashSet};

/// Small projection of the producer's row. No paths, text content or transfer buffers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JobRow {
    pub id: String,
    pub updated_at_ms: u64,
    pub phase: Phase,
    pub can_retry: bool,
    pub can_cancel: bool,
}

impl From<&TransferJobSnapshot> for JobRow {
    fn from(job: &TransferJobSnapshot) -> Self {
        Self {
            id: job.job_id.clone(),
            updated_at_ms: job.updated_at_ms,
            phase: job.phase,
            can_retry: job.can_retry,
            can_cancel: job.can_cancel,
        }
    }
}

impl JobRow {
    pub fn active(&self) -> bool {
        matches!(
            self.phase,
            Phase::Preparing | Phase::Transferring | Phase::Reconnecting
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TextRow {
    pub id: String,
    pub updated_at_ms: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Entry<'a> {
    Job(&'a JobRow),
    Text(&'a TextRow),
}

impl Entry<'_> {
    fn order(self) -> (bool, Reverse<u64>) {
        match self {
            Self::Job(j) => (!j.active(), Reverse(j.updated_at_ms)),
            Self::Text(t) => (true, Reverse(t.updated_at_ms)),
        }
    }
}

#[derive(Debug, Default)]
pub struct FileView {
    jobs: Vec<JobRow>,
    hidden: HashSet<String>,
}

impl FileView {
    /// Full engine snapshot. A retry becomes visible on the active report, not the retry tap.
    pub fn replace_jobs(&mut self, jobs: Vec<JobRow>) {
        let mut hidden = HashSet::new();
        for job in &jobs {
            if !job.active()
                && let Some(id) = self.hidden.take(&job.id)
            {
                hidden.insert(id);
            }
        }
        self.hidden = hidden;
        self.jobs = jobs;
    }

    pub fn hide_finished(&mut self, id: &str) -> bool {
        let dismissible = self
            .jobs
            .iter()
            .any(|j| j.id == id && !j.active() && !j.can_cancel);
        dismissible && self.hidden.insert(id.to_owned())
    }

    /// All non-hidden rows for history; the strip takes the first three of exactly this order.
    /// Ties retain producer order (jobs before texts at equal time); job/text IDs never collide.
    pub fn rows<'a>(&'a self, texts: &'a [TextRow]) -> Vec<Entry<'a>> {
        let mut rows: Vec<_> = self
            .jobs
            .iter()
            .filter(|j| !self.hidden.contains(&j.id))
            .map(Entry::Job)
            .chain(texts.iter().map(Entry::Text))
            .collect();
        rows.sort_by_key(|e| e.order());
        rows
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn job(id: &str, time: u64, phase: Phase) -> JobRow {
        JobRow {
            id: id.into(),
            updated_at_ms: time,
            phase,
            can_retry: phase == Phase::Failed,
            can_cancel: phase == Phase::Transferring,
        }
    }

    fn ids<'a>(rows: &[Entry<'a>]) -> Vec<&'a str> {
        rows.iter()
            .map(|row| match row {
                Entry::Job(j) => j.id.as_str(),
                Entry::Text(t) => t.id.as_str(),
            })
            .collect()
    }

    #[test]
    fn four_finished_latest_three_stable_tie_and_active_priority() {
        let mut files = FileView::default();
        // Deliberately neither oldest-first nor newest-first.
        files.replace_jobs(vec![
            job("old", 10, Phase::Completed),
            job("new", 90, Phase::Completed),
            job("tie-z", 70, Phase::Completed),
            job("tie-a", 70, Phase::Completed),
        ]);
        assert_eq!(ids(&files.rows(&[])[..3]), ["new", "tie-z", "tie-a"]);
        let texts = [TextRow {
            id: "new".into(),
            updated_at_ms: 91,
        }];
        let rows = files.rows(&texts);
        assert!(matches!(rows[0], Entry::Text(_)));
        assert!(matches!(rows[1], Entry::Job(j) if j.id == "new"));
        files.replace_jobs(vec![
            job("finished", 99, Phase::Completed),
            job("active-old", 1, Phase::Preparing),
            job("active-new", 2, Phase::Reconnecting),
        ]);
        assert_eq!(
            ids(&files.rows(&texts)),
            ["active-new", "active-old", "finished", "new"]
        );
    }

    #[test]
    fn producer_snapshot_supplies_recency_phase_and_retry_not_arrival_time() {
        let snap: TransferJobSnapshot = serde_json::from_value(serde_json::json!({
            "job_id":"transfer-4", "peer_id":"A", "direction":"Send", "phase":"Failed",
            "title":"example", "files_done":0, "files_total":1, "bytes_done":0, "bytes_total":10,
            "speed_bps":0.0, "can_retry":true, "can_cancel":false, "updated_at_ms":9001
        }))
        .unwrap();
        let row = JobRow::from(&snap);
        assert_eq!(row, job("transfer-4", 9001, Phase::Failed));
        assert!(!row.active());
    }

    #[test]
    fn hidden_failed_jobs_remain_hidden_until_retry_is_active_or_row_is_removed() {
        let mut files = FileView::default();
        let failed = job("id", 20, Phase::Failed);
        files.replace_jobs(vec![failed.clone()]);
        assert!(matches!(files.rows(&[])[0], Entry::Job(j) if j.can_retry));
        assert!(files.hide_finished("id"));
        files.replace_jobs(vec![failed.clone()]);
        assert!(files.rows(&[]).is_empty());
        files.replace_jobs(vec![job("id", 21, Phase::Transferring)]);
        assert!(!files.hide_finished("id"));
        assert_eq!(ids(&files.rows(&[])), ["id"]);
        files.replace_jobs(vec![failed.clone()]);
        assert!(files.hide_finished("id"));
        files.replace_jobs(vec![]);
        files.replace_jobs(vec![failed]);
        assert_eq!(ids(&files.rows(&[])), ["id"]);
    }
}
