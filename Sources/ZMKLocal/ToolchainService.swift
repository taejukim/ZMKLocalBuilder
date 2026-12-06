import Foundation
import Observation
import ZMKLocalCore

struct LogLine: Identifiable, Hashable {
	enum Kind { case step, error, warning, plain }

	let id: Int
	let text: String

	var kind: Kind {
		if text.hasPrefix("==> ") { return .step }
		let lower = text.lowercased()
		if lower.hasPrefix("error") || lower.contains(" error:") || lower.hasPrefix("fatal error") || lower.contains("cmake error") { return .error }
		if lower.hasPrefix("warning") || lower.contains(" warning:") { return .warning }
		return .plain
	}
}

/// Shared toolchain state. Only one toolchain command runs at a time.
@MainActor
@Observable
final class ToolchainService {
	static let shared = ToolchainService()

	private(set) var status: ToolchainStatus?
	private(set) var busyTitle: String?
	private(set) var log: [LogLine] = []
	private(set) var lastError: String?
	private(set) var lastArtifact: URL?
	let paths = ZMKLocalPaths()

	private var nextLineID = 0
	private let maxLines = 8000
	private var cancelHandle: (() -> Void)?
	private let script: ToolchainScript?

	var isBusy: Bool { busyTitle != nil }
	var scriptMissing: Bool { script == nil }

	private init() {
		let paths = self.paths
		script = ToolchainScript.locate().map { ToolchainScript(scriptURL: $0, paths: paths) }
		Task { await refresh() }
	}

	func refresh() async {
		guard let script else { return }
		status = try? await script.status()
	}

	func clearLog() {
		log.removeAll()
	}

	func cancel() {
		cancelHandle?()
		script?.cancel()
	}

	/// Installs anything missing for `revision`, then builds. Returns the firmware URL.
	func build(config: KeymapConfig, revision: String) async -> URL? {
		await perform("Building firmware") { script, onLine in
			let status = try await script.status()
			if !status.baseReady {
				try await Self.check(script.run(["setup-base"], onLine: onLine), "Toolchain installation")
			}
			if !status.hasWorkspace(revision) {
				try await Self.check(script.run(["setup-ws", revision], onLine: onLine), "Fetching firmware sources")
			}
			return try await FirmwareBuild(config: config, revision: revision).run(script: script, onLine: onLine)
		}
	}

	func installBase() async {
		_ = await perform("Installing toolchain") { script, onLine in
			try await Self.check(script.run(["setup-base"], onLine: onLine), "Toolchain installation")
			return nil
		}
	}

	func prepare(revision: String, refresh: Bool) async {
		_ = await perform("Fetching \(revision)") { script, onLine in
			try await Self.check(script.run(["setup-ws", revision] + (refresh ? ["--refresh"] : []), onLine: onLine), "Fetching firmware sources")
			return nil
		}
	}

	private static func check(_ status: Int32, _ what: String) throws {
		if Task.isCancelled { throw CancellationError() }
		guard status == 0 else { throw ToolchainError(message: "\(what) failed (exit status \(status)). See the log for details.") }
	}

	private func perform(
		_ title: String,
		_ body: @escaping @Sendable (ToolchainScript, @escaping @Sendable (String) -> Void) async throws -> URL?
	) async -> URL? {
		guard let script else {
			lastError = "zmk-toolchain.sh is missing from the app bundle."
			return nil
		}
		guard !isBusy else { return nil }
		busyTitle = title
		lastError = nil
		append("==> \(title)")
		let onLine: @Sendable (String) -> Void = { line in
			// The main queue keeps lines in order.
			DispatchQueue.main.async { MainActor.assumeIsolated { ToolchainService.shared.append(line) } }
		}

		let work = Task { () -> URL? in
			do {
				return try await body(script, onLine)
			} catch is CancellationError {
				self.lastError = "Cancelled."
			} catch {
				self.lastError = error.localizedDescription
			}
			return nil
		}
		cancelHandle = { work.cancel() }
		let result = await work.value
		cancelHandle = nil
		// Let queued log lines land before reporting the result.
		await Task.yield()
		if let error = lastError { append("ERROR: \(error)") }
		if let result { lastArtifact = result }
		busyTitle = nil
		await refresh()
		return result
	}

	fileprivate func append(_ text: String) {
		log.append(LogLine(id: nextLineID, text: text))
		nextLineID += 1
		if log.count > maxLines { log.removeFirst(log.count - maxLines) }
	}
}
