import Foundation

/// Kind of value a behavior parameter takes. Raw values match the web configurator.
public enum ArgKind: String, Sendable {
	case key = "Key"
	case layer = "Layer"
	case custom = "Custom"
	case string = "String"
	case bluetooth = "Bluetooth"
	case output = "Output"
	case mouseButton = "Mouse Key"
	case mouseMove = "Mouse Movement"
	case mouseScroll = "Mouse Scroll"

	public struct Choice: Sendable, Hashable {
		public let value: String
		public let title: String
	}

	/// Fixed choices for enumerated argument kinds.
	public var choices: [Choice] {
		switch self {
		case .bluetooth:
			(0...4).map { Choice(value: "BT_SEL \($0)", title: "Profile \($0)") } + [
				Choice(value: "BT_PRV", title: "Previous Profile"),
				Choice(value: "BT_NXT", title: "Next Profile"),
				Choice(value: "BT_CLR", title: "Clear Active Profile"),
				Choice(value: "BT_CLR_ALL", title: "Clear All Profiles"),
			]
		case .output:
			[
				Choice(value: "OUT_USB", title: "Prefer USB"),
				Choice(value: "OUT_BLE", title: "Prefer Bluetooth"),
				Choice(value: "OUT_TOG", title: "Toggle USB/Bluetooth"),
			]
		case .mouseButton:
			[
				Choice(value: "LCLK", title: "Left Click"),
				Choice(value: "MCLK", title: "Middle Click"),
				Choice(value: "RCLK", title: "Right Click"),
				Choice(value: "MB4", title: "Button 4"),
				Choice(value: "MB5", title: "Button 5"),
			]
		case .mouseMove:
			[
				Choice(value: "MOVE_LEFT", title: "Cursor Left"),
				Choice(value: "MOVE_DOWN", title: "Cursor Down"),
				Choice(value: "MOVE_UP", title: "Cursor Up"),
				Choice(value: "MOVE_RIGHT", title: "Cursor Right"),
			]
		case .mouseScroll:
			[
				Choice(value: "SCRL_LEFT", title: "Scroll Left"),
				Choice(value: "SCRL_DOWN", title: "Scroll Down"),
				Choice(value: "SCRL_UP", title: "Scroll Up"),
				Choice(value: "SCRL_RIGHT", title: "Scroll Right"),
			]
		case .key, .layer, .custom, .string:
			[]
		}
	}
}

public enum BehaviorGroup: String, CaseIterable, Sendable {
	case basic = "Basic"
	case keyboard = "Keyboard"
	case layer = "Layer"
	case device = "Device"
	case stringMacro = "String Macro"
	case misc = "Miscellaneous"
	case mouse = "Mouse"
	case custom = "Custom"
}

public struct RGBColor: Hashable, Sendable {
	public let red: Double, green: Double, blue: Double

	public init(hex: UInt32) {
		red = Double((hex >> 16) & 0xff) / 255
		green = Double((hex >> 8) & 0xff) / 255
		blue = Double(hex & 0xff) / 255
	}
}

public struct Behavior: Identifiable, Hashable, Sendable {
	/// `&kp`, `&mt`, … or a `$`-prefixed behavior that the generator expands.
	public let id: String
	public let title: String
	public let group: BehaviorGroup
	public let args: [ArgKind]
	/// Per-argument captions, e.g. Hold/Tap.
	public let argLabels: [String]
	public let fill: RGBColor
	public let lightText: Bool

	public var isExtension: Bool { id.hasPrefix("$") }

	public var menuTitle: String { isExtension ? title : "\(title) (\(id))" }
}

public enum BehaviorCatalog {
	private static func b(
		_ id: String, _ title: String, _ group: BehaviorGroup, _ args: [ArgKind] = [],
		labels: [String] = [], fill: UInt32, light: Bool = false
	) -> Behavior {
		Behavior(id: id, title: title, group: group, args: args, argLabels: labels, fill: RGBColor(hex: fill), lightText: light)
	}

	public static let all: [Behavior] = [
		b("&none", "None", .basic, fill: 0x3a3a3c, light: true),
		b("&trans", "Transparent", .basic, fill: 0x8e8e93, light: true),

		b("&kp", "Key Press", .keyboard, [.key], fill: 0xf2f2f7),
		b("&kt", "Key Toggle", .keyboard, [.key], fill: 0x8e3a9d, light: true),
		b("&sk", "Sticky Key", .keyboard, [.key], fill: 0x8e3a9d, light: true),
		b("&mt", "Mod Tap", .keyboard, [.key, .key], labels: ["Hold", "Tap"], fill: 0xdcd0f5),
		b("&caps_word", "Caps Word", .keyboard, fill: 0x8e3a9d, light: true),

		b("&mo", "Momentary Layer", .layer, [.layer], fill: 0xffe07a),
		b("&lt", "Layer Tap", .layer, [.layer, .key], labels: ["Hold", "Tap"], fill: 0xffe07a),
		b("&to", "To Layer", .layer, [.layer], fill: 0xffc94d),
		b("&tog", "Toggle Layer", .layer, [.layer], fill: 0xffc94d),
		b("&sl", "Sticky Layer", .layer, [.layer], fill: 0xffe07a),

		b("&bt", "Bluetooth", .device, [.bluetooth], fill: 0xcfe3ff),
		b("&out", "Output Selection", .device, [.output], fill: 0xcfe3ff),

		b("$ascii_string", "ASCII String", .stringMacro, [.string], fill: 0xffc8d6),
		b("$unicode_string_windows", "Unicode String [Windows]", .stringMacro, [.string], fill: 0xffc8d6),
		b("$unicode_string_wincompose", "Unicode String [WinCompose]", .stringMacro, [.string], fill: 0xffc8d6),
		b("$unicode_string_linux", "Unicode String [Linux]", .stringMacro, [.string], fill: 0xffc8d6),

		b("&bootloader", "Bootloader", .misc, fill: 0xe5484d, light: true),
		b("&sys_reset", "Reset/Reboot", .misc, fill: 0xe5484d, light: true),
		b("$placeholder", "Placeholder", .misc, fill: 0xb4f0c0),

		b("&mkp", "Mouse Click", .mouse, [.mouseButton], fill: 0xe0f2f1),
		b("&mmv", "Mouse Movement", .mouse, [.mouseMove], fill: 0xe0f2f1),
		b("&msc", "Mouse Scroll", .mouse, [.mouseScroll], fill: 0xe0f2f1),

		b("$custom", "Custom Binding", .custom, [.custom], fill: 0xb4f0c0),
	]

	private static let index = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

	public static func get(_ id: String) -> Behavior? { index[id] }

	public static func grouped() -> [(BehaviorGroup, [Behavior])] {
		BehaviorGroup.allCases.map { group in (group, all.filter { $0.group == group }) }
	}

	/// Short labels for parameterless or enumerated bindings.
	static let fixedLabels: [String: String] = [
		"&bootloader": "BOOT", "&sys_reset": "RESET", "&caps_word": "CAPS", "$placeholder": "✖",
		"&trans": "▽", "&none": "",
		"&bt BT_SEL 0": "BT0", "&bt BT_SEL 1": "BT1", "&bt BT_SEL 2": "BT2", "&bt BT_SEL 3": "BT3",
		"&bt BT_SEL 4": "BT4", "&bt BT_PRV": "BT←", "&bt BT_NXT": "BT→", "&bt BT_CLR": "BT✕",
		"&bt BT_CLR_ALL": "BT✕all",
		"&out OUT_USB": "USB", "&out OUT_BLE": "BLE", "&out OUT_TOG": "USB/BLE",
		"&mkp LCLK": "🖱L", "&mkp MCLK": "🖱M", "&mkp RCLK": "🖱R", "&mkp MB4": "🖱4", "&mkp MB5": "🖱5",
		"&mmv MOVE_LEFT": "🖱←", "&mmv MOVE_RIGHT": "🖱→", "&mmv MOVE_UP": "🖱↑", "&mmv MOVE_DOWN": "🖱↓",
		"&msc SCRL_LEFT": "⇳←", "&msc SCRL_RIGHT": "⇳→", "&msc SCRL_UP": "⇳↑", "&msc SCRL_DOWN": "⇳↓",
	]
}

public extension KeyBinding {
	/// Text drawn on the key cap.
	var displayLabel: String {
		if !name.isEmpty { return name }
		let joined = ([behavior] + args).joined(separator: " ")
		if let fixed = BehaviorCatalog.fixedLabels[joined] { return fixed }
		guard let def = BehaviorCatalog.get(behavior) else { return joined }
		let parts: [String] = def.args.enumerated().map { i, kind in
			let value = i < args.count ? args[i] : ""
			switch kind {
			case .key: return KeyExpression.label(value)
			case .layer:
				let prefix = ["&mo": "", "&lt": "", "&to": "→", "&tog": "⇄", "&sl": "1×"][behavior] ?? ""
				return prefix + value
			case .string: return "\"" + value.prefix(6) + (value.count > 6 ? "…" : "") + "\""
			default: return value
			}
		}
		return parts.joined(separator: " ")
	}
}

/// A key argument: space-separated modifier names followed by an optional
/// primary key, e.g. "LEFT_CONTROL LEFT_SHIFT T".
public struct KeyExpression: Equatable, Sendable {
	public var modifiers: [String]
	public var primary: String?

	public init(modifiers: [String] = [], primary: String? = nil) {
		self.modifiers = modifiers
		self.primary = primary
	}

	public init(parsing text: String) {
		var mods: [String] = []
		var primary: String?
		for token in text.split(separator: " ").map(String.init) {
			if primary == nil, KeyCodeCatalog.isModifier(token), !mods.contains(token) {
				mods.append(token)
			} else {
				primary = token
			}
		}
		self.modifiers = mods
		self.primary = primary
	}

	public var text: String { (modifiers + [primary].compactMap { $0 }).joined(separator: " ") }

	/// ZMK expression, e.g. `LC(LS(T))`. With only modifiers the last one is the key.
	public var zmk: String? {
		var mods = modifiers
		var base = primary
		if base == nil {
			base = mods.popLast()
		}
		guard let key = base else { return nil }
		let canonical = KeyCodeCatalog.lookup(key)?.name ?? key
		return mods.reversed().reduce(canonical) { inner, mod in
			"\(KeyCodeCatalog.modifier(mod)?.function ?? mod)(\(inner))"
		}
	}

	public static func label(_ text: String) -> String {
		let expr = KeyExpression(parsing: text)
		if expr.modifiers.isEmpty, let p = expr.primary { return KeyCodeCatalog.label(for: p) }
		if expr.primary == nil { return expr.modifiers.map { KeyCodeCatalog.label(for: $0) }.joined() }
		let mods = expr.modifiers.map { KeyCodeCatalog.modifier($0)?.symbol ?? $0 }.joined()
		return mods + KeyCodeCatalog.label(for: expr.primary!)
	}
}
