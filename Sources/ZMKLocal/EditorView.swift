import AppKit
import SwiftUI
import ZMKLocalCore

enum BottomTab: String, CaseIterable, Identifiable {
	case notes = "Layer Notes"
	case custom = "Custom DeviceTree"
	case kconfig = "Kconfig"
	case preview = "Generated Keymap"
	case problems = "Problems"
	case log = "Build Log"

	var id: String { rawValue }
}

struct EditorView: View {
	@Binding var document: KeymapDocument
	let entry: KeymapEntry

	@State private var layerIndex = 0
	@State private var keyIndex: Int?
	@State private var bottomTab: BottomTab = .notes
	@State private var showInspector = true
	@State private var showAdvanced = false
	@State private var showCustomTarget = false
	@State private var showFlash = false
	@State private var confirmFirstBuild = false
	@State private var alertMessage: String?
	@State private var clipboard: KeyBinding?
	@State private var renameText = ""
	@State private var showRename = false
	@State private var confirmRemove = false
	@AppStorage("firmwareRevision") private var revision = FirmwareRevision.defaultRevision.revision

	private var toolchain: ToolchainService { .shared }
	private var layout: KeyboardLayout { KeyboardLayout.named(document.config.keyboard) ?? .ergodox }
	private var issues: [ValidationIssue] { KeymapValidator.validate(document.config, layout: layout) }

	var body: some View {
		let issues = self.issues
		VStack(spacing: 0) {
			LayerBar(config: config, layerIndex: $layerIndex)
				.padding(.horizontal, 16)
				.padding(.vertical, 10)
			Divider()
			VSplitView {
				VStack(spacing: 0) {
					GeometryReader { geo in
						let unit = fittedUnit(for: geo.size)
						ScrollView([.horizontal, .vertical]) {
							KeyboardView(
								layout: layout,
								layer: document.config.layers[safeLayer],
								unit: unit,
								selected: keyIndex,
								issueKeys: Set(issues.filter { $0.layer == safeLayer }.compactMap(\.key)),
								onSelect: { keyIndex = $0; showInspector = true },
								contextMenu: keyContextMenu
							)
							.padding(keyboardPadding)
							.frame(minWidth: geo.size.width, minHeight: geo.size.height)
						}
					}
					.background(Color(nsColor: .underPageBackgroundColor))
					Divider()
					BehaviorLegend()
						.padding(.horizontal, 16)
						.padding(.vertical, 6)
				}
				.frame(maxWidth: .infinity, minHeight: 280, idealHeight: 520)
				bottomPanel(issues: issues)
					.frame(minHeight: 120, idealHeight: 200, maxHeight: 340)
			}
		}
		.inspector(isPresented: $showInspector) {
			KeyInspector(config: config, layerIndex: safeLayer, keyIndex: keyIndex, issues: issues)
				.inspectorColumnWidth(min: 300, ideal: 340, max: 460)
		}
		.toolbar { toolbarContent(issues: issues) }
		.sheet(isPresented: $showAdvanced) {
			AdvancedSettingsView(config: config)
		}
		.sheet(isPresented: $showCustomTarget) {
			CustomTargetView(config: config, revision: $revision)
		}
		.sheet(isPresented: $showFlash) {
			FlashView(artifact: toolchain.lastArtifact, config: document.config)
		}
		.alert("Rename Keymap", isPresented: $showRename) {
			TextField("Name", text: $renameText)
			Button("Rename") { KeymapLibrary.shared.rename(entry.id, to: renameText) }
			Button("Cancel", role: .cancel) {}
		}
		.confirmationDialog("Remove \"\(entry.name)\" from the list?", isPresented: $confirmRemove) {
			Button("Remove Keymap", role: .destructive) { KeymapLibrary.shared.remove(entry.id) }
		} message: {
			Text("The app's copy is deleted. The original file you added is not touched. Export the keymap first if you want to keep your edits.")
		}
		.alert("First build", isPresented: $confirmFirstBuild) {
			Button("Download and Build") { Task { await runBuild() } }
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("The first build installs the Zephyr SDK and fetches ZMK sources for \(revision) into \(toolchain.paths.home.path) (about 2 GB). Later builds take about 20–40 seconds.")
		}
		.alert("Cannot build", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(alertMessage ?? "")
		}
		.onChange(of: layerIndex) { keyIndex = nil }
		.onChange(of: document.config.layers.count) {
			if layerIndex >= document.config.layers.count { layerIndex = max(0, document.config.layers.count - 1) }
		}
	}

	/// The document's config, written only when a value really changes. SwiftUI
	/// controls (e.g. a text field gaining focus) write back unchanged values,
	/// and every write marks the document edited and triggers autosave.
	private var config: Binding<KeymapConfig> {
		Binding(
			get: { document.config },
			set: { newValue in
				if newValue != document.config { document.config = newValue }
			}
		)
	}

	private var safeLayer: Int { min(layerIndex, max(0, document.config.layers.count - 1)) }

	private let keyboardPadding: CGFloat = 20

	/// Key size that fits the whole keyboard in the visible area, within readable bounds.
	private func fittedUnit(for size: CGSize) -> CGFloat {
		let w = (size.width - keyboardPadding * 2) / CGFloat(layout.width)
		let h = (size.height - keyboardPadding * 2) / CGFloat(layout.height)
		return min(64, max(34, min(w, h)))
	}

	@ToolbarContentBuilder
	private func toolbarContent(issues: [ValidationIssue]) -> some ToolbarContent {
		ToolbarItemGroup(placement: .navigation) {
			KeymapMenu(
				library: .shared,
				onRename: { renameText = entry.name; showRename = true },
				onRemove: { confirmRemove = true }
			)
			targetMenu
			revisionMenu
		}
		ToolbarItemGroup(placement: .primaryAction) {
			Button { showAdvanced = true } label: { Label("Advanced Settings", systemImage: "gearshape") }
				.help("Logging, key rollover, mouse speed, Bluetooth parameters")
			if toolchain.isBusy {
				Button { toolchain.cancel() } label: { Label("Cancel", systemImage: "stop.fill") }
					.help("Stop \(toolchain.busyTitle ?? "the running task")")
				ProgressView().controlSize(.small)
			} else {
				Button { startBuild(issues: issues) } label: { Label("Build", systemImage: "hammer.fill") }
					.labelStyle(.titleAndIcon)
					.buttonStyle(.borderedProminent)
					.keyboardShortcut("b", modifiers: .command)
					.help("Build the firmware locally (⌘B)")
			}
			Button { showFlash = true } label: { Label("Flash", systemImage: "bolt.fill") }
				.disabled(toolchain.lastArtifact == nil || toolchain.isBusy)
				.help("Copy the last firmware to a keyboard in bootloader mode")
			Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
		}
	}

	private var currentTarget: BuildTarget? {
		BuildTarget.ergodoxTargets.first { $0.board == document.config.board && $0.shield == document.config.shield }
	}

	private var targetMenu: some View {
		Menu {
			ForEach(BuildTarget.Kind.allCases, id: \.self) { kind in
				Section(kind.rawValue) {
					ForEach(BuildTarget.ergodoxTargets.filter { $0.kind == kind }) { target in
						Button {
							document.config.board = target.board
							document.config.shield = target.shield
						} label: {
							if target == currentTarget { Label(target.name, systemImage: "checkmark") } else { Text(target.name) }
						}
					}
				}
			}
			Divider()
			Button("Custom Board/Shield…") { showCustomTarget = true }
		} label: {
			Label(currentTarget?.name ?? "\(document.config.board) / \(document.config.shield)", systemImage: "cpu")
				.labelStyle(.titleAndIcon)
		}
		.help("Build target: the dongle, or the left half when running without a dongle")
	}

	private var revisionMenu: some View {
		Menu {
			ForEach(FirmwareRevision.known) { r in
				Button {
					revision = r.revision
				} label: {
					if r.revision == revision { Label(r.title, systemImage: "checkmark") } else { Text(r.title) }
				}
			}
			Divider()
			Button("Other Revision…") { showCustomTarget = true }
		} label: {
			Label("ZMK \(revision)", systemImage: "point.3.connected.trianglepath.dotted")
				.labelStyle(.titleAndIcon)
		}
		.help("Firmware revision of github.com/slicemk/zmk")
	}

	@ViewBuilder
	private func bottomPanel(issues: [ValidationIssue]) -> some View {
		VStack(spacing: 0) {
			Picker("", selection: $bottomTab) {
				ForEach(BottomTab.allCases) { tab in
					if tab == .problems, !issues.isEmpty {
						Text("Problems (\(issues.count))").tag(tab)
					} else {
						Text(tab.rawValue).tag(tab)
					}
				}
			}
			.pickerStyle(.segmented)
			.labelsHidden()
			.padding(.horizontal, 16)
			.padding(.vertical, 8)

			switch bottomTab {
			case .notes:
				CodeEditor(text: config.layers[safeLayer].notes, monospaced: false, placeholder: "Notes for layer \(document.config.layers[safeLayer].name)")
			case .custom:
				CodeEditor(text: config.custom, monospaced: true, placeholder: "DeviceTree code inserted into the keymap, e.g. macros or combos.")
			case .kconfig:
				KconfigEditor(kconfig: config.kconfig)
			case .preview:
				GeneratedPreview(config: document.config)
			case .problems:
				ProblemsList(issues: issues) { issue in
					if let l = issue.layer { layerIndex = l }
					keyIndex = issue.key
					showInspector = true
				}
			case .log:
				BuildLogView()
			}
		}
		// Every tab fills the panel from the top, whatever size its content prefers.
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
	}

	@ViewBuilder
	private func keyContextMenu(_ index: Int) -> some View {
		Button("Copy Key") { clipboard = document.config.layers[safeLayer].keys[index] }
		Button("Paste Key") {
			if let clipboard { document.config.layers[safeLayer].keys[index] = clipboard }
		}
		.disabled(clipboard == nil)
		Divider()
		Button("Set to None (&none)") { document.config.layers[safeLayer].keys[index] = .none }
		Button("Set to Transparent (&trans)") { document.config.layers[safeLayer].keys[index] = .trans }
	}

	private func startBuild(issues: [ValidationIssue]) {
		let errors = issues.filter { $0.severity == .error }
		if !errors.isEmpty {
			bottomTab = .problems
			alertMessage = "Fix \(errors.count) problem(s) listed under Problems before building."
			return
		}
		if let status = toolchain.status, status.baseReady, status.hasWorkspace(revision) {
			Task { await runBuild() }
		} else {
			confirmFirstBuild = true
		}
	}

	private func runBuild() async {
		bottomTab = .log
		if await toolchain.build(config: document.config, revision: revision) != nil {
			// Present the flash sheet only while the user is here; otherwise bounce the Dock icon.
			if NSApp.isActive {
				showFlash = true
			} else {
				NSApp.requestUserAttention(.informationalRequest)
			}
		} else if let error = toolchain.lastError {
			alertMessage = error
		}
	}
}

/// Plain-text editor with a placeholder, used for notes and code.
struct CodeEditor: View {
	@Binding var text: String
	let monospaced: Bool
	let placeholder: String

	var body: some View {
		ZStack(alignment: .topLeading) {
			TextEditor(text: $text)
				.font(monospaced ? .system(.body, design: .monospaced) : .body)
				.scrollContentBackground(.hidden)
				.autocorrectionDisabled(monospaced)
			if text.isEmpty {
				Text(placeholder)
					.foregroundStyle(.tertiary)
					.padding(.horizontal, 5)
					.allowsHitTesting(false)
			}
		}
		.padding(.horizontal, 12)
		.padding(.bottom, 8)
	}
}

struct GeneratedPreview: View {
	let config: KeymapConfig

	var body: some View {
		let result = Result { try KeymapGenerator.generate(config) }
		ScrollView {
			Group {
				switch result {
				case .success(let sources):
					Text("// \(sources.keymapFileName)\n\(sources.keymap)\n# \(sources.confFileName)\n\(sources.conf)"
						+ (sources.snippets.isEmpty ? "" : "\n# west build -S \(sources.snippets.joined(separator: " -S "))"))
				case .failure(let error):
					Text(error.localizedDescription).foregroundStyle(.red)
				}
			}
			.font(.system(.callout, design: .monospaced))
			.textSelection(.enabled)
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 16)
			.padding(.bottom, 12)
		}
	}
}

struct ProblemsList: View {
	let issues: [ValidationIssue]
	let onSelect: (ValidationIssue) -> Void

	var body: some View {
		if issues.isEmpty {
			// Compact on purpose: a full-size empty state does not fit the bottom panel.
			Label("No problems. The keymap is ready to build.", systemImage: "checkmark.circle.fill")
				.foregroundStyle(.secondary)
				.symbolRenderingMode(.multicolor)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				.padding(.horizontal, 16)
				.padding(.top, 4)
		} else {
			List(issues) { issue in
				Button { onSelect(issue) } label: {
					HStack(alignment: .firstTextBaseline) {
						Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
							.foregroundStyle(issue.severity == .error ? .red : .orange)
						Text(issue.location).monospacedDigit().foregroundStyle(.secondary)
						Text(issue.message)
					}
				}
				.buttonStyle(.plain)
			}
		}
	}
}

struct BuildLogView: View {
	private var toolchain: ToolchainService { .shared }

	var body: some View {
		VStack(spacing: 0) {
			ScrollViewReader { proxy in
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 1) {
						ForEach(toolchain.log) { line in
							Text(line.text)
								.font(.system(.caption, design: .monospaced).weight(line.kind == .step ? .bold : .regular))
								.foregroundStyle(color(line.kind))
								.textSelection(.enabled)
								.id(line.id)
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 16)
				}
				.onChange(of: toolchain.log.last?.id) {
					if let id = toolchain.log.last?.id { proxy.scrollTo(id, anchor: .bottom) }
				}
			}
			HStack {
				if let title = toolchain.busyTitle {
					ProgressView().controlSize(.small)
					Text(title).foregroundStyle(.secondary)
				} else if let artifact = toolchain.lastArtifact {
					Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
					Text(artifact.lastPathComponent)
					Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([artifact]) }
						.buttonStyle(.link)
				}
				Spacer()
				Button("Clear") { toolchain.clearLog() }.disabled(toolchain.isBusy)
			}
			.font(.callout)
			.padding(.horizontal, 16)
			.padding(.vertical, 6)
		}
	}

	private func color(_ kind: LogLine.Kind) -> Color {
		switch kind {
		case .step: .primary
		case .error: .red
		case .warning: .orange
		case .plain: .secondary
		}
	}
}

struct BehaviorLegend: View {
	var body: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 6) {
				ForEach(BehaviorCatalog.all.filter { $0.id != "&kp" }) { behavior in
					Text(behavior.isExtension ? behavior.title : behavior.id)
						.font(.caption2.monospaced())
						.padding(.horizontal, 6)
						.padding(.vertical, 2)
						.background(RoundedRectangle(cornerRadius: 4).fill(behavior.color))
						.foregroundStyle(behavior.lightText ? .white : .black)
						.help(behavior.menuTitle)
				}
			}
		}
	}
}

extension Behavior {
	var color: Color { Color(red: fill.red, green: fill.green, blue: fill.blue) }
}
