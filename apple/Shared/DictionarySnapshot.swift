// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// One dictionary file the user added. The list order is the order of use.
struct DictionaryFile: Codable, Equatable, Identifiable {
    enum Format: String, Codable {
        case nvda, eloquence
    }
    /// Also the name of the stored copy: a UUID, or the volume name of a file
    /// imported before several files were supported.
    var id = UUID().uuidString
    var name: String
    var format: Format
    /// The language, or 0 for all languages with an NVDA dictionary.
    var dialect: Int32 = 0
    /// Main, root or abbreviations; Eloquence dictionaries only.
    var type = "main"
    var entries: Int?
    /// Unusable lines of an NVDA dictionary: how many, and the first of them.
    var skipped = 0
    var skippedLines: [Int] = []

    var volume: String? {
        guard format == .eloquence, let prefix = DictionarySnapshot.prefixes[dialect] else { return nil }
        return prefix + type + ".dic"
    }
    var isValid: Bool {
        (UUID(uuidString: id) != nil || DictionarySnapshot.names.contains(id)) &&
            (format == .eloquence ? DictionarySnapshot.names.contains(volume ?? "")
                                  : dialect == 0 || DictionarySnapshot.prefixes[dialect] != nil)
    }
}

/// Only this small pointer changes while the extension is reading. All volume
/// paths are derived locally, never from downloaded or imported filenames.
struct DictionarySnapshot: Codable, Equatable {
    enum Source: String, Codable {
        case off, community, alternative
    }
    var id = UUID()
    var source: Source = .off
    var revision = ""
    var files: [DictionaryFile] = []
    /// Merged native volumes in this generation.
    var volumes: [String] = []

    private enum CodingKeys: String, CodingKey {
        case id, source, revision, files, volumes
    }
    private enum LegacyKeys: String, CodingKey {
        case personal
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        source = try values.decode(Source.self, forKey: .source)
        revision = try values.decode(String.self, forKey: .revision)
        volumes = try values.decode([String].self, forKey: .volumes)
        if let list = try values.decodeIfPresent([DictionaryFile].self, forKey: .files) {
            files = list
        } else {
            // One Eloquence file per language and type, stored by volume name.
            let old = try decoder.container(keyedBy: LegacyKeys.self)
            files = try (old.decodeIfPresent([String].self, forKey: .personal) ?? [])
                .compactMap(Self.standardFile)
        }
    }

    /// Recognizes the standard Eloquence names, such as ENUmain.dic. Text may
    /// follow the type, as in ENUmain-places.dic.
    static func standardFile(_ name: String) -> DictionaryFile? {
        let lowercased = name.lowercased()
        for (dialect, prefix) in prefixes {
            for type in suffixes where lowercased.hasPrefix((prefix + type).lowercased()) {
                return DictionaryFile(id: names.contains(name) ? name : UUID().uuidString, name: name,
                                      format: .eloquence, dialect: dialect, type: type)
            }
        }
        return nil
    }

    static let prefixes: [Int32: String] = [
        0x10000: "ENU", 0x10001: "ENG", 0x20000: "ESP", 0x20001: "ESM",
        0x30000: "FRA", 0x30001: "FRC", 0x40000: "DEU", 0x50000: "ITA",
        0x60000: "CHS", 0x60001: "CHT", 0x70000: "PTB", 0x80000: "JPN",
        0x90000: "FIN", 0xa0000: "KOR", 0x120000: "ELL", 0x130000: "ARA", 0x140000: "CAT"
    ]
    static let suffixes = ["main", "Root", "abbr"]
    static let names = Set(prefixes.values.flatMap { prefix in
        suffixes.map { prefix + $0 + ".dic" }
    })

    static var sharedRoot: URL? {
        #if os(macOS) || os(iOS)
        guard let group = ReLoqSettings.appGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Library/Application Support/ReLoqDictionaries", isDirectory: true)
        #else
        return nil
        #endif
    }

    static func read(_ root: URL) throws -> Self {
        let data = try Data(contentsOf: root.appendingPathComponent("current.json"))
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard Set(value.volumes).isSubset(of: names), value.files.allSatisfy(\.isValid),
              Set(value.files.map(\.id)).count == value.files.count,
              Set(value.files.compactMap(\.volume)).isSubset(of: Set(value.volumes)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }

    func directory(_ root: URL) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func stored(_ file: DictionaryFile, _ root: URL) -> URL {
        directory(root).appendingPathComponent("personal", isDirectory: true).appendingPathComponent(file.id)
    }
}
