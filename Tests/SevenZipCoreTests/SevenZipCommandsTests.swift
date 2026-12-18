import Testing
import Foundation
@testable import SevenZipCore

@Suite("Command builders")
struct SevenZipCommandsTests {

    @Test func listArguments() {
        let args = SevenZipCommands.listArguments(archive: URL(fileURLWithPath: "/tmp/a b.7z"), password: nil)
        #expect(args == ["l", "-slt", "-bsp0", "-bso1", "-bse2", "-sccUTF-8", "--", "/tmp/a b.7z"])
    }

    @Test func listArgumentsWithPassword() {
        let args = SevenZipCommands.listArguments(archive: URL(fileURLWithPath: "/tmp/a.7z"), password: "s3cret")
        #expect(args == ["l", "-slt", "-bsp0", "-bso1", "-bse2", "-sccUTF-8", "-ps3cret", "--", "/tmp/a.7z"])
    }

    @Test func extractArgumentsWithItems() {
        var options = ExtractOptions(destination: URL(fileURLWithPath: "/tmp/out"), overwrite: .skip, password: "pw")
        options.items = ["sub/b.txt", "a.txt"]
        let args = SevenZipCommands.extractArguments(archive: URL(fileURLWithPath: "/tmp/a.7z"), options: options)
        #expect(args == [
            "x", "-o/tmp/out", "-aos", "-y", "-bsp1", "-bso1", "-bse2", "-sccUTF-8", "-ppw",
            "--", "/tmp/a.7z", "sub/b.txt", "a.txt",
        ])
    }

    @Test func createArgumentsSevenZip() {
        var options = CreateOptions()
        options.format = .sevenZip
        options.level = .ultra
        options.method = .lzma2
        options.password = "pw"
        options.encryptFileNames = true
        options.solid = false
        options.splitVolume = "100M"
        options.threads = 4
        let args = SevenZipCommands.createArguments(
            archive: URL(fileURLWithPath: "/tmp/new.7z"),
            sources: [URL(fileURLWithPath: "/tmp/src/a.txt"), URL(fileURLWithPath: "/tmp/src/sub")],
            options: options
        )
        #expect(args == [
            "a", "-t7z", "-mx=9", "-m0=LZMA2", "-ms=off", "-mmt=4", "-v100m",
            "-ppw", "-mhe=on", "-y", "-bsp1", "-bso1", "-bse2", "-sccUTF-8",
            "--", "/tmp/new.7z", "/tmp/src/a.txt", "/tmp/src/sub",
        ])
    }

    @Test func createArgumentsZipAES() {
        var options = CreateOptions()
        options.format = .zip
        options.level = .normal
        options.password = "pw"
        options.zipEncryption = .aes256
        options.encryptFileNames = true // ignored for zip
        let args = SevenZipCommands.createArguments(
            archive: URL(fileURLWithPath: "/tmp/new.zip"),
            sources: [URL(fileURLWithPath: "/tmp/a.txt")],
            options: options
        )
        #expect(args == [
            "a", "-tzip", "-mx=5", "-ppw", "-mem=AES256", "-y", "-bsp1",
            "-bso1", "-bse2", "-sccUTF-8", "--", "/tmp/new.zip", "/tmp/a.txt",
        ])
        #expect(!args.contains("-mhe=on"))
        #expect(!args.contains("-ms=on"))
    }

    @Test func createArgumentsGzipIgnorePassword() {
        var options = CreateOptions()
        options.format = .gzip
        options.password = "ignored"
        let args = SevenZipCommands.createArguments(
            archive: URL(fileURLWithPath: "/tmp/new.tar.gz"),
            sources: [URL(fileURLWithPath: "/tmp/a.txt")],
            options: options
        )
        #expect(args.contains("-tgzip"))
        #expect(!args.contains { $0.hasPrefix("-p") })
        #expect(!args.contains { $0.hasPrefix("-ms=") })
    }

    @Test func addTestDeleteArguments() {
        let archive = URL(fileURLWithPath: "/tmp/a.7z")
        #expect(
            SevenZipCommands.addArguments(archive: archive, sources: [URL(fileURLWithPath: "/tmp/x.txt")], password: "pw")
            == ["a", "-y", "-bsp1", "-bso1", "-bse2", "-sccUTF-8", "-ppw", "--", "/tmp/a.7z", "/tmp/x.txt"]
        )
        #expect(
            SevenZipCommands.testArguments(archive: archive)
            == ["t", "-bsp1", "-bso1", "-bse2", "-sccUTF-8", "--", "/tmp/a.7z"]
        )
        #expect(
            SevenZipCommands.deleteArguments(archive: archive, paths: ["x.txt"], password: nil)
            == ["d", "-y", "-bsp1", "-bso1", "-bse2", "-sccUTF-8", "--", "/tmp/a.7z", "x.txt"]
        )
    }

    @Test func overwriteSwitches() {
        #expect(OverwriteMode.overwrite.switchArgument == "-aoa")
        #expect(OverwriteMode.skip.switchArgument == "-aos")
        #expect(OverwriteMode.autoRename.switchArgument == "-aou")
    }
}
