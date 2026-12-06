import AppKit
import SwiftUI
import ZMKLocalCore

/// Shows the built firmware and copies it to a UF2 bootloader drive.
struct FlashView: View {
	let artifact: URL?
	let config: KeymapConfig

	@Environment(\.dismiss) private var dismiss
	@State private var volumes: [UF2Volume] = []
	@State private var pending: UF2Volume?
	@State private var result: String?
	@State private var failed = false

	private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			Label("Firmware ready", systemImage: "checkmark.seal.fill")
				.font(.title2.bold())
				.foregroundStyle(.green)
			if let artifact {
				LabeledContent("File") {
					Text(artifact.lastPathComponent).font(.system(.body, design: .monospaced))
				}
				LabeledContent("Target") {
					Text("\(config.board) / \(config.shield)").font(.system(.body, design: .monospaced))
				}
				HStack {
					Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([artifact]) }
					Button("Save a Copy…") { saveCopy(artifact) }
				}
			}

			Divider()
			Text("Flash").font(.headline)
			Text("Double-press the reset button on the \(isDongle ? "dongle" : "left half") to enter bootloader mode. Its drive appears below.")
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)

			if volumes.isEmpty {
				HStack {
					ProgressView().controlSize(.small)
					Text("Waiting for a UF2 bootloader drive…").foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity, minHeight: 60)
			} else {
				ForEach(volumes) { volume in
					HStack {
						Image(systemName: "externaldrive.fill")
						VStack(alignment: .leading) {
							Text(volume.name).bold()
							Text("\(volume.model) · \(volume.boardID)").font(.caption).foregroundStyle(.secondary)
						}
						Spacer()
						Button("Flash") { pending = volume }.disabled(artifact == nil)
					}
					.padding(8)
					.background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
				}
			}

			if let result {
				Label(result, systemImage: failed ? "xmark.octagon.fill" : "checkmark.circle.fill")
					.foregroundStyle(failed ? .red : .green)
			}
			Spacer()
			HStack {
				Text("Peripheral halves use SliceMK's separate peripheral firmware, not this build.")
					.font(.caption).foregroundStyle(.secondary)
				Spacer()
				Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
			}
		}
		.padding(24)
		.frame(width: 560, height: 520)
		.onAppear(perform: scan)
		.onReceive(timer) { _ in scan() }
		.confirmationDialog("Flash \(artifact?.lastPathComponent ?? "") to \(pending?.name ?? "")?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
			Button("Flash") { if let pending { flash(pending) } }
		} message: {
			Text("Board-ID: \(pending?.boardID ?? "unknown")\nBuilt for: \(config.board)\n\nFlashing firmware for the wrong device can make it unusable until re-flashed. Make sure this drive is your \(isDongle ? "dongle" : "left keyboard half").")
		}
	}

	private var isDongle: Bool { config.shield.hasSuffix("_dongle") }

	private func scan() {
		volumes = UF2Volume.discover()
	}

	private func flash(_ volume: UF2Volume) {
		guard let artifact else { return }
		do {
			switch try volume.flash(artifact) {
			case .copied:
				result = "Copied to \(volume.name). The device flashes and restarts on its own."
			case .driveEjected:
				result = "\(volume.name) ejected during the copy, which usually means the bootloader took the firmware."
			}
			failed = false
		} catch {
			result = "Flashing failed: \(error.localizedDescription)"
			failed = true
		}
		pending = nil
	}

	private func saveCopy(_ artifact: URL) {
		let panel = NSSavePanel()
		panel.nameFieldStringValue = artifact.lastPathComponent
		panel.allowedContentTypes = [.init(filenameExtension: "uf2") ?? .data]
		guard panel.runModal() == .OK, let url = panel.url else { return }
		try? FileManager.default.removeItem(at: url)
		do {
			try FileManager.default.copyItem(at: artifact, to: url)
		} catch {
			result = "Could not save: \(error.localizedDescription)"
			failed = true
		}
	}
}
