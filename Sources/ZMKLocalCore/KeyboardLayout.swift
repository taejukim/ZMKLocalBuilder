import Foundation

/// A key on the drawn keyboard. Coordinates are in key units (1U = 1.0).
public struct PhysicalKey: Hashable, Sendable, Identifiable {
	/// Index into `Layer.keys`.
	public let index: Int
	public let x: Double
	public let y: Double
	public let width: Double
	public let height: Double
	public let isRightHalf: Bool

	public var id: Int { index }
}

public struct KeyboardLayout: Sendable {
	public let id: String
	public let name: String
	public let keys: [PhysicalKey]
	public let width: Double
	public let height: Double
	/// Bindings for matrix positions the editor does not show, emitted before
	/// the user keys (the ErgoDox position 0 is the button on the board).
	let hiddenBindings: @Sendable (_ shield: String) -> [String]
	/// Column of each binding, one array per line of the generated keymap.
	/// Used only to align the generated text like the matrix transform.
	public let bindingColumns: [[Int]]
	/// Keymap file name ZMK picks up from the config directory.
	public let keymapFileName: String

	public var keyCount: Int { keys.count }

	public func leadingBindings(shield: String) -> [String] { hiddenBindings(shield) }

	public static func named(_ id: String) -> KeyboardLayout? {
		id == ergodox.id ? ergodox : nil
	}
}

extension KeyboardLayout {
	private struct Slot {
		var width = 1.0
		var height = 1.0
		var yOffset = 0.0
		var visible = true
	}

	private static func key(_ width: Double = 1, h: Double = 1, dy: Double = 0) -> Slot {
		Slot(width: width, height: h, yOffset: dy)
	}

	private static func gap(_ width: Double) -> Slot {
		Slot(width: width, visible: false)
	}

	/// SliceMK ErgoDox Wireless: 76 keys, left half drawn as-is and the right
	/// half mirrored. Order matches `slicemk_ergodox.dtsi` positions 1...76.
	public static let ergodox: KeyboardLayout = {
		let halfWidth = 8.5
		let halfGap = 1.0
		let leftRows: [[Slot]] = [
			[key(1.5), key(), key(), key(), key(), key(), key()],
			[key(1.5), key(), key(), key(), key(), key(), key(h: 1.5)],
			[key(1.5), key(), key(), key(), key(), key()],
			[key(1.5), key(), key(), key(), key(), key(), key(h: 1.5, dy: -0.5)],
			[gap(0.5), key(), key(), key(), key(), key()],
			[gap(6.25), key(), key()],
			[gap(5.25), key(h: 2), key(h: 2), key()],
			[gap(7.25), key()],
		]

		var keys: [PhysicalKey] = []
		for (row, slots) in leftRows.enumerated() {
			var x = 0.0
			var left: [PhysicalKey] = []
			for slot in slots {
				if slot.visible {
					left.append(PhysicalKey(index: 0, x: x, y: Double(row) + slot.yOffset, width: slot.width, height: slot.height, isRightHalf: false))
				}
				x += slot.width
			}
			// Mirror each left key around the centre line for the right half.
			let total = halfWidth * 2 + halfGap
			let right = left.reversed().map {
				PhysicalKey(index: 0, x: total - $0.x - $0.width, y: $0.y, width: $0.width, height: $0.height, isRightHalf: true)
			}
			keys += left + right
		}
		keys = keys.enumerated().map { i, k in
			PhysicalKey(index: i, x: k.x, y: k.y, width: k.width, height: k.height, isRightHalf: k.isRightHalf)
		}
		return KeyboardLayout(
			id: "ergodox",
			name: "ErgoDox Wireless",
			keys: keys,
			width: halfWidth * 2 + halfGap,
			height: Double(leftRows.count),
			// The web configurator binds the left-half button to &sys_off (power
			// off, as documented for the user button). Dongle builds keep
			// &bootloader like SliceMK's dongle config repository.
			hiddenBindings: { shield in [shield.hasSuffix("_dongle") ? "&bootloader" : "&sys_off"] },
			bindingColumns: [
				Array(0...13), Array(0...13), Array(0...5) + Array(8...13), Array(0...13),
				Array(0...4) + Array(9...13), [5, 6, 7, 8], [4, 5, 6, 7, 8, 9], [6, 7],
			],
			keymapFileName: "slicemk_ergodox.keymap"
		)
	}()
}

/// Board/shield combination to build.
public struct BuildTarget: Hashable, Sendable, Identifiable {
	public enum Kind: String, Sendable, CaseIterable {
		case dongle = "Dongles"
		case leftCentral = "Keyboard Left Half (Dongleless)"
		case legacyDongle = "Legacy Dongles"
	}

	public let name: String
	public let board: String
	public let shield: String
	public let kind: Kind

	public var id: String { "\(board) \(shield)" }

	/// File name used for the built firmware.
	public var artifactName: String {
		switch kind {
		case .dongle, .legacyDongle: "zmk-dongle.uf2"
		case .leftCentral: "zmk-left.uf2"
		}
	}

	public static func artifactName(board: String, shield: String) -> String {
		if let known = ergodoxTargets.first(where: { $0.board == board && $0.shield == shield }) {
			return known.artifactName
		}
		if shield.hasSuffix("_dongle") { return "zmk-dongle.uf2" }
		if shield.contains("left") { return "zmk-left.uf2" }
		return "zmk-\(board).uf2"
	}

	public static let ergodoxTargets: [BuildTarget] = [
		BuildTarget(name: "Raytac MDBT50Q-CX Blue (USB C)", board: "raytac_mdbt50q_cx_blue", shield: "slicemk_ergodox_dongle", kind: .dongle),
		BuildTarget(name: "SliceMK ErgoDox Wireless 202104", board: "slicemk_ergodox_202104", shield: "slicemk_ergodox_leftcentral", kind: .leftCentral),
		BuildTarget(name: "SliceMK ErgoDox Wireless 202108 Blue", board: "slicemk_ergodox_202108_blue_left", shield: "slicemk_ergodox_leftcentral", kind: .leftCentral),
		BuildTarget(name: "SliceMK ErgoDox Wireless 202108 Green", board: "slicemk_ergodox_202108_green_left", shield: "slicemk_ergodox_leftcentral", kind: .leftCentral),
		BuildTarget(name: "SliceMK ErgoDox Wireless 202205 Green", board: "slicemk_ergodox_202205_green_left", shield: "slicemk_ergodox_leftcentral", kind: .leftCentral),
		BuildTarget(name: "SliceMK ErgoDox Wireless 202207 Green", board: "slicemk_ergodox_202207_green_left", shield: "slicemk_ergodox_leftcentral", kind: .leftCentral),
		BuildTarget(name: "Raytac MDBT50Q-RX (USB A)", board: "raytac_mdbt50q_rx", shield: "slicemk_ergodox_dongle", kind: .legacyDongle),
		BuildTarget(name: "Raytac MDBT50Q-RX Green (USB A)", board: "raytac_mdbt50q_rx_green", shield: "slicemk_ergodox_dongle", kind: .legacyDongle),
		BuildTarget(name: "Nordic nRF52840 Dongle", board: "nordic_nrf52840_dongle_slicemk", shield: "slicemk_ergodox_dongle", kind: .legacyDongle),
		BuildTarget(name: "SliceMK USB C MDBT50Q Blue", board: "slicemk_usbc_mdbt50q_blue", shield: "slicemk_ergodox_dongle", kind: .legacyDongle),
	]

	public static let defaultTarget = ergodoxTargets[0]
}

/// ZMK revision (branch, tag or commit) of the firmware fork to build.
public struct FirmwareRevision: Hashable, Sendable, Identifiable {
	public let revision: String
	public let title: String

	public var id: String { revision }

	/// Public refs of github.com/slicemk/zmk that build with Zephyr SDK 0.16.8.
	public static let known: [FirmwareRevision] = [
		FirmwareRevision(revision: "main", title: "main (latest)"),
		FirmwareRevision(revision: "v20250120", title: "v20250120"),
	]

	public static let defaultRevision = known[0]
}
