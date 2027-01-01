// swift-tools-version:5.5
import PackageDescription

// The engine that runs AI models on the device itself: LiteRT-LM's C library, Apache 2.0, in our own build, which engine.sh
// beside this file puts into build/ on its pins. The apps carry it and the sdk loads it by its path (SidecarLocalEngine.swift),
// so nothing here is called from Swift. Only the apps link it, never the packet tunnel: a model needs far more memory than a
// tunnel gets.
let package = Package(
	name: "URnetworkLocalEngine",
	platforms: [.iOS(.v15), .macOS(.v12)],
	products: [
		.library(
			name: "URnetworkLocalEngine",
			targets: ["URnetworkLocalEngine"]
		),
	],
	targets: [
		.binaryTarget(
			name: "CLiteRTLM",
			path: "build/CLiteRTLM.xcframework"
		),
		.binaryTarget(
			name: "CLiteRTLM_mac",
			path: "build/CLiteRTLM_mac.xcframework"
		),
		// a binary target can't be limited to a platform by itself, a dependency on one can
		.target(
			name: "URnetworkLocalEngine",
			dependencies: [
				.target(name: "CLiteRTLM", condition: .when(platforms: [.iOS])),
				.target(name: "CLiteRTLM_mac", condition: .when(platforms: [.macOS])),
			]
		),
	]
)
