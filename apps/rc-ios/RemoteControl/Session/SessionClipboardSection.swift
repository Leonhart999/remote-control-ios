import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private enum ClipboardTransferError: Error {
    case empty
    case unsupportedImage
}

/// Transferable wrapper for iOS 16+ `PasteButton` so both plain text and images can be sent
/// directly to the host without triggering an iOS paste confirmation alert.
struct ClipboardTransferItem: Transferable {
    let payload: ClipboardPayload

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .utf8PlainText) { data in
            let text = String(decoding: data, as: UTF8.self)
            guard !text.isEmpty else { throw ClipboardTransferError.empty }
            return ClipboardTransferItem(payload: .text(text))
        }
        DataRepresentation(importedContentType: .plainText) { data in
            let text = String(decoding: data, as: UTF8.self)
            guard !text.isEmpty else { throw ClipboardTransferError.empty }
            return ClipboardTransferItem(payload: .text(text))
        }
        DataRepresentation(importedContentType: .png) { data in
            guard let png = ClipboardBridge.normalizeImageDataToPng(data) else {
                throw ClipboardTransferError.unsupportedImage
            }
            return ClipboardTransferItem(payload: .png(png))
        }
        DataRepresentation(importedContentType: .image) { data in
            guard let png = ClipboardBridge.normalizeImageDataToPng(data) else {
                throw ClipboardTransferError.unsupportedImage
            }
            return ClipboardTransferItem(payload: .png(png))
        }
    }
}
