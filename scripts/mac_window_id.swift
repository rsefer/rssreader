// Prints the CGWindowID of the largest on-screen window owned by the given process ID.
// Usage: swift scripts/mac_window_id.swift <pid>
import CoreGraphics
import Foundation

guard CommandLine.arguments.count > 1, let pid = Int32(CommandLine.arguments[1]),
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}

let best = windows
    .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid }
    .max { area($0) < area($1) }

func area(_ window: [String: Any]) -> Double {
    guard let bounds = window[kCGWindowBounds as String] as? [String: Double] else { return 0 }
    return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
}

guard let number = best?[kCGWindowNumber as String] as? Int else { exit(1) }
print(number)
