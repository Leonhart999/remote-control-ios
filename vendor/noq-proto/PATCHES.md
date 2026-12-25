# noq-proto 1.4.0 Patches

Vendored copy of crates.io `noq-proto` 1.4.0 (excluding `.cargo-ok`, `.cargo_vcs_info.json`, and `Cargo.lock`), wired via root `Cargo.toml` `[patch.crates-io]`.

Minimal targeted fixes are applied in `src/congestion/bbr3/mod.rs` and `src/connection/`:

| Location | Change | Rationale |
|---|---|---|
| `Bbr3::on_end_acks` (`app_limited` re-arm, 1 LOC) | Change `else if app_limited` to `if app_limited` after clearing `self.app_limited = 0`. | When `self.delivered > self.app_limited` while the connection is still `app_limited == true`, `else if` skipped re-arming `self.app_limited`, marking the next idle-screen packet `is_app_limited = false` and letting 0.1–0.2 Mbps idle samples decay `max_bw` under zero loss. |
| `Bbr3::on_congestion_event` (`is_persistent_congestion` branch, +15 LOC) | On RFC 9002 persistent congestion only, reset `min_rtt`, `min_rtt_stamp`, `probe_rtt_min_delay`, `probe_rtt_min_stamp`, `probe_rtt_expired`, short-term/long-term bounds (`reset_short_term_model()`, `inflight_longterm`), `loss_in_round`, `max_bw`/`bw`/`max_bw_filter`, `full_bw_reached`/`reset_full_bw()`, call `enter_startup()`, and restore initial Startup `pacing_rate`. | Stock `noq-proto` only collapses `cwnd = min_pipe_cwnd` on persistent congestion while retaining stale `min_rtt` and lowered short-term/long-term bounds for up to 10s, causing multi-second crawls after 3s+ link blackouts or path shifts. |
| `Bbr3::metrics` (`bandwidth_estimate`) | Report `(self.bw > 0.0).then_some((self.bw * 8.0).round() as u64)` directly without `probe_gain` inflation. | `self.bw` is BBRv3's effective pacing bandwidth `min(max_bw, bw_shortterm)`. Reporting it directly avoids overdriving the pacer under loss or inflating encoder targets during `ProbeBw::Up`. |
| `Bbr3Config` / `Bbr3` (`loss_thresh`, `probe_wait`, per-round loss ratio gating) | Expose configurable `loss_thresh` and `probe_wait` on `Bbr3Config` (defaulting to stock values); when `loss_thresh > LOSS_THRESH`, gate `adapt_lower_bounds_from_congestion` on per-round loss ratio `loss_round_lost / (round_delivered + loss_round_lost) > loss_thresh`. | Allows lossy wireless/WAN real-time streams to tolerate non-congestive random/burst-2 loss up to the configured threshold and tune probe cadence without changing default BBRv3 behavior. |
| `PendingStreamsQueue::peek`, `StreamsState::write_stream_frames`, `Connection::populate_packet` (~15 LOC) | Add `peek()` on `PendingStreamsQueue` and `min_priority: Option<i32>` filtering to `write_stream_frames`; in `populate_packet`, emit `STREAM` frames with `Some(1)` (`priority > 0`) before `DATAGRAM` and drain remaining `priority <= 0` streams with `None` after `DATAGRAM`. | Prevents full-MTU video/audio datagram bursts from starving high-priority control-plane streams (E2E-8) while keeping normal/low-priority streams behind datagrams. |
| `MAX_PTO_FAST_INTERVAL` & `Connection::pto_time_and_space` | Lower `MAX_PTO_FAST_INTERVAL` to `250ms` and cap PTO backoff duration at `max_interval.max(path.rtt.get().max(TIMER_GRANULARITY))` (advancing from `now` if `last_ack_eliciting + duration <= now`) instead of accumulating `+ max_interval` per `pto_count` or letting `pto_base` raise the cap. | Prevents tail-loss probe spacing from growing to 700ms+ during hard blackouts and stops transient `4*rttvar` spikes from silencing PTO for seconds while `ProbeRTT` holds `cwnd` at `min_pipe_cwnd`, while guaranteeing strict forward timer progression. |
| `Bbr3::get_inflight`, `Bbr3::update_max_inflight`, `max_bw_filter`, `Bbr3::check_probe_rtt_done` | Pass `self.bw` instead of `self.max_bw` to `bdp_multiple` (`draft-ietf-ccwg-bbr-05` §5.6.4.2); initialize `max_bw_filter` with `MAX_BW_FILTER_LEN - 1` so `MaxFilter`'s strict `dt > window` evicts after 2 cycles (§2.10/§5.5.6); promote drained `probe_rtt_min_delay` to `min_rtt` on `check_probe_rtt_done` exit. | Eliminates 3-cycle stale `max_bw` retention, keeps BDP aligned with `bw_shortterm` during bandwidth cliffs, and lets `ProbeRTT` exit adopt verified drained RTT increases without single-sample heuristics. |

## Verification on Upgrade

1. Re-copy upstream `noq-proto`, re-apply the seven hunks above plus the unit tests in `src/congestion/bbr3/mod.rs` and `src/tests/mod.rs`.
2. Run:
   - `cargo check -p noq-proto -p rc-net`
   - `cargo test --manifest-path vendor/noq-proto/Cargo.toml --lib congestion::bbr3`
   - `cargo test --manifest-path vendor/noq-proto/Cargo.toml --lib stream_priority_relative_to_datagrams`
