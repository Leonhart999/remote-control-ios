use anyhow::{Context, Result, ensure};
use rc_proto::files::{Entry, MAX_ENTRIES, validate_relative_path};
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

#[derive(Clone, Debug)]
pub struct SourceEntry {
    pub entry: Entry,
    /// `None` for directory entries.
    pub local_path: Option<PathBuf>,
}

/// Scans files and folders (skipping symlinks) into a flat entry list preserving empty directories.
pub fn collect_sources(inputs: &[PathBuf]) -> Result<Vec<SourceEntry>> {
    ensure!(!inputs.is_empty(), "no files selected");
    let mut out = Vec::new();
    for root in inputs {
        let meta = std::fs::symlink_metadata(root)
            .with_context(|| format!("inspect {}", root.display()))?;
        if meta.file_type().is_symlink() {
            continue;
        }
        let base_name = root
            .file_name()
            .and_then(|s| s.to_str())
            .context("invalid root filename")?;
        validate_relative_path(base_name)?;
        if meta.is_file() {
            out.push(SourceEntry {
                entry: Entry {
                    relative: base_name.to_owned(),
                    size: meta.len(),
                    is_dir: false,
                },
                local_path: Some(root.clone()),
            });
        } else if meta.is_dir() {
            for item in WalkDir::new(root).follow_links(false) {
                let item = item?;
                if item.file_type().is_symlink() {
                    continue;
                }
                let rel = item.path().strip_prefix(root)?;
                let relative = if rel.as_os_str().is_empty() {
                    base_name.to_owned()
                } else {
                    let mut parts = vec![base_name.to_owned()];
                    for c in rel.components() {
                        let s = c.as_os_str().to_str().context("non-UTF8 path")?;
                        parts.push(s.to_owned());
                    }
                    parts.join("/")
                };
                validate_relative_path(&relative)?;
                if item.file_type().is_dir() {
                    out.push(SourceEntry {
                        entry: Entry { relative, size: 0, is_dir: true },
                        local_path: None,
                    });
                } else if item.file_type().is_file() {
                    let size = item.metadata()?.len();
                    out.push(SourceEntry {
                        entry: Entry { relative, size, is_dir: false },
                        local_path: Some(item.into_path()),
                    });
                }
                ensure!(out.len() <= MAX_ENTRIES, "too many files in batch");
            }
        }
    }
    ensure!(!out.is_empty(), "no transferable files found");
    Ok(out)
}

pub fn batch_title(entries: &[Entry]) -> String {
    if entries.is_empty() {
        return String::new();
    }
    let first_root = entries[0]
        .relative
        .split('/')
        .next()
        .unwrap_or(&entries[0].relative);
    let file_count = entries.iter().filter(|e| !e.is_dir).count();
    let all_same_root = entries
        .iter()
        .all(|e| e.relative.split('/').next() == Some(first_root));
    if all_same_root && (entries[0].is_dir || entries.len() == 1) {
        first_root.to_owned()
    } else if file_count <= 1 {
        first_root.to_owned()
    } else {
        format!("{first_root} 等 {file_count} 个文件")
    }
}

pub fn part_path(dest_root: &Path, batch_id: &[u8; 16], index: usize) -> PathBuf {
    let mut hex = String::with_capacity(8);
    for b in &batch_id[..4] {
        use std::fmt::Write;
        let _ = write!(&mut hex, "{b:02x}");
    }
    dest_root.join(format!(".{hex}.{index}.rcpart"))
}

pub fn join_validated(dest_root: &Path, relative: &str) -> Result<PathBuf> {
    let parts = validate_relative_path(relative)?;
    let mut p = dest_root.to_path_buf();
    for part in parts {
        p.push(part);
    }
    Ok(p)
}

/// Returns a non-colliding path under `dest_root` (appending ` (1)`, ` (2)`, ... before extension).
pub fn unique_target_path(dest_root: &Path, relative: &str) -> Result<PathBuf> {
    let base = join_validated(dest_root, relative)?;
    if !base.exists() {
        return Ok(base);
    }
    let parent = base.parent().unwrap_or(dest_root);
    let stem = base.file_stem().and_then(|s| s.to_str()).unwrap_or("file");
    let ext = base.extension().and_then(|s| s.to_str());
    for n in 1u32..10_000 {
        let name = match ext {
            Some(e) => format!("{stem} ({n}).{e}"),
            None => format!("{stem} ({n})"),
        };
        let cand = parent.join(name);
        if !cand.exists() {
            return Ok(cand);
        }
    }
    anyhow::bail!("too many colliding filenames for {relative}")
}
