// measure_carousel_halo.swift
//
// Measures the sign-in carousel's words under the light appearance (owner,
// 2026-12-07, the light theme review: "each app measures: at least 4.5:1 on
// every pixel within 1 px of a letter, on each slide and size"). The words are
// the pink #ED8FFF with a dark halo, four shadows of black (textOverImageHalo);
// this draws them as LoginCarousel lays them out, with
// SwiftUI itself, over each slide's illustration and over the page #DCDFE4
// (the globe mask shows the page around the illustration, and the words run
// past it), and finds the least contrast of the pink against what lies under
// it, darkened by the halo, on every pixel within 1 pt of a letter.
//
// Run from the apple repository's root, on a Mac (macOS 13 or later):
//
//     swift scripts/measure_carousel_halo.swift > scripts/carousel-halo-measurement.json
//
// test-light-review_test.go checks the measurement: every slide at 4.5:1 or
// more, and what it measured still the app's: the illustrations and the fonts
// by their SHA-256, the words and the halo by the sources.

import AppKit
import CoreText
import CryptoKit
import Foundation
import SwiftUI

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let network = root.appendingPathComponent("app/network")

// the carousel's faces
let fontFiles = [
    "Shared/Fonts/ABCGravity-Extended.otf",
    "Shared/Fonts/ABCGravity-ExtraCondensed.otf",
]
for file in fontFiles {
    CTFontManagerRegisterFontsForURL(network.appendingPathComponent(file) as CFURL, .process, nil)
}

// each slide's words and its illustration's 2x image (LoginCarousel.swift)
struct Slide {
    let name: String
    let words: String
    let image: String
}
let slides = [
    Slide(name: "LoginCarousel1", words: "See all the \nworld's content", image: "Assets.xcassets/Images/LoginCarousel1.imageset/LoginCarousel_1_x1366.heic"),
    Slide(name: "LoginCarousel2", words: "Stay\ncompletely\nprivate and\nanonymous", image: "Assets.xcassets/Images/LoginCarousel2.imageset/LoginCarousel_2_1643.heic"),
    Slide(name: "LoginCarousel3", words: "Build the \ninternet the \nright way", image: "Assets.xcassets/Images/LoginCarousel3.imageset/LoginCarousel_3_x2.heic"),
]
let bottomWords = "with URnetwork."

// the halo, as textOverImageHalo draws it: each shadow's radius and black's
// opacity, the core's first
let haloLayers: [(radius: CGFloat, opacity: Double)] = [(0.5, 1), (1, 1), (2, 0.9), (4, 0.9)]

let pink: (Double, Double, Double) = (0xED / 255.0, 0x8F / 255.0, 1)
let page: (Double, Double, Double) = (0xDC / 255.0, 0xDF / 255.0, 0xE4 / 255.0)

// a canvas of 512 pt, the 256 pt illustration at its center, at 2 px per pt
let canvas: CGFloat = 512
let scale: CGFloat = 2

struct Words: View {
    let words: String
    let color: Color
    let halo: Bool

    var body: some View {
        ZStack {
            Color.clear.frame(width: 256, height: 256)
            VStack {
                Text(words)
                    .font(Font.custom("ABCGravity-Extended", size: 32))
                    .multilineTextAlignment(.center)
                    .foregroundColor(color)
                    .modifier(Halo(on: halo))
                Text(bottomWords)
                    .font(Font.custom("ABCGravity-ExtraCondensed", size: 32))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .foregroundColor(color)
                    .modifier(Halo(on: halo))
            }
        }
        .frame(width: canvas, height: canvas)
    }
}

struct Halo: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content
                .shadow(color: Color.black.opacity(haloLayers[0].opacity), radius: haloLayers[0].radius)
                .shadow(color: Color.black.opacity(haloLayers[1].opacity), radius: haloLayers[1].radius)
                .shadow(color: Color.black.opacity(haloLayers[2].opacity), radius: haloLayers[2].radius)
                .shadow(color: Color.black.opacity(haloLayers[3].opacity), radius: haloLayers[3].radius)
        } else {
            content
        }
    }
}

struct Illustration: View {
    let image: NSImage

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: 256, height: 256)
            .clipped()
            .frame(width: canvas, height: canvas)
    }
}

// the RGBA of a view, premultiplied, at `scale`
@MainActor
func pixels<V: View>(_ view: V) -> [Double] {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else {
        fatalError("could not render")
    }
    let width = Int(canvas * scale)
    var bytes = [UInt8](repeating: 0, count: width * width * 4)
    let context = CGContext(
        data: &bytes, width: width, height: width, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: width))
    return bytes.map { Double($0) / 255 }
}

func luminance(_ c: (Double, Double, Double)) -> Double {
    func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(c.0) + 0.7152 * linear(c.1) + 0.0722 * linear(c.2)
}

func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

func sha256(_ url: URL) -> String {
    let data = try! Data(contentsOf: url)
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

@MainActor
func measure() {
    var results: [[String: Any]] = []
    let width = Int(canvas * scale)
    // within 1 pt of a letter
    let reach = Int(scale)
    for slide in slides {
        guard let image = NSImage(contentsOf: network.appendingPathComponent(slide.image)) else {
            fatalError("could not read \(slide.image)")
        }
        let illustration = pixels(Illustration(image: image))
        let letters = pixels(Words(words: slide.words, color: .white, halo: false))
        let haloed = pixels(Words(words: slide.words, color: .black, halo: true))

        var letter = [Bool](repeating: false, count: width * width)
        for i in 0..<(width * width) {
            letter[i] = 0.5 <= letters[i * 4 + 3]
        }
        var leastOnIllustration = Double.infinity
        var leastOnPage = Double.infinity
        var measured = 0
        for y in 0..<width {
            for x in 0..<width {
                let i = y * width + x
                let textAlpha = letters[i * 4 + 3]
                // a pixel the pink does not cover, within reach of a letter
                guard textAlpha < 0.5 else {
                    continue
                }
                var near = false
                search: for dy in -reach...reach {
                    for dx in -reach...reach where dx * dx + dy * dy <= reach * reach {
                        let nx = x + dx, ny = y + dy
                        if 0 <= nx, nx < width, 0 <= ny, ny < width, letter[ny * width + nx] {
                            near = true
                            break search
                        }
                    }
                }
                guard near else {
                    continue
                }
                measured += 1
                // the halo's own alpha under the pink's edge
                let combined = haloed[i * 4 + 3]
                let halo = min(1, max(0, (combined - textAlpha) / (1 - textAlpha)))
                func darkened(_ under: (Double, Double, Double)) -> (Double, Double, Double) {
                    (under.0 * (1 - halo), under.1 * (1 - halo), under.2 * (1 - halo))
                }
                // the illustration where it covers the pixel
                let ia = illustration[i * 4 + 3]
                if 0.99 <= ia {
                    let under = (illustration[i * 4], illustration[i * 4 + 1], illustration[i * 4 + 2])
                    leastOnIllustration = min(leastOnIllustration, contrast(pink, darkened(under)))
                }
                leastOnPage = min(leastOnPage, contrast(pink, darkened(page)))
            }
        }
        results.append([
            "slide": slide.name,
            "pixels": measured,
            "least_on_illustration": (leastOnIllustration * 100).rounded() / 100,
            "least_on_page": (leastOnPage * 100).rounded() / 100,
            "image_sha256": sha256(network.appendingPathComponent(slide.image)),
        ])
    }
    let output: [String: Any] = [
        "measured_by": "scripts/measure_carousel_halo.swift",
        "pink": "#ED8FFF",
        "page": "#DCDFE4",
        "halo_layers": haloLayers.map { ["radius": Double($0.radius), "opacity": $0.opacity] },
        "reach_pt": 1,
        "minimum": 4.5,
        "fonts_sha256": fontFiles.map { sha256(network.appendingPathComponent($0)) },
        "slides": results,
    ]
    let data = try! JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
    print(String(data: data, encoding: .utf8)!)
}

MainActor.assumeIsolated {
    measure()
}
