import Testing
@testable import SevenZipCore

@Suite("Progress parser")
struct ProgressParserTests {

    @Test func parsesBackspaceRedrawProgress() {
        var parser = ProgressParser()
        let chunk = "  0%\u{08}\u{08}\u{08}\u{08}    \u{08}\u{08}\u{08}\u{08}  8% + big2.bin"
            + String(repeating: "\u{08}", count: 15) + "               "
            + String(repeating: "\u{08}", count: 15)
            + " 16% + big2.bin"
            + String(repeating: "\u{08}", count: 15) + "               "
            + String(repeating: "\u{08}", count: 15)
            + " 99% 1 + other.dat"
            + String(repeating: "\u{08}", count: 15)
        let updates = parser.feed(chunk)

        let percents = updates.compactMap(\.percent)
        #expect(percents == [0, 8, 8, 16, 16, 99, 99])
        #expect(updates[0].item == nil)
        #expect(updates[1].item == nil)
        #expect(updates[2].item == "big2.bin")
        #expect(updates[4].item == "big2.bin")
        #expect(updates[6].item == "other.dat")
    }

    @Test func parsesNewlineTerminatedProgress() {
        var parser = ProgressParser()
        let updates = parser.feed(" 42% - folder/file.txt\n")
        #expect(updates.last == ProgressUpdate(percent: 42, item: "folder/file.txt"))
    }

    @Test func ignoresUnrelatedOutput() {
        var parser = ProgressParser()
        let updates = parser.feed("""
        7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov
        Scanning the drive:
        Size:       12582912
        Compressed: 12583060
        64-bit arm64 7 threads
        Everything is Ok
        """)
        #expect(updates.isEmpty)
    }

    @Test func handlesChunkBoundaries() {
        var parser = ProgressParser()
        var updates: [ProgressUpdate] = []
        updates += parser.feed("  4")
        updates += parser.feed("5% + fil")
        updates += parser.feed("e with spaces.txt\u{08}")
        #expect(updates.last == ProgressUpdate(percent: 45, item: "file with spaces.txt"))
    }
}
