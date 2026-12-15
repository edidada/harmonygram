/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
#if canImport(os)
import os
#endif

public enum LogLevel: String, CaseIterable, Sendable {
    case debug
    case info
    case warn
    case error

    var rank: Int {
        switch self {
        case .debug: return 10
        case .info: return 20
        case .warn: return 30
        case .error: return 40
        }
    }
}

public typealias LogSink = @Sendable (LogLevel, String, String) -> Void

/// Logging facade with an injected sink.
///
/// The core stays free of UIKit/OSLog specifics: the app installs a sink at
/// launch (`Logger.install`), tests install nothing and stay silent.
public enum Logger {
    private static let lock = NSLock()
    private static var sink: LogSink?
    private static var minimum: LogLevel = .info

    public static func install(minimum: LogLevel = .info, sink: @escaping LogSink) {
        lock.lock()
        defer { lock.unlock() }
        self.sink = sink
        self.minimum = minimum
    }

    public static func uninstall() {
        lock.lock()
        defer { lock.unlock() }
        sink = nil
    }

    public static func debug(_ tag: String, _ message: String) { write(.debug, tag, message) }
    public static func info(_ tag: String, _ message: String) { write(.info, tag, message) }
    public static func warn(_ tag: String, _ message: String) { write(.warn, tag, message) }
    public static func error(_ tag: String, _ message: String) { write(.error, tag, message) }

    private static func write(_ level: LogLevel, _ tag: String, _ message: String) {
        lock.lock()
        let current = sink
        let floor = minimum
        lock.unlock()
        guard let current, level.rank >= floor.rank else { return }
        current(level, tag, message)
    }
}

/// Ready-made sink writing to the unified logging system.
#if canImport(os)
public struct SystemLogSink {
    private static let subsystem = "dev.harmonygram.app"

    public static func make() -> LogSink {
        let logger = os.Logger(subsystem: subsystem, category: "app")
        return { level, tag, message in
            switch level {
            case .debug:
                logger.debug("\(tag, privacy: .public): \(message, privacy: .public)")
            case .info:
                logger.info("\(tag, privacy: .public): \(message, privacy: .public)")
            case .warn:
                logger.warning("\(tag, privacy: .public): \(message, privacy: .public)")
            case .error:
                logger.error("\(tag, privacy: .public): \(message, privacy: .public)")
            }
        }
    }
}
#endif
