import CoreMedia
import Foundation
import OSLog

/// Converts Annex B ranges to the untimed, display-immediately sample consumed by AVFoundation.
enum VideoSample {
    private static let log = Logger(subsystem: "com.rc.ios", category: "VideoSample")
    static func format(_ sets: [Data], _ hevc: Bool) -> CMVideoFormatDescription? {
        // VideoToolbox needs stable pointers to every set for the duration of the call.
        let buffers = sets.map { d -> UnsafeMutableBufferPointer<UInt8> in
            let b = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: d.count)
            _ = b.initialize(from: d)
            return b
        }
        defer { buffers.forEach { $0.deallocate() } }
        let pointers = buffers.map { UnsafePointer($0.baseAddress!) }
        let sizes = buffers.map { $0.count }
        var out: CMFormatDescription?
        let status: OSStatus
        if hevc {
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &out
            )
        } else {
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &out
            )
        }
        guard status == noErr else {
            log.error("CMVideoFormatDescriptionCreateFromParameterSets codec=\(hevc ? "HEVC" : "H264", privacy: .public) OSStatus=\(status)")
            return nil
        }
        return out
    }

    static func make(_ data: Data, ranges: [Range<Int>], format: CMVideoFormatDescription, key: Bool) -> CMSampleBuffer? {
        var size = 0
        for r in ranges {
            guard UInt32(exactly: r.count) != nil, size <= Int.max - 4 - r.count else { return nil }
            size += 4 + r.count
        }
        var block: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: size,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: size,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block
        )
        guard blockStatus == kCMBlockBufferNoErr, let block else {
            log.error("CMBlockBufferCreateWithMemoryBlock OSStatus=\(blockStatus)")
            return nil
        }
        let copied = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> OSStatus in
            // makeSample is called only with at least one nonempty NAL range in data.
            let base = raw.baseAddress!
            var offset = 0
            for r in ranges {
                var length = UInt32(r.count).bigEndian
                let header = withUnsafeBytes(of: &length) {
                    CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: offset, dataLength: 4)
                }
                guard header == noErr else { return header }
                let payload = CMBlockBufferReplaceDataBytes(with: base.advanced(by: r.lowerBound), blockBuffer: block,
                                                            offsetIntoDestination: offset + 4, dataLength: r.count)
                guard payload == noErr else { return payload }
                offset += 4 + r.count
            }
            return noErr
        }
        guard copied == noErr else {
            log.error("CMBlockBufferReplaceDataBytes OSStatus=\(copied)")
            return nil
        }

        var sample: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &size,
            sampleBufferOut: &sample
        )
        guard sampleStatus == noErr, let sample else {
            log.error("CMSampleBufferCreateReady OSStatus=\(sampleStatus)")
            return nil
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
            if !key {
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
                )
            }
        }
        return sample
    }
}
