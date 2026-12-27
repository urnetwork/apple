// swift-tools-version:5.3
import PackageDescription

// What the AutoFill extension runs (sdk, fillkit), and nothing else of the sdk:
// the system gives that extension little memory.
let package = Package(
	name: "URnetworkFillSdk",
	products: [
		.library(
			name: "URnetworkFillSdk",
			targets: ["URnetworkFillSdkBinary"]
		),
	],
	targets: [
		.binaryTarget(
			name: "URnetworkFillSdkBinary",
			path: "../../../sdk/build/apple/URnetworkFillSdk.xcframework"
		),
	]
)
