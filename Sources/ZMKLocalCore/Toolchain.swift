import Foundation

/// Locations of everything the app keeps on disk.
public struct ZMKLocalPaths: Sendable {
	public let home: URL

	public init(home: URL? = nil) {
		if let home {
			self.home = home
		} else if let env = ProcessInfo.processInfo.environment["ZMKLOCAL_HOME"], !env.isEmpty {
			self.home = URL(fileURLWithPath: env, isDirectory: true)
		} else {
			self.home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zmklocal", isDirectory: true)
		}
	}

	static func safeName(_ s: String) -> String {
		String(s.map { $0.isLetter || $0.isNumber || "._-".contains($0) ? $0 : "_" })
	}

	/// Stable per-target directory so incremental builds can reuse CMake state.
	public func targetDirectory(revision: String, board: String, shield: String) -> URL {
		home.appendingPathComponent("targets", isDirectory: true)
			.appendingPathComponent(Self.safeName(revision), isDirectory: true)
			.appendingPathComponent(Self.safeName("\(board)__\(shield)"), isDirectory: true)
	}

	public var artifactsDirectory: URL { home.appendingPathComponent("artifacts", isDirectory: true) }
}

/// Parsed output of `zmk-toolchain.sh status`.
public struct ToolchainStatus: Equatable, Sendable {
	public var python: String?
	public var venvReady = false
	public var sdkReady = false
	public var gitReady = false
	public var dtcReady = false
	public var workspaces: [String] = []
	public var home: String = ""

	public var baseReady: Bool { venvReady && sdkReady && gitReady }

	public init() {}

	public init(parsing output: String) {
		for line in output.split(separator: "\n") {
			let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
			guard parts.count == 2 else { continue }
			switch parts[0] {
			case "python": python = parts[1] == "missing" ? nil : parts[1]
			case "venv": venvReady = parts[1] == "ok"
			case "sdk": sdkReady = parts[1] == "ok"
			case "git": gitReady = parts[1] == "ok"
			case "dtc": dtcReady = parts[1] == "ok"
			case "workspace": workspaces.append(parts[1])
			case "home": home = parts[1]
			default: break
			}
		}
	}

	public func hasWorkspace(_ revision: String) -> Bool { workspaces.contains(revision) }
}

public struct ToolchainError: LocalizedError, Sendable {
	public let message: String
	public var errorDescription: String? { message }
	public init(message: String) { self.message = message }
}

/// Runs `zmk-toolchain.sh` and streams its output line by line.
public final class ToolchainScript: @unchecked Sendable {
	public let scriptURL: URL
	public let paths: ZMKLocalPaths
	private let lock = NSLock()
	private var running: Process?

	public init(scriptURL: URL, paths: ZMKLocalPaths = ZMKLocalPaths()) {
		self.scriptURL = scriptURL
		self.paths = paths
	}

	/// Finds the script inside the app bundle, next to the executable, or in the source tree.
	public static func locate() -> URL? {
		let fm = FileManager.default
		var candidates: [URL] = []
		if let env = ProcessInfo.processInfo.environment["ZMKLOCAL_TOOLCHAIN_SCRIPT"] {
			candidates.append(URL(fileURLWithPath: env))
		}
		if let bundled = Bundle.main.url(forResource: "zmk-toolchain", withExtension: "sh") {
			candidates.append(bundled)
		}
		let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
		var dir = exe.deletingLastPathComponent()
		for _ in 0..<6 {
			candidates.append(dir.appendingPathComponent("Resources/zmk-toolchain.sh"))
			dir = dir.deletingLastPathComponent()
		}
		candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/zmk-toolchain.sh"))
		return candidates.first { fm.isReadableFile(atPath: $0.path) }
	}

	/// Runs the script; returns the exit status. `onLine` receives stdout and stderr lines.
	@discardableResult
	public func run(_ arguments: [String], onLine: @escaping @Sendable (String) -> Void) async throws -> Int32 {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/bash")
		process.arguments = [scriptURL.path] + arguments
		var env = ProcessInfo.processInfo.environment
		env["ZMKLOCAL_HOME"] = paths.home.path
		process.environment = env

		let pipe = Pipe()
		process.standardOutput = pipe
		process.standardError = pipe
		let buffer = LineBuffer(onLine: onLine)
		pipe.fileHandleForReading.readabilityHandler = { handle in
			let data = handle.availableData
			if data.isEmpty {
				handle.readabilityHandler = nil
			} else {
				buffer.append(data)
			}
		}

		return try await withTaskCancellationHandler {
			try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, Error>) in
				process.terminationHandler = { proc in
					pipe.fileHandleForReading.readabilityHandler = nil
					if let rest = try? pipe.fileHandleForReading.readToEnd() { buffer.append(rest) }
					buffer.flush()
					self.setRunning(nil)
					continuation.resume(returning: proc.terminationStatus)
				}
				do {
					try process.run()
					self.setRunning(process)
				} catch {
					continuation.resume(throwing: error)
				}
			}
		} onCancel: {
			self.cancel()
		}
	}

	/// Runs a command and collects all output.
	public func output(_ arguments: [String]) async throws -> (status: Int32, text: String) {
		let collector = LineCollector()
		let status = try await run(arguments) { collector.add($0) }
		return (status, collector.text)
	}

	public func status() async throws -> ToolchainStatus {
		ToolchainStatus(parsing: try await output(["status"]).text)
	}

	/// Stops the running command and every process it started.
	public func cancel() {
		guard let process = currentProcess(), process.isRunning else { return }
		Self.terminateTree(process.processIdentifier)
	}

	private func setRunning(_ p: Process?) {
		lock.lock(); running = p; lock.unlock()
	}

	private func currentProcess() -> Process? {
		lock.lock(); defer { lock.unlock() }
		return running
	}

	private static func children(of pid: Int32) -> [Int32] {
		let pgrep = Process()
		pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
		pgrep.arguments = ["-P", String(pid)]
		let out = Pipe()
		pgrep.standardOutput = out
		pgrep.standardError = FileHandle.nullDevice
		guard (try? pgrep.run()) != nil else { return [] }
		pgrep.waitUntilExit()
		let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
		return text.split(separator: "\n").compactMap { Int32($0) }
	}

	private static func terminateTree(_ pid: Int32) {
		for child in children(of: pid) { terminateTree(child) }
		kill(pid, SIGTERM)
	}
}

/// Splits a byte stream into lines. Carriage returns (progress bars) also end a line.
final class LineBuffer: @unchecked Sendable {
	private var pending = Data()
	private let lock = NSLock()
	private let onLine: @Sendable (String) -> Void

	init(onLine: @escaping @Sendable (String) -> Void) { self.onLine = onLine }

	func append(_ data: Data) {
		lock.lock()
		pending.append(data)
		var lines: [String] = []
		while let i = pending.firstIndex(where: { $0 == 0x0a || $0 == 0x0d }) {
			let line = pending[pending.startIndex..<i]
			pending.removeSubrange(pending.startIndex...i)
			if let s = String(data: line, encoding: .utf8), !s.isEmpty { lines.append(s) }
		}
		lock.unlock()
		lines.forEach(onLine)
	}

	func flush() {
		lock.lock()
		let rest = String(data: pending, encoding: .utf8) ?? ""
		pending.removeAll()
		lock.unlock()
		if !rest.isEmpty { onLine(rest) }
	}
}

final class LineCollector: @unchecked Sendable {
	private var lines: [String] = []
	private let lock = NSLock()
	func add(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
	var text: String { lock.lock(); defer { lock.unlock() }; return lines.joined(separator: "\n") }
}

/// High-level build: generate sources, run the toolchain, return the firmware.
public struct FirmwareBuild: Sendable {
	public let config: KeymapConfig
	public let revision: String

	public init(config: KeymapConfig, revision: String) {
		self.config = config
		self.revision = revision
	}

	public func run(script: ToolchainScript, onLine: @escaping @Sendable (String) -> Void) async throws -> URL {
		let sources = try KeymapGenerator.generate(config)
		for warning in sources.warnings {
			onLine("warning: \(warning.location): \(warning.message)")
		}
		let targetDir = script.paths.targetDirectory(revision: revision, board: config.board, shield: config.shield)
		let configDir = targetDir.appendingPathComponent("config", isDirectory: true)
		// Remove files from earlier builds (e.g. a .conf for another shield).
		try? FileManager.default.removeItem(at: configDir)
		try sources.write(to: configDir)

		let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withYear, .withMonth, .withDay, .withTime])
		let name = BuildTarget.artifactName(board: config.board, shield: config.shield)
		let artifact = script.paths.artifactsDirectory
			.appendingPathComponent(ZMKLocalPaths.safeName(stamp), isDirectory: true)
			.appendingPathComponent(name)

		let status = try await script.run([
			"build", revision, config.board, config.shield,
			configDir.path, targetDir.appendingPathComponent("build").path, artifact.path,
		] + sources.snippets.flatMap { ["--snippet", $0] }, onLine: onLine)
		if Task.isCancelled { throw CancellationError() }
		guard status == 0, FileManager.default.fileExists(atPath: artifact.path) else {
			throw ToolchainError(message: "The firmware build failed (exit status \(status)). See the build log for details.")
		}
		return artifact
	}
}
