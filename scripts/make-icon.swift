// Renders the app icon as a 1024x1024 PNG: swift scripts/make-icon.swift <out.png>
import AppKit

let size = 1024.0
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

let inset = size * 0.1
let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let background = NSBezierPath(roundedRect: rect, xRadius: size * 0.18, yRadius: size * 0.18)
NSGradient(colors: [
	NSColor(calibratedRed: 0.16, green: 0.20, blue: 0.32, alpha: 1),
	NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.12, alpha: 1),
])!.draw(in: background, angle: -90)

// Two split-keyboard halves drawn as rows of key caps.
let colors: [NSColor] = [
	NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.48, alpha: 1),
	NSColor(calibratedRed: 0.95, green: 0.95, blue: 0.97, alpha: 1),
	NSColor(calibratedRed: 0.81, green: 0.89, blue: 1.0, alpha: 1),
]
let key = size * 0.085
let gap = size * 0.018
for half in 0..<2 {
	let originX = half == 0 ? size * 0.17 : size * 0.555
	for row in 0..<4 {
		for col in 0..<3 {
			let x = originX + Double(col) * (key + gap)
			let y = size * 0.36 + Double(row) * (key + gap) + (col == (half == 0 ? 2 : 0) ? key * 0.3 : 0)
			let cap = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: key, height: key), xRadius: key * 0.18, yRadius: key * 0.18)
			colors[(row + col + half) % colors.count].setFill()
			cap.fill()
		}
	}
}

// Hammer badge for "build".
if let symbol = NSImage(systemSymbolName: "hammer.fill", accessibilityDescription: nil) {
	let config = NSImage.SymbolConfiguration(pointSize: size * 0.17, weight: .bold)
		.applying(.init(paletteColors: [NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.25, alpha: 1)]))
	let tinted = symbol.withSymbolConfiguration(config)!
	let s = tinted.size
	tinted.draw(in: NSRect(x: (size - s.width) / 2, y: size * 0.16, width: s.width, height: s.height))
}

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
