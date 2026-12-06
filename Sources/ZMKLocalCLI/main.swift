import Foundation
import ZMKLocalCore

let usage = """
	zmklocal-cli - headless companion of ZMK Local Builder

	  zmklocal-cli preset <QWERTY|Colemak|Colemak-DH|Dvorak|Workman|Norman> [out.json]
	  zmklocal-cli import <json|zip|folder> [--index N] [--out keymap.json]
	  zmklocal-cli validate <keymap.json>
	  zmklocal-cli generate <keymap.json> <config_dir>
	  zmklocal-cli build <keymap.json> [--revision main] [--board B --shield S] [--out file.uf2]
	  zmklocal-cli status
	"""

func fail(_ message: String) -> Never {
	FileHandle.standardError.write(Data((message + "\n").utf8))
	exit(1)
}

func loadConfig(_ path: String) -> KeymapConfig {
	guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
	do { return try KeymapConfig.decode(data).withDefaultTarget() } catch { fail("invalid keymap JSON: \(error)") }
}

func option(_ name: String, in args: [String]) -> String? {
	guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
	return args[i + 1]
}

func script() -> ToolchainScript {
	guard let url = ToolchainScript.locate() else { fail("zmk-toolchain.sh not found; set ZMKLOCAL_TOOLCHAIN_SCRIPT") }
	return ToolchainScript(scriptURL: url)
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "preset":
	guard args.count >= 2, let preset = Preset(rawValue: args[1]) else { fail(usage) }
	let data = try preset.makeConfig().encoded()
	if args.count >= 3 {
		try data.write(to: URL(fileURLWithPath: args[2]))
	} else {
		print(String(decoding: data, as: UTF8.self))
	}

case "import":
	guard args.count >= 2 else { fail(usage) }
	do {
		let candidates = try KeymapImporter.candidates(at: URL(fileURLWithPath: args[1]))
		for (i, c) in candidates.enumerated() {
			print("[\(i)] \(c.title)  \(c.summary)\(c.bundledFirmware != nil ? "  (+firmware)" : "")")
		}
		if let out = option("--out", in: args) {
			let index = Int(option("--index", in: args) ?? "0") ?? 0
			guard candidates.indices.contains(index) else { fail("no candidate \(index)") }
			try candidates[index].config.withDefaultTarget().encoded().write(to: URL(fileURLWithPath: out))
			print("wrote \(out) from [\(index)] \(candidates[index].title)")
		}
	} catch {
		fail(error.localizedDescription)
	}

case "validate":
	guard args.count == 2 else { fail(usage) }
	let config = loadConfig(args[1])
	guard let layout = KeyboardLayout.named(config.keyboard) else { fail("unsupported keyboard \(config.keyboard)") }
	let issues = KeymapValidator.validate(config, layout: layout)
	for issue in issues {
		print("\(issue.severity == .error ? "error" : "warning"): \(issue.location): \(issue.message)")
	}
	exit(issues.contains { $0.severity == .error } ? 1 : 0)

case "generate":
	guard args.count == 3 else { fail(usage) }
	do {
		let sources = try KeymapGenerator.generate(loadConfig(args[1]))
		try sources.write(to: URL(fileURLWithPath: args[2], isDirectory: true))
		for w in sources.warnings { print("warning: \(w.location): \(w.message)") }
		print("wrote \(sources.keymapFileName) and \(sources.confFileName)")
	} catch {
		fail(error.localizedDescription)
	}

case "build":
	guard args.count >= 2 else { fail(usage) }
	var config = loadConfig(args[1])
	if let board = option("--board", in: args) { config.board = board }
	if let shield = option("--shield", in: args) { config.shield = shield }
	let revision = option("--revision", in: args) ?? FirmwareRevision.defaultRevision.revision
	let runner = script()
	do {
		let status = try await runner.status()
		if !status.baseReady {
			guard try await runner.run(["setup-base"], onLine: { print($0) }) == 0 else { fail("toolchain setup failed") }
		}
		if !status.hasWorkspace(revision) {
			guard try await runner.run(["setup-ws", revision], onLine: { print($0) }) == 0 else { fail("workspace setup failed") }
		}
		let artifact = try await FirmwareBuild(config: config, revision: revision).run(script: runner) { print($0) }
		if let out = option("--out", in: args) {
			let dest = URL(fileURLWithPath: out)
			try? FileManager.default.removeItem(at: dest)
			try FileManager.default.copyItem(at: artifact, to: dest)
			print("firmware: \(dest.path)")
		} else {
			print("firmware: \(artifact.path)")
		}
	} catch {
		fail(error.localizedDescription)
	}

case "status":
	let status = try await script().status()
	print(status)

default:
	print(usage)
	exit(args.isEmpty ? 0 : 1)
}
