import AppKit
import SwiftUI
import ZMKLocalCore

/// Shows the editor for the registered keymap, or the welcome screen when
/// nothing is registered yet. Files can be dropped on either.
struct RootView: View {
	@Bindable var library: KeymapLibrary
	@Environment(\.undoManager) private var undoManager
	@State private var dropTargeted = false

	var body: some View {
		Group {
			if let entry = library.current, let config = library.config {
				EditorView(
					document: Binding(
						get: { KeymapDocument(config: library.config ?? config) },
						set: { library.update($0.config, undoManager: undoManager) }
					),
					entry: entry
				)
				// Fresh editor state (selected layer/key) for each keymap.
				.id(entry.id)
				.navigationTitle(entry.name)
				.navigationSubtitle(entry.source.map(Self.sourceLabel) ?? "")
			} else {
				WelcomeView(library: library, dropTargeted: dropTargeted)
					.navigationTitle("ZMK Local Builder")
			}
		}
		.frame(minWidth: 960, minHeight: 640)
		.dropDestination(for: URL.self) { urls, _ in
			guard let url = urls.first else { return false }
			library.importURL(url)
			return true
		} isTargeted: { dropTargeted = $0 }
		.overlay {
			if dropTargeted && library.current != nil {
				RoundedRectangle(cornerRadius: 12)
					.strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
					.background(Color.accentColor.opacity(0.06))
					.overlay { Label("Drop to add this keymap", systemImage: "square.and.arrow.down").font(.title3) }
					.padding(8)
					.allowsHitTesting(false)
			}
		}
		.sheet(item: $library.pendingImport) { pending in
			ImportChooser(
				candidates: pending.candidates,
				sourceName: pending.sourceName,
				onCancel: { library.pendingImport = nil },
				onChoose: { candidate in
					library.pendingImport = nil
					library.add(candidate)
				}
			)
		}
		.alert("Keymap", isPresented: Binding(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(library.errorMessage ?? "")
		}
	}
}

extension RootView {
	/// "~/…/ergodox/slicemk-20261020-200651" for a bundle JSON, the zip path for a zip entry.
	static func sourceLabel(_ source: String) -> String {
		let path = source.components(separatedBy: " › ").first ?? source
		var url = URL(fileURLWithPath: path)
		if url.lastPathComponent == KeymapImporter.keymapFileName { url.deleteLastPathComponent() }
		return "from " + (url.path as NSString).abbreviatingWithTildeInPath
	}
}

struct WelcomeView: View {
	@Bindable var library: KeymapLibrary
	let dropTargeted: Bool

	var body: some View {
		ScrollView {
			VStack(spacing: 28) {
				VStack(spacing: 10) {
					Image(nsImage: NSApp.applicationIconImage)
						.resizable()
						.frame(width: 88, height: 88)
					Text("ZMK Local Builder").font(.largeTitle.bold())
					Text("Add your keymap to edit it and build ZMK firmware on this Mac.\nThe app keeps its own copy, so the file you add is never changed.")
						.multilineTextAlignment(.center)
						.foregroundStyle(.secondary)
				}

				dropZone

				VStack(spacing: 10) {
					Text("Or start from a layout").font(.headline)
					HStack(spacing: 8) {
						ForEach(Preset.allCases) { preset in
							Button(preset.rawValue) { library.addPreset(preset) }
						}
					}
					.buttonStyle(.bordered)
				}

				if !library.entries.isEmpty {
					registered
				}
			}
			.padding(40)
			.frame(maxWidth: 720)
			.frame(maxWidth: .infinity)
		}
	}

	private var dropZone: some View {
		VStack(spacing: 14) {
			Image(systemName: "square.and.arrow.down.on.square")
				.font(.system(size: 40, weight: .light))
				.foregroundStyle(dropTargeted ? Color.accentColor : .secondary)
			Text(dropTargeted ? "Release to add" : "Drop a keymap here").font(.title3.weight(.semibold))
			Text("slicemk_keymap.json · SliceMK build .zip · a folder of build bundles")
				.font(.callout)
				.foregroundStyle(.secondary)
			Button {
				library.chooseAndImport()
			} label: {
				Label("Add Keymap File…", systemImage: "plus")
					.padding(.horizontal, 8)
			}
			.buttonStyle(.borderedProminent)
			.controlSize(.large)
			.keyboardShortcut("o", modifiers: .command)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 36)
		.background {
			RoundedRectangle(cornerRadius: 16)
				.fill(dropTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
		}
		.overlay {
			RoundedRectangle(cornerRadius: 16)
				.strokeBorder(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
		}
	}

	private var registered: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text("Registered keymaps").font(.headline)
			ForEach(library.entries) { entry in
				HStack {
					Image(systemName: "keyboard")
					VStack(alignment: .leading) {
						Text(entry.name)
						Text("Edited \(entry.updatedAt.formatted(date: .abbreviated, time: .shortened))")
							.font(.caption).foregroundStyle(.secondary)
					}
					Spacer()
					Button("Open") { library.open(entry.id) }
				}
				.padding(10)
				.background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
			}
		}
	}
}

/// Toolbar menu for switching and managing registered keymaps.
struct KeymapMenu: View {
	@Bindable var library: KeymapLibrary
	let onRename: () -> Void
	let onRemove: () -> Void

	var body: some View {
		Menu {
			Section("Keymaps") {
				ForEach(library.entries) { entry in
					Button {
						library.open(entry.id)
					} label: {
						if entry.id == library.current?.id { Label(entry.name, systemImage: "checkmark") } else { Text(entry.name) }
					}
				}
			}
			Divider()
			Button("Add Keymap File…") { library.chooseAndImport() }
			Menu("New from Layout") {
				ForEach(Preset.allCases) { preset in
					Button(preset.rawValue) { library.addPreset(preset) }
				}
			}
			Divider()
			Button("Rename…", action: onRename)
			Button("Export as slicemk_keymap.json…") { library.exportCurrent() }
			Button("Show Original File in Finder") { library.revealSource() }
				.disabled(library.current?.source == nil)
			Divider()
			Button("Remove from List…", role: .destructive, action: onRemove)
		} label: {
			Label(library.current?.name ?? "Keymaps", systemImage: "keyboard")
				.labelStyle(.titleAndIcon)
		}
		.help("Switch, add, export or remove keymaps")
	}
}
