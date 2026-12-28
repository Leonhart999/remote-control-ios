//! Borrowed Annex-B NAL payloads. The same iterator serves native decoders
//! needing length-prefixed samples and decoders needing separate parameter sets.

#[derive(Debug, Copy, Clone, Eq, PartialEq)]
pub enum Codec {
    H264,
    Hevc,
}

#[derive(Debug, Copy, Clone, Eq, PartialEq)]
pub enum Kind {
    Vps,
    Sps,
    Pps,
    Idr,
    OtherRandomAccess,
    Delimiter,
    Other,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Nal<'a> {
    pub kind: Kind,
    /// Includes the codec header, but no start code or trailing_zero_8bits.
    pub bytes: &'a [u8],
}

fn start_code(bytes: &[u8]) -> Option<usize> {
    bytes.windows(3).position(|w| w == [0, 0, 1])
}

pub fn units(codec: Codec, bytes: &[u8]) -> impl Iterator<Item = Nal<'_>> {
    let mut rest = start_code(bytes).map(|i| &bytes[i + 3..]);
    std::iter::from_fn(move || {
        loop {
            let tail = rest.take()?;
            let payload = if let Some(i) = start_code(tail) {
                rest = Some(&tail[i + 3..]);
                &tail[..i]
            } else {
                tail
            };
            let Some(end) = payload.iter().rposition(|&b| b != 0) else {
                continue;
            };
            let bytes = &payload[..=end];
            if bytes[0] & 0x80 != 0 {
                continue;
            } // forbidden_zero_bit
            let kind = match codec {
                Codec::H264 => match bytes[0] & 31 {
                    5 => Kind::Idr,
                    7 => Kind::Sps,
                    8 => Kind::Pps,
                    9 => Kind::Delimiter,
                    _ => Kind::Other,
                },
                Codec::Hevc => {
                    if bytes.len() < 2 || bytes[1] & 7 == 0 {
                        continue;
                    } // temporal_id_plus1
                    match (bytes[0] >> 1) & 63 {
                        19 | 20 => Kind::Idr,
                        16..=18 | 21 => Kind::OtherRandomAccess,
                        32 => Kind::Vps,
                        33 => Kind::Sps,
                        34 => Kind::Pps,
                        35 => Kind::Delimiter,
                        _ => Kind::Other,
                    }
                }
            };
            return Some(Nal { kind, bytes });
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mixed_start_codes_padding_empty_units_and_emulation_prevention() {
        let bytes = [
            9, 0, 0, 0, 1, 0, 0, 1, 0x67, 42, 0, 0, 0, 0, 1, 0x68, 41, 0, 0, 1, 9, 0xf0, 0, 0, 1,
            0x65, 0, 0, 3, 1, 2, 0, 0,
        ];
        assert_eq!(units(Codec::H264, &bytes).collect::<Vec<_>>(), [
            Nal { kind: Kind::Sps, bytes: &[0x67, 42] },
            Nal { kind: Kind::Pps, bytes: &[0x68, 41] },
            Nal { kind: Kind::Delimiter, bytes: &[9, 0xf0] },
            Nal { kind: Kind::Idr, bytes: &[0x65, 0, 0, 3, 1, 2] },
        ]);
    }

    #[test]
    fn hevc_config_across_packets_and_cra_is_not_idr() {
        let first = [0, 0, 1, 68, 1, 10, 0, 0, 1, 64, 1, 20];
        let next = [
            0, 0, 1, 66, 1, 30, 0, 0, 1, 68, 1, 11, 0, 0, 1, 38, 1, 0, 0, 1, 40, 1, 0, 0, 1, 42, 1,
        ];
        assert_eq!(units(Codec::Hevc, &first).chain(units(Codec::Hevc, &next)).collect::<Vec<_>>(), [
            Nal { kind: Kind::Pps, bytes: &[68, 1, 10] }, Nal { kind: Kind::Vps, bytes: &[64, 1, 20] },
            Nal { kind: Kind::Sps, bytes: &[66, 1, 30] }, Nal { kind: Kind::Pps, bytes: &[68, 1, 11] },
            Nal { kind: Kind::Idr, bytes: &[38, 1] }, Nal { kind: Kind::Idr, bytes: &[40, 1] },
            Nal { kind: Kind::OtherRandomAccess, bytes: &[42, 1] },
        ]);
    }

    // One real 32x32 black picture per encoder (libx264/libx265). The config
    // and IDR without any SEI independently decode to 1,024 zero luma bytes.
    #[test]
    fn native_encoder_samples_keep_every_decoder_byte() {
        let fixtures: &[(Codec, &[&[u8]])] = &[
            (Codec::H264, &[b"\x67\x42\xc0\x0a\xda\x25\xb0\x11\x00\x00\x03\x00\x01\x00\x00\x03\x00\x02\x0f\x12\x26\xa0", b"\x68\xce\x0f\xc8", b"\x65\x88\x84\x3a\x26\x28\x00\x09\x02\xc9\xd7\x5e"]),
            (Codec::Hevc, &[b"\x40\x01\x0c\x01\xff\xff\x01\x60\x00\x00\x03\x00\x90\x00\x00\x03\x00\x00\x03\x00\x1e\x95\x94\x09", b"\x42\x01\x01\x01\x60\x00\x00\x03\x00\x90\x00\x00\x03\x00\x00\x03\x00\x1e\xa0\x42\x08\x59\x65\x65\x4a\x4c\x2f\x01\x68\x08\x00\x00\x03\x00\x08\x00\x00\x03\x00\x08\x40", b"\x44\x01\xc0\x73\xc0\x89", b"\x28\x01\xac\x4e\xd7\x1f\xff\xf5\xdf\xf8"]),
        ];
        for &(codec, nals) in fixtures {
            let mut annex = Vec::new();
            for nal in nals {
                annex.extend_from_slice(&[0, 0, 0, 1]);
                annex.extend_from_slice(nal);
            }
            let parsed: Vec<_> = units(codec, &annex).collect();
            assert_eq!(parsed.iter().map(|nal| nal.bytes).collect::<Vec<_>>(), nals);
            let kinds: &[Kind] = match codec {
                Codec::H264 => &[Kind::Sps, Kind::Pps, Kind::Idr],
                Codec::Hevc => &[Kind::Vps, Kind::Sps, Kind::Pps, Kind::Idr],
            };
            assert_eq!(parsed.iter().map(|nal| nal.kind).collect::<Vec<_>>(), kinds);
        }
    }

    #[test]
    fn truncated_or_invalid_headers_never_produce_config_or_idr() {
        for b in [
            &[][..],
            &[0, 0],
            &[1, 38, 1],
            &[0, 0, 1],
            &[0, 0, 1, 38],
            &[0, 0, 1, 38, 8],
            &[0, 0, 1, 0xff, 1],
        ] {
            assert_eq!(units(Codec::Hevc, b).count(), 0);
        }
    }
}
