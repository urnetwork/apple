//
//  MailBlockView.swift
//  URnetwork
//
//  A message as it was sent (DESIGN-UI B12), a block of it at a time, in the
//  app's own text styles. Nothing on the web is asked for before the person
//  asks, and the app never fetches a picture itself.
//

import ImageIO
import SwiftUI
import URnetworkSdk

/// Someone else's words. A link in them is a thing to tap, which only asks:
/// the text itself holds no address the system could open.
struct MailLinkText: View {
    let text: AttributedString
    let font: Font
    let color: Color
    /// the link of a piece, by the number `mark` gave it
    let link: (Int) -> BurnerLink?
    let onLink: (BurnerLink) -> Void

    private static let scheme = "burner-link"

    static func mark(_ piece: inout AttributedString, _ index: Int, color: Color) {
        piece.link = URL(string: "\(scheme):\(index)")
        piece.foregroundColor = color
        piece.underlineStyle = .single
    }

    var body: some View {
        Text(text)
            .font(font)
            .foregroundColor(color)
            .textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == Self.scheme,
                   let index = Int(url.absoluteString.dropFirst(Self.scheme.count + 1)),
                   let link = link(index) {
                    onLink(link)
                }
                return .handled
            })
    }
}

/// The pictures of the message that shows, each read as its place comes into
/// view. The bytes are this device's own copy: the sdk gives no app a sender's.
@MainActor
final class MailPictures: ObservableObject {
    enum Read {
        case image(CGImage)
        /// this device never shows it
        case refused
        case failed
    }

    /// Those that stay held once they are out of sight.
    private static let heldMaxCount = 6

    @Published private var held: [Int: Read] = [:]
    /// what each one measured, so that its place keeps its height
    private var sizes: [Int: CGSize] = [:]

    subscript(number: Int) -> Read? { held[number] }

    func size(_ picture: MailPicture) -> CGSize? {
        if let size = sizes[picture.number] {
            return size
        }
        return 0 < picture.width && 0 < picture.height ? CGSize(width: picture.width, height: picture.height) : nil
    }

    func load(_ number: Int, _ read: (Int) async -> Read) async {
        switch held[number] {
        case .image, .refused:
            return
        case .failed, nil:
            let next = await read(number)
            guard !Task.isCancelled else { return }
            if case .image(let image) = next {
                sizes[number] = CGSize(width: image.width, height: image.height)
            }
            held[number] = next
        }
    }

    /// Its place left the screen: it is read again when it is back.
    func leave(_ number: Int) {
        if Self.heldMaxCount < held.count {
            held[number] = nil
        }
    }

    /// Their message is gone.
    func drop() {
        held = [:]
        sizes = [:]
    }

    /// Off the main thread: a picture is decoded before it is drawn.
    nonisolated static func decoded(_ data: Data?) -> Read {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // wider than any page of a message
            kCGImageSourceThumbnailMaxPixelSize: 2400,
        ]
        guard let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return .failed }
        return .image(image)
    }
}

/// One block, with the line down the side for each quote it is inside of.
struct MailBlockView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let place: MailBlockPlace
    let pictures: MailPictures
    /// how often the person asked for the pictures on the web
    let webLoad: Int
    let readPicture: (Int) async -> MailPictures.Read
    let onLink: (BurnerLink) -> Void

    private var block: MailBlock { place.block }

    private var gap: CGFloat {
        switch place.gap {
        case .none:
            return 0
        case .tight:
            return KitSpace.s
        case .wide:
            return KitSpace.l
        }
    }

    private var color: Color {
        0 < block.quote ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, place.isQuoteJoined ? gap : 0)
            .padding(.leading, KitSpace.m * CGFloat(block.quote))
            .overlay(alignment: .leading) {
                HStack(spacing: KitSpace.m - KitSpace.segment) {
                    ForEach(0..<block.quote, id: \.self) { _ in
                        Rectangle()
                            .fill(themeManager.currentTheme.borderBaseColor)
                            .frame(width: KitSpace.segment)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.top, place.isQuoteJoined ? 0 : gap)
            .environment(\.layoutDirection, block.isRightToLeft ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .rule:
            Rectangle()
                .fill(themeManager.currentTheme.borderBaseColor)
                .frame(height: KitSpace.hairline)
                .accessibilityHidden(true)
        case .picture(let picture, let link):
            MailPictureView(
                picture: picture,
                link: link,
                pictures: pictures,
                load: picture.isInside ? 1 : webLoad,
                read: readPicture,
                onLink: onLink
            )
        case .heading(let level):
            words(
                level <= 2 ? themeManager.currentTheme.kitHeadingFont : themeManager.currentTheme.kitBodyFont.bold()
            )
            .accessibilityAddTraits(.isHeader)
        case .pre:
            listed(mark: nil, themeManager.currentTheme.kitCodeFont)
        case .paragraph:
            listed(mark: nil, themeManager.currentTheme.kitBodyFont)
        case .item(let number):
            listed(mark: 0 < number ? number.formatted() + "." : "\u{2022}", themeManager.currentTheme.kitBodyFont)
        }
    }

    /// Its words after its mark. An item's own paragraphs keep the place of it.
    private func listed(mark: String?, _ font: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if 0 < block.list {
                Text(verbatim: mark ?? "")
                    .font(font)
                    .foregroundColor(color)
                    .padding(.trailing, KitSpace.s)
                    .frame(minWidth: KitSpace.xl, alignment: .leading)
            }
            words(font)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, KitSpace.l * CGFloat(min(max(block.list - 1, 0), 4)))
    }

    private func words(_ font: Font) -> some View {
        MailLinkText(
            text: text(font),
            font: font,
            color: color,
            link: { block.spans.indices.contains($0) ? block.spans[$0].link : nil },
            onLink: onLink
        )
    }

    private func text(_ font: Font) -> AttributedString {
        var text = AttributedString()
        for (index, span) in block.spans.enumerated() {
            var piece = AttributedString(span.text)
            if span.isBold || span.isItalic || span.isCode {
                var own = span.isCode ? themeManager.currentTheme.kitCodeFont : font
                if span.isBold {
                    own = own.bold()
                }
                if span.isItalic {
                    own = own.italic()
                }
                piece.font = own
            }
            if span.isStruck {
                piece.strikethroughStyle = .single
            }
            if span.link != nil {
                MailLinkText.mark(&piece, index, color: themeManager.currentTheme.accentTextColor)
            }
            text.append(piece)
        }
        return text
    }
}

/// A picture, or the words that stand for one that is not here.
private struct MailPictureView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let picture: MailPicture
    let link: BurnerLink?
    @ObservedObject var pictures: MailPictures
    /// rises as the person asks for it, 0 before they do
    let load: Int
    let read: (Int) async -> MailPictures.Read
    let onLink: (BurnerLink) -> Void

    @State private var tries = 0

    var body: some View {
        if load == 0 {
            words
        } else {
            shown
                .task(id: [load, tries]) { await pictures.load(picture.number, read) }
                .onDisappear { pictures.leave(picture.number) }
        }
    }

    @ViewBuilder
    private var shown: some View {
        switch pictures[picture.number] {
        case .image(let image):
            let drawn = Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                // no larger than the message asks, or than it is
                .frame(maxWidth: CGFloat(0 < picture.width ? picture.width : image.width))
                .clipShape(RoundedRectangle(cornerRadius: KitRadius.small))
            if let link {
                Button { onLink(link) } label: { drawn }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: label))
            } else {
                drawn
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(Text(verbatim: label))
            }
        case nil:
            waiting
        case .refused:
            words
        case .failed where picture.isInside:
            VStack(alignment: .leading, spacing: 0) {
                KitNote(text: sidecarText("burner_image_failed"))
                KitButton(action: KitAction(label: String(localized: "Retry")) { tries += 1 }, weight: .text)
            }
        case .failed:
            // one on the web is asked for again with the others, above
            words
        }
    }

    /// Its place while it is read.
    @ViewBuilder
    private var waiting: some View {
        let fill = RoundedRectangle(cornerRadius: KitRadius.small)
            .fill(themeManager.currentTheme.tintedBackgroundBase)
        if let size = pictures.size(picture) {
            fill
                .aspectRatio(size.width / size.height, contentMode: .fit)
                .frame(maxWidth: 0 < picture.width ? CGFloat(picture.width) : size.width)
                .accessibilityHidden(true)
        } else {
            fill
                .frame(height: KitSpace.row)
                .accessibilityHidden(true)
        }
    }

    private var label: String {
        picture.text.isEmpty ? sidecarText("burner_image") : picture.text
    }

    /// What stands for it: its sender's words, and what it opens. One on the
    /// web that has neither says nothing.
    @ViewBuilder
    private var words: some View {
        if picture.isInside || !picture.text.isEmpty || link != nil {
            MailLinkText(
                text: wordsText,
                font: themeManager.currentTheme.kitDetailFont,
                color: themeManager.currentTheme.textMutedColor,
                link: { _ in link },
                onLink: onLink
            )
        } else {
            // it still waits to be asked for again
            Color.clear.frame(height: 0)
        }
    }

    private var wordsText: AttributedString {
        var text = AttributedString(label)
        if link != nil {
            MailLinkText.mark(&text, 0, color: themeManager.currentTheme.accentTextColor)
        }
        return text
    }
}
