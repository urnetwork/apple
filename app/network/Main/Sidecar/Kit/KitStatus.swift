//
//  KitStatus.swift
//  URnetwork
//
//  A state as a dot and its words, a chip, and how far along a thing is.
//

import SwiftUI

/// A state as a mark. The first four are the busy indicator (DESIGN-UI "The
/// busy indicator"), told apart by shape as well as color, and only `working`
/// moves. The rest are for things that don't work: a repair, a check, a link.
enum KitDot: CaseIterable {
    /// something works right now: a blue dot that pulses
    case working
    /// it isn't finished and every piece of it waits: a hollow dot
    case waiting
    /// nothing to do for now, or off: a gray dot
    case idle
    /// it can't be reached: a gray ring with a slash
    case offline
    case good
    case caution
    case failed
}

/// The dot alone, which says nothing to a screen reader: its words stand
/// beside it (KitStatus) or in the row.
struct KitDotMark: View {
    let dot: KitDot

    var body: some View {
        mark
            .frame(width: KitSpace.dot, height: KitSpace.dot)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var mark: some View {
        let stroke = KitSpace.dot / 5
        switch dot {
        case .working:
            Circle()
                .fill(KitColor.working)
                .modifier(KitPulse())
        case .waiting:
            Circle()
                .strokeBorder(ThemePalette.textColor, lineWidth: stroke)
        case .idle:
            Circle()
                .fill(ThemePalette.textFaintColor)
        case .offline:
            ZStack {
                Circle()
                    .strokeBorder(ThemePalette.textFaintColor, lineWidth: stroke)
                Capsule()
                    .fill(ThemePalette.textFaintColor)
                    .frame(width: KitSpace.dot * 1.4, height: stroke)
                    .rotationEffect(.degrees(-45))
            }
        case .good:
            Circle()
                .fill(KitColor.good)
        case .caution:
            Circle()
                .fill(KitColor.caution)
        case .failed:
            Circle()
                .fill(KitColor.failed)
        }
    }
}

/// The busy dot's pulse. It stops with the view, and stands still under Reduce
/// Motion.
private struct KitPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFaint = false

    func body(content: Content) -> some View {
        content
            .opacity(isFaint ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: KitMotion.pulseSeconds).repeatForever(autoreverses: true)) {
                    isFaint = true
                }
            }
            .onDisappear {
                isFaint = false
            }
    }
}

/// A state: its dot and its words, always both.
struct KitStatus: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let dot: KitDot
    let words: String

    var body: some View {
        HStack(spacing: KitSpace.s) {
            KitDotMark(dot: dot)
            Text(verbatim: words)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The facts of one line that is never cut in the middle of one.
struct KitCutFacts: Equatable {
    /// where all of it fits
    let whole: [String]
    /// the same, what matters most first: as many as fit
    let narrow: [String]

    /// What the line may be, the longest first. The first fact stays, cut by
    /// the line's end.
    var lines: [[String]] {
        [whole] + narrow.indices.reversed().map { Array(narrow[...$0]) }
    }
}

/// `facts` on one line. A screen reader hears all of them, as one sentence.
struct KitFactsLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let facts: KitCutFacts

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(facts.lines.enumerated()), id: \.offset) { line($0.element) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: KitRules.facts(facts.whole) ?? ""))
    }

    private func line(_ facts: [String]) -> some View {
        Text(verbatim: KitRules.facts(facts) ?? "")
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .lineLimit(1)
    }
}

/// One or two words that mark a thing: the one in use, what needs the person,
/// a tag. Not a button.
struct KitChip: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var tone: KitTone = .neutral

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(tone.textColor)
            .lineLimit(1)
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(tone.tint, in: RoundedRectangle(cornerRadius: KitRadius.small))
    }
}

/// How far along a thing is (DESIGN-UI "Program progress and activity"): a
/// segment for each step of a short plan, one bar for a longer plan or a
/// count, and still stripes for work with no end. Failed work fills in the
/// error color. The bar never moves by itself. `spoken` is what a screen
/// reader says for it, the same facts as the words beside it.
struct KitProgressBar: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.layoutDirection) private var layoutDirection

    let progress: KitProgress
    let spoken: String

    var body: some View {
        let track = themeManager.currentTheme.borderBaseColor
        let share = progress.share.map { $0.formatted(.percent.precision(.fractionLength(0))) }
        Canvas { context, size in
            // a canvas draws left to right whatever the language reads
            if layoutDirection == .rightToLeft {
                context.translateBy(x: size.width, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            Self.draw(progress, track: track, in: context, size: size)
        }
        .frame(maxWidth: .infinity)
        .frame(height: KitSpace.track)
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityValue(Text(verbatim: share ?? ""))
    }

    private static func draw(_ progress: KitProgress, track: Color, in context: GraphicsContext, size: CGSize) {
        func fill(_ color: Color, from start: CGFloat, width: CGFloat) {
            guard 0 < width else { return }
            context.fill(
                Path(CGRect(x: start, y: 0, width: width, height: size.height)),
                with: .color(color)
            )
        }
        func draw(_ part: KitPart, from start: CGFloat, width: CGFloat) {
            fill(track, from: start, width: width)
            let worked = width * CGFloat(part.filled - part.failed)
            fill(ThemePalette.accentMarkColor, from: start, width: worked)
            fill(KitColor.failed, from: start + worked, width: width * CGFloat(part.failed))
        }
        switch progress {
        case .filled(let part):
            draw(part, from: 0, width: size.width)
        case .segments(let parts):
            let count = CGFloat(parts.count)
            let gap = min(KitSpace.segment, size.width / (count * 2))
            let width = (size.width - gap * (count - 1)) / count
            for (index, part) in parts.enumerated() {
                draw(part, from: (width + gap) * CGFloat(index), width: width)
            }
        case .indefinite:
            fill(track, from: 0, width: size.width)
            var x = -size.height
            while x < size.width {
                var stripe = Path()
                stripe.move(to: CGPoint(x: x, y: size.height))
                stripe.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(stripe, with: .color(ThemePalette.faintDecorationColor), lineWidth: size.height / 3)
                x += size.height * 1.5
            }
        }
    }
}

/// A program's two answers together: how far along (`progress`, its bar and
/// its `words`) and whether anything works right now (`dot`, and `activity`,
/// what it does or waits for). One thing to a screen reader. A progress that
/// isn't known shows no bar, never an empty one.
struct KitProgressLines: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var progress: KitProgress?
    let dot: KitDot
    /// "12 of 20 · 1 failed · about 10 min left"
    let words: String
    /// "Working · running go test"
    var activity: String?
    /// one line under the bar, what it does now or else how far it is; a screen
    /// reader hears both
    var isShort = false
    /// what the bar is called where that isn't its words
    var spoken: String?
    /// the words where they stand on one line alone
    var facts: KitCutFacts?

    private var said: String {
        [words.isEmpty ? spoken : words, activity].compactMap { $0 }.joined(separator: ". ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if let progress {
                KitProgressBar(progress: progress, spoken: spoken ?? words)
                    .padding(.vertical, KitSpace.xs)
            }
            if let activity {
                if isShort || words.isEmpty {
                    // what it does now is the one line
                } else if let facts {
                    KitFactsLine(facts: facts)
                } else {
                    Text(verbatim: words)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                KitStatus(dot: dot, words: activity)
            } else {
                KitStatus(dot: dot, words: words)
            }
        }
        .lineLimit(isShort ? 1 : nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: said))
    }
}
