/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// Attachment kinds. Raw values are wire values: append only, never renumber.
public enum MediaKind: UInt8, Sendable, CaseIterable {
    case photo = 1
    case document = 2
    case voice = 3
    case video = 4
}

/// Bit flags in the media header: which optional fields are present.
public enum MediaFlags {
    public static let dimensions: UInt8 = 1 << 0
    public static let duration: UInt8 = 1 << 1
    public static let thumbnail: UInt8 = 1 << 2
    public static let all: UInt8 = dimensions | duration | thumbnail
}

private let maxMimeLength = 128

/// Attachment descriptor. Bytes live on the file service; a message carries the
/// reference plus enough metadata to paint a bubble before the download lands.
public struct MessageMedia: Hashable, Sendable {
    public let kind: MediaKind
    public let fileId: UInt32
    public let size: UInt32
    public let mime: String
    public let width: UInt32?
    public let height: UInt32?
    public let durationMs: UInt32?
    public let thumbFileId: UInt32?

    public init(
        kind: MediaKind,
        fileId: UInt32,
        size: UInt32,
        mime: String,
        width: UInt32? = nil,
        height: UInt32? = nil,
        durationMs: UInt32? = nil,
        thumbFileId: UInt32? = nil
    ) throws {
        self.kind = kind
        self.fileId = fileId
        self.size = size
        self.mime = mime
        self.width = width
        self.height = height
        self.durationMs = durationMs
        self.thumbFileId = thumbFileId
        try validate()
    }

    /// Rejects anything the codec would otherwise turn into an unusable frame.
    public func validate() throws {
        guard fileId > 0 else {
            throw ProtocolError("invalid media file id \(fileId)")
        }
        guard mime.isEmpty == false, mime.count <= maxMimeLength else {
            throw ProtocolError("invalid media mime \"\(mime)\"")
        }
        guard (width == nil) == (height == nil) else {
            throw ProtocolError("media dimensions must be set or omitted together")
        }
        if let width, let height, width == 0 || height == 0 {
            throw ProtocolError("media dimensions must be positive")
        }
        if let thumbFileId, thumbFileId == 0 {
            throw ProtocolError("thumbnail file id must be positive")
        }
    }
}

/// Encodes the descriptor; the caller already wrote the message header.
public func writeMedia(_ writer: BytesWriter, _ media: MessageMedia) throws {
    try media.validate()
    var flags: UInt8 = 0
    if media.width != nil {
        flags |= MediaFlags.dimensions
    }
    if media.durationMs != nil {
        flags |= MediaFlags.duration
    }
    if media.thumbFileId != nil {
        flags |= MediaFlags.thumbnail
    }

    writer.u8(media.kind.rawValue).u8(flags).u32(media.fileId).u32(media.size).string(media.mime)
    if let width = media.width, let height = media.height {
        writer.u32(width).u32(height)
    }
    if let durationMs = media.durationMs {
        writer.u32(durationMs)
    }
    if let thumbFileId = media.thumbFileId {
        writer.u32(thumbFileId)
    }
}

/// Decodes a descriptor written by `writeMedia`.
public func readMedia(_ reader: BytesReader) throws -> MessageMedia {
    let kindValue = try reader.u8()
    guard let kind = MediaKind(rawValue: kindValue) else {
        throw ProtocolError("unknown media kind \(kindValue)")
    }
    let flags = try reader.u8()
    guard flags & ~MediaFlags.all == 0 else {
        throw ProtocolError("unknown media flag bits \(flags)")
    }

    let fileId = try reader.u32()
    let size = try reader.u32()
    let mime = try reader.string()

    var width: UInt32?
    var height: UInt32?
    var durationMs: UInt32?
    var thumbFileId: UInt32?

    if flags & MediaFlags.dimensions != 0 {
        width = try reader.u32()
        height = try reader.u32()
    }
    if flags & MediaFlags.duration != 0 {
        durationMs = try reader.u32()
    }
    if flags & MediaFlags.thumbnail != 0 {
        thumbFileId = try reader.u32()
    }

    return try MessageMedia(
        kind: kind,
        fileId: fileId,
        size: size,
        mime: mime,
        width: width,
        height: height,
        durationMs: durationMs,
        thumbFileId: thumbFileId
    )
}

/// One-line chat-list preview for an attachment.
public func describeMedia(_ media: MessageMedia) -> String {
    switch media.kind {
    case .photo: return "[照片]"
    case .video: return "[视频]"
    case .voice: return "[语音]"
    case .document: return "[文件] \(media.mime)"
    }
}

/// Human readable byte count. Mirrors `formatBytes` in the ArkTS core.
public func formatBytes(_ size: UInt32) -> String {
    if size < 1024 {
        return "\(size) B"
    }
    let units = ["KB", "MB", "GB", "TB"]
    var value = Double(size) / 1024
    var unit = 0
    while value >= 1024 && unit < units.count - 1 {
        value /= 1024
        unit += 1
    }
    let rounded = value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    return "\(rounded) \(units[unit])"
}

/// `m:ss` duration label for voice and video bubbles.
public func formatDuration(_ durationMs: UInt32) -> String {
    let totalSeconds = Int((Double(durationMs) / 1000).rounded())
    let minutes = totalSeconds / 60
    let seconds = totalSeconds % 60
    return "\(minutes):\(seconds < 10 ? "0" : "")\(seconds)"
}