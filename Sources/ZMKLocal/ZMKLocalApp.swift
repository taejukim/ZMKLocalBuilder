import AppKit
import SwiftUI
import ZMKLocalCore

@main
struct ZMKLocalApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

	init() {
		// Turn off AppKit window restoration. The library reopens the last
		// keymap itself, and restoring windows saved by earlier document-based
		// versions fails and leaves the app without a main window. This must
		// run before NSApplication finishes launching.
		UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")
		UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
	}

	var body: some Scene {
		// A single window: no document browser or open panel at launch. The
		// window shows the last registered keymap, or the welcome screen.
		Window("ZMK Local Builder", id: "main") {
			RootView(library: .shared)
		}
		.defaultSize(width: 1280, height: 860)
		// Always open at launch. Window state is not restored: the library
		// reopens the last keymap itself, and saved state from older
		// (document-based) versions would otherwise keep this window closed.
		.defaultLaunchBehavior(.presented)
		.restorationBehavior(.disabled)
		.commands {
			CommandGroup(replacing: .newItem) {
				Button("Add Keymap File…") { KeymapLibrary.shared.chooseAndImport() }
					.keyboardShortcut("o", modifiers: .command)
				Menu("New from Layout") {
					ForEach(Preset.allCases) { preset in
						Button(preset.rawValue) { KeymapLibrary.shared.addPreset(preset) }
					}
				}
			}
			CommandGroup(replacing: .saveItem) {
				Button("Export as slicemk_keymap.json…") { KeymapLibrary.shared.exportCurrent() }
					.keyboardShortcut("e", modifiers: [.command, .shift])
			}
			CommandGroup(after: .appSettings) {
				OpenToolchainButton()
			}
		}

		Window("Toolchain", id: ToolchainView.windowID) {
			ToolchainView()
		}
		.defaultSize(width: 720, height: 560)
		.defaultLaunchBehavior(.suppressed)
		.restorationBehavior(.disabled)
	}
}

final class AppDelegate: NSObject, NSApplicationDelegate {
	/// Files dropped on the Dock icon or opened with "Open With" are registered.
	func application(_ application: NSApplication, open urls: [URL]) {
		MainActor.assumeIsolated {
			for url in urls { KeymapLibrary.shared.importURL(url) }
		}
	}

	func applicationWillTerminate(_ notification: Notification) {
		MainActor.assumeIsolated { KeymapLibrary.shared.saveNow() }
	}

	func applicationWillResignActive(_ notification: Notification) {
		MainActor.assumeIsolated { KeymapLibrary.shared.saveNow() }
	}
}

struct OpenToolchainButton: View {
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		Button("Toolchain…") { openWindow(id: ToolchainView.windowID) }
			.keyboardShortcut("t", modifiers: [.command, .option])
	}
}

/// The keymap the editor works on.
struct KeymapDocument {
	var config: KeymapConfig
}
