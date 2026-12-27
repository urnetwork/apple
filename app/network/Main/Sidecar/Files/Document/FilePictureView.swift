//
//  FilePictureView.swift
//  URnetwork
//
//  A picture (DESIGN-UI T46): turned, cut, drawn on, and parts of it blurred. The
//  file's own picture stays as it is and what the person did lies over it, until
//  Save writes both.
//

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

/// What a finger or the mouse does on the picture.
enum FilePictureTool: String, CaseIterable, Identifiable {
    case crop, pen, highlight, arrow, box, blur

    var id: String { rawValue }
    var systemImage: String {
        switch self {
        case .crop: return "crop"
        case .pen: return "pencil.tip"
        case .highlight: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .box: return "rectangle"
        case .blur: return "drop.halffull"
        }
    }

    /// what it draws, "" for a part that is cut or blurred
    var kindId: String {
        switch self {
        case .pen: return SdkFilePicturePen
        case .highlight: return SdkFilePictureHighlight
        case .arrow: return SdkFilePictureArrow
        case .box: return SdkFilePictureBox
        case .crop, .blur: return ""
        }
    }

    /// Each place of the way counts, and not its two ends alone.
    var isLine: Bool { self == .pen || self == .highlight }

    var label: String {
        switch self {
        case .crop: return sidecarText("file_doc_crop")
        case .pen: return sidecarText("file_doc_pen")
        case .highlight: return sidecarText("file_doc_highlight")
        case .arrow: return sidecarText("file_doc_arrow")
        case .box: return sidecarText("file_doc_box")
        case .blur: return sidecarText("file_doc_blur")
        }
    }
}

/// The six colors and three widths of a line.
enum FileInk {
    static let colors = ["#D9303E", "#F2B90C", "#2E9E4F", "#2F6FED", "#101010", "#FFFFFF"]
    /// in hundredths of the picture's longer side
    static let widths = [0.4, 0.8, 1.6]

    static func color(_ hex: String) -> Color { ThemePalette.fileInkColor(hex) }

    static func label(_ hex: String) -> String {
        switch hex {
        case colors[0]: return sidecarText("file_doc_color_red")
        case colors[1]: return sidecarText("file_doc_color_yellow")
        case colors[2]: return sidecarText("file_doc_color_green")
        case colors[3]: return sidecarText("file_doc_color_blue")
        case colors[4]: return sidecarText("file_doc_color_black")
        default: return sidecarText("file_doc_color_white")
        }
    }

    static func widthLabel(_ index: Int) -> String {
        switch index {
        case 0: return sidecarText("file_doc_width_thin")
        case 1: return sidecarText("file_doc_width_middle")
        default: return sidecarText("file_doc_width_wide")
        }
    }

    static func pixels(_ index: Int, width: Int, height: Int) -> Int {
        max(1, Int((Double(max(width, height)) * widths[index] / 100).rounded()))
    }
}

/// Places as the sdk takes them: "12,30 14,31", across and down, and a semicolon
/// between two lines.
enum FilePoints {
    static func text(_ lines: [[CGPoint]], digits: Int = 0) -> String {
        lines.map { line in
            line.map { "\(number($0.x, digits)),\(number($0.y, digits))" }.joined(separator: " ")
        }.joined(separator: ";")
    }

    /// With a point in every language.
    private static func number(_ value: CGFloat, _ digits: Int) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), Double(value))
    }
}

/// Where the picture stands in its room, and which of its pixels is under a point.
struct FilePicturePlace: Equatable {
    let scale: CGFloat
    let origin: CGPoint
    let width: Int
    let height: Int

    init(width: Int, height: Int, room: CGSize, zoom: CGFloat, pan: CGSize) {
        self.width = width
        self.height = height
        let fit = min(room.width / CGFloat(max(width, 1)), room.height / CGFloat(max(height, 1)))
        scale = max(fit, 0.0001) * zoom
        let shown = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
        // it never leaves its room
        let free = CGSize(width: max(shown.width - room.width, 0) / 2, height: max(shown.height - room.height, 0) / 2)
        origin = CGPoint(
            x: (room.width - shown.width) / 2 + min(max(pan.width, -free.width), free.width),
            y: (room.height - shown.height) / 2 + min(max(pan.height, -free.height), free.height)
        )
    }

    /// In pixels, and never outside of the picture.
    func pixel(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max((point.x - origin.x) / scale, 0), CGFloat(width)),
            y: min(max((point.y - origin.y) / scale, 0), CGFloat(height))
        )
    }
}

struct FilePictureView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ObservedObject var desk: FileDocumentDesk
    let picture: FileDocument.Picture
    /// the document's
    let revision: Int64
    let isEditable: Bool
    let name: String

    @State private var image: CGImage?
    @State private var hasFailed = false
    @State private var isOpened = false
    @State private var tool: FilePictureTool?
    @State private var color = FileInk.colors[0]
    @State private var width = 1
    @State private var points: [CGPoint] = []
    /// the part that is to be cut out, until the person agrees
    @State private var cut: CGRect?
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag = CGSize.zero

    var body: some View {
        VStack(spacing: KitSpace.s) {
            #if os(macOS)
            tools
            #endif
            if let image {
                GeometryReader { frame in shown(image, room: frame.size) }
                    .clipped()
                    // left is left on a picture
                    .environment(\.layoutDirection, .leftToRight)
            } else if hasFailed {
                FileDocumentGone()
            } else {
                KitSkeleton(count: 4)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            #if os(iOS)
            tools
            #endif
        }
        .onAppear(perform: load)
        .kitOnChange(of: picture.needsOpening) { _ in load() }
        // with nothing of the person's over it, the file itself is another one:
        // it was saved, or someone else's was taken
        .kitOnChange(of: picture.isPlain ? revision : 0) { if $0 != 0 { load() } }
    }

    // MARK: the picture

    private func load() {
        if picture.needsOpening {
            // the system reads what the shared code can't
            guard !isOpened else {
                hasFailed = true
                return
            }
            isOpened = true
            desk.act { $0.putPicture($0.getFile().flatMap(FilePictureReading.png)) }
            return
        }
        desk.ask({ $0.getFile().flatMap { FilePictureReading.upright($0, side: 4096) } }) { read in
            image = read
            hasFailed = read == nil
        }
    }

    private func shown(_ image: CGImage, room: CGSize) -> some View {
        let place = FilePicturePlace(
            width: picture.width, height: picture.height, room: room, zoom: min(max(zoom * pinch, 1), 8),
            pan: CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
        )
        return Canvas { context, _ in paint(context, image, place) }
            .contentShape(Rectangle())
            .gesture(tool == nil ? nil : drawing(place))
            .simultaneousGesture(tool == nil ? moving : nil)
            .simultaneousGesture(
                MagnificationGesture()
                    .updating($pinch) { value, state, _ in state = value }
                    .onEnded { zoom = min(max(zoom * $0, 1), 8) }
            )
            #if os(macOS)
            .background(FileWheel { zoom = min(max(zoom * $0, 1), 8) })
            #endif
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityAddTraits(.isImage)
    }

    private func paint(_ context: GraphicsContext, _ image: CGImage, _ place: FilePicturePlace) {
        var context = context
        context.translateBy(x: place.origin.x, y: place.origin.y)
        context.scaleBy(x: place.scale, y: place.scale)
        let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        context.clip(to: Path(whole))
        file(context, image)
        for mark in picture.marks where mark.kindId == SdkFilePictureBlur {
            blur(context, image, part: Self.box(Self.places(mark.points)))
        }
        for mark in picture.marks where mark.kindId != SdkFilePictureBlur {
            Self.draw(mark, on: context)
        }
        if let tool, !points.isEmpty { drawn(context, tool, place) }
        if let cut {
            var outside = Path(whole)
            outside.addRect(cut)
            context.fill(outside, with: .color(ThemePalette.fileVeilColor), style: FillStyle(eoFill: true))
            context.stroke(Path(cut), with: .color(ThemePalette.filePaperColor), lineWidth: 2 / place.scale)
        }
    }

    /// The file's own picture: turned to the right, moved, and cut by the clip.
    private func file(_ context: GraphicsContext, _ image: CGImage) {
        var context = context
        context.translateBy(x: -CGFloat(picture.left), y: -CGFloat(picture.top))
        let width = CGFloat(picture.fullWidth)
        let height = CGFloat(picture.fullHeight)
        switch picture.turnCount % 4 {
        case 1:
            context.translateBy(x: height, y: 0)
            context.rotate(by: .degrees(90))
        case 2:
            context.translateBy(x: width, y: height)
            context.rotate(by: .degrees(180))
        case 3:
            context.translateBy(x: 0, y: width)
            context.rotate(by: .degrees(270))
        default: break
        }
        context.draw(
            Image(decorative: image, scale: 1), in: CGRect(x: 0, y: 0, width: width, height: height)
        )
    }

    /// So strong that nothing under it can be read.
    private func blur(_ context: GraphicsContext, _ image: CGImage, part: CGRect) {
        guard 0 < part.width, 0 < part.height else { return }
        var context = context
        context.clip(to: Path(part))
        context.fill(Path(part), with: .color(ThemePalette.fileCoverColor))
        context.addFilter(.blur(radius: max(max(part.width, part.height) / 6, 24)))
        context.drawLayer { file($0, image) }
    }

    /// What the finger draws now, as it will stand.
    private func drawn(_ context: GraphicsContext, _ tool: FilePictureTool, _ place: FilePicturePlace) {
        if tool.kindId.isEmpty {
            let box = Self.box(points)
            context.fill(Path(box), with: .color(ThemePalette.fileCoverColor.opacity(tool == .blur ? 0.7 : 0.2)))
            context.stroke(Path(box), with: .color(ThemePalette.filePaperColor), lineWidth: 2 / place.scale)
        } else {
            let line = FileInk.pixels(width, width: picture.width, height: picture.height)
            Self.draw(
                .init(kindId: tool.kindId, color: color, width: line, points: ends(tool).flatMap { [Int($0.x), Int($0.y)] }),
                on: context
            )
        }
    }

    private func ends(_ tool: FilePictureTool) -> [CGPoint] {
        guard !tool.isLine, let first = points.first, let last = points.last else { return points }
        return [first, last]
    }

    static func places(_ points: [Int]) -> [CGPoint] {
        stride(from: 0, to: points.count - 1, by: 2).map { CGPoint(x: points[$0], y: points[$0 + 1]) }
    }

    /// From one corner to the other, whichever they are.
    static func box(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first, let last = points.last else { return .zero }
        return CGRect(
            x: min(first.x, last.x), y: min(first.y, last.y), width: abs(first.x - last.x),
            height: abs(first.y - last.y)
        )
    }

    private static func draw(_ mark: FileDocument.PictureMark, on context: GraphicsContext) {
        let places = places(mark.points)
        guard let first = places.first, let last = places.last else { return }
        let width = CGFloat(max(mark.width, 1))
        var path = Path()
        switch mark.kindId {
        case SdkFilePictureBox:
            path.addRect(box(places))
        case SdkFilePictureArrow:
            path.move(to: first)
            path.addLine(to: last)
            let angle = atan2(last.y - first.y, last.x - first.x)
            for side in [CGFloat.pi * 5 / 6, -CGFloat.pi * 5 / 6] {
                path.move(to: last)
                path.addLine(to: CGPoint(
                    x: last.x + cos(angle + side) * width * 5, y: last.y + sin(angle + side) * width * 5
                ))
            }
        default:
            path.addLines(places)
            // a dot is a line too
            if places.count == 1 { path.addLine(to: first) }
        }
        let isOver = mark.kindId == SdkFilePictureHighlight
        context.stroke(
            path, with: .color(FileInk.color(mark.color).opacity(isOver ? 0.4 : 1)),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        )
    }

    // MARK: fingers

    private var moving: some Gesture {
        DragGesture()
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded {
                pan.width += $0.translation.width
                pan.height += $0.translation.height
            }
    }

    private func drawing(_ place: FilePicturePlace) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged {
                if points.isEmpty {
                    cut = nil
                    points = [place.pixel($0.startLocation)]
                }
                points.append(place.pixel($0.location))
            }
            .onEnded { _ in
                if let tool { put(tool) }
                points = []
            }
    }

    private func put(_ tool: FilePictureTool) {
        let box = Self.box(points)
        switch tool {
        case .crop:
            // the person sees what goes, and agrees below
            if 1 <= box.width, 1 <= box.height { cut = box }
        case .blur:
            guard 1 <= box.width, 1 <= box.height else { return }
            desk.act {
                $0.blurPicture(Int(box.minX), top: Int(box.minY), right: Int(box.maxX), bottom: Int(box.maxY))
            }
        case .pen, .highlight, .arrow, .box:
            let line = FileInk.pixels(width, width: picture.width, height: picture.height)
            let text = FilePoints.text([ends(tool)])
            let color = color
            desk.act { $0.markPicture(tool.kindId, color: color, width: line, points: text) }
        }
    }

    // MARK: tools

    private var tools: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if let tool, !tool.kindId.isEmpty { inks }
            if tool == .blur { KitNote(text: sidecarText("file_doc_blur_note")) }
            if let cut {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { self.cut = nil },
                    primary: KitAction(label: sidecarText("file_doc_crop")) {
                        self.cut = nil
                        tool = nil
                        desk.act {
                            $0.cropPicture(
                                Int(cut.minX), top: Int(cut.minY), right: Int(cut.maxX), bottom: Int(cut.maxY)
                            )
                        }
                    }
                )
            }
            if isEditable {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        FileToolButton(label: sidecarText("file_doc_turn_left"), systemImage: "rotate.left") { turn(false) }
                        FileToolButton(label: sidecarText("file_doc_turn_right"), systemImage: "rotate.right") { turn(true) }
                        ForEach(FilePictureTool.allCases) { tool in
                            FileToolButton(
                                label: tool.label, systemImage: tool.systemImage, isOn: self.tool == tool,
                                isEnabled: image != nil
                            ) {
                                cut = nil
                                self.tool = self.tool == tool ? nil : tool
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(verbatim: sidecarText("file_doc_tools")))
            }
        }
    }

    private func turn(_ isRight: Bool) {
        cut = nil
        desk.act { $0.turnPicture(isRight) }
    }

    private var inks: some View {
        HStack(spacing: 0) {
            FileInkColors(color: $color)
            Spacer(minLength: KitSpace.s)
            ForEach(FileInk.widths.indices, id: \.self) { index in
                Button { width = index } label: {
                    Capsule()
                        .fill(themeManager.currentTheme.textColor)
                        .frame(width: 16, height: CGFloat(2 + 2 * index))
                        .frame(width: KitSpace.target, height: KitSpace.target)
                        .background(
                            width == index ? KitColor.selected : .clear,
                            in: RoundedRectangle(cornerRadius: KitRadius.small)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: FileInk.widthLabel(index)))
                .accessibilityAddTraits(width == index ? .isSelected : [])
            }
        }
    }
}

struct FileInkColors: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var color: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FileInk.colors, id: \.self) { hex in
                Button { color = hex } label: {
                    Circle()
                        .fill(FileInk.color(hex))
                        .overlay(Circle().strokeBorder(themeManager.currentTheme.borderEmphasisColor, lineWidth: 1))
                        .frame(width: 20, height: 20)
                        .frame(width: KitSpace.target, height: KitSpace.target)
                        .background(
                            color == hex ? KitColor.selected : .clear, in: RoundedRectangle(cornerRadius: KitRadius.small)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: FileInk.label(hex)))
                .accessibilityAddTraits(color == hex ? .isSelected : [])
            }
        }
    }
}

/// What the system can't draw either. What is known of the file still stands.
struct FileDocumentGone: View {
    var body: some View {
        KitNote(text: sidecarText("file_doc_read_only_damaged"), tone: .danger)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The system's own reader of pictures.
enum FilePictureReading {
    /// Upright by its own orientation, and no larger than `side`: a phone's
    /// memory is not filled for a screen.
    static func upright(_ content: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(
            content as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }

    /// A PNG file of all its pixels, nil where the system can't read it either.
    static func png(_ content: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(content as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int,
              let height = facts[kCGImagePropertyPixelHeight] as? Int,
              let image = upright(content, side: max(width, height)) else { return nil }
        return png(image)
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(writer, image, nil)
        return CGImageDestinationFinalize(writer) ? data as Data : nil
    }
}

#if os(macOS)
import AppKit

/// The wheel over the picture, as a factor of its size.
private struct FileWheel: NSViewRepresentable {
    let zoom: (CGFloat) -> Void

    func makeNSView(context: Context) -> FileWheelView { FileWheelView() }
    func updateNSView(_ view: FileWheelView, context: Context) { view.zoom = zoom }
    static func dismantleNSView(_ view: FileWheelView, coordinator: ()) { view.stop() }
}

private final class FileWheelView: NSView {
    var zoom: ((CGFloat) -> Void)?
    private var monitor: Any?

    /// The canvas above takes the events, so they are looked at before it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.window === self.window,
                  self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
            self.zoom?(1 + event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 200 : 10))
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif
