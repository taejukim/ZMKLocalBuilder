import Foundation

/// A keymap registered in the app. The app edits its own copy, so the file the
/// user added (e.g. a web configurator export) is never modified.
public struct KeymapEntry: Codable, Equatable, Identifiable, Sendable {
	public let id: UUID
	public var name: String
	/// Where the keymap was added from, for display only.
	public var source: String?
	public let addedAt: Date
	public var updatedAt: Date
}

struct LibraryIndex: Codable {
	var entries: [KeymapEntry] = []
	var lastOpenedID: UUID?
}

/// File-backed list of registered keymaps:
///
///     <directory>/library.json      entries + the last opened keymap
///     <directory>/<id>.json         keymap in the web configurator JSON format
public final class KeymapLibraryStore: @unchecked Sendable {
	public let directory: URL
	private let indexURL: URL
	private var index = LibraryIndex()

	/// `~/Library/Application Support/ZMK Local Builder/Keymaps`, or `$ZMKLOCAL_LIBRARY_DIR`.
	public static var defaultDirectory: URL {
		if let env = ProcessInfo.processInfo.environment["ZMKLOCAL_LIBRARY_DIR"], !env.isEmpty {
			return URL(fileURLWithPath: env, isDirectory: true)
		}
		return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("ZMK Local Builder", isDirectory: true)
			.appendingPathComponent("Keymaps", isDirectory: true)
	}

	public init(directory: URL = KeymapLibraryStore.defaultDirectory) {
		self.directory = directory
		indexURL = directory.appendingPathComponent("library.json")
		if let data = try? Data(contentsOf: indexURL), let decoded = try? Self.decoder.decode(LibraryIndex.self, from: data) {
			index = decoded
		}
		// Drop entries whose keymap file has gone missing.
		index.entries.removeAll { !FileManager.default.fileExists(atPath: fileURL(for: $0.id).path) }
	}

	public var entries: [KeymapEntry] { index.entries }

	/// The keymap opened most recently, if it still exists.
	public var lastOpened: KeymapEntry? {
		index.lastOpenedID.flatMap { id in index.entries.first { $0.id == id } }
	}

	public func fileURL(for id: UUID) -> URL {
		directory.appendingPathComponent("\(id.uuidString).json")
	}

	public func load(_ id: UUID) throws -> KeymapConfig {
		try KeymapConfig.decode(Data(contentsOf: fileURL(for: id)))
	}

	/// Registers a keymap and makes it the last opened one.
	@discardableResult
	public func add(_ config: KeymapConfig, name: String, source: String?) throws -> KeymapEntry {
		let now = Date()
		let entry = KeymapEntry(id: UUID(), name: uniqueName(name), source: source, addedAt: now, updatedAt: now)
		try write(config, id: entry.id)
		index.entries.insert(entry, at: 0)
		index.lastOpenedID = entry.id
		try saveIndex()
		return entry
	}

	public func save(_ config: KeymapConfig, id: UUID) throws {
		try write(config, id: id)
		if let i = index.entries.firstIndex(where: { $0.id == id }) {
			index.entries[i].updatedAt = Date()
			try saveIndex()
		}
	}

	public func markOpened(_ id: UUID) throws {
		index.lastOpenedID = id
		try saveIndex()
	}

	public func rename(_ id: UUID, to name: String) throws {
		guard let i = index.entries.firstIndex(where: { $0.id == id }) else { return }
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		index.entries[i].name = trimmed
		try saveIndex()
	}

	/// Unregisters a keymap and deletes the app's copy.
	public func remove(_ id: UUID) throws {
		index.entries.removeAll { $0.id == id }
		if index.lastOpenedID == id { index.lastOpenedID = nil }
		try? FileManager.default.removeItem(at: fileURL(for: id))
		try saveIndex()
	}

	private func uniqueName(_ name: String) -> String {
		let base = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Keymap" : name
		var candidate = base
		var n = 2
		while index.entries.contains(where: { $0.name == candidate }) {
			candidate = "\(base) (\(n))"
			n += 1
		}
		return candidate
	}

	private func write(_ config: KeymapConfig, id: UUID) throws {
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		var copy = config
		copy.modified = KeymapConfig.timestamp()
		try copy.encoded().write(to: fileURL(for: id), options: .atomic)
	}

	private func saveIndex() throws {
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
		encoder.dateEncodingStrategy = .iso8601
		try encoder.encode(index).write(to: indexURL, options: .atomic)
	}

	private static var decoder: JSONDecoder {
		let d = JSONDecoder()
		d.dateDecodingStrategy = .iso8601
		return d
	}
}
