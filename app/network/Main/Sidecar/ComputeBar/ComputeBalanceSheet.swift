//
//  ComputeBalanceSheet.swift
//  URnetwork
//
//  The compute balance's page over what the person was looking at, for the
//  bars outside of Account: closing it leaves them where the bar was. The
//  pages it leads to open in it too, and what is bought opens its sheets over
//  it. Storage opens in Account.
//

import SwiftUI

extension View {
    /// The compute balance over a signed-in screen. `leaves` is false where a
    /// page of Account would open behind that screen.
    func computeBalanceSheet(
        isPresented: Binding<Bool>, urApiService: UrApiServiceProtocol, leaves: Bool = true
    ) -> some View {
        modifier(ComputeBalancePresenting(isPresented: isPresented, urApiService: urApiService, leaves: leaves))
    }
}

private struct ComputeBalancePresenting: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.computePlans) private var plans

    @Binding var isPresented: Bool
    let urApiService: UrApiServiceProtocol
    let leaves: Bool

    func body(content: Content) -> some View {
        content.signedInSheet(isPresented: $isPresented) {
            sheet
            #if os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 640)
            #endif
        }
        // it goes with the bar that opened it
        .onReceive(sidecarShell.computeBar.$isOn) { isOn in
            if !isOn, isPresented {
                isPresented = false
            }
        }
    }

    @ViewBuilder
    private var sheet: some View {
        let page = ComputeBalanceSheet(leaves: leaves, dismiss: { isPresented = false })
        if let plans {
            // the app under this sheet can't open another one
            page.modifier(ComputePlansPresenting(plans: plans, urApiService: urApiService, isOverSheet: true))
        } else {
            page
        }
    }
}

struct ComputeBalanceSheet: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @State private var path: [SidecarAccountRoute] = []

    let leaves: Bool
    let dismiss: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            page(.computeBalance(.home))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done", action: dismiss)
                    }
                }
                .navigationDestination(for: SidecarAccountRoute.self) { route in
                    page(route)
                }
        }
    }

    /// The pages of Account that open here.
    static func isHere(_ route: SidecarAccountRoute) -> Bool {
        switch route {
        case .computeBalance, .models: return true
        default: return false
        }
    }

    @ViewBuilder
    private func page(_ route: SidecarAccountRoute) -> some View {
        let open = SidecarAccountOpen(page: open, back: { _ = path.popLast() })
        switch route {
        case .models(let route):
            ModelsArea(route: route, open: open)
        case .computeBalance(let route):
            ComputeBalanceArea(route: route, open: open, leaves: leaves)
        default:
            // nothing here leads to another
            SidecarHostStateView()
        }
    }

    private func open(_ next: AccountNavigationPath) {
        if case .sidecar(let route) = next, Self.isHere(route) {
            path.append(route)
        } else {
            dismiss()
            deepLinkRouter.open(.place(.account([next])))
        }
    }
}
