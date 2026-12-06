import Foundation

public enum KeyCategory: String, CaseIterable, Sendable {
	case alphanumeric, modifier, navigation, symbol, function, keypad, media, other

	public var title: String {
		switch self {
		case .alphanumeric: "Letters & Numbers"
		case .modifier: "Modifiers"
		case .navigation: "Navigation & Editing"
		case .symbol: "Symbols"
		case .function: "Function Keys"
		case .keypad: "Keypad"
		case .media: "Media & Consumer"
		case .other: "Other"
		}
	}
}

/// A ZMK key code from `dt-bindings/zmk/keys.h`.
public struct KeyCode: Hashable, Sendable, Identifiable {
	public let name: String
	public let aliases: [String]
	public let deprecatedAliases: [String]
	public let category: KeyCategory
	public let summary: String

	public var id: String { name }
}

/// A modifier that can wrap a key code, e.g. `LS(A)`.
public struct Modifier: Hashable, Sendable, Identifiable {
	public let keyName: String
	public let function: String
	public let symbol: String
	public let isRight: Bool
	public let title: String

	public var id: String { keyName }
}

public enum KeyCodeCatalog {
	public static let all: [KeyCode] = generated

	public static let modifiers: [Modifier] = [
		Modifier(keyName: "LEFT_CONTROL", function: "LC", symbol: "⌃", isRight: false, title: "Control"),
		Modifier(keyName: "LEFT_SHIFT", function: "LS", symbol: "⇧", isRight: false, title: "Shift"),
		Modifier(keyName: "LEFT_ALT", function: "LA", symbol: "⌥", isRight: false, title: "Option/Alt"),
		Modifier(keyName: "LEFT_GUI", function: "LG", symbol: "⌘", isRight: false, title: "Command/Win"),
		Modifier(keyName: "RIGHT_CONTROL", function: "RC", symbol: "⌃", isRight: true, title: "Control"),
		Modifier(keyName: "RIGHT_SHIFT", function: "RS", symbol: "⇧", isRight: true, title: "Shift"),
		Modifier(keyName: "RIGHT_ALT", function: "RA", symbol: "⌥", isRight: true, title: "Option/Alt"),
		Modifier(keyName: "RIGHT_GUI", function: "RG", symbol: "⌘", isRight: true, title: "Command/Win"),
	]

	private static let index: [String: KeyCode] = {
		var map: [String: KeyCode] = [:]
		for key in all {
			map[key.name] = key
			for alias in key.aliases + key.deprecatedAliases where map[alias] == nil {
				map[alias] = key
			}
		}
		return map
	}()

	private static let modifierIndex: [String: Modifier] = {
		var map: [String: Modifier] = [:]
		for mod in modifiers {
			map[mod.keyName] = mod
			for alias in index[mod.keyName].map({ $0.aliases + $0.deprecatedAliases }) ?? [] {
				map[alias] = mod
			}
		}
		return map
	}()

	/// Resolves a canonical name or alias.
	public static func lookup(_ token: String) -> KeyCode? { index[token] }

	public static func modifier(_ token: String) -> Modifier? { modifierIndex[token] }

	public static func isModifier(_ token: String) -> Bool { modifierIndex[token] != nil }

	private static let labelOverrides: [String: String] = [
		"NUMBER_0": "0", "NUMBER_1": "1", "NUMBER_2": "2", "NUMBER_3": "3", "NUMBER_4": "4",
		"NUMBER_5": "5", "NUMBER_6": "6", "NUMBER_7": "7", "NUMBER_8": "8", "NUMBER_9": "9",
		"MINUS": "-", "EQUAL": "=", "LEFT_BRACKET": "[", "RIGHT_BRACKET": "]", "BACKSLASH": "\\",
		"SEMICOLON": ";", "SINGLE_QUOTE": "'", "GRAVE": "`", "COMMA": ",", "PERIOD": ".", "SLASH": "/",
		"EXCLAMATION": "!", "AT_SIGN": "@", "HASH": "#", "DOLLAR": "$", "PERCENT": "%", "CARET": "^",
		"AMPERSAND": "&", "ASTERISK": "*", "LEFT_PARENTHESIS": "(", "RIGHT_PARENTHESIS": ")",
		"UNDERSCORE": "_", "PLUS": "+", "LEFT_BRACE": "{", "RIGHT_BRACE": "}", "PIPE": "|",
		"COLON": ":", "DOUBLE_QUOTES": "\"", "LESS_THAN": "<", "GREATER_THAN": ">", "QUESTION": "?",
		"TILDE": "~",
		"LEFT_ARROW": "←", "RIGHT_ARROW": "→", "UP_ARROW": "↑", "DOWN_ARROW": "↓",
		"RETURN": "Enter", "ESCAPE": "Esc", "BACKSPACE": "⌫", "DELETE": "Del", "TAB": "Tab",
		"SPACE": "Space", "CAPSLOCK": "Caps", "PAGE_UP": "PgUp", "PAGE_DOWN": "PgDn",
		"HOME": "Home", "END": "End", "INSERT": "Ins", "PRINTSCREEN": "PrtSc",
		"SCROLLLOCK": "ScrLk", "PAUSE_BREAK": "Pause", "K_APPLICATION": "Menu",
		"LEFT_CONTROL": "L⌃", "LEFT_SHIFT": "L⇧", "LEFT_ALT": "L⌥", "LEFT_GUI": "L⌘",
		"RIGHT_CONTROL": "R⌃", "RIGHT_SHIFT": "R⇧", "RIGHT_ALT": "R⌥", "RIGHT_GUI": "R⌘",
		"C_VOLUME_UP": "Vol+", "C_VOLUME_DOWN": "Vol−", "C_MUTE": "Mute",
		"C_PLAY_PAUSE": "Play", "C_NEXT": "Next", "C_PREVIOUS": "Prev", "C_STOP": "Stop",
		"C_BRIGHTNESS_INC": "Bri+", "C_BRIGHTNESS_DEC": "Bri−", "C_POWER": "Power",
		"C_AC_NEXT_KEYBOARD_LAYOUT_SELECT": "Globe",
	]

	/// Short label for drawing a key cap.
	public static func label(for token: String) -> String {
		guard let key = lookup(token) else { return token }
		if let override = labelOverrides[key.name] { return override }
		let candidates = [key.name] + key.aliases
		return candidates.min { $0.count < $1.count } ?? key.name
	}
}
