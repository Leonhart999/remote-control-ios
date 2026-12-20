//! Standalone HarmonyOS / host hot-path stress benchmark for `rc-stream` (FEC + shard
//! reassembly) and `rc-audio` (Opus 48 kHz stereo decode + PCM24 decode + gain ramp).

use std::time::{Duration, Instant};

use rc_audio::{Decoder as OpusDecoder, FRAME_SAMPLES, SAMPLE_RATE, apply_gain_ramp, decode_pcm24, encode_pcm24};
use rc_stream::fec::{Assembler, FrameEncoder};

fn pct(vals: &mut [f64], p: f64) -> f64 {
    if vals.len() == 0 {
        return 0.0;
    }
    vals.sort_by(|x, y| f64::total_cmp(x, y));
    let idx = ((vals.len() as f64) * p) as usize;
    vals[idx.min(vals.len() - 1)]
}

fn main() {
    // 1. Video FEC Encode + 20% Packet-Loss Reed-Solomon Recovery (1080p60 ~48 KB/frame)
    let frames = 200u32;
    let frame_bytes = 48 * 1024;
    let mut payload = vec![0u8; frame_bytes];
    for (i, b) in payload.iter_mut().enumerate() {
        *b = ((i.wrapping_mul(31) ^ (i >> 3)) & 0xFF) as u8;
    }

    let mut enc = FrameEncoder::new();
    let mut asm = Assembler::new(Duration::from_millis(80));
    let mut enc_us = Vec::with_capacity(frames as usize);
    let mut rec_us = Vec::with_capacity(frames as usize);
    let mut recovered_frames = 0u32;
    let mut total_bytes = 0usize;

    let t0 = Instant::now();
    for f in 1..=frames {
        let e0 = Instant::now();
        let encoded = enc.encode_frame_parts(f, &[], &payload, 1360, 25, 4);
        let e1 = Instant::now();
        enc_us.push(e1.duration_since(e0).as_secs_f64() * 1e6);

        let shards: Vec<&[u8]> = encoded.iter().collect();
        // Drop 6 data shards (indices 2..8) to force Reed-Solomon recovery on every frame.
        let r0 = Instant::now();
        let now = Instant::now();
        for (idx, shard) in shards.iter().enumerate() {
            if (2..8).contains(&idx) {
                continue;
            }
            if let Some(done) = asm.push(shard, now) {
                if done.recovered {
                    recovered_frames += 1;
                }
                let raw = done.data;
                total_bytes += raw.len();
                let _pooled = asm.pooled_data(raw);
                break;
            }
        }
        let r1 = Instant::now();
        rec_us.push(r1.duration_since(r0).as_secs_f64() * 1e6);
    }
    let fec_wall = t0.elapsed().as_secs_f64();
    let mbps = (total_bytes as f64 * 8.0) / (fec_wall * 1e6);
    println!(
        "[FEC_RS_RECOVERY] frames={} recovered={} throughput={:.1}Mbps fps={:.1} enc_p50={:.1}us rec_p50={:.1}us rec_p99={:.1}us wall={:.3}s",
        frames,
        recovered_frames,
        mbps,
        frames as f64 / fec_wall,
        pct(&mut enc_us, 0.50),
        pct(&mut rec_us, 0.50),
        pct(&mut rec_us, 0.99),
        fec_wall,
    );

    // 2. Opus 48 kHz Stereo Decode (500 x 20ms = 10s of audio)
    let opus_frames = 500usize;
    let mut opus_dec = OpusDecoder::new(2).expect("opus init");
    let mut pcm_out = vec![0.0f32; FRAME_SAMPLES * 2];
    let mut opus_us = Vec::with_capacity(opus_frames);
    let mut gain = 0.5f32;
    let o0 = Instant::now();
    for _ in 0..opus_frames {
        let f0 = Instant::now();
        let n = opus_dec.decode_plc(&mut pcm_out).expect("opus plc");
        apply_gain_ramp(&mut pcm_out[..n * 2], 2, SAMPLE_RATE, &mut gain, 0.85);
        opus_us.push(f0.elapsed().as_secs_f64() * 1e6);
    }
    let opus_wall = o0.elapsed().as_secs_f64();
    println!(
        "[OPUS_48K_STEREO] frames={} fps={:.1} p50={:.1}us p99={:.1}us realtime_x={:.1}x wall={:.3}s",
        opus_frames,
        opus_frames as f64 / opus_wall,
        pct(&mut opus_us, 0.50),
        pct(&mut opus_us, 0.99),
        (opus_frames as f64 * 0.02) / opus_wall,
        opus_wall,
    );

    // 3. PCM24 Lossless Decode + Gain Ramp (1000 x 20ms stereo)
    let pcm24_frames = 1000usize;
    let src: Vec<f32> = (0..FRAME_SAMPLES * 2)
        .map(|i| ((i as f32) * 0.01).sin() * 0.7)
        .collect();
    let mut packed = Vec::new();
    encode_pcm24(&src, &mut packed);
    let mut decoded = Vec::new();
    let p0 = Instant::now();
    for _ in 0..pcm24_frames {
        decode_pcm24(&packed, &mut decoded);
        apply_gain_ramp(&mut decoded, 2, SAMPLE_RATE, &mut gain, 0.9);
    }
    let p_wall = p0.elapsed().as_secs_f64();
    println!(
        "[PCM24_STEREO] frames={} fps={:.1} avg={:.1}us wall={:.3}s",
        pcm24_frames,
        pcm24_frames as f64 / p_wall,
        (p_wall * 1e6) / pcm24_frames as f64,
        p_wall,
    );
}
