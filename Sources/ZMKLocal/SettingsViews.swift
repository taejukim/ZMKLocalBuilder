import SwiftUI
import ZMKLocalCore

struct AdvancedSettingsView: View {
	@Binding var config: KeymapConfig
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			Form {
				Section {
					Picker("Logging", selection: $config.advanced.logging) {
						Text("Disabled").tag("")
						Text("USB logging (verbose)").tag("usb verbose")
						Text("USB logging (minimal)").tag("usb minimal")
					}
					if !config.advanced.logging.isEmpty {
						Text("Enable only while debugging. Logs can include key presses and slow the firmware down.")
							.font(.caption).foregroundStyle(.orange)
					}
				}
				Section {
					Picker("Key rollover", selection: $config.advanced.kro) {
						Text("6KRO (default)").tag("")
						Text("12KRO").tag("12kro")
						Text("NKRO").tag("nkro")
					}
					Text("After changing rollover, test over USB and re-pair Bluetooth profiles so hosts pick up the new report format.")
						.font(.caption).foregroundStyle(.secondary)
				}
				Section("Mouse") {
					SpeedField(title: "Movement speed", value: $config.advanced.mouseMove, defaultValue: 600)
					SpeedField(title: "Scroll speed", value: $config.advanced.mouseScroll, defaultValue: 10)
				}
				Section {
					Picker("Split BLE link", selection: $config.advanced.btParams) {
						Text("Optimize for performance (default)").tag("")
						Text("Optimize for battery life").tag(AdvancedSettings.batteryLifeBTParams)
						if !["", AdvancedSettings.batteryLifeBTParams].contains(config.advanced.btParams) {
							Text("Custom: \(config.advanced.btParams)").tag(config.advanced.btParams)
						}
					}
					Text("Connection interval / latency / timeout between the halves and the central.")
						.font(.caption).foregroundStyle(.secondary)
				}
			}
			.formStyle(.grouped)
			HStack {
				Spacer()
				Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
			}
			.padding()
		}
		.frame(width: 520, height: 520)
	}
}

private struct SpeedField: View {
	let title: String
	@Binding var value: String
	let defaultValue: Int

	var body: some View {
		LabeledContent(title) {
			HStack {
				TextField(title, text: $value, prompt: Text("\(defaultValue) (default)"))
					.labelsHidden()
					.frame(width: 140)
				Button("Default") { value = "" }.disabled(value.isEmpty)
			}
		}
	}
}

struct CustomTargetView: View {
	@Binding var config: KeymapConfig
	@Binding var revision: String
	@Environment(\.dismiss) private var dismiss

	@State private var board = ""
	@State private var shield = ""
	@State private var rev = ""

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			Form {
				Section("Build target") {
					TextField("Board", text: $board, prompt: Text("raytac_mdbt50q_cx_blue"))
					TextField("Shield", text: $shield, prompt: Text("slicemk_ergodox_dongle"))
					Text("Any board/shield defined in the firmware fork. Building for the wrong hardware can make a device unusable until it is re-flashed.")
						.font(.caption).foregroundStyle(.secondary)
				}
				Section("Firmware revision") {
					TextField("Branch, tag or commit", text: $rev, prompt: Text("main"))
					Text("Ref of github.com/slicemk/zmk. Each revision downloads its own sources (~750 MB).")
						.font(.caption).foregroundStyle(.secondary)
				}
			}
			.formStyle(.grouped)
			HStack {
				Spacer()
				Button("Cancel", role: .cancel) { dismiss() }
				Button("Apply") {
					config.board = board.trimmingCharacters(in: .whitespaces)
					config.shield = shield.trimmingCharacters(in: .whitespaces)
					let r = rev.trimmingCharacters(in: .whitespaces)
					if !r.isEmpty { revision = r }
					dismiss()
				}
				.keyboardShortcut(.defaultAction)
				.disabled(board.trimmingCharacters(in: .whitespaces).isEmpty || shield.trimmingCharacters(in: .whitespaces).isEmpty)
			}
			.padding()
		}
		.frame(width: 480, height: 380)
		.onAppear {
			board = config.board
			shield = config.shield
			rev = revision
		}
	}
}
