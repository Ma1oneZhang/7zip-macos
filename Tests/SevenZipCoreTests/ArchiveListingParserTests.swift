import Testing
import Foundation
@testable import SevenZipCore

@Suite("Archive listing parser")
struct ArchiveListingParserTests {

    @Test func parsesSevenZipListing() {
        let output = """
        
        7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-11-06
         64-bit arm_v:8.5-A locale=en_US.UTF-8 Threads:8 OPEN_MAX:1048576, ASM

        Scanning the drive for archives:
        1 file, 233 bytes (1 KiB)

        Listing archive: /tmp/out.7z

        --
        Path = /tmp/out.7z
        Type = 7z
        Physical Size = 233
        Headers Size = 199
        Method = LZMA2:12
        Solid = +
        Blocks = 1

        ----------
        Path = sub
        Size = 0
        Packed Size = 0
        Modified = 2026-12-18 14:01:55.5203281
        Attributes = D drwxr-xr-x
        CRC = 
        Encrypted = -
        Method = 
        Block = 

        Path = a.txt
        Size = 12
        Packed Size = 34
        Modified = 2026-12-18 14:01:55.5202353
        Attributes = A -rw-r--r--
        CRC = af083b2d
        Encrypted = -
        Method = LZMA2:12
        Block = 0

        Path = sub/b.txt
        Size = 12
        Packed Size = 
        Modified = 2026-12-18 14:01:55
        Attributes = A -rw-r--r--
        CRC = E472FF82
        Encrypted = +
        Method = LZMA2:12
        Block = 0
        """

        let listing = ArchiveListingParser.parse(output)
        #expect(listing.info.path == "/tmp/out.7z")
        #expect(listing.info.type == "7z")
        #expect(listing.info.physicalSize == 233)
        #expect(listing.info.headersSize == 199)
        #expect(listing.info.method == "LZMA2:12")
        #expect(listing.info.solid == true)
        #expect(listing.info.blocks == 1)
        #expect(listing.entries.count == 3)

        let dir = listing.entries[0]
        #expect(dir.path == "sub")
        #expect(dir.name == "sub")
        #expect(dir.isDirectory)
        #expect(dir.crc == nil)
        #expect(dir.method == nil)
        #expect(dir.encrypted == false)

        let file = listing.entries[1]
        #expect(file.path == "a.txt")
        #expect(file.name == "a.txt")
        #expect(file.isDirectory == false)
        #expect(file.size == 12)
        #expect(file.packedSize == 34)
        #expect(file.crc == "AF083B2D")
        #expect(file.method == "LZMA2:12")
        #expect(file.modified != nil)

        let nested = listing.entries[2]
        #expect(nested.path == "sub/b.txt")
        #expect(nested.name == "b.txt")
        #expect(nested.packedSize == nil)
        #expect(nested.encrypted)
        #expect(nested.modified != nil)
        #expect(listing.hasEncryptedContent)
    }

    @Test func parsesZipListingWithFolderFlag() {
        let output = """
        Listing archive: /tmp/out.zip

        --
        Path = /tmp/out.zip
        Type = zip
        Physical Size = 12345

        ----------
        Path = docs/
        Folder = +
        Size = 0
        Attributes =  -rw-r--r--
        Encrypted = -

        Path = docs/readme.md
        Folder = -
        Size = 42
        Packed Size = 30
        Modified = 2026-12-18 14:02:08.3870350
        Attributes =  -rw-r--r--
        Encrypted = -
        CRC = B5401985
        Method = Store
        """

        let listing = ArchiveListingParser.parse(output)
        #expect(listing.info.type == "zip")
        #expect(listing.info.displayType == "ZIP")
        #expect(listing.info.solid == nil)
        #expect(listing.entries.count == 2)
        #expect(listing.entries[0].isDirectory)
        #expect(listing.entries[0].path == "docs")
        #expect(listing.entries[1].path == "docs/readme.md")
        #expect(listing.entries[1].method == "Store")
        #expect(listing.entries[1].crc == "B5401985")
    }

    @Test func parsesEmptyAndGarbage() {
        let empty = ArchiveListingParser.parse("not a listing at all")
        #expect(empty.entries.count == 0)
        #expect(empty.info.type == "")
    }

    @Test func parsesDatesWithFractionalSecondsAndDateOnly() throws {
        let full = try #require(ArchiveListingParser.parseDate("2026-12-18 14:01:55.5203281"))
        let noFraction = try #require(ArchiveListingParser.parseDate("2026-12-18 14:01:55"))
        #expect(abs(full.timeIntervalSince1970 - noFraction.timeIntervalSince1970) < 0.001)

        let dateOnly = try #require(ArchiveListingParser.parseDate("2026-12-18"))
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: dateOnly)
        #expect(comps.year == 2026)
        #expect(comps.month == 12)
        #expect(comps.day == 18)
        #expect(ArchiveListingParser.parseDate("") == nil)
        #expect(ArchiveListingParser.parseDate("garbage") == nil)
    }
}
