import AppKit
import Foundation
import Observation
import ZMKLocalCore

/// Keymaps found in a dropped or chosen file that need the user to pick one.
struct PendingImport: Identifiable {
	let id = UUID()
	let sourceName: String
	let candidates: [ImportCandidate]
}

/// The registered keymaps and the one being edited. Edits autosave to the
/// app's copy; the file the user added is never written.
@MainActor
@Observable
final class KeymapLibrary {
	static let shared = KeymapLibrary()

	private let store: KeymapLibraryStore
	private(set) var entries: [KeymapEntry] = []
	private(set) var current: KeymapEntry?
	private(set) var config: KeymapConfig?
	var pendingImport: PendingImport?
	var errorMessage: String?

	private var dirty = false
	private var saveTask: Task<Void, Never>?

	init(store: KeymapLibraryStore = KeymapLibraryStore()) {
		self.store = store
		entries = store.entries
		// Start with the keymap used last time, if there is one.
		if let last = store.lastOpened { open(last.id) }
	}

	func open(_ id: UUID) {
		saveNow()
		guard let entry = store.entries.first(where: { $0.id == id }) else { return }
		do {
			config = try store.load(id).withDefaultTarget()
			current = entry
			try store.markOpened(id)
		} catch {
			errorMessage = "Could not open \(entry.name): \(error.localizedDescription)"
		}
		entries = store.entries
	}

	/// Applies an edit from the editor and makes it undoable.
	func update(_ newValue: KeymapConfig, undoManager: UndoManager?) {
		guard let old = config, newValue != old, let id = current?.id else { return }
		config = newValue
		dirty = true
		scheduleSave()
		undoManager?.registerUndo(withTarget: self) { library in
			MainActor.assumeIsolated {
				// Ignore undo steps that belong to a keymap that is no longer open.
				guard library.current?.id == id else { return }
				library.update(old, undoManager: undoManager)
			}
		}
	}

	// MARK: Adding keymaps

	func chooseAndImport() {
		guard let url = ImportPanel.choose() else { return }
		importURL(url)
	}

	/// Registers the keymap in a JSON file, SliceMK build zip or folder. Asks
	/// which one to add when there are several.
	func importURL(_ url: URL) {
		do {
			let candidates = try KeymapImporter.candidates(at: url)
			if candidates.count == 1 {
				add(candidates[0])
			} else {
				pendingImport = PendingImport(sourceName: url.lastPathComponent, candidates: candidates)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	func add(_ candidate: ImportCandidate) {
		let source: String = switch candidate.source {
		case .file(let url): url.path
		case .zipEntry(let archive, let entry): "\(archive.path) › \(entry)"
		}
		register(candidate.config.withDefaultTarget(), name: candidate.title, source: source)
	}

	func addPreset(_ preset: Preset) {
		register(preset.makeConfig(), name: "\(preset.rawValue) ErgoDox", source: nil)
	}

	private func register(_ config: KeymapConfig, name: String, source: String?) {
		saveNow()
		do {
			let entry = try store.add(config, name: name, source: source)
			entries = store.entries
			open(entry.id)
		} catch {
			errorMessage = "Could not add the keymap: \(error.localizedDescription)"
		}
	}

	// MARK: Managing keymaps

	func rename(_ id: UUID, to name: String) {
		try? store.rename(id, to: name)
		entries = store.entries
		if current?.id == id { current = entries.first { $0.id == id } }
	}

	func remove(_ id: UUID) {
		if current?.id == id {
			saveTask?.cancel()
			dirty = false
			current = nil
			config = nil
		}
		do { try store.remove(id) } catch { errorMessage = error.localizedDescription }
		entries = store.entries
	}

	/// Writes the current keymap as a web-configurator-compatible JSON file.
	func exportCurrent() {
		guard var config, let current else { return }
		let panel = NSSavePanel()
		panel.nameFieldStringValue = KeymapImporter.keymapFileName
		panel.allowedContentTypes = [.json]
		panel.message = "Export \(current.name) for the SliceMK web configurator or as a backup."
		guard panel.runModal() == .OK, let url = panel.url else { return }
		config.modified = KeymapConfig.timestamp()
		do {
			try config.encoded().write(to: url, options: .atomic)
		} catch {
			errorMessage = "Could not export: \(error.localizedDescription)"
		}
	}

	func revealSource() {
		guard let source = current?.source else { return }
		let path = source.components(separatedBy: " › ").first ?? source
		let url = URL(fileURLWithPath: path)
		if FileManager.default.fileExists(atPath: url.path) {
			NSWorkspace.shared.activateFileViewerSelecting([url])
		} else {
			errorMessage = "\(url.lastPathComponent) is no longer at \(url.deletingLastPathComponent().path)."
		}
	}

	// MARK: Saving

	private func scheduleSave() {
		saveTask?.cancel()
		saveTask = Task { [weak self] in
			try? await Task.sleep(for: .milliseconds(500))
			guard !Task.isCancelled else { return }
			self?.saveNow()
		}
	}

	func saveNow() {
		saveTask?.cancel()
		guard dirty, let id = current?.id, let config else { return }
		do {
			try store.save(config, id: id)
			dirty = false
			entries = store.entries
		} catch {
			errorMessage = "Could not save \(current?.name ?? "the keymap"): \(error.localizedDescription)"
		}
	}
}
