//
//  CloudSetupController.swift
//  URnetwork
//
//  Setting up a machine in the person's own cloud, a step at a time, over the
//  sdk's SidecarCloudSetupViewController (DESIGN-UI CL1 to CL9).
//

import Foundation
import URnetworkSdk

struct CloudSetupScreen: SidecarScreenValue {
    struct Offer: Identifiable {
        let id: String
        let kindIds: [String]
        let sizeIds: [String]
    }

    struct Choice {
        var cloudId = ""
        var kindId = ""
        var holdsStore = false
        var regionId = ""
        var sizeId = ""
        var diskGib: Int64 = 0
    }

    struct Project: Identifiable {
        let id: String
        let name: String
        /// nothing can be made in it
        let isBillingOff: Bool
    }

    struct Region: Identifiable {
        let id: String
        /// both 0 until the regions were compared
        let hourNanoUsd: Int64
        let roundTripMicros: Int64
    }

    /// A step of the making.
    struct Make: Identifiable {
        let id: String
        /// SdkSidecarCloudMakeDone and the like
        let stateId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarCloudSetup* step
    var stepId = SdkSidecarCloudSetupCloud
    var canGoBack = false
    var offers: [Offer] = []
    var choice = Choice()
    var canHoldStore = false
    /// this app has a browser to sign in with
    var canSignIn = false
    /// Google's project, once it is picked
    var accountName = ""
    /// nil until Google answered
    var projects: [Project]?
    var projectCount = 0
    var projectSearch = ""
    var regions: [Region] = []
    var regionsShown = KitShown.loading
    var canCompare = false
    var isComparing = false
    var price: CloudPrice?
    var priceShown = KitShown.loading
    /// an SdkSidecarCloudSetupAct*, "" for none
    var actId = ""
    /// what is made, nil before that
    var machine: CloudMachine?
    var makes: [Make] = []
    var isWaitingForConsole = false
    var isWaitingForApproval = false
    var canTryAgain = false
    /// Try again and Delete what was made open Google's sign-in first, and go
    /// on by themselves then
    var signsInFirst = false
    var notice: CloudNotice?
    /// an SdkSidecarCloudMissing* id of why there is no offer
    var missingId = ""
    /// the person can hand in the link of AWS's console
    var canHandInLink = false
    /// an SdkSidecarCloudError* of the link that was handed in, "" for none
    var linkErrorId = ""
    /// what Delete what was made left in the cloud
    var left = CloudLeft()
    /// the page of who can read the work comes first
    var needsTiers = false

    var offer: Offer? { offers.first { $0.id == choice.cloudId } }

    /// What the page has at its foot.
    enum Foot: Equatable {
        /// Google's page is open: the way out of it
        case waiting
        case account, kind, place
        /// a making that failed, with Try again where it can
        case failed(canTryAgain: Bool)
        case done
    }

    var foot: Foot? {
        switch stepId {
        case SdkSidecarCloudSetupAccount:
            if actId == SdkSidecarCloudSetupActSignIn { return .waiting }
            return projects == nil ? .account : nil
        case SdkSidecarCloudSetupMaking:
            if actId == SdkSidecarCloudSetupActSignIn { return .waiting }
            return machine?.stateId == SdkSidecarCloudMachineFailed ? .failed(canTryAgain: canTryAgain) : nil
        case SdkSidecarCloudSetupKind: return .kind
        case SdkSidecarCloudSetupPlace: return .place
        case SdkSidecarCloudSetupDone: return .done
        default: return nil
        }
    }
}

final class CloudSetupController: SidecarScreenController {
    private let setup: SdkSidecarCloudSetupViewController

    /// `purposeId` is an SdkSidecarCloudFor*. `machineId` is a machine that is
    /// being made, "" for a new one.
    init?(_ source: SidecarSource, purposeId: String, machineId: String) {
        guard let setup = source.sidecar.openCloudSetupViewController(
            source.api, purposeId: purposeId, resourceKey: machineId
        ) else { return nil }
        self.setup = setup
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = setup.add(CloudSetupChanges(changed))
        return { sub?.close() }
    }

    func start() { setup.start() }
    func stop() { setup.stop() }
    func close() { setup.close() }

    func read(after held: CloudSetupScreen?) -> CloudSetupScreen? {
        sidecarRead(after: held, from: CloudSetupScreen(), since: setup.getSnapshotSince) { next, snapshot in
            next = CloudSetupScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                stepId: snapshot.stepId,
                canGoBack: snapshot.canGoBack,
                offers: sidecarValues(snapshot.offers?.len(), { snapshot.offers?.get($0) }) { offer in
                    .init(
                        id: offer.cloudId,
                        kindIds: sidecarValues(offer.kinds?.len(), { offer.kinds?.get($0) }) { $0.id_ },
                        sizeIds: offer.sizeIds.map(sidecarStrings) ?? []
                    )
                },
                choice: snapshot.choice.map {
                    .init(
                        cloudId: $0.cloudId, kindId: $0.kindId, holdsStore: $0.storeOn, regionId: $0.regionId,
                        sizeId: $0.sizeId, diskGib: $0.diskGib
                    )
                } ?? .init(),
                canHoldStore: snapshot.canHoldStore,
                canSignIn: snapshot.canSignIn,
                accountName: snapshot.accountName,
                projects: !snapshot.projectsIn ? nil : sidecarValues(
                    snapshot.projects?.len(), { snapshot.projects?.get($0) }
                ) { .init(id: $0.id_, name: $0.name, isBillingOff: $0.billingOff) },
                projectCount: Int(snapshot.projectCount),
                projectSearch: snapshot.projectSearch,
                regions: sidecarValues(snapshot.regions?.len(), { snapshot.regions?.get($0) }) {
                    .init(id: $0.id_, hourNanoUsd: $0.hourNanoUsd, roundTripMicros: $0.roundTripMicros)
                },
                regionsShown: KitShown(snapshot.regionsRead),
                canCompare: snapshot.canCompare,
                isComparing: snapshot.comparing,
                price: snapshot.price.map(CloudPrice.init),
                priceShown: KitShown(snapshot.priceRead),
                actId: snapshot.actId,
                machine: snapshot.machine.map(CloudMachine.init),
                makes: sidecarValues(snapshot.makes?.len(), { snapshot.makes?.get($0) }) {
                    .init(id: $0.id_, stateId: $0.stateId)
                },
                isWaitingForConsole: snapshot.waitsForConsole,
                isWaitingForApproval: snapshot.waitsForApproval,
                canTryAgain: snapshot.canTryAgain,
                signsInFirst: snapshot.signsInFirst,
                notice: CloudNotice(
                    id: snapshot.noticeId, errorId: snapshot.noticeErrorId, text: snapshot.noticeText
                ),
                missingId: snapshot.missingId,
                canHandInLink: snapshot.canPasteLink,
                linkErrorId: snapshot.linkErrorId,
                left: CloudLeft(parts: CloudPart.all(snapshot.left), cloudId: snapshot.leftCloudId),
                needsTiers: snapshot.needsTiers
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { setup.refresh() }
    func back() { setup.back() }
    func choose(_ offer: CloudSetupScreen.Offer) { setup.chooseCloud(offer.id) }
    func signIn() { setup.signIn() }
    func cancelSignIn() { setup.cancelSignIn() }
    func openConsoleAgain() { setup.openConsoleAgain() }
    /// The link of AWS's console, from the person's own hand.
    func handIn(link: String) { setup.setConsoleLink(link) }
    func searchProjects(_ text: String) { setup.searchProjects(text) }
    func choose(_ project: CloudSetupScreen.Project) { setup.chooseProject(project.id) }
    func chooseKind(_ kindId: String) { setup.chooseKind(kindId) }
    func setHoldsStore(_ holdsStore: Bool) { setup.setStoreOn(holdsStore) }
    func next() { setup.next() }
    func chooseRegion(_ regionId: String) { setup.chooseRegion(regionId) }
    /// The cloud sees this device ask each region: the page says so first.
    func compareRegions() { setup.compareRegions() }
    func chooseSize(_ sizeId: String) { setup.chooseSize(sizeId) }
    func setDisk(_ gib: Int64) { setup.setDiskGib(gib) }
    func refreshPrice() { setup.refreshPrice() }
    /// Makes what `price` is of, once.
    func create(_ price: CloudPrice) { setup.create(price.version) }
    /// Not now, where the making waits for the page of the privacy tiers. The
    /// choices stay.
    func cancelCreate() { setup.cancelCreate() }
    /// Goes on with the machine that failed. Nothing is made twice.
    func tryAgain() { setup.tryAgain() }
    func deleteMade() { setup.deleteMade() }
    func dismissNotice() { setup.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class CloudSetupChanges: NSObject, SdkSidecarCloudSetupViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func cloudSetupViewChanged() {
        changed()
    }
}
