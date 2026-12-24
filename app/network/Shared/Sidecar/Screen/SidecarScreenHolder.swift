//
//  SidecarScreenHolder.swift
//  URnetwork
//
//  A sidecar screen's Go view controller as SwiftUI sees it. The controller
//  holds the screen's data, its states and its rules (plan
//  VIEW-CONTROLLERS.md); this opens it on the Sidecar, runs it while the
//  screen shows, and publishes what it says as one value on the main actor.
//  It decides nothing about the product.
//
//  Every call that opens, starts, stops, reads or closes the controller runs
//  on the holder's serial queue, in the order it was asked for. One read runs
//  at a time, each from the version the last one gave, so changes that come
//  during a read are one more read.
//

import Combine
import Foundation

/// A Go view controller, as the holder needs it. An area conforms the sdk's
/// class to it, in the screen's own file (FOUNDATION-apple.md has the
/// example).
protocol SidecarScreenController: AnyObject {
    /// What the screen draws: a value, read off the main actor.
    associatedtype Screen: SidecarScreenValue

    /// Calls `changed` on any thread, whenever there is something new to
    /// read, until what it returns is called.
    func listen(_ changed: @escaping () -> Void) -> () -> Void
    func start()
    func stop()
    func close()

    /// The screen now, made from the one held, or nil when it can't be read.
    func read(after held: Screen?) -> Screen?
}

protocol SidecarScreenValue {
    /// The snapshot's, which rises with every change and is never 0.
    var version: Int64 { get }

    /// It has a secret that is given once, or one the person typed, which a
    /// stop takes away (SidecarOnceGiven).
    var holdsOnceGiven: Bool { get }
}

extension SidecarScreenValue {
    var holdsOnceGiven: Bool { false }
}

@MainActor
final class SidecarScreenHolder<Source, Controller: SidecarScreenController>: ObservableObject {
    typealias Screen = Controller.Screen

    /// Nil until the controller's first snapshot, and once its Sidecar is gone.
    @Published private(set) var screen: Screen?

    /// The screen's actions are calls of this, which return at once. Nil
    /// before it opens and once its Sidecar is gone.
    private(set) var controller: Controller?

    private let open: (Source) -> Controller?
    private let queue = DispatchQueue(label: "network.ur.sidecar.screen", qos: .userInitiated)
    /// what the open controller belongs to; an answer for another is dropped
    private var sourceId: AnyHashable?
    private var reader: SidecarScreenReader<Controller>?
    private var isShown = false

    /// `open` makes the controller of a source: the sdk's opener, called off
    /// the main actor.
    init(_ open: @escaping (Source) -> Controller?) {
        self.open = open
    }

    deinit {
        reader?.end()
    }

    /// Follows the source while the screen shows, and stops while it doesn't.
    /// Another source, or none, closes the controller and forgets what was
    /// drawn, which may be another person's. `id` names the source.
    func follow(_ source: Source?, id: AnyHashable?, isShown: Bool) {
        if id != sourceId || source == nil {
            close()
            sourceId = source == nil ? nil : id
        }
        self.isShown = isShown
        guard let source else { return }
        if let reader {
            reader.setShown(isShown)
        } else if isShown {
            openController(of: source)
        }
    }

    /// The page came or went, on the source it had.
    func setShown(_ isShown: Bool) {
        guard isShown != self.isShown else { return }
        self.isShown = isShown
        reader?.setShown(isShown)
    }

    private func openController(of source: Source) {
        let open = self.open
        let reader = SidecarScreenReader<Controller>(queue: queue, make: { open(source) }) { [weak self] reader, controller, screen in
            guard let self, self.reader === reader else { return }
            if self.controller == nil {
                self.controller = controller
            }
            if let screen {
                self.screen = screen
            }
        }
        self.reader = reader
        reader.setShown(isShown)
    }

    private func close() {
        reader?.end()
        reader = nil
        controller = nil
        if screen != nil {
            screen = nil
        }
    }
}

/// One controller from its open to its close, confined to the holder's queue.
/// `publish` runs on the main actor.
private final class SidecarScreenReader<Controller: SidecarScreenController>: @unchecked Sendable {
    typealias Publish = @MainActor (SidecarScreenReader, Controller, Controller.Screen?) -> Void

    private let queue: DispatchQueue
    private let make: () -> Controller?
    private let publish: Publish

    // on the queue
    private var controller: Controller?
    private var endListening: (() -> Void)?
    private var held: Controller.Screen?
    private var isStarted = false
    private var isPublished = false
    private var isEnded = false

    // set by the listener on any thread, taken by the read
    private let lock = NSLock()
    private var isReadDue = false

    init(queue: DispatchQueue, make: @escaping () -> Controller?, publish: @escaping Publish) {
        self.queue = queue
        self.make = make
        self.publish = publish
    }

    /// Opens the controller the first time it shows, and again where the open
    /// failed before. A stopped controller has cleared its secrets, so the
    /// read after a stop takes them off the screen too.
    func setShown(_ shown: Bool) {
        queue.async { [self] in
            guard !isEnded, isStarted != shown else { return }
            if controller == nil {
                guard shown, let opened = make() else { return }
                controller = opened
                endListening = opened.listen { [weak self] in
                    self?.changed()
                }
            }
            isStarted = shown
            if shown {
                controller?.start()
            } else {
                controller?.stop()
            }
            read()
        }
    }

    func end() {
        queue.async { [self] in
            isEnded = true
            endListening?()
            endListening = nil
            controller?.close()
            controller = nil
            held = nil
        }
    }

    /// Any number of changes before the read are one read.
    private func changed() {
        let isFirst = lock.withLock {
            defer { isReadDue = true }
            return !isReadDue
        }
        guard isFirst else { return }
        queue.async { [self] in
            lock.withLock { isReadDue = false }
            read()
        }
    }

    private func read() {
        guard let controller else { return }
        var newer: Controller.Screen?
        if let next = controller.read(after: held), (held?.version ?? 0) < next.version {
            held = next
            newer = next
        }
        guard newer != nil || !isPublished else { return }
        isPublished = true
        let answer = SidecarScreenAnswer(reader: self, controller: controller, screen: newer, publish: publish)
        DispatchQueue.main.async {
            answer.run()
        }
    }
}

/// A read handed to the main actor. Unchecked: the screen is a value nobody
/// changes after the hand off, and the sdk's controllers may be called from
/// any thread.
private struct SidecarScreenAnswer<Controller: SidecarScreenController>: @unchecked Sendable {
    let reader: SidecarScreenReader<Controller>
    let controller: Controller
    let screen: Controller.Screen?
    let publish: SidecarScreenReader<Controller>.Publish

    @MainActor
    func run() {
        publish(reader, controller, screen)
    }
}
