// swift-tools-version:5.3
import PackageDescription

// The engine that runs AI models on the device itself: LiteRT-LM's C library, Apache 2.0, as its publisher builds it.
// The apps carry it and the sdk loads it by its path (SidecarLocalEngine.swift), so nothing here is called from Swift.
// Only the apps link it, never the packet tunnel: a model needs far more memory than a tunnel gets.
//
// The checksums are the publisher's own (its Package.swift at the same version), and Xcode refuses a file that is
// another. To move to a new version, change both together with sidecar's infer_manifest.json, whose engine version they
// have to be.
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
			url: "https://github.com/google-ai-edge/LiteRT-LM/releases/download/v0.21.0/CLiteRTLM.xcframework.zip",
			checksum: "1bc82b9f478bd4dff4435adf8c23ebf499aa1891c44240a79476b916c7fa5ec5"
		),
		.binaryTarget(
			name: "CLiteRTLM_mac",
			url: "https://github.com/google-ai-edge/LiteRT-LM/releases/download/v0.21.0/CLiteRTLM_mac.xcframework.zip",
			checksum: "66eaa42dd57674203788a013d002fc6ac16da82a2608b84ebe25f98ac5da224e"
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
