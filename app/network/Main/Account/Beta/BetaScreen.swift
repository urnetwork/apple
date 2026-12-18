import SwiftUI
import URnetworkSdk

/// Both Account layouts use the same session, plan and test-channel gate.
struct BetaScreen: View {
    @ObservedObject private var gate = BetaChannelGate.shared
    @ObservedObject private var balance: SubscriptionBalanceViewModel
    @ObservedObject private var deviceManager: DeviceManager
    @StateObject private var actions: BetaViewModel
    private let device: SdkDeviceRemote
    private let urApiService: UrApiServiceProtocol
    private let networkName: String

    init(
        api: SdkApi,
        device: SdkDeviceRemote,
        deviceManager: DeviceManager,
        balance: SubscriptionBalanceViewModel,
        urApiService: UrApiServiceProtocol,
        networkName: String
    ) {
        self.balance = balance
        self.device = device
        self.deviceManager = deviceManager
        self.urApiService = urApiService
        self.networkName = networkName
        _actions = StateObject(wrappedValue: BetaViewModel(
            calls: SdkEarlyAccessCalls(api: api),
            readPlan: { [weak balance] in await balance?.refreshEarlyAccess() },
            isCurrent: { [weak deviceManager, weak device] in
                guard let device else { return false }
                return deviceManager?.device === device
            },
            currentCard: { [weak deviceManager, weak balance, weak device] in
                guard let device, let deviceManager, let balance else { return .hidden }
                return Self.card(device: device, deviceManager: deviceManager, balance: balance, gate: .shared)
            },
            send: { ClientEvents.shared.add($0.sdkEvent()) }
        ))
    }

    private static func card(
        device: SdkDeviceRemote,
        deviceManager: DeviceManager,
        balance: SubscriptionBalanceViewModel,
        gate: BetaChannelGate
    ) -> BetaCard {
        BetaCard.card(
            showsBeta: gate.showsBeta && deviceManager.device === device,
            isGuest: GuestAccount.isGuest(
                guestModeClaim: deviceManager.parsedJwt?.guestMode,
                serverGuest: balance.isGuest
            ),
            state: balance.earlyAccess
        )
    }

    var body: some View {
        let card = Self.card(device: device, deviceManager: deviceManager, balance: balance, gate: gate)
        // A refresh clears the old links before the next plan arrives.
        // Keep the visit alive while the card itself is briefly absent.
        ZStack {
            if card.shows {
                BetaView(
                    viewModel: actions,
                    card: card,
                    networkName: networkName,
                    urApiService: urApiService
                )
                .navigationTitle("Beta")
            }
        }
        .onDisappear {
            actions.cardHidden()
        }
    }
}
