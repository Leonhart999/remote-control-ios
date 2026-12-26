//! Per-session keyboard policy. Adapters own native buffers, focus and I/O; only
//! feed events from the current, input-enabled session. No text is retained.
#![forbid(unsafe_code)]

mod auto_ime;
mod modifiers;

pub use auto_ime::*;
pub use modifiers::*;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MorphImeMode {
    #[default]
    None,
    Direct,
    Draft,
}

#[derive(Clone, Copy, Debug, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ImeIntent {
    Hide,
    ToggleDirect,
    OpenDirect,
    FocusDraft,
}

/// Report preedit even for a single ASCII letter with a held modifier. Commit
/// carries only finalized native text, not the widget's preview/sentinel buffer.
pub enum ImeEdit<'a> {
    Preedit(&'a str),
    CancelComposition,
    Commit(&'a str),
    Backspace,
    Enter,
    /// Explicit Send in the draft editor, never a direct-input widget snapshot.
    SendDraft {
        committed: &'a str,
        enter: bool,
    },
}

#[derive(Debug, PartialEq, Eq)]
pub enum ImeEffect<'a> {
    None,
    Text { text: &'a str, enter: bool },
    ChordText(&'a str),
    Backspace,
    Enter,
}

#[derive(Debug, Default)]
pub struct MorphIme {
    mode: MorphImeMode,
    generation: u64,
    composing: bool,
}

impl MorphIme {
    pub fn mode(&self) -> MorphImeMode {
        self.mode
    }

    /// Capture the returned generation when binding native editor callbacks.
    pub fn transition(&mut self, intent: ImeIntent) -> u64 {
        use MorphImeMode::*;
        let next = match intent {
            ImeIntent::Hide => None,
            ImeIntent::ToggleDirect if self.mode == Direct => None,
            ImeIntent::ToggleDirect | ImeIntent::OpenDirect => Direct,
            ImeIntent::FocusDraft => Draft,
        };
        if next != self.mode {
            self.generation += 1;
            self.mode = next;
            self.composing = false;
        }
        self.generation
    }

    pub fn edit<'a>(
        &mut self,
        generation: u64,
        event: ImeEdit<'a>,
        modified: bool,
    ) -> ImeEffect<'a> {
        use ImeEffect::*;
        if generation != self.generation || self.mode == MorphImeMode::None {
            return None;
        }
        match event {
            ImeEdit::Preedit(_) => self.composing = true,
            ImeEdit::CancelComposition => self.composing = false,
            ImeEdit::Commit(text) => {
                self.composing = false;
                let text = text.trim_end_matches(['\r', '\n']);
                if self.mode == MorphImeMode::Direct && !text.is_empty() {
                    // A multiline paste is a text commit, not an ASCII shortcut.
                    return if modified && !text.contains(['\r', '\n', '\t']) {
                        ChordText(text)
                    } else {
                        Text { text, enter: false }
                    };
                }
            }
            _ if self.composing => {}
            ImeEdit::Enter if self.mode == MorphImeMode::Direct => return Enter,
            ImeEdit::Backspace if self.mode == MorphImeMode::Direct => return Backspace,
            ImeEdit::SendDraft { committed, enter } if self.mode == MorphImeMode::Draft => {
                if !committed.is_empty() {
                    return Text {
                        text: committed,
                        enter,
                    };
                }
                if enter {
                    return Enter;
                }
            }
            _ => {}
        }
        None
    }
}

/// Flush printable runs as UTF-8 and route editor controls explicitly. Without the
/// Send+Enter action a commit must never synthesize a bare Enter.
pub fn send_committed(
    text: &str, enter: bool, shift_down: bool,
    mut send_text: impl FnMut(&str) -> bool, mut key: impl FnMut(u16, bool) -> bool,
) -> bool {
    let body = if enter { text } else { text.trim_end_matches(['\r', '\n']) };
    for chunk in body.split_inclusive(['\r', '\n', '\t']) {
        let run = chunk.trim_end_matches(['\r', '\n', '\t']);
        if !run.is_empty() && !send_text(run) { return false; }
        let special = &chunk[run.len()..];
        let scan = match special {
            "\n" => 0x1c,
            "\t" => 0x0f,
            _ => continue,
        };
        let wrap = special == "\n" && !enter && !shift_down;
        if wrap && !key(0x2a, true) { return false; }
        let ok = key(scan, true) && key(scan, false);
        if wrap && !key(0x2a, false) || !ok { return false; }
    }
    !enter || (key(0x1c, true) && key(0x1c, false))
}

#[cfg(test)]
mod tests;
