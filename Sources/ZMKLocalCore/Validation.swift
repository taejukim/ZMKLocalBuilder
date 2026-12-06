import Foundation

public struct ValidationIssue: Hashable, Sendable, Identifiable {
	public enum Severity: Sendable { case error, warning }

	public let severity: Severity
	public let layer: Int?
	public let key: Int?
	public let message: String

	public var id: String { "\(layer ?? -1)-\(key ?? -1)-\(message)" }

	public var location: String {
		switch (layer, key) {
		case let (l?, k?): "Layer #\(l), key \(k + 1)"
		case let (l?, nil): "Layer #\(l)"
		default: "Keymap"
		}
	}
}

public enum KeymapValidator {
	public static let maxLayers = 32

	public static func validate(_ config: KeymapConfig, layout: KeyboardLayout) -> [ValidationIssue] {
		var issues: [ValidationIssue] = []
		func error(_ message: String, layer: Int? = nil, key: Int? = nil) {
			issues.append(ValidationIssue(severity: .error, layer: layer, key: key, message: message))
		}
		func warning(_ message: String, layer: Int? = nil, key: Int? = nil) {
			issues.append(ValidationIssue(severity: .warning, layer: layer, key: key, message: message))
		}

		if config.layers.isEmpty { error("The keymap needs at least one layer.") }
		if config.layers.count > maxLayers { error("ZMK supports at most \(maxLayers) layers.") }
		if config.board.isEmpty || config.shield.isEmpty { error("Choose a build target (board and shield).") }

		var seen = Set<String>()
		let layerIndex = Dictionary(config.layers.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
		for (li, layer) in config.layers.enumerated() {
			if layer.name.trimmingCharacters(in: .whitespaces).isEmpty { error("Layer name is empty.", layer: li) }
			if !seen.insert(layer.name).inserted { error("Layer name \"\(layer.name)\" is used more than once.", layer: li) }
			if layer.keys.count != layout.keyCount {
				error("Layer has \(layer.keys.count) keys but \(layout.name) needs \(layout.keyCount).", layer: li)
				continue
			}
			for (ki, binding) in layer.keys.enumerated() {
				guard let behavior = BehaviorCatalog.get(binding.behavior) else {
					error("Unknown behavior \(binding.behavior). Use the Custom Binding behavior for raw ZMK bindings.", layer: li, key: ki)
					continue
				}
				if binding.args.count != behavior.args.count {
					error("\(behavior.title) needs \(behavior.args.count) parameter(s).", layer: li, key: ki)
					continue
				}
				for (ai, kind) in behavior.args.enumerated() {
					let value = binding.args[ai]
					let caption = behavior.argLabels.indices.contains(ai) ? behavior.argLabels[ai] : kind.rawValue
					if value.trimmingCharacters(in: .whitespaces).isEmpty {
						error("\(behavior.title): \(caption) is empty.", layer: li, key: ki)
						continue
					}
					switch kind {
					case .key:
						for token in value.split(separator: " ") where KeyCodeCatalog.lookup(String(token)) == nil {
							error("Unknown key code \(token).", layer: li, key: ki)
						}
					case .layer:
						if let target = layerIndex[value] {
							if behavior.id != "&to", target < li {
								warning("\(behavior.title) targets \"\(value)\", which is below this layer; it may not activate as expected. Consider moving it or using To Layer.", layer: li, key: ki)
							}
						} else {
							error("Layer \"\(value)\" does not exist.", layer: li, key: ki)
						}
					case .string:
						if let problem = MacroBuilder.problem(in: value, behavior: behavior.id) {
							error(problem, layer: li, key: ki)
						}
					case .custom:
						if !value.trimmingCharacters(in: .whitespaces).hasPrefix("&") {
							error("Custom binding must start with &, e.g. &macro_1.", layer: li, key: ki)
						}
					case .bluetooth, .output, .mouseButton, .mouseMove, .mouseScroll:
						if !kind.choices.contains(where: { $0.value == value }) {
							error("Unsupported value \(value).", layer: li, key: ki)
						}
					}
				}
			}
		}

		for (field, label) in [(config.advanced.mouseMove, "Mouse movement speed"), (config.advanced.mouseScroll, "Mouse scroll speed")]
		where !field.isEmpty && (Int(field) ?? 0) <= 0 {
			error("\(label) must be a positive whole number.")
		}
		if !config.advanced.btParams.isEmpty, AdvancedSettings.parseBTParams(config.advanced.btParams) == nil {
			error("BT connection parameters must look like interval/latency/timeout, e.g. 6/399/900.")
		}
		for (key, value) in (config.kconfig ?? [:]).sorted(by: { $0.key < $1.key }) {
			if KeymapConfig.parseKconfig("\(key)=\(value)").invalid.isEmpty == false || value.contains("\n") {
				error("Kconfig entry \(key)=\(value) should look like CONFIG_NAME=value.")
			}
		}
		return issues
	}
}

extension AdvancedSettings {
	static func parseBTParams(_ text: String) -> (interval: Int, latency: Int, timeout: Int)? {
		let parts = text.split(separator: "/").compactMap { Int($0) }
		guard parts.count == 3, parts.allSatisfy({ $0 >= 0 }) else { return nil }
		return (parts[0], parts[1], parts[2])
	}
}
