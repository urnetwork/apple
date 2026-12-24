//
//  MovingTabIcons.swift
//  URnetwork
//

#if os(iOS)
import SwiftUI
import UIKit

/// Bot's and Burner's icons while there is work, in the bar that the system
/// draws: it can turn no view of ours, but it plays an animated image by itself
/// (DESIGN-ICON.md 6). Each still icon comes back as its loop passes a resting
/// place.
@MainActor
final class MovingTabIcons: ObservableObject {
    /// in the place of the still drawing, by tab
    @Published private var images: [MainNavigationTab: UIImage] = [:]
    private var icons: [MainNavigationTab: Icon] = [.bot: Icon(), .burner: Icon()]

    func image(_ tab: MainNavigationTab, isSelected: Bool) -> Image {
        images[tab].map { Image(uiImage: $0) } ?? tab.image(isSelected: isSelected)
    }

    /// `moves` is false where the system doesn't play the image, and for a
    /// person who wants no motion: Bot's faded ends then tell of the work.
    func follow(working: Set<MainNavigationTab>, moves: Bool) {
        for (tab, icon) in icons where icon.isWorking != working.contains(tab) || icon.moves != moves {
            icon.isWorking = working.contains(tab)
            icon.moves = moves
            icon.stop?.cancel()
            icon.stop = nil
            if !moves {
                icon.making?.cancel()
                icon.making = nil
                rest(tab, icon)
                if icon.isWorking, tab == .bot {
                    images[tab] = TabIconPictures.busyBot
                }
            } else if icon.playing != nil {
                if !icon.isWorking {
                    restSoon(tab, icon)
                }
            } else if icon.isWorking {
                play(tab, icon)
            } else if icon.making == nil {
                rest(tab, icon)
            }
        }
    }

    /// Work that ended while the pictures were made still shows, by one turn
    /// or one face.
    private func play(_ tab: MainNavigationTab, _ icon: Icon) {
        guard !icon.pictures.isEmpty else {
            if icon.making == nil {
                icon.making = Task { [weak self] in
                    let pictures = await Task.detached(priority: .userInitiated) { TabIconPictures.loop(tab) }.value
                    guard !Task.isCancelled, let self, !pictures.isEmpty else { return }
                    icon.making = nil
                    icon.pictures = pictures
                    self.play(tab, icon)
                    if !icon.isWorking {
                        self.restSoon(tab, icon)
                    }
                }
            }
            return
        }
        let loop = TabIconLoop(tab: tab, facesBefore: icon.facesBefore)
        // the loop starts with the face that is on top
        let first = icon.pictures.count * loop.facesBefore / BurnerWheel.faceCount
        let frames = Array(icon.pictures[first...] + icon.pictures[..<first])
        guard let image = UIImage.animatedImage(with: frames, duration: loop.seconds) else { return }
        images[tab] = image.withRenderingMode(.alwaysTemplate)
        icon.playing = (loop, .now())
    }

    /// The timer is exact: a picture later the icon would jump.
    private func restSoon(_ tab: MainNavigationTab, _ icon: Icon) {
        guard let (loop, start) = icon.playing else { return }
        let played = max(0.001, Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9)
        let restsAt = played + loop.secondsToRest(after: played)
        let stop = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        stop.schedule(deadline: start + restsAt, leeway: .nanoseconds(0))
        stop.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.rest(tab, icon) }
        }
        icon.stop = stop
        stop.resume()
    }

    private func rest(_ tab: MainNavigationTab, _ icon: Icon) {
        if let (loop, start) = icon.playing {
            let played = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
            icon.facesBefore = loop.faces(after: played)
        }
        icon.playing = nil
        icon.stop?.cancel()
        icon.stop = nil
        let image = icon.facesBefore == 0
            ? nil : icon.pictures[icon.pictures.count * icon.facesBefore / BurnerWheel.faceCount]
        if images[tab] != image {
            images[tab] = image
        }
    }

    private final class Icon {
        var isWorking = false
        var moves = false
        /// one turn, or every face from the first one on; empty until there
        /// was work
        var pictures: [UIImage] = []
        var making: Task<Void, Never>?
        var playing: (TabIconLoop, DispatchTime)?
        var stop: DispatchSourceTimer?
        /// how many faces have come to the top
        var facesBefore = 0
    }
}

/// The pictures of a loop. Each is 40 pt wide, and the bar places it as an icon
/// of 32: the turning spiral reaches past the icon's box.
private enum TabIconPictures {
    private static let scale = 3
    private static let side = 40 * scale

    static let busyBot = bot(count: 1).first

    static func loop(_ tab: MainNavigationTab) -> [UIImage] {
        let loop = TabIconLoop(tab: tab)
        return tab == .bot ? bot(count: loop.pictureCount) : burner(loop)
    }

    /// The finished drawing, scaled once and then only turned.
    private static func bot(count: Int) -> [UIImage] {
        let name = MainNavigationTabIcon.busyBot(width: 32, scale: Double(scale))
        guard let drawing = UIImage(named: name)?.cgImage, let small = picture({ context in
            context.interpolationQuality = .high
            context.draw(drawing, in: CGRect(x: 0, y: 0, width: side, height: side))
        }) else { return [] }
        let half = CGFloat(side) / 2
        return pictures(count: count) { index, context in
            context.interpolationQuality = .high
            context.translateBy(x: half, y: half)
            context.rotate(by: -2 * .pi * CGFloat(index) / CGFloat(count))
            context.draw(small, in: CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half))
        }
    }

    /// A face that holds is one picture, shown again and again.
    private static func burner(_ loop: TabIconLoop) -> [UIImage] {
        let turns = (0..<loop.pictureCount).map {
            BurnerWheel.turn(from: 0, after: Double($0) / TabIconLoop.picturesPerSecond)
        }
        var made: [Double: UIImage] = [:]
        let frames = turns.compactMap { turn in
            if made[turn] == nil {
                made[turn] = picture { context in
                    // the icon's units, 0,0 in the middle and y down
                    context.translateBy(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
                    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                    for (path, opacity) in BurnerWheel.shapes(turn: turn, isTiny: false) {
                        context.setFillColor(gray: 1, alpha: opacity)
                        context.addPath(path)
                        context.fillPath(using: .evenOdd)
                    }
                }.map(frame)
            }
            return made[turn]
        }
        return frames.count == turns.count ? frames : []
    }

    private static func pictures(count: Int, draw: (Int, CGContext) -> Void) -> [UIImage] {
        let frames = (0..<count).compactMap { index in picture { draw(index, $0) }.map(frame) }
        return frames.count == count ? frames : []
    }

    private static func picture(_ draw: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        draw(context)
        return context.makeImage()
    }

    private static func frame(_ picture: CGImage) -> UIImage {
        UIImage(cgImage: picture, scale: CGFloat(scale), orientation: .up)
            .withRenderingMode(.alwaysTemplate)
            .withAlignmentRectInsets(UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4))
    }
}

extension View {
    /// `isShown` is false while the app is hidden, where nothing turns.
    func movesTabIcons(_ icons: MovingTabIcons, tabs: [SidecarShellScreen.Tab], isShown: Bool) -> some View {
        modifier(MovesTabIcons(icons: icons, tabs: tabs, isShown: isShown))
    }
}

private struct MovesTabIcons: ViewModifier {
    private struct Work: Equatable {
        let tabs: Set<MainNavigationTab>
        let moves: Bool
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var widthClass

    let icons: MovingTabIcons
    let tabs: [SidecarShellScreen.Tab]
    let isShown: Bool

    private var work: Work {
        Work(
            tabs: isShown ? Set(tabs.filter(\.isWorking).map(\.id)) : [],
            moves: isShown && !reduceMotion && Self.barPlays && !hasTopBar
        )
    }

    /// iOS 17.2 shows the first picture alone; from 18.5 on it was seen to
    /// play.
    private static let barPlays: Bool = {
        if #available(iOS 18.0, *) { return true }
        return false
    }()

    /// The bar at the top of an iPad has titles and no icons.
    private var hasTopBar: Bool { UIDevice.current.userInterfaceIdiom == .pad && widthClass == .regular }

    func body(content: Content) -> some View {
        content
            .onAppear { icons.follow(working: work.tabs, moves: work.moves) }
            .onChange(of: work) { icons.follow(working: $0.tabs, moves: $0.moves) }
    }
}
#endif
