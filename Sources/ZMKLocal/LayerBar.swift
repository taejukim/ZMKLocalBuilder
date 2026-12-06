import SwiftUI
import ZMKLocalCore

struct LayerBar: View {
	@Binding var config: KeymapConfig
	@Binding var layerIndex: Int

	private enum NameAction: Identifiable {
		case rename, newBlank, newTransparent, duplicate
		var id: Self { self }
	}

	@State private var nameAction: NameAction?
	@State private var nameText = ""
	@State private var nameError: String?
	@State private var confirmDelete = false

	private var layer: Layer { config.layers[layerIndex] }

	var body: some View {
		HStack(spacing: 10) {
			Picker("Layer", selection: $layerIndex) {
				ForEach(Array(config.layers.enumerated()), id: \.offset) { i, layer in
					Text("#\(i) \(layer.name)\(i == 0 ? " (default)" : "")").tag(i)
				}
			}
			.frame(maxWidth: 280)

			ControlGroup {
				Button { move(-1) } label: { Label("Move Up", systemImage: "arrow.up") }
					.disabled(layerIndex == 0)
					.help("Move layer up (lower index)")
				Button { move(1) } label: { Label("Move Down", systemImage: "arrow.down") }
					.disabled(layerIndex == config.layers.count - 1)
					.help("Move layer down (higher index)")
			}
			.fixedSize()

			Button("Rename…") { ask(.rename, initial: layer.name) }
			Button("Duplicate…") { ask(.duplicate, initial: layer.name + " copy") }
			Menu("New Layer") {
				Button("Blank (&none)…") { ask(.newBlank, initial: "") }
				Button("Transparent (&trans)…") { ask(.newTransparent, initial: "") }
			}
			.fixedSize()
			.disabled(config.layers.count >= KeymapValidator.maxLayers)
			Button("Delete…", role: .destructive) { confirmDelete = true }
				.disabled(config.layers.count == 1)
			Spacer()
			Text("\(config.layers.count) layer\(config.layers.count == 1 ? "" : "s")")
				.foregroundStyle(.secondary)
		}
		.alert(alertTitle, isPresented: Binding(get: { nameAction != nil }, set: { if !$0 { nameAction = nil } })) {
			TextField("Layer name", text: $nameText)
			Button("OK") { commitName() }
			Button("Cancel", role: .cancel) {}
		} message: {
			Text(nameError ?? "Layer names are shown on the keyboard and used by layer keys.")
		}
		.confirmationDialog("Delete layer \"\(layer.name)\"?", isPresented: $confirmDelete) {
			Button("Delete Layer", role: .destructive) { deleteLayer() }
		} message: {
			Text("Keys on other layers that target it become &none.")
		}
	}

	private var alertTitle: String {
		switch nameAction {
		case .rename: "Rename Layer"
		case .duplicate: "Duplicate Layer"
		default: "New Layer"
		}
	}

	private func ask(_ action: NameAction, initial: String) {
		nameText = initial
		nameError = nil
		nameAction = action
	}

	private func commitName() {
		guard let action = nameAction else { return }
		let name = nameText.trimmingCharacters(in: .whitespaces)
		let taken = config.layers.enumerated().contains { $0.element.name == name && !(action == .rename && $0.offset == layerIndex) }
		if name.isEmpty || taken {
			nameError = name.isEmpty ? "Enter a name." : "\"\(name)\" is already used."
			// Re-present the prompt after this alert closes.
			DispatchQueue.main.async { nameAction = action }
			return
		}
		switch action {
		case .rename:
			let old = layer.name
			config.layers[layerIndex].name = name
			retarget(from: old) { _ in name }
		case .duplicate:
			insert(Layer(name: name, notes: layer.notes, keys: layer.keys))
		case .newBlank:
			insert(Layer(name: name, keys: Array(repeating: .none, count: layer.keys.count)))
		case .newTransparent:
			insert(Layer(name: name, keys: Array(repeating: .trans, count: layer.keys.count)))
		}
	}

	private func insert(_ new: Layer) {
		config.layers.append(new)
		layerIndex = config.layers.count - 1
	}

	private func move(_ delta: Int) {
		let target = layerIndex + delta
		guard config.layers.indices.contains(target) else { return }
		config.layers.swapAt(layerIndex, target)
		layerIndex = target
	}

	private func deleteLayer() {
		let name = layer.name
		config.layers.remove(at: layerIndex)
		retarget(from: name) { _ in nil }
		layerIndex = 0
	}

	/// Updates every layer argument that references `old`. Returning nil clears the key.
	private func retarget(from old: String, to replacement: (String) -> String?) {
		for li in config.layers.indices {
			for ki in config.layers[li].keys.indices {
				let key = config.layers[li].keys[ki]
				guard let behavior = BehaviorCatalog.get(key.behavior) else { continue }
				for (ai, kind) in behavior.args.enumerated() where kind == .layer && key.args.indices.contains(ai) && key.args[ai] == old {
					if let new = replacement(old) {
						config.layers[li].keys[ki].args[ai] = new
					} else {
						config.layers[li].keys[ki] = .none
						break
					}
				}
			}
		}
	}
}
