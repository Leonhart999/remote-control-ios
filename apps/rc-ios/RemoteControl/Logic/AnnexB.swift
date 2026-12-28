import Foundation

/// Annex B (start-code delimited) H.264 / HEVC parsing for VideoToolbox, which wants
/// parameter sets separately and NAL units with 4-byte big-endian length prefixes.
enum AnnexB {
    /// Byte ranges of the NAL units in `data`, start codes removed.
    static func nalRanges(_ data: Data) -> [Range<Int>] {
        let n = data.count
        guard n >= 4 else { return [] }
        var starts: [(code: Int, payload: Int)] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let p = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var i = 0
            while i + 2 < n {
                if p[i + 2] > 1 {
                    i += 3
                } else if p[i] == 0, p[i + 1] == 0, p[i + 2] == 1 {
                    starts.append((i, i + 3))
                    i += 3
                } else {
                    i += 1
                }
            }
        }
        var out: [Range<Int>] = []
        out.reserveCapacity(starts.count)
        for (k, s) in starts.enumerated() {
            var end = k + 1 < starts.count ? starts[k + 1].code : n
            // Zero bytes before the next start code belong to it (4-byte start codes,
            // trailing_zero_8bits), not to this NAL.
            while end > s.payload, data[data.startIndex + end - 1] == 0 {
                end -= 1
            }
            if end > s.payload {
                out.append(s.payload..<end)
            }
        }
        return out
    }

    static func nalType(_ firstByte: UInt8, hevc: Bool) -> UInt8 {
        hevc ? (firstByte >> 1) & 0x3F : firstByte & 0x1F
    }

    /// H.264 SPS / PPS, HEVC VPS / SPS / PPS.
    static func isParameterSet(_ type: UInt8, hevc: Bool) -> Bool {
        hevc ? (type >= 32 && type <= 34) : (type == 7 || type == 8)
    }

    /// Ranges stay relative to the start of the access unit, including for Data slices.
    struct AccessUnit {
        var sets: [UInt8: [Data]] = [:]
        var samples: [Range<Int>] = []
    }

    static func accessUnit(_ data: Data, hevc: Bool) -> AccessUnit? {
        var unit = AccessUnit()
        let base = data.startIndex
        for range in nalRanges(data) {
            let first = base + range.lowerBound
            guard data[first] & 0x80 == 0,
                  !hevc || (range.count >= 2 && data[first + 1] & 7 != 0) else { return nil }
            let type = nalType(data[first], hevc: hevc)
            if isParameterSet(type, hevc: hevc) {
                let nal = data.subdata(in: first..<(base + range.upperBound))
                var list = unit.sets[type] ?? []
                if !list.contains(nal) { list.append(nal) }
                unit.sets[type] = list
            } else if !(hevc ? (type == 35 || type == 38) : (type == 9 || type == 12)) {
                unit.samples.append(range)
            }
        }
        return unit
    }
}
