pub mod discovery;
pub mod easytier_room;
pub mod frame;
pub mod net;
pub mod select;

pub use frame::read_msg;

pub use easytier_room::is_valid_peer_url;

#[cfg(all(test, has_local_stress_matrix))]
#[path = "../../../tools/stress/stress_matrix.rs"]
mod stress_matrix;
