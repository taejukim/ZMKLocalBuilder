import AppKit
import SwiftUI
import ZMKLocalCore

/// Shows the built firmware and copies it to a UF2 bootloader drive.
struct FlashView: View {
    let artifact: URL?
    let config: KeymapConfig

    /// How long the bootloader drive may stay mounted after a copy before we
    /// stop assuming it is about to restart.
    private static let restartTimeout: TimeInterval = 15

    private enum Phase: Equatable {
        /// Scanning for a bootloader drive.
        case waiting
        /// Writing the firmware to the drive.
        case copying(UF2Volume)
        /// The copy finished. The bootloader should now take the image, reboot
        /// and unmount its drive.
        case restarting(UF2Volume, since: Date)
        /// The drive is still mounted well after the copy, so the bootloader
        /// probably ignored the file.
        case stalled(UF2Volume)
        /// The drive went away after the copy: the device took the firmware
        /// and restarted.
        case flashed(String)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var volumes: [UF2Volume] = []
    @State private var pending: UF2Volume?
    @State private var phase: Phase = .waiting
    @State private var errorMessage: String?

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
            flashSection

            if let errorMessage {
                Label(errorMessage, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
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
            Text("Board-ID: \(pending?.boardID ?? "unknown")\nBuilt for: \(config.board)\n\nFlashing firmware for the wrong device can make it unusable until re-flashed. Make sure this drive is your \(deviceName).")
        }
    }

    @ViewBuilder private var flashSection: some View {
        switch phase {
        case .waiting:
            instructions
            if volumes.isEmpty {
                progress("Waiting for a UF2 bootloader drive…")
            } else {
                volumeList
            }
        case .copying(let volume):
            progress("Copying \(artifact?.lastPathComponent ?? "firmware") to \(volume.name)…")
        case .restarting(let volume, _):
            progress("Copied. Waiting for \(volume.name) to restart…")
        case .stalled(let volume):
            Label("\(volume.name) is still mounted \(Int(Self.restartTimeout)) seconds after the copy. A bootloader that rejects a file stays mounted, so check that this drive is your \(deviceName) and that the firmware was built for it.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            volumeList
        case .flashed(let name):
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.green)
                Text("Flashed").font(.title3.bold())
                Text("\(name) took the firmware and restarted. Your \(deviceName) is running the new build.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Flash Again…") {
                    phase = .waiting
                    scan()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private var instructions: some View {
        Text("Double-press the reset button on the \(deviceName) to enter bootloader mode. Its drive appears below.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ text: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
    }

    private var volumeList: some View {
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

    private var isDongle: Bool { config.shield.hasSuffix("_dongle") }
    private var deviceName: String { isDongle ? "dongle" : "left keyboard half" }

    private func scan() {
        if case .flashed = phase { return }
        volumes = UF2Volume.discover()
        switch phase {
        case .restarting(let volume, let since):
            if !volumes.contains(where: { $0.url == volume.url }) {
                phase = .flashed(volume.name)
            } else if Date().timeIntervalSince(since) > Self.restartTimeout {
                phase = .stalled(volume)
            }
        case .stalled(let volume):
            if !volumes.contains(where: { $0.url == volume.url }) {
                phase = .flashed(volume.name)
            }
        default:
            break
        }
    }

    private func flash(_ volume: UF2Volume) {
        guard let artifact else { return }
        pending = nil
        errorMessage = nil
        phase = .copying(volume)
        Task {
            // Writing to a FAT drive over USB can take a moment; keep it off the main thread.
            let outcome = await Task.detached { Result { try volume.flash(artifact) } }.value
            switch outcome {
            case .success(.copied):
                phase = .restarting(volume, since: Date())
            case .success(.driveEjected):
                phase = .flashed(volume.name)
            case .failure(let error):
                phase = .waiting
                errorMessage = "Flashing failed: \(error.localizedDescription)"
            }
        }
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
            errorMessage = "Could not save: \(error.localizedDescription)"
        }
    }
}
