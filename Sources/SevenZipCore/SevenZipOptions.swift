import Foundation

// MARK: - Formats

public enum CompressionFormat: String, CaseIterable, Identifiable, Sendable {
    case sevenZip = "7z"
    case zip = "zip"
    case tar = "tar"
    case gzip = "gzip"
    case bzip2 = "bzip2"
    case xz = "xz"
    case wim = "wim"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "ZIP"
        case .tar: return "TAR"
        case .gzip: return "GZIP"
        case .bzip2: return "BZIP2"
        case .xz: return "XZ"
        case .wim: return "WIM"
        }
    }

    public var fileExtension: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .gzip: return "gz"
        case .bzip2: return "bz2"
        case .xz: return "xz"
        case .wim: return "wim"
        }
    }

    /// Value for the `-t` switch.
    public var switchValue: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .gzip: return "gzip"
        case .bzip2: return "bzip2"
        case .xz: return "xz"
        case .wim: return "wim"
        }
    }

    public var allowsEncryption: Bool {
        self == .sevenZip || self == .zip
    }

    public var allowsEncryptFileNames: Bool {
        self == .sevenZip
    }

    public var allowsSolid: Bool {
        self == .sevenZip
    }

    public var allowsMethodChoice: Bool {
        self == .sevenZip || self == .zip
    }

    public var availableMethods: [CompressionMethod] {
        switch self {
        case .sevenZip:
            return [.auto, .lzma2, .lzma, .ppmd, .bzip2, .deflate, .copy]
        case .zip:
            return [.auto, .deflate, .deflate64, .bzip2, .lzma, .ppmd, .copy]
        default:
            return [.auto]
        }
    }
}

// MARK: - Compression options

public enum CompressionLevel: Int, CaseIterable, Identifiable, Sendable {
    case store = 0
    case fastest = 1
    case fast = 3
    case normal = 5
    case maximum = 7
    case ultra = 9

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .store: return "Store"
        case .fastest: return "Fastest"
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .maximum: return "Maximum"
        case .ultra: return "Ultra"
        }
    }
}

public enum CompressionMethod: String, CaseIterable, Identifiable, Sendable {
    case auto = ""
    case lzma2 = "LZMA2"
    case lzma = "LZMA"
    case ppmd = "PPMd"
    case bzip2 = "BZip2"
    case deflate = "Deflate"
    case deflate64 = "Deflate64"
    case copy = "Copy"

    public var id: String { rawValue }
    public var displayName: String { self == .auto ? "Automatic" : rawValue }
}

public enum ZipEncryption: String, CaseIterable, Identifiable, Sendable {
    case zipCrypto = "ZipCrypto"
    case aes256 = "AES-256"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum OverwriteMode: String, CaseIterable, Identifiable, Sendable {
    case overwrite
    case skip
    case autoRename

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .overwrite: return "Overwrite existing files"
        case .skip: return "Skip existing files"
        case .autoRename: return "Auto rename extracted files"
        }
    }

    public var switchArgument: String {
        switch self {
        case .overwrite: return "-aoa"
        case .skip: return "-aos"
        case .autoRename: return "-aou"
        }
    }
}

public struct CreateOptions: Equatable, Sendable {
    public var format: CompressionFormat = .sevenZip
    public var level: CompressionLevel = .normal
    public var method: CompressionMethod = .auto
    public var password: String?
    public var encryptFileNames: Bool = false
    public var zipEncryption: ZipEncryption = .zipCrypto
    public var solid: Bool = true
    /// Volume size such as "10m", "700m", "1g". Nil disables splitting.
    public var splitVolume: String?
    public var threads: Int?

    public init() {}
}

public struct ExtractOptions: Equatable, Sendable {
    public var destination: URL
    public var overwrite: OverwriteMode = .overwrite
    public var password: String?
    /// Paths inside the archive to extract. Empty means everything.
    public var items: [String] = []

    public init(destination: URL, overwrite: OverwriteMode = .overwrite, password: String? = nil, items: [String] = []) {
        self.destination = destination
        self.overwrite = overwrite
        self.password = password
        self.items = items
    }
}

// MARK: - Command builders

public enum SevenZipCommands {

    private static let commonSwitches = ["-bso1", "-bse2", "-sccUTF-8"]

    private static func passwordSwitch(_ password: String?) -> [String] {
        guard let password, !password.isEmpty else { return [] }
        return ["-p\(password)"]
    }

    public static func listArguments(archive: URL, password: String? = nil) -> [String] {
        var args = ["l", "-slt", "-bsp0"]
        args += commonSwitches
        args += passwordSwitch(password)
        args += ["--", archive.path]
        return args
    }

    public static func extractArguments(archive: URL, options: ExtractOptions) -> [String] {
        var args = ["x", "-o\(options.destination.path)", options.overwrite.switchArgument, "-y", "-bsp1"]
        args += commonSwitches
        args += passwordSwitch(options.password)
        args += ["--", archive.path]
        args += options.items
        return args
    }

    public static func createArguments(archive: URL, sources: [URL], options: CreateOptions) -> [String] {
        var args = ["a", "-t\(options.format.switchValue)", "-mx=\(options.level.rawValue)"]
        if options.format.allowsMethodChoice, options.method != .auto {
            args.append("-m0=\(options.method.rawValue)")
        }
        if options.format == .sevenZip {
            args.append("-ms=\(options.solid ? "on" : "off")")
        }
        if let threads = options.threads {
            args.append("-mmt=\(threads)")
        }
        if let volume = options.splitVolume?.trimmingCharacters(in: .whitespaces), !volume.isEmpty {
            args.append("-v\(volume.lowercased())")
        }
        if options.format.allowsEncryption, let password = options.password, !password.isEmpty {
            args.append("-p\(password)")
            if options.format == .sevenZip, options.encryptFileNames {
                args.append("-mhe=on")
            }
            if options.format == .zip, options.zipEncryption == .aes256 {
                args.append("-mem=AES256")
            }
        }
        args += ["-y", "-bsp1"]
        args += commonSwitches
        args += ["--", archive.path]
        args += sources.map { $0.path }
        return args
    }

    public static func addArguments(archive: URL, sources: [URL], password: String? = nil) -> [String] {
        var args = ["a", "-y", "-bsp1"]
        args += commonSwitches
        args += passwordSwitch(password)
        args += ["--", archive.path]
        args += sources.map { $0.path }
        return args
    }

    public static func testArguments(archive: URL, password: String? = nil) -> [String] {
        var args = ["t", "-bsp1"]
        args += commonSwitches
        args += passwordSwitch(password)
        args += ["--", archive.path]
        return args
    }

    public static func deleteArguments(archive: URL, paths: [String], password: String? = nil) -> [String] {
        var args = ["d", "-y", "-bsp1"]
        args += commonSwitches
        args += passwordSwitch(password)
        args += ["--", archive.path]
        args += paths
        return args
    }
}
