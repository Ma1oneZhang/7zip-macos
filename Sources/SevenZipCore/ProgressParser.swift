import Foundation

/// Parses the progress output of `7zz -bsp1`.
///
/// 7-Zip redraws the same line using backspaces instead of newlines, e.g.
/// `  8% + big2.bin\u{08}\u{08}... 16% + big2.bin`. We keep a simulated
/// terminal line buffer and emit snapshots when the percentage changes or
/// when an item name is complete (just before it is erased again).
public struct ProgressParser: Sendable {
    private var line: [Character] = []
    private var lastPercent: Int?
    private var lastItem: String?
    private var isErasing = false

    public init() {}

    public mutating func feed(_ text: String) -> [ProgressUpdate] {
        var updates: [ProgressUpdate] = []
        for character in text {
            if character == "\r" || character == "\n" {
                if let parsed = parseCurrentLine(),
                   let percent = parsed.percent,
                   let item = parsed.item,
                   item != lastItem {
                    lastItem = item
                    updates.append(ProgressUpdate(percent: percent, item: item))
                }
                line.removeAll(keepingCapacity: true)
                lastPercent = nil
                lastItem = nil
                isErasing = false
                continue
            }

            if character == "\u{08}" {
                // The first backspace of a redraw cycle means the item name has
                // been fully written; capture it before it gets erased.
                if !isErasing {
                    isErasing = true
                    if let parsed = parseCurrentLine(),
                       let percent = parsed.percent,
                       let item = parsed.item,
                       !item.isEmpty,
                       item != lastItem {
                        lastItem = item
                        updates.append(ProgressUpdate(percent: percent, item: item))
                    }
                }
                if !line.isEmpty { line.removeLast() }
                continue
            }

            isErasing = false
            line.append(character)
            guard let parsed = parseCurrentLine() else { continue }
            if parsed.percent != lastPercent, let percent = parsed.percent {
                lastPercent = percent
                lastItem = parsed.item
                updates.append(ProgressUpdate(percent: percent, item: parsed.item))
            }
        }
        return updates
    }

    private func parseCurrentLine() -> ProgressUpdate? {
        let string = String(line)
        guard let percentIndex = string.firstIndex(of: "%") else { return nil }

        // The prefix must contain only the percentage number (possibly space padded).
        let prefix = string[..<percentIndex].trimmingCharacters(in: .whitespaces)
        guard !prefix.isEmpty, prefix.allSatisfy({ $0.isNumber }) else { return nil }
        guard let percent = Int(prefix), (0...100).contains(percent) else { return nil }

        var rest = String(string[string.index(after: percentIndex)...])
            .trimmingCharacters(in: .whitespaces)

        // Skip an optional leading number ("99% 1 + file") and marker ("+", "-").
        if let range = rest.range(of: #"^(?:\d+\s+)?[+\-]\s*"#, options: .regularExpression) {
            rest = String(rest[range.upperBound...])
        } else if let range = rest.range(of: #"^\d+\s+"#, options: .regularExpression) {
            rest = String(rest[range.upperBound...])
        }
        rest = rest.trimmingCharacters(in: .whitespaces)

        return ProgressUpdate(percent: percent, item: rest.isEmpty ? nil : rest)
    }
}

/// Feeds raw stdout chunks to a `ProgressParser` and forwards updates. Thread-safe.
public final class ProgressFeeder: @unchecked Sendable {
    private var parser = ProgressParser()
    private let lock = NSLock()
    private let onProgress: (@Sendable (ProgressUpdate) -> Void)?

    public init(onProgress: (@Sendable (ProgressUpdate) -> Void)?) {
        self.onProgress = onProgress
    }

    public func feed(_ chunk: String) {
        lock.lock()
        let updates = parser.feed(chunk)
        lock.unlock()
        guard !updates.isEmpty, let onProgress else { return }
        for update in updates {
            onProgress(update)
        }
    }
}
