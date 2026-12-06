import AppKit
import SwiftUI
import ZMKLocalCore

struct ToolchainView: View {
	static let windowID = "toolchain"

	@AppStorage("firmwareRevision") private var revision = FirmwareRevision.defaultRevision.revision
	private var toolchain: ToolchainService { .shared }

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Native ZMK toolchain").font(.title2.bold())
			Text("Builds run on this Mac with the Zephyr SDK \(sdkVersion), west, CMake and Ninja. Nothing is installed system-wide; everything lives in the folder below.")
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)

			if toolchain.scriptMissing {
				Label("zmk-toolchain.sh is missing from the app bundle. Rebuild the app with scripts/bundle-app.sh.", systemImage: "xmark.octagon.fill")
					.foregroundStyle(.red)
			}

			let status = toolchain.status
			Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
				row("Python 3.10–3.13", ok: status?.python != nil, detail: status?.python ?? "Install with: brew install python@3.13")
				row("Git", ok: status?.gitReady ?? false, detail: "Xcode Command Line Tools")
				row("west, CMake, Ninja", ok: status?.venvReady ?? false, detail: "Python virtual environment")
				row("Zephyr SDK (ARM)", ok: status?.sdkReady ?? false, detail: "~900 MB")
				row("Sources for \(revision)", ok: status?.hasWorkspace(revision) ?? false, detail: "ZMK + Zephyr + modules, ~750 MB")
				row("dtc (optional)", ok: status?.dtcReady ?? false, detail: "DeviceTree compiler, used for extra warnings")
			}

			HStack {
				Button("Install Toolchain") { Task { await toolchain.installBase() } }
					.disabled(toolchain.isBusy || (status?.baseReady ?? false))
				Button("Fetch Sources for \(revision)") { Task { await toolchain.prepare(revision: revision, refresh: false) } }
					.disabled(toolchain.isBusy || !(status?.baseReady ?? false) || (status?.hasWorkspace(revision) ?? false))
				Button("Update \(revision)") { Task { await toolchain.prepare(revision: revision, refresh: true) } }
					.disabled(toolchain.isBusy || !(status?.hasWorkspace(revision) ?? false))
					.help("Fetch the latest commits of a branch")
				Spacer()
				Button("Refresh") { Task { await toolchain.refresh() } }.disabled(toolchain.isBusy)
				Button("Show Folder") {
					try? FileManager.default.createDirectory(at: toolchain.paths.home, withIntermediateDirectories: true)
					NSWorkspace.shared.open(toolchain.paths.home)
				}
			}
			if let error = toolchain.lastError {
				Text(error).foregroundStyle(.red)
			}
			GroupBox {
				BuildLogView()
			}
		}
		.padding(20)
		.frame(minWidth: 620, minHeight: 480)
		.task { await toolchain.refresh() }
	}

	private var sdkVersion: String { "0.16.8" }

	@ViewBuilder
	private func row(_ title: String, ok: Bool, detail: String) -> some View {
		GridRow {
			Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
				.foregroundStyle(ok ? .green : .secondary)
			Text(title)
			Text(detail).foregroundStyle(.secondary).font(.callout)
		}
	}
}
