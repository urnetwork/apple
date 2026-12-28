//
//  SsoSignInButton.swift
//  URnetwork
//
//  The one look of the single sign-on buttons, Google, Apple, Microsoft and
//  X, on the login screen (LoginFullButtons) and in the add sign-in method
//  sheet (AddAuthSheet): a full-width white pill of the login stack's height
//  and shape (LoginStackMetrics), the provider's logo at a fixed size just
//  left of its label, the two centered together as one group, and the label
//  in the theme's inverse text color at the stack's font, size and weight.
//  The button whose sign-in is in flight shows a spinner at its trailing
//  edge, another sign-in in flight dims it, and a press dims it. Only the
//  logo and the label differ by provider.
//
//  Brand rules: Google's full-color G, Apple's black logo with "Sign in with
//  Apple" in the system font (Apple's rules for a custom button), Microsoft's
//  four squares and X's black logo all sit on a white button, which each
//  provider's guide allows, so no provider changes the shape, size, font or
//  layout. Microsoft's guide suggests a 1pt grey border on a white button;
//  the stack leaves it out so the four look the same.
//

import SwiftUI

/// The login stack's metrics per platform: iOS keeps its 48pt capsules,
/// macOS its compact 30pt rounded rows; the tiles follow the same pill
/// treatment.
enum LoginStackMetrics {
    #if os(iOS)
    static let pillHeight: CGFloat = 48
    static let pillFont: CGFloat = 19
    static let pillIcon: CGFloat = 16
    static let ssoLogo: CGFloat = 18
    static let ssoLogoGap: CGFloat = 10
    static let pillSpinnerInset: CGFloat = 16
    static let gap: CGFloat = 12
    static let tileHeight: CGFloat = 64
    static let tileRadius: CGFloat = 14
    static let tileIcon: CGFloat = 22
    static let tileCaption: CGFloat = 11
    #else
    static let pillHeight: CGFloat = 30
    static let pillFont: CGFloat = 12
    static let pillIcon: CGFloat = 12
    static let ssoLogo: CGFloat = 12
    static let ssoLogoGap: CGFloat = 6
    static let pillSpinnerInset: CGFloat = 10
    static let gap: CGFloat = 8
    static let tileHeight: CGFloat = 48
    static let tileRadius: CGFloat = 8
    static let tileIcon: CGFloat = 14
    static let tileCaption: CGFloat = 10
    #endif
    static let tileGap: CGFloat = 8
    static let tilesPerRow = 4
    /// a button while another sign-in is in flight
    static let disabledOpacity: Double = 0.3
    /// a single sign-on button while pressed
    static let pressedOpacity: Double = 0.7
}

/// The pill shape of the full-width buttons: a capsule on iOS, the compact
/// 6pt rounded rectangle on macOS.
struct LoginPillShape: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.clipShape(Capsule())
        #else
        content.cornerRadius(KitRadius.small)
        #endif
    }
}

extension View {
    func loginPill() -> some View {
        modifier(LoginPillShape())
    }
}

/// One single sign-on button. `action` starts the provider's sign-in.
/// `isProcessing` is this provider's sign-in in flight (the spinner);
/// `enabled` false is another sign-in in flight (dimmed). Neither takes a
/// tap. `isOff` is a service the server switched off (SsoSignInRow.off): dimmed
/// too, but it takes the tap, whose action then says what to do.
struct SsoSignInButton: View {

    @EnvironmentObject var themeManager: ThemeManager

    let provider: SsoProvider
    var enabled: Bool = true
    var isProcessing: Bool = false
    var isOff: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: LoginStackMetrics.ssoLogoGap) {
                SsoProviderLogo(provider: provider)
                    .frame(width: LoginStackMetrics.ssoLogo, height: LoginStackMetrics.ssoLogo)
                    .accessibilityHidden(true)
                Text(provider.signInTitle)
                    .foregroundColor(themeManager.currentTheme.inverseTextColor)
                    .font(Font.system(size: LoginStackMetrics.pillFont, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: LoginStackMetrics.pillHeight)
            .background(ThemePalette.loginPillColor)
            .overlay(alignment: .trailing) {
                if isProcessing {
                    ProgressView()
                        .tint(ThemePalette.inkColor)
                        .controlSize(.small)
                        .padding(.trailing, LoginStackMetrics.pillSpinnerInset)
                }
            }
            .loginPill()
        }
        .buttonStyle(SsoSignInButtonStyle())
        .opacity((enabled && !isOff) || isProcessing ? 1 : LoginStackMetrics.disabledOpacity)
        .disabled(!enabled || isProcessing)
        .accessibilityHint(isOff ? Text(provider.signInOffText) : Text(verbatim: ""))
        .accessibilityIdentifier("acceptance.login.\(provider.rawValue)")
    }
}

/// The stack's press, the same for every provider and platform: the pill
/// dims while pressed.
private struct SsoSignInButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? LoginStackMetrics.pressedOpacity : 1)
    }
}

/// A provider's logo for the white pill, filling its frame: Google's
/// full-color G, Apple's black logo, Microsoft's four squares, X's black
/// logo.
private struct SsoProviderLogo: View {

    let provider: SsoProvider

    var body: some View {
        switch provider {
        case .google:
            Image("GoogleIcon")
                .resizable()
                .scaledToFit()
        case .apple:
            Image(systemName: "apple.logo")
                .resizable()
                .scaledToFit()
                .foregroundColor(.black)
        case .microsoft:
            MicrosoftLogo()
        case .x:
            // the hollow of the wide stroke is the path's second subpath
            XLogoShape()
                .fill(Color.black, style: FillStyle(eoFill: true))
        }
    }
}

/// Microsoft's logo: four 10 by 10 squares in a 21 by 21 box, 1 apart, in
/// Microsoft's colors, centered in its frame.
struct MicrosoftLogo: View {

    static let topLeft = Color(hex: "F25022")
    static let topRight = Color(hex: "7FBA00")
    static let bottomLeft = Color(hex: "00A4EF")
    static let bottomRight = Color(hex: "FFB900")

    var body: some View {
        ZStack {
            MicrosoftLogoSquare(column: 0, row: 0)
                .fill(Self.topLeft)
            MicrosoftLogoSquare(column: 1, row: 0)
                .fill(Self.topRight)
            MicrosoftLogoSquare(column: 0, row: 1)
                .fill(Self.bottomLeft)
            MicrosoftLogoSquare(column: 1, row: 1)
                .fill(Self.bottomRight)
        }
    }
}

/// One square of Microsoft's logo, by its column and row in the 21 by 21
/// box, which is the largest square centered in the rect.
struct MicrosoftLogoSquare: Shape {

    let column: Int
    let row: Int

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let unit = side / 21
        let x = rect.midX - side / 2 + CGFloat(column * 11) * unit
        let y = rect.midY - side / 2 + CGFloat(row * 11) * unit
        return Path(CGRect(x: x, y: y, width: 10 * unit, height: 10 * unit))
    }
}

/// X's logo: the simple-icons path (CC0) in its 24 by 24 box, scaled into
/// the largest square centered in the rect. The first subpath outlines both
/// strokes; the second, wound the other way, is the hollow of the wide
/// stroke, which a fill leaves out.
struct XLogoShape: Shape {

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let scale = side / 24
        let originX = rect.midX - side / 2
        let originY = rect.midY - side / 2
        let point = { (x: CGFloat, y: CGFloat) -> CGPoint in
            CGPoint(x: originX + x * scale, y: originY + y * scale)
        }

        var path = Path()
        // M18.901 1.153h3.68l-8.04 9.19L24 22.846h-7.406l-5.8-7.584-6.638
        // 7.584H.474l8.6-9.83L0 1.154h7.594l5.243 6.932Z
        path.move(to: point(18.901, 1.153))
        path.addLine(to: point(22.581, 1.153))
        path.addLine(to: point(14.541, 10.343))
        path.addLine(to: point(24, 22.846))
        path.addLine(to: point(16.594, 22.846))
        path.addLine(to: point(10.794, 15.262))
        path.addLine(to: point(4.156, 22.846))
        path.addLine(to: point(0.474, 22.846))
        path.addLine(to: point(9.074, 13.016))
        path.addLine(to: point(0, 1.154))
        path.addLine(to: point(7.594, 1.154))
        path.addLine(to: point(12.837, 8.086))
        path.closeSubpath()
        // M17.61 20.644h2.039L6.486 3.24H4.298Z
        path.move(to: point(17.61, 20.644))
        path.addLine(to: point(19.649, 20.644))
        path.addLine(to: point(6.486, 3.24))
        path.addLine(to: point(4.298, 3.24))
        path.closeSubpath()
        return path
    }
}
