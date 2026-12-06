import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZMKLocalCore

enum ImportPanel {
	/// Asks for a keymap JSON, a SliceMK build zip, or a folder of bundles.
	@MainActor
	static func choose() -> URL? {
		let panel = NSOpenPanel()
		panel.title = "Add Keymap"
		panel.message = "Choose slicemk_keymap.json, a SliceMK build .zip, or a folder containing them."
		panel.prompt = "Add"
		panel.canChooseFiles = true
		panel.canChooseDirectories = true
		panel.allowsMultipleSelection = false
		panel.allowedContentTypes = [.json, .zip, .folder]
		return panel.runModal() == .OK ? panel.url : nil
	}
}

struct ImportChooser: View {
	let candidates: [ImportCandidate]
	let sourceName: String
	let onCancel: () -> Void
	let onChoose: (ImportCandidate) -> Void

	@State private var selection: ImportCandidate.ID?

	private var selected: ImportCandidate? { candidates.first { $0.id == selection } }

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Add Keymap").font(.title2.bold())
			Text(candidates.count == 1
				? "Found a keymap in \(sourceName)."
				: "\(sourceName) contains \(candidates.count) keymaps. The newest is selected.")
				.foregroundStyle(.secondary)
			List(candidates, selection: $selection) { c in
				VStack(alignment: .leading, spacing: 2) {
					HStack {
						Text(c.title).font(.headline)
						if case .zipEntry = c.source { Text("zip").font(.caption).foregroundStyle(.secondary) }
						if c.bundledFirmware != nil { Image(systemName: "cpu").help("Bundle includes the firmware built by the web configurator") }
					}
					Text(c.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
					if let kconfig = c.config.kconfig, !kconfig.isEmpty {
						Text(kconfig.keys.sorted().joined(separator: ", ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
					}
				}
				.padding(.vertical, 2)
				.tag(c.id)
			}
			.frame(minHeight: 160)
			HStack {
				Spacer()
				Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
				Button("Add") { if let selected { onChoose(selected) } }
					.keyboardShortcut(.defaultAction)
					.disabled(selected == nil)
			}
		}
		.padding(20)
		.frame(minWidth: 560, minHeight: 360)
		.onAppear { selection = candidates.first?.id }
		.onChange(of: candidates.map(\.id)) { selection = candidates.first?.id }
	}
}

/// Edits the `Kconfig` map as text. Lines that do not parse are kept in the
/// editor (so typing is not interrupted) and listed as not applied.
struct KconfigEditor: View {
	@Binding var kconfig: [String: String]?
	@State private var text = ""
	@State private var invalid: [String] = []

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			CodeEditor(text: $text, monospaced: true, placeholder: "One option per line, e.g.\nCONFIG_ZMK_KEYBOARD_NAME=\"My ErgoDox\"\nCONFIG_ZMK_IDLE_TIMEOUT=60000")
			if !invalid.isEmpty {
				Label("Not applied: \(invalid.joined(separator: ", ")) (expected CONFIG_NAME=value)", systemImage: "exclamationmark.triangle.fill")
					.font(.caption)
					.foregroundStyle(.orange)
					.padding(.horizontal, 16)
					.padding(.bottom, 6)
			}
		}
		.onAppear { load() }
		.onChange(of: kconfig) {
			// Reload after undo or import, but not while the text already matches.
			if KeymapConfig.parseKconfig(text).map != (kconfig ?? [:]) { load() }
		}
		.onChange(of: text) {
			let parsed = KeymapConfig.parseKconfig(text)
			invalid = parsed.invalid
			let newValue: [String: String]? = parsed.map.isEmpty ? nil : parsed.map
			if newValue != kconfig { kconfig = newValue }
		}
	}

	private func load() {
		text = KeymapConfig.kconfigText(kconfig)
	}
}
