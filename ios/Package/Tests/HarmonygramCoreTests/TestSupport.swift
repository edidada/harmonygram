/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

extension [UInt8] {
    /// Lowercase hex, the notation the shared vector file uses.
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
