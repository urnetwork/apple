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
            send: { ClientEvents.shared.add($0.sdkEvent()) }
        ))
    }

    var body: some View {
        let card = BetaCard.card(
            showsBeta: gate.showsBeta && deviceManager.device === device,
            isGuest: GuestAccount.isGuest(
                guestModeClaim: deviceManager.parsedJwt?.guestMode,
                serverGuest: balance.isGuest
            ),
            state: balance.earlyAccess
        )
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
}
