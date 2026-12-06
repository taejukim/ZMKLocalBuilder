import SwiftUI
import ZMKLocalCore

/// Draws the physical keyboard for one layer.
struct KeyboardView<Menu: View>: View {
	let layout: KeyboardLayout
	let layer: Layer
	/// Size of one key unit in points.
	let unit: CGFloat
	let selected: Int?
	let issueKeys: Set<Int>
	let onSelect: (Int) -> Void
	@ViewBuilder let contextMenu: (Int) -> Menu

	private var spacing: CGFloat { max(3, unit * 0.07) }

	var body: some View {
		ZStack(alignment: .topLeading) {
			ForEach(layout.keys) { key in
				if key.index < layer.keys.count {
					Button { onSelect(key.index) } label: {
						KeyCap(
							binding: layer.keys[key.index],
							isSelected: selected == key.index,
							hasIssue: issueKeys.contains(key.index),
							fontSize: max(9, unit * 0.21)
						)
						.frame(width: CGFloat(key.width) * unit - spacing, height: CGFloat(key.height) * unit - spacing)
						.contentShape(RoundedRectangle(cornerRadius: 6))
					}
					.buttonStyle(.plain)
					.offset(x: CGFloat(key.x) * unit, y: CGFloat(key.y) * unit)
					.contextMenu { contextMenu(key.index) }
					.accessibilityLabel("Key \(key.index + 1): \(layer.keys[key.index].displayLabel)")
				}
			}
		}
		.frame(width: CGFloat(layout.width) * unit, height: CGFloat(layout.height) * unit, alignment: .topLeading)
	}
}

struct KeyCap: View {
	let binding: KeyBinding
	let isSelected: Bool
	let hasIssue: Bool
	let fontSize: CGFloat

	@State private var hovering = false

	var body: some View {
		let behavior = BehaviorCatalog.get(binding.behavior)
		let fill = behavior?.color ?? Color.gray
		let textColor: Color = (behavior?.lightText ?? false) ? .white : .black
		RoundedRectangle(cornerRadius: 6, style: .continuous)
			.fill(fill)
			.overlay {
				RoundedRectangle(cornerRadius: 6, style: .continuous)
					.strokeBorder(borderColor, lineWidth: isSelected || hasIssue ? 2.5 : 1)
			}
			.overlay {
				Text(binding.displayLabel)
					.font(.system(size: fontSize, weight: .medium))
					.foregroundStyle(textColor)
					.multilineTextAlignment(.center)
					.lineLimit(3)
					.minimumScaleFactor(0.55)
					.padding(3)
			}
			.overlay(alignment: .topTrailing) {
				if !binding.notes.isEmpty {
					Circle().fill(Color.accentColor).frame(width: 5, height: 5).padding(4)
				}
			}
			.shadow(color: .black.opacity(isSelected ? 0.25 : 0.08), radius: isSelected ? 4 : 1, y: 1)
			.onHover { hovering = $0 }
			.help(helpText(behavior))
	}

	private var borderColor: Color {
		if hasIssue { return .red }
		if isSelected { return .accentColor }
		return hovering ? .accentColor.opacity(0.6) : .black.opacity(0.18)
	}

	private func helpText(_ behavior: Behavior?) -> String {
		let raw = ([binding.behavior] + binding.args).joined(separator: " ")
		let title = behavior?.menuTitle ?? binding.behavior
		return binding.notes.isEmpty ? "\(title)\n\(raw)" : "\(title)\n\(raw)\n\n\(binding.notes)"
	}
}
