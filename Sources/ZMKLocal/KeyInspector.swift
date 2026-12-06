import SwiftUI
import ZMKLocalCore

struct KeyInspector: View {
	@Binding var config: KeymapConfig
	let layerIndex: Int
	let keyIndex: Int?
	let issues: [ValidationIssue]

	var body: some View {
		if let keyIndex, config.layers.indices.contains(layerIndex), config.layers[layerIndex].keys.indices.contains(keyIndex) {
			KeyForm(
				key: $config.layers[layerIndex].keys[keyIndex],
				layerNames: config.layers.map(\.name),
				title: "Layer #\(layerIndex) · Key \(keyIndex + 1)",
				issues: issues.filter { $0.layer == layerIndex && $0.key == keyIndex }
			)
			.id("\(layerIndex)-\(keyIndex)")
		} else {
			ContentUnavailableView("No key selected", systemImage: "keyboard", description: Text("Click a key to configure it."))
		}
	}
}

private struct KeyForm: View {
	@Binding var key: KeyBinding
	let layerNames: [String]
	let title: String
	let issues: [ValidationIssue]

	private var behavior: Behavior? { BehaviorCatalog.get(key.behavior) }

	var body: some View {
		Form {
			Section(title) {
				Picker("Behavior", selection: behaviorBinding) {
					if behavior == nil {
						Text("Unknown: \(key.behavior)").tag(key.behavior)
					}
					ForEach(BehaviorCatalog.grouped(), id: \.0) { group, behaviors in
						Section(group.rawValue) {
							ForEach(behaviors) { b in Text(b.menuTitle).tag(b.id) }
						}
					}
				}
			}

			if let behavior {
				ForEach(Array(behavior.args.enumerated()), id: \.offset) { i, kind in
					Section(caption(behavior, i, kind)) {
						argEditor(kind: kind, index: i, behavior: behavior)
					}
				}
			}

			if !issues.isEmpty {
				Section {
					ForEach(issues) { issue in
						Label(issue.message, systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
							.foregroundStyle(issue.severity == .error ? .red : .orange)
					}
				}
			}

			Section("Label") {
				TextField("Name", text: $key.name, prompt: Text(KeyBinding(key.behavior, key.args).displayLabel))
				Text("Shown on the key in this editor only.").font(.caption).foregroundStyle(.secondary)
			}
			Section("Notes") {
				TextEditor(text: $key.notes).frame(minHeight: 60)
			}
			Section {
				LabeledContent("ZMK binding") {
					Text(([key.behavior] + key.args).joined(separator: " "))
						.font(.system(.callout, design: .monospaced))
						.textSelection(.enabled)
				}
			}
		}
		.formStyle(.grouped)
	}

	private func caption(_ behavior: Behavior, _ i: Int, _ kind: ArgKind) -> String {
		behavior.argLabels.indices.contains(i) ? "\(behavior.argLabels[i]) · \(kind.rawValue)" : kind.rawValue
	}

	/// Changing behavior keeps arguments whose kind is unchanged, like the web editor.
	private var behaviorBinding: Binding<String> {
		Binding(
			get: { key.behavior },
			set: { newID in
				guard let new = BehaviorCatalog.get(newID) else { return }
				let oldKinds = behavior?.args ?? []
				key.args = new.args.enumerated().map { i, kind in
					i < oldKinds.count && oldKinds[i] == kind && i < key.args.count ? key.args[i] : ""
				}
				key.behavior = newID
			}
		)
	}

	private func arg(_ i: Int) -> Binding<String> {
		Binding(
			get: { key.args.indices.contains(i) ? key.args[i] : "" },
			set: { value in
				while key.args.count <= i { key.args.append("") }
				key.args[i] = value
			}
		)
	}

	@ViewBuilder
	private func argEditor(kind: ArgKind, index i: Int, behavior: Behavior) -> some View {
		switch kind {
		case .key:
			KeyCodeField(value: arg(i), modifiersOnly: behavior.id == "&mt" && i == 0)
			if i == 0 && behavior.args.count == 1 {
				Link("ZMK key code reference", destination: URL(string: "https://zmk.dev/docs/keymaps/list-of-keycodes")!)
					.font(.caption)
			}
		case .layer:
			Picker("Layer", selection: arg(i)) {
				if !layerNames.contains(arg(i).wrappedValue) { Text("Choose…").tag(arg(i).wrappedValue) }
				ForEach(Array(layerNames.enumerated()), id: \.offset) { n, name in
					Text("#\(n) \(name)").tag(name)
				}
			}
		case .custom:
			TextField("Binding", text: arg(i), prompt: Text("&macro_1"))
				.font(.system(.body, design: .monospaced))
			Text("Any ZMK binding, e.g. a macro defined under Custom DeviceTree.").font(.caption).foregroundStyle(.secondary)
		case .string:
			TextEditor(text: arg(i))
				.font(.system(.body, design: .monospaced))
				.frame(minHeight: 50)
			Text(stringHint(behavior.id)).font(.caption).foregroundStyle(.secondary)
		case .bluetooth, .output, .mouseButton, .mouseMove, .mouseScroll:
			Picker(kind.rawValue, selection: arg(i)) {
				if !kind.choices.contains(where: { $0.value == arg(i).wrappedValue }) { Text("Choose…").tag(arg(i).wrappedValue) }
				ForEach(kind.choices, id: \.value) { choice in Text(choice.title).tag(choice.value) }
			}
		}
	}

	private func stringHint(_ id: String) -> String {
		let privacy = "Do not store passwords: the keymap is not private."
		switch id {
		case "$ascii_string": return "Typed with a US layout. Newlines press Enter. \(privacy)"
		case "$unicode_string_windows": return "Alt + numpad codes (Num Lock on); code points up to 255 only. \(privacy)"
		case "$unicode_string_wincompose": return "Requires WinCompose with Right Alt as the compose key. \(privacy)"
		default: return "Uses Ctrl+Shift+U input (IBus/GTK). \(privacy)"
		}
	}
}

/// Edits a key expression: modifier checkboxes plus a primary key.
struct KeyCodeField: View {
	@Binding var value: String
	var modifiersOnly = false

	@State private var showPicker = false
	@State private var detecting = false
	@State private var monitor: Any?

	private var expr: KeyExpression { KeyExpression(parsing: value) }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Button {
					showPicker = true
				} label: {
					HStack {
						Text(expr.primary.map { KeyCodeCatalog.lookup($0)?.name ?? $0 } ?? "Choose key…")
							.font(.system(.body, design: .monospaced))
						Spacer()
						Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
					}
				}
				.popover(isPresented: $showPicker, arrowEdge: .leading) {
					KeyCodePicker(selection: expr.primary) { picked in
						var e = expr
						e.primary = picked
						value = e.text
						showPicker = false
					}
				}
				Button(detecting ? "Press a key…" : "Detect") { detecting ? stopDetecting() : startDetecting() }
					.help("Press the key combination on your Mac keyboard")
			}
			if let primary = expr.primary, let summary = KeyCodeCatalog.lookup(primary)?.summary, !summary.isEmpty {
				Text(summary).font(.caption).foregroundStyle(.secondary)
			}
			Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
				GridRow {
					Text("")
					ForEach(KeyCodeCatalog.modifiers.prefix(4)) { m in
						Text("\(m.symbol) \(m.title)").font(.caption).foregroundStyle(.secondary)
					}
				}
				ForEach([false, true], id: \.self) { right in
					GridRow {
						Text(right ? "Right" : "Left").font(.caption)
						ForEach(KeyCodeCatalog.modifiers.filter { $0.isRight == right }) { m in
							Toggle(m.title, isOn: modifierBinding(m.keyName)).labelsHidden()
						}
					}
				}
			}
			if modifiersOnly {
				Text("Hold usually sends a modifier, e.g. Left Control.").font(.caption).foregroundStyle(.secondary)
			}
		}
		.onDisappear(perform: stopDetecting)
	}

	private func modifierBinding(_ name: String) -> Binding<Bool> {
		Binding(
			get: { expr.modifiers.contains(name) },
			set: { on in
				var e = expr
				e.modifiers.removeAll { $0 == name }
				if on { e.modifiers.append(name) }
				// Keep the canonical order of the web editor (left ⌃⇧⌥⌘, then right).
				let order = KeyCodeCatalog.modifiers.map(\.keyName)
				e.modifiers.sort { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
				value = e.text
			}
		)
	}

	private func startDetecting() {
		detecting = true
		var held: [String] = []
		monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
			if event.type == .flagsChanged {
				if let mod = MacKeyCodes.modifier(for: event.keyCode) {
					if held.contains(mod) {
						// Releasing a modifier before any other key selects the modifiers alone.
						value = KeyExpression(modifiers: held).text
						stopDetecting()
					} else {
						held.append(mod)
					}
				}
				return nil
			}
			if let key = MacKeyCodes.zmkName(for: event.keyCode) {
				value = KeyExpression(modifiers: held, primary: key).text
				stopDetecting()
			}
			return nil
		}
	}

	private func stopDetecting() {
		detecting = false
		if let monitor { NSEvent.removeMonitor(monitor) }
		monitor = nil
	}
}

struct KeyCodePicker: View {
	let selection: String?
	let onPick: (String) -> Void

	@State private var query = ""

	var body: some View {
		VStack(spacing: 0) {
			TextField("Search key codes", text: $query)
				.textFieldStyle(.roundedBorder)
				.padding(10)
			List {
				ForEach(KeyCategory.allCases, id: \.self) { category in
					let keys = filtered(category)
					if !keys.isEmpty {
						Section(category.title) {
							ForEach(keys) { key in
								Button { onPick(key.name) } label: {
									HStack {
										Text(KeyCodeCatalog.label(for: key.name)).frame(width: 52, alignment: .leading)
										VStack(alignment: .leading) {
											Text(key.name).font(.system(.body, design: .monospaced))
											if !key.summary.isEmpty {
												Text(key.summary).font(.caption).foregroundStyle(.secondary)
											}
										}
										Spacer()
										if key.name == selection { Image(systemName: "checkmark") }
									}
									.contentShape(Rectangle())
								}
								.buttonStyle(.plain)
							}
						}
					}
				}
			}
		}
		.frame(width: 380, height: 460)
	}

	private func filtered(_ category: KeyCategory) -> [KeyCode] {
		let q = query.trimmingCharacters(in: .whitespaces).lowercased()
		return KeyCodeCatalog.all.filter { key in
			key.category == category && (q.isEmpty
				|| key.name.lowercased().contains(q)
				|| key.aliases.contains { $0.lowercased().contains(q) }
				|| key.summary.lowercased().contains(q)
				|| KeyCodeCatalog.label(for: key.name).lowercased() == q)
		}
	}
}
