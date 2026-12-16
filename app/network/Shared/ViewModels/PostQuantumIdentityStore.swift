//
//  PostQuantumIdentityStore.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/21/26.
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * One identity row: a provider with an established, identity-verified e2e
 * session (the provider identities list and the panel deck), and also the
 * device's own identity on the panel's top row — same shape, same layout.
 * The hash and its grouped forms are the sdk row's
 * (PostQuantumIdentityViewController's PostQuantumIdentityRow), the same on
 * every platform; nothing here groups a hash.
 */
struct ProviderIdentityRow: Identifiable, Equatable {
    let clientId: String
    // the canonical hash: what a copy puts on the clipboard
    let publicKeyHash: String
    // the hash as a row shows it: the first 4 groups, an ellipsis, the last 2
    let displayHash: String
    // every group of the hash, for the share view
    let groupedHash: String
    // the raw public identity key, which the identicons are asked for by
    let publicKey: Data
    // list-row size raster
    let identicon: IdenticonImage?
    // panel-deck size raster
    let identiconSmall: IdenticonImage?
    // badge-size raster, rendered next to the client id in provider
    // locations to mark a provider with a verified e2e session
    let identiconBadge: IdenticonImage?

    var id: String { clientId }

    // the identicons derive from the public key, which the hash captures, and
    // are cached per (key, size) -- so value equality is the ids, the hash and
    // the identity of the rasters: a raster that lands after the row was first
    // shown changes the row, and an unchanged row stays equal
    static func == (lhs: ProviderIdentityRow, rhs: ProviderIdentityRow) -> Bool {
        lhs.clientId == rhs.clientId &&
            lhs.publicKeyHash == rhs.publicKeyHash &&
            lhs.identicon === rhs.identicon &&
            lhs.identiconSmall === rhs.identiconSmall &&
            lhs.identiconBadge === rhs.identiconBadge
    }
}

private class PostQuantumIdentityChangeListener: NSObject, SdkPostQuantumIdentityListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func providerIdentitiesChanged() {
        callback()
    }
}

/**
 * Publishes the device's own public identity key (identicon + canonical
 * hash) and the live providers with an identity-verified e2e session. The
 * state comes from the SDK PostQuantumIdentityViewController, shared by
 * every platform; this store maps it onto UI types and re-reads on every
 * `providerIdentitiesChanged`.
 *
 * The identicons render in the controller (getIdenticonPng), on its own
 * goroutine, and decode here off the main thread: never on the main thread,
 * where the render held the ui (factury crash/android A22, the same render
 * as Android's). A raster shows the placeholder until it is ready.
 */
@MainActor
class PostQuantumIdentityStore: ObservableObject {

    // identicon display point sizes; rasters render at 2x
    // the provider-locations trailing badge next to the 11pt client id
    static let badgeIdenticonSize: CGFloat = 16
    static let deckIdenticonSize: CGFloat = 28
    static let rowIdenticonSize: CGFloat = 40
    // the panel's own-identity identicon: 2x a list row
    static let panelIdenticonSize: CGFloat = 80
    // the share dialog identicon: 4x the panel, sized for screenshots
    static let shareIdenticonSize: CGFloat = 320

    // the device's own identity (key hash + identicon + client id), shaped
    // like a provider identities row so the panel renders it identically
    @Published private(set) var ownIdentityRow: ProviderIdentityRow? = nil

    // providers with an established, identity-verified e2e session
    @Published private(set) var providerIdentities: [ProviderIdentityRow] = []

    private var device: SdkDeviceRemote?
    private var viewController: SdkPostQuantumIdentityViewController?
    private var identitiesSub: SdkSubProtocol?

    // an identicon a view asked for: its key and display point size
    private struct IdenticonAsk {
        let key: Data
        let size: CGFloat
    }

    // the identicons the views asked for, by (key hash, point size). The
    // controller renders each and tells the listener once ready (update)
    private var identiconAsks: [String: IdenticonAsk] = [:]

    // the decoded rasters, by (key hash, point size). Published, so a view
    // that drew the placeholder redraws when its raster lands
    @Published private var identiconImages: [String: IdenticonImage] = [:]

    // the controller's png of each decoded raster, what a share sends
    private var identiconPngs: [String: Data] = [:]

    // (key hash, point size) taken for a decode, so each raster decodes once
    private var identiconDecodes: Set<String> = []

    // a new device drops the decodes made for the one before it
    private var identiconGeneration = 0

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        let vc = device.openPostQuantumIdentityViewController()
        self.viewController = vc
        self.identitiesSub = vc?.add(PostQuantumIdentityChangeListener { [weak self] in
            DispatchQueue.main.async {
                self?.update()
            }
        })
        // start seeds the listener with the current state
        vc?.start()
        update()
    }

    func reset() {
        identitiesSub?.close()
        identitiesSub = nil
        if let viewController {
            if let device {
                device.close(viewController)
            } else {
                viewController.close()
            }
        }
        viewController = nil
        device = nil
        ownIdentityRow = nil
        providerIdentities = []
        identiconAsks = [:]
        identiconImages = [:]
        identiconPngs = [:]
        identiconDecodes = []
        identiconGeneration += 1
    }

    private static func identiconCacheKey(hash: String, size: CGFloat) -> String {
        "\(hash):\(Int(size))"
    }

    /**
     * The canonical identicon raster for `key` at `size` points, rendered at
     * 2x, or nil until it is ready. Neither renders nor decodes on the main
     * thread: the first ask queues the render in the controller, which tells
     * the listener once it is ready, and the png then decodes off the main
     * thread. A view that reads this redraws when the raster lands.
     */
    func identicon(key: Data, hash: String, size: CGFloat) -> IdenticonImage? {
        let cacheKey = Self.identiconCacheKey(hash: hash, size: size)
        if let image = identiconImages[cacheKey] {
            return image
        }
        if identiconAsks[cacheKey] == nil {
            identiconAsks[cacheKey] = IdenticonAsk(key: key, size: size)
            // queues the render; the png is here at once only when the
            // controller rendered it for an earlier ask
            if let png = viewController?.getIdenticonPng(key, size: Int(size * 2)) {
                decodeIdenticons([cacheKey: png])
            }
        }
        return nil
    }

    /**
     * The canonical identicon png for `hash` at `size` points (rendered at
     * 2x), the bytes a share sends, or nil until its raster is ready. Ask
     * `identicon` first: that queues the render.
     */
    func identiconPng(hash: String, size: CGFloat) -> Data? {
        identiconPngs[Self.identiconCacheKey(hash: hash, size: size)]
    }

    // Decodes the asked rasters the controller has rendered and not yet
    // decoded here. Run at each update, which the controller's notify starts.
    private func decodeRenderedIdenticons() {
        guard let vc = viewController else {
            return
        }
        var pngs: [String: Data] = [:]
        for (cacheKey, ask) in identiconAsks where !identiconDecodes.contains(cacheKey) {
            if let png = vc.getIdenticonPng(ask.key, size: Int(ask.size * 2)) {
                pngs[cacheKey] = png
            }
        }
        decodeIdenticons(pngs)
    }

    // Decodes `pngs` off the main thread, then publishes the rasters and
    // re-reads, so the rows carry them. A raster that fails to decode keeps
    // the placeholder and is not decoded again.
    private func decodeIdenticons(_ pngs: [String: Data]) {
        var decodePngs: [String: Data] = [:]
        for (cacheKey, png) in pngs where !identiconDecodes.contains(cacheKey) {
            identiconDecodes.insert(cacheKey)
            decodePngs[cacheKey] = png
        }
        if decodePngs.isEmpty {
            return
        }
        let generation = identiconGeneration
        Task { [weak self] in
            let images = await Task.detached(priority: .userInitiated) { () -> [String: IdenticonImage] in
                var images: [String: IdenticonImage] = [:]
                for (cacheKey, png) in decodePngs {
                    if let image = IdenticonImage(data: png) {
                        images[cacheKey] = image
                    }
                }
                return images
            }.value
            guard let self, generation == self.identiconGeneration else {
                return
            }
            for cacheKey in images.keys {
                self.identiconPngs[cacheKey] = decodePngs[cacheKey]
            }
            self.identiconImages.merge(images) { _, image in image }
            self.update()
        }
    }

    private func update() {
        guard let vc = self.viewController else {
            return
        }

        var ownRow: ProviderIdentityRow? = nil
        if let own = vc.getOwnIdentity(), let key = own.publicKey, !own.publicKeyHash.isEmpty {
            ownRow = ProviderIdentityRow(
                clientId: own.clientId?.idStr ?? "",
                publicKeyHash: own.publicKeyHash,
                displayHash: own.displayHash,
                groupedHash: own.groupedHash,
                publicKey: key,
                identicon: identicon(key: key, hash: own.publicKeyHash, size: Self.panelIdenticonSize),
                identiconSmall: nil,
                identiconBadge: nil
            )
        }
        if ownRow != ownIdentityRow {
            ownIdentityRow = ownRow
        }

        // the sdk's rows leave out a provider with no client id or key
        var rows: [ProviderIdentityRow] = []
        if let list = vc.getProviderIdentityRows() {
            for i in 0..<list.len() {
                guard let identity = list.get(i),
                      let clientId = identity.clientId,
                      let key = identity.publicKey else {
                    continue
                }
                let keyHash = identity.publicKeyHash
                rows.append(
                    ProviderIdentityRow(
                        clientId: clientId.idStr,
                        publicKeyHash: keyHash,
                        displayHash: identity.displayHash,
                        groupedHash: identity.groupedHash,
                        publicKey: key,
                        identicon: identicon(key: key, hash: keyHash, size: Self.rowIdenticonSize),
                        identiconSmall: identicon(key: key, hash: keyHash, size: Self.deckIdenticonSize),
                        identiconBadge: identicon(key: key, hash: keyHash, size: Self.badgeIdenticonSize)
                    )
                )
            }
        }
        if rows != providerIdentities {
            withAnimation(.easeInOut(duration: 0.25)) {
                providerIdentities = rows
            }
        }

        decodeRenderedIdenticons()
    }
}
