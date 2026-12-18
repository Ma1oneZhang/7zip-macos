import Testing
import Foundation
@testable import SevenZipCore

@Suite("Engine integration (uses bundled 7zz)")
struct EngineIntegrationTests {

    private struct Context {
        let engine: SevenZipEngine
        let tempDir: URL

        func cleanup() {
            try? FileManager.default.removeItem(at: tempDir)
        }

        func makeSourceTree() throws -> URL {
            let src = tempDir.appendingPathComponent("src", isDirectory: true)
            let sub = src.appendingPathComponent("sub", isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            try "hello world\n".write(to: src.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
            try "second file\n".write(to: sub.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
            try "third\n".write(to: sub.appendingPathComponent("c.txt"), atomically: true, encoding: .utf8)
            return src
        }
    }

    private func withContext(_ body: (Context) async throws -> Void) async throws {
        guard let executable = SevenZipEngine.locate() else {
            // Engine is bundled in Vendor/ during development; skip silently if absent.
            return
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SevenZipCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let context = Context(engine: SevenZipEngine(executableURL: executable), tempDir: dir)
        defer { context.cleanup() }
        try await body(context)
    }

    @Test func detectsEngineVersion() async throws {
        try await withContext { ctx in
            let info = await ctx.engine.fetchInfo()
            #expect(info.version != nil)
            #expect(SevenZipEngine.parseVersion(from: "7-Zip (z) 26.06 (arm64) : Copyright") == "26.06")
            #expect(SevenZipEngine.parseVersion(from: "nothing here") == nil)
        }
    }

    @Test func createListExtractTestAddDeleteRoundTrip() async throws {
        try await withContext { ctx in
            let src = try ctx.makeSourceTree()
            let archive = ctx.tempDir.appendingPathComponent("test.7z")

            var options = CreateOptions()
            options.format = .sevenZip
            options.level = .fast
            options.method = .lzma2

            let createResult = try await ctx.engine.create(
                archive: archive,
                sources: [src.appendingPathComponent("a.txt"), src.appendingPathComponent("sub")],
                options: options
            )
            #expect(createResult.exitCode == 0)
            #expect(FileManager.default.fileExists(atPath: archive.path))

            let listing = try await ctx.engine.list(archive: archive)
            #expect(listing.info.type == "7z")
            let paths = Set(listing.entries.map(\.path))
            #expect(paths.contains("a.txt"))
            #expect(paths.contains("sub/b.txt"))
            #expect(paths.contains("sub/c.txt"))
            #expect(listing.entries.first { $0.path == "a.txt" }?.size == 12)

            // Extract everything.
            let dest = ctx.tempDir.appendingPathComponent("out", isDirectory: true)
            let extractResult = try await ctx.engine.extract(
                archive: archive,
                options: ExtractOptions(destination: dest, overwrite: .overwrite)
            )
            #expect(extractResult.exitCode == 0)
            #expect(try String(contentsOf: dest.appendingPathComponent("a.txt"), encoding: .utf8) == "hello world\n")
            #expect(try String(contentsOf: dest.appendingPathComponent("sub/b.txt"), encoding: .utf8) == "second file\n")

            // Selective extraction.
            let selDest = ctx.tempDir.appendingPathComponent("sel", isDirectory: true)
            _ = try await ctx.engine.extract(
                archive: archive,
                options: ExtractOptions(destination: selDest, overwrite: .skip, items: ["sub/b.txt"])
            )
            #expect(FileManager.default.fileExists(atPath: selDest.appendingPathComponent("sub/b.txt").path))
            #expect(!FileManager.default.fileExists(atPath: selDest.appendingPathComponent("a.txt").path))

            // Test command.
            let testResult = try await ctx.engine.test(archive: archive)
            #expect(testResult.exitCode == 0)
            #expect(testResult.combinedOutput.contains("Everything is Ok"))

            // Add a file.
            let extra = ctx.tempDir.appendingPathComponent("extra.txt")
            try "extra\n".write(to: extra, atomically: true, encoding: .utf8)
            _ = try await ctx.engine.add(archive: archive, sources: [extra])
            var listing2 = try await ctx.engine.list(archive: archive)
            #expect(listing2.entries.contains { $0.path == "extra.txt" })

            // Delete it again.
            _ = try await ctx.engine.delete(archive: archive, paths: ["extra.txt"])
            listing2 = try await ctx.engine.list(archive: archive)
            #expect(!listing2.entries.contains { $0.path == "extra.txt" })
        }
    }

    @Test func headerEncryptedArchiveFlow() async throws {
        try await withContext { ctx in
            let src = try ctx.makeSourceTree()
            let archive = ctx.tempDir.appendingPathComponent("secret.7z")

            var options = CreateOptions()
            options.format = .sevenZip
            options.password = "s3cret"
            options.encryptFileNames = true
            _ = try await ctx.engine.create(
                archive: archive,
                sources: [src.appendingPathComponent("a.txt"), src.appendingPathComponent("sub")],
                options: options
            )

            // Listing without password should fail with a password problem.
            do {
                _ = try await ctx.engine.list(archive: archive)
                Issue.record("Expected password failure")
            } catch let failure as SevenZipFailure {
                #expect(failure.isPasswordProblem)
            }

            // Wrong password also reports a password problem.
            do {
                _ = try await ctx.engine.list(archive: archive, password: "wrong")
                Issue.record("Expected password failure")
            } catch let failure as SevenZipFailure {
                #expect(failure.isPasswordProblem)
            }

            // Right password lists and extracts.
            let listing = try await ctx.engine.list(archive: archive, password: "s3cret")
            #expect(listing.entries.count == 4)
            #expect(listing.hasEncryptedContent)

            let dest = ctx.tempDir.appendingPathComponent("secret-out", isDirectory: true)
            _ = try await ctx.engine.extract(
                archive: archive,
                options: ExtractOptions(destination: dest, password: "s3cret")
            )
            #expect(try String(contentsOf: dest.appendingPathComponent("a.txt"), encoding: .utf8) == "hello world\n")
        }
    }

    @Test func zipWithAESEncryption() async throws {
        try await withContext { ctx in
            let src = try ctx.makeSourceTree()
            let archive = ctx.tempDir.appendingPathComponent("secret.zip")
            var options = CreateOptions()
            options.format = .zip
            options.password = "pw123"
            options.zipEncryption = .aes256
            _ = try await ctx.engine.create(
                archive: archive,
                sources: [src.appendingPathComponent("a.txt")],
                options: options
            )

            let listing = try await ctx.engine.list(archive: archive)
            #expect(listing.info.type == "zip")
            #expect(listing.hasEncryptedContent)

            let dest = ctx.tempDir.appendingPathComponent("zip-out", isDirectory: true)
            _ = try await ctx.engine.extract(
                archive: archive,
                options: ExtractOptions(destination: dest, password: "pw123")
            )
            #expect(try String(contentsOf: dest.appendingPathComponent("a.txt"), encoding: .utf8) == "hello world\n")
        }
    }

    @Test func listingNonArchiveFailsGracefully() async throws {
        try await withContext { ctx in
            let bogus = ctx.tempDir.appendingPathComponent("not-an-archive.bin")
            try Data("just some random bytes".utf8).write(to: bogus)
            do {
                _ = try await ctx.engine.list(archive: bogus)
                Issue.record("Expected failure")
            } catch let failure as SevenZipFailure {
                #expect(!failure.message.isEmpty)
                #expect(!failure.isPasswordProblem)
            }
        }
    }

    @Test func reportsProgressDuringCreate() async throws {
        try await withContext { ctx in
            let src = try ctx.makeSourceTree()
            // Incompressible data is slow enough to emit several progress updates.
            let big = src.appendingPathComponent("big.bin")
            var bytes = [UInt8](repeating: 0, count: 24_000_000)
            for index in stride(from: 0, to: bytes.count, by: 64) {
                bytes[index] = UInt8(truncatingIfNeeded: index &* 2654435761 >> 24)
            }
            try Data(bytes).write(to: big)

            var options = CreateOptions()
            options.format = .sevenZip
            options.level = .normal

            final class Box: @unchecked Sendable {
                var percents: [Int] = []
                var items: [String] = []
            }
            let box = Box()
            let lock = NSLock()
            _ = try await ctx.engine.create(
                archive: ctx.tempDir.appendingPathComponent("big.7z"),
                sources: [big],
                options: options,
                onProgress: { update in
                    lock.lock()
                    if let percent = update.percent { box.percents.append(percent) }
                    if let item = update.item { box.items.append(item) }
                    lock.unlock()
                }
            )
            lock.lock()
            let percents = box.percents
            let items = box.items
            lock.unlock()
            #expect(!percents.isEmpty)
            #expect(percents.contains { $0 > 0 && $0 <= 100 })
            #expect(items.contains { $0.contains("big.bin") })
        }
    }
}
