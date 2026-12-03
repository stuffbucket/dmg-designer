import Foundation

public enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

public struct ProjectManifest: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var generator: String
    public var project: Project
    public var application: ApplicationSource
    public var diskImage: DiskImage
    public var finder: FinderLayout
    public var assets: [Asset]
    /// A lossless copy of DMG Studio's design schema. Other providers may ignore this field.
    public var design: JSONValue

    public init(
        formatVersion: Int = ProjectManifest.currentFormatVersion,
        generator: String = "DMG Studio",
        project: Project,
        application: ApplicationSource,
        diskImage: DiskImage,
        finder: FinderLayout,
        assets: [Asset],
        design: JSONValue
    ) {
        self.formatVersion = formatVersion
        self.generator = generator
        self.project = project
        self.application = application
        self.diskImage = diskImage
        self.finder = finder
        self.assets = assets
        self.design = design
    }

    public struct Project: Codable, Equatable, Sendable {
        public var name: String
        public init(name: String) { self.name = name }
    }

    public struct ApplicationSource: Codable, Equatable, Sendable {
        /// A portable rule, not an embedded application. CLI `--app` always takes precedence.
        public var rule: Rule
        public var path: String?
        public var expectedBundleName: String?

        public init(rule: Rule = .pathOrCLIOverride, path: String?, expectedBundleName: String? = nil) {
            self.rule = rule
            self.path = path
            self.expectedBundleName = expectedBundleName
        }

        public enum Rule: String, Codable, Sendable { case pathOrCLIOverride }
    }

    public struct DiskImage: Codable, Equatable, Sendable {
        public var volumeName: String
        public var outputFilename: String
        public var filesystem: Filesystem
        public var format: Format
        public var compression: Compression?
        public var volumeIcon: IconRule

        public init(volumeName: String, outputFilename: String, filesystem: Filesystem, format: Format, compression: Compression?, volumeIcon: IconRule = .system) {
            self.volumeName = volumeName
            self.outputFilename = outputFilename
            self.filesystem = filesystem
            self.format = format
            self.compression = compression
            self.volumeIcon = volumeIcon
        }
    }

    public enum Filesystem: String, Codable, Sendable { case apfs, hfsPlus }
    public enum Format: String, Codable, Sendable { case compressedReadOnly, readOnly, readWrite }
    public enum Compression: String, Codable, Sendable { case zlib, lzfse, bzip2 }

    public enum IconRule: Codable, Equatable, Sendable {
        case system
        /// Re-extract the current application bundle's icon at build time.
        case applicationBundle
        case asset(path: String)

        private enum CodingKeys: String, CodingKey { case rule, path }
        private enum Rule: String, Codable { case system, applicationBundle, asset }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            switch try values.decode(Rule.self, forKey: .rule) {
            case .system: self = .system
            case .applicationBundle: self = .applicationBundle
            case .asset: self = .asset(path: try values.decode(String.self, forKey: .path))
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .system: try values.encode(Rule.system, forKey: .rule)
            case .applicationBundle: try values.encode(Rule.applicationBundle, forKey: .rule)
            case .asset(let path):
                try values.encode(Rule.asset, forKey: .rule)
                try values.encode(path, forKey: .path)
            }
        }
    }

    public struct FinderLayout: Codable, Equatable, Sendable {
        public var window: Window
        public var iconSize: Double
        public var textSize: Double?
        public var background: Background
        public var items: [Item]

        public init(window: Window, iconSize: Double, textSize: Double? = nil, background: Background, items: [Item]) {
            self.window = window
            self.iconSize = iconSize
            self.textSize = textSize
            self.background = background
            self.items = items
        }
    }

    public struct Window: Codable, Equatable, Sendable {
        public var width: Double
        public var height: Double
        public init(width: Double, height: Double) { self.width = width; self.height = height }
    }

    public enum Background: Codable, Equatable, Sendable {
        case color(hex: String)
        case asset(path: String)

        private enum CodingKeys: String, CodingKey { case type, hex, path }
        private enum Kind: String, Codable { case color, asset }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            switch try values.decode(Kind.self, forKey: .type) {
            case .color: self = .color(hex: try values.decode(String.self, forKey: .hex))
            case .asset: self = .asset(path: try values.decode(String.self, forKey: .path))
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .color(let hex):
                try values.encode(Kind.color, forKey: .type)
                try values.encode(hex, forKey: .hex)
            case .asset(let path):
                try values.encode(Kind.asset, forKey: .type)
                try values.encode(path, forKey: .path)
            }
        }
    }

    public struct Item: Codable, Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var name: String
        public var x: Double
        public var y: Double
        public var source: Source
        public var icon: IconRule

        public init(id: String, kind: Kind, name: String, x: Double, y: Double, source: Source, icon: IconRule = .system) {
            self.id = id
            self.kind = kind
            self.name = name
            self.x = x
            self.y = y
            self.source = source
            self.icon = icon
        }

        public enum Kind: String, Codable, Sendable { case application, applicationsLink, file, folder, symlink }
        public enum Source: Codable, Equatable, Sendable {
            case applicationRule
            case applicationsDirectory
            case asset(path: String)
            case symbolicLink(destination: String)

            private enum CodingKeys: String, CodingKey { case rule, path, destination }
            private enum Rule: String, Codable { case application, applicationsDirectory, asset, symbolicLink }

            public init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                switch try values.decode(Rule.self, forKey: .rule) {
                case .application: self = .applicationRule
                case .applicationsDirectory: self = .applicationsDirectory
                case .asset: self = .asset(path: try values.decode(String.self, forKey: .path))
                case .symbolicLink: self = .symbolicLink(destination: try values.decode(String.self, forKey: .destination))
                }
            }

            public func encode(to encoder: Encoder) throws {
                var values = encoder.container(keyedBy: CodingKeys.self)
                switch self {
                case .applicationRule: try values.encode(Rule.application, forKey: .rule)
                case .applicationsDirectory: try values.encode(Rule.applicationsDirectory, forKey: .rule)
                case .asset(let path):
                    try values.encode(Rule.asset, forKey: .rule)
                    try values.encode(path, forKey: .path)
                case .symbolicLink(let destination):
                    try values.encode(Rule.symbolicLink, forKey: .rule)
                    try values.encode(destination, forKey: .destination)
                }
            }
        }
    }

    public struct Asset: Codable, Equatable, Sendable {
        public var id: String
        public var role: Role
        public var path: String
        public var originalFilename: String

        public init(id: String, role: Role, path: String, originalFilename: String) {
            self.id = id
            self.role = role
            self.path = path
            self.originalFilename = originalFilename
        }

        public enum Role: String, Codable, Sendable {
            case background, content, itemIcon, volumeIcon
            /// Editor-only workspace decoration; never consumed by the DMG builder.
            case workspaceArtboard
        }
    }
}
