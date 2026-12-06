import Foundation
import XCTest
@testable import ZMKLocalCore

final class LayoutTests: XCTestCase {
	func testErgoDoxHas76KeysInTransformOrder() {
		let layout = KeyboardLayout.ergodox
		XCTAssertEqual(layout.keyCount, 76)
		XCTAssertEqual(layout.bindingColumns.map(\.count).reduce(0, +), 76)
		XCTAssertEqual(layout.keys.map(\.index), Array(0..<76))
		// First row: 7 left keys then 7 right keys, drawn left to right.
		let row0 = layout.keys.filter { $0.y == 0 }
		XCTAssertEqual(row0.count, 14)
		XCTAssertEqual(row0.map(\.x), row0.map(\.x).sorted())
		XCTAssertEqual(row0.filter(\.isRightHalf).count, 7)
	}

	func testRightHalfMirrorsLeftHalf() {
		let keys = KeyboardLayout.ergodox.keys
		let width = KeyboardLayout.ergodox.width
		for left in keys where !left.isRightHalf {
			let mirrored = keys.first { $0.isRightHalf && $0.y == left.y && abs($0.x - (width - left.x - left.width)) < 0.001 }
			XCTAssertNotNil(mirrored, "no mirror for key \(left.index)")
			XCTAssertEqual(mirrored?.height, left.height)
		}
	}
}

final class ModelTests: XCTestCase {
	/// Shape of the JSON produced by the web configurator (Go encoding/json).
	func webJSON(keys: String) -> String {
		"""
		{"Modified":"2026-12-06T00:29:15.348902586-05:00","Keyboard":"ergodox","Board":"raytac_mdbt50q_cx_blue",\
		"Shield":"slicemk_ergodox_dongle","Peripheral":40100,"Kconfig":null,\
		"Advanced":{"Logging":"","KRO":"nkro","MouseMove":"","MouseScroll":"","BTParams":""},\
		"Layers":[{"Name":"main","Notes":"","Keys":[\(keys)]}],"Custom":""}
		"""
	}

	func testDecodesWebConfiguratorJSONAndRoundTrips() throws {
		let key = #"{"Name":"","Behavior":"&kp","Notes":"","Args":["LEFT_SHIFT A"]}"#
		let json = webJSON(keys: Array(repeating: key, count: 76).joined(separator: ","))
		let config = try KeymapConfig.decode(Data(json.utf8))
		XCTAssertEqual(config.modified, "2026-12-06T00:29:15.348902586-05:00")
		XCTAssertEqual(config.peripheral, 40100)
		XCTAssertNil(config.kconfig)
		XCTAssertEqual(config.advanced.kro, "nkro")
		XCTAssertEqual(config.layers[0].keys.count, 76)

		let again = try KeymapConfig.decode(config.encoded())
		XCTAssertEqual(again, config)
		let text = String(decoding: try config.encoded(), as: UTF8.self)
		XCTAssertTrue(text.contains("\"Kconfig\" : null"))
	}

	func testKconfigMapRoundTripsAndParses() throws {
		let key = #"{"Name":"","Behavior":"&none","Notes":"","Args":[]}"#
		let json = webJSON(keys: Array(repeating: key, count: 76).joined(separator: ","))
			.replacingOccurrences(of: #""Kconfig":null"#, with: #""Kconfig":{"CONFIG_ZMK_KEYBOARD_NAME":"\"TJ Board\"","CONFIG_ZMK_BLE_KEYBOARD_NAME_MAC":"y"}"#)
		let config = try KeymapConfig.decode(Data(json.utf8))
		XCTAssertEqual(config.kconfig?["CONFIG_ZMK_KEYBOARD_NAME"], "\"TJ Board\"")
		XCTAssertEqual(try KeymapConfig.decode(config.encoded()), config)
		XCTAssertEqual(config.kconfigText, "CONFIG_ZMK_BLE_KEYBOARD_NAME_MAC=y\nCONFIG_ZMK_KEYBOARD_NAME=\"TJ Board\"")

		let parsed = KeymapConfig.parseKconfig("# comment\nCONFIG_A=y\n\nCONFIG_B = 12\nnot a line\nCONFIG_=x")
		XCTAssertEqual(parsed.map, ["CONFIG_A": "y", "CONFIG_B": "12"])
		XCTAssertEqual(parsed.invalid, ["not a line", "CONFIG_=x"])
	}

	func testLayerWithoutNotesDecodes() throws {
		// Layers created by the web editor's "New Layer" have no Notes field.
		let key = #"{"Behavior":"&trans","Args":[],"Name":"","Notes":""}"#
		let json = #"{"Keyboard":"ergodox","Board":"b","Shield":"s","Layers":[{"Name":"x","Keys":[\#(key)]}]}"#
		let config = try KeymapConfig.decode(Data(json.utf8))
		XCTAssertEqual(config.layers[0].notes, "")
		XCTAssertEqual(config.custom, "")
	}

	/// Set ZMKLOCAL_SAMPLE_JSON to a keymap exported from the web configurator to test a real file.
	func testRealExportIfProvided() throws {
		guard let path = ProcessInfo.processInfo.environment["ZMKLOCAL_SAMPLE_JSON"] else {
			throw XCTSkip("ZMKLOCAL_SAMPLE_JSON not set")
		}
		let config = try KeymapConfig.decode(Data(contentsOf: URL(fileURLWithPath: path))).withDefaultTarget()
		let sources = try KeymapGenerator.generate(config)
		XCTAssertTrue(sources.keymap.contains("compatible = \"zmk,keymap\";"))
	}
}

final class KeyExpressionTests: XCTestCase {
	func testWrapsModifiersAroundPrimary() {
		XCTAssertEqual(KeyExpression(parsing: "A").zmk, "A")
		XCTAssertEqual(KeyExpression(parsing: "LEFT_SHIFT A").zmk, "LS(A)")
		XCTAssertEqual(KeyExpression(parsing: "LEFT_CONTROL LEFT_SHIFT T").zmk, "LC(LS(T))")
		XCTAssertEqual(KeyExpression(parsing: "RIGHT_GUI N1").zmk, "RG(NUMBER_1)")
	}

	func testModifiersOnly() {
		XCTAssertEqual(KeyExpression(parsing: "LEFT_SHIFT").zmk, "LEFT_SHIFT")
		XCTAssertEqual(KeyExpression(parsing: "LEFT_CONTROL LEFT_SHIFT").zmk, "LC(LEFT_SHIFT)")
	}

	func testLabels() {
		XCTAssertEqual(KeyExpression.label("NUMBER_1"), "1")
		XCTAssertEqual(KeyExpression.label("LEFT_GUI C"), "⌘C")
		XCTAssertEqual(KeyCodeCatalog.label(for: "C_VOLUME_UP"), "Vol+")
		XCTAssertEqual(KeyCodeCatalog.label(for: "KP_NUMBER_7"), "KP_N7")
	}

	func testCatalogResolvesAliases() {
		XCTAssertEqual(KeyCodeCatalog.lookup("BSPC")?.name, "BACKSPACE")
		XCTAssertEqual(KeyCodeCatalog.lookup("BKSP")?.name, "BACKSPACE")
		XCTAssertEqual(KeyCodeCatalog.all.count, 373)
		XCTAssertTrue(KeyCodeCatalog.isModifier("LSHFT"))
	}
}

final class GeneratorTests: XCTestCase {
	func config(_ edit: (inout [KeyBinding]) -> Void = { _ in }) -> KeymapConfig {
		var c = Preset.qwerty.makeConfig()
		edit(&c.layers[0].keys)
		return c
	}

	func bindingsBlock(_ keymap: String, layer: Int) -> String {
		let start = keymap.range(of: "layer_\(layer) {")!
		let rest = keymap[start.upperBound...]
		let open = rest.range(of: "bindings = <")!
		let close = rest.range(of: ">;")!
		return String(rest[open.upperBound..<close.lowerBound])
	}

	func testPresetsAreValid() throws {
		for preset in Preset.allCases {
			let config = preset.makeConfig()
			let issues = KeymapValidator.validate(config, layout: .ergodox)
			XCTAssertEqual(issues.filter { $0.severity == .error }, [], "\(preset)")
			XCTAssertEqual(config.layers.map(\.keys.count), [76, 76])
		}
		XCTAssertEqual(Preset.colemak.makeConfig().layers[0].keys[17], .kp("F"))  // QWERTY E
		XCTAssertEqual(Preset.dvorak.makeConfig().layers[0].keys[15], .kp("SINGLE_QUOTE"))  // QWERTY Q
	}

	func testEmitsButtonBindingPlus76Keys() throws {
		let sources = try KeymapGenerator.generate(config())
		for layer in 0..<2 {
			let tokens = bindingsBlock(sources.keymap, layer: layer)
				.components(separatedBy: .whitespacesAndNewlines)
				.filter { $0.hasPrefix("&") }
			XCTAssertEqual(tokens.count, 77, "layer \(layer)")
			XCTAssertEqual(tokens.first, "&bootloader")
		}
		XCTAssertTrue(sources.keymap.contains("#define LAYER_BASE 0\n#define LAYER_FN 1"))
		XCTAssertTrue(sources.keymap.contains("#include <dt-bindings/zmk/rgb.h>"))
		XCTAssertEqual(sources.keymapFileName, "slicemk_ergodox.keymap")
		XCTAssertEqual(sources.confFileName, "slicemk_ergodox_dongle.conf")
		XCTAssertTrue(sources.keymap.contains("display-name = \"base\";"))
	}

	func testDonglelessLeftHalfButtonPowersOff() throws {
		var c = config()
		c.board = "slicemk_ergodox_202207_green_left"
		c.shield = "slicemk_ergodox_leftcentral"
		let sources = try KeymapGenerator.generate(c)
		let first = bindingsBlock(sources.keymap, layer: 0).components(separatedBy: .whitespacesAndNewlines).first { $0.hasPrefix("&") }
		XCTAssertEqual(first, "&sys_off")
		XCTAssertEqual(sources.confFileName, "slicemk_ergodox_leftcentral.conf")
	}

	func testLayerDefineNamesAreSanitizedAndUnique() {
		let layers = ["main", "num pad", "Num-Pad", ""].map { Layer(name: $0, keys: []) }
		let defines = KeymapGenerator.layerDefines(layers)
		XCTAssertEqual(defines["main"], "LAYER_MAIN")
		XCTAssertEqual(defines["num pad"], "LAYER_NUM_PAD")
		XCTAssertEqual(defines["Num-Pad"], "LAYER_NUM_PAD_2")
		XCTAssertEqual(defines[""], "LAYER_3")
	}

	func testResolvesLayersAndHoldTaps() throws {
		let c = config { keys in
			keys[0] = KeyBinding("&lt", ["fn", "LEFT_SHIFT GRAVE"])
			keys[1] = KeyBinding("&mt", ["LEFT_CONTROL", "ESCAPE"])
			keys[2] = KeyBinding("&tog", ["fn"])
		}
		let block = bindingsBlock(try KeymapGenerator.generate(c).keymap, layer: 0)
		XCTAssertTrue(block.contains("&lt LAYER_FN LS(GRAVE)"))
		XCTAssertTrue(block.contains("&mt LEFT_CONTROL ESCAPE"))
		XCTAssertTrue(block.contains("&tog LAYER_FN"))
		XCTAssertTrue(block.contains("&mo LAYER_FN"))
	}

	func testStringMacrosAreDeduplicated() throws {
		let c = config { keys in
			keys[0] = KeyBinding("$ascii_string", ["Hi!\n"])
			keys[1] = KeyBinding("$ascii_string", ["Hi!\n"])
			keys[2] = KeyBinding("$unicode_string_linux", ["é"])
			keys[3] = KeyBinding("$unicode_string_windows", ["é"])
		}
		let keymap = try KeymapGenerator.generate(c).keymap
		let label = String(format: "m_%08x", MacroBuilder.fnv1a("$ascii_string\u{0}Hi!\n"))
		XCTAssertTrue(keymap.contains("ZMK_MACRO(\(label), wait-ms = <10>; tap-ms = <10>; bindings = <&macro_tap &kp LS(H) &kp I &kp EXCLAMATION &kp RETURN>;)"))
		XCTAssertEqual(keymap.components(separatedBy: "ZMK_MACRO(").count - 1, 3)
		// é = U+00E9: Linux types e9, Windows types Alt+0233.
		XCTAssertTrue(keymap.contains("<&macro_tap &kp E &kp NUMBER_9 &kp SPACE>"))
		XCTAssertTrue(keymap.contains("<&macro_tap &kp KP_NUMBER_0 &kp KP_NUMBER_2 &kp KP_NUMBER_3 &kp KP_NUMBER_3>"))
		let block = bindingsBlock(keymap, layer: 0)
		XCTAssertEqual(block.components(separatedBy: "&\(label)").count - 1, 2)
	}

	func testUnicodeStringsTypeAsciiDirectly() {
		// Like the web configurator: plain characters are tapped, others use the input method.
		XCTAssertEqual(MacroBuilder.groups(for: "tj.k", behavior: "$unicode_string_linux"), ["&macro_tap &kp T &kp J &kp PERIOD &kp K"])
		XCTAssertEqual(MacroBuilder.groups(for: "a→", behavior: "$unicode_string_linux"), [
			"&macro_tap &kp A",
			"&macro_press &kp LEFT_CONTROL &kp LEFT_SHIFT", "&macro_tap &kp U",
			"&macro_release &kp LEFT_CONTROL &kp LEFT_SHIFT", "&macro_tap &kp NUMBER_2 &kp NUMBER_1 &kp NUMBER_9 &kp NUMBER_2 &kp SPACE",
		])
	}

	func testAdvancedSettingsMapToKconfigAndDefines() throws {
		var c = config()
		c.advanced = AdvancedSettings(logging: "usb minimal", kro: "12kro", mouseMove: "1200", mouseScroll: "", btParams: "6/399/900")
		c.kconfig = ["CONFIG_ZMK_SLEEP": "y", "CONFIG_ZMK_SPLIT_BLE_PREF_TIMEOUT": "1000"]
		let sources = try KeymapGenerator.generate(c)
		XCTAssertTrue(sources.keymap.contains("#define ZMK_POINTING_DEFAULT_MOVE_VAL 1200"))
		XCTAssertFalse(sources.keymap.contains("ZMK_POINTING_DEFAULT_SCRL_VAL"))
		// The define must precede the include that consumes it.
		XCTAssertLessThan(sources.keymap.range(of: "DEFAULT_MOVE_VAL")!.lowerBound, sources.keymap.range(of: "pointing.h")!.lowerBound)
		for line in [
			"CONFIG_ZMK_LOGGING_MINIMAL=y",
			"CONFIG_ZMK_HID_REPORT_TYPE_HKRO=y", "CONFIG_ZMK_HID_KEYBOARD_REPORT_SIZE=12",
			"CONFIG_ZMK_SPLIT_BLE_PREF_INT=6", "CONFIG_ZMK_SPLIT_BLE_PREF_LATENCY=399",
			"CONFIG_ZMK_SPLIT_BLE_PREF_TIMEOUT=1000", "CONFIG_ZMK_SLEEP=y",
		] {
			XCTAssertTrue(sources.conf.contains(line), line)
		}
		// The explicit Kconfig entry replaces the one derived from Advanced settings.
		XCTAssertFalse(sources.conf.contains("CONFIG_ZMK_SPLIT_BLE_PREF_TIMEOUT=900"))
		XCTAssertEqual(sources.snippets, ["zmk-usb-logging"])
		XCTAssertFalse(sources.conf.contains("CONFIG_ZMK_USB_LOGGING"))
		XCTAssertEqual(try KeymapGenerator.generate(config()).snippets, [])
	}

	func testValidationCatchesCommonMistakes() {
		let c = config { keys in
			keys[0] = KeyBinding("&kp", [""])
			keys[1] = KeyBinding("&mo", ["missing"])
			keys[2] = KeyBinding("&kp", ["NOT_A_KEY"])
			keys[3] = KeyBinding("$ascii_string", ["héllo"])
			keys[4] = KeyBinding("$unicode_string_windows", ["한"])
			keys[5] = KeyBinding("$custom", ["macro_1"])
			keys[6] = KeyBinding("&bogus")
		}
		var withBadKconfig = c
		withBadKconfig.kconfig = ["zmk_sleep": "y"]
		XCTAssertTrue(KeymapValidator.validate(withBadKconfig, layout: .ergodox).contains { $0.message.contains("zmk_sleep") })
		let errors = KeymapValidator.validate(c, layout: .ergodox).filter { $0.severity == .error }
		XCTAssertEqual(Set(errors.compactMap(\.key)), Set(0...6))
		XCTAssertThrowsError(try KeymapGenerator.generate(c))
	}

	func testLayerOrderWarning() {
		var c = config()
		c.layers[1].keys[0] = KeyBinding("&mo", ["base"])
		let issues = KeymapValidator.validate(c, layout: .ergodox)
		XCTAssertTrue(issues.contains { $0.severity == .warning && $0.layer == 1 && $0.key == 0 })
	}

	func testDisplayLabels() {
		XCTAssertEqual(KeyBinding("&bt", ["BT_SEL 2"]).displayLabel, "BT2")
		XCTAssertEqual(KeyBinding("&lt", ["fn", "SPACE"]).displayLabel, "fn Space")
		XCTAssertEqual(KeyBinding("&kp", ["A"], name: "Custom").displayLabel, "Custom")
	}
}

final class ToolchainStatusTests: XCTestCase {
	func testParsesStatusOutput() {
		let status = ToolchainStatus(parsing: "python=/usr/bin/python3\nvenv=ok\nsdk=ok\ngit=ok\ndtc=missing\nworkspace=main\nhome=/x")
		XCTAssertTrue(status.baseReady)
		XCTAssertFalse(status.dtcReady)
		XCTAssertTrue(status.hasWorkspace("main"))
		XCTAssertFalse(status.hasWorkspace("v20250120"))
	}

	func testUF2InfoParsing() {
		let info = "UF2 Bootloader 0.6.0\nModel: SliceMK\nBoard-ID: nRF52833-slicemk-ergodox-202207-green\n"
		let volume = UF2Volume.parse(info: info, url: URL(fileURLWithPath: "/Volumes/SLICEMK"))
		XCTAssertEqual(volume.model, "SliceMK")
		XCTAssertEqual(volume.boardID, "nRF52833-slicemk-ergodox-202207-green")
	}
}

final class ImporterTests: XCTestCase {
	var dir: URL!

	override func setUpWithError() throws {
		dir = FileManager.default.temporaryDirectory.appendingPathComponent("zmklocal-import-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: dir)
	}

	func writeBundle(_ name: String, layerName: String, in parent: URL) throws -> URL {
		let bundle = parent.appendingPathComponent(name)
		try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
		var config = Preset.qwerty.makeConfig()
		config.layers[0].name = layerName
		config.layers[1].keys = config.layers[1].keys.map { $0.behavior == "&mo" ? KeyBinding("&mo", [layerName]) : $0 }
		try config.encoded().write(to: bundle.appendingPathComponent("slicemk_keymap.json"))
		try Data("uf2".utf8).write(to: bundle.appendingPathComponent("zmk-left.uf2"))
		return bundle
	}

	func testImportsJsonFile() throws {
		let bundle = try writeBundle("slicemk-20261020-200651", layerName: "main", in: dir)
		let c = try KeymapImporter.load(bundle.appendingPathComponent("slicemk_keymap.json"))
		XCTAssertEqual(c.title, "slicemk-20261020-200651")
		XCTAssertEqual(c.config.layers[0].name, "main")
		XCTAssertEqual(c.bundledFirmware?.lastPathComponent, "zmk-left.uf2")
	}

	func testFolderWithSeveralBundlesListsNewestFirst() throws {
		_ = try writeBundle("slicemk-20250909-085255", layerName: "old", in: dir)
		_ = try writeBundle("slicemk-20261020-200651", layerName: "new", in: dir)
		let candidates = try KeymapImporter.candidates(at: dir)
		XCTAssertEqual(candidates.map(\.title), ["slicemk-20261020-200651", "slicemk-20250909-085255"])
		XCTAssertEqual(try KeymapImporter.load(dir).config.layers[0].name, "new")
	}

	func testImportsBuildZipWithoutExtracting() throws {
		let staging = dir.appendingPathComponent("staging")
		_ = try writeBundle("slicemk-20261007-203736", layerName: "zipped", in: staging)
		let zip = dir.appendingPathComponent("slicemk-20261007-203736.zip")
		let p = Process()
		p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
		p.currentDirectoryURL = staging
		p.arguments = ["-qr", zip.path, "slicemk-20261007-203736"]
		try p.run()
		p.waitUntilExit()
		XCTAssertEqual(p.terminationStatus, 0)

		let c = try KeymapImporter.load(zip)
		XCTAssertEqual(c.title, "slicemk-20261007-203736")
		XCTAssertEqual(c.config.layers[0].name, "zipped")
		guard case .zipEntry(_, let entry) = c.source else { return XCTFail("expected zip entry") }
		XCTAssertEqual(entry, "slicemk-20261007-203736/slicemk_keymap.json")
	}

	func testRejectsKeymapSource() throws {
		let file = dir.appendingPathComponent("slicemk_ergodox.keymap")
		try Data("/ {};".utf8).write(to: file)
		XCTAssertThrowsError(try KeymapImporter.load(file)) { error in
			XCTAssertTrue(error.localizedDescription.contains("slicemk_keymap.json"))
		}
	}
}

final class KeymapLibraryTests: XCTestCase {
	var dir: URL!

	override func setUpWithError() throws {
		dir = FileManager.default.temporaryDirectory.appendingPathComponent("zmklocal-library-\(UUID().uuidString)")
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: dir)
	}

	func testEmptyLibraryHasNothingToOpen() {
		let store = KeymapLibraryStore(directory: dir)
		XCTAssertTrue(store.entries.isEmpty)
		XCTAssertNil(store.lastOpened)
	}

	func testReopensLastKeymapAfterRestart() throws {
		let store = KeymapLibraryStore(directory: dir)
		let first = try store.add(Preset.qwerty.makeConfig(), name: "QWERTY", source: nil)
		let second = try store.add(Preset.colemak.makeConfig(), name: "Mine", source: "/tmp/slicemk_keymap.json")
		var edited = try store.load(second.id)
		edited.layers[0].name = "edited"
		try store.save(edited, id: second.id)
		try store.markOpened(first.id)
		try store.markOpened(second.id)

		let reopened = KeymapLibraryStore(directory: dir)
		XCTAssertEqual(reopened.entries.map(\.name), ["Mine", "QWERTY"])
		XCTAssertEqual(reopened.lastOpened?.id, second.id)
		XCTAssertEqual(try reopened.load(second.id).layers[0].name, "edited")
		XCTAssertEqual(reopened.lastOpened?.source, "/tmp/slicemk_keymap.json")
	}

	func testNamesAreUniqueAndRemovalForgetsLastOpened() throws {
		let store = KeymapLibraryStore(directory: dir)
		let a = try store.add(Preset.qwerty.makeConfig(), name: "slicemk-20261020", source: nil)
		let b = try store.add(Preset.qwerty.makeConfig(), name: "slicemk-20261020", source: nil)
		XCTAssertEqual(b.name, "slicemk-20261020 (2)")
		try store.remove(b.id)
		XCTAssertNil(store.lastOpened)
		XCTAssertEqual(store.entries.map(\.id), [a.id])
		XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: b.id).path))
	}

	func testEntryWithDeletedFileIsDropped() throws {
		let store = KeymapLibraryStore(directory: dir)
		let a = try store.add(Preset.qwerty.makeConfig(), name: "gone", source: nil)
		try FileManager.default.removeItem(at: store.fileURL(for: a.id))
		let reopened = KeymapLibraryStore(directory: dir)
		XCTAssertTrue(reopened.entries.isEmpty)
		XCTAssertNil(reopened.lastOpened)
	}
}
