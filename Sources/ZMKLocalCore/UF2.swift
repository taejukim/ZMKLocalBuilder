import Foundation

/// A mounted UF2 bootloader drive (the SliceMK/Adafruit bootloader exposes
/// INFO_UF2.TXT at the root of a FAT volume).
public struct UF2Volume: Hashable, Sendable, Identifiable {
	public let url: URL
	public let model: String
	public let boardID: String
	public let info: String

	public var id: URL { url }
	public var name: String { url.lastPathComponent }

	public static func parse(info: String, url: URL) -> UF2Volume {
		var model = "", board = ""
		for line in info.split(whereSeparator: \.isNewline) {
			let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
			guard parts.count == 2 else { continue }
			if parts[0] == "Model" { model = parts[1] }
			if parts[0] == "Board-ID" { board = parts[1] }
		}
		return UF2Volume(url: url, model: model, boardID: board, info: info)
	}

	/// Volumes under /Volumes that look like UF2 bootloaders.
	public static func discover(root: URL = URL(fileURLWithPath: "/Volumes")) -> [UF2Volume] {
		let fm = FileManager.default
		let entries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
		return entries.compactMap { dir in
			let infoURL = dir.appendingPathComponent("INFO_UF2.TXT")
			guard let data = fm.contents(atPath: infoURL.path), let text = String(data: data, encoding: .utf8) else { return nil }
			return parse(info: text, url: dir)
		}.sorted { $0.name < $1.name }
	}

	public enum FlashResult: Sendable, Equatable {
		/// The copy completed.
		case copied
		/// The drive disappeared during the copy, which is how the bootloader
		/// normally signals that it has taken the image and rebooted.
		case driveEjected
	}

	/// Copies firmware to the drive. The bootloader flashes and reboots on its own.
	public func flash(_ firmware: URL) throws -> FlashResult {
		let data = try Data(contentsOf: firmware)
		let destination = url.appendingPathComponent(firmware.lastPathComponent)
		do {
			try data.write(to: destination)
			return .copied
		} catch {
			if !FileManager.default.fileExists(atPath: url.path) { return .driveEjected }
			throw error
		}
	}
}
