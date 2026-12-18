import Testing
import Foundation
@testable import SevenZipCore

@Suite("Archive tree")
struct ArchiveTreeTests {

    private func entry(
        _ path: String,
        dir: Bool = false,
        size: UInt64? = nil,
        packed: UInt64? = nil,
        encrypted: Bool = false,
        modified: Date? = nil
    ) -> ArchiveEntry {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return ArchiveEntry(
            path: path,
            name: name,
            isDirectory: dir,
            size: size,
            packedSize: packed,
            modified: modified,
            encrypted: encrypted
        )
    }

    @Test func buildsImplicitFoldersAndAggregatesSizes() {
        let tree = ArchiveTree(entries: [
            entry("docs/readme.md", size: 100, packed: 40),
            entry("docs/guide/", dir: true),
            entry("docs/guide/intro.txt", size: 50, packed: 20),
            entry("logo.png", size: 30, packed: 30),
            entry("zzz.txt", size: 5, packed: 5),
        ])

        let top = tree.children(of: "")
        #expect(top.map(\.name) == ["docs", "logo.png", "zzz.txt"]) // folders first

        let docs = top[0]
        #expect(docs.isDirectory)
        #expect(docs.path == "docs")
        #expect(docs.childrenCount == 2)
        #expect(docs.size == 150)
        #expect(docs.packedSize == 60)

        let docsChildren = tree.children(of: "docs")
        #expect(docsChildren.map(\.name) == ["guide", "readme.md"])

        let guide = docsChildren[0]
        #expect(guide.path == "docs/guide")
        #expect(guide.size == 50)
        #expect(guide.childrenCount == 1)
        #expect(tree.children(of: "docs/guide").map(\.name) == ["intro.txt"])
        #expect(tree.children(of: "docs/guide").first?.size == 50)

        #expect(tree.totalSize == 185)
        #expect(tree.fileCount == 4)
        #expect(tree.folderCount == 2)
        #expect(tree.node(at: "docs/guide/intro.txt")?.size == 50)
        #expect(tree.node(at: "docs")?.isDirectory == true)
        #expect(tree.node(at: "missing") == nil)
    }

    @Test func handlesMissingPackedSizesInSolidArchive() {
        let tree = ArchiveTree(entries: [
            entry("a.txt", size: 10, packed: 20),
            entry("b.txt", size: 15, packed: nil),
        ])
        #expect(tree.topLevel.count == 2)
        #expect(tree.totalSize == 25)
        #expect(tree.topLevel[0].packedSize == 20)
        #expect(tree.topLevel[1].packedSize == nil)
    }

    @Test func propagatesEncryptedFlagFromChildren() {
        let tree = ArchiveTree(entries: [
            entry("secret", dir: true),
            entry("secret/a.txt", size: 1, encrypted: true),
            entry("public/b.txt", size: 1, encrypted: false),
        ])
        #expect(tree.node(at: "secret")?.encrypted == true)
        #expect(tree.node(at: "public")?.encrypted == false)
    }

    @Test func nestedDirectoriesProduceSingleFolder() {
        let tree = ArchiveTree(entries: [
            entry("sub", dir: true),
            entry("sub/a.txt", size: 1),
            entry("sub/b/c.txt", size: 2),
        ])
        #expect(tree.children(of: "sub").map(\.name) == ["b", "a.txt"])
        #expect(tree.children(of: "sub/b").map(\.name) == ["c.txt"])
        #expect(tree.totalSize == 3)
    }

    @Test func aggregatesModifiedDateForImplicitDirectory() {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 5_000)
        let tree = ArchiveTree(entries: [
            entry("implicit/a.txt", size: 1, modified: older),
            entry("implicit/b.txt", size: 1, modified: newer),
        ])
        #expect(tree.node(at: "implicit")?.modified == newer)
    }
}
