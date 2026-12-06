// swift-tools-version: 6.0
import PackageDescription

let package = Package(
	name: "ZMKLocal",
	platforms: [.macOS(.v15)],
	products: [
		.executable(name: "ZMKLocal", targets: ["ZMKLocal"]),
		.executable(name: "zmklocal-cli", targets: ["ZMKLocalCLI"]),
		.library(name: "ZMKLocalCore", targets: ["ZMKLocalCore"]),
	],
	targets: [
		.target(name: "ZMKLocalCore"),
		.executableTarget(
			name: "ZMKLocal",
			dependencies: ["ZMKLocalCore"],
			swiftSettings: [.swiftLanguageMode(.v5)]
		),
		.executableTarget(name: "ZMKLocalCLI", dependencies: ["ZMKLocalCore"]),
		.testTarget(name: "ZMKLocalCoreTests", dependencies: ["ZMKLocalCore"]),
	]
)
