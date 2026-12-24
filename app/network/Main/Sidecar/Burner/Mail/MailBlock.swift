//
//  MailBlock.swift
//  URnetwork
//
//  A message as it was sent, in plain blocks (sdk, sidecar_mail_sent.go). The
//  app holds none of the sender's HTML, and takes no color, size or font from
//  it.
//

import Foundation

/// What a message's words or a picture of it open, once the person says so.
struct BurnerLink: Identifiable, Equatable {
    /// "" for one that writes a message
    let url: String
    /// whose it is, "" where that isn't known
    let host: String
    /// the host its words name, where another one opens
    var otherHost = ""
    /// its place in the message
    var number = 0

    var id: String { url }
}

/// A piece of a block's text.
struct MailSpan: Equatable {
    let text: String
    var isBold = false
    var isItalic = false
    var isStruck = false
    var isCode = false
    var link: BurnerLink?
}

/// The place of a picture.
struct MailPicture: Equatable {
    /// what the sdk reads it by
    let number: Int
    /// the sender's words for it, "" for none
    var text = ""
    /// the room the message gives it, 0 where it says none
    var width = 0
    var height = 0
    /// it came with the message; otherwise it is on the web
    var isInside = false
}

struct MailBlock: Identifiable, Equatable {
    enum Kind: Equatable {
        case heading(level: Int)
        case paragraph
        /// with its number, 0 for a dot
        case item(number: Int)
        case pre
        case rule
        case picture(MailPicture, opens: BurnerLink?)
    }

    /// its place in the message
    let id: Int
    let kind: Kind
    /// how many quotes and lists it is inside
    var quote = 0
    var list = 0
    /// the way its own words run, which its mark and its quote's line follow
    var isRightToLeft = false
    var spans: [MailSpan] = []

    /// Something stands in its place. A picture on the web that has no words
    /// and opens nothing says nothing until the person asks for it.
    func shows(hasAskedForWeb: Bool) -> Bool {
        guard case .picture(let picture, let link) = kind else { return true }
        return picture.isInside || hasAskedForWeb || !picture.text.isEmpty || link != nil
    }
}

/// A block and how it stands to the one above it.
struct MailBlockPlace: Identifiable, Equatable {
    enum Gap {
        case none
        /// an item keeps to the one above it
        case tight
        case wide
    }

    let block: MailBlock
    let gap: Gap
    /// the line of its quote goes on from the block above
    let isQuoteJoined: Bool

    var id: Int { block.id }

    static func places(_ blocks: [MailBlock], hasAskedForWeb: Bool) -> [MailBlockPlace] {
        var above: MailBlock?
        return blocks.filter { $0.shows(hasAskedForWeb: hasAskedForWeb) }.map { block in
            defer { above = block }
            guard let above else { return .init(block: block, gap: .none, isQuoteJoined: false) }
            return .init(
                block: block,
                gap: 0 < block.list && 0 < above.list ? .tight : .wide,
                isQuoteJoined: 0 < block.quote && block.quote <= above.quote
            )
        }
    }
}
