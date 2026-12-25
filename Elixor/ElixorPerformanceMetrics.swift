import Foundation
import os

/// Lightweight, privacy-safe performance telemetry for local app operations.
/// No titles, prompts, profile identifiers, or user content are recorded.
enum ElixorPerformanceMetrics {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.elixor.app",
        category: "Performance"
    )

    static func record(
        _ operation: String,
        elapsedNanoseconds: UInt64,
        itemCount: Int,
        payloadBytes: Int
    ) {
        let milliseconds = Double(elapsedNanoseconds) / 1_000_000
        logger.info(
            "PERF operation=\(operation, privacy: .public) duration_ms=\(milliseconds, format: .fixed(precision: 2)) items=\(itemCount) payload_bytes=\(payloadBytes)"
        )
    }
}
