//! Wire-free host for JVM adapter tests. Compile the production reducers, not a fake JNI engine.
#![allow(dead_code)]
extern crate self as rc_mobile;
#[path = "../../../../../../crates/rc-net/src/easytier_room.rs"]
mod room;
#[path = "../../../../../../crates/rc-mobile/src/input/virtual_kbm/mod.rs"]
pub mod virtual_kbm;
#[path = "../../../../../../crates/rc-mobile/src/input/gesture/mod.rs"]
mod gesture;
#[path = "../../../../../../crates/rc-mobile/src/input/keyboard/mod.rs"]
pub mod keyboard;
#[path = "../../../../../../crates/rc-mobile/src/input/gamepad/mod.rs"]
pub mod gamepad;
pub mod input { pub use crate::{gamepad, keyboard, virtual_kbm}; }
const RC_GAMEPAD_MASK_UNAVAILABLE: u8 = u8::MAX;
const RC_ERR_INVALID_ARG: i32 = -1;
const RC_ERR_REJECTED: i32 = -4;
const RC_IME_TAP_UP: u8 = 0;
#[path = "../../../../../../crates/rc-mobile-ffi/src/input.rs"]
mod native_input;
#[path = "../../../../../../crates/rc-mobile-ffi/src/editor.rs"]
mod editor;
#[path = "../../../../../../crates/rc-mobile-ffi/src/vkbm.rs"]
mod vkbm;

fn main() {
    use std::io::{self, BufRead};
    let mut drafts = editor::Drafts::default();
    let mut input = native_input::Input::default();
    for line in io::stdin().lock().lines().map_while(Result::ok) {
        let req: serde_json::Value = serde_json::from_str(&line).unwrap();
        let reply = match req["op"].as_str().unwrap() {
            "test_valid_room_uri" => serde_json::json!(room::is_valid_peer_url(req["uri"].as_str().unwrap())),
            "test_room_peer_lines" => {
                let peers = req["peers"].as_array().unwrap().iter().map(|s| s.as_str().unwrap());
                serde_json::json!(room::parse_peers(peers).ok().map(|v| v.iter().map(ToString::to_string).collect::<Vec<_>>()))
            }
            "test_decode_room_code" => serde_json::json!(room::decode_code(req["code"].as_str().unwrap()).is_ok()),
            "test_pinch" => {
                let v: gesture::View = serde_json::from_value(req["view"].clone()).unwrap();
                let pair = |key: &str| serde_json::from_value(req[key].clone()).unwrap();
                let mut result = (v.zoom, v.pan);
                v.pinch(pair("old"), pair("new"), req["old_lift"].as_f64().unwrap() as f32,
                    &mut |a| if let gesture::Action::Viewport { pan, zoom } = a { result = (zoom, pan) });
                serde_json::json!([result.0, result.1.x, result.1.y])
            }
            "test_ime_commit" => {
                let generation = req["generation"].as_u64().unwrap();
                match input.ime_edit(generation, keyboard::ImeEdit::Commit(req["text"].as_str().unwrap())) {
                    keyboard::ImeEffect::ChordText(s) => serde_json::json!({"op":"ime_chord_text","token":req["token"],"generation":generation,"text":s}),
                    keyboard::ImeEffect::Text { text, .. } => serde_json::json!({"text":text}),
                    keyboard::ImeEffect::None => serde_json::Value::Null,
                    _ => unreachable!(),
                }
            }
            "modifier_setup" | "modifier_action" | "ime_transition" =>
                input.command(serde_json::from_value(req).unwrap()),
            _ => drafts.command(Some(77), serde_json::from_value(req).unwrap()),
        };
        println!("{reply}");
    }
}
