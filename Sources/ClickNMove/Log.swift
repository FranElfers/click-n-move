import os

/// Unified logging; read with `log stream --predicate 'subsystem == "dev.franelfers.ClickNMove"'`.
enum Log {
    private static let subsystem = "dev.franelfers.ClickNMove"
    static let app = Logger(subsystem: subsystem, category: "app")
}

#if DEBUG
extension Log {
    static let sim = Logger(subsystem: "dev.franelfers.ClickNMove", category: "sim")
}
#endif
