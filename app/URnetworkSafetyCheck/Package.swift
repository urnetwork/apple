// swift-tools-version:5.5
import PackageDescription

// The library that the check behind Automatic approvals runs on: ONNX Runtime, MIT, built from its publisher's source by
// build.sh beside this file. The apps carry it and the sdk opens it by its path (SidecarSafetyCheck.swift), so nothing
// here is called from Swift. Only the apps link it, never the packet tunnel: a model needs far more memory than a tunnel
// gets.
//
// It is built here and not fetched, since no build of this version for iPhones and Macs is offered by its publisher over
// an address whose certificate is in order.
let package = Package(
	name: "URnetworkSafetyCheck",
	platforms: [.iOS(.v15), .macOS(.v12)],
	products: [
		.library(
			name: "URnetworkSafetyCheck",
			targets: ["URnetworkSafetyCheck"]
		),
	],
	targets: [
		.binaryTarget(
			name: "onnxruntime",
			path: "build/framework_out/onnxruntime.xcframework"
		),
		.target(
			name: "URnetworkSafetyCheck",
			dependencies: ["onnxruntime"]
		),
	]
)
