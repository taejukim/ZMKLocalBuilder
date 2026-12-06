import Foundation

/// Starter keymaps. The base layer is QWERTY; other alpha layouts are produced
/// by remapping the alpha keys of that layer.
public enum Preset: String, CaseIterable, Sendable, Identifiable {
	case qwerty = "QWERTY"
	case colemak = "Colemak"
	case colemakDH = "Colemak-DH"
	case dvorak = "Dvorak"
	case workman = "Workman"
	case norman = "Norman"

	public var id: String { rawValue }

	public func makeConfig(target: BuildTarget = .defaultTarget) -> KeymapConfig {
		var base = Self.qwertyBase
		let remap = Self.remap(for: self)
		base = base.map { binding in
			guard binding.behavior == "&kp", let key = binding.args.first, let new = remap[key] else { return binding }
			return .kp(new)
		}
		return KeymapConfig(
			keyboard: KeyboardLayout.ergodox.id,
			board: target.board,
			shield: target.shield,
			layers: [
				Layer(name: "base", notes: "\(rawValue) base layer", keys: base),
				Layer(name: "fn", notes: "Bluetooth profiles, output selection, function and media keys", keys: Self.fnLayer),
			]
		)
	}

	private static func kp(_ names: String) -> [KeyBinding] {
		names.split(separator: " ").map { .kp(String($0)) }
	}

	/// Visual order per row: left half left-to-right, then right half left-to-right.
	static let qwertyBase: [KeyBinding] = {
		var keys: [KeyBinding] = []
		// Row 0 (7 + 7)
		keys += kp("GRAVE NUMBER_1 NUMBER_2 NUMBER_3 NUMBER_4 NUMBER_5 MINUS")
		keys += kp("EQUAL NUMBER_6 NUMBER_7 NUMBER_8 NUMBER_9 NUMBER_0 BACKSPACE")
		// Row 1 (7 + 7)
		keys += kp("TAB Q W E R T LEFT_BRACKET")
		keys += kp("RIGHT_BRACKET Y U I O P BACKSLASH")
		// Row 2 (6 + 6)
		keys += kp("ESCAPE A S D F G")
		keys += kp("H J K L SEMICOLON SINGLE_QUOTE")
		// Row 3 (7 + 7); the inner 1.5U keys switch to the fn layer.
		keys += kp("LEFT_SHIFT Z X C V B") + [KeyBinding("&mo", ["fn"])]
		keys += [KeyBinding("&mo", ["fn"])] + kp("N M COMMA PERIOD SLASH RIGHT_SHIFT")
		// Row 4 (5 + 5)
		keys += kp("LEFT_CONTROL LEFT_GUI LEFT_ALT LEFT_ARROW RIGHT_ARROW")
		keys += kp("UP_ARROW DOWN_ARROW RIGHT_ALT RIGHT_GUI RIGHT_CONTROL")
		// Thumb row A (2 + 2)
		keys += kp("HOME END")
		keys += kp("PAGE_UP PAGE_DOWN")
		// Thumb row B (3 + 3): two 2U keys and one 1U key per side.
		keys += kp("BACKSPACE DELETE PRINTSCREEN")
		keys += kp("K_APPLICATION RETURN SPACE")
		// Thumb row C (1 + 1)
		keys += [KeyBinding("&caps_word"), .kp("INSERT")]
		return keys
	}()

	static let fnLayer: [KeyBinding] = {
		var keys = Array(repeating: KeyBinding.trans, count: KeyboardLayout.ergodox.keyCount)
		func bt(_ v: String) -> KeyBinding { KeyBinding("&bt", [v]) }
		func out(_ v: String) -> KeyBinding { KeyBinding("&out", [v]) }
		// Row 0
		keys.replaceSubrange(0..<7, with: [bt("BT_SEL 0"), bt("BT_SEL 1"), bt("BT_SEL 2"), bt("BT_SEL 3"), bt("BT_SEL 4"), bt("BT_CLR"), .trans])
		keys.replaceSubrange(7..<14, with: [.trans, out("OUT_USB"), out("OUT_BLE"), .none, .none, .none, KeyBinding("&bootloader")])
		// Row 1
		keys.replaceSubrange(14..<21, with: [.trans] + kp("F1 F2 F3 F4 F5") + [.trans])
		keys.replaceSubrange(21..<28, with: [.trans] + kp("F6 F7 F8 F9 F10 F11"))
		// Row 2
		keys.replaceSubrange(28..<34, with: [.trans] + kp("C_PREVIOUS C_PLAY_PAUSE C_NEXT C_VOLUME_DOWN C_VOLUME_UP"))
		keys.replaceSubrange(34..<40, with: kp("LEFT_ARROW DOWN_ARROW UP_ARROW RIGHT_ARROW C_MUTE F12"))
		return keys
	}()

	/// QWERTY key → key for the three alpha rows (plus symbols that move with them).
	static func remap(for preset: Preset) -> [String: String] {
		let qwerty = "Q W E R T Y U I O P A S D F G H J K L SEMICOLON Z X C V B N M COMMA PERIOD SLASH"
		let target: String
		var extra: [String: String] = [:]
		switch preset {
		case .qwerty: return [:]
		case .colemak:
			target = "Q W F P G J L U Y SEMICOLON A R S T D H N E I O Z X C V B K M COMMA PERIOD SLASH"
		case .colemakDH:
			target = "Q W F P B J L U Y SEMICOLON A R S T G M N E I O Z X C D V K H COMMA PERIOD SLASH"
		case .dvorak:
			target = "SINGLE_QUOTE COMMA PERIOD P Y F G C R L A O E U I D H T N S SEMICOLON Q J K X B M W V Z"
			extra = ["SINGLE_QUOTE": "MINUS", "MINUS": "LEFT_BRACKET", "EQUAL": "RIGHT_BRACKET", "LEFT_BRACKET": "SLASH", "RIGHT_BRACKET": "EQUAL"]
		case .workman:
			target = "Q D R W B J F U P SEMICOLON A S H T G Y N E O I Z X M C V K L COMMA PERIOD SLASH"
		case .norman:
			target = "Q W D F K J U R L SEMICOLON A S E T G Y N I O H Z X C V B P M COMMA PERIOD SLASH"
		}
		let from = qwerty.split(separator: " ").map(String.init)
		let to = target.split(separator: " ").map(String.init)
		precondition(from.count == to.count)
		var map = Dictionary(uniqueKeysWithValues: zip(from, to))
		map.merge(extra) { _, new in new }
		return map
	}
}
