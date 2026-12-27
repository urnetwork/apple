//
//  FilePageGround.swift
//  URnetwork
//
//  The page as a finger or a mouse finds it: which row and which letter is under
//  a point, and where a place is drawn. Points are the page's, from the top left
//  of what is in sight.
//

import SwiftUI

#if os(iOS)
import UIKit
typealias FilePlatformView = UIView
typealias FilePlatformScroll = UIScrollView
#elseif os(macOS)
import AppKit
typealias FilePlatformView = NSView
typealias FilePlatformScroll = NSScrollView
#endif

/// The field that a row's text is drawn in.
protocol FilePageRowText: FilePlatformView {
    var kit: FileRowKit { get }
    /// where the cursor is, or where its selection began
    var anchorPlace: Int { get }
    /// takes the keyboard, with the cursor at a place
    func write(at place: Int)
    func type(_ keys: [FilePageKey])
}

final class FilePageGround: NSObject {
    private struct Shown {
        weak var box: FilePageRowBox?
        weak var text: (any FilePageRowText)?
    }

    var scrolled: () -> Void = {}
    /// the page moved on under a finger that stays where it was
    var moved: (CGPoint) -> Void = { _ in }
    var pressed: (CGPoint) -> Void = { _ in }
    var released: () -> Void = {}
    var canPress: (CGPoint) -> Bool = { _ in false }
    /// the text of a row is there now
    var cameIn: (Int64) -> Void = { _ in }

    weak var page: FilePlatformView?
    private var shown: [Int64: Shown] = [:]
    private weak var scroll: FilePlatformScroll?
    private var watching: Any?
    private var pulling: Timer?
    private var finger = CGPoint.zero
    private var pull: CGFloat = 0

    deinit {
        pulling?.invalidate()
        #if os(macOS)
        if let watching { NotificationCenter.default.removeObserver(watching) }
        #endif
    }

    // MARK: the rows that are drawn

    /// A view goes from one row to another as rows come and go before it, so it
    /// is asked which one it draws.
    func put(_ box: FilePageRowBox) {
        shown[box.rowId, default: Shown()].box = box
        follow(box)
    }

    func put(_ text: any FilePageRowText, for rowId: Int64) {
        guard shown[rowId]?.text !== text else { return }
        shown[rowId, default: Shown()].text = text
        DispatchQueue.main.async { [weak self] in self?.cameIn(rowId) }
    }

    func text(_ rowId: Int64) -> (any FilePageRowText)? {
        guard let text = shown[rowId]?.text, text.window != nil, text.kit.acts.page?.rowId == rowId else { return nil }
        return text
    }

    func kit(_ rowId: Int64) -> FileRowKit? { text(rowId)?.kit }

    private func box(_ rowId: Int64) -> CGRect? {
        guard let page, let box = shown[rowId]?.box, box.rowId == rowId, box.window != nil else { return nil }
        return box.convert(box.bounds, to: page)
    }

    // MARK: points and places

    private func boxes(_ rows: [Int: FilePageRow]) -> [(index: Int, box: CGRect)] {
        rows.compactMap { index, row in box(row.id).map { (index, $0) } }.sorted { $0.index < $1.index }
    }

    /// The row under a point; nil between the rows and under them.
    func row(at point: CGPoint, among rows: [Int: FilePageRow]) -> Int? {
        boxes(rows).first { $0.box.minY <= point.y && point.y < $0.box.maxY }?.index
    }

    /// The place nearest to a point.
    func spot(at point: CGPoint, among rows: [Int: FilePageRow]) -> FilePageSpot? {
        let boxes = boxes(rows)
        guard let (index, box) = boxes.last(where: { $0.box.minY <= point.y }) ?? boxes.first, let row = rows[index] else {
            return nil
        }
        if row.isWhole {
            return FilePageSpot(rowId: row.id, index: index, at: point.y < box.midY ? 0 : 1, isWhole: true)
        }
        guard let page, let text = text(row.id) else { return FilePageSpot(rowId: row.id, index: index, at: 0) }
        let at = box.maxY <= point.y ? text.kit.storage.length : text.kit.place(at: text.convert(point, from: page))
        return FilePageSpot(rowId: row.id, index: index, at: at)
    }

    /// The cursor's line at a place, nil where its row isn't drawn.
    func end(of spot: FilePageSpot) -> CGRect? {
        guard let page, let box = box(spot.rowId) else { return nil }
        if spot.isWhole {
            return CGRect(x: spot.at == 0 ? box.minX : box.maxX, y: spot.at == 0 ? box.minY : box.maxY, width: 0, height: 0)
        }
        return text(spot.rowId).map { $0.convert($0.kit.caret(at: spot.at), to: page) }
    }

    // MARK: the page moves

    /// Moves the page on while a finger is at its edge; nil when it went up.
    func pull(at point: CGPoint?) {
        guard let point, let page else {
            pulling?.invalidate()
            pulling = nil
            return
        }
        finger = point
        let edge = KitSpace.target
        let high = page.bounds.height
        pull = point.y < edge ? point.y - edge : max(point.y - (high - edge), 0)
        if pull == 0 {
            pulling?.invalidate()
            pulling = nil
        } else if pulling == nil {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.pullOn() }
            // a finger or a mouse that is down has a mode of its own
            RunLoop.main.add(timer, forMode: .common)
            pulling = timer
        }
    }

    private func pullOn() {
        if scroll(by: pull * 0.2) { moved(finger) }
    }

    private func follow(_ box: FilePageRowBox) {
        guard let scroll = box.pageScroll, scroll !== self.scroll else { return }
        self.scroll = scroll
        watch(scroll)
    }

    #if os(iOS)
    private func scroll(by step: CGFloat) -> Bool {
        guard let scroll else { return false }
        let room = scroll.adjustedContentInset
        let last = max(scroll.contentSize.height + room.bottom - scroll.bounds.height, -room.top)
        let next = min(max(scroll.contentOffset.y + step, -room.top), last)
        guard next != scroll.contentOffset.y else { return false }
        scroll.contentOffset.y = next
        return true
    }

    private func watch(_ scroll: UIScrollView) {
        watching = scroll.observe(\.contentOffset) { [weak self] _, _ in self?.scrolled() }
        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        press.delegate = self
        scroll.addGestureRecognizer(press)
    }

    @objc private func longPress(_ press: UILongPressGestureRecognizer) {
        guard let page else { return }
        let point = press.location(in: page)
        switch press.state {
        case .began: pressed(point)
        case .changed: moved(point)
        case .ended, .cancelled, .failed: released()
        default: break
        }
    }
    #elseif os(macOS)
    private func scroll(by step: CGFloat) -> Bool {
        guard let scroll, let document = scroll.documentView else { return false }
        let clip = scroll.contentView
        var room = clip.bounds
        room.origin.y += document.isFlipped ? step : -step
        let next = clip.constrainBoundsRect(room).origin
        guard next != clip.bounds.origin else { return false }
        clip.scroll(to: next)
        scroll.reflectScrolledClipView(clip)
        return true
    }

    private func watch(_ scroll: NSScrollView) {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        scroll.contentView.postsBoundsChangedNotifications = true
        watching = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak self] _ in self?.scrolled() }
    }
    #endif
}

#if os(iOS)
extension FilePageGround: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ press: UIGestureRecognizer) -> Bool {
        page.map { canPress(press.location(in: $0)) } ?? false
    }

    /// A text's own long press knows its row alone.
    func gestureRecognizer(
        _ press: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard let page, other is UILongPressGestureRecognizer, other.view !== press.view else { return false }
        return canPress(press.location(in: page))
    }
}
#endif

// MARK: the views that say where things are

/// Lies under the whole page.
struct FilePageRoom {
    let ground: FilePageGround
}

/// Lies under one row, as large as it.
struct FilePageRowPlace {
    let ground: FilePageGround
    let rowId: Int64
}

final class FilePageRowBox: FilePlatformView {
    fileprivate(set) var rowId: Int64 = 0
    fileprivate weak var ground: FilePageGround?

    /// The page's, and not the one that code scrolls in: this lies under both.
    var pageScroll: FilePlatformScroll? {
        #if os(iOS)
        var view = superview
        while let next = view {
            if let scroll = next as? UIScrollView { return scroll }
            view = next.superview
        }
        return nil
        #elseif os(macOS)
        return enclosingScrollView
        #endif
    }

    func take(_ rowId: Int64, _ ground: FilePageGround) {
        self.rowId = rowId
        self.ground = ground
        ground.put(self)
    }

    #if os(iOS)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { ground?.put(self) }
    }
    #elseif os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { ground?.put(self) }
    }
    #endif
}

#if os(iOS)
extension FilePageRoom: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { ground.page = view }
}

extension FilePageRowPlace: UIViewRepresentable {
    func makeUIView(context: Context) -> FilePageRowBox { FilePageRowBox() }
    func updateUIView(_ view: FilePageRowBox, context: Context) { view.take(rowId, ground) }
}
#elseif os(macOS)
/// From the top, as SwiftUI counts.
private final class FilePageRoomView: NSView {
    override var isFlipped: Bool { true }
}

extension FilePageRoom: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { FilePageRoomView() }
    func updateNSView(_ view: NSView, context: Context) { ground.page = view }
}

extension FilePageRowPlace: NSViewRepresentable {
    func makeNSView(context: Context) -> FilePageRowBox { FilePageRowBox() }
    func updateNSView(_ view: FilePageRowBox, context: Context) { view.take(rowId, ground) }
}
#endif
