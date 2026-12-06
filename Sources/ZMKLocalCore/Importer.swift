import Foundation

/// A keymap found while importing, e.g. one build bundle inside a folder.
public struct ImportCandidate: Equatable, Sendable, Identifiable {
	public enum Source: Hashable, Sendable {
		case file(URL)
		/// An entry inside a zip archive.
		case zipEntry(archive: URL, entry: String)
	}

	public let source: Source
	/// Short name for the chooser, e.g. "slicemk-20261020-200651".
	public let title: String
	public let config: KeymapConfig
	/// Firmware shipped next to the keymap in a web configurator bundle.
	public let bundledFirmware: URL?

	public var id: String {
		switch source {
		case .file(let url): url.path
		case .zipEntry(let archive, let entry): archive.path + "#" + entry
		}
	}

	public var summary: String {
		let layers = config.layers.map(\.name).joined(separator: ", ")
		return "\(config.board.isEmpty ? "no target" : config.board) · \(config.layers.count) layers (\(layers))"
	}

	/// "YYYYMMDDHHMMSS" from the bundle name ("slicemk-YYYYMMDD-HHMMSS"), else from the Modified field.
	var sortKey: String {
		let source = title.range(of: #"\d{8}-\d{6}"#, options: .regularExpression).map { String(title[$0]) } ?? config.modified
		return String(source.filter(\.isNumber).prefix(14))
	}
}

public struct ImportError: LocalizedError, Sendable {
	public let message: String
	public var errorDescription: String? { message }
}

/// Reads keymaps exported by the SliceMK web configurator:
/// - `slicemk_keymap.json` ("Download Keymap Without Building")
/// - the build bundle zip (`slicemk-YYYYMMDD-HHMMSS.zip` with keymap, conf, json and uf2)
/// - an unzipped bundle folder, or a folder holding several bundles.
public enum KeymapImporter {
	public static let keymapFileName = "slicemk_keymap.json"

	/// All keymaps under `url`, newest first.
	public static func candidates(at url: URL) throws -> [ImportCandidate] {
		var isDirectory: ObjCBool = false
		guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
			throw ImportError(message: "\(url.lastPathComponent) does not exist.")
		}
		var found: [ImportCandidate]
		if isDirectory.boolValue {
			found = try scanDirectory(url)
		} else {
			switch url.pathExtension.lowercased() {
			case "json":
				found = [try candidate(json: url, title: titleFor(url))]
			case "zip":
				found = try candidates(zip: url)
			case "keymap":
				throw ImportError(message: "ZMK .keymap files cannot be imported directly. Import the \(keymapFileName) from the same bundle (or the bundle folder/zip) instead.")
			default:
				throw ImportError(message: "Choose a \(keymapFileName), a SliceMK build .zip, or a folder that contains them.")
			}
		}
		guard !found.isEmpty else {
			throw ImportError(message: "No SliceMK keymap JSON was found in \(url.lastPathComponent).")
		}
		var seen = Set<String>()
		return found
			.filter { seen.insert($0.id).inserted }
			.sorted { $0.sortKey > $1.sortKey }
	}

	/// Loads a single keymap: the newest one if `url` holds several.
	public static func load(_ url: URL) throws -> ImportCandidate {
		try candidates(at: url)[0]
	}

	static func titleFor(_ json: URL) -> String {
		json.lastPathComponent == keymapFileName ? json.deletingLastPathComponent().lastPathComponent : json.lastPathComponent
	}

	static func candidate(json url: URL, title: String) throws -> ImportCandidate {
		let data: Data
		do { data = try Data(contentsOf: url) } catch {
			throw ImportError(message: "Cannot read \(url.lastPathComponent): \(error.localizedDescription)")
		}
		let config: KeymapConfig
		do { config = try KeymapConfig.decode(data) } catch {
			throw ImportError(message: "\(url.lastPathComponent) is not a SliceMK keymap JSON (\(error.localizedDescription)).")
		}
		let dir = url.deletingLastPathComponent()
		let firmware = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
			.first { $0.pathExtension.lowercased() == "uf2" && $0.lastPathComponent.hasPrefix("zmk") }
		return ImportCandidate(source: .file(url), title: title, config: config, bundledFirmware: firmware)
	}

	/// The folder itself plus one level of sub-folders (bundles) and zips.
	static func scanDirectory(_ dir: URL) throws -> [ImportCandidate] {
		let fm = FileManager.default
		var result: [ImportCandidate] = []
		let direct = dir.appendingPathComponent(keymapFileName)
		if fm.fileExists(atPath: direct.path), let c = try? candidate(json: direct, title: dir.lastPathComponent) {
			result.append(c)
		}
		let entries = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
		var bundleFolders = Set<String>()
		for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
			let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
			if isDir {
				let json = entry.appendingPathComponent(keymapFileName)
				if fm.fileExists(atPath: json.path), let c = try? candidate(json: json, title: entry.lastPathComponent) {
					result.append(c)
					bundleFolders.insert(entry.lastPathComponent)
				}
			} else if entry.pathExtension.lowercased() == "json", entry.lastPathComponent != keymapFileName {
				if let c = try? candidate(json: entry, title: entry.lastPathComponent) { result.append(c) }
			}
		}
		// Zips whose unzipped folder is already listed are skipped.
		for zip in entries where zip.pathExtension.lowercased() == "zip" && !bundleFolders.contains(zip.deletingPathExtension().lastPathComponent) {
			result += (try? candidates(zip: zip)) ?? []
		}
		return result
	}

	static func candidates(zip: URL) throws -> [ImportCandidate] {
		let listing = try runUnzip(["-Z1", zip.path])
		let names = String(decoding: listing, as: UTF8.self).split(separator: "\n").map(String.init)
		let jsons = names.filter { !$0.hasPrefix("__MACOSX/") && $0.lowercased().hasSuffix(".json") }
		let preferred = jsons.filter { ($0 as NSString).lastPathComponent == keymapFileName }
		var result: [ImportCandidate] = []
		for entry in (preferred.isEmpty ? jsons : preferred) {
			guard let data = try? runUnzip(["-p", zip.path, entry]), let config = try? KeymapConfig.decode(data) else { continue }
			let folder = (entry as NSString).deletingLastPathComponent
			let title = folder.isEmpty ? zip.deletingPathExtension().lastPathComponent : (folder as NSString).lastPathComponent
			result.append(ImportCandidate(source: .zipEntry(archive: zip, entry: entry), title: title, config: config, bundledFirmware: nil))
		}
		if result.isEmpty {
			throw ImportError(message: "\(zip.lastPathComponent) does not contain a SliceMK keymap JSON.")
		}
		return result
	}

	/// Reads from a zip with the system `unzip` without extracting files to disk.
	private static func runUnzip(_ arguments: [String]) throws -> Data {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
		// zipinfo mode (-Z) must come first; extraction gets -qq to silence banners.
		process.arguments = arguments.first == "-Z1" ? arguments : ["-qq"] + arguments
		let out = Pipe()
		process.standardOutput = out
		process.standardError = FileHandle.nullDevice
		try process.run()
		let data = out.fileHandleForReading.readDataToEndOfFile()
		process.waitUntilExit()
		guard process.terminationStatus == 0 else {
			throw ImportError(message: "Could not read the zip archive (unzip exit \(process.terminationStatus)).")
		}
		return data
	}
}
