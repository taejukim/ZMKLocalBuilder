import Foundation

/// Keymap document. Field names match the JSON downloaded from the SliceMK web
/// configurator ("Download Keymap Without Building"), so files can move between
/// the web configurator and this app.
public struct KeymapConfig: Codable, Equatable, Sendable {
	/// RFC 3339 timestamp. Kept as a string so nanosecond precision survives a round trip.
	public var modified: String
	public var keyboard: String
	public var board: String
	public var shield: String
	/// Peripheral firmware version encoded as major*10000 + minor*100 + patch.
	public var peripheral: Int?
	/// Extra Kconfig options written to the `.conf` file, e.g.
	/// `["CONFIG_ZMK_KEYBOARD_NAME": "\"My Board\""]`. Values are raw Kconfig
	/// text (strings keep their quotes). `null` in the web format when unused.
	public var kconfig: [String: String]?
	public var advanced: AdvancedSettings
	public var layers: [Layer]
	/// Free-form DeviceTree code inserted into the generated keymap.
	public var custom: String

	enum CodingKeys: String, CodingKey {
		case modified = "Modified", keyboard = "Keyboard", board = "Board", shield = "Shield"
		case peripheral = "Peripheral", kconfig = "Kconfig", advanced = "Advanced"
		case layers = "Layers", custom = "Custom"
	}

	public init(
		keyboard: String, board: String, shield: String, layers: [Layer],
		peripheral: Int? = nil, advanced: AdvancedSettings = .init(), custom: String = "",
		kconfig: [String: String]? = nil, modified: String = KeymapConfig.timestamp()
	) {
		self.modified = modified
		self.keyboard = keyboard
		self.board = board
		self.shield = shield
		self.peripheral = peripheral
		self.kconfig = kconfig
		self.advanced = advanced
		self.layers = layers
		self.custom = custom
	}

	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		modified = try c.decodeIfPresent(String.self, forKey: .modified) ?? KeymapConfig.timestamp()
		keyboard = try c.decodeIfPresent(String.self, forKey: .keyboard) ?? "ergodox"
		board = try c.decodeIfPresent(String.self, forKey: .board) ?? ""
		shield = try c.decodeIfPresent(String.self, forKey: .shield) ?? ""
		peripheral = try c.decodeIfPresent(Int.self, forKey: .peripheral)
		kconfig = try Self.decodeKconfig(c.decodeIfPresent(JSONValue.self, forKey: .kconfig))
		advanced = try c.decodeIfPresent(AdvancedSettings.self, forKey: .advanced) ?? .init()
		layers = try c.decode([Layer].self, forKey: .layers)
		custom = try c.decodeIfPresent(String.self, forKey: .custom) ?? ""
	}

	private static func decodeKconfig(_ value: JSONValue?) throws -> [String: String]? {
		switch value {
		case nil, .null?:
			return nil
		case .object(let map)?:
			return try map.mapValues { v in
				switch v {
				case .string(let s): return s
				case .bool(let b): return b ? "y" : "n"
				case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
				default: throw DecodingError.dataCorrupted(.init(codingPath: [CodingKeys.kconfig], debugDescription: "Kconfig values must be strings"))
				}
			}
		default:
			throw DecodingError.dataCorrupted(.init(codingPath: [CodingKeys.kconfig], debugDescription: "Kconfig must be an object or null"))
		}
	}

	public func encode(to encoder: Encoder) throws {
		var c = encoder.container(keyedBy: CodingKeys.self)
		try c.encode(modified, forKey: .modified)
		try c.encode(keyboard, forKey: .keyboard)
		try c.encode(board, forKey: .board)
		try c.encode(shield, forKey: .shield)
		try c.encode(peripheral, forKey: .peripheral)
		try c.encode(kconfig, forKey: .kconfig)
		try c.encode(advanced, forKey: .advanced)
		try c.encode(layers, forKey: .layers)
		try c.encode(custom, forKey: .custom)
	}

	/// Kconfig map as editable `CONFIG_NAME=value` lines, sorted by name.
	public var kconfigText: String { Self.kconfigText(kconfig) }

	public static func kconfigText(_ map: [String: String]?) -> String {
		(map ?? [:]).keys.sorted().map { "\($0)=\(map![$0]!)" }.joined(separator: "\n")
	}

	/// Parses `CONFIG_NAME=value` lines. Returns the map and lines that were not understood.
	public static func parseKconfig(_ text: String) -> (map: [String: String], invalid: [String]) {
		var map: [String: String] = [:]
		var invalid: [String] = []
		for raw in text.split(separator: "\n") {
			let line = raw.trimmingCharacters(in: .whitespaces)
			if line.isEmpty || line.hasPrefix("#") { continue }
			let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
			if parts.count == 2, parts[0].hasPrefix("CONFIG_"), parts[0].count > 7, !parts[1].isEmpty,
			   parts[0].allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "_") }) {
				map[parts[0]] = parts[1]
			} else {
				invalid.append(line)
			}
		}
		return (map, invalid)
	}

	/// Keymaps exported from the web configurator's example layouts leave the
	/// build target empty; fill in the default dongle so they build as-is.
	public func withDefaultTarget(_ target: BuildTarget = .defaultTarget) -> KeymapConfig {
		guard board.isEmpty || shield.isEmpty else { return self }
		var copy = self
		copy.board = target.board
		copy.shield = target.shield
		return copy
	}

	public static func timestamp(_ date: Date = Date()) -> String {
		let formatter = ISO8601DateFormatter()
		formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		formatter.timeZone = .current
		return formatter.string(from: date)
	}

	public static func decode(_ data: Data) throws -> KeymapConfig {
		try JSONDecoder().decode(KeymapConfig.self, from: data)
	}

	public func encoded() throws -> Data {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
		return try encoder.encode(self)
	}
}

public struct AdvancedSettings: Codable, Equatable, Sendable {
	/// "" (off), "usb verbose" or "usb minimal".
	public var logging: String
	/// "" (6KRO), "12kro" or "nkro".
	public var kro: String
	/// Mouse movement speed; "" means the ZMK default (600).
	public var mouseMove: String
	/// Mouse scroll speed; "" means the ZMK default (10).
	public var mouseScroll: String
	/// "" (performance) or "interval/latency/timeout" for the split BLE link, e.g. "6/399/900".
	public var btParams: String

	enum CodingKeys: String, CodingKey {
		case logging = "Logging", kro = "KRO", mouseMove = "MouseMove"
		case mouseScroll = "MouseScroll", btParams = "BTParams"
	}

	public init(logging: String = "", kro: String = "", mouseMove: String = "", mouseScroll: String = "", btParams: String = "") {
		self.logging = logging
		self.kro = kro
		self.mouseMove = mouseMove
		self.mouseScroll = mouseScroll
		self.btParams = btParams
	}

	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		logging = try c.decodeIfPresent(String.self, forKey: .logging) ?? ""
		kro = try c.decodeIfPresent(String.self, forKey: .kro) ?? ""
		mouseMove = try c.decodeIfPresent(String.self, forKey: .mouseMove) ?? ""
		mouseScroll = try c.decodeIfPresent(String.self, forKey: .mouseScroll) ?? ""
		btParams = try c.decodeIfPresent(String.self, forKey: .btParams) ?? ""
	}

	public static let batteryLifeBTParams = "6/399/900"
}

public struct Layer: Codable, Equatable, Sendable {
	public var name: String
	public var notes: String
	public var keys: [KeyBinding]

	enum CodingKeys: String, CodingKey {
		case name = "Name", notes = "Notes", keys = "Keys"
	}

	public init(name: String, notes: String = "", keys: [KeyBinding]) {
		self.name = name
		self.notes = notes
		self.keys = keys
	}

	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		name = try c.decode(String.self, forKey: .name)
		notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
		keys = try c.decode([KeyBinding].self, forKey: .keys)
	}
}

public struct KeyBinding: Codable, Equatable, Sendable {
	/// Display name override; empty means derive from the behavior.
	public var name: String
	/// ZMK behavior such as `&kp`, or a `$`-prefixed macro behavior.
	public var behavior: String
	public var notes: String
	public var args: [String]

	enum CodingKeys: String, CodingKey {
		case name = "Name", behavior = "Behavior", notes = "Notes", args = "Args"
	}

	public init(_ behavior: String, _ args: [String] = [], name: String = "", notes: String = "") {
		self.name = name
		self.behavior = behavior
		self.notes = notes
		self.args = args
	}

	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		behavior = try c.decode(String.self, forKey: .behavior)
		notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
		args = try c.decodeIfPresent([String].self, forKey: .args) ?? []
	}

	public static let none = KeyBinding("&none")
	public static let trans = KeyBinding("&trans")
	public static func kp(_ key: String) -> KeyBinding { KeyBinding("&kp", [key]) }
}

/// Minimal JSON value used to carry fields whose shape is unknown.
public enum JSONValue: Codable, Equatable, Sendable {
	case null
	case bool(Bool)
	case number(Double)
	case string(String)
	case array([JSONValue])
	case object([String: JSONValue])

	public init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		if c.decodeNil() {
			self = .null
		} else if let v = try? c.decode(Bool.self) {
			self = .bool(v)
		} else if let v = try? c.decode(Double.self) {
			self = .number(v)
		} else if let v = try? c.decode(String.self) {
			self = .string(v)
		} else if let v = try? c.decode([JSONValue].self) {
			self = .array(v)
		} else {
			self = .object(try c.decode([String: JSONValue].self))
		}
	}

	public func encode(to encoder: Encoder) throws {
		var c = encoder.singleValueContainer()
		switch self {
		case .null: try c.encodeNil()
		case .bool(let v): try c.encode(v)
		case .number(let v): try c.encode(v)
		case .string(let v): try c.encode(v)
		case .array(let v): try c.encode(v)
		case .object(let v): try c.encode(v)
		}
	}
}
